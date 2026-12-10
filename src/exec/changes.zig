//! The executors of the working tree and of commits: the diff of a file,
//! the pages of the history, the index, a commit, throwing changes away and
//! writing a file. Each runs in the working tree of the call's subject.

const std = @import("std");
const Io = std.Io;
const Always = @import("uim").Always;
const shared = @import("shared.zig");
const git = @import("git.zig");
const disk = @import("disk.zig");
const status_of = @import("status.zig");
const history_of = @import("history.zig");
const what_waits = @import("waiting.zig");
const patch_of = @import("patch.zig");
const stash_of = @import("stash.zig");
const submodules = @import("submodules.zig");
const diff_syntax = @import("diff_syntax.zig");
const images = @import("images.zig");
const signing = @import("signing.zig");
const Work = @import("work.zig").Work;
const t = shared.t;

const literal = git.literal;

// ---- diffs ----

/// How much of a diff is read. A diff that is longer is capped: it is
/// reported as one that can't be expanded.
pub const diff_cap = 4 * 1024 * 1024;

/// The lines of context around a change, the same with a line more, and a patch that holds the
/// whole file.
const context = "-U3";
const more_context = "-U4";
const whole_file = "-U1000000";

/// What a patch asks for beside its command and what it compares: `lines` of context, and white
/// space hidden or not.
const PatchOptions = struct {
    lines: []const u8,
    hide_whitespace: bool,
};

/// Adds the command `command` for a patch as `options` say, then `what` to compare, and returns
/// the place of its lines of context among `args`. Every patch is asked for without a diff program
/// of the user's and without colours.
fn patch(
    a: std.mem.Allocator,
    args: *std.ArrayList([]const u8),
    command: []const []const u8,
    options: PatchOptions,
    what: []const []const u8,
) !usize {
    try args.appendSlice(a, command);
    // The blobs of its `index` line whole, which the colours read (`diff_syntax.zig`).
    try args.appendSlice(a, &.{ "--no-ext-diff", "--no-color", "--full-index" });
    // A change of white space alone is no change (docs/decisions.md, "Hide Whitespace").
    if (options.hide_whitespace) try args.append(a, "-w");
    try args.append(a, options.lines);
    const at = args.items.len - 1;
    try args.appendSlice(a, what);
    return at;
}

