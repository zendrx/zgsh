const std = @import("std");
const testing = std.testing;

pub const Token = struct {
    data: Data,
    line: usize,
    col: usize,

    pub const Data = union(enum) {
        word: struct {
            text: []const u8,
            quoted: bool,
        },
        @"and",
        @"or",
        ampersand,
        semicolon,
        pipe,
        out,
        append,
        in,
        lparen,
        rparen,
    };
};

pub const LexError = error{
    UnclosedQuote,
    OutOfMemory,
    UnexpectedEof,
    UnknownChar,
};

pub const Lexer = struct {
    input: []const u8,
    line: usize = 0,
    pos: usize = 0,
    col: usize = 0,

    pub fn next(self: *Lexer) LexError!?Token {
        self.skipWhitespace();
        // if the whole line is a whitespace just return null;

        const start_line = self.line;
        const start_col = self.col;
        if (self.pos >= self.input.len) return null;

        const c = self.input[self.pos];
        switch (c) {
            '|' => {
                self.advance(1);
                if (self.pos < self.input.len and self.input[self.pos] == '|') {
                    self.advance(1);
                    return .{ .data = .@"or", .line = start_line, .col = start_col };
                }
                return .{ .data = .pipe, .line = start_line, .col = start_col };
            },
            '<' => {
                self.advance(1);
                return .{ .data = .in, .line = start_line, .col = start_col };
            },
            '>' => {
                self.advance(1);
                if (self.pos < self.input.len and self.input[self.pos] == '>') {
                    self.advance(1);
                    return .{ .data = .append, .line = start_line, .col = start_col };
                }
                return .{ .data = .out, .line = start_line, .col = start_col };
            },
            '\'' => return self.scanSingleQuote(start_line, start_col),
            '"' => return self.scanDoubleQuote(start_line, start_col),
            ';' => {
                self.advance(1);
                return .{ .data = .semicolon, .line = start_line, .col = start_col };
            },
            '&' => {
                self.advance(1);
                if (self.pos < self.input.len and self.input[self.pos] == '&') {
                    self.advance(1);
                    return .{ .data = .@"and", .line = start_line, .col = start_col };
                }
                return .{ .data = .ampersand, .line = start_line, .col = start_col };
            },
            '(' => {
                self.advance(1);
                return .{ .data = .lparen, .line = start_line, .col = start_col };
            },
            ')' => {
                self.advance(1);
                return .{ .data = .rparen, .line = start_line, .col = start_col };
            },
            else => return self.scanWord(start_line, start_col),
        }
    }

    fn skipWhitespace(self: *Lexer) void {
        while (self.pos < self.input.len and (self.input[self.pos] == ' ' or self.input[self.pos] == '\t' or self.input[self.pos] == '\n')) {
            self.advance(1);
        }
    }

    fn isSpecial(c: u8) bool {
        //going to try a hacky way hip
        return c == '|' or c == '<' or c == '>' or c == ';' or c == '&' or c == '(' or c == ')';
    }

    fn scanSingleQuote(self: *Lexer, stl: usize, stc: usize) LexError!?Token {
        // no escape shoud be inside a single quote posix rul
        self.advance(1);
        const start = self.pos;
        while (self.pos < self.input.len) {
            if (self.input[self.pos] == '\'') {
                const txt = self.input[start..self.pos];
                self.advance(1);
                return .{ .data = .{ .word = .{ .text = txt, .quoted = true } }, .line = stl, .col = stc };
            }
            self.advance(1);
        }
        return LexError.UnexpectedEof;
    }

    fn scanDoubleQuote(self: *Lexer, stl: usize, stc: usize) LexError!?Token {
        self.advance(1);
        const start = self.pos;
        while (self.pos < self.input.len) {
            if (self.input[self.pos] == '"') {
                const txt = self.input[start..self.pos];
                self.advance(1);
                return .{ .data = .{ .word = .{ .text = txt, .quoted = true } }, .line = stl, .col = stc };
            }
            self.advance(1);
        }
        return LexError.UnexpectedEof;
    }

    fn scanWord(self: *Lexer) !?Token {
        const start = self.pos;
        while (self.pos < self.input.len and !std.ascii.isWhitespace(self.input[self.pos]) and !isSpecial(self.input[self.pos]) and self.input[self.pos] != '#') {
            self.advance(1);
        }

        return .{ .word = .{
            .text = self.input[start..self.pos],
            .quoted = false,
        } };
    }

    fn advance(self: *Lexer, n: usize) void {
        var i: usize = 0;
        while (i < n) : (i += 1) {
            if (self.pos >= self.input.len) break;
            if (self.input[self.pos] == '\n') {
                self.line += 1;
                self.col = 1;
            } else {
                self.col += 1;
            }

            self.pos += 1;
        }
    }

    pub fn printErr(e: LexError, line: usize, col: usize) void {
        switch (e) {
            error.UnexpectedEof => std.log.err(
                "zgsh: line {d}, col {d}: unexpected end of input..\n",
                .{ line, col },
            ),

            error.UnknownChar => std.log.err("zgsh: line {d}, col {d}: unexpected char\n", .{ line, col }),
            error.UnclosedQuote => std.log.err("zgsh: line {d} col {d}: unclosed quote\n", .{ line, col }),
        }
    }
};

