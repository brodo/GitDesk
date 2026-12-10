//! What the commit form and the fields of an issue's text complete as they are typed in: after a
//! `#` an issue of the area Issues, after `c:` a commit of the current branch, after `\` a changed
//! file, in an issue's text any file of HEAD's tree or changed, and in an issue's text after `@` a
//! person, each where a word starts, as GitHub Desktop
//! takes `#` and `@` (`issues-autocompletion-provider.tsx` and `user-autocompletion-provider.tsx`
//! of `desktop/desktop`) and Tower `c:` and `\` (docs/decisions.md). A path is inserted in an
//! issue's text as a code span, which its Markdown keeps byte for byte, whatever spaces, `_` or
//! `*` the path holds, and in a commit's message, which is no Markdown, as it is. A person is
//! mentioned in an issue's text, whose `@login` git-native-issuez mirrors, and not in a commit's
//! message, where GitHub Desktop's commit form lists people too. The commit form lists
//! the closing words Tower completes, "Closes #", before the issues after a `#` that starts one. The
//! shell reports the text of the field before its caret, of an issue's text, a document, the text
//! before it within its block; the core lists what completes the word at
//! its end, the closest first, as `fuzzy` ranks it, and what each row inserts in place of the word,
//! its trigger with it. The functions of the window are the window's (`core.Window`), which names
//! each.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const t = core.t;
const M = core.M;
const must = uim.must;
const fuzzy = @import("fuzzy.zig");
const texts = @import("texts.zig");
const links = @import("links.zig");
const Window = core.Window;

/// What the shell reported last of a field that completes a word, and the form of the view it is
/// in, whose model lists what completes it.
pub const Completing = struct {
    form: M.Form,
    at: t.CompletionAt,
};

/// The most rows a list holds, as GitHub Desktop's `DefaultMaxHits`.
const most = 25;

/// What starts a word that is completed, and what it completes.
const triggers = [_]struct { []const u8, t.CompletionKind }{
    .{ "#", .issue },
    .{ "c:", .commit },
    .{ "\\", .file },
    .{ "@", .person },
};

/// Whether a field of `form` completes a word of `kind`: the commit form no person, the fields of an
/// issue's text no closing word.
fn takes(form: M.Form, kind: t.CompletionKind) bool {
    return switch (kind) {
        .issue, .commit, .file => true,
        .keyword => form == .CommitMessageForm,
        .person => form != .CommitMessageForm,
    };
}

/// The closing words the commit form completes after `#`, as Tower's help lists them: only a
/// commit closes an issue (`links.closedIssues`).
const closing = [_][]const u8{ "Resolves", "Closes", "Fixes" };

/// What the fields of `form` say of the prefixes they complete: the triggers they take, in their
/// order.
pub fn help(comptime form: M.Form) t.CompletionHelp {
    return comptime said: {
        var prefixes: []const []const u8 = &.{};
        var kinds: []const t.CompletionKind = &.{};
        for (triggers) |trigger| if (takes(form, trigger[1])) {
            prefixes = prefixes ++ .{trigger[0]};
            kinds = kinds ++ .{trigger[1]};
        };
        break :said texts.completionHelp(prefixes, kinds, takes(form, .keyword), if (anyFile(form)) .any else .changed);
    };
}

/// Whether a field of `form` completes any file of the repository after `\`, as an issue's text
/// may name one, and not the changed files alone, which the commit form completes.
fn anyFile(form: M.Form) bool {
    return form != .CommitMessageForm;
}

/// The word at the end of a text, which starts with a trigger.
const Word = struct {
    kind: t.CompletionKind,
    /// The word, its trigger with it, which a row replaces.
    whole: []const u8,
    /// What is typed after the trigger.
    typed: []const u8,
};

/// The word at the end of `before` where it starts with a trigger; null for another. A word starts
/// at the start of the text, of a line, or after a space or a tab, as GitHub Desktop's expression
/// of an issue takes it.
fn wordAt(before: []const u8) ?Word {
    const start = if (std.mem.findLastAny(u8, before, " \t\r\n")) |at| at + 1 else 0;
    const word = before[start..];
    for (triggers) |trigger| if (std.mem.startsWith(u8, word, trigger[0])) {
        return .{ .kind = trigger[1], .whole = word, .typed = word[trigger[0].len..] };
    };
    return null;
}

