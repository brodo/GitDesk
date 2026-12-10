//! What an issue's text as it is read refers to: an issue, a person, a file of the repository and a
//! commit, in the forms completion inserts them in (`completion.zig`) and a person types by hand,
//! each where the core knows what it names, as GitHub links `#id`, `@login` and a sha it finds in a
//! text only where they name an issue, a user and a commit of the repository (docs/decisions.md).
//! The model of an issue's detail names each in the runs of its document
//! (docs/adr/0303-an-issues-text-is-a-document-read-from-markdown.md), which a click on one sends
//! the Issues view's action of: `issue.select`, `history.author`, `issue.path.show`,
//! `issue.commit.select`. A document read to be edited or written names none, and what is written
//! back is as it was. A commit's message names them by the same rules, a path as a whole word
//! (`messageAt`, `message.zig`).

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const links = @import("links.zig");
const t = core.t;
const must = uim.must;

/// What the references of a text are found against: what the window read, with no call of git.
pub const Known = struct {
    /// The issues of the area Issues, which `#40`, `gh#40` and `#2c41cac` name.
    issues: []const t.Issue = &.{},
    /// The logins on the default mirror's forge of the people the issues name, which `@ada`
    /// names.
    logins: []const t.Login = &.{},
    /// Lists of the commits the window read, which a sha names by its first 7 characters or more.
    commits: []const []const t.CommitInfo = &.{},
    /// The files of HEAD's tree, as the window read it last (`FilesArea.head`); none where it read
    /// none.
    tree: []const t.TreeEntry = &.{},
    /// The changes the status lists, those of a file HEAD has (modified or deleted) among them.
    changes: []const t.Change = &.{},
};

/// The fewest characters of a commit's sha a text names it by, as git shortens one.
const shortest_sha = 7;

/// The document `document` with what each of its runs refers to: a run that holds a reference
/// cut where it starts and ends, its styles kept, and the reference's run naming its kind and what
/// a click sends. A code block and an opaque block are their source, and a link stays a link.
/// Allocated in `a`, the texts pointing into `document`'s.
pub fn named(a: Allocator, document: t.Document, k: Known) t.Document {
    const blocks = must(a.dupe(t.Block, document.blocks));
    for (blocks) |*block| switch (block.kind) {
        .codeBlock, .@"opaque" => {},
        else => block.runs = runsNamed(a, block.runs, k),
    };
    return .{ .blocks = blocks };
}

/// Whether `document` holds a reference of `kind` to `to`, as `named` finds them against `k`.
pub fn refersTo(a: Allocator, document: t.Document, k: Known, kind: t.ReferenceKind, to: []const u8) bool {
    for (named(a, document, k).blocks) |block| for (block.runs) |run| {
        if (run.reference == kind and std.mem.eql(u8, run.refersTo, to)) return true;
    };
    return false;
}

/// The runs of a block with their references, as `named` finds them.
fn runsNamed(a: Allocator, runs: []const t.Run, k: Known) []const t.Run {
    var out: std.ArrayList(t.Run) = .empty;
    // The character before the run, the last of the one before it within the block.
    var before: ?u8 = null;
    for (runs) |run| {
        defer if (run.text.len != 0) {
            before = run.text[run.text.len - 1];
        };
        if (run.link.len != 0) {
            must(out.append(a, run));
        } else if (run.code) {
            var with = run;
            if (knowsPath(k, run.text)) {
                with.reference = .path;
                with.refersTo = run.text;
            }
            must(out.append(a, with));
        } else {
            cut(a, &out, run, before, k);
        }
    }
    return out.items;
}

/// A reference found at a place of a text: its kind, what a click sends, and where it ends.
pub const Found = struct { kind: t.ReferenceKind, to: []const u8, end: usize };

/// `run` cut at each reference its text holds, each piece with its styles, onto `out`.
fn cut(a: Allocator, out: *std.ArrayList(t.Run), run: t.Run, before_run: ?u8, k: Known) void {
    const text = run.text;
    var plain: usize = 0;
    var at: usize = 0;
    while (at < text.len) {
        const before: ?u8 = if (at > 0) text[at - 1] else before_run;
        const found = referenceAt(text, at, before, k) orelse {
            at += 1;
            continue;
        };
        if (at > plain) must(out.append(a, piece(run, text[plain..at], .none, "")));
        must(out.append(a, piece(run, text[at..found.end], found.kind, found.to)));
        at = found.end;
        plain = at;
    }
    if (text.len > plain or text.len == 0) must(out.append(a, piece(run, text[plain..], .none, "")));
}

