//! The history of a commit as the status and the pages after it read it: a page of its commits
//! with `git log`, which of them a remote holds, and how many commits it has, which the executors
//! count once for each HEAD of a working tree; and HEAD's reflog, where HEAD was
//! (docs/architecture-executors.md).

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const gitdesk = @import("gitdesk_machine");
const git = @import("git.zig");
const refs_of = @import("refs.zig");
const t = gitdesk.types;
const Run = git.Run;
const cut = refs_of.cut;
/// `Run.out` beside the other commands of the read.
const out_beside = git.besideOf(Run.out);

/// How many commits the history of HEAD had at the last read of each working tree, which the next
/// read answers without counting them again while HEAD is the same commit and the repository's
/// history is cut where it was: a shallow clone that fetched more of it has more at the same HEAD.
/// The executors share it (`Shared`), and it holds one count for each working tree read.
pub const Totals = struct {
    gpa: Allocator,
    /// Guards `counts`.
    mutex: Io.Mutex = .init,
    /// By the path of the working tree, which the map owns, as `head` of each.
    counts: std.StringHashMapUnmanaged(Total) = .empty,

    /// The commits of the history of `head`, a sha, while git cuts it at `cut`.
    pub const Total = struct { head: []const u8, cut: ?Cut, total: u32 };

    /// Where a shallow clone cuts its history, as its file `shallow` stands: null without one.
    pub const Cut = struct { mtime: i96, size: u64 };

    pub fn init(gpa: Allocator) Totals {
        return .{ .gpa = gpa };
    }

    pub fn deinit(totals: *Totals) void {
        var entries = totals.counts.iterator();
        while (entries.next()) |entry| {
            totals.gpa.free(entry.key_ptr.*);
            totals.gpa.free(entry.value_ptr.head);
        }
        totals.counts.deinit(totals.gpa);
        totals.* = undefined;
    }

    /// The count of the working tree `worktree` where it was last read at `head`, cut at `cut_at`.
    pub fn get(totals: *Totals, io: Io, worktree: []const u8, head: []const u8, cut_at: ?Cut) ?u32 {
        totals.mutex.lockUncancelable(io);
        defer totals.mutex.unlock(io);
        const held = totals.counts.get(worktree) orelse return null;
        if (!std.mem.eql(u8, held.head, head) or !std.meta.eql(held.cut, cut_at)) return null;
        return held.total;
    }

    /// The working tree `worktree` was read at `head`, cut at `cut_at`, with `total` commits.
    pub fn put(
        totals: *Totals,
        io: Io,
        worktree: []const u8,
        head: []const u8,
        cut_at: ?Cut,
        total: u32,
    ) Allocator.Error!void {
        totals.mutex.lockUncancelable(io);
        defer totals.mutex.unlock(io);
        const own_head = try totals.gpa.dupe(u8, head);
        errdefer totals.gpa.free(own_head);
        const entry = try totals.counts.getOrPut(totals.gpa, worktree);
        if (entry.found_existing) {
            totals.gpa.free(entry.value_ptr.head);
        } else {
            entry.key_ptr.* = totals.gpa.dupe(u8, worktree) catch |e| {
                totals.counts.removeByPtr(entry.key_ptr);
                return e;
            };
        }
        entry.value_ptr.* = .{ .head = own_head, .cut = cut_at, .total = total };
    }
};

/// Where the history of the repository is cut, as its file `shallow` at `path` stands: null for a
/// repository with all of it, or where the file can't be read.
pub fn cutAt(r: *Run, path: ?[]const u8) Allocator.Error!?Totals.Cut {
    const stat = Io.Dir.cwd().statFile(r.io, try r.absolute(path orelse return null), .{}) catch return null;
    return .{ .mtime = stat.mtime.nanoseconds, .size = stat.size };
}

