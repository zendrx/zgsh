const std = @import("std");
const linux = std.os.linux;
const ast = @import("../core/ast.zig");

pub fn exec(cmd: ast.Command, fd: linux.fd_t) !void {
    var start: usize = 1;
    var newline = true;

    if (cmd.word.len > 1 and std.mem.eql(u8, cmd.word[1].text, "-n")) {
        start = 2;
        newline = false;
    }

    for (cmd.word[start..], 0..) |arg, i| {
        if (i > 0) try writeAll(fd, " ");
        try writeAll(fd, arg.text);
    }

    if (newline) try writeAll(fd, "\n");
}

fn writeAll(fd: linux.fd_t, data: []const u8) !void {
    var written: usize = 0;

    while (written < data.len) {
        const rc = linux.write(fd, data[written..].ptr, data.len - written);

        if (linux.errno(rc) != .SUCCESS or rc == 0) {
            return error.WriteFailed;
        }

        written += rc;
    }
}
