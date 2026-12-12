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

/// A name and an e-mail address an issue or a commit names someone by.
const Signature = struct {
    /// Empty where only an assignment names them, by e-mail alone.
    name: []const u8,
    email: []const u8,
};

/// The signatures of one person, each name and each e-mail once whatever its case, in the order
/// they were first given, those of their own addresses before those of a forge's noreply ones.
const Person = struct {
    names: std.ArrayList([]const u8) = .empty,
    emails: std.ArrayList([]const u8) = .empty,
    /// How many of `names` and of `emails` are of their own addresses, the first ones.
    own_names: usize = 0,
    own_emails: usize = 0,
    /// Their login on the default mirror's forge, of the first of their e-mails the issues know one of.
    login: ?[]const u8 = null,

    /// Their first name, else their first e-mail.
    fn sortKey(p: Person) []const u8 {
        return if (p.names.items.len != 0) p.names.items[0] else p.emails.items[0];
    }

    /// By name, else by e-mail, whatever the case.
    fn before(_: void, x: Person, y: Person) bool {
        return std.ascii.lessThanIgnoreCase(x.sortKey(), y.sortKey());
    }
};

/// The people the issues and the history name: the issues' authors, assignees and the authors of
/// their comments, then the authors of the commits of the current branch the status read.
fn people(a: Allocator, app: *const Window, typed: []const u8) []const t.CompletionItem {
    var signatures: std.ArrayList(Signature) = .empty;
    const read = app.issues.get();
    if (read) |all| for (all.issues) |issue| {
        must(signatures.append(a, .{ .name = issue.author.name, .email = issue.author.email }));
        for (issue.assignees) |email| must(signatures.append(a, .{ .name = "", .email = email }));
        for (issue.comments) |comment|
            must(signatures.append(a, .{ .name = comment.author.name, .email = comment.author.email }));
    };
    for (app.st().commits) |commit| if (commit.author) |author|
        must(signatures.append(a, .{ .name = author.name, .email = author.email }));
    return listed(a, signatures.items, if (read) |all| all.logins else &.{}, typed);
}

/// The people of `signatures`, one row each, by what is typed: any of their names, e-mails or their
/// login as `fuzzy` ranks them, those as close as each other by name, as GitHub Desktop orders those
/// by login. Each inserts what git-native-issuez mentions them by, their login on the default
/// mirror's forge after a `@` (`@ada`), else, as the mirror writes a person who has none there,
/// their name, else their e-mail address: a `@` and a word of GitDesk's making would mention
/// another on the forge. Its detail is what the insert doesn't say, of the e-mails the one closest
/// to what is typed, their own before a forge's noreply address of those as close.
fn listed(
    a: Allocator,
    signatures: []const Signature,
    logins: []const t.Login,
    typed: []const u8,
) []const t.CompletionItem {
    const found = persons(a, signatures, logins);
    std.mem.sort(Person, found, {}, Person.before);

    var ranked: std.ArrayList(Ranked) = .empty;
    for (found) |person| {
        var email = person.emails.items[0];
        var by_email: ?fuzzy.Score = null;
        for (person.emails.items) |e| if (fuzzy.score(e, typed)) |s| {
            if (by_email == null or s.closer(by_email.?)) {
                by_email = s;
                email = e;
            }
        };
        var score = closer(by_email, if (person.login) |l| fuzzy.score(l, typed) else null);
        for (person.names.items) |n| score = closer(score, fuzzy.score(n, typed));
        const name = if (person.names.items.len != 0) person.names.items[0] else "";
        const insert = if (person.login) |l|
            must(a.print("@{s}", .{l}))
        else if (name.len != 0) name else email;
        // What the insert doesn't say: after a login the name and the e-mail, after the name the
        // e-mail, after the e-mail nothing.
        const detail = if (person.login == null)
            (if (name.len != 0) email else "")
        else if (name.len != 0)
            must(a.print("{s} <{s}>", .{ name, email }))
        else
            email;
        must(ranked.append(a, .{
            .score = score orelse continue,
            .item = .{ .kind = .person, .insert = insert, .detail = detail },
        }));
    }
    return closest(a, ranked.items);
}