/// A page of the history of a commit, newest first, and how many commits it has.
pub const History = struct {
    total: u32,
    commits: []const t.CommitInfo,

    /// A record of `fields` fields for each commit, each ended by NUL with `-z`: no message can
    /// hold one. The parents are their shas with a space between them. The date is raw, the
    /// seconds and the time zone.
    pub const format = "--format=" ++ fields_format;
    /// The fields of `format` without the option: a command may put a field of its own in front.
    pub const fields_format = "%H%x00%P%x00%an%x00%ae%x00%ad%x00%s%x00%D%x00%b";
    const fields = 8;
    /// The refs `%D` names, by their full names: the tags, which are all it is read for. Named,
    /// they are shown whatever `log.excludeDecoration` of git's config leaves out.
    pub const decorations = [_][]const u8{ "--decorate=full", "--decorate-refs=refs/tags/" };

    /// `limit` commits of the history of `tip` after its first `offset`, in the order `order`:
    /// `HEAD`, or the sha of a commit, which git reads as itself whatever HEAD
    /// is. Null for a branch without a commit, which has none. Without a
    /// branch of a remote, every commit is unpushed. The count, the page and
    /// the commits of the history no branch of a remote has are read at the
    /// same time. `known` is the count where it is known, and then not counted
    /// again.
    pub fn read(
        r: *Run,
        tip: ?[]const u8,
        has_remote_refs: bool,
        span: Span,
        known: ?u32,
    ) git.Error!History {
        const from = tip orelse return .{ .total = 0, .commits = &.{} };
        const io = r.io;
        const limit = span.limit;
        const log_args = try logArgs(r.arena, from, span);
        const count_args = countArgs(from);
        const unpushed_args = unpushedArgs(from);
        const marks = has_remote_refs and limit != 0;
        // Every command is awaited before a failure returns: each uses the arena of the work.
        var count_read = if (known == null) io.async(out_beside, .{ r.*, .{&count_args} }) else null;
        var log_read = if (limit != 0) io.async(out_beside, .{ r.*, .{log_args} }) else null;
        var unpushed_read = if (marks) io.async(out_beside, .{ r.*, .{&unpushed_args} }) else null;
        const count_out: ?git.Beside([]const u8) = if (count_read) |*f| f.await(io) else null;
        const log_out: ?git.Beside([]const u8) = if (log_read) |*f| f.await(io) else null;
        const unpushed_out: ?git.Beside([]const u8) = if (unpushed_read) |*f| f.await(io) else null;

        const total = if (count_out) |out| counted: {
            const counted = std.mem.trimEnd(u8, try out.take(r), "\r\n");
            break :counted std.fmt.parseInt(u32, counted, 10) catch 0;
        } else known.?;
        const out = log_out orelse return .{ .total = total, .commits = &.{} };
        const page = try parseLog(r.arena, try out.take(r));
        if (unpushed_out) |unpushed| try markPushed(r.arena, page, try unpushed.take(r));
        return .{ .total = total, .commits = page };
    }
};

/// The newest entries of HEAD's reflog, as `git log --walk-reflogs` lists them: where HEAD was and
/// what moved it there, each with its commit as the history reads one.
pub const Reflog = struct {
    /// A record of the entry's selector at its raw date, `HEAD@{1700000000 +0100}`, and what moved
    /// HEAD there, in front of the fields of a commit of `History.format`.
    const format = "--format=%gd%x00%gs%x00" ++ History.fields_format;
    const fields = 2 + History.fields;

    /// The newest `limit` entries; none where HEAD has no commit or no reflog, which git skips
    /// (`--ignore-missing`). A commit git no longer has is no entry: git leaves it out.
    pub fn read(r: *Run, limit: u32) git.Error!t.Reflog {
        const args = try argsOf(r.arena, limit);
        return .{ .entries = try parseReflog(r.arena, try r.out(args)) };
    }

    fn argsOf(a: Allocator, limit: u32) Allocator.Error![]const []const u8 {
        const args = [_][]const u8{ "log", "--walk-reflogs", "--ignore-missing", "-z", format, "--date=raw" } ++
            History.decorations ++ [_][]const u8{
            "--no-color",       "--no-show-signature", try a.print("--max-count={d}", .{limit}),
            "--end-of-options", "HEAD",                "--",
        };
        return a.dupe([]const u8, &args);
    }
};

/// Reads the output of `Reflog`'s log: for each entry its selector at its raw date and what moved
/// HEAD, then a commit as `parseLog` reads one. A commit is named as often as HEAD was at it. An
/// entry whose selector holds no date is at the time 0.
pub fn parseReflog(a: Allocator, text: []const u8) Allocator.Error![]t.ReflogEntry {
    var entries: std.ArrayList(t.ReflogEntry) = .empty;
    var fields = std.mem.splitScalar(u8, text, 0);
    while (true) {
        var record: [Reflog.fields][]const u8 = undefined;
        for (&record) |*field| field.* = fields.next() orelse return entries.items;
        const selector, const subject = record[0..2].*;
        if (record[2].len == 0) continue;
        const moved = movedAt(selector);
        try entries.append(a, .{
            .commit = try commitOf(a, record[2..].*),
            .subject = subject,
            .time = if (moved) |at| at.time else 0,
            .offset = if (moved) |at| at.offset else 0,
        });
    }
}

