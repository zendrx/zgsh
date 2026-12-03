const std = @import("std");
const ast = @import("ast.zig");
const lexer = @import("lexer.zig");
const Alloc = std.mem.Allocator;

pub const Error = error{ SyntaxError, OutOfMemory };

pub const Diag = struct { msg: []const u8, line: usize, col: usize };

pub const Parser = struct {
    tokens: []const lexer.Token,
    pos: usize = 0,
    diag: ?Diag = null,
    alloc: Alloc,

    pub fn peek(self: *Parser) ?lexer.Token {
        if (self.pos >= self.tokens.len) return null;
        return self.tokens[self.pos];
    }

    pub fn advance(self: *Parser) ?lexer.Token {
        const t = self.peek() orelse return null;
        self.pos += 1;
        return t;
    }

    pub fn fail(self: *Parser, t: ?lexer.Token, msg: []const u8) Error {
        if (t) |tok| {
            self.diag = .{ .msg = msg, .line = tok.line, .col = tok.line };
        } else {
            const lst = if (self.tokens.len > 0) self.tokens[self.tokens.len - 1] else return self.failE(msg);
            self.diag = .{ .msg = msg, .line = lst.line, .col = lst.col };
        }
        return Error.SyntaxError;
    }

    fn failE(self: *Parser, msg: []const u8) Error {
        self.diag = .{ .msg = msg, .line = 1, .col = 1 };
        return Error.SyntaxError;
    }

    fn parseRedir(self: *Parser) Error!ast.Redir {
        const op = self.peek() orelse return self.fail(null, "expected filename after redirection");
        _ = self.advance();
        const tar = self.peek() orelse return self.fail(null, "expected filename after redirection");
        if (tar.data != .word) return self.fail(null, "expected filename after redirection");
        _ = self.advance();
        return .{
            .kind = switch (op.data) {
                .out => .out,
                .in => .in,
                .append => .append,
                else => unreachable,
            },
            .target = .{
                .text = tar.data.word.text,
                .quoted = tar.data.word.quoted,
                .line = tar.line,
                .col = tar.col,
            },
            .line = op.line,
            .col = op.col,
        };
    }

    fn parseCommand(self: *Parser) Error!ast.Command {
        const start = self.peek() orelse return self.fail(null, "unexpected command");
        var wrds: std.ArrayList(ast.Word) = .empty;
        var redirs: std.ArrayList(ast.Redir) = .empty;
        while (self.peek()) |tok| {
            switch (tok.data) {
                .word => {
                    _ = self.advance();
                    try wrds.append(self.alloc, .{
                        .text = try self.alloc.dupe(u8, tok.data.word.text),
                        .quoted = tok.data.word.quoted,
                        .line = tok.line,
                        .col = tok.col,
                    });
                },
                .out, .append, .in => {
                    try redirs.append(self.alloc, try self.parseRedir());
                },
                .@"and", .@"or", .pipe, .semicolon, .ampersand, .lparen, .rparen => break,
                .variable => unreachable,
            }
        }

        if (wrds.items.len == 0 and redirs.items.len == 0) {
            return switch (start.data) {
                .pipe => self.fail(start, "unexpected '|'"),
                .@"and", .@"or" => self.fail(start, "unexpected token"),
                else => self.fail(start, "expected command"),
            };
        }

        return .{
            .word = try wrds.toOwnedSlice(self.alloc),
            .redir = try redirs.toOwnedSlice(self.alloc),
            .line = start.line,
            .col = start.col,
        };
    }

    fn parsePipeline(self: *Parser) Error!ast.Pipeline {
        var cmd: std.ArrayList(ast.Command) = .empty;
        try cmd.append(self.alloc, try self.parseCommand());
        const start = self.peek() orelse return self.fail(null, "expected command");
        while (start.data == .pipe) {
            _ = self.advance();
            try cmd.append(self.alloc, try self.parseCommand());
        }

        return .{ .commands = try cmd.toOwnedSlice(self.alloc), .line = start.line, .col = start.col };
    }

    fn parseConnector(self: *Parser) Error!ast.Connector {
        const pek = self.peek() orelse return self.fail(null, "expected command");
        return switch (pek.data) {
            .semicolon => {
                _ = self.advance();
                return .semicolon;
            },
            .ampersand => {
                _ = self.advance();
                return .ampersand;
            },
            .@"and" => {
                _ = self.advance();
                return .@"and";
            },
            .@"or" => {
                _ = self.advance();
                return .@"or";
            },
            else => return .semicolon,
        };
    }

    pub fn parse(self: *Parser) Error!ast.ShellList {
        var items = std.ArrayList(ast.Item).empty;

        while (self.peek()) |_| {
            const pipeline = try self.parsePipeline();

            var connector: ast.Connector = .semicolon;

            if (self.peek()) |next| {
                switch (next.data) {
                    .semicolon, .ampersand, .@"and", .@"or" => {
                        connector = try self.parseConnector();

                        if (self.peek() == null) {
                            switch (next.data) {
                                .@"and" => {
                                    return self.fail(
                                        next,
                                        "expected command after '&&'",
                                    );
                                },
                                .@"or" => {
                                    return self.fail(
                                        next,
                                        "expected command after '||'",
                                    );
                                },
                                else => {},
                            }
                        }
                    },
                    .pipe => {
                        return self.fail(next, "unexpected token");
                    },
                    else => {},
                }
            }

            try items.append(self.alloc, .{
                .pipeline = pipeline,
                .connec = connector,
                .line = pipeline.line,
                .col = pipeline.col,
            });
        }

        return .{
            .items = try items.toOwnedSlice(self.alloc),
        };
    }
};