/// The list a field of `form` shows under its caret: what completes the word being typed where the
/// shell last reported the caret. Null while none shows: the list was closed, the caret is in a
/// field of another form, or of none of `form`, the field no longer holds what the shell reported,
/// as after a commit, the word starts with no trigger the field takes, or nothing completes it.
/// Allocated in `a`.
pub fn completion(a: Allocator, app: *const Window, comptime form: M.Form) ?t.Completion {
    const completing = app.completing.get() orelse return null;
    if (completing.form != form) return null;
    const at = completing.at;
    const values = app.forms.get(form) orelse return null;
    const holds = switch (at.completionField) {
        inline else => |field| if (@hasField(M.FieldsOf(form), @tagName(field)))
            holdsBefore(@field(values, @tagName(field)), at.beforeCaret)
        else
            return null,
    };
    if (!holds) return null;
    const word = wordAt(at.beforeCaret) orelse return null;
    if (!takes(form, word.kind)) return null;
    const items = switch (word.kind) {
        .issue => if (takes(form, .keyword)) closingFirst(
            a,
            at.beforeCaret[0 .. at.beforeCaret.len - word.whole.len],
            word.typed,
            issues(a, app, word.typed),
        ) else issues(a, app, word.typed),
        .commit => commits(a, app, word.typed),
        // A path is inserted in an issue's text as code; a commit's message is no Markdown.
        .file => files(a, app.st().changes, if (anyFile(form)) app.headTree() else &.{}, word.typed, anyFile(form)),
        .person => people(a, app, word.typed),
        .keyword => unreachable,
    };
    if (items.len == 0) return null;
    return .{ .completionField = at.completionField, .word = word.whole, .items = items };
}

/// Whether a field still holds what the shell reported before the caret: a text starts with it,
/// and of a document, whose shell reports the text before the caret within its block, a block's
/// text does (docs/adr/0303-an-issues-text-is-a-document-read-from-markdown.md).
fn holdsBefore(field: anytype, before: []const u8) bool {
    if (@TypeOf(field) == ?[]const u8) return std.mem.startsWith(u8, field orelse "", before);
    const document: t.Document = field orelse .{};
    if (document.blocks.len == 0) return before.len == 0;
    for (document.blocks) |block| if (startsWith(block.runs, before)) return true;
    return false;
}

/// Whether the text of `runs`, one after another, starts with `before`.
fn startsWith(runs: []const t.Run, before: []const u8) bool {
    var rest = before;
    for (runs) |run| {
        const n = @min(run.text.len, rest.len);
        if (!std.mem.eql(u8, run.text[0..n], rest[0..n])) return false;
        rest = rest[n..];
        if (rest.len == 0) return true;
    }
    return rest.len == 0;
}

/// A row and how close it is to what was typed.
const Ranked = struct {
    score: fuzzy.Score,
    item: t.CompletionItem,

    fn closer(_: void, x: Ranked, y: Ranked) bool {
        return x.score.closer(y.score);
    }
};

/// The rows of `ranked`, the closest first, those as close as each other in their order, `most` of
/// them at most.
fn closest(a: Allocator, ranked: []Ranked) []const t.CompletionItem {
    std.mem.sort(Ranked, ranked, {}, Ranked.closer);
    const out = must(a.alloc(t.CompletionItem, @min(ranked.len, most)));
    for (out, ranked[0..out.len]) |*item, r| item.* = r.item;
    return out;
}

/// The closer of two scores, either of which may be none.
fn closer(x: ?fuzzy.Score, y: ?fuzzy.Score) ?fuzzy.Score {
    const one = x orelse return y;
    const other = y orelse return one;
    return if (other.closer(one)) other else one;
}