/// When a reflog's selector at a raw date, `HEAD@{1700000000 +0100}`, says HEAD moved; null for
/// one that holds no raw date.
fn movedAt(selector: []const u8) ?t.Author {
    const open = std.mem.findScalar(u8, selector, '{') orelse return null;
    if (selector.len < open + 2 or selector[selector.len - 1] != '}') return null;
    return authorOf("", "", selector[open + 1 .. selector.len - 1]);
}

/// The commits of the history of a commit a search finds, as `HistoryPage.search`,
/// `HistoryPage.file` and `HistoryPage.author` list them: of a file, those that changed it, its
/// renames followed; of a text, the commit whose sha starts with the text first, then those whose
/// message holds it; of an author, those they wrote; newest first.
pub const Search = struct {
    /// A page of the commits found, how many there are, and of a file its path in each commit of
    /// the page.
    pub const Page = struct {
        total: u32,
        commits: []const t.CommitInfo,
        paths: []const []const u8 = &.{},
    };

    /// What a search finds commits by: some of them, at least one.
    pub const By = struct {
        text: ?[]const u8 = null,
        file: ?[]const u8 = null,
        /// An e-mail address, which the author of each commit found has.
        author: ?[]const u8 = null,
    };

    /// `limit` of the commits of the history of `from` found `by`, after the first `offset`, and
    /// how many there are. git lists the shas of those that changed the file, of those whose
    /// message holds the text, and of those of the author, the whole history walked, and writes
    /// the page of them in that order.
    pub fn read(
        r: *Run,
        from: []const u8,
        by: By,
        has_remote_refs: bool,
        offset: u32,
        limit: u32,
    ) git.Error!Page {
        const found = try foundBy(r, from, by);
        const start = @min(offset, found.shas.len);
        const end = @min(found.shas.len, start +| limit);
        const shas = found.shas[start..end];
        const total: u32 = @intCast(found.shas.len);
        const paths = if (by.file != null) found.paths[start..end] else &.{};
        if (shas.len == 0) return .{ .total = total, .commits = &.{} };
        const page = try parseLog(r.arena, try r.out(try pageArgs(r.arena, shas)));
        if (has_remote_refs) {
            const unpushed_args = unpushedArgs(from);
            try markPushed(r.arena, page, try r.out(&unpushed_args));
        }
        return .{ .total = total, .commits = page, .paths = paths };
    }

    /// The shas of the commits found, in their order, and of a file its path in each.
    fn foundBy(r: *Run, from: []const u8, by: By) git.Error!Followed {
        const written = if (by.author) |email| try r.out(try authorArgs(r.arena, from, email)) else null;
        const found = try foundByText(r, from, by.text, by.file) orelse
            return .{ .shas = try listed(r.arena, null, written.?) };
        return if (written) |shas| keptOf(r.arena, found, shas) else found;
    }

    /// The shas of the commits found by a text and of a file, and of a file its path in each;
    /// null where neither is asked for.
    fn foundByText(r: *Run, from: []const u8, text: ?[]const u8, file: ?[]const u8) git.Error!?Followed {
        const followed: ?Followed = if (file) |path|
            try parseFollowed(r.arena, path, try r.out(try followArgs(r.arena, from, path)))
        else
            null;
        const searched = text orelse return followed;
        const named = try namedBy(r, from, searched);
        const grep = try r.out(try grepArgs(r.arena, from, searched));
        if (followed) |changed| return try narrowed(r.arena, changed, named, grep);
        return .{ .shas = try listed(r.arena, named, grep) };
    }

    /// The commit of the history of `from` whose sha starts with `text`, as git finds a commit by
    /// a prefix of its sha: one of four hex digits or more, which names one commit and no other,
    /// whatever the case of its letters; null where none does.
    fn namedBy(r: *Run, from: []const u8, text: []const u8) git.Error!?[]const u8 {
        const prefix = shaPrefix(r.arena, text) orelse return null;
        const asked = try r.arena.print("{s}^{{commit}}", .{prefix});
        const output = try r.exec(&.{ "rev-parse", "--verify", "--quiet", "--end-of-options", asked });
        if (output.code != 0) return null;
        // A ref of that name is not the commit of the prefix.
        const sha = std.mem.trim(u8, output.stdout, " \r\n");
        if (!std.mem.startsWith(u8, sha, prefix)) return null;
        if (!try r.succeeds(&.{ "merge-base", "--is-ancestor", sha, from })) return null;
        return sha;
    }
};

