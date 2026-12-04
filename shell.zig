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
    defer arena.deinit();
    const alloc_arena = arena.allocator();
    var buffer: [4096]u8 = undefined;
    var exe_ = exec.Exec{ .alloc = alloc_gpa, .env = env };
    while (!exe_.exit_req) {
        _ = std.os.linux.write(1, "zgsh> ".ptr, 1);
        var reader = Io.File.stdin().reader(io, &buffer).interface;
        const in = try reader.takeDelimiterInclusive('\n');
        const input = buffer[0..in.len];
        var lex = lexer.Lexer{ .input = input };
        var toke = std.ArrayList(lexer.Token).empty;

        while (try lex.next()) |tok| {
            try toke.append(alloc_arena, tok);
        }
        const tokens = try toke.toOwnedSlice(alloc_arena);
        var parse = parser.Parser{ .alloc = alloc_arena, .tokens = tokens };
        const list = try parse.parse();
        _ = try exe_.exec(list);
    }
}
