const std = @import("std");
const testing = std.testing;

pub const Token = struct {
    data: Data,
    line: usize,
    col: usize,

    pub const Data = union(enum) {
        word: Word,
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
        variable: []const u8,
    };

    pub const Word = struct {
        text: []const u8,
        quoted: bool,
    };
};

pub const LexError = error{
    UnclosedQuote,
    OutOfMemory,
    UnexpectedEof,
    UnknownChar,
    UnclosedChar,
};

pub const Lexer = struct {
    input: []const u8,
    line: usize = 1,
    pos: usize = 0,
    col: usize = 1,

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
            '$' => {
                return self.scanLiteral(start_line, start_col);
            },
            else => return self.scanWord(start_line, start_col),
        }
    }

    fn skipWhitespace(self: *Lexer) void {
        while (self.pos < self.input.len) {
            switch (self.input[self.pos]) {
                ' ', '\t', '\n' => self.advance(1),
                else => return,
            }
        }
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

    fn scanWord(self: *Lexer, stl: usize, stc: usize) !?Token {
        const start = self.pos;
        while (self.pos < self.input.len) {
            switch (self.input[self.pos]) {
                ' ', '\t', '\n', '|', ';', '&', '>', '(', ')', '$' => break,
                else => self.advance(1),
            }
        }

        if (self.pos == start) return null;
        const text = self.input[start..self.pos];

        return .{
            .data = .{ .word = .{ .text = text, .quoted = false } },
            .line = stl,
            .col = stc,
        };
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

    pub fn printErr(line: usize, col: usize, comptime wrd: []const u8) void {
        std.log.err(wrd, .{ line, col });
    }

    fn scanLiteral(self: *Lexer, stl: usize, stc: usize) LexError!?Token {
        self.advance(1);
        const start = self.pos;
        while (self.pos < self.input.len) {
            const c = self.input[self.pos];
            if (!std.ascii.isAlphanumeric(c) and c != '_') break;
            if (c == '(' or c == '"' or c == '\'') {
                printErr(stl, stc, "zgsh: line {d}, col: {d}: operation not currently supported\n");
            }
            self.advance(1);
        }

        if (self.pos == start) {
            printErr(stl, stc, "zgsh: line {d}, col {d}: expected variable name after '$'\n");
            return LexError.UnclosedChar;
        }
        return .{ .data = .{ .variable = self.input[start..self.pos] }, .line = stl, .col = stc };
    }
};

pub fn expandVar(env: std.process.Environ.Map, tokens: Token, alloc: std.mem.Allocator) ![]Token {
    for (tokens) |*tok| {
        if (tok.data != .variable) continue;
        const val = env.get(tok.data.variable) orelse "";
        tok.data = .{ .word = .{ .text = alloc.dupe(u8, val), .quoted = false } };
    }
    return tokens;
}

//TODO: handle 2>
// TODO: more tests

test "milestone.." {
    {
        var lx = Lexer{ .input = "echo hello" };
        const t1 = (try lx.next()).?;

        try testing.expectEqualStrings("echo", t1.data.word.text);
        try testing.expectEqual(false, t1.data.word.quoted);
        try testing.expectEqual(@as(usize, 1), t1.line);
        try testing.expectEqual(@as(usize, 1), t1.col);
        const t2 = (try lx.next()).?;
        try testing.expectEqualStrings("hello", t2.data.word.text);
        try testing.expectEqual(@as(usize, 1), t2.line);
        try testing.expectEqual(@as(usize, 6), t2.col);
        try testing.expectEqual(@as(?Token, null), try lx.next());
    }
}
test "stage5" {
    var lx = Lexer{ .input = "echo hi\nls out" };
    const t1 = (try lx.next()).?;
    try testing.expectEqual(@as(usize, 1), t1.line);
    try testing.expectEqual(@as(usize, 1), t1.col);

    _ = try lx.next();
    _ = try lx.next();

    const t2 = (try lx.next()).?;
    try testing.expectEqual(@as(usize, 2), t2.line);
    try testing.expectEqual(@as(usize, 4), t2.col);

    _ = try lx.next();
}

test "variabless.." {
    var lx = Lexer{ .input = "echo $NAME" };
    const t1 = (try lx.next()).?;
    try testing.expectEqualStrings("echo", t1.data.word.text);

    const t2 = (try lx.next()).?;
    try testing.expect(t2.data == .variable);
    try testing.expectEqualStrings("NAME", t2.data.variable);
    try testing.expectEqual(@as(usize, 1), t2.line);
    try testing.expectEqual(@as(usize, 6), t2.col);
}