/// The commits of the history of a commit that may be related to an issue
/// (`t.IssueCommitsRequest`): the one its `Fixed-By` names, as a search finds a commit by a part
/// of its sha, then those whose message holds what names the issue, newest first, each once. git
/// walks the whole history once, and writes the commits it found.
pub fn related(r: *Run, request: t.IssueCommitsRequest) git.Error!t.IssueCommits {
    const fixed = if (request.fixedBy) |named| try Search.namedBy(r, request.from, named) else null;
    // A request that names nothing to find lists no commit of the history.
    const searches = request.prefix.len != 0 or request.numbers.len != 0;
    const grep = if (searches) try r.out(try relatedArgs(r.arena, request)) else "";
    const found = try listed(r.arena, fixed, grep);
    if (found.len == 0) return .{};
    return .{ .fixedBy = fixed, .commits = try parseLog(r.arena, try r.out(try pageArgs(r.arena, found))) };
}

/// The arguments that list the shas of the commits of the history of `request.from` whose message
/// holds the issue's prefix, whatever the case of its letters, or `#`, zeros or none, and one of
/// its numbers with no digit after it: what each text that names it as a link holds.
pub fn relatedArgs(a: Allocator, request: t.IssueCommitsRequest) Allocator.Error![]const []const u8 {
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(a, &.{ "rev-list", "--regexp-ignore-case", "--extended-regexp" });
    if (request.prefix.len != 0) {
        var prefix: std.ArrayList(u8) = .empty;
        try prefix.appendSlice(a, "--grep=");
        // A character of the id is matched as it is: any but a letter or a digit is escaped.
        for (request.prefix) |c| {
            if (!std.ascii.isAlphanumeric(c)) try prefix.append(a, '\\');
            try prefix.append(a, c);
        }
        try args.append(a, prefix.items);
    }
    for (request.numbers) |number| try args.append(a, try a.print("--grep=#0*{d}([^0-9]|$)", .{number}));
    try args.appendSlice(a, &.{ "--end-of-options", request.from, "--" });
    return args.items;
}

/// `text` in small letters where it can be a prefix of a sha, four hex digits or more and no more
/// than a sha has; null otherwise.
pub fn shaPrefix(a: Allocator, text: []const u8) ?[]const u8 {
    if (text.len < 4 or text.len > 64) return null;
    for (text) |c| if (!std.ascii.isHex(c)) return null;
    return std.ascii.allocLowerString(a, text) catch null;
}

/// The arguments that list the shas of the commits of the history of `from` whose message, the
/// summary and the description, holds `text` as it is, whatever the case of its letters.
pub fn grepArgs(a: Allocator, from: []const u8, text: []const u8) Allocator.Error![]const []const u8 {
    const args = [_][]const u8{
        "rev-list",         "--regexp-ignore-case", "--fixed-strings", try a.print("--grep={s}", .{text}),
        "--end-of-options", from,                   "--",
    };
    return a.dupe([]const u8, &args);
}

/// The arguments that list the shas of the commits of the history of `from` whose author has the
/// e-mail address `email`, whatever the case of its letters. `--author` matches the line
/// `Name <email> time zone`: the address in its angle brackets, as a fixed string, is matched
/// whole, and no part of a longer one, nor of a name.
pub fn authorArgs(a: Allocator, from: []const u8, email: []const u8) Allocator.Error![]const []const u8 {
    const args = [_][]const u8{
        "rev-list",         "--regexp-ignore-case", "--fixed-strings", try a.print("--author=<{s}>", .{email}),
        "--end-of-options", from,                   "--",
    };
    return a.dupe([]const u8, &args);
}

/// The commits `found` that are among the shas `written` printed, in their order, each with its
/// path where they have paths.
pub fn keptOf(a: Allocator, found: Followed, written: []const u8) Allocator.Error!Followed {
    var by: std.StringHashMapUnmanaged(void) = .empty;
    var lines = std.mem.tokenizeAny(u8, written, "\r\n");
    while (lines.next()) |sha| try by.put(a, sha, {});
    var shas: std.ArrayList([]const u8) = .empty;
    var paths: std.ArrayList([]const u8) = .empty;
    for (found.shas, 0..) |sha, i| {
        if (!by.contains(sha)) continue;
        try shas.append(a, sha);
        if (found.paths.len != 0) try paths.append(a, found.paths[i]);
    }
    return .{ .shas = shas.items, .paths = paths.items };
}

