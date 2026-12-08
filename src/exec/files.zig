//! The executors of the area Files: the files of a commit's tree (`git ls-tree`), the content of
//! one of them, coloured by its language (`git cat-file`), and the commit that last changed each
//! of its lines (`git blame`). Each runs in the working tree of the call's subject, and reads
//! nothing of the working tree's files: HEAD's are its last commit's.

const std = @import("std");
const Allocator = std.mem.Allocator;
const git = @import("git.zig");
const history_of = @import("history.zig");
const diff_syntax = @import("diff_syntax.zig");
const Work = @import("work.zig").Work;
const t = @import("shared.zig").t;
const Run = git.Run;

/// The files of the commit `request.rev` names, every folder's; none where HEAD has no commit.
pub fn tree(work: *Work, request: t.FilesRequest) !t.FileTree {
    try work.inSubject();
    const r = &work.run;
    const commit = try commitOf(r, request.rev) orelse {
        if (std.mem.eql(u8, request.rev, "HEAD")) return .{ .rev = request.rev };
        return r.fail("the repository has no commit {s}", .{request.rev});
    };
    const listed = try r.out(&.{ "ls-tree", "-r", "-z", "--full-tree", "--end-of-options", commit });
    return .{ .rev = request.rev, .commit = commit, .entries = try parseTree(r.arena, listed) };
}

/// The content of the file `request.path` of the commit `request.rev` names, its first
/// `t.file_limit` bytes, coloured by its language: binary where it holds a NUL in its first 8000
/// bytes or is not UTF-8, as git tells a binary, and too large past the limit.
pub fn content(work: *Work, request: t.FileAt) !t.FileContent {
    try work.inSubject();
    const r = &work.run;
    var out: t.FileContent = .{ .rev = request.rev, .path = request.path };
    const object = try blobOf(r, request) orelse {
        out.content = .missing;
        return out;
    };
    const read = try r.head(&.{ "cat-file", "blob", object }, t.file_limit + 1);
    switch (kindOf(read)) {
        .text => {},
        else => |kind| {
            out.content = kind;
            return out;
        },
    }
    const texts = try linesOf(r.arena, read);
    const spans = try diff_syntax.colourText(r, work.x.colouring(), request.path, read, texts.len);
    const lines = try r.arena.alloc(t.TextLine, texts.len);
    for (lines, texts, spans) |*line, text, syntax| line.* = .{ .text = text, .syntax = syntax };
    out.lines = lines;
    return out;
}

/// The commit that last changed each line of the file `request.path` of the commit
/// `request.rev` names, as `git blame` names it.
pub fn blame(work: *Work, request: t.FileAt) !t.Blame {
    try work.inSubject();
    const r = &work.run;
    if (try blobOf(r, request) == null) return .{ .rev = request.rev, .path = request.path };
    const said = try r.out(&.{ "blame", "--porcelain", request.rev, "--", request.path });
    const read = try parseBlame(r.arena, said);
    return .{ .rev = request.rev, .path = request.path, .commits = read.commits, .lines = read.lines };
}

/// The name of the file `at.path` of the commit `at.rev` as `git cat-file` reads it, `<rev>:<path>`;
/// null where the commit has no such file, or a submodule there, which has no content here.
fn blobOf(r: *Run, at: t.FileAt) !?[]const u8 {
    const object = try r.arena.print("{s}:{s}", .{ at.rev, at.path });
    const output = try r.exec(&.{ "cat-file", "-t", object });
    if (output.code != 0) return null;
    if (!std.mem.eql(u8, std.mem.trim(u8, output.stdout, " \r\n"), "blob")) return null;
    return object;
}

/// The sha of the commit `rev` names; null where it names none, as HEAD of a branch without a
/// commit.
fn commitOf(r: *Run, rev: []const u8) !?[]const u8 {
    const asked = try r.arena.print("{s}^{{commit}}", .{rev});
    // `rev` is HEAD or a sha the app core checked, never an option.
    const output = try r.exec(&.{ "rev-parse", "--verify", "--quiet", asked });
    if (output.code != 0) return null;
    return std.mem.trim(u8, output.stdout, " \r\n");
}

/// What `read`, the first bytes of a file up to one past `t.file_limit`, is.
pub fn kindOf(read: []const u8) t.FileContentKind {
    if (read.len > t.file_limit) return .tooLarge;
    if (std.mem.findScalar(u8, read[0..@min(read.len, 8000)], 0) != null) return .binary;
    if (!std.unicode.utf8ValidateSlice(read)) return .binary;
    return .text;
}

/// The lines of a text, without their line ends; the text after the last line end is a line where
/// it is not empty.
pub fn linesOf(a: Allocator, text: []const u8) Allocator.Error![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        if (lines.index == null and line.len == 0) break;
        try out.append(a, std.mem.trimEnd(u8, line, "\r"));
    }
    return out.items;
}

/// Reads what `git ls-tree -r -z` printed: a record `<mode> <type> <object>\t<path>` for each
/// file, ended by NUL.
pub fn parseTree(a: Allocator, text: []const u8) Allocator.Error![]const t.TreeEntry {
    var out: std.ArrayList(t.TreeEntry) = .empty;
    var records = std.mem.splitScalar(u8, text, 0);
    while (records.next()) |record| {
        const tab = std.mem.findScalar(u8, record, '\t') orelse continue;
        const path = record[tab + 1 ..];
        if (path.len == 0) continue;
        const mode = record[0 .. std.mem.findScalar(u8, record, ' ') orelse continue];
        const kind: t.TreeEntryKind = if (std.mem.eql(u8, mode, "160000"))
            .submodule
        else if (std.mem.eql(u8, mode, "120000"))
            .link
        else if (std.mem.eql(u8, mode, "100755"))
            .executable
        else
            .file;
        try out.append(a, .{ .path = path, .kind = kind });
    }
    return out.items;
}

