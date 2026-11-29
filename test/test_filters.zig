//! The filters of a test binary, held to its tests: a filter that matches no test fails the run,
//! which would otherwise pass with nothing run. The compiler leaves out each test whose name holds
//! no filter, but an unnamed one (`test { … }`), which it keeps whatever the filters, so the check
//! runs from an unnamed test.

const std = @import("std");
const builtin = @import("builtin");

/// Fails, naming the filter, where one of `filters` matches no named test of this binary.
pub fn expectEachMatches(filters: []const []const u8) !void {
    for (filters) |filter| {
        const matched = for (builtin.test_functions) |t| {
            if (named(t.name) and std.mem.find(u8, t.name, filter) != null) break true;
        } else false;
        if (!matched) {
            std.debug.print("no test matched the test filter \"{s}\"\n", .{filter});
            return error.TestFilterMatchedNoTest;
        }
    }
}

/// Is the test `name` a named one: `file.test.name`, or the test of a declaration? An unnamed
/// test is `file.test_N`.
fn named(name: []const u8) bool {
    return std.mem.find(u8, name, ".test.") != null or std.mem.find(u8, name, ".decltest.") != null;
}
