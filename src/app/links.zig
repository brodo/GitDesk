//! The links of a commit's message, as the history's details draw its summary and description: what
//! GitHub Desktop's `Tokenizer` links (`app/src/lib/text-token-parser.ts` of `desktop/desktop`),
//! and an issue of the area Issues by its id or its id on a forge, in the forms `git issue` takes
//! (`gh#40`, `#40`, `github:ada/engine#40`). The address of an issue or a person of the hosting
//! service is built from the remote's URL, with no call of the service's API: for a repository on
//! github.com alone, as GitHub Desktop links them for a repository of GitHub alone
//! (docs/decisions.md). The functions of the window are the window's (`core.Window`), which names
//! each.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const t = core.t;
const must = uim.must;
const Window = core.Window;

/// What a link opens: an address of the web, or an issue of the area Issues.
pub const Link = union(enum) {
    web: []const u8,
    issue: t.Issue,
};

/// A part of a text: text, or a link and the words it shows.
pub const Part = struct {
    text: []const u8,
    link: ?Link = null,
};

/// What the links of a text are found against.
pub const Context = struct {
    /// The page of the repository on github.com, "https://github.com/ada/engine": the issues and the
    /// people a text names are of it; null where the repository is not on github.com.
    page: ?[]const u8 = null,
    /// The issues of the area Issues, which a text names by their ids.
    issues: []const t.Issue = &.{},
};

/// The fewest characters of an issue's id a text names it by, with a `#` before them or not: as
/// many as its short id has, as git-native-issuez shortens it.
const shortest_issue_id = 7;

/// The parts of `text`, scanned from its start as GitHub Desktop's `Tokenizer` scans it: at a `#`
/// a number of an issue of the repository's page, at a `@` a person of it, after white space an
/// address of the web, one of an issue of the page shown as its number; and at the start of a word
/// an issue of the area Issues by its id, or by its id on a forge, a `#40` of the default mirror's
/// before one of the page. Allocated in `a`, the text pointing into `text`.
pub fn parts(a: Allocator, text: []const u8, context: Context) []const Part {
    var out: std.ArrayList(Part) = .empty;
    // Where the text that is not a link starts.
    var plain: usize = 0;
    var at: usize = 0;
    while (at < text.len) {
        // The character before, of the text that is not a link: none right after a link.
        const before: ?u8 = if (at > plain) text[at - 1] else null;
        const found = switch (text[at]) {
            '#' => defaultIssue(text, at, before, context.issues) orelse
                if (context.page) |page| hostedIssue(a, text, at, page) else null,
            '@' => if (context.page != null) person(a, text, at, before) else null,
            'h' => address(a, text, at, before, context.page),
            else => null,
        } orelse forgeIssue(text, at, before, context.issues) orelse localIssue(text, at, before, context.issues);
        const link = found orelse {
            at += 1;
            continue;
        };
        if (at > plain) must(out.append(a, .{ .text = text[plain..at] }));
        must(out.append(a, link.part));
        at = link.end;
        plain = at;
    }
    if (text.len > plain) must(out.append(a, .{ .text = text[plain..] }));
    return out.items;
}

/// A link found at a place of a text, and where the text after it starts.
const Found = struct { part: Part, end: usize };

/// An issue a text names, and where the text after its name starts.
pub const NamedIssue = struct { issue: t.Issue, end: usize };

/// The issue of `issues` that the word at `at` of `text` names, as `parts` finds one of the area
/// Issues, `before` the character before it: by its number on the default mirror's forge (`#40`),
/// by its id on a forge (`gh#40`) or by its id (`#2c41cac`); null where it names none, or several.
pub fn issueAt(text: []const u8, at: usize, before: ?u8, issues: []const t.Issue) ?NamedIssue {
    const found = defaultIssue(text, at, before, issues) orelse forgeIssue(text, at, before, issues) orelse
        localIssue(text, at, before, issues) orelse return null;
    return .{ .issue = found.part.link.?.issue, .end = found.end };
}

/// Where the word that starts at `at` ends: at the next space or line break after it, else at the
/// end of the text.
fn endOfWord(text: []const u8, at: usize) usize {
    for (text[at + 1 ..], at + 1..) |c, place| if (c == ' ' or c == '\n') return place;
    return text.len;
}