/// The commits `git blame --porcelain` names, and for each line the place of its commit among them.
pub const Blamed = struct {
    commits: []const t.BlameCommit,
    lines: []const u32,
};

/// Reads what `git blame --porcelain` printed: for each line a header `<sha> <old> <new> [<count>]`,
/// the fields of its commit the first time it is named, and the line after a tab.
pub fn parseBlame(a: Allocator, text: []const u8) Allocator.Error!Blamed {
    var commits: std.ArrayList(t.BlameCommit) = .empty;
    var places: std.StringHashMapUnmanaged(u32) = .empty;
    var lines: std.ArrayList(u32) = .empty;
    // The commit of the header read last, and its fields as they come.
    var current: ?u32 = null;
    var name: []const u8 = "";
    var email: []const u8 = "";
    var time: []const u8 = "";
    var records = std.mem.splitScalar(u8, text, '\n');
    while (records.next()) |record| {
        if (record.len == 0) continue;
        // The line itself ends the record of its header.
        if (record[0] == '\t') {
            if (current) |place| try lines.append(a, place);
            current = null;
            continue;
        }
        if (current == null) {
            const sha = record[0 .. std.mem.findScalar(u8, record, ' ') orelse continue];
            if (sha.len < 40) continue;
            const got = try places.getOrPut(a, sha);
            if (!got.found_existing) {
                got.value_ptr.* = @intCast(commits.items.len);
                try commits.append(a, .{ .sha = sha, .summary = "" });
                name = "";
                email = "";
                time = "";
            }
            current = got.value_ptr.*;
            continue;
        }
        const commit = &commits.items[current.?];
        const space = std.mem.findScalar(u8, record, ' ') orelse continue;
        const key = record[0..space];
        const value = record[space + 1 ..];
        if (std.mem.eql(u8, key, "summary")) {
            commit.summary = value;
        } else if (std.mem.eql(u8, key, "author")) {
            name = value;
        } else if (std.mem.eql(u8, key, "author-mail")) {
            email = std.mem.trim(u8, value, "<>");
        } else if (std.mem.eql(u8, key, "author-time")) {
            time = value;
        } else if (std.mem.eql(u8, key, "author-tz")) {
            commit.author = history_of.authorOf(name, email, try a.print("{s} {s}", .{ time, value }));
        }
    }
    return .{ .commits = commits.items, .lines = lines.items };
}

// ---- tests ----

const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

test "a tree lists each file with its kind" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const text = "100644 blob aaa\tREADME.md\x00100755 blob bbb\tbin/run\x00" ++
        "120000 blob ccc\tlink\x00160000 commit ddd\tvendor/lib\x00";
    const entries = try parseTree(a, text);
    try expectEqual(4, entries.len);
    try expectEqualStrings("README.md", entries[0].path);
    try expectEqual(.file, entries[0].kind);
    try expectEqual(.executable, entries[1].kind);
    try expectEqual(.link, entries[2].kind);
    try expectEqualStrings("vendor/lib", entries[3].path);
    try expectEqual(.submodule, entries[3].kind);
    try expectEqual(0, (try parseTree(a, "")).len);
}

test "a file is text, binary with a NUL or not UTF-8, or too large" {
    try expectEqual(.text, kindOf("a\nb\n"));
    try expectEqual(.binary, kindOf("a\x00b"));
    try expectEqual(.binary, kindOf("\xff\xfe"));
    const large = try std.testing.allocator.alloc(u8, t.file_limit + 1);
    defer std.testing.allocator.free(large);
    @memset(large, 'a');
    try expectEqual(.tooLarge, kindOf(large));
}

test "a file's lines lose their line ends, and the end of the last is no line" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try expectEqual(2, (try linesOf(a, "a\r\nb\n")).len);
    try expectEqualStrings("a", (try linesOf(a, "a\r\nb\n"))[0]);
    try expectEqual(2, (try linesOf(a, "a\nb")).len);
    try expectEqual(0, (try linesOf(a, "")).len);
}

test "a blame names each commit once, and each line by the place of its commit" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const one = "1111111111111111111111111111111111111111";
    const two = "2222222222222222222222222222222222222222";
    const text = one ++ " 1 1 2\nauthor Ann\nauthor-mail <ann@example.com>\nauthor-time 1700000000\n" ++
        "author-tz +0100\nsummary First\nfilename a.txt\n\tline one\n" ++
        one ++ " 2 2\n\tline two\n" ++
        two ++ " 3 3 1\nauthor Bo\nauthor-mail <bo@example.com>\nauthor-time 1700000100\n" ++
        "author-tz -0330\nsummary Second\nprevious " ++ one ++ " a.txt\nfilename a.txt\n\tline three\n";
    const read = try parseBlame(a, text);
    try expectEqual(2, read.commits.len);
    try expectEqualStrings("First", read.commits[0].summary);
    try expectEqualStrings("Ann", read.commits[0].author.?.name);
    try expectEqualStrings("ann@example.com", read.commits[0].author.?.email);
    try expectEqual(60, read.commits[0].author.?.offset);
    try expectEqual(-210, read.commits[1].author.?.offset);
    try expectEqual(3, read.lines.len);
    try expectEqual(0, read.lines[0]);
    try expectEqual(0, read.lines[1]);
    try expectEqual(1, read.lines[2]);
}