/// The people `signatures` name, in the order they are first named. Two signatures are one person
/// where they share a key: their e-mail; their name, its letters and digits alone whatever their
/// case, as `git shortlog` takes one name for one person; the login a forge's noreply address holds,
/// or their login of `logins`, each against the others' and against a name so read (`Jan Beelte`,
/// `janbeelte@noreply.codeberg.org`, `JanBeelte@users.noreply.github.com`).
fn persons(a: Allocator, signatures: []const Signature, logins: []const t.Login) []Person {
    // Each signature's person as a forest: `up[i]` leads to the first signature of its person.
    const up = must(a.alloc(usize, signatures.len));
    var by_key: std.StringHashMapUnmanaged(usize) = .empty;
    for (signatures, 0..) |signature, i| {
        up[i] = i;
        if (signature.email.len == 0) continue;
        const login = loginOf(signature.email, logins);
        const keys = [_]?[]const u8{
            must(std.ascii.allocLowerString(a, signature.email)),
            letters(a, signature.name),
            if (noreplyLogin(signature.email)) |l| letters(a, l) else null,
            if (login) |l| letters(a, l) else null,
        };
        for (keys, 0..) |maybe, k| {
            const key = maybe orelse continue;
            if (key.len == 0) continue;
            // The e-mail apart from the other keys, so that an address is no name.
            const spaced = if (k == 0) must(a.print("@{s}", .{key})) else key;
            const entry = must(by_key.getOrPut(a, spaced));
            if (!entry.found_existing) entry.value_ptr.* = i else join(up, entry.value_ptr.*, i);
        }
    }

    var out: std.ArrayList(Person) = .empty;
    var at: std.AutoHashMapUnmanaged(usize, usize) = .empty;
    for (signatures, 0..) |signature, i| {
        if (signature.email.len == 0) continue;
        const entry = must(at.getOrPut(a, root(up, i)));
        if (!entry.found_existing) {
            entry.value_ptr.* = out.items.len;
            must(out.append(a, .{}));
        }
        const person = &out.items[entry.value_ptr.*];
        const own = noreplyLogin(signature.email) == null;
        if (signature.name.len != 0 and !lists(person.names.items, signature.name)) {
            if (own) {
                must(person.names.insert(a, person.own_names, signature.name));
                person.own_names += 1;
            } else must(person.names.append(a, signature.name));
        }
        if (!lists(person.emails.items, signature.email)) {
            if (own) {
                must(person.emails.insert(a, person.own_emails, signature.email));
                person.own_emails += 1;
            } else must(person.emails.append(a, signature.email));
        }
    }
    for (out.items) |*person| person.login = for (person.emails.items) |e| {
        if (loginOf(e, logins)) |l| break l;
    } else null;
    return out.items;
}

/// The first signature of the person of signature `i`.
fn root(up: []usize, i: usize) usize {
    var r = i;
    while (up[r] != r) r = up[r];
    return r;
}

/// Makes the people of signatures `x` and `y` one, led by the first of the two.
fn join(up: []usize, x: usize, y: usize) void {
    const rx = root(up, x);
    const ry = root(up, y);
    if (rx < ry) up[ry] = rx else up[rx] = ry;
}

/// Whether `list` holds `text` whatever its case.
fn lists(list: []const []const u8, text: []const u8) bool {
    for (list) |item| if (std.ascii.eqlIgnoreCase(item, text)) return true;
    return false;
}

/// The login on the default mirror's forge the issues name for `email`, whatever its case.
fn loginOf(email: []const u8, logins: []const t.Login) ?[]const u8 {
    for (logins) |l| if (std.ascii.eqlIgnoreCase(l.email, email)) return l.login;
    return null;
}