/// The commits a search lists, of the shas `grep` printed: `named` first, then the others.
pub fn listed(a: Allocator, named: ?[]const u8, grep: []const u8) Allocator.Error![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    if (named) |sha| try out.append(a, sha);
    var lines = std.mem.tokenizeAny(u8, grep, "\r\n");
    while (lines.next()) |sha| if (named == null or !std.mem.eql(u8, sha, named.?)) try out.append(a, sha);
    return out.items;
}

/// The commits of the history of a file, newest first, and its path in each: the shas, and the
/// paths beside them; no paths for a search by a text alone.
pub const Followed = struct {
    shas: []const []const u8,
    paths: []const []const u8 = &.{},
};

/// The arguments that list the commits of the history of `from` that changed the file at `path`,
/// its renames followed, each with the path the file has in it: a record `commit <sha>`, then the
/// path after a newline, each ended by NUL.
pub fn followArgs(a: Allocator, from: []const u8, path: []const u8) Allocator.Error![]const []const u8 {
    const args = [_][]const u8{
        "log",              "-z", "--follow", "--format=commit %H", "--name-only", "--no-color",
        "--end-of-options", from, "--",       path,
    };
    return a.dupe([]const u8, &args);
}

/// Reads what `followArgs` printed. A merge git lists names no path: it has the path of the commit
/// listed before it, newer, or `path` where none is, which is the file's as the history starts.
pub fn parseFollowed(a: Allocator, path: []const u8, text: []const u8) Allocator.Error!Followed {
    var shas: std.ArrayList([]const u8) = .empty;
    var paths: std.ArrayList([]const u8) = .empty;
    var records = std.mem.splitScalar(u8, text, 0);
    while (records.next()) |record| {
        if (cut(record, "commit ")) |sha| {
            if (sha.len == 0) continue;
            try shas.append(a, sha);
            try paths.append(a, if (paths.items.len != 0) paths.items[paths.items.len - 1] else path);
        } else if (record.len > 1 and record[0] == '\n' and paths.items.len != 0) {
            paths.items[paths.items.len - 1] = record[1..];
        }
    }
    return .{ .shas = shas.items, .paths = paths.items };
}

/// The commits of a file's history `followed` whose message holds a text, the shas `grep`
/// printed: `named`, where the file's history has it, first, then the others in their order.
pub fn narrowed(a: Allocator, followed: Followed, named: ?[]const u8, grep: []const u8) Allocator.Error!Followed {
    var said: std.StringHashMapUnmanaged(void) = .empty;
    var lines = std.mem.tokenizeAny(u8, grep, "\r\n");
    while (lines.next()) |sha| try said.put(a, sha, {});
    var shas: std.ArrayList([]const u8) = .empty;
    var paths: std.ArrayList([]const u8) = .empty;
    if (named) |sha| for (followed.shas, followed.paths) |changed, path| if (std.mem.eql(u8, changed, sha)) {
        try shas.append(a, changed);
        try paths.append(a, path);
    };
    for (followed.shas, followed.paths) |sha, path| {
        if (named != null and std.mem.eql(u8, sha, named.?)) continue;
        if (!said.contains(sha)) continue;
        try shas.append(a, sha);
        try paths.append(a, path);
    }
    return .{ .shas = shas.items, .paths = paths.items };
}

/// The arguments of the log of the commits `shas`, each alone and in the order given.
fn pageArgs(a: Allocator, shas: []const []const u8) Allocator.Error![]const []const u8 {
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(a, &.{ "log", "-z", History.format, "--date=raw" });
    try args.appendSlice(a, &History.decorations);
    try args.appendSlice(a, &.{ "--no-color", "--no-show-signature", "--no-walk=unsorted", "--end-of-options" });
    try args.appendSlice(a, shas);
    try args.append(a, "--");
    return args.items;
}

/// Which commits of a history a log reads: `limit` of them after its first `offset`, in the order
/// `order`.
pub const Span = struct {
    offset: u32 = 0,
    limit: u32,
    order: t.CommitOrder = .date,
};