/// `run`'s styles with the text `text`, which refers to `to` as `kind` says.
fn piece(run: t.Run, text: []const u8, kind: t.ReferenceKind, to: []const u8) t.Run {
    var out = run;
    out.text = text;
    out.reference = kind;
    out.refersTo = to;
    return out;
}

/// The reference that starts at `at` of `text`, `before` the character before it: an issue, as a
/// commit's message names one (`links.issueAt`), a person by `@login`, a commit by its sha. An id
/// that is both an issue's and a commit's is the issue's, as a commit's message takes it.
fn referenceAt(text: []const u8, at: usize, before: ?u8, k: Known) ?Found {
    if (links.issueAt(text, at, before, k.issues)) |found|
        return .{ .kind = .issue, .to = found.issue.id, .end = found.end };
    if (!links.startsWord(before)) return null;
    if (text[at] == '@') return person(text, at, k.logins);
    return commit(text, at, k.commits);
}

/// The person, the commit or the file that starts at `at` of a commit's message, `before` the
/// character before it, which `message.zig` finds the issues and the addresses of first: a person
/// and a commit as an issue's text names them, a path as `messagePath` finds it.
pub fn messageAt(text: []const u8, at: usize, before: ?u8, k: Known) ?Found {
    if (links.startsWord(before)) {
        if (text[at] == '@') return person(text, at, k.logins);
        if (commit(text, at, k.commits)) |found| return found;
    }
    return messagePath(text, at, before, k);
}

/// The e-mail address of the person whose login `text` is whole, `@ada`; null for none known.
pub fn personNamed(text: []const u8, k: Known) ?[]const u8 {
    if (text.len == 0 or text[0] != '@') return null;
    const found = person(text, 0, k.logins) orelse return null;
    return if (found.end == text.len) found.to else null;
}

/// What may open a word of a commit's message that is a path, and close it.
const opening = "([{<'\"`";
const closing = ".,:;!?)]}>'\"`";

/// A path at `at` of a commit's message, which is no Markdown and so has no code span: a whole
/// word, after the start of the text, white space or one of `opening`, that `knowsPath` knows, its
/// end the next white space or the end of the text, without what of `closing` ends it. A word is a
/// path only where it is all of a file's path: `README` where HEAD's top folder has a file of that
/// name, never `src`, a folder, nor `app.zig` of `src/app.zig`, nor `src/app.zig:12`.
fn messagePath(text: []const u8, at: usize, before: ?u8, k: Known) ?Found {
    if (before) |c| if (!std.ascii.isWhitespace(c) and std.mem.findScalar(u8, opening, c) == null) return null;
    var end = at;
    while (end < text.len and !std.ascii.isWhitespace(text[end])) end += 1;
    while (end > at) : (end -= 1) {
        if (knowsPath(k, text[at..end])) return .{ .kind = .path, .to = text[at..end], .end = end };
        if (std.mem.findScalar(u8, closing, text[end - 1]) == null) return null;
    }
    return null;
}

/// `@ada` at `at`: the person whose login on the default mirror's forge it is, whatever the case of
/// its letters, by their e-mail address. A login is letters, digits and `-`, as GitHub's; one
/// followed by a `@` or by a `.` and a letter is part of an e-mail address.
fn person(text: []const u8, at: usize, logins: []const t.Login) ?Found {
    const end = wordEnd(text, at + 1, isLoginCharacter);
    if (end == at + 1 or goesOn(text, end)) return null;
    const login = text[at + 1 .. end];
    for (logins) |l| if (std.ascii.eqlIgnoreCase(l.login, login))
        return .{ .kind = .person, .to = l.email, .end = end };
    return null;
}

/// A sha at `at`, 7 to 40 hexadecimal digits that end the word: the one commit of those known whose
/// sha starts with them, whatever their case.
fn commit(text: []const u8, at: usize, lists: []const []const t.CommitInfo) ?Found {
    const end = wordEnd(text, at, std.ascii.isHex);
    const length = end - at;
    if (length < shortest_sha or length > 40 or goesOn(text, end)) return null;
    const typed = text[at..end];
    var sha: ?[]const u8 = null;
    for (lists) |list| for (list) |c| if (std.ascii.startsWithIgnoreCase(c.sha, typed)) {
        if (sha) |one| if (!std.mem.eql(u8, one, c.sha)) return null;
        sha = c.sha;
    };
    return .{ .kind = .commit, .to = sha orelse return null, .end = end };
}

/// Where the characters of `text` from `from` that `takes` takes end.
fn wordEnd(text: []const u8, from: usize, comptime takes: fn (u8) bool) usize {
    var end = from;
    while (end < text.len and takes(text[end])) end += 1;
    return end;
}

fn isLoginCharacter(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '-';
}