/// The login a forge's noreply address holds: of GitHub's `login@users.noreply.github.com` and
/// `12345+login@users.noreply.github.com`, as GitHub Desktop's `parseStealthEmail` reads them, also of
/// an enterprise server's `users.noreply.` host, and of Forgejo's and Gitea's
/// `login@noreply.codeberg.org`. Null for another address.
fn noreplyLogin(email: []const u8) ?[]const u8 {
    const at = std.mem.findScalarLast(u8, email, '@') orelse return null;
    const host = email[at + 1 ..];
    if (!std.ascii.startsWithIgnoreCase(host, "users.noreply.") and !std.ascii.startsWithIgnoreCase(host, "noreply."))
        return null;
    const local = email[0..at];
    const plus = std.mem.findScalar(u8, local, '+') orelse return if (local.len != 0) local else null;
    for (local[0..plus]) |c| if (!std.ascii.isDigit(c)) return null;
    return if (plus + 1 < local.len) local[plus + 1 ..] else null;
}

/// The letters and digits of `text`, lower case, its other bytes of ASCII left out.
fn letters(a: Allocator, text: []const u8) []const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (text) |c| if (c >= 0x80 or std.ascii.isAlphanumeric(c)) must(out.append(a, std.ascii.toLower(c)));
    return out.items;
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

test "a person with several e-mails is one row, found by any of their names and e-mails" {
    const expectEqualStrings = std.testing.expectEqualStrings;
    const expectEqual = std.testing.expectEqual;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const signatures: []const Signature = &.{
        .{ .name = "janbeelte", .email = "janbeelte@noreply.codeberg.org" },
        .{ .name = "Linus Torvalds", .email = "linus@example.com" },
        .{ .name = "JanBeelte", .email = "JanBeelte@users.noreply.github.com" },
        .{ .name = "Jan Beelte", .email = "jan@beeltek.eu" },
        // A login of GitHub's noreply address against a name, and an assignment by e-mail alone.
        .{ .name = "", .email = "12345+ada@users.noreply.github.com" },
        .{ .name = "Ada", .email = "ada@example.com" },
        .{ .name = "", .email = "JAN@beeltek.eu" },
    };
    const all = listed(a, signatures, &.{}, "");
    try expectEqual(3, all.len);
    // Named by the name and the e-mail of their own address.
    try expectEqualStrings("Ada", all[0].insert);
    try expectEqualStrings("ada@example.com", all[0].detail);
    try expectEqualStrings("Jan Beelte", all[1].insert);
    try expectEqualStrings("jan@beeltek.eu", all[1].detail);
    try expectEqualStrings("Linus Torvalds", all[2].insert);
    // Each of the e-mails and names finds the one row, showing the e-mail typed.
    for ([_][]const u8{ "janbeelte@noreply", "JanBeelte@users", "jan@beeltek", "JanBeelte", "Jan Be" }) |typed| {
        const found = listed(a, signatures, &.{}, typed);
        try expectEqual(1, found.len);
        try expectEqualStrings("Jan Beelte", found[0].insert);
    }
    try expectEqualStrings("janbeelte@noreply.codeberg.org", listed(a, signatures, &.{}, "noreply.codeberg")[0].detail);
    // A login the issues know for any of the e-mails is inserted.
    const logins: []const t.Login = &.{.{ .email = "janbeelte@users.noreply.github.com", .login = "JanBeelte" }};
    const by_login = listed(a, signatures, logins, "jan");
    try expectEqual(1, by_login.len);
    try expectEqualStrings("@JanBeelte", by_login[0].insert);
    try expectEqualStrings("Jan Beelte <jan@beeltek.eu>", by_login[0].detail);
}

test "a forge's noreply address holds a login" {
    const expectEqualStrings = std.testing.expectEqualStrings;
    try expectEqualStrings("janbeelte", noreplyLogin("janbeelte@noreply.codeberg.org").?);
    try expectEqualStrings("JanBeelte", noreplyLogin("JanBeelte@users.noreply.github.com").?);
    try expectEqualStrings("login", noreplyLogin("12345+login@users.noreply.github.com").?);
    try std.testing.expectEqual(null, noreplyLogin("jan@beeltek.eu"));
    try std.testing.expectEqual(null, noreplyLogin("a+b@users.noreply.github.com"));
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