/// The arguments of the log of the commits `page` names of the history of `from`. The order by
/// date is git's own, and the order of the branches `--topo-order`, which lists the commits a
/// merge brought right after it.
pub fn logArgs(a: Allocator, from: []const u8, page: Span) Allocator.Error![]const []const u8 {
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(a, &.{ "log", "-z", History.format, "--date=raw" });
    try args.appendSlice(a, &History.decorations);
    try args.appendSlice(a, &.{
        "--no-color",
        "--no-show-signature",
        try a.print("--skip={d}", .{page.offset}),
        try a.print("--max-count={d}", .{page.limit}),
    });
    if (page.order == .topology) try args.append(a, "--topo-order");
    try args.appendSlice(a, &.{ "--end-of-options", from, "--" });
    return args.items;
}

/// The arguments of the count of the commits of the history of `from`.
pub fn countArgs(from: []const u8) [5][]const u8 {
    return .{ "rev-list", "--count", "--end-of-options", from, "--" };
}

/// The arguments that list the commits of the history of `from` that no branch of a remote has,
/// as GitHub Desktop's `loadLocalCommits` reads them where the branch has no upstream. git walks
/// those commits and no more of the history, whatever the page: one command marks a page of 50
/// and every commit loaded alike (`bench/status_bench.zig`, docs/architecture-executors.md).
pub fn unpushedArgs(from: []const u8) [7][]const u8 {
    // The second `--not` turns the first off again for `from`, which follows the options.
    return .{ "rev-list", "--not", "--remotes", "--not", "--end-of-options", from, "--" };
}

/// Marks each of `commits` that is not among `unpushed`, what `unpushedArgs` printed, as pushed:
/// every commit listed is of the history `unpushed` was read of.
pub fn markPushed(a: Allocator, commits: []t.CommitInfo, unpushed: []const u8) Allocator.Error!void {
    var local: std.StringHashMapUnmanaged(void) = .empty;
    var lines = std.mem.tokenizeAny(u8, unpushed, "\r\n");
    while (lines.next()) |sha| try local.put(a, sha, {});
    for (commits) |*commit| commit.pushed = !local.contains(commit.sha);
}

/// Reads the output of `git log -z --date=raw --decorate=full` with
/// `History.format`: a record per commit of its sha, its parents, its author's
/// name, email and date, its summary, the refs that point to it and its
/// description. A commit of more than one parent is a merge. The tags are
/// sorted by name; `pushed` is left false. A sha named twice is one commit, where it is named
/// first: git names a commit once in a log, and the app core holds no sha twice in a list of
/// commits (`CommitList`).
pub fn parseLog(a: Allocator, text: []const u8) Allocator.Error![]t.CommitInfo {
    var commits: std.ArrayList(t.CommitInfo) = .empty;
    var shas: std.StringHashMapUnmanaged(void) = .empty;
    var fields = std.mem.splitScalar(u8, text, 0);
    while (true) {
        var record: [History.fields][]const u8 = undefined;
        for (&record) |*field| field.* = fields.next() orelse return commits.items;
        const sha = record[0];
        if (sha.len == 0) continue;
        if ((try shas.getOrPut(a, sha)).found_existing) continue;
        try commits.append(a, try commitOf(a, record));
    }
}

/// The commit of a record of the fields of `History.format`; `pushed` is left false.
fn commitOf(a: Allocator, record: [History.fields][]const u8) Allocator.Error!t.CommitInfo {
    const sha, const parents, const name, const email, const date, const summary, const refs, const body = record;
    var tags: std.ArrayList([]const u8) = .empty;
    var names = std.mem.tokenizeSequence(u8, refs, ", ");
    while (names.next()) |ref| if (cut(ref, "tag: refs/tags/")) |tag| try tags.append(a, tag);
    std.mem.sort([]const u8, tags.items, {}, before);
    const description = std.mem.trimEnd(u8, body, "\r\n");
    var shas: std.ArrayList([]const u8) = .empty;
    var each = std.mem.tokenizeScalar(u8, parents, ' ');
    while (each.next()) |parent| try shas.append(a, parent);
    return .{
        .sha = sha,
        .summary = summary,
        .pushed = false,
        .tags = tags.items,
        .author = authorOf(name, email, date),
        .description = if (description.len != 0) description else null,
        .merge = shas.items.len > 1,
        .parents = shas.items,
    };
}

