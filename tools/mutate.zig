//! Plants one fault in the app core: changes one line, in place.
//!
//!     zig run tools/mutate.zig -- count
//!     zig run tools/mutate.zig -- list
//!     zig run tools/mutate.zig -- apply <n>
//!
//! `count` prints how many places it could change, `list` prints each as `apply` would name it,
//! and `apply` changes the place `n` among them and prints the file, the line and what it
//! changed. `count` and `list` name each swap below that matches nothing and then exit with 1.
//! Any other invocation prints this usage and exits with 2. `git checkout -- src` takes the fault
//! back.
//!
//! The places are those of the app core, `src/app.zig` and each `.zig` file under `src/app/` by
//! its path in order, outside comments, strings, tests and checks (`isCheck`), in three passes,
//! each over the files in order:
//! 1. `swaps`: an operator for its opposite;
//! 2. `more_swaps`: a call or a value for one of the same type that means otherwise, as a search
//!    from the end for one from the start, `break` for `continue`, `@max` for `@min`;
//! 3. drops: a statement on a line of its own, as a call, an assignment or an `if` with its body,
//!    becomes `{}`.
//! A place keeps its number while the passes before it find as many places.

const std = @import("std");

const usage =
    \\usage: zig run tools/mutate.zig -- count
    \\       zig run tools/mutate.zig -- list
    \\       zig run tools/mutate.zig -- apply <n>
    \\
;

/// The files of the app core: `src/app.zig`, then those under `src/app/`, by their paths.
fn appFiles(a: std.mem.Allocator, io: std.Io) ![]const []const u8 {
    var found: std.ArrayList([]const u8) = .empty;
    var dir = try std.Io.Dir.cwd().openDir(io, "src/app", .{ .iterate = true });
    defer dir.close(io);
    var walker = try dir.walk(a);
    defer walker.deinit();
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file or !std.mem.endsWith(u8, entry.path, ".zig")) continue;
        try found.append(a, try std.fs.path.join(a, &.{ "src/app", entry.path }));
    }
    std.mem.sort([]const u8, found.items, {}, struct {
        fn lessThan(_: void, l: []const u8, r: []const u8) bool {
            return std.mem.lessThan(u8, l, r);
        }
    }.lessThan);
    try found.insert(a, 0, "src/app.zig");
    return found.items;
}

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
const more_swaps = [_]Swap{
    .{ .from = " break;", .to = " continue;" },
    .{ .from = " continue;", .to = " break;" },
    .{ .from = "mem.findScalar(", .to = "mem.findScalarLast(" },
    .{ .from = "mem.findScalarLast(", .to = "mem.findScalar(" },
    .{ .from = "mem.startsWith(", .to = "mem.endsWith(" },
    .{ .from = "@min(", .to = "@max(" },
    .{ .from = "@max(", .to = "@min(" },
    .{ .from = " .lt", .to = " .gt" },
    .{ .from = " orelse false", .to = " orelse true" },
    .{ .from = " orelse 0", .to = " orelse 1" },
    .{ .from = " > 0", .to = " > 1" },
    .{ .from = " != 0", .to = " > 1" },
    .{ .from = " == 0", .to = " <= 1" },
    .{ .from = "[0]", .to = "[1]" },
    .{ .from = ".len - 1]", .to = ".len - 2]" },
};

/// The first words of a line that a drop leaves alone: a declaration, a jump, or what goes on
/// from the line before.
const kept_starts = [_][]const u8{
    "const ",        "var ",             "return",  "break", "continue", "defer", "errdefer",  "pub ",
    "_ = ",          "unreachable",      "}",       "else",  ".",        "try ",  "comptime ", "inline ",
    "@compileError", "std.debug.assert", "assert(",
};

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

/// Are the brackets of `code` outside its strings balanced?
fn balanced(code: []const u8) bool {
    var depth: isize = 0;
    for (code, 0..) |c, i| {
        if (inString(code, i)) continue;
        switch (c) {
            '(', '[', '{' => depth += 1,
            ')', ']', '}' => depth -= 1,
            else => {},
        }
        if (depth < 0) return false;
    }
    return depth == 0;
}

/// Does the line of `code` check rather than do: an assertion, a call of an invariant, or a value
/// left undefined for safety? No test holds a fault in it, so it is no place.
fn isCheck(code: []const u8) bool {
    const marks = [_][]const u8{ "assert(", ".consistent(", "= undefined;" };
    for (marks) |mark| if (std.mem.find(u8, code, mark) != null) return true;
    return false;
}

