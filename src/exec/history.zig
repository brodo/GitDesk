//! The history of a commit as the status and the pages after it read it: a page of its commits
//! with `git log`, which of them a remote holds, and how many commits it has, which the executors
//! count once for each HEAD of a working tree (docs/architecture-executors.md).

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

    /// `limit` commits of the history of `tip` after its first `offset`:
    /// `HEAD`, or the sha of a commit, which git reads as itself whatever HEAD
    /// is. Null for a branch without a commit, which has none. Without a
    /// branch of a remote, every commit is unpushed. The count and the page are
    /// read at the same time; then which commits of the page a remote holds.
    /// `known` is the count where it is known, and then not counted again.
    pub fn read(
        r: *Run,
        tip: ?[]const u8,
        has_remote_refs: bool,
        offset: u32,
        limit: u32,
        known: ?u32,
    ) git.Error!History {
        const from = tip orelse return .{ .total = 0, .commits = &.{} };
        const a = r.arena;
        const io = r.io;
        const log_args = [_][]const u8{ "log", "-z", format, "--date=raw" } ++ decorations ++ [_][]const u8{
            "--no-color",                         "--no-show-signature",
            try a.print("--skip={d}", .{offset}), try a.print("--max-count={d}", .{limit}),
            "--end-of-options",                   from,
            "--",
        };
        const count_args = [_][]const u8{ "rev-list", "--count", "--end-of-options", from, "--" };
        // Every command is awaited before a failure returns: each uses the arena of the work.
        var count_read = if (known == null) io.async(out_beside, .{ r.*, .{&count_args} }) else null;
        var log_read = if (limit != 0) io.async(out_beside, .{ r.*, .{&log_args} }) else null;
        const count_out: ?git.Beside([]const u8) = if (count_read) |*f| f.await(io) else null;
        const log_out: ?git.Beside([]const u8) = if (log_read) |*f| f.await(io) else null;

        const total = if (count_out) |out| counted: {
            const counted = std.mem.trimEnd(u8, try out.take(r), "\r\n");
            break :counted std.fmt.parseInt(u32, counted, 10) catch 0;
        } else known.?;
        const out = log_out orelse return .{ .total = total, .commits = &.{} };
        const page = try parseLog(a, try out.take(r));
        if (has_remote_refs and page.len != 0) try markPushed(r, page);
        return .{ .total = total, .commits = page };
    }

    /// Marks the commits of `commits` that a branch of a remote holds as
    /// pushed. `git name-rev` names a commit after a branch of a remote it is
    /// reachable from, and walks only the commits newer than the oldest one
    /// it is asked about, so the cost grows with the page and not with the
    /// commits that are unpushed.
    fn markPushed(r: *Run, commits: []t.CommitInfo) git.Error!void {
        const a = r.arena;
        const args = try a.alloc([]const u8, commits.len + 2);
        args[0] = "name-rev";
        args[1] = "--refs=refs/remotes/*";
        for (commits, args[2..]) |commit, *arg| arg.* = commit.sha;
        var named: std.StringHashMapUnmanaged(void) = .empty;
        var lines = std.mem.tokenizeAny(u8, try r.out(args), "\r\n");
        while (lines.next()) |line| {
            const sha, const name = parseNamed(line) orelse continue;
            if (!std.mem.eql(u8, name, "undefined")) try named.put(a, sha, {});
        }
        for (commits) |*commit| commit.pushed = named.contains(commit.sha);
    }
};

/// A line of `git name-rev <sha>…`: the sha, and the name of the commit, `undefined` if it has none.
fn parseNamed(line: []const u8) ?struct { []const u8, []const u8 } {
    const space = std.mem.findScalar(u8, line, ' ') orelse return null;
    return .{ line[0..space], std.mem.trim(u8, line[space + 1 ..], " ") };
}

/// Reads the output of `git log -z --date=raw --decorate=full` with
/// `History.format`: a record per commit of its sha, its parents, its author's
/// name, email and date, its summary, the refs that point to it and its
/// description. A commit of more than one parent is a merge. The tags are
/// sorted by name; `pushed` is left false.
pub fn parseLog(a: Allocator, text: []const u8) Allocator.Error![]t.CommitInfo {
    var commits: std.ArrayList(t.CommitInfo) = .empty;
    var fields = std.mem.splitScalar(u8, text, 0);
    while (true) {
        var record: [History.fields][]const u8 = undefined;
        for (&record) |*field| field.* = fields.next() orelse return commits.items;
        const sha, const parents, const name, const email, const date, const summary, const refs, const body = record;
        if (sha.len == 0) continue;
        var tags: std.ArrayList([]const u8) = .empty;
        var names = std.mem.tokenizeSequence(u8, refs, ", ");
        while (names.next()) |ref| if (cut(ref, "tag: refs/tags/")) |tag| try tags.append(a, tag);
        std.mem.sort([]const u8, tags.items, {}, before);
        const description = std.mem.trimEnd(u8, body, "\r\n");
        try commits.append(a, .{
            .sha = sha,
            .summary = summary,
            .pushed = false,
            .tags = tags.items,
            .author = authorOf(name, email, date),
            .description = if (description.len != 0) description else null,
            .merge = std.mem.findScalar(u8, std.mem.trim(u8, parents, " "), ' ') != null,
        });
    }
}

/// The author of a commit from its name, email and raw date, `1700000000 -0330`; null for a date
/// that is not one.
fn authorOf(name: []const u8, email: []const u8, date: []const u8) ?t.Author {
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

test "name-rev names a commit after a branch of a remote, or calls it undefined" {
    const sha, const name = parseNamed("abc remotes/origin/main~2").?;
    try expectEqualStrings("abc", sha);
    try expectEqualStrings("remotes/origin/main~2", name);
    try expectEqualStrings("undefined", parseNamed("def undefined").?[1]);
    try expectEqual(null, parseNamed("ghi"));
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

test "a date that is not raw has no author" {
    try expectEqual(null, authorOf("a", "e", "yesterday"));
    try expectEqual(null, authorOf("a", "e", "1700000000 +01:00"));
    try expectEqual(0, authorOf("a", "e", "0 +0000").?.offset);
}