/// The author of a commit from its name, email and raw date, `1700000000 -0330`; null for a date
/// that is not one.
pub fn authorOf(name: []const u8, email: []const u8, date: []const u8) ?t.Author {
    const space = std.mem.findScalar(u8, date, ' ') orelse return null;
    const time = std.fmt.parseInt(i64, date[0..space], 10) catch return null;
    const zone = date[space + 1 ..];
    if (zone.len != 5) return null;
    for (zone[1..]) |c| if (!std.ascii.isDigit(c)) return null;
    const sign: i16 = switch (zone[0]) {
        '+' => 1,
        '-' => -1,
        else => return null,
    };
    const hours: i16 = (zone[1] - '0') * 10 + (zone[2] - '0');
    const minutes: i16 = (zone[3] - '0') * 10 + (zone[4] - '0');
    return .{ .name = name, .email = email, .time = time, .offset = sign * (hours * 60 + minutes) };
}

fn before(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.lessThan(u8, a, b);
}

// ---- tests ----

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

test "a commit no branch of a remote lacks is pushed" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var commits = [_]t.CommitInfo{
        .{ .sha = "abc", .summary = "", .pushed = true, .tags = &.{} },
        .{ .sha = "def", .summary = "", .pushed = false, .tags = &.{} },
        .{ .sha = "ghi", .summary = "", .pushed = false, .tags = &.{} },
    };
    try markPushed(arena.allocator(), &commits, "abc\nghi\n");
    try expect(!commits[0].pushed and commits[1].pushed and !commits[2].pushed);
    try markPushed(arena.allocator(), &commits, "");
    try expect(commits[0].pushed and commits[1].pushed and commits[2].pushed);
}

test "a log record has a sha, an author, a summary, the tags and the description of the commit" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const text = "abc\x00def 012\x00Zoë\x00z@example.com\x001700000000 -0330\x00Fix, the: thing\x00" ++
        "HEAD -> refs/heads/main, tag: refs/tags/v1.0, tag: refs/tags/v1, refs/remotes/origin/main\x00" ++
        "One\x1f\x1e\n\nTwo\n\n\x00" ++
        "def\x00\x00Ada\x00ada@example.com\x001700000000 +0100\x00\x00\x00\x00";
    const commits = try parseLog(arena.allocator(), text);
    try expectEqual(2, commits.len);
    try expectEqualStrings("abc", commits[0].sha);
    try expect(commits[0].merge); // two parents
    try expect(!commits[1].merge); // a first commit has none
    try expectEqualStrings("Fix, the: thing", commits[0].summary);
    try expectEqual(2, commits[0].tags.len);
    try expectEqualStrings("v1.0", commits[0].tags[1]);
    const author = commits[0].author.?;
    try expectEqualStrings("Zoë", author.name);
    try expectEqualStrings("z@example.com", author.email);
    try expectEqual(.{ 1700000000, -210 }, .{ author.time, author.offset });
    try expectEqualStrings("One\x1f\x1e\n\nTwo", commits[0].description.?);
    try expectEqualStrings("", commits[1].summary);
    try expectEqual(0, commits[1].tags.len);
    try expectEqual(60, commits[1].author.?.offset);
    try expectEqual(null, commits[1].description);
}

test "a sha a log names twice is one commit, where it is named first" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const text = "abc\x00def\x00A\x00a@example.com\x001700000000 +0000\x00First\x00\x00\x00" ++
        "def\x00\x00A\x00a@example.com\x001700000000 +0000\x00Second\x00\x00\x00" ++
        "abc\x00def\x00A\x00a@example.com\x001700000000 +0000\x00Again\x00\x00\x00";
    const commits = try parseLog(arena.allocator(), text);
    try expectEqual(2, commits.len);
    try expectEqualStrings("First", commits[0].summary);
    try expectEqualStrings("def", commits[1].sha);
}