/// The issues of the area Issues, in the list's order, by what is typed: the start of the number on
/// the default mirror's forge or of the id, else the title as `fuzzy` ranks it. Each inserts what a
/// commit's message links it by (`links.zig`): its number on the default mirror's forge (`#40`),
/// else its id on its first forge (`gh#40`), else its short id after a `#`.
fn issues(a: Allocator, app: *const Window, typed: []const u8) []const t.CompletionItem {
    const read = app.issues.get() orelse return &.{};
    var ranked: std.ArrayList(Ranked) = .empty;
    for (read.issues) |issue| {
        const number: ?[]const u8 = if (issue.number) |n| must(a.print("{d}", .{n})) else null;
        const by_id = typed.len != 0 and (std.ascii.startsWithIgnoreCase(issue.id, typed) or
            if (number) |n| std.mem.startsWith(u8, n, typed) else false);
        const score = closer(if (by_id) .{ .tier = .prefix } else null, fuzzy.score(issue.title, typed)) orelse
            continue;
        const insert = if (number) |n|
            must(a.print("#{s}", .{n}))
        else if (issue.forgeIds.len != 0)
            must(a.print("{s}#{d}", .{ issue.forgeIds[0].label, issue.forgeIds[0].number }))
        else
            must(a.print("#{s}", .{issue.shortId}));
        const item: t.CompletionItem = .{ .kind = .issue, .insert = insert, .detail = issue.title };
        must(ranked.append(a, .{ .score = score, .item = item }));
    }
    return closest(a, ranked.items);
}

/// The closing words that start with what is typed after a `#`, two letters or more whatever their
/// case, as GitDesk takes Tower's "Closes #", before `found`, the issues, `most` rows at most;
/// `found` alone after a closing word, `preceding`. A row inserts the word and a `#`, no space
/// after, so the issues list at once; the `#` asked for, a summary that starts "Fix the build" lists
/// no word.
fn closingFirst(
    a: Allocator,
    preceding: []const u8,
    typed: []const u8,
    found: []const t.CompletionItem,
) []const t.CompletionItem {
    if (typed.len < 2 or links.endsWithClosingWord(preceding)) return found;
    var out: std.ArrayList(t.CompletionItem) = .empty;
    for (closing) |word| if (std.ascii.startsWithIgnoreCase(word, typed)) must(out.append(a, .{
        .kind = .keyword,
        .insert = must(a.print("{s} #", .{word})),
        .detail = texts.closing_detail,
        .spaced = false,
    }));
    if (out.items.len == 0) return found;
    must(out.appendSlice(a, found));
    return out.items[0..@min(out.items.len, most)];
}

/// The commits of the current branch the status read, newest first, by what is typed: the start of
/// the sha, else the summary as `fuzzy` ranks it. Each inserts its short sha.
fn commits(a: Allocator, app: *const Window, typed: []const u8) []const t.CompletionItem {
    var ranked: std.ArrayList(Ranked) = .empty;
    for (app.st().commits) |commit| {
        const by_sha = typed.len != 0 and std.ascii.startsWithIgnoreCase(commit.sha, typed);
        const score = closer(if (by_sha) .{ .tier = .prefix } else null, fuzzy.score(commit.summary, typed)) orelse
            continue;
        must(ranked.append(a, .{ .score = score, .item = .{
            .kind = .commit,
            .insert = texts.shortSha(commit.sha),
            .detail = commit.summary,
        } }));
    }
    return closest(a, ranked.items);
}

/// The changed files of the working tree, in the list's order, then the files of `tree` none of
/// them is, in theirs, by what is typed: the path as `fuzzy` ranks it, a changed file first of
/// those as close. Each inserts its path, as code where `code`.
fn files(
    a: Allocator,
    changes: []const t.Change,
    tree: []const t.TreeEntry,
    typed: []const u8,
    code: bool,
) []const t.CompletionItem {
    var changed: std.StringHashMapUnmanaged(void) = .empty;
    var ranked: std.ArrayList(Ranked) = .empty;
    for (changes) |change| {
        must(changed.put(a, change.path, {}));
        const score = fuzzy.score(change.path, typed) orelse continue;
        const item: t.CompletionItem = .{ .kind = .file, .insert = change.path, .detail = "", .code = code };
        must(ranked.append(a, .{ .score = score, .item = item }));
    }
    for (tree) |entry| {
        // A submodule is no file an issue's text refers to (`references.knowsPath`).
        if (entry.kind == .submodule or changed.contains(entry.path)) continue;
        const score = fuzzy.score(entry.path, typed) orelse continue;
        const item: t.CompletionItem = .{ .kind = .file, .insert = entry.path, .detail = "", .code = code };
        must(ranked.append(a, .{ .score = score, .item = item }));
    }
    return closest(a, ranked.items);
}

