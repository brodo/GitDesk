//! Plants one fault in the app core: changes one operator of one line, in place.
//!
//!     zig run tools/mutate.zig -- count
//!     zig run tools/mutate.zig -- apply <n>
//!
//! `count` prints how many places it could change, `apply` changes the place `n` among them and
//! prints the file, the line and what it changed. The places are those of the files below, in
//! order, outside comments and strings. `git checkout -- src` takes the fault back.

const std = @import("std");

const files = [_][]const u8{
    "src/app.zig",              "src/app/check.zig",      "src/app/commit_list.zig",
    "src/app/dialogs.zig",      "src/app/diffs.zig",      "src/app/forms.zig",
    "src/app/held.zig",         "src/app/lines.zig",      "src/app/path_index.zig",
    "src/app/requests.zig",     "src/app/steps.zig",      "src/app/templates.zig",
    "src/app/view_models.zig",
};

const Swap = struct { from: []const u8, to: []const u8 };
const swaps = [_]Swap{
    .{ .from = " == ", .to = " != " },
    .{ .from = " != ", .to = " == " },
    .{ .from = " and ", .to = " or " },
    .{ .from = " or ", .to = " and " },
    .{ .from = " < ", .to = " >= " },
    .{ .from = " > ", .to = " <= " },
    .{ .from = " <= ", .to = " > " },
    .{ .from = " >= ", .to = " < " },
    .{ .from = " + 1", .to = " - 1" },
    .{ .from = " - 1", .to = " + 1" },
    .{ .from = "= true", .to = "= false" },
    .{ .from = "= false", .to = "= true" },
    .{ .from = "if (!", .to = "if (" },
};

const Place = struct { file: []const u8, line: usize, at: usize, swap: Swap };

/// Is the byte at `at` of `line` inside a string literal, by the quotes before it?
fn inString(line: []const u8, at: usize) bool {
    var quotes: usize = 0;
    var i: usize = 0;
    while (i < at) : (i += 1) {
        if (line[i] == '\\') {
            i += 1;
        } else if (line[i] == '"') quotes += 1;
    }
    return quotes % 2 == 1;
}

pub fn main(init: std.process.Init) !u8 {
    const a = init.arena.allocator();
    const args = try init.minimal.args.toSlice(a);
    if (args.len < 2) return 2;
    const apply: ?usize = if (std.mem.eql(u8, args[1], "apply")) try std.fmt.parseInt(usize, args[2], 10) else null;
    // `list` prints every place as `apply` would name it, and changes nothing.
    const list = std.mem.eql(u8, args[1], "list");

    var n: usize = 0;
    for (files) |path| {
        const text = try std.Io.Dir.cwd().readFileAlloc(init.io, path, a, .unlimited);
        var offset: usize = 0;
        var number: usize = 1;
        var lines = std.mem.splitScalar(u8, text, '\n');
        while (lines.next()) |line| : ({
            offset += line.len + 1;
            number += 1;
        }) {
            const trimmed = std.mem.trimStart(u8, line, " ");
            if (std.mem.startsWith(u8, trimmed, "//") or std.mem.startsWith(u8, trimmed, "\\\\")) continue;
            const code = if (std.mem.indexOf(u8, line, " // ")) |c| line[0..c] else line;
            for (swaps) |swap| {
                var from: usize = 0;
                while (std.mem.indexOfPos(u8, code, from, swap.from)) |at| : (from = at + 1) {
                    if (inString(code, at)) continue;
                    if (apply != null and apply.? == n) {
                        const changed = try std.mem.concat(a, u8, &.{
                            text[0 .. offset + at], swap.to, text[offset + at + swap.from.len ..],
                        });
                        try std.Io.Dir.cwd().writeFile(init.io, .{ .sub_path = path, .data = changed });
                        std.debug.print("MUTANT {d} {s}:{d} '{s}' -> '{s}': {s}\n", .{
                            n, path, number, swap.from, swap.to, trimmed,
                        });
                        return 0;
                    }
                    if (list) std.debug.print("MUTANT {d} {s}:{d} '{s}' -> '{s}': {s}\n", .{
                        n, path, number, swap.from, swap.to, trimmed,
                    });
                    n += 1;
                }
            }
        }
    }
    if (apply != null) return 1;
    std.debug.print("{d}\n", .{n});
    return 0;
}