/// Reads the diff the request names: the hunks of its file, each of which says whether it can
/// still grow up and down. A diff of commits without a file has no hunks: it is of several
/// files, which it lists.
///
/// An expanded diff is cut out of the patch of the whole file: the changes,
/// the context around them and the lines the request names.
///
/// While the request hides white space, every patch is read with `-w`, the one with a line more
/// of context too; a file that changes nothing but white space has a patch that names no file.
pub fn diff(work: *Work, request: t.DiffRequest) !t.LoadedDiff {
    try work.inSubject();
    const r = &work.run;
    const lines: PatchOptions = .{
        .lines = if (request.extent == .plain) context else whole_file,
        .hide_whitespace = request.hideWhitespace,
    };
    const of = request.of();
    const file = of.path();

    var args: std.ArrayList([]const u8) = .empty;
    const a = work.arena;
    // A patch of a file that is not tracked ends with exit code 1: it differs from nothing.
    var differs_from_nothing = false;
    const lines_at = switch (of) {
        .working => |working| at: {
            const path = working.path;
            const head = try hasHead(r);
            // A file the index has, or the last commit: one `git rm`, `git rm --cached` or the old
            // path of a `git mv` took from the index is a deletion the status names.
            const tracked = try r.succeeds(if (head)
                &.{ literal, "ls-files", "--error-unmatch", "--with-tree=HEAD", "--", path }
            else
                &.{ literal, "ls-files", "--error-unmatch", "--", path });
            if (!tracked) {
                if (try untrackedOther(work, path)) |other| return other;
                differs_from_nothing = true;
                break :at try patch(a, &args, &.{ "diff", "--no-index" }, lines, &.{ "--", "/dev/null", path });
            }
            // The file as the working tree has it, against the last commit, or against nothing
            // on a branch without one. The plumbing command: `git diff` refreshes the index,
            // and writes it under its lock.
            const base = if (head) "HEAD" else try emptyTree(r);
            break :at try patch(a, &args, &.{ literal, "diff-index", "-p" }, lines, &.{ base, "--", path });
        },
        // The files, and the signature of one commit (docs/decisions.md).
        .commits => |commits| {
            var listed = try filesOf(r, commits.shas);
            if (commits.shas.len == 1) listed.signature = try signing.signatureOf(r, commits.shas[0]);
            return listed;
        },
        .commit => |commits| at: {
            const shas = commits.shas;
            if (shas.len == 0) return r.fail("no commit is named", .{});
            // One commit as the list of its files has it (docs/adr/index.md#0146). Several commits
            // as the history lists them, newest first: from before the oldest to the newest.
            const at = if (shas.len == 1)
                try patch(a, &args, &([_][]const u8{literal} ++ show_one), lines, &.{shas[0]})
            else
                try patch(a, &args, &.{ literal, "diff" }, lines, &.{ try beforeOldest(r, shas), shas[0] });
            try args.appendSlice(a, &.{ "--", commits.path });
            break :at at;
        },
        .stash => |stash| at: {
            // The stash of the current branch, by its commit
            // (docs/adr/0247-a-stash-is-of-the-branch-it-was-made-on-as-github-desktop-marks-it.md).
            // It is a commit of the working tree on the commit it was made on, and the files it took
            // untracked are in its third parent, a commit of them alone: such a file is new, against
            // nothing.
            const sha = (try stash_of.ofCurrentBranch(r)).sha;
            const untracked_of_stash = try a.print("{s}^3", .{sha});
            const untracked_file = try a.print("{s}:{s}", .{ untracked_of_stash, stash.path });
            const at = if (try r.succeeds(&.{ "cat-file", "-e", untracked_file }))
                try patch(a, &args, &.{ literal, "diff" }, lines, &.{ try emptyTree(r), untracked_of_stash })
            else
                try patch(a, &args, &.{ literal, "diff" }, lines, &.{ try a.print("{s}^1", .{sha}), sha });
            try args.appendSlice(a, &.{ "--", stash.path });
            break :at at;
        },
    };

    const output = r.execLimited(args.items, diff_cap) catch |e| switch (e) {
        error.OutputTooLong => return .{ .path = file, .content = .tooLong },
        else => |other| return other,
    };
    // `git diff --no-index` says that the file differs with exit code 1, and that it couldn't
    // read it with exit code 1 too, and words on stderr.
    const differs = differs_from_nothing and output.code == 1 and output.stderr.len == 0;
    if (output.code != 0 and !differs) return r.failed(args.items, output);
    // Where Git LFS is missing, git can't run the filter of a file it stores to compare it: it says
    // so, and exits with 0 and no patch.
    if (output.stdout.len == 0 and output.stderr.len != 0) if (work.repository) |tree| if (work.lfsMissing(tree)) {
        // git's words are the cause.
        return switch (r.failed(args.items, output)) {
            error.OutOfMemory => error.OutOfMemory,
            else => error.LfsNotFound,
        };
    };
    const read = try patch_of.parse(a, output.stdout);
    var loaded: t.LoadedDiff = .{
        .path = file,
        .content = if (read.binary) .binary else .text,
        .notUtf8 = read.not_utf8,
    };
    // The hunks of several files are no diff of one.
    if (file == null or read.files > 1) return loaded;
    // A binary that is an image shows its versions, as GitHub Desktop shows them (docs/decisions.md).
    if (read.binary) return if (images.formatOf(file.?)) |format|
        imageDiff(work, of, format, read) catch |e| switch (e) {
            error.OutputTooLong => .{ .path = file, .content = .tooLong },
            else => |other| return other,
        }
    else
        loaded;
    // A file stored with Git LFS is a pointer in git, whose lines say nothing to read: its sizes are
    // shown in their place.
    if (patch_of.lfsSizes(read.hunks)) |sizes| return .{ .path = file, .content = .lfs, .lfsSizes = sizes };
    // git leaves a file out of the patch where white space alone changed, and where nothing did: a
    // new file, even an empty one, and a change of its mode alone are named. The same patch
    // showing white space tells which.
    loaded.onlyWhitespace = request.hideWhitespace and read.files == 0 and
        try namedShowingWhitespace(r, args.items, lines_at);
    loaded.hunks = read.hunks;
    // A file that is new or deleted is shown whole, and so is the whole file: no hunk grows.
    if (!read.whole) switch (request.extent) {
        .plain => {
            // Where the lines of the last hunk can't tell whether the file goes on after it, the
            // same patch with a line more of context can.
            const ends = patch_of.lastEndsFile(read.hunks) orelse
                !try linesAfter(r, args.items, lines_at, read.hunks);
            patch_of.grow(read.hunks, ends);
        },
        .wholeFile => {},
        .expanded => |expanded| {
            // The patch of the whole file is one hunk.
            var all: std.ArrayList(t.DiffLine) = .empty;
            for (read.hunks) |hunk| try all.appendSlice(a, hunk.lines);
            loaded.hunks = try patch_of.expanded(a, all.items, expanded.shown);
        },
    };
    // A line that is not UTF-8 has text in place of its bytes, which no colour of its file fits.
    if (loaded.notUtf8 or loaded.hunks.len == 0) return loaded;
    // The new file of a change is the working tree's; any other side, the blob its patch names.
    const new: diff_syntax.Source = switch (of) {
        .working => .{ .tree = try std.fs.path.join(a, &.{ work.repository.?, file.? }) },
        else => if (read.new_blob) |id| .{ .blob = id } else .none,
    };
    loaded.hunks = try diff_syntax.colour(r, work.x.colouring(), .{
        .path = file.?,
        .old = if (read.old_blob) |id| .{ .blob = id } else .none,
        .new = new,
        .context_of_new = request.hideWhitespace,
    }, loaded.hunks);
    return loaded;
}

