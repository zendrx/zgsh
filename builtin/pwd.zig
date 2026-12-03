const std = @import("std");

pub fn exec() !void {
    var buf: [4096]u8 = .undefined;
    const rc = std.os.linux.getcwd(&buf, buf.len);
    if (std.os.linux.errno(rc) != .SUCCESS) return error.PwdFailed;
    const len: usize = @intCast(rc);
    const path = buf[0 .. len - 1];
    const written = std.os.linux.write(1, path.ptr, path.len);
    if (std.os.linux.errno(written) != .SUCCESS) return error.PrintFailed;
    _ = std.os.linux.write(1, "\n".ptr, 1);
}
