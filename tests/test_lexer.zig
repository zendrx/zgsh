const std = @import("std");
const lexer = @import("../src/core/lexer.zig");
const testing = std.testing;
const token = lexer.Token;
const Alloc = std.mem.Allocator;

fn lexall(alloc: Alloc, line: []const u8) ![]u8 {
    var lx = lexer.Lexer{ .line = line };
    var list: std.ArrayList(lexer.Token) = .empty;
    errdefer list.deinit(alloc);
    while (try lx.next()) |tok| {
        list.append(alloc, tok) catch unreachable;
    }
    return try list.toOwnedSlice(alloc);
}

fn expecttok(input: []const u8, expected: []const token) !void {
    const alloc = testing.allocator;
    const gt = try lexall(alloc, input);
    defer alloc.free(gt);
    try testing.expectEqual(gt, expected);
}

test "milestone: words redirect" {
    try expecttok("echo 'a | b' > out.txt", &.{
        .{ .word = .{ .text = "echo", .quoted = false } },
        .{ .word = .{ .text = "a | b", .quoted = true } },
        .{ .redirect_out = {} },
        .{ .word = .{ .text = "out.txt", .quoted = false } },
    });
}

test "pipe with no spaces" {
    try expecttok("ls|grep", &.{
        .{ .word = .{ .text = "ls", .quoted = false } },
        .{ .pipe = {} },
        .{ .word = .{ .text = "grep", .quoted = true } },
    });
}