/// The diff of the image of `format` that `read`, its patch, says is binary: its old version, the
/// blob the patch names, and its new one, of a change the working tree's file, else the blob the
/// patch names; a side the patch names no blob of is none, as in a diff that adds or deletes the
/// image. A version longer than `diff_cap` fails as `OutputTooLong`, and a diff without either
/// side, such as of a file the working tree no longer has, is that of a binary.
fn imageDiff(work: *Work, of: t.DiffOf, format: t.ImageFormat, read: patch_of.Patch) !t.LoadedDiff {
    const r = &work.run;
    const path = of.path().?;
    const old = if (read.old_blob) |id| try images.read(r, format, .{ .blob = id }, diff_cap) else null;
    const new = if (read.new_blob) |id| try images.read(r, format, switch (of) {
        .working => .{ .tree = try std.fs.path.join(work.arena, &.{ work.repository.?, path }) },
        else => .{ .blob = id },
    }, diff_cap) else null;
    if (old == null and new == null) return .{ .path = path, .content = .binary };
    return .{ .path = path, .content = .image, .oldImage = old, .newImage = new };
}

/// The diff of `path`, which git doesn't track, where it is no file `git diff --no-index` reads:
/// a link, which shows its target as git shows a link's, as a line without a line end, whether it
/// names a file or a folder, which `git diff --no-index` would read through; and a folder, which
/// the status names where it holds a repository of its own, and has no diff. Null for any other.
fn untrackedOther(work: *Work, path: []const u8) !?t.LoadedDiff {
    const r = &work.run;
    const on_disk = try std.fs.path.join(work.arena, &.{ work.repository.?, path });
    const cwd = Io.Dir.cwd();
    const stat = cwd.statFile(work.io, on_disk, .{ .follow_symlinks = false }) catch return null;
    switch (stat.kind) {
        .directory => return r.fail("{s} is a repository of its own, which has no diff", .{path}),
        .sym_link => {
            var buffer: [std.fs.max_path_bytes]u8 = undefined;
            const len = cwd.readLink(work.io, on_disk, &buffer) catch |e| {
                const why = disk.why(e, .read) orelse return e;
                return r.fail("the link {s} can't be read, as {s}", .{ path, why });
            };
            const text = try work.arena.print(
                "diff --git a/{0s} b/{0s}\nnew file mode 120000\n--- /dev/null\n+++ b/{0s}\n" ++
                    "@@ -0,0 +1 @@\n+{1s}\n\\ No newline at end of file\n",
                .{ path, buffer[0..len] },
            );
            const read = try patch_of.parse(work.arena, text);
            return .{ .path = path, .content = .text, .notUtf8 = read.not_utf8, .hunks = read.hunks };
        },
        else => return null,
    }
}

