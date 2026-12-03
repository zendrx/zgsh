const std = @import("std");
const Alloc = std.mem.Allocator;
const linux = std.os.linux;
const Envs = *std.process.Environ.Map;
const ast = @import("../src/core/ast.zig");
const helm = @import("../src/core/pr.zig");
const cd = @import("cd.zig");
const pwd = @import("pwd.zig");
const echo = @import("echo.zig");
const exit = @import("exit.zig");

pub fn exec(
    alloc: Alloc,
    env: Envs,
    cmd: ast.Command,
    exit_req: *bool,
    exit_status: *u8,
    last_status: u8,
) !void {
    const hlm = helm.Helm{
        .alloc = alloc,
        .env = env,
    };

    if (cmd.word.len == 0) return;

    const name = cmd.word[0].text;

    if (std.mem.eql(u8, name, "cd")) {
        return cd.exec(hlm, cmd);
    }

    if (std.mem.eql(u8, name, "pwd")) {
        return pwd.exec();
    }

    if (std.mem.eql(u8, name, "echo")) {
        return echo.exec(cmd, linux.STDOUT_FILENO);
    }

    if (std.mem.eql(u8, name, "exit")) {
        return exit.exec(
            cmd,
            exit_req,
            exit_status,
            last_status,
        );
    }

    return error.UnknownBuiltin;
}
