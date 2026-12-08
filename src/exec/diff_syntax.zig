//! The colours of a diff's lines by their language: the old and the new file read, each its first
//! MiB, tokenised on a thread each from the first line to the last a hunk shows of it, for a time
//! at most, and each line of a hunk given the spans of its line of the file, as GitHub Desktop
//! picks the side (`getLineFilters` of `app/src/ui/diff/syntax-highlighting/index.ts`)
//! (docs/adr/0288-the-diff-is-coloured-by-its-language.md, decision 1).

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const t = @import("gitdesk_machine").types;
const syntax = @import("gitdesk_syntax");
const git = @import("git.zig");

/// How much of each file is read and coloured: its first MiB, as GitHub Desktop reads it
/// (`MaxHighlightContentLength`). A line past it, and the line it cuts, have no colours.
pub const syntax_limit = 1024 * 1024;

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
/// its first MiB, not UTF-8 or that the tokeniser gives up on leaves its lines without spans: no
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

/// The spans of each of the `count` lines of `content`, a file's text of `syntax_limit` bytes at
/// most, by the language of `path`, as far as `colouring.budget` allows, in `r.arena`: a line past
/// it, every line of a language not known, and those the tokeniser gives up on have none. Of the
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

/// The first MiB of the side of `source`, without the line it cuts; null for a side that is no
/// file, no regular file, or whose text is not UTF-8.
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
            const buffer = try r.arena.alloc(u8, syntax_limit + 1);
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

/// Tokenises the lines of `content` up to the last `side` wants, by the grammar of the language
/// of `path`, for `colouring.budget` at most, and keeps each wanted line's text and spans.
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
    for (side.wanted, 0..) |wanted, i| {
        const line = std.mem.trimEnd(u8, lines.next() orelse return, "\r");
        // The text after the last line break is no line where the file ends with one.
        if (lines.index == null and line.len == 0) return;
        spans.clearRetainingCapacity();
        try tokens.next(line, &spans);
        if (!wanted) continue;
        const kept = try arena.alloc(t.SyntaxSpan, spans.items.len);
        for (spans.items, kept) |span, *k|
            k.* = .{ .span = .{ .start = span.start, .end = span.end }, .scope = span.scope };
        side.texts[i] = line;
        side.spans[i] = kept;
    }
}