/// The end of the word that starts at `at` without a `)`, then a `.`, then a `,` at its end, each
/// where it has one: a number in parentheses, as GitHub's squash and merge writes it, at the end of
/// a sentence, or in a list.
fn trimmedEnd(text: []const u8, at: usize) usize {
    var end = endOfWord(text, at);
    for (").,") |c| if (end > at and text[end - 1] == c) {
        end -= 1;
    };
    return end;
}

/// `#123` at `at`, an issue of the repository on its page, `page/issues/123`.
fn hostedIssue(a: Allocator, text: []const u8, at: usize, page: []const u8) ?Found {
    const end = trimmedEnd(text, at);
    const word = text[at..end];
    if (word.len < 2) return null;
    for (word[1..]) |c| if (!std.ascii.isDigit(c)) return null;
    const number = std.fmt.parseInt(u64, word[1..], 10) catch return null;
    const url = must(std.fmt.allocPrint(a, "{s}/issues/{d}", .{ page, number }));
    return .{ .part = .{ .text = word, .link = .{ .web = url } }, .end = end };
}

/// `@ada` at `at`, after white space or at the start, the person's page on github.com.
fn person(a: Allocator, text: []const u8, at: usize, before: ?u8) ?Found {
    if (before) |c| if (!std.ascii.isWhitespace(c)) return null;
    var end = endOfWord(text, at);
    if (text[end - 1] == '!' or text[end - 1] == ',') end -= 1;
    const word = text[at..end];
    if (word.len < 2) return null;
    for (word[1..]) |c| if (!std.ascii.isAlphanumeric(c) and c != '-') return null;
    const url = must(std.fmt.allocPrint(a, "https://github.com/{s}", .{word[1..]}));
    return .{ .part = .{ .text = word, .link = .{ .web = url } }, .end = end };
}

/// An address of the web at `at`, after white space or at the start: `http://` or `https://` and
/// the rest of the word. One of an issue of `page` shows as the issue's number.
fn address(a: Allocator, text: []const u8, at: usize, before: ?u8, page: ?[]const u8) ?Found {
    if (before) |c| if (!std.ascii.isWhitespace(c)) return null;
    const end = endOfWord(text, at);
    const word = text[at..end];
    const scheme = if (std.mem.startsWith(u8, word, "https://"))
        "https://".len
    else if (std.mem.startsWith(u8, word, "http://"))
        "http://".len
    else
        return null;
    if (word.len == scheme) return null;
    const shown = if (page) |repository| issueNumber(a, word, repository) orelse word else word;
    return .{ .part = .{ .text = shown, .link = .{ .web = word } }, .end = end };
}

/// `#123` of an address of an issue of `page`, `page/issues/123…`, whatever the case of its
/// letters; null for another address.
fn issueNumber(a: Allocator, url: []const u8, page: []const u8) ?[]const u8 {
    const issues = must(std.fmt.allocPrint(a, "{s}/issues/", .{page}));
    if (!std.ascii.startsWithIgnoreCase(url, issues)) return null;
    // The first `/issues/` and the digits after it, as GitHub Desktop's `/\/issues\/(\d+)/`.
    const from = (std.mem.find(u8, url, "/issues/") orelse return null) + "/issues/".len;
    var end = from;
    while (end < url.len and std.ascii.isDigit(url[end])) end += 1;
    if (end == from) return null;
    return must(std.fmt.allocPrint(a, "#{s}", .{url[from..end]}));
}

/// Whether a word starts after `before`, the character before: none, or one that is no letter, no
/// digit, no `-` and no `#`.
pub fn startsWord(before: ?u8) bool {
    const c = before orelse return true;
    return !std.ascii.isAlphanumeric(c) and c != '-' and c != '#';
}

/// A number after a `#`, and what is before it: `gh#40`.
const Numbered = struct { prefix: []const u8, number: u64 };

/// The number after the last `#` of `word`, and what is before it; null where no digits follow it.
fn numbered(word: []const u8) ?Numbered {
    const hash = std.mem.findScalarLast(u8, word, '#') orelse return null;
    const digits = word[hash + 1 ..];
    if (digits.len == 0) return null;
    for (digits) |c| if (!std.ascii.isDigit(c)) return null;
    return .{ .prefix = word[0..hash], .number = std.fmt.parseInt(u64, digits, 10) catch return null };
}