/// Whether the file of the patch `args` asks for, with `hunks`, has a line after the last of
/// them: the same patch with a line more of context, the argument at `lines_at`, reaches further.
/// One too long to read is taken to.
fn linesAfter(r: *git.Run, args: []const []const u8, lines_at: usize, hunks: []const t.DiffHunk) !bool {
    const more = try r.arena.dupe([]const u8, args);
    more[lines_at] = more_context;
    const output = r.execLimited(more, diff_cap) catch |e| switch (e) {
        error.OutputTooLong => return true,
        else => |other| return other,
    };
    if (output.code != 0) return r.failed(more, output);
    return patch_of.linesAfter(hunks, (try patch_of.parse(r.arena, output.stdout)).hunks);
}

/// Whether the patch `args` asks for hiding white space, with `-w` right before its lines of
/// context at `lines_at`, names a file once it shows white space. One too long to read is taken to.
fn namedShowingWhitespace(r: *git.Run, args: []const []const u8, lines_at: usize) !bool {
    Always.at(.whitespace_hidden_right_before_the_context, std.mem.eql(u8, args[lines_at - 1], "-w"));
    const showing = try std.mem.concat(r.arena, []const u8, &.{ args[0 .. lines_at - 1], args[lines_at..] });
    const output = r.execLimited(showing, diff_cap) catch |e| switch (e) {
        error.OutputTooLong => return true,
        else => |other| return other,
    };
    if (output.code != 0) return r.failed(showing, output);
    return (try patch_of.parse(r.arena, output.stdout)).files != 0;
}

/// The diff of the commits `shas` without a file: the files they change, in git's order, with
/// a renamed file as a deleted and a new one. One commit is diffed against its first parent, the
/// first commit of a repository against nothing; several, newest first as the history lists them,
/// from before the oldest to the newest.
fn filesOf(r: *git.Run, shas: []const []const u8) !t.LoadedDiff {
    if (shas.len == 0) return r.fail("no commit is named", .{});
    const a = r.arena;
    const listed = [_][]const u8{ "--no-ext-diff", "--no-color", "--no-renames", "--name-status", "-z" };
    var args: std.ArrayList([]const u8) = .empty;
    if (shas.len == 1) {
        try args.appendSlice(a, &show_one);
        try args.appendSlice(a, &listed);
        try args.appendSlice(a, &.{ "--end-of-options", shas[0], "--" });
    } else {
        try args.append(a, "diff");
        try args.appendSlice(a, &listed);
        try args.appendSlice(a, &.{ "--end-of-options", try beforeOldest(r, shas), shas[0], "--" });
    }
    const listing = r.execLimited(args.items, diff_cap) catch |e| switch (e) {
        error.OutputTooLong => return .{ .content = .tooLong },
        else => |other| return other,
    };
    if (listing.code != 0) return r.failed(args.items, listing);
    var files: std.ArrayList(t.ChangedFile) = .empty;
    var fields = std.mem.splitScalar(u8, listing.stdout, 0);
    while (fields.next()) |status| {
        if (status.len == 0) continue;
        const path = fields.next() orelse break;
        try files.append(a, .{ .path = path, .kind = status_of.kindOfStatus(status[0]) });
    }
    return .{ .files = files.items };
}

/// The command that shows what one commit changes, the list of its files and the patch of one of
/// them: without its message or a signature's check, a merge commit against its first parent and
/// the first commit of a repository against nothing, whatever git's config says.
const show_one = [_][]const u8{ "show", "--format=", "--no-show-signature", "--diff-merges=first-parent", "--root" };

