//! The colours of a diff's lines by their language: the old and the new file read, each up to
//! `syntax_limit`, tokenised on a thread each through the runs of lines a hunk shows of it, for a
//! time at most, and each line of a hunk given the spans of its line of the file, as GitHub
//! Desktop picks the side (`getLineFilters` of `app/src/ui/diff/syntax-highlighting/index.ts`)
//! (docs/adr/0288-the-diff-is-coloured-by-its-language.md, decision 1).
//!
//! A run whose first line lies within `sync_reach` lines of where the tokeniser is, the top of
//! the file first, is tokenised on from there; one further is tokenised anew from `sync_lines`
//! above it, at the first blank line among them, with no rule left open, as Vim's
//! `syntax sync minlines` does. A run that starts inside a comment or a string of more lines than
//! that has the colours of code until it ends.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const t = @import("gitdesk_machine").types;
const syntax = @import("gitdesk_syntax");
const git = @import("git.zig");

/// How much of each file is read at most, against a file of any size: 64 MiB. A line past it,
/// and the line it cuts, have no colours.
pub const syntax_limit = 64 * 1024 * 1024;

/// How far ahead of where the tokeniser is, in lines, the first line of a run may lie for the
/// lines between to be tokenised: a run further is tokenised anew near it. Tokenising a thousand
/// lines costs some milliseconds, a part of `syntax_budget` the exact colours are worth.
pub const sync_reach = 1000;

/// How many lines above a run the tokeniser starts anew where the run lies past `sync_reach`:
/// a construct opened further above, and still open, is not seen.
pub const sync_lines = 200;

comptime {
    std.debug.assert(sync_lines <= sync_reach);
}

/// How long each side of a diff is tokenised for at most, the compiling of a grammar's regexes
/// left out: the lines of the diff past the one it reached have no colours.
pub const syntax_budget: Io.Duration = .fromMilliseconds(150);

/// Where a side of a diff is read from.
pub const Source = union(enum) {
    /// The side is no file: the diff adds or deletes it.
    none,
    /// The blob of the repository with this id.
    blob: []const u8,
    /// The file of the working tree at this absolute path.
    tree: []const u8,
};

/// What a diff's colours are made of.
pub const Request = struct {
    /// The file, whose name says its language.
    path: []const u8,
    old: Source,
    new: Source,
    /// The text of a line of context is the new file's, as a diff that hides white space shows
    /// it: it takes the new file's colours.
    context_of_new: bool = false,
};

/// What colours the lines: the grammars, and the allocator the tokeniser works in, which the
/// threads share.
pub const Colouring = struct {
    gpa: Allocator,
    languages: *syntax.Languages,
    budget: Io.Duration,
};

const Side = enum { old, new };

/// `hunks` with the spans of each line whose side was coloured that far: the lines are copied
/// into `r.arena`, their texts not. A side that can't be read, of a language not known, past
/// past `syntax_limit`, not UTF-8 or that the tokeniser gives up on leaves its lines without spans: no
/// error but a cancel fails it.
pub fn colour(
    r: *git.Run,
    colouring: Colouring,
    request: Request,
    hunks: []const t.DiffHunk,
) error{ Canceled, OutOfMemory }![]const t.DiffHunk {
    const a = r.arena;
    var any_added = false;
    var any_removed = false;
    for (hunks) |hunk| for (hunk.lines) |line| switch (line.kind) {
        .added => any_added = true,
        .removed => any_removed = true,
        .context => {},
    };
    // GitHub Desktop's choice: a line of context is the old file's, or the new one's where the
    // diff only adds, so a diff of one kind of change reads one side.
    const context_side: Side = if (request.context_of_new or (any_added and !any_removed)) .new else .old;

    // The lines of each side a hunk shows, by their numbers.
    var last: [2]u32 = .{ 0, 0 };
    for (hunks) |hunk| for (hunk.lines) |line| {
        const at = placeOf(line, context_side) orelse continue;
        last[@backingInt(at.side)] = @max(last[@backingInt(at.side)], at.line);
    };
    var sides: [2]Coloured = undefined;
    for (&sides, last) |*side, count| side.* = .{
        .wanted = try a.alloc(bool, count),
        .texts = try a.alloc(?[]const u8, count),
        .spans = try a.alloc([]const t.SyntaxSpan, count),
    };
    for (&sides) |*side| {
        @memset(side.wanted, false);
        @memset(side.texts, null);
        @memset(side.spans, &.{});
    }
    for (hunks) |hunk| for (hunk.lines) |line| {
        const at = placeOf(line, context_side) orelse continue;
        sides[@backingInt(at.side)].wanted[at.line - 1] = true;
    };

    // The old side on a thread of its own where both are coloured.
    const io = r.io;
    var old_side = if (last[0] != 0 and last[1] != 0)
        io.async(colourSide, .{ r.beside(), colouring, request.path, request.old, &sides[0] })
    else
        null;
    // Both are awaited before a cancel returns: each uses the arena of the work.
    var canceled = false;
    if (last[1] != 0) colourSide(r.beside(), colouring, request.path, request.new, &sides[1]) catch {
        canceled = true;
    };
    if (old_side) |*f| f.await(io) catch {
        canceled = true;
    } else if (last[0] != 0) colourSide(r.beside(), colouring, request.path, request.old, &sides[0]) catch {
        canceled = true;
    };
    if (canceled) return error.Canceled;

    const out = try a.alloc(t.DiffHunk, hunks.len);
    for (hunks, out) |hunk, *copy| {
        copy.* = hunk;
        const lines = try a.dupe(t.DiffLine, hunk.lines);
        for (lines) |*line| {
            const at = placeOf(line.*, context_side) orelse continue;
            const side = sides[@backingInt(at.side)];
            // A line of the file other than the diff's, which changed since its patch was read,
            // has no colours.
            const text = side.texts[at.line - 1] orelse continue;
            if (!std.mem.eql(u8, text, std.mem.trimEnd(u8, line.text, "\r"))) continue;
            line.syntax = side.spans[at.line - 1];
        }
        copy.lines = lines;
    }
    return out;
}