/// `word`, which ends at `end`, as the link of the one issue of `issues` that `names` holds of with
/// `context`; null where it holds of none, or of several.
fn oneIssue(word: []const u8, end: usize, issues: []const t.Issue, context: anytype, names: anytype) ?Found {
    var named: ?t.Issue = null;
    for (issues) |issue| if (names(context, issue)) {
        if (named != null) return null;
        named = issue;
    };
    return .{ .part = .{ .text = word, .link = .{ .issue = named orelse return null } }, .end = end };
}

/// `#40` at `at`, at the start of a word: the issue of `issues` with that number on the default
/// mirror's forge, as `git issue` takes it, where one has it.
fn defaultIssue(text: []const u8, at: usize, before: ?u8, issues: []const t.Issue) ?Found {
    if (!startsWord(before)) return null;
    const end = trimmedEnd(text, at);
    const word = text[at..end];
    const id = numbered(word) orelse return null;
    if (id.prefix.len != 0) return null;
    return oneIssue(word, end, issues, id.number, struct {
        fn names(number: u64, issue: t.Issue) bool {
            return issue.number == number;
        }
    }.names);
}

/// A forge id of an issue of `issues` at `at`, at the start of a word, as `git issue` takes it:
/// `gh#40`, by the name or the alias of a mirror, whatever the case of its letters, or
/// `github:ada/engine#40`, a `Provider-ID` of its history, the owner and the name of one of GitHub
/// whatever their case, as github.com takes them.
fn forgeIssue(text: []const u8, at: usize, before: ?u8, issues: []const t.Issue) ?Found {
    if (issues.len == 0 or !startsWord(before)) return null;
    const end = trimmedEnd(text, at);
    const word = text[at..end];
    const id = numbered(word) orelse return null;
    if (id.prefix.len == 0) return null;
    if (std.mem.findScalar(u8, id.prefix, ':') != null) return oneIssue(word, end, issues, id, struct {
        fn names(of: Numbered, issue: t.Issue) bool {
            const github = std.ascii.startsWithIgnoreCase(of.prefix, "github:");
            for (issue.providerIds) |provider_id| {
                const own = numbered(provider_id) orelse continue;
                if (own.number != of.number) continue;
                if (if (github)
                    std.ascii.eqlIgnoreCase(own.prefix, of.prefix)
                else
                    std.mem.eql(u8, own.prefix, of.prefix)) return true;
            }
            return false;
        }
    }.names);
    return oneIssue(word, end, issues, id, struct {
        fn names(of: Numbered, issue: t.Issue) bool {
            for (issue.forgeIds) |forge_id| {
                if (forge_id.number != of.number) continue;
                const label = of.prefix;
                if (std.ascii.eqlIgnoreCase(forge_id.mirror, label) or std.ascii.eqlIgnoreCase(forge_id.label, label))
                    return true;
            }
            return false;
        }
    }.names);
}

/// An id of an issue of `issues` at `at`, at the start of a word, with a `#` before it or not: as
/// many characters of the id as its short id has, or more, which name one issue, whatever the
/// case of its letters.
fn localIssue(text: []const u8, at: usize, before: ?u8, issues: []const t.Issue) ?Found {
    if (issues.len == 0 or !startsWord(before)) return null;
    const end = trimmedEnd(text, at);
    const word = text[at..end];
    const id = if (word.len != 0 and word[0] == '#') word[1..] else word;
    if (id.len < shortest_issue_id) return null;
    for (id) |c| if (!std.ascii.isHex(c) and c != '-') return null;
    return oneIssue(word, end, issues, id, struct {
        fn names(prefix: []const u8, issue: t.Issue) bool {
            return std.ascii.startsWithIgnoreCase(issue.id, prefix);
        }
    }.names);
}

// ---- the commits that name an issue ----

/// What a search of the history finds the texts that name an issue by (`t.IssueCommitsRequest`).
pub const Searched = struct { prefix: []const u8, numbers: []const u64 };