/// What the commits `shas`, newest first, are diffed from: the parent of the oldest, or the empty
/// tree where that is the first commit of the repository.
pub fn beforeOldest(r: *git.Run, shas: []const []const u8) ![]const u8 {
    const parent = try r.arena.print("{s}~1", .{shas[shas.len - 1]});
    const has_parent = try r.succeeds(&.{
        "rev-parse", "--verify", "--quiet", "--end-of-options", try r.arena.print("{s}^{{commit}}", .{parent}),
    });
    return if (has_parent) parent else emptyTree(r);
}

/// Whether the branch has a commit.
pub fn hasHead(r: *git.Run) !bool {
    return r.succeeds(&.{ "rev-parse", "--verify", "--quiet", "HEAD^{commit}" });
}

/// The id of the tree with nothing in it, in the hash of the repository. git knows that tree
/// without its being stored, and hashing it writes nothing.
pub fn emptyTree(r: *git.Run) ![]const u8 {
    return std.mem.trim(u8, try r.out(&.{ "hash-object", "-t", "tree", "/dev/null" }), " \r\n");
}

// ---- history ----

/// A page of the history of the commit `request.from`, whatever HEAD is now, or of the commits of
/// it a search finds: by a text, those that changed a file, with the file's path in each, or those
/// of one author.
pub fn log(work: *Work, request: t.HistoryPage) !t.HistoryResult {
    try work.inSubject();
    const r = &work.run;
    const remote_refs = try r.out(&.{ "for-each-ref", "--count=1", "--format=%(refname)", "refs/remotes" });
    const has_remote_refs = std.mem.trim(u8, remote_refs, " \r\n").len != 0;
    if (request.searches()) {
        const found = try history_of.Search.read(
            r,
            request.from,
            .{ .text = request.search, .file = request.file, .author = request.author },
            has_remote_refs,
            request.offset,
            request.limit,
        );
        return .{ .commits = found.commits, .total = found.total, .paths = found.paths };
    }
    const span: history_of.Span = .{ .offset = request.offset, .limit = request.limit, .order = request.order };
    const history = try history_of.History.read(r, request.from, has_remote_refs, span, null);
    return .{ .commits = history.commits, .total = history.total };
}

/// The newest entries of HEAD's reflog of the subject (`t.reflog_limit`).
pub fn reflog(work: *Work) !t.Reflog {
    try work.inSubject();
    return history_of.Reflog.read(&work.run, t.reflog_limit);
}

/// The commits of HEAD's history that may be related to an issue (`t.IssueCommitsRequest`).
pub fn issueCommits(work: *Work, request: t.IssueCommitsRequest) !t.IssueCommits {
    try work.inSubject();
    return history_of.related(&work.run, request);
}

// ---- the index and commits ----

/// Sets the index of `path`, or of every file, back to what the last
/// commit has: nothing, on a branch without one.
pub fn resetIndex(work: *Work, path: ?[]const u8) !void {
    try work.inSubject();
    const r = &work.run;
    const head = try hasHead(r);
    var args: std.ArrayList([]const u8) = .empty;
    // Every file is the pathspec `.`; a file is named as it is, not as a pattern.
    if (path != null) try args.append(work.arena, literal);
    try args.appendSlice(work.arena, if (head)
        &.{ "reset", "--quiet", "--" }
    else
        &.{ "rm", "-r", "--cached", "--force", "--quiet", "--ignore-unmatch", "--" });
    try args.append(work.arena, path orelse ".");
    _ = try r.out(args.items);
}

/// Adds the files of `paths` to the index as they are in the working tree, deleted ones too.
///
/// git reads the paths from a file, so their number is not held to what the system takes as the
/// arguments of a program.
pub fn add(work: *Work, paths: []const []const u8) !void {
    try work.inSubject();
    try addPaths(work, paths, git.paths_file);
}

