const std = @import("std");
const exec = @import("core/executor.zig");
const ast = @import("core/ast.zig");
const parser = @import("core/parser.zig");
const lexer = @import("core/lexer.zig");
const Alloc = std.mem.Allocator;
const Io = std.Io;

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const env = init.environ_map;
    const alloc_gpa = init.gpa;
    const arena = init.arena;
    const alloc_arena = arena.allocator();
    var buffer: [4096]u8 = undefined;
    var reader = Io.File.stdin().reader(io, &buffer).interface;
    const in = try reader.takeDelimiterInclusive('\n');
    const input = buffer[0..in.len];
    var lex = lexer.Lexer{ .input = input };
    while (try lex.next()) |tok| {
        var stlex = std.ArrayList(lexer.Token).empty;
        try stlex.append(alloc_arena, tok);
        const tokens = try stlex.toOwnedSlice(alloc_arena);
        var parse = parser.Parser{ .tokens = tokens, .alloc = alloc_arena };
        const list = try parse.parse();
        var exe_ = exec.Exec{ .alloc = alloc_gpa, .env = env };
        const res = try exe_.exec(list);
        _ = res;
    }
    defer arena.deinit();
}
