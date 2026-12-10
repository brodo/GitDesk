//! A commit's message as the history's details draw it (`t.MessagePart`): the addresses and the
//! issues it links (`links.zig`), and the people, the commits and the files it names, as an issue's
//! text as read names them (`references.zig`), against what the window read, with no call of git.
//! A message is no Markdown: a path is a whole word, with no code span. A click on a part sends
//! the history's action of it: `commit.link.open`, `commit.link.issue`, `history.author`,
//! `commit.link.commit`, `commit.link.path` (docs/decisions.md). The functions of the window are
//! the window's (`core.Window`), which names each.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const links = @import("links.zig");
const references = @import("references.zig");
const t = core.t;
const must = uim.must;
const Window = core.Window;

/// A part of a message: text, a link, or a reference to a person, a commit or a file.
pub const Part = struct {
    text: []const u8,
    /// An address of the web, or an issue of the area Issues; null for text and a reference.
    link: ?links.Link = null,
    /// What the part names otherwise, and what a click sends: the person's e-mail address, the
    /// commit's sha, the file's path.
    reference: t.ReferenceKind = .none,
    refersTo: []const u8 = "",
};

/// The parts of `text`: its links as `links.parts` finds them against `context`, a person of the
/// repository's page whose login `k` holds as that person, and in the text between them the
/// people, the commits and the files `k` knows (`references.messageAt`). Allocated in `a`, the
/// text pointing into `text`.
pub fn parts(a: Allocator, text: []const u8, context: links.Context, k: references.Known) []const Part {
    var out: std.ArrayList(Part) = .empty;
    // The last character of the part before.
    var before: ?u8 = null;
    for (links.parts(a, text, context)) |part| {
        defer before = part.text[part.text.len - 1];
        const link = part.link orelse {
            cut(a, &out, part.text, before, k);
            continue;
        };
        const email = if (link == .web) references.personNamed(part.text, k) else null;
        must(out.append(a, if (email) |to|
            .{ .text = part.text, .reference = .person, .refersTo = to }
        else
            .{ .text = part.text, .link = link }));
    }
    return out.items;
}

/// `text`, which follows `before`, cut at each person, commit and file it names, onto `out`.
fn cut(a: Allocator, out: *std.ArrayList(Part), text: []const u8, before: ?u8, k: references.Known) void {
    var plain: usize = 0;
    var at: usize = 0;
    while (at < text.len) {
        const found = references.messageAt(text, at, if (at > 0) text[at - 1] else before, k) orelse {
            at += 1;
            continue;
        };
        if (at > plain) must(out.append(a, .{ .text = text[plain..at] }));
        must(out.append(a, .{ .text = text[at..found.end], .reference = found.kind, .refersTo = found.to }));
        at = found.end;
        plain = at;
    }
    if (text.len > plain) must(out.append(a, .{ .text = text[plain..] }));
}

/// The parts of `text` as the details draw them: an address's help is the address, an issue's its
/// title, a person's their e-mail address and a commit's its summary.
pub fn messageParts(a: Allocator, text: []const u8, context: links.Context, k: references.Known) []const t.MessagePart {
    const found = parts(a, text, context, k);
    const out = must(a.alloc(t.MessagePart, found.len));
    for (out, found) |*part, f| part.* = if (f.link) |link| switch (link) {
        .web => |url| .{ .text = f.text, .link = url, .help = url },
        .issue => |issue| .{ .text = f.text, .reference = .issue, .refersTo = issue.id, .help = issue.title },
    } else .{
        .text = f.text,
        .reference = f.reference,
        .refersTo = f.refersTo,
        .help = switch (f.reference) {
            .person => f.refersTo,
            .commit => summaryOf(k, f.refersTo),
            .none, .issue, .path => null,
        },
    };
    return out;
}

/// The summary of the commit `sha` of those `k` knows.
fn summaryOf(k: references.Known, sha: []const u8) ?[]const u8 {
    for (k.commits) |list| for (list) |c| if (std.mem.eql(u8, c.sha, sha)) return c.summary;
    return null;
}

// ---- of the window ----

/// What the window knows that a message names: the issues and the logins read while View shows
/// the Issues, the commits of the history loaded and those of the status, HEAD's files as the
/// window read them last (`FilesArea.head`, which the area Issues and the area Files read) and the
/// changes of the status. Allocated in `a`.
pub fn known(a: Allocator, app: *const Window, context: links.Context) references.Known {
    const read = if (app.shared.shows(.issues)) app.issues.get() else null;
    return .{
        .issues = context.issues,
        .logins = if (read) |issues| issues.logins else &.{},
        .commits = must(a.dupe([]const t.CommitInfo, &.{ app.loadedCommits(), app.st().commits })),
        .tree = app.headTree(),
        .changes = app.st().changes,
    };
}