/// `add` in the working tree the work's commands run in, with the paths in the file `paths_file` of
/// the git folder while git reads them.
pub fn addPaths(work: *Work, paths: []const []const u8, paths_file: []const u8) !void {
    const r = &work.run;
    const a = work.arena;
    if (paths.len == 0) {
        _ = try r.out(&.{ literal, "add", "--all", "--" });
        return;
    }
    var text: std.Io.Writer.Allocating = .init(a);
    for (paths) |path| {
        try text.writer.writeAll(path);
        try text.writer.writeByte(0);
    }
    const where = try work.writeInGitFolder(paths_file, "the paths", text.written());
    defer Io.Dir.cwd().deleteFile(work.io, where) catch {};
    const from = try a.print("--pathspec-from-file={s}", .{where});
    _ = try r.out(&.{ literal, "add", "--all", from, "--pathspec-file-nul" });
}

/// Applies the patch of picked lines `request` names: to the index, the lines a commit takes,
/// or taken back out of the working tree, the lines a discard throws away
/// (docs/adr/index.md#0113). A file git
/// doesn't track is added to the index as one it is to track first, with no lines, so that its
/// lines are added as those of any file. git applies the whole patch or none of it, and refuses
/// one whose lines are not those of the file any more.
pub fn apply(work: *Work, request: t.Patch) !void {
    try work.inSubject();
    switch (request.action) {
        .stage => try stage(work, request.files, git.patch_file),
        .discard => {
            const where = try writtenPatch(work, request.files, git.patch_file);
            defer Io.Dir.cwd().deleteFile(work.io, where) catch {};
            _ = try work.run.out(&.{ "apply", "--reverse", "--whitespace=nowarn", "--", where });
        },
    }
}

/// Adds the patch of picked lines `files` to the index the work's commands use, as `apply` stages
/// it, with the patch in the file `patch_file` of the git folder while git reads it.
pub fn stage(work: *Work, files: []const t.FilePatch, patch_file: []const u8) !void {
    const r = &work.run;
    const a = work.arena;
    const where = try writtenPatch(work, files, patch_file);
    defer Io.Dir.cwd().deleteFile(work.io, where) catch {};
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(a, &.{ literal, "add", "--intent-to-add", "--" });
    for (files) |file| try args.append(a, file.path);
    _ = try r.out(args.items);
    _ = try r.out(&.{ "apply", "--cached", "--whitespace=nowarn", "--", where });
}

/// The patch of `files` written to the file `name` of the git folder, whose path it returns, which
/// the caller deletes.
fn writtenPatch(work: *Work, files: []const t.FilePatch, name: []const u8) ![]const u8 {
    if (files.len == 0) return work.run.fail("the patch names no file", .{});
    var text: std.Io.Writer.Allocating = .init(work.arena);
    for (files) |file| try writePatch(&text.writer, file);
    return work.writeInGitFolder(name, "the patch", text.written());
}

/// Writes the patch of `file`: its headers, which name it on both sides, and its hunks.
fn writePatch(w: *std.Io.Writer, file: t.FilePatch) !void {
    try w.writeAll("diff --git ");
    try quoted(w, "a/", file.path);
    try w.writeByte(' ');
    try quoted(w, "b/", file.path);
    try w.writeAll("\n--- ");
    try quoted(w, "a/", file.path);
    try w.writeAll("\n+++ ");
    try quoted(w, "b/", file.path);
    try w.writeByte('\n');
    for (file.hunks) |hunk| {
        try w.print("@@ -{d},{d} +{d},{d} @@\n", .{ hunk.oldStart, hunk.oldLines, hunk.newStart, hunk.newLines });
        for (hunk.lines) |line| {
            try w.writeByte(switch (line.kind) {
                .context => ' ',
                .added => '+',
                .removed => '-',
            });
            try w.writeAll(line.text);
            try w.writeByte('\n');
            if (line.noNewline) try w.writeAll("\\ No newline at end of file\n");
        }
    }
}