/// Whether the word goes on at `end`: a letter, a digit, a `_`, a `@`, or a `.` or `/` before a
/// letter or a digit, as in an address, a path or a name of a file.
fn goesOn(text: []const u8, end: usize) bool {
    if (end >= text.len) return false;
    const c = text[end];
    if (std.ascii.isAlphanumeric(c) or c == '_' or c == '@') return true;
    const next_is_word = end + 1 < text.len and std.ascii.isAlphanumeric(text[end + 1]);
    return (c == '.' or c == '/') and next_is_word;
}

/// Whether `path` is a file of the repository the window knows: of HEAD's tree as the window read
/// it last, as the area Issues or the area Files showed (`FilesArea.head`), or a change of the
/// status of a file HEAD has.
pub fn knowsPath(k: Known, path: []const u8) bool {
    if (path.len == 0) return false;
    for (k.tree) |entry| if (std.mem.eql(u8, entry.path, path)) return entry.kind != .submodule;
    for (k.changes) |change| if (std.mem.eql(u8, change.path, path))
        return change.kind == .modified or change.kind == .deleted;
    return false;
}

// ---- tests ----

const testing = std.testing;

const ada_id = "f0400000-0000-4000-8000-000000000040";
const plain_id = "c1000000-0000-4000-8000-000000000001";

const test_issues = [_]t.Issue{
    .{
        .id = ada_id,
        .shortId = "f040000",
        .forgeIds = &.{.{ .mirror = "github", .label = "gh", .number = 40 }},
        .number = 40,
        .title = "The diff compares by words",
        .state = .open,
        .author = .{ .name = "Ada", .email = "ada@example.com", .time = 0 },
    },
    .{
        .id = plain_id,
        .shortId = "c100000",
        .title = "Completion",
        .state = .closed,
        .author = .{ .name = "Ada", .email = "ada@example.com", .time = 0 },
    },
};

const test_commits = [_]t.CommitInfo{
    .{ .sha = "b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6e7f8a9b0c1", .summary = "One", .pushed = true, .tags = &.{} },
    .{ .sha = "b2c3d4e9999999999999999999999999999999ff", .summary = "Two", .pushed = true, .tags = &.{} },
    .{ .sha = "a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6e7f8a9b0", .summary = "Three", .pushed = true, .tags = &.{} },
};

const test_known: Known = .{
    .issues = &test_issues,
    .logins = &.{.{ .email = "grace@users.noreply.github.com", .login = "grace" }},
    .commits = &.{&test_commits},
    .tree = &.{ .{ .path = "src/app.zig" }, .{ .path = "vendor/lib", .kind = .submodule } },
    .changes = &.{
        .{ .path = "notes.txt", .kind = .modified },
        .{ .path = "new.txt", .kind = .untracked },
        .{ .path = "added.txt", .kind = .added },
    },
};

/// The runs of the one paragraph `runs` makes, named against `test_known`.
fn namedRuns(a: Allocator, runs: []const t.Run) []const t.Run {
    const document: t.Document = .{ .blocks = &.{.{ .kind = .paragraph, .runs = runs }} };
    return named(a, document, test_known).blocks[0].runs;
}

/// That `runs` are the texts `texts`, each with the reference `kinds` gives it and what `tos` says.
fn expectRuns(
    runs: []const t.Run,
    texts: []const []const u8,
    kinds: []const t.ReferenceKind,
    tos: []const []const u8,
) !void {
    try testing.expectEqual(texts.len, runs.len);
    for (runs, texts, kinds, tos) |run, text, kind, to| {
        try testing.expectEqualStrings(text, run.text);
        try testing.expectEqual(kind, run.reference);
        try testing.expectEqualStrings(to, run.refersTo);
    }
}

test "an issue is named by its number on the default forge, its forge id and its id, a known one alone" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try expectRuns(
        namedRuns(a, &.{.{ .text = "See #40, gh#40 and #c100000." }}),
        &.{ "See ", "#40", ", ", "gh#40", " and ", "#c100000", "." },
        &.{ .none, .issue, .none, .issue, .none, .issue, .none },
        &.{ "", ada_id, "", ada_id, "", plain_id, "" },
    );
    // A number no issue has, an id of none, a mirror of none, and a `#` within a word.
    try expectRuns(
        namedRuns(a, &.{.{ .text = "#41 #fffffff gl#40 x#40" }}),
        &.{"#41 #fffffff gl#40 x#40"},
        &.{.none},
        &.{""},
    );
}