/// A side of a diff as it is coloured: for each of its lines up to the last a hunk shows, whether
/// a hunk shows it, and of those that were reached, the line and its spans.
const Coloured = struct {
    wanted: []bool,
    texts: []?[]const u8,
    spans: [][]const t.SyntaxSpan,
};

/// Where the colours of a line come from: the side, and the number of its line there.
fn placeOf(line: t.DiffLine, context_side: Side) ?struct { side: Side, line: u32 } {
    const side: Side = switch (line.kind) {
        .removed => .old,
        .added => .new,
        .context => context_side,
    };
    const number = (if (side == .old) line.oldLine else line.newLine) orelse return null;
    if (number == 0) return null;
    return .{ .side = side, .line = number };
}

/// The spans of each of the `count` lines of `content`, a file's text, by the language of `path`,
/// from its first line on as far as `colouring.budget` allows, in `r.arena`: a line past it,
/// every line of a language not known, and those the tokeniser gives up on have none. Of the
/// file viewer, as a side of a diff is coloured.
pub fn colourText(
    r: *git.Run,
    colouring: Colouring,
    path: []const u8,
    content: []const u8,
    count: usize,
) error{OutOfMemory}![]const []const t.SyntaxSpan {
    const a = r.arena;
    var side: Coloured = .{
        .wanted = try a.alloc(bool, count),
        .texts = try a.alloc(?[]const u8, count),
        .spans = try a.alloc([]const t.SyntaxSpan, count),
    };
    @memset(side.wanted, true);
    @memset(side.texts, null);
    @memset(side.spans, &.{});
    tokenise(r.io, a, colouring, path, content, &side) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        else => {},
    };
    return side.spans;
}

/// Reads the side of `source` and tokenises its lines into `side`, as far as the time allows.
fn colourSide(
    run: git.Run,
    colouring: Colouring,
    path: []const u8,
    source: Source,
    side: *Coloured,
) error{Canceled}!void {
    var r = run;
    const read = contentOf(&r, source) catch |e| switch (e) {
        error.Canceled => return error.Canceled,
        else => return,
    } orelse return;
    tokenise(r.io, r.arena, colouring, path, read, side) catch {};
}

/// The side of `source` up to `syntax_limit`, without the line that limit cuts; null for a side
/// that is no file, no regular file, or whose text is not UTF-8. The text read is validated whole:
/// some milliseconds for a file of 10 MB.
fn contentOf(r: *git.Run, source: Source) !?[]const u8 {
    const read = switch (source) {
        .none => return null,
        .blob => |id| try r.head(&.{ "cat-file", "blob", id }, syntax_limit + 1),
        .tree => |path| read: {
            const cwd = Io.Dir.cwd();
            const stat = try cwd.statFile(r.io, path, .{ .follow_symlinks = false });
            if (stat.kind != .file) return null;
            const file = try cwd.openFile(r.io, path, .{});
            defer file.close(r.io);
            // A byte more, which tells a file longer than the limit.
            const buffer = try r.arena.alloc(u8, @min(stat.size, syntax_limit) + 1);
            break :read buffer[0..try file.readPositionalAll(r.io, buffer, 0)];
        },
    };
    const whole = if (read.len > syntax_limit)
        read[0 .. (std.mem.findScalarLast(u8, read[0..syntax_limit], '\n') orelse return null) + 1]
    else
        read;
    if (!std.unicode.utf8ValidateSlice(whole)) return null;
    return whole;
}

