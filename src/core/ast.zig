pub const ShellList = struct {
    items: []Item,
};

pub const Item = struct {
    pipeline: Pipeline,
    connec: Connector,
    line: usize,
    col: usize,
};

pub const Connector = enum {
    semicolon,
    ampersand,
    @"and",
    @"or",
};
pub const Pipeline = struct {
    commands: []Command,
    line: usize,
    col: usize,
};

pub const Command = struct {
    word: []Word,
    redir: []Redir,
    line: usize,
    col: usize,
};

pub const Redir = struct {
    kind: enum { out, append, in },
    target: Word,
    line: usize,
    col: usize,
};

pub const Word = struct {
    text: []const u8,
    quoted: bool,
    line: usize,
    col: usize,
};
