const std = @import("std");
const ast = @import("../src/core/ast.zig");
const helm = @import("../src/core/pr.zig");

pub fn exec(hm: helm.Helm, cmd: ast.Command) !void {
    if (cmd.word.len > 2) return error.TooManyArgs;
    const path = if (cmd.word.len == 1) {
        hm.getenv("HOME") orelse return error.HomeNotSet;
    } else cmd.word[1].text;

    const pathz = try hm.alloc.dupeSentinel(u8, path, 0);
    defer hm.alloc.free(pathz);

    const r = std.os.linux.chdir(pathz.ptr);
    if (std.os.linux.errno(r) != .SUCCESS) return error.CdFailed;
}