test "a person is named by a login of the default forge, whatever its case, and not within an address" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try expectRuns(
        namedRuns(a, &.{.{ .text = "Thanks @Grace!" }}),
        &.{ "Thanks ", "@Grace", "!" },
        &.{ .none, .person, .none },
        &.{ "", "grace@users.noreply.github.com", "" },
    );
    for ([_][]const u8{ "@ada", "mail@grace", "@grace@example.com", "@grace.example", "@gracey", "@" }) |text| {
        try expectRuns(namedRuns(a, &.{.{ .text = text }}), &.{text}, &.{.none}, &.{""});
    }
}

test "a commit is named by 7 to 40 characters of its sha that name one known commit alone" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try expectRuns(
        namedRuns(a, &.{.{ .text = "Since A1B2C3D, as b2c3d4e5f6 says" }}),
        &.{ "Since ", "A1B2C3D", ", as ", "b2c3d4e5f6", " says" },
        &.{ .none, .commit, .none, .commit, .none },
        &.{ "", test_commits[2].sha, "", test_commits[0].sha, "" },
    );
    // Two commits start so; too short; none known; within a word, a name or a path.
    const refused = [_][]const u8{
        "b2c3d4e", "a1b2c3", "ffffffff", "xa1b2c3d4", "a1b2c3d4x", "a1b2c3d4.txt", "a1b2c3d4/x",
    };
    for (refused) |text| try expectRuns(namedRuns(a, &.{.{ .text = text }}), &.{text}, &.{.none}, &.{""});
    // 41 characters are no sha.
    const long = "a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6e7f8a9b0a";
    try expectRuns(namedRuns(a, &.{.{ .text = long }}), &.{long}, &.{.none}, &.{""});
}

test "a path is code whose whole text is a file of HEAD's tree or a change of a file HEAD has" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try expectRuns(
        namedRuns(a, &.{ .{ .text = "In " }, .{ .text = "src/app.zig", .code = true }, .{ .text = " and " }, .{
            .text = "notes.txt",
            .code = true,
        } }),
        &.{ "In ", "src/app.zig", " and ", "notes.txt" },
        &.{ .none, .path, .none, .path },
        &.{ "", "src/app.zig", "", "notes.txt" },
    );
    // A file of none, a new one, a submodule, a part of a path, and a path that is no code.
    for ([_][]const u8{ "src/gone.zig", "new.txt", "added.txt", "vendor/lib", "src", " src/app.zig" }) |text| {
        try expectRuns(namedRuns(a, &.{.{ .text = text, .code = true }}), &.{text}, &.{.none}, &.{""});
    }
    try expectRuns(namedRuns(a, &.{.{ .text = "src/app.zig" }}), &.{"src/app.zig"}, &.{.none}, &.{""});
}

test "a reference keeps its run's styles, a link stays a link, and code and opaque blocks their source" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const runs = namedRuns(a, &.{
        .{ .text = "Bold #40", .bold = true },
        .{ .text = "#40", .link = "https://example.com" },
        .{ .text = "#40" },
    });
    // After a link, `#40` starts no word: its `0` goes before it.
    try expectRuns(
        runs,
        &.{ "Bold ", "#40", "#40", "#40" },
        &.{ .none, .issue, .none, .none },
        &.{ "", ada_id, "", "" },
    );
    try testing.expect(runs[0].bold and runs[1].bold and !runs[3].bold);
    try testing.expectEqualStrings("https://example.com", runs[2].link);
    const document: t.Document = .{ .blocks = &.{
        .{ .kind = .codeBlock, .runs = &.{.{ .text = "#40" }} },
        .{ .kind = .@"opaque", .runs = &.{.{ .text = "#40 <b>" }} },
        .{ .kind = .heading, .level = 2, .runs = &.{.{ .text = "#40" }} },
        .{ .kind = .paragraph },
    } };
    const out = named(a, document, test_known);
    try testing.expectEqual(t.ReferenceKind.none, out.blocks[0].runs[0].reference);
    try testing.expectEqual(t.ReferenceKind.none, out.blocks[1].runs[0].reference);
    try testing.expectEqual(t.ReferenceKind.issue, out.blocks[2].runs[0].reference);
    try testing.expectEqual(0, out.blocks[3].runs.len);
}

test "a document whose runs are named holds a reference to what they name, and to nothing else" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const runs: []const t.Run = &.{.{ .text = "a1b2c3d4 by @grace" }};
    const document: t.Document = .{ .blocks = &.{.{ .kind = .paragraph, .runs = runs }} };
    try testing.expect(refersTo(a, document, test_known, .commit, test_commits[2].sha));
    try testing.expect(refersTo(a, document, test_known, .person, "grace@users.noreply.github.com"));
    try testing.expect(!refersTo(a, document, test_known, .commit, test_commits[0].sha));
    try testing.expect(!refersTo(a, document, test_known, .issue, ada_id));
}