/// A person an issue or a commit names.
const Person = struct {
    /// Empty where only an assignment names them, by e-mail alone.
    name: []const u8,
    email: []const u8,

    /// By name, else by e-mail, whatever the case.
    fn before(_: void, x: Person, y: Person) bool {
        return std.ascii.lessThanIgnoreCase(x.sortKey(), y.sortKey());
    }

    fn sortKey(p: Person) []const u8 {
        return if (p.name.len != 0) p.name else p.email;
    }
};

/// The people the issues and the history name: the issues' authors, assignees and the authors of
/// their comments, then the authors of the commits of the current branch the status read, each
/// e-mail once whatever its case, with the first name given for it; by what is typed, their name,
/// e-mail or login as `fuzzy` ranks them, those as close as each other by name, as GitHub Desktop
/// orders those by login. Each inserts what git-native-issuez mentions them by, their login on the
/// default mirror's forge after a `@` (`@ada`), else, as the mirror writes a person who has none
/// there, their name, else their e-mail address: a `@` and a word of GitDesk's making would mention
/// another on the forge. Its detail is what the insert doesn't say.
fn people(a: Allocator, app: *const Window, typed: []const u8) []const t.CompletionItem {
    var by_email: std.StringArrayHashMapUnmanaged(Person) = .empty;
    const read = app.issues.get();
    if (read) |all| for (all.issues) |issue| {
        add(a, &by_email, issue.author.name, issue.author.email);
        for (issue.assignees) |email| add(a, &by_email, "", email);
        for (issue.comments) |comment| add(a, &by_email, comment.author.name, comment.author.email);
    };
    for (app.st().commits) |commit| if (commit.author) |author| add(a, &by_email, author.name, author.email);
    const found = by_email.values();
    std.mem.sort(Person, found, {}, Person.before);

    var ranked: std.ArrayList(Ranked) = .empty;
    for (found) |person| {
        const login: ?[]const u8 = if (read) |all| for (all.logins) |l| {
            if (std.ascii.eqlIgnoreCase(l.email, person.email)) break l.login;
        } else null else null;
        const score = closer(
            closer(fuzzy.score(person.name, typed), fuzzy.score(person.email, typed)),
            if (login) |l| fuzzy.score(l, typed) else null,
        ) orelse continue;
        const insert = if (login) |l| must(a.print("@{s}", .{l})) else person.sortKey();
        // What the insert doesn't say: after a login the name and the e-mail, after the name the
        // e-mail, after the e-mail nothing.
        const detail = if (login == null)
            (if (person.name.len != 0) person.email else "")
        else if (person.name.len != 0)
            must(a.print("{s} <{s}>", .{ person.name, person.email }))
        else
            person.email;
        must(ranked.append(a, .{ .score = score, .item = .{ .kind = .person, .insert = insert, .detail = detail } }));
    }
    return closest(a, ranked.items);
}

/// The person of `email` among `by_email`, by it whatever its case, with `name` where they have none
/// yet.
fn add(a: Allocator, by_email: *std.StringArrayHashMapUnmanaged(Person), name: []const u8, email: []const u8) void {
    if (email.len == 0) return;
    const entry = must(by_email.getOrPut(a, must(std.ascii.allocLowerString(a, email))));
    if (!entry.found_existing) entry.value_ptr.* = .{ .name = name, .email = email };
    if (entry.value_ptr.name.len == 0) entry.value_ptr.name = name;
}