/// What every text that names `issue` as a link holds, which a search of the history finds such a
/// text by: the first characters of its id, as `localIssue` takes them, and the numbers of its
/// forge ids, each after a `#` (`gh#40`, `#40`, `github:ada/engine#40`), each once. Allocated in
/// `a`.
pub fn searchedBy(a: Allocator, issue: t.Issue) Searched {
    var numbers: std.ArrayList(u64) = .empty;
    const add = struct {
        fn add(arena: Allocator, list: *std.ArrayList(u64), number: u64) void {
            if (std.mem.findScalar(u64, list.items, number) == null) must(list.append(arena, number));
        }
    }.add;
    if (issue.number) |number| add(a, &numbers, number);
    for (issue.forgeIds) |forge_id| add(a, &numbers, forge_id.number);
    for (issue.providerIds) |provider_id| if (numbered(provider_id)) |own| add(a, &numbers, own.number);
    return .{ .prefix = issue.id[0..@min(issue.id.len, shortest_issue_id)], .numbers = numbers.items };
}

/// Whether `text` names the issue `id` by a link, as `parts` finds them against `context`.
pub fn namesIssue(a: Allocator, text: []const u8, context: Context, id: []const u8) bool {
    for (parts(a, text, context)) |part| if (part.link) |link| switch (link) {
        .issue => |issue| if (std.mem.eql(u8, issue.id, id)) return true,
        .web => {},
    };
    return false;
}

// ---- the issues a commit closes ----

/// The words that close the issue whose reference follows them, whatever the case of their
/// letters: GitHub's closing keywords, which git-native-issuez's mirror reads too.
const closing_words = [_][]const u8{
    "close", "closes", "closed", "fix", "fixes", "fixed", "resolve", "resolves", "resolved",
};

/// The open issues `text` closes, as `parts` finds its links against `context`, each once, in the
/// order of the text: each named by a link that has a `#` (`#40`, `gh#40`, `#2c41cac`), right
/// after a closing word that starts a word, a `:` after it or not, and spaces or tabs, as GitHub
/// reads "Closes #10" and "Fixes: #10". One word closes one issue: "Fixes #1, fixes #2". A link
/// of an issue that is closed, and a word before no link of an issue, close nothing. Allocated in
/// `a`.
pub fn closedIssues(a: Allocator, text: []const u8, context: Context) []const t.Issue {
    var out: std.ArrayList(t.Issue) = .empty;
    var before: []const u8 = "";
    for (parts(a, text, context)) |part| {
        const preceded = before;
        before = if (part.link == null) part.text else "";
        const link = part.link orelse continue;
        const issue = switch (link) {
            .issue => |issue| issue,
            .web => continue,
        };
        if (issue.state != .open or std.mem.findScalar(u8, part.text, '#') == null) continue;
        if (!endsWithClosingWord(preceded)) continue;
        const again = for (out.items) |closed| {
            if (std.mem.eql(u8, closed.id, issue.id)) break true;
        } else false;
        if (!again) must(out.append(a, issue));
    }
    return out.items;
}

/// Whether `text` ends with a closing word that starts a word, a `:` after it or not, and one
/// space or tab or more.
pub fn endsWithClosingWord(text: []const u8) bool {
    var end = text.len;
    while (end > 0 and (text[end - 1] == ' ' or text[end - 1] == '\t')) end -= 1;
    if (end == text.len) return false;
    if (end > 0 and text[end - 1] == ':') end -= 1;
    var start = end;
    while (start > 0 and std.ascii.isAlphabetic(text[start - 1])) start -= 1;
    if (start > 0 and std.ascii.isAlphanumeric(text[start - 1])) return false;
    const word = text[start..end];
    for (closing_words) |closing| if (std.ascii.eqlIgnoreCase(word, closing)) return true;
    return false;
}

// ---- the repository's page ----

/// The page of the repository on github.com, "https://github.com/ada/engine", from the URL of its
/// remote `upstream`, of which a fork is, where it is on github.com, else of its default remote,
/// `origin` or else the first, as GitHub Desktop's `findDefaultRemote` names it; null where that
/// is not on github.com. GitHub Desktop links the issues of the repository a fork is of, which it
/// asks GitHub's API for, and finds its remote by the name `upstream`.
pub fn repositoryPage(a: Allocator, remotes: []const t.RemoteInfo) ?[]const u8 {
    for (remotes) |remote| if (std.mem.eql(u8, remote.name, "upstream")) {
        if (pageOf(a, remote.url orelse break)) |page| return page;
    };
    for (remotes) |remote| if (std.mem.eql(u8, remote.name, "origin")) return pageOf(a, remote.url orelse return null);
    if (remotes.len == 0) return null;
    return pageOf(a, remotes[0].url orelse return null);
}