/// `prefix` and `path` as git reads a quoted name of a patch: in double quotes, with a backslash
/// before a quote and a backslash, and an escape for a control character. Any other byte is
/// itself, so a path is taken as it is.
fn quoted(w: *std.Io.Writer, prefix: []const u8, path: []const u8) !void {
    try w.writeByte('"');
    try w.writeAll(prefix);
    for (path) |c| switch (c) {
        '"', '\\' => {
            try w.writeByte('\\');
            try w.writeByte(c);
        },
        '\n' => try w.writeAll("\\n"),
        '\t' => try w.writeAll("\\t"),
        0...8, 11...31, 127 => try w.print("\\{o:0>3}", .{c}),
        else => try w.writeByte(c),
    };
    try w.writeByte('"');
}

/// Commits the index with the message, or replaces the last commit with it. The message is kept as
/// it is but for the white space around its lines, its lines that start with `#` too, whatever
/// `commit.cleanup` says, as a squash keeps it (`rewrite.zig`).
pub fn commit(work: *Work, request: t.CommitMessage) !void {
    try work.inSubject();
    const a = work.arena;
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(a, &.{ "commit", "--quiet", "--cleanup=whitespace" });
    // A `fixup!` or a `squash!` has git's summary, of the commit it names; a squash's message of
    // its own follows it, where it has one, else git writes it with no editor.
    if (request.fixup) |of| try args.append(a, try a.print("--{t}={s}", .{ of.how, of.sha }));
    if (request.fixup == null or request.summary.len != 0) {
        try args.appendSlice(a, &.{ "-m", request.summary });
        if (request.description.len != 0) try args.appendSlice(a, &.{ "-m", request.description });
    } else if (request.fixup.?.how == .squash) try args.append(a, "--no-edit");
    if (request.amend) try args.append(a, "--amend");
    if (request.allowEmpty) try args.append(a, "--allow-empty");
    for (request.options) |option| try args.append(a, switch (option) {
        .bypassHooks => "--no-verify",
        .signedOffBy => "--signoff",
    });
    _ = try work.run.out(args.items);
}

/// Takes back the last commit: its changes are changes of the working tree again.
pub fn resetSoft(work: *Work) !void {
    try work.inSubject();
    _ = try work.run.out(&.{ "reset", "--quiet", "--soft", "HEAD~1" });
}

/// Takes back the first commit of the branch HEAD is on, `sha`, as GitHub Desktop does: the files
/// of it the working tree lacks are put back, the branch's ref is deleted where it still names
/// `sha`, so HEAD is on the branch without a commit, and the index is emptied, so every file is
/// one git doesn't track
/// (docs/adr/0271-the-first-commit-of-a-branch-is-undone-by-deleting-its-ref.md). It refuses
/// while something waits or a file is conflicted, on a detached HEAD, and where HEAD is not
/// `sha` or has a parent.
pub fn undoFirstCommit(work: *Work, sha: []const u8) !void {
    try work.inSubject();
    const r = &work.run;
    if (try what_waits.waiting(r)) |waiting|
        return r.fail("a {t} is in progress", .{waiting.operation()});
    if ((try r.out(&.{ "ls-files", "--unmerged", "-z" })).len != 0) return r.fail("a file is conflicted", .{});
    const ref = try r.exec(&.{ "symbolic-ref", "--quiet", "HEAD" });
    if (ref.code != 0) return r.fail("HEAD is on no branch", .{});
    const head = try r.exec(&.{ "rev-parse", "--verify", "--quiet", "HEAD^{commit}" });
    if (head.code != 0) return r.fail("the branch has no commit", .{});
    if (!std.mem.eql(u8, std.mem.trimEnd(u8, head.stdout, "\r\n"), sha))
        return r.fail("HEAD is not the commit {s}", .{sha});
    if (try r.succeeds(&.{ "rev-parse", "--verify", "--quiet", "HEAD^" }))
        return r.fail("the commit {s} has a parent", .{sha});

    // The files the commit has that the working tree lacks, deleted in it or in the index too.
    // The plumbing command: `git diff` refreshes the index, and writes it under its lock.
    const a = work.arena;
    const deleted = try r.out(&.{ "diff-index", "--name-only", "-z", "--no-renames", "--diff-filter=D", "HEAD" });
    var text: std.Io.Writer.Allocating = .init(a);
    var paths = std.mem.tokenizeScalar(u8, deleted, 0);
    while (paths.next()) |path| {
        const on_disk = try std.fs.path.join(a, &.{ work.repository.?, path });
        if (Io.Dir.cwd().statFile(work.io, on_disk, .{ .follow_symlinks = false })) |_| continue else |_| {}
        try text.writer.writeAll(path);
        try text.writer.writeByte(0);
    }
    if (text.written().len != 0) {
        const where = try work.writeInGitFolder(git.paths_file, "the paths", text.written());
        defer Io.Dir.cwd().deleteFile(work.io, where) catch {};
        const from = try a.print("--pathspec-from-file={s}", .{where});
        _ = try r.out(&.{ literal, "checkout", "HEAD", from, "--pathspec-file-nul" });
    }
    const branch = std.mem.trimEnd(u8, ref.stdout, "\r\n");
    _ = try r.out(&.{ "update-ref", "-m", "Reverting first commit", "-d", branch, sha });
    _ = try r.out(&.{ "rm", "-r", "--cached", "--force", "--quiet", "--ignore-unmatch", "--", "." });
}