test "the commit form names every prefix but a person's and a changed file, an issue's text every one and a file" {
    const expectEqualStrings = std.testing.expectEqualStrings;
    const commit = help(.CommitMessageForm);
    try std.testing.expectEqual(3, commit.legend.len);
    try expectEqualStrings("\\", commit.legend[2].prefix);
    try expectEqualStrings("file", commit.legend[2].word);
    try expectEqualStrings(
        "Type # to complete an issue, #cl, #fi or #re a closing word, c: a commit or \\ a changed file",
        commit.sentence,
    );
    for ([_]t.CompletionHelp{ help(.IssueForm), help(.NewIssueDialog) }) |issue| {
        try std.testing.expectEqual(4, issue.legend.len);
        try expectEqualStrings("#", issue.legend[0].prefix);
        try expectEqualStrings("c:", issue.legend[1].prefix);
        try expectEqualStrings("commit", issue.legend[1].word);
        try expectEqualStrings("\\", issue.legend[2].prefix);
        try expectEqualStrings("file", issue.legend[2].word);
        try expectEqualStrings("@", issue.legend[3].prefix);
        try expectEqualStrings("person", issue.legend[3].word);
        try expectEqualStrings(
            "Type # to complete an issue, c: a commit, \\ a file or @ a person",
            issue.sentence,
        );
    }
}

test "a file is ranked as `fuzzy` ranks its path, a changed one first of those as close" {
    const expectEqualStrings = std.testing.expectEqualStrings;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const changes: []const t.Change = &.{
        .{ .path = "src/b.zig", .kind = .modified },
        .{ .path = "docs/a.md", .kind = .untracked },
    };
    const tree: []const t.TreeEntry = &.{
        .{ .path = "src/a.zig" },
        .{ .path = "src/b.zig" },
        .{ .path = "README.md" },
    };
    // Every file once, the changed ones first, each as code.
    const all = files(a, changes, tree, "", true);
    try std.testing.expectEqual(4, all.len);
    for (all, [_][]const u8{ "src/b.zig", "docs/a.md", "src/a.zig", "README.md" }) |item, path| {
        try expectEqualStrings(path, item.insert);
        try std.testing.expect(item.code);
    }
    // The closest first, whether changed or not; a changed one before an unchanged one as close.
    const src = files(a, changes, tree, "src", true);
    try std.testing.expectEqual(2, src.len);
    try expectEqualStrings("src/b.zig", src[0].insert);
    try expectEqualStrings("src/a.zig", src[1].insert);
    const read = files(a, changes, tree, "rea", true);
    try expectEqualStrings("README.md", read[0].insert);
    // Of no tree, the changed files alone, as they are.
    const changed = files(a, changes, &.{}, "", false);
    try std.testing.expectEqual(2, changed.len);
    try std.testing.expect(!changed[0].code);
    // No more rows than `most`.
    var many: [most + 5]t.TreeEntry = undefined;
    for (&many, 0..) |*entry, i| entry.* = .{ .path = must(a.print("f{d}", .{i})) };
    try std.testing.expectEqual(most, files(a, &.{}, &many, "f", true).len);
}

test "the word at the caret starts with a trigger where a word starts" {
    const expectEqualStrings = std.testing.expectEqualStrings;
    const expectEqual = std.testing.expectEqual;
    try expectEqualStrings("4", wordAt("Fix #4").?.typed);
    try expectEqualStrings("#4", wordAt("Fix #4").?.whole);
    try expectEqual(t.CompletionKind.commit, wordAt("Undo\nc:ab").?.kind);
    try expectEqualStrings("src/a", wordAt("See \\src/a").?.typed);
    try expectEqualStrings("", wordAt("#").?.typed);
    try expectEqual(null, wordAt("Fix#4"));
    try expectEqual(null, wordAt("Fix 4"));
    try expectEqual(null, wordAt("Fix #4 "));
    try expectEqual(t.CompletionKind.person, wordAt("Thanks @ad").?.kind);
    try expectEqualStrings("ad", wordAt("Thanks @ad").?.typed);
    // An e-mail address holds an `@` within its word.
    try expectEqual(null, wordAt("Mail a@b.c"));
}