/// The page on github.com of the repository at `url`, as GitHub Desktop's `parseRemote` reads a
/// URL; null for one of another host, or that names no owner and name.
fn pageOf(a: Allocator, url: []const u8) ?[]const u8 {
    const remote = parseRemote(url) orelse return null;
    if (!std.ascii.eqlIgnoreCase(remote.host, "github.com")) return null;
    return must(std.fmt.allocPrint(a, "https://github.com/{s}/{s}", .{ remote.owner, remote.name }));
}

const Remote = struct { host: []const u8, owner: []const u8, name: []const u8 };

/// The host, the owner and the name of a repository's URL, in the forms GitHub Desktop's
/// `remoteRegexes` read: `https://[user@]host/owner/name`, `git@host:owner/name`,
/// `git:host/owner/name` and `ssh://git@host/owner/name`, each with a `.git` or a `/` after it or
/// not.
fn parseRemote(url: []const u8) ?Remote {
    for ([_][]const u8{ "https://", "http://" }) |scheme| if (std.mem.startsWith(u8, url, scheme)) {
        var rest = url[scheme.len..];
        if (std.mem.findScalarLast(u8, rest, '@')) |at| if (at != 0) {
            rest = rest[at + 1 ..];
        };
        return split(withoutEnd(rest, true));
    };
    if (std.mem.startsWith(u8, url, "git@")) {
        const rest = withoutEnd(url["git@".len..], false);
        const colon = std.mem.findScalarLast(u8, rest, ':') orelse return null;
        const path = rest[colon + 1 ..];
        const slash = std.mem.findScalar(u8, path, '/') orelse return null;
        if (colon == 0 or slash == 0 or slash + 1 == path.len) return null;
        if (std.mem.findScalarPos(u8, path, slash + 1, '/') != null) return null;
        return .{ .host = rest[0..colon], .owner = path[0..slash], .name = path[slash + 1 ..] };
    }
    for ([_][]const u8{ "ssh://git@", "git:" }) |start| if (std.mem.startsWith(u8, url, start)) {
        return split(withoutEnd(url[start.len..], false));
    };
    return null;
}

/// `path` without a `/` or a `.git` at its end, or a `.git/` where `slash_after_git`.
fn withoutEnd(path: []const u8, slash_after_git: bool) []const u8 {
    if (slash_after_git and std.mem.endsWith(u8, path, ".git/")) return path[0 .. path.len - ".git/".len];
    if (std.mem.endsWith(u8, path, "/")) return path[0 .. path.len - 1];
    if (std.mem.endsWith(u8, path, ".git")) return path[0 .. path.len - ".git".len];
    return path;
}

/// `host/owner/name`, the host as long as it can be: the owner and the name are the last two parts.
fn split(path: []const u8) ?Remote {
    const last = std.mem.findScalarLast(u8, path, '/') orelse return null;
    const second = std.mem.findScalarLast(u8, path[0..last], '/') orelse return null;
    if (second == 0 or second + 1 == last or last + 1 == path.len) return null;
    return .{ .host = path[0..second], .owner = path[second + 1 .. last], .name = path[last + 1 ..] };
}

// ---- of the window ----

/// What the links of the window's commits are found against: the page of its repository on
/// github.com, and the issues read of its working tree, none while View hides the Issues.
pub fn linkContext(a: Allocator, app: *const Window) Context {
    const read = if (app.shared.shows(.issues)) app.issues.get() else null;
    return .{
        .page = repositoryPage(a, app.st().remotes),
        .issues = if (read) |issues| issues.issues else &.{},
    };
}

/// The parts of `text` as the details draw them: a link's help is the address it opens, or the
/// title of the issue it selects.
pub fn messageParts(a: Allocator, text: []const u8, context: Context) []const t.MessagePart {
    const found = parts(a, text, context);
    const out = must(a.alloc(t.MessagePart, found.len));
    for (out, found) |*part, f| part.* = if (f.link) |link| switch (link) {
        .web => |url| .{ .text = f.text, .link = .web, .help = url },
        .issue => |issue| .{ .text = f.text, .link = .issue, .help = issue.title },
    } else .{ .text = f.text };
    return out;
}