fn lexall(alloc: std.mem.Allocator, line: []const u8) ![]Token {
    var lx = Lexer{ .input = line };
    var list: std.ArrayList(Token) = .empty;
    errdefer list.deinit(alloc);

    while (try lx.next()) |tok| {
        try list.append(alloc, tok);
    }
    return try list.toOwnedSlice(alloc);
}

fn expectTok(input: []const u8, expected: []const Token) !void {
    const alloc = testing.allocator;
    const actual = try lexall(alloc, input);
    defer alloc.free(actual);

    try testing.expectEqualDeep(expected, actual);
}

test "milestone: words redirect" {
    try expectTok("echo 'a | b' > out.txt", &.{
        .{ .word = .{ .text = "echo", .quoted = false } },
        .{ .word = .{ .text = "a | b", .quoted = true } },
        .out,
        .{ .word = .{ .text = "out.txt", .quoted = false } },
    });
}

test "pipe with no spaces" {
    try expectTok("ls|grep", &.{
        .{ .word = .{ .text = "ls", .quoted = false } },
        .pipe,
        .{ .word = .{ .text = "grep", .quoted = false } },
    });
}

test "double quotes, input redirect, and append" {
    try expectTok("cat < \"in file.txt\" >> log.txt", &.{
        .{ .word = .{ .text = "cat", .quoted = false } },
        .in,
        .{ .word = .{ .text = "in file.txt", .quoted = true } },
        .append,
        .{ .word = .{ .text = "log.txt", .quoted = false } },
    });
}

test "empty and whitespace-only input" {
    try expectTok("", &.{});
    try expectTok("   \t  ", &.{});
}

test "no whitesace \n" {
    try expectTok("a\nb", &.{
        .{ .word = .{ .text = "a", .quoted = false } },
        .{ .word = .{ .text = "b", .quoted = false } },
    });
}

test "&  | && .." {
    try expectTok("echo a&&echo b", &.{
        .{ .word = .{ .text = "echo", .quoted = false } },
        .{ .word = .{ .text = "a", .quoted = false } },
        .@"and",
        .{ .word = .{ .text = "echo", .quoted = false } },
        .{ .word = .{ .text = "b", .quoted = false } },
    });
}

test "background " {
    try expectTok("echo a & echo b", &.{
        .{ .word = .{ .text = "echo", .quoted = false } },
        .{ .word = .{ .text = "a", .quoted = false } },
        .ampersand,
        .{ .word = .{ .text = "echo", .quoted = false } },
        .{ .word = .{ .text = "b", .quoted = false } },
    });
}

test "comments " {
    try expectTok("echo # a", &.{
        .{ .word = .{ .text = "echo", .quoted = false } },
        .{ .word = .{ .text = "a", .quoted = false } },
    });
}
