const std = @import("std");
const exec = @import("core/executor.zig");
const ast = @import("core/ast.zig");
const parser = @import("core/parser.zig");
const lexer = @import("core/lexer.zig");
const Alloc = std.mem.Allocator;
const linux = std.os.linux;

pub fn main(init: std.process.Init) !void {
    const env = init.environ_map;
    const alloc_gpa = init.gpa;
    const arena = init.arena;
    const alloc_arena = arena.allocator();
    var buffer: [4096]u8 = undefined;
    var exe_ = exec.Exec{ .alloc = alloc_gpa, .env = env };

    while (!exe_.exit_req) {
        _ = linux.write(1, "zgsh> ".ptr, 6);

        var len: usize = 0;

        while (len < buffer.len) {
            const rc = linux.read(0, buffer[len..].ptr, 1);

            if (linux.errno(rc) != .SUCCESS) {
                return error.ReadFailed;
            }

            if (rc == 0) {
                if (len == 0) return;
                break;
            }

            len += 1;

            if (buffer[len - 1] == '\n') break;
        }

        const input = buffer[0..len];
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
