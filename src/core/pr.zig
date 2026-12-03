const std = @import("std");
const Alloc = std.mem.Allocator;
const linux = std.os.linux;

pub const Helm = struct {
    alloc: Alloc,
    env: std.process.Environ.Map,

    const Self = @This();

    pub fn getenv(self: *Helm, name: []const u8) ?[]const u8 {
        return self.env.get(name);
    }

    pub fn getenvP(self: *Helm) !std.process.Environ.PosixBlock {
        return self.env.createPosixBlock(self.alloc, .{});
    }

    pub fn pathlook(
        self: *Self,
        command: []const u8,
    ) !?[:0]u8 {
        // If command contains '/', don't search PATH.
        if (std.mem.indexOfScalar(u8, command, '/') != null) {
            return try self.alloc.dupeSentinel(u8, command, 0);
        }

        const path_env = self.getenv("PATH") orelse return null;

        var dirs = std.mem.splitScalar(u8, path_env, ':');

        while (dirs.next()) |dir| {
            const candidate = if (dir.len == 0)
                try self.alloc.dupe(u8, command)
            else
                try self.alloc.print(
                    self.alloc,
                    "{s}/{s}",
                    .{ dir, command },
                );

            defer self.alloc.free(candidate);

            const candidate_z = try self.alloc.dupeSentinel(
                u8,
                candidate,
                0,
            );

            const rc = linux.access(candidate_z.ptr, linux.X_OK);

            if (linux.errno(rc) == .SUCCESS) {
                return candidate_z;
            }

            self.alloc.free(candidate_z);
        }

        return null;
    }
};