test "an entry of the reflog has when and why HEAD moved, and its commit, named as often as HEAD was at it" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const commit = "abc\x00\x00Ada\x00ada@example.com\x001700000000 +0000\x00Fix it\x00tag: refs/tags/v1\x00\x00";
    const text = "HEAD@{1700000600 +0130}\x00reset: moving to HEAD~1\x00" ++ commit ++
        "HEAD@{1700000300 -0200}\x00commit: Fix it\x00" ++ commit ++
        "HEAD@{0}\x00\x00" ++ commit;
    const entries = try parseReflog(arena.allocator(), text);
    try expectEqual(3, entries.len);
    try expectEqualStrings("reset: moving to HEAD~1", entries[0].subject);
    try expectEqual(.{ 1700000600, 90 }, .{ entries[0].time, entries[0].offset });
    try expectEqual(.{ 1700000300, -120 }, .{ entries[1].time, entries[1].offset });
    try expectEqualStrings("abc", entries[1].commit.sha);
    try expectEqualStrings("Fix it", entries[1].commit.summary);
    try expectEqualStrings("v1", entries[1].commit.tags[0]);
    // A selector without a raw date is at the time 0, and git may write no words.
    try expectEqual(0, entries[2].time);
    try expectEqualStrings("", entries[2].subject);
}

test "a text of four hex digits or more can be a prefix of a sha, in small letters" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try expectEqualStrings("abc1", shaPrefix(a, "ABC1").?);
    try expectEqual(null, shaPrefix(a, "abc"));
    try expectEqual(null, shaPrefix(a, "added fix"));
    const longer: [65]u8 = @splat('a');
    try expectEqual(null, shaPrefix(a, &longer));
}

test "a search lists the commit its sha names first, and the others found once each" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const both = try listed(a, "bbb", "aaa\nbbb\nccc\n");
    try expectEqual(3, both.len);
    for ([_][]const u8{ "bbb", "aaa", "ccc" }, both) |sha, got| try expectEqualStrings(sha, got);
    try expectEqual(2, (try listed(a, null, "aaa\nccc\n")).len);
    try expectEqual(1, (try listed(a, "ddd", "")).len);
}

test "a file's history has its path in each commit, and a merge the path of the commit before it" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const text = "commit m1\x00commit c3\x00\nb c.txt\x00commit c2\x00\nb c.txt\x00" ++
        "commit m0\x00commit c1\x00\na.txt\x00";
    const followed = try parseFollowed(a, "b c.txt", text);
    try expectEqual(5, followed.shas.len);
    for ([_][]const u8{ "m1", "c3", "c2", "m0", "c1" }, followed.shas) |sha, got| try expectEqualStrings(sha, got);
    const paths = [_][]const u8{ "b c.txt", "b c.txt", "b c.txt", "b c.txt", "a.txt" };
    for (paths, followed.paths) |path, got| try expectEqualStrings(path, got);
    try expectEqual(0, (try parseFollowed(a, "x", "")).shas.len);
}

test "a search of a file's history keeps its commits the text finds, the one its sha names first" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const followed: Followed = .{ .shas = &.{ "aaa", "bbb", "ccc" }, .paths = &.{ "new", "new", "old" } };
    const found = try narrowed(a, followed, "ccc", "aaa\nddd\n");
    try expectEqual(2, found.shas.len);
    try expectEqualStrings("ccc", found.shas[0]);
    try expectEqualStrings("old", found.paths[0]);
    try expectEqualStrings("aaa", found.shas[1]);
    // A sha named that the file's history lacks is not found.
    try expectEqual(1, (try narrowed(a, followed, "ddd", "bbb\n")).shas.len);
}

test "an author's commits keep those found in their order, with their paths, and match the address whole" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const followed: Followed = .{ .shas = &.{ "aaa", "bbb", "ccc" }, .paths = &.{ "new", "new", "old" } };
    const kept = try keptOf(a, followed, "ccc\naaa\nddd\n");
    try expectEqual(2, kept.shas.len);
    try expectEqualStrings("aaa", kept.shas[0]);
    try expectEqualStrings("new", kept.paths[0]);
    try expectEqualStrings("ccc", kept.shas[1]);
    try expectEqualStrings("old", kept.paths[1]);
    // A search by a text alone has no paths.
    const texts = try keptOf(a, .{ .shas = &.{ "aaa", "bbb" } }, "bbb\n");
    try expectEqual(0, texts.paths.len);
    try expectEqualStrings("bbb", texts.shas[0]);
    const args = try authorArgs(a, "abc123", "ada@example.com");
    try expectEqualStrings("--fixed-strings", args[2]);
    try expectEqualStrings("--author=<ada@example.com>", args[3]);
}

test "a date that is not raw has no author" {
    try expectEqual(null, authorOf("a", "e", "yesterday"));
    try expectEqual(null, authorOf("a", "e", "1700000000 +01:00"));
    try expectEqual(0, authorOf("a", "e", "0 +0000").?.offset);
}