// ---- discarding ----

/// Sets the index and the tracked files back to the last commit, and the submodules to the commits
/// it records: nothing is tracked on a branch without one.
pub fn resetHard(work: *Work) !void {
    try work.inSubject();
    const r = &work.run;
    if (try hasHead(r)) {
        _ = try r.out(&.{ "reset", "--quiet", "--hard", "HEAD" });
        try submodules.reset(r, null);
    } else {
        _ = try r.out(&.{ "rm", "-r", "--cached", "--force", "--quiet", "--ignore-unmatch", "--", "." });
    }
}

/// Deletes the files git doesn't track: the one at `path`, or all of them.
pub fn clean(work: *Work, path: ?[]const u8) !void {
    try work.inSubject();
    if (path) |file| {
        _ = try work.run.out(&.{ literal, "clean", "--force", "-d", "--quiet", "--", file });
    } else {
        _ = try work.run.out(&.{ "clean", "--force", "-d", "--quiet" });
    }
}

/// The file at `path` as the last commit has it; a submodule there checks out the commit it
/// records.
pub fn restoreFile(work: *Work, path: []const u8) !void {
    try work.inSubject();
    _ = try work.run.out(&.{ literal, "checkout", "--quiet", "HEAD", "--", path });
    try submodules.reset(&work.run, path);
}

// ---- files ----

/// Writes the file `request.path` of the working tree.
pub fn writeFile(work: *Work, request: t.FileText) !void {
    try work.inSubject();
    const path = try std.fs.path.join(work.arena, &.{ work.repository.?, request.path });
    Io.Dir.cwd().writeFile(work.io, .{ .sub_path = path, .data = request.text }) catch |e|
        return notWritten(work, request.path, e);
}

/// Fails the work as the file `path` of the working tree couldn't be written, `e` being why.
fn notWritten(work: *Work, path: []const u8, e: Io.Dir.WriteFileError) (git.Error || Io.Dir.WriteFileError) {
    return work.run.fail("{s} can't be written, as {s}", .{ path, disk.why(e, .write) orelse return e });
}

/// Adds the line `request.line` at the end of the file `request.path` of the working tree.
pub fn appendLine(work: *Work, request: t.FileLine) !void {
    try work.inSubject();
    const cwd = Io.Dir.cwd();
    const path = try std.fs.path.join(work.arena, &.{ work.repository.?, request.path });
    const old = cwd.readFileAlloc(work.io, path, work.arena, .limited(16 * 1024 * 1024)) catch |e| switch (e) {
        error.FileNotFound => "",
        else => {
            const why = disk.why(e, .read) orelse return e;
            return work.run.fail("{s} can't be read, as {s}", .{ request.path, why });
        },
    };
    const gap = if (old.len != 0 and old[old.len - 1] != '\n') "\n" else "";
    const text = try std.mem.concat(work.arena, u8, &.{ old, gap, request.line, "\n" });
    cwd.writeFile(work.io, .{ .sub_path = path, .data = text }) catch |e|
        return notWritten(work, request.path, e);
}