/// The link `choice` names of the one commit the history shows; null where it names no link.
pub fn linkOf(a: Allocator, app: *const Window, choice: t.MessageLinkChoice) ?Link {
    if (!app.showsSelectedCommits()) return null;
    const picked = app.selection.commits.get() orelse return null;
    if (picked.len != 1) return null;
    const commit = app.commitOf(picked[0]) orelse return null;
    const text = switch (choice.message) {
        .summary => commit.summary,
        .description => commit.description orelse return null,
    };
    const found = parts(a, text, linkContext(a, app));
    if (choice.part >= found.len) return null;
    return found[choice.part].link;
}

// ---- tests ----

const testing = std.testing;

/// The parts of `text` as "text" and "[shown](address)" or "[shown](issue id)", one after another.
fn render(a: Allocator, text: []const u8, context: Context) ![]const u8 {
    var out: std.Io.Writer.Allocating = .init(a);
    for (parts(a, text, context)) |part| {
        const link = part.link orelse {
            try out.writer.writeAll(part.text);
            continue;
        };
        switch (link) {
            .web => |url| try out.writer.print("[{s}]({s})", .{ part.text, url }),
            .issue => |issue| try out.writer.print("[{s}](issue {s})", .{ part.text, issue.id }),
        }
    }
    return out.written();
}

const ada_engine = "https://github.com/ada/engine";

test "an issue's number is a link of the repository on github.com, as GitHub Desktop links it" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const on: Context = .{ .page = ada_engine };
    try testing.expectEqualStrings(
        "Fix it ([#12](https://github.com/ada/engine/issues/12))",
        try render(a, "Fix it (#12)", on),
    );
    try testing.expectEqualStrings(
        "[#1](https://github.com/ada/engine/issues/1), [#2](https://github.com/ada/engine/issues/2).",
        try render(a, "#1, #2.", on),
    );
    // A `#` and other characters is no number; GitHub Desktop looks at no character before it.
    try testing.expectEqualStrings("#12a #", try render(a, "#12a #", on));
    try testing.expectEqualStrings("x[#3](https://github.com/ada/engine/issues/3)", try render(a, "x#3", on));
    // Of a repository not on github.com, nothing but an address is a link.
    try testing.expectEqualStrings("Fix #12 @ada", try render(a, "Fix #12 @ada", .{}));
}

test "a person is a link after white space, an address after white space, of an issue shown as its number" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const on: Context = .{ .page = ada_engine };
    try testing.expectEqualStrings(
        "Thanks [@grace-h](https://github.com/grace-h)!\nada@example.com",
        try render(a, "Thanks @grace-h!\nada@example.com", on),
    );
    try testing.expectEqualStrings(
        "See [#7](https://GitHub.com/ada/engine/issues/7#top) and " ++
            "[http://example.com/a,](http://example.com/a,) not xhttp://b",
        // GitHub Desktop takes the comma after an address into it.
        try render(a, "See https://GitHub.com/ada/engine/issues/7#top and http://example.com/a, not xhttp://b", on),
    );
    // Without a page the address shows whole.
    try testing.expectEqualStrings(
        "[https://github.com/ada/engine/issues/7](https://github.com/ada/engine/issues/7)",
        try render(a, "https://github.com/ada/engine/issues/7", .{}),
    );
    try testing.expectEqualStrings("https:// alone", try render(a, "https:// alone", on));
}

test "an id of an issue of the area Issues is a link where it names one issue" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const author: t.Author = .{ .name = "Ada", .email = "ada@example.com", .time = 0, .offset = 0 };
    const issue: t.Issue = .{ .id = "", .shortId = "", .title = "", .state = .open, .author = author };
    var issues = [_]t.Issue{ issue, issue, issue };
    issues[0].id = "2c41cac0-0000-4000-8000-000000000001";
    issues[1].id = "1234567a-0000-4000-8000-000000000002";
    issues[2].id = "1234567b-0000-4000-8000-000000000003";
    const local: Context = .{ .issues = &issues };
    try testing.expectEqualStrings(
        "Build [2c41cac](issue 2c41cac0-0000-4000-8000-000000000001), " ++
            "([#2C41CAC](issue 2c41cac0-0000-4000-8000-000000000001)) and",
        try render(a, "Build 2c41cac, (#2C41CAC) and", local),
    );
    // Fewer characters than a short id, two issues named, or a word that goes on, name none.
    const none = "2c41ca 1234567 x2c41cac 2c41cacz";
    try testing.expectEqualStrings(none, try render(a, none, local));
    try testing.expectEqualStrings(
        "[1234567a](issue 1234567a-0000-4000-8000-000000000002)",
        try render(a, "1234567a", local),
    );
    // `#` and digits on github.com is the hosting service's issue, as GitHub Desktop has it.
    try testing.expectEqualStrings(
        "[#1234567](https://github.com/ada/engine/issues/1234567)",
        try render(a, "#1234567", .{ .page = ada_engine, .issues = &issues }),
    );
}