/// Is `code`, whose line came after one that ended in `before`, a statement of its own that a
/// drop takes out?
fn droppable(code: []const u8, before: []const u8) bool {
    if (!std.mem.endsWith(u8, code, ";")) return false;
    for (kept_starts) |start| if (std.mem.startsWith(u8, code, start)) return false;
    if (!balanced(code)) return false;
    // The line before ends a statement or opens a block or a body.
    if (before.len == 0) return false;
    return switch (before[before.len - 1]) {
        '{', ';', '}', ')', '|' => true,
        else => false,
    };
}

const Pass = enum { swaps, more_swaps, drops };

const Planter = struct {
    a: std.mem.Allocator,
    io: std.Io,
    apply: ?usize,
    list: bool,
    n: usize = 0,

    /// Counts the place, prints it where listed, and plants it where it is the one to apply:
    /// true then.
    fn place(
        p: *Planter,
        path: []const u8,
        text: []const u8,
        number: usize,
        start: usize,
        len: usize,
        from: []const u8,
        to: []const u8,
        trimmed: []const u8,
    ) !bool {
        const this = p.n;
        p.n += 1;
        const hit = p.apply != null and p.apply.? == this;
        if (!hit and !p.list) return false;
        std.debug.print("MUTANT {d} {s}:{d} '{s}' -> '{s}': {s}\n", .{ this, path, number, from, to, trimmed });
        if (!hit) return false;
        const changed = try std.mem.concat(p.a, u8, &.{ text[0..start], to, text[start + len ..] });
        try std.Io.Dir.cwd().writeFile(p.io, .{ .sub_path = path, .data = changed });
        return true;
    }
};

const Command = enum { count, list, apply };

fn wrongInvocation() u8 {
    std.debug.print(usage, .{});
    return 2;
}

pub fn main(init: std.process.Init) !u8 {
    const a = init.arena.allocator();
    const args = try init.minimal.args.toSlice(a);
    const command = (if (args.len >= 2) std.meta.stringToEnum(Command, args[1]) else null) orelse
        return wrongInvocation();
    if (args.len != @as(usize, if (command == .apply) 3 else 2)) return wrongInvocation();
    const apply: ?usize = if (command == .apply)
        std.fmt.parseInt(usize, args[2], 10) catch return wrongInvocation()
    else
        null;
    var p: Planter = .{ .a = a, .io = init.io, .apply = apply, .list = command == .list };
    // How often each swap of `swaps` and then of `more_swaps` matched.
    var matched: [swaps.len + more_swaps.len]usize = @splat(0);

    for (std.enums.values(Pass)) |pass| for (try appFiles(a, init.io)) |path| {
        const text = try std.Io.Dir.cwd().readFileAlloc(init.io, path, a, .unlimited);
        var offset: usize = 0;
        var number: usize = 1;
        var before: []const u8 = "";
        var in_test = false;
        var lines = std.mem.splitScalar(u8, text, '\n');
        while (lines.next()) |line| : ({
            offset += line.len + 1;
            number += 1;
        }) {
            // A test of the file's own is what holds the code, not the code.
            if (std.mem.startsWith(u8, line, "test ")) in_test = true;
            if (in_test) {
                if (std.mem.eql(u8, line, "}")) in_test = false;
                continue;
            }
            const trimmed = std.mem.trimStart(u8, line, " ");
            if (std.mem.startsWith(u8, trimmed, "//") or std.mem.startsWith(u8, trimmed, "\\\\")) continue;
            const code = if (std.mem.find(u8, line, " // ")) |c| line[0..c] else line;
            if (isCheck(code)) continue;
            const code_trimmed = std.mem.trim(u8, code, " ");
            defer if (code_trimmed.len != 0) {
                before = code_trimmed;
            };
            switch (pass) {
                .swaps, .more_swaps => for (if (pass == .swaps) &swaps else &more_swaps, 0..) |swap, i| {
                    var from: usize = 0;
                    while (std.mem.findPos(u8, code, from, swap.from)) |at| : (from = at + 1) {
                        if (inString(code, at)) continue;
                        matched[if (pass == .swaps) i else swaps.len + i] += 1;
                        if (try p.place(path, text, number, offset + at, swap.from.len, swap.from, swap.to, trimmed))
                            return 0;
                    }
                },
                .drops => if (droppable(code_trimmed, before)) {
                    const at = offset + (line.len - std.mem.trimStart(u8, line, " ").len);
                    if (try p.place(path, text, number, at, code_trimmed.len, "drop", "{}", trimmed)) return 0;
                },
            }
        }
    };
    if (apply != null) return 1;
    if (!p.list) std.debug.print("{d}\n", .{p.n});
    var unmatched = false;
    for (swaps ++ more_swaps, matched) |swap, n| if (n == 0) {
        std.debug.print("NONE '{s}' -> '{s}' matches nothing\n", .{ swap.from, swap.to });
        unmatched = true;
    };
    return @intFromBool(unmatched);
}