/// The parts of `text` as the details of the window's history draw them.
pub fn detailParts(a: Allocator, app: *const Window, text: []const u8) []const t.MessagePart {
    const context = links.linkContext(a, app);
    return messageParts(a, text, context, known(a, app, context));
}

/// The one commit the history shows; null where it shows none, or several.
fn shownCommit(app: *const Window) ?t.CommitInfo {
    if (!app.showsSelectedCommits()) return null;
    const picked = app.selection.commits.get() orelse return null;
    if (picked.len != 1) return null;
    return app.commitOf(picked[0]);
}

/// The parts of the field `field` of the one commit the history shows; none where it shows none.
fn shownParts(a: Allocator, app: *const Window, field: t.MessageField) []const Part {
    const commit = shownCommit(app) orelse return &.{};
    const text = switch (field) {
        .summary => commit.summary,
        .description => commit.description orelse return &.{},
    };
    const context = links.linkContext(a, app);
    return parts(a, text, context, known(a, app, context));
}

/// The link `choice` names of the one commit the history shows; null where it names no link.
pub fn linkOf(a: Allocator, app: *const Window, choice: t.MessageLinkChoice) ?links.Link {
    const found = shownParts(a, app, choice.message);
    if (choice.part >= found.len) return null;
    return found[choice.part].link;
}

/// Whether the message of the one commit the history shows names `to` as `kind` says: a person, a
/// commit or a file.
pub fn refersTo(a: Allocator, app: *const Window, kind: t.ReferenceKind, to: []const u8) bool {
    for ([_]t.MessageField{ .summary, .description }) |field| for (shownParts(a, app, field)) |part| {
        if (part.reference == kind and std.mem.eql(u8, part.refersTo, to)) return true;
    };
    return false;
}

// ---- tests ----

const testing = std.testing;

const commits = [_]t.CommitInfo{
    .{ .sha = "b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6e7f8a9b0c1", .summary = "One", .pushed = true, .tags = &.{} },
    .{ .sha = "a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6e7f8a9b0", .summary = "Two", .pushed = true, .tags = &.{} },
};

const test_known: references.Known = .{
    .logins = &.{.{ .email = "grace@users.noreply.github.com", .login = "grace" }},
    .commits = &.{&commits},
    .tree = &.{ .{ .path = "README" }, .{ .path = "src/app.zig" }, .{ .path = "vendor/lib", .kind = .submodule } },
    .changes = &.{ .{ .path = "notes.txt", .kind = .modified }, .{ .path = "new.txt", .kind = .untracked } },
};

/// The parts of `text` as "text", "[shown](web address)", "[shown](kind to)", one after another.
fn render(a: Allocator, text: []const u8, context: links.Context) ![]const u8 {
    var out: std.Io.Writer.Allocating = .init(a);
    for (parts(a, text, context, test_known)) |part| {
        if (part.link) |link| switch (link) {
            .web => |url| try out.writer.print("[{s}](web {s})", .{ part.text, url }),
            .issue => |issue| try out.writer.print("[{s}](issue {s})", .{ part.text, issue.id }),
        } else if (part.reference != .none) {
            try out.writer.print("[{s}]({t} {s})", .{ part.text, part.reference, part.refersTo });
        } else try out.writer.writeAll(part.text);
    }
    return out.written();
}

test "a message names the people, commits and files the window knows, as an issue's text does" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try testing.expectEqualStrings(
        "Thanks [@grace](person grace@users.noreply.github.com), since [b2c3d4e](commit " ++ commits[0].sha ++
            ") [README](path README) and ([src/app.zig](path src/app.zig)).",
        try render(a, "Thanks @grace, since b2c3d4e README and (src/app.zig).", .{}),
    );
    // A person of the repository's page whose login is known is the person; another, its page.
    try testing.expectEqualStrings(
        "[@grace](person grace@users.noreply.github.com)! [@ada](web https://github.com/ada)",
        try render(a, "@grace! @ada", .{ .page = "https://github.com/x/y" }),
    );
}

test "a path is a whole word of a file the window knows, before what closes a sentence" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try testing.expectEqualStrings(
        "In [notes.txt](path notes.txt), '[README](path README)': \"[src/app.zig](path src/app.zig)\"?",
        try render(a, "In notes.txt, 'README': \"src/app.zig\"?", .{}),
    );
    // A folder, a part of a path, a path with more after it, a submodule, a new file, a word that
    // goes on, and a word of another case name no file.
    const none = "src app.zig ./src/app.zig src/app.zig:12 vendor/lib new.txt READMEs readme x/README";
    try testing.expectEqualStrings(none, try render(a, none, .{}));
}

test "an address stays an address, and a path within it names nothing" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try testing.expectEqualStrings(
        "See [https://example.com/README](web https://example.com/README) [README](path README)",
        try render(a, "See https://example.com/README README", .{}),
    );
}
