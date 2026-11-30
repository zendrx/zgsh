const std = @import("std");
const testing = std.testing;

pub const Token = union(enum) {
    word: struct {
        text: []const u8,
        quoted: bool,
    },
    pipe,
    redirect_in,
    redirect_out,
    redirect_append,
};

pub const LexError = error{
    UnclosedQuote,
    OutOfMemory,
};

pub const Lexer = struct {
    line: []const u8,
    pos: usize = 0,

    pub fn init(line: []const u8) Lexer {
        return .{
            .line = line,
        };
    }

    pub fn next(self: *Lexer) LexError!?Token {
        self.skipWhitespace();
        // if the whole line is a whitespace just return null;
        if (self.pos >= self.line.len) return null;

        const c = self.line[self.pos];
        switch (c) {
            '|' => {
                self.pos += 1;
                return .pipe;
            },
            '<' => {
                self.pos += 1;
                return .redirect_in;
            },
            '>' => {
                self.pos += 1;
                if (self.pos < self.line.len and self.line[self.pos] == '>') {
                    self.pos += 1;
                    return .redirect_append;
                }
                return .redirect_out;
            },
            '\'' => return self.scanSingleQuote(),
            '"' => return self.scanDoubleQuote(),
            else => return self.scanWord(),
        }
    }

    fn skipWhitespace(self: *Lexer) void {
        while (self.pos < self.line.len and (self.line[self.pos] == ' ' or self.line[self.pos] == '\t')) {
            self.pos += 1;
        }
    }

    fn isSpecial(c: u8) bool {
        //going to try a hacky way hip
        return c == '|' or c == '<' or c == '>';
    }

    fn scanSingleQuote(self: *Lexer) LexError!?Token {
        // no escape shoud be inside a single quote posix rule
        const start = self.pos + 1;
        var i = start;
        while (i < self.line.len and self.line[i] != '\'') : (i += 1) {}
        if (i >= self.line.len) return LexError.UnclosedQuote;

        self.pos = i + 1;
        return .{ .word = .{ .text = self.line[start..i], .quoted = true } };
    }

    fn scanDoubleQuote(self: *Lexer) LexError!?Token {
        const start = self.pos + 1;
        var i = start;
        while (i < self.line.len and self.line[i] != '"') : (i += 1) {}
        if (i >= self.line.len) return LexError.UnclosedQuote;
        self.pos = i + 1;
        return .{ .word = .{ .text = self.line[start..i], .quoted = true } };
    }

    fn scanWord(self: *Lexer) !?Token {
        const start = self.pos;
        while (self.pos < self.line.len and !std.ascii.isWhitespace(self.line[self.pos]) and !isSpecial(self.line[self.pos])) {
            self.pos += 1;
        }

        return .{ .word = .{
            .text = self.line[start..self.pos],
            .quoted = false,
        } };
    }
};

fn lexall(alloc: std.mem.Allocator, line: []const u8) ![]Token {
    var lx = Lexer.init(line);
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
        .redirect_out,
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
        .redirect_in,
        .{ .word = .{ .text = "in file.txt", .quoted = true } },
        .redirect_append,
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
