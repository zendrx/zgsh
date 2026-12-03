const std = @import("std");
const ast = @import("../core/ast.zig");

pub fn exec(
    cmd: ast.Command,
    exit_req: *bool,
    exit_status: *u8,
    last_status: u8,
) !void {
    if (cmd.word.len > 2) {
        return error.TooManyArguments;
    }

    var status = last_status;

    if (cmd.word.len == 2) {
        status = std.fmt.parseInt(u8, cmd.word[1].text, 10) catch {
            return error.InvalidExitStatus;
        };
    }

    exit_status.* = status;
    exit_req.* = true;
}