/// Tokenises the runs of lines of `content` that `side` wants, in their order, by the grammar of
/// the language of `path`, for `colouring.budget` at most in all, and keeps each wanted line's
/// text and spans. A run within `sync_reach` lines of where the tokeniser is, the top first, is
/// tokenised on from there; one further is tokenised anew from where `skipToStart` puts it. The
/// lines between are found in one pass over `content`.
fn tokenise(
    io: Io,
    arena: Allocator,
    colouring: Colouring,
    path: []const u8,
    content: []const u8,
    side: *Coloured,
) !void {
    var lines = std.mem.splitScalar(u8, content, '\n');
    const first_line = std.mem.trimEnd(u8, lines.first(), "\r");
    lines.reset();
    const grammar = try colouring.languages.acquireFile(path, first_line) orelse return;
    defer colouring.languages.release(grammar);
    const deadline = Io.Clock.Timestamp.now(io, .awake).addDuration(.{ .raw = colouring.budget, .clock = .awake });
    var tokens: syntax.Lines = .init(colouring.gpa, grammar, .{ .io = io, .at = deadline });
    defer tokens.deinit();
    var spans: std.ArrayList(syntax.Span) = .empty;
    defer spans.deinit(colouring.gpa);
    // The number of the line `lines` gives next, from 0, and the next line wanted.
    var i: usize = 0;
    var want = std.mem.findScalarPos(bool, side.wanted, 0, true) orelse return;
    while (true) {
        if (want - i > sync_reach) {
            i = skipToStart(&lines, i, want);
            tokens.restart();
        }
        while (i <= want) : (i += 1) {
            const line = std.mem.trimEnd(u8, lines.next() orelse return, "\r");
            // The text after the last line break is no line where the file ends with one.
            if (lines.index == null and line.len == 0) return;
            spans.clearRetainingCapacity();
            try tokens.next(line, &spans);
            if (!side.wanted[i]) continue;
            const kept = try arena.alloc(t.SyntaxSpan, spans.items.len);
            for (spans.items, kept) |span, *k|
                k.* = .{ .span = .{ .start = span.start, .end = span.end }, .scope = span.scope };
            side.texts[i] = line;
            side.spans[i] = kept;
        }
        want = std.mem.findScalarPos(bool, side.wanted, i, true) orelse return;
    }
}

/// Moves `lines`, which gives the line numbered `from` next, on to where the tokeniser starts
/// anew for the run whose first line is numbered `first`, past `sync_reach` lines ahead: the
/// first of the `sync_lines` above it that is blank, else the first of them. Returns the number
/// of the line `lines` gives next.
fn skipToStart(lines: *std.mem.SplitIterator(u8, .scalar), from: usize, first: usize) usize {
    var i = from;
    const top = first - sync_lines;
    while (i < top) : (i += 1) _ = lines.next() orelse return i;
    var look = lines.*;
    var blank = i;
    while (blank < first) : (blank += 1) {
        const line = look.next() orelse return i;
        if (std.mem.trim(u8, line, " \t\r").len == 0) break;
    } else return i;
    while (i < blank) : (i += 1) _ = lines.next();
    return i;
}

const testing = std.testing;
const grammars = @import("gitdesk_grammars");

/// A side of `content`, a TypeScript file, coloured for the lines numbered `wanted`, from 0, in
/// `arena`, for `budget` at most.
fn colouredOf(arena: Allocator, budget: Io.Duration, content: []const u8, wanted: []const usize) !Coloured {
    var languages: syntax.Languages = .init(testing.allocator, testing.io, &grammars.entries, grammars.table);
    defer languages.deinit();
    const count = wanted[wanted.len - 1] + 1;
    var side: Coloured = .{
        .wanted = try arena.alloc(bool, count),
        .texts = try arena.alloc(?[]const u8, count),
        .spans = try arena.alloc([]const t.SyntaxSpan, count),
    };
    @memset(side.wanted, false);
    @memset(side.texts, null);
    @memset(side.spans, &.{});
    for (wanted) |i| side.wanted[i] = true;
    const colouring: Colouring = .{ .gpa = testing.allocator, .languages = &languages, .budget = budget };
    tokenise(testing.io, arena, colouring, "a.ts", content, &side) catch |e| switch (e) {
        error.OutOfTime => {},
        else => return e,
    };
    return side;
}

