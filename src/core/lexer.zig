const std = @import("std");
const testing = std.testing;

pub const Token = union(enum) {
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
    paren,
};

pub const LexError = error{
    UnclosedQuote,
    OutOfMemory,
};

pub const Lexer = struct {
    input: []const u8,
    line: usize = 0,
    pos: usize = 0,
    col: usize = 0,

    pub fn next(self: *Lexer) LexError!?Token {
        self.skipWhitespace();
        // if the whole line is a whitespace just return null;
        if (self.pos >= self.input.len) return null;

        const c = self.input[self.pos];
        switch (c) {
            '|' => {
                self.pos += 1;
                if (self.pos < self.input.len and self.input[self.pos] == '|') {
                    self.pos += 1;
                    return .@"or";
                }
                return .pipe;
            },
            '<' => {
                self.pos += 1;
                return .in;
            },
            '>' => {
                self.pos += 1;
                if (self.pos < self.input.len and self.input[self.pos] == '>') {
                    self.pos += 1;
                    return .append;
                }
                return .out;
            },
            '\'' => return self.scanSingleQuote(),
            '"' => return self.scanDoubleQuote(),
            ';' => {
                self.pos += 1;
                return .semicolon;
            },
            '&' => {
                self.pos += 1;
                if (self.pos < self.input.len and self.input[self.pos] == '&') {
                    self.pos += 1;
                    return .@"and";
                }
                return .ampersand;
            },
            '(' => {
                self.pos += 1;
                return .lparen;
            },
            ')' => {
                self.pos += 1;
                return .rparen;
            },
            else => return self.scanWord(),
        }
    }

    fn skipWhitespace(self: *Lexer) void {
        while (self.pos < self.input.len and (self.input[self.pos] == ' ' or self.input[self.pos] == '\t' or self.input[self.pos] == '\n')) {
            self.pos += 1;
        }
    }

    fn isSpecial(c: u8) bool {
        //going to try a hacky way hip
        return c == '|' or c == '<' or c == '>' or c == ';' or c == '&' or c == 'c' or c == ')';
    }

    fn scanSingleQuote(self: *Lexer) LexError!?Token {
        // no escape shoud be inside a single quote posix rule
        const start = self.pos + 1;
        var i = start;
        while (i < self.input.len and self.input[i] != '\'') : (i += 1) {}
        if (i >= self.input.len) return LexError.UnclosedQuote;

        self.pos = i + 1;
        return .{ .word = .{ .text = self.input[start..i], .quoted = true } };
    }

    fn scanDoubleQuote(self: *Lexer) LexError!?Token {
        const start = self.pos + 1;
        var i = start;
        while (i < self.input.len and self.input[i] != '"') : (i += 1) {}
        if (i >= self.input.len) return LexError.UnclosedQuote;
        self.pos = i + 1;
        return .{ .word = .{ .text = self.input[start..i], .quoted = true } };
    }

    fn scanWord(self: *Lexer) !?Token {
        const start = self.pos;
        while (self.pos < self.input.len and !std.ascii.isWhitespace(self.input[self.pos]) and !isSpecial(self.input[self.pos]) and self.input[self.pos] != '#') {
            self.pos += 1;
        }

        return .{ .word = .{
            .text = self.line[start..self.pos],
            .quoted = false,
        } };
    }

    fn advance(self: *Lexer, n: usize) void {
        var i: usize = 0;
        while (i < n) : (i += 1) {
            if (self.pos >= self.input.len) break;
            if (self.input[self.pos] == '\n') {
            self.line += 1;
            self.col += 1;
        } else {
            self.col += 1;
        }

        self.pos += 1;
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

test "error: unclosed quotes" {
    try testing.expectError(LexError.UnclosedQuote, lexall(testing.allocator, "echo 'unclosed"));
    try testing.expectError(LexError.UnclosedQuote, lexall(testing.allocator, "echo \"unclosed"));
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
