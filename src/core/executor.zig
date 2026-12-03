const std = @import("std");
const ast = @import("ast.zig");
const lex = @import("lexer.zig");
const helm = @import("pr.zig");
const Alloc = std.mem.Allocator;
const linux = std.os.linux;

pub const Exec = struct {
    alloc: Alloc,
    last_status: u8 = 0,

    const Self = @This();

    fn argvZ(self: *Self, args: ast.Command) ![*:null]const ?[*:0]const u8 {
        const argvz = try self.alloc.allocSentinel(?[*:0]const u8, args.word.len, null);
        for (args.word, 0..) |arg, i| {
            argvz[i] = try self.alloc.dupeSentinel(u8, arg.text, 0);
        }
        return argvz.ptr;
    }

    fn fork() !i32 {
        const rc = linux.fork();
        if (linux.errno(rc) != .SUCCESS) return error.ForkError;
    }

    fn execvv(self: *Self, argv: [*:null]const ?[*:0]const u8) !void {
        const cmd = argv[0] orelse return error.EmptyCommand;
        const cmdn = std.mem.span(cmd);
        const ini = helm.Helm{ .alloc = self.alloc, .env = self.env };
        const path = ini.pathlook(cmdn) orelse error.CommandNotFound;
        const envp = ini.getenvP() catch return error.GetVarFailed;
        const rc = linux.execve(path.ptr, argv, envp.slice);
        defer {
            self.alloc.free(path);
            envp.deinit(self.alloc);
        }

        if (linux.errno(rc) != .SUCCESS) return error.ExecError;
    }

    fn decodeStat(n: i32) u8 {
        const dig: u32 = @bitCast(n);
        const signal = dig & 0x7f;
        if (signal == 0) {
            return @truncate((dig >> 8) & 0xff);
        }

        if (signal == 0x7f) {
            return 128;
        }

        return @truncate(128 + signal);
    }

    fn execPipeline(
        self: *Self,
        pipe: ast.Pipeline,
        background: bool,
    ) !void {
        const cmds = pipe.commands;
        const n = cmds.len;

        if (n == 0) return;

        // A pipeline with n commands needs n - 1 pipes.
        const pipes = try self.alloc.alloc([2]std.posix.fd_t, n - 1);
        defer self.alloc.free(pipes);

        // Initialize descriptors so cleanup is safe.
        for (pipes) |*p| {
            p.* = .{ -1, -1 };
        }

        var pipes_open = true;
        defer {
            if (pipes_open) {
                for (pipes) |p| {
                    if (p[0] >= 0) {
                        _ = linux.close(p[0]);
                    }
                    if (p[1] >= 0) {
                        _ = linux.close(p[1]);
                    }
                }
            }
        }

        // Create all pipes.
        for (pipes) |*p| {
            var fds: [2]std.posix.fd_t = undefined;

            const rc = linux.pipe2(&fds, 0);

            if (linux.errno(rc) != .SUCCESS) {
                return error.PipeFailed;
            }

            p.* = fds;
        }

        // Store child PIDs.
        const pids = try self.alloc.alloc(i32, n);
        defer self.alloc.free(pids);

        var started: usize = 0;

        // Fork one child for every command.
        for (cmds, 0..) |cmd, i| {
            const argvz = try self.argvZ(cmd);

            const pid = fork() catch {
                // Free this command's argv before handling the failure.
                self.freeArgvZ(cmd, argvz);

                // Close pipes before waiting for already-started children.
                for (pipes) |p| {
                    _ = linux.close(p[0]);
                    _ = linux.close(p[1]);
                }
                pipes_open = false;

                for (pids[0..started]) |child_pid| {
                    var stat: i32 = undefined;
                    _ = linux.waitpid(child_pid, &stat, 0);
                }

                return error.ForkFailed;
            };

            if (pid == 0) {
                // Child process.
                self.runChild(n, i, pipes, cmd, argvz);
            }

            // Parent process.
            pids[i] = pid;
            started += 1;

            // Parent can free its argv copies after fork.
            // The child has its own memory copy.
            self.freeArgvZ(cmd, argvz);
        }

        // Parent must close all pipe descriptors.
        for (pipes) |p| {
            _ = linux.close(p[0]);
            _ = linux.close(p[1]);
        }
        pipes_open = false;

        // Background pipeline: don't wait here.
        if (background) {
            self.last_status = 0;
            return;
        }

        // Foreground pipeline: wait for all children.
        for (pids, 0..) |pid, i| {
            var stat: i32 = undefined;

            const rc = linux.waitpid(pid, &stat, 0);

            if (linux.errno(rc) != .SUCCESS) {
                return error.WaitPidFailed;
            }

            // Pipeline status comes from the last command.
            if (i == n - 1) {
                self.last_status = decodeStat(stat);
            }
        }
    }
    fn runChild(
        self: *Self,
        n: usize,
        i: usize,
        pipes: []const [2]linux.fd_t,
        cmd: ast.Command,
        argv: [*:null]const ?[*:0]const u8,
    ) noreturn {
        // 1. Connect previous pipe to stdin.
        if (i > 0) {
            const read_end = pipes[i - 1][0];
            const rc = linux.dup2(read_end, 0);

            if (linux.errno(rc) != .SUCCESS) {
                _ = linux.exit_group(1);
                unreachable;
            }
        }

        // 2. Connect stdout to the next pipe.
        if (i < n - 1) {
            const write_end = pipes[i][1];
            const rc = linux.dup2(write_end, 1);

            if (linux.errno(rc) != .SUCCESS) {
                _ = linux.exit_group(1);
                unreachable;
            }
        }

        // 3. Close all original pipe descriptors.
        for (pipes) |p| {
            _ = linux.close(p[0]);
            _ = linux.close(p[1]);
        }

        // 4. Apply command redirections.
        for (cmd.redir) |redir| {
            self.execRedir(redir) catch {
                _ = linux.exit_group(1);
                unreachable;
            };
        }

        // 5. Execute the command.
        self.execvv(argv) catch {
            _ = linux.exit_group(127);
            unreachable;
        };

        unreachable;
    }

    fn execRedir(self: *Self, rdr: ast.Redir) !void {
        const pathz = try self.alloc.dupeSentinel(u8, rdr.target.text, 0);
        defer self.alloc.free(pathz);
        switch (rdr.kind) {
            .out => {
                const rc = linux.openat(linux.AT.FDCWD, pathz, .{ .TRUNC = true, .CREAT = true }, 0o666);
                if (linux.errno(rc) != .SUCCESS) return error.OpenFailed;
                const fd: linux.fd_t = @intCast(rc);
                const dup = linux.dup2(fd, 1);
                if (linux.errno(dup) != .SUCCESS) {
                    _ = linux.close(fd);
                    return error.DupFailed;
                }
                _ = linux.close(fd);
            },
            .in => {
                const rc = linux.openat(linux.AT.FDCWD, pathz, .{ .ACCMODE = .RDONLY }, 0);
                if (linux.errno(rc) != .SUCCESS) return error.OpenFailed;
                const fd: linux.fd_t = @intCast(rc);
                const dup = linux.dup2(fd, 0);
                if (linux.errno(dup)) {
                    _ = linux.close(fd);
                    return error.DupFailed;
                }
                _ = linux.close(fd);
            },
            .append => {
                const rc = linux.openat(linux.AT.FDCWD, pathz, .{ .APPEND = true, .CREAT = true }, 0o666);
                if (linux.errno(rc) != .SUCCESS) return error.OpenFailed;
                const fd: linux.fd_t = @intCast(rc);
                const dup = linux.dup2(fd, 1);
                if (linux.errno(dup) != .SUCCESS) {
                    _ = linux.close(fd);
                    return error.DupFailed;
                }
                _ = linux.close(fd);
            },
        }
    }

    pub fn exec(self: *Self, list: ast.ShellList) !u8 {
        var should_run = true;

        for (list.items) |item| {
            if (!should_run) {
                should_run = switch (item.connec) {
                    .semicolon, .ampersand => true,
                    .@"and" => false,
                    .@"or" => true,
                };
                continue;
            }

            const pipeline = item.pipeline;
            const background = item.connec == .ampersand;

            // Stateful builtins must run in the parent shell,
            // but only for standalone foreground commands.
            if (!background and pipeline.commands.len == 1) {
                const cmd = pipeline.commands[0];

                if (isStatefulBuiltin(cmd)) {
                    try self.execBuiltin(cmd);
                } else {
                    try self.execPipeline(pipeline, false);
                }
            } else {
                try self.execPipeline(pipeline, background);
            }

            // Decide whether the next item should execute.
            should_run = switch (item.connec) {
                .semicolon, .ampersand => true,
                .@"and" => self.last_status == 0,
                .@"or" => self.last_status != 0,
            };
        }

        return self.last_status;
    }

    fn freeArgvZ(
        self: *Self,
        cmd: ast.Command,
        argvz: [*:null]const ?[*:0]const u8,
    ) void {
        for (0..cmd.word.len) |i| {
            if (argvz[i]) |arg| {
                self.alloc.free(std.mem.span(arg));
            }
        }

        self.alloc.free(argvz[0..cmd.word.len :null]);
    }

    fn execBuilin(self: *Self, cmd: ast.Command) !void {}
};

fn isStatefulBuiltin(cmd: ast.Command) bool {
    if (cmd.word.len == 0) return false;
    const name = cmd.word[0].text;
    return (std.mem.eql(u8, name, "cd") or std.mem.eql(u8, name, "unset") or std.mem.eql(u8, name, "export") or std.mem.eql(u8, name, "exit"));
}
