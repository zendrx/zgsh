const std = @import("std");


pub fn build(b: *build) void {

    const test_mod = b.createModule(.{
        .root_source_file = b.path()
    })
}