test "an issue's id on a forge is a link where it names one issue, `#40` of the default mirror's first" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const author: t.Author = .{ .name = "Ada", .email = "ada@example.com", .time = 0, .offset = 0 };
    const issue: t.Issue = .{ .id = "", .shortId = "", .title = "", .state = .open, .author = author };
    var issues = [_]t.Issue{ issue, issue, issue };
    issues[0].id = "a0000000-0000-4000-8000-000000000001";
    issues[0].forgeIds = &.{
        .{ .mirror = "github", .label = "gh", .number = 40 },
        .{ .mirror = "codeberg", .label = "codeberg", .number = 7 },
    };
    issues[0].number = 40;
    issues[0].providerIds = &.{ "github:ada/engine#40", "forgejo:ada/engine#7" };
    issues[1].id = "b0000000-0000-4000-8000-000000000002";
    issues[1].forgeIds = &.{.{ .mirror = "codeberg", .label = "codeberg", .number = 40 }};
    issues[1].providerIds = &.{"forgejo:ada/engine#40"};
    issues[2].id = "c0000000-0000-4000-8000-000000000003";
    issues[2].forgeIds = &.{.{ .mirror = "codeberg", .label = "codeberg", .number = 7 }};
    const first = "(issue a0000000-0000-4000-8000-000000000001)";
    const second = "(issue b0000000-0000-4000-8000-000000000002)";
    const both: Context = .{ .page = ada_engine, .issues = &issues };
    try testing.expectEqualStrings(
        "[gh#40]" ++ first ++ ", [GitHub#40]" ++ first ++ " ([#40]" ++ first ++ ") [codeberg#40]" ++ second ++ ".",
        try render(a, "gh#40, GitHub#40 (#40) codeberg#40.", both),
    );
    const local: Context = .{ .issues = &issues };
    try testing.expectEqualStrings(
        "[github:ADA/Engine#40]" ++ first ++ " [forgejo:ada/engine#40]" ++ second ++ " forgejo:Ada/engine#40",
        try render(a, "github:ADA/Engine#40 forgejo:ada/engine#40 forgejo:Ada/engine#40", local),
    );
    // A number of two issues, of none, or of a mirror no issue is on names none, nor does a word
    // that goes on.
    const none = "codeberg#7 gl#40 #41 x#40 gh#40a";
    try testing.expectEqualStrings(none, try render(a, none, local));
    try testing.expectEqualStrings("[#40]" ++ first, try render(a, "#40", local));
    // A `#` and a number that names none stays the link of the page, as GitHub Desktop links it.
    try testing.expectEqualStrings(
        "x[#40](https://github.com/ada/engine/issues/40) [#41](https://github.com/ada/engine/issues/41)",
        try render(a, "x#40 #41", both),
    );
}

test "a text names an issue where a link of it selects that issue, and holds what it is searched by" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const author: t.Author = .{ .name = "Ada", .email = "ada@example.com", .time = 0, .offset = 0 };
    const issue: t.Issue = .{ .id = "", .shortId = "", .title = "", .state = .open, .author = author };
    var issues = [_]t.Issue{ issue, issue };
    issues[0].id = "a0000000-0000-4000-8000-000000000001";
    issues[0].forgeIds = &.{.{ .mirror = "github", .label = "gh", .number = 40 }};
    issues[0].number = 40;
    issues[0].providerIds = &.{ "github:ada/engine#40", "forgejo:ada/engine#7" };
    issues[1].id = "b0000000-0000-4000-8000-000000000002";
    const first = issues[0].id;
    const context: Context = .{ .page = ada_engine, .issues = &issues };
    for ([_][]const u8{ "Fix it (#40)", "gh#40", "github:ada/engine#40", "A0000000 done", "#040" }) |text| {
        try testing.expect(namesIssue(a, text, context, first));
    }
    // Another issue, a number that goes on, and a number of the page that names none of the area.
    for ([_][]const u8{ "b0000000", "#400", "gh#40a", "#41" }) |text| {
        try testing.expect(!namesIssue(a, text, context, first));
    }
    const searched = searchedBy(a, issues[0]);
    try testing.expectEqualStrings("a000000", searched.prefix);
    try testing.expectEqualSlices(u64, &.{ 40, 7 }, searched.numbers);
    try testing.expectEqual(0, searchedBy(a, issues[1]).numbers.len);
}