/// Whether the line numbered `i` begins with a keyword.
fn isCode(side: Coloured, i: usize) bool {
    const spans = side.spans[i];
    return spans.len > 0 and spans[0].scope == .keyword and spans[0].span.start == 0;
}

/// Whether the line numbered `i` is a comment whole.
fn isComment(side: Coloured, i: usize) bool {
    const spans = side.spans[i];
    return spans.len == 1 and spans[0].scope == .comment;
}

/// Appends `count` lines of `line`.
fn appendLines(a: Allocator, out: *std.ArrayList(u8), count: usize, line: []const u8) !void {
    for (0..count) |_| {
        try out.appendSlice(a, line);
        try out.append(a, '\n');
    }
}

test "a changed line far past the first MiB is coloured, the tokeniser starting anew near it" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var content: std.ArrayList(u8) = .empty;
    try appendLines(a, &content, 100_000, "const filler = \"some text\";");
    try content.appendSlice(a, "let x = 1;\n");
    try testing.expect(content.items.len > 2 * 1024 * 1024);
    const side = try colouredOf(a, .fromSeconds(60), content.items, &.{100_000});
    try testing.expectEqualStrings("let x = 1;", side.texts[100_000].?);
    try testing.expect(isCode(side, 100_000));
}

test "a run near the top, or near the run before, is tokenised on from there" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var content: std.ArrayList(u8) = .empty;
    // A comment opened on the first line and left open: a run within reach of the top sees it.
    try content.appendSlice(a, "/*\n");
    try appendLines(a, &content, sync_reach, "let x = 1;");
    const near_top = try colouredOf(a, .fromSeconds(60), content.items, &.{sync_reach});
    try testing.expect(isComment(near_top, sync_reach));
    // And a run within reach of the one before, a comment opened between them.
    var runs: std.ArrayList(u8) = .empty;
    try appendLines(a, &runs, 2500, "let x = 1;");
    try runs.appendSlice(a, "/*\n");
    try appendLines(a, &runs, 500, "let x = 1;");
    const near_run = try colouredOf(a, .fromSeconds(60), runs.items, &.{ 2000, 2900 });
    try testing.expect(isCode(near_run, 2000) and isComment(near_run, 2900));
}

test "a run that starts inside a long block comment has the colours of code, its opening not seen" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var content: std.ArrayList(u8) = .empty;
    try content.appendSlice(a, "/*\n");
    try appendLines(a, &content, 3000, "let x = 1;");
    try content.appendSlice(a, "*/\n");
    const side = try colouredOf(a, .fromSeconds(60), content.items, &.{2500});
    try testing.expect(isCode(side, 2500));
}

test "the tokeniser starts anew at the first blank line of the window above a run, else at its top" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var content: std.ArrayList(u8) = .empty;
    const first = 5000;
    const top = first - sync_lines;
    try appendLines(a, &content, top + 30, "x");
    try content.appendSlice(a, " \t\n");
    try appendLines(a, &content, 50, "x");
    try content.appendSlice(a, "\n");
    try appendLines(a, &content, 2 * sync_lines, "x");
    var lines = std.mem.splitScalar(u8, content.items, '\n');
    try testing.expectEqual(top + 30, skipToStart(&lines, 0, first));
    try testing.expectEqualStrings(" \t", lines.next().?);
    // A window with no blank line: its top.
    try testing.expectEqual(top + 100, skipToStart(&lines, top + 31, first + 100));
    try testing.expectEqualStrings("x", lines.next().?);
}

test "the budget is spent on the runs in their order, and a run not reached has no colours" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var content: std.ArrayList(u8) = .empty;
    try appendLines(a, &content, 10_000, "let x = 1;");
    const none = try colouredOf(a, .zero, content.items, &.{ 5000, 9000 });
    try testing.expectEqual(null, none.texts[5000]);
    try testing.expectEqual(null, none.texts[9000]);
}

test "two runs far apart are each tokenised anew" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var content: std.ArrayList(u8) = .empty;
    // A comment left open on the first line and after the first run: each run starts after it.
    try content.appendSlice(a, "/*\n");
    try appendLines(a, &content, 5999, "let x = 1;");
    try content.appendSlice(a, "/*\n");
    try appendLines(a, &content, 9999, "let x = 1;");
    const side = try colouredOf(a, .fromSeconds(60), content.items, &.{ 5000, 5001, 15_000 });
    try testing.expect(isCode(side, 5000) and isCode(side, 5001));
    try testing.expect(isCode(side, 15_000));
}