test "a closing word right before a link of an open issue with a `#` closes it, one word each" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const author: t.Author = .{ .name = "Ada", .email = "ada@example.com", .time = 0, .offset = 0 };
    const issue: t.Issue = .{ .id = "", .shortId = "", .title = "", .state = .open, .author = author };
    var issues = [_]t.Issue{ issue, issue, issue };
    issues[0].id = "a0000000-0000-4000-8000-000000000001";
    issues[0].forgeIds = &.{.{ .mirror = "github", .label = "gh", .number = 40 }};
    issues[0].number = 40;
    issues[1].id = "2c41cac0-0000-4000-8000-000000000002";
    issues[2].id = "c0000000-0000-4000-8000-000000000003";
    issues[2].number = 41;
    issues[2].state = .closed;
    const context: Context = .{ .page = ada_engine, .issues = &issues };
    const ids = struct {
        fn of(arena_of: Allocator, text: []const u8, in: Context) ![]const u8 {
            var out: std.Io.Writer.Allocating = .init(arena_of);
            for (closedIssues(arena_of, text, in)) |closed| try out.writer.print("{s} ", .{closed.id[0..1]});
            return out.written();
        }
    }.of;
    for ([_][]const u8{
        "Closes #40",             "fixes gh#40.", "RESOLVED: #40",       "Fixed\t#040",
        "Take it, close #40 now", "(fix #40)",    "Resolves  GitHub#40",
    }) |text| try testing.expectEqualStrings("a ", try ids(a, text, context));
    try testing.expectEqualStrings("a 2 ", try ids(a, "Fixes #40, resolves #2c41cac and fixes #40", context));
    // A mention, a word that goes on or is part of one, a word for each issue but the first, a
    // closed issue, an id without a `#`, a number of none of the area, and a line between.
    for ([_][]const u8{
        "See #40",   "Fixing #40", "Unfixed #40", "Fixes #40a",      "Closes #41", "Fixes 2c41cac",
        "Fixes #99", "Fixes\n#40", "Fixes x #40", "prefix-fixes#40",
    }) |text| try testing.expectEqualStrings("", try ids(a, text, context));
    try testing.expectEqualStrings("2 ", try ids(a, "Fixes #2c41cac #40", context));
}

test "the repository's page is of upstream, else of origin or the first remote, on github.com" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_][]const u8{
        "https://github.com/ada/engine.git",
        "https://token@github.com/ada/engine/",
        "http://github.com/ada/engine.git/",
        "git@github.com:ada/engine.git",
        "git@GitHub.com:ada/engine",
        "ssh://git@github.com/ada/engine.git",
        "git:github.com/ada/engine",
    }) |url| try testing.expectEqualStrings(ada_engine, repositoryPage(a, &.{.{ .name = "origin", .url = url }}).?);
    for ([_][]const u8{
        "https://gitlab.com/ada/engine.git",
        "https://github.com/engine.git",
        "git@github.com:engine.git",
        "/Users/ada/engine",
        "file:///Users/ada/engine",
    }) |url| try testing.expectEqual(null, repositoryPage(a, &.{.{ .name = "origin", .url = url }}));
    const fork = [_]t.RemoteInfo{
        .{ .name = "mine", .url = "https://github.com/grace/x.git" },
        .{ .name = "origin", .url = "https://github.com/grace/engine.git" },
        .{ .name = "upstream", .url = "https://github.com/ada/engine.git" },
    };
    try testing.expectEqualStrings(ada_engine, repositoryPage(a, &fork).?);
    try testing.expectEqualStrings("https://github.com/grace/engine", repositoryPage(a, fork[0..2]).?);
    try testing.expectEqualStrings("https://github.com/grace/x", repositoryPage(a, fork[0..1]).?);
    try testing.expectEqual(null, repositoryPage(a, &.{}));
}
