//! The executors of the diff and merge tools GitDesk knows: those installed, a file compared in
//! one, and a conflicted file merged in one (docs/decisions.md). git starts the tool, as Tower has
//! it do: `git difftool` and `git mergetool`, with the tool GitDesk names defined on their command
//! line by `-c`, over whatever the person's config names, and nothing written to a config. A tool
//! the person added comes with its own command, which git is handed the same way, as one word of
//! its command line that no shell reads before git does
//! (docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md).
//!
//! git hands a tool copies of the versions it compares, in the temporary folder, and deletes them
//! once the tool's command returns. A file compared outlives the call: `git difftool` runs beside
//! GitDesk, and the call ends once it started. A file merged ends the call as the tool closes,
//! and git adds it where the tool saved it; a cancel ends git and leaves the tool open, its
//! copies in the temporary folder, and the file as the conflict left it.

const std = @import("std");
const builtin = @import("builtin");
const Io = std.Io;
const shared = @import("shared.zig");
const git = @import("git.zig");
const changes = @import("changes.zig");
const conflicts = @import("conflicts.zig");
const Work = @import("work.zig").Work;
const t = shared.t;

const literal = git.literal;

/// A tool GitDesk knows: how it is found, and the command of git's `cmd` that compares two files
/// and merges three in it, after its program, as git's own definitions of such tools have them.
const Tool = struct {
    /// What `Program.id` names it by.
    id: []const u8,
    name: []const u8,
    /// The program, on the search path, else at the first of `at` that is there.
    program: []const u8,
    at: []const []const u8 = &.{},
    /// Where the developer folder `xcode-select` names holds it, the folder it is found in.
    in_developer_folder: bool = false,
    diff: []const u8,
    merge: []const u8,
    /// Whether its exit code says whether the merge was saved: where it doesn't, git compares the
    /// file with what it was before.
    trusts_exit_code: bool = false,
};

/// The tools GitDesk knows on the platform it runs on, by name; none where git starts no tool
/// through a shell of `sh`.
const known: []const Tool = switch (builtin.os.tag) {
    .macos => &.{
        // Xcode's, whose `opendiff` returns once FileMerge opened, and waits while its output is a pipe.
        .{
            .id = "filemerge",
            .name = "FileMerge",
            .program = "opendiff",
            .in_developer_folder = true,
            .diff = "\"$LOCAL\" \"$REMOTE\" | cat",
            .merge = "\"$LOCAL\" \"$REMOTE\" -ancestor \"$BASE\" -merge \"$MERGED\" | cat",
        },
        // As Kaleidoscope's help defines it.
        .{
            .id = "kaleidoscope",
            .name = "Kaleidoscope",
            .program = "ksdiff",
            .diff = "--partial-changeset --relative-path \"$MERGED\" -- \"$LOCAL\" \"$REMOTE\"",
            .merge = "--merge --output \"$MERGED\" --base \"$BASE\" -- \"$LOCAL\" \"$REMOTE\"",
            .trusts_exit_code = true,
        },
        vscode,
    },
    .windows => &.{},
    else => &.{vscode},
};

/// Visual Studio Code, whose `code` waits for the tab it opened to close; on macOS, the program of
/// its app where none is on the search path.
const vscode: Tool = .{
    .id = "vscode",
    .name = "Visual Studio Code",
    .program = "code",
    .at = if (builtin.os.tag == .macos)
        &.{"/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code"}
    else
        &.{},
    .diff = "--wait --diff \"$LOCAL\" \"$REMOTE\"",
    .merge = "--wait --merge \"$REMOTE\" \"$LOCAL\" \"$BASE\" \"$MERGED\"",
};

/// The name of the tool git is handed, which the `-c` of the command defines.
const defined = "gitdesk";

/// The tools installed, each a diff and a merge tool.
pub fn list(work: *Work) !t.CompareTools {
    var found: std.ArrayList(t.Program) = .empty;
    for (known) |tool| {
        if (try programOf(work, tool) == null) continue;
        try found.append(work.arena, .{ .id = tool.id, .name = tool.name });
    }
    return .{ .diffTools = found.items, .mergeTools = found.items };
}

/// Compares the file of `request` in its tool, as its diff shows it, and returns once git started
/// it: git runs beside GitDesk until the tool's command returns, and deletes its copies then. A file
/// that changed nothing fails, and no tool opens.
pub fn diff(work: *Work, request: t.DiffToolRequest) !void {
    try work.inSubject();
    const r = &work.run;
    const a = work.arena;
    const cmd = try commandOf(work, request.tool, .diff);
    const path = request.of.path();
    // What is compared, after `git diff` or `git difftool`: the change of the working tree against
    // the last commit, or against nothing on a branch without one or of a file not tracked, and a
    // file of commits from before the oldest to the newest.
    const compared: []const []const u8 = switch (request.of) {
        .working => if (try tracked(r, path))
            &.{ if (try changes.hasHead(r)) "HEAD" else try changes.emptyTree(r), "--", path }
        else
            &.{ "--no-index", "--", "/dev/null", path },
        .commit => |commits| shas: {
            if (commits.shas.len == 0) return r.fail("no commit is named", .{});
            break :shas &.{ try changes.beforeOldest(r, commits.shas), commits.shas[0], "--", path };
        },
    };
    // `git diff --quiet` says that the file differs with exit code 1.
    const quiet = try concat(a, &.{ &.{ literal, "diff", "--quiet" }, compared });
    const output = try r.exec(quiet);
    switch (output.code) {
        1 => {},
        0 => return r.fail("{s} has no change to compare", .{path}),
        else => return r.failed(quiet, output),
    }
    const args = try concat(a, &.{
        &.{ literal, "-c", try a.print("difftool.{s}.cmd={s}", .{ defined, cmd.line }), "difftool", "--no-prompt" },
        &.{ "--tool=" ++ defined, "--no-symlinks" },
        compared,
    });
    try beside(work, args);
}

/// Merges the conflicted file of `request` in its tool, and waits for it to close: git adds the file
/// where the tool saved it, and leaves it conflicted where it didn't. Of a file a side deleted, git
/// asks on a terminal, and no tool opens: it fails.
pub fn merge(work: *Work, request: t.MergeToolRequest) !void {
    try work.inSubject();
    const r = &work.run;
    const a = work.arena;
    const cmd = try commandOf(work, request.tool, .merge);
    const path = request.path;
    const stages = try conflicts.stagesOf(r, path);
    if (!stages.conflicted()) return r.fail("{s} is not conflicted", .{path});
    if (!stages.has(2) or !stages.has(3))
        return r.fail("{s} was deleted on one side, and has nothing to merge", .{path});
    const args: []const []const u8 = &.{
        literal,
        "-c",
        try a.print("mergetool.{s}.cmd={s}", .{ defined, cmd.line }),
        "-c",
        try a.print("mergetool.{s}.trustExitCode={}", .{ defined, cmd.trusts_exit_code }),
        // No backup and no copy left beside the file: git's copies are in the temporary folder.
        "-c",
        "mergetool.keepBackup=false",
        "-c",
        "mergetool.keepTemporaries=false",
        "-c",
        "mergetool.writeToTemp=true",
        "-c",
        "mergetool.hideResolved=false",
        "mergetool",
        "--no-prompt",
        "--tool=" ++ defined,
        "--",
        path,
    };
    const output = try r.exec(args);
    if (output.code == 0) return;
    // A tool whose exit code says nothing, closed with the file unsaved: git asks whether the merge
    // succeeded, and reads no answer. The file stays conflicted, which the status read after says.
    // A command of the person's that the shell couldn't run, or that said why it failed, says so.
    if (std.mem.find(u8, output.stdout, "seems unchanged") != null) {
        if (!cmd.custom) return;
        const said = try shellSaid(a, output.stderr);
        if (said.len == 0) return;
        return r.fail("{s}", .{said});
    }
    return r.failed(args, output);
}

/// A command git runs a tool with: GitDesk's, after the program of a tool it knows, or the
/// person's own as they wrote it.
const Command = struct {
    line: []const u8,
    trusts_exit_code: bool,
    /// The person's own.
    custom: bool,
};

/// The command of `tool` that compares two files, or merges three.
fn commandOf(work: *Work, tool: t.CompareTool, of: enum { diff, merge }) !Command {
    switch (tool) {
        .custom => |own| return .{ .line = own.cmd, .trusts_exit_code = own.trustsExitCode, .custom = true },
        .known => |id| {
            const r = &work.run;
            const found = for (known) |each| {
                if (std.mem.eql(u8, each.id, id)) break each;
            } else return r.fail("GitDesk knows no tool {s}", .{id});
            const program = try programOf(work, found) orelse return notFound(r, found);
            const after = switch (of) {
                .diff => found.diff,
                .merge => found.merge,
            };
            return .{
                .line = try std.mem.concat(work.arena, u8, &.{ try quoted(work.arena, program), " ", after }),
                .trusts_exit_code = found.trusts_exit_code,
                .custom = false,
            };
        },
    }
}

/// What the shell and the person's command printed to the error output of `git mergetool`: its
/// lines but git's own, which say the merge failed.
fn shellSaid(a: std.mem.Allocator, stderr: []const u8) ![]const u8 {
    var kept: std.ArrayList(u8) = .empty;
    var lines = std.mem.splitScalar(u8, stderr, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trimEnd(u8, raw, " \r");
        if (line.len == 0 or std.mem.startsWith(u8, line, "merge of ")) continue;
        if (kept.items.len != 0) try kept.append(a, '\n');
        try kept.appendSlice(a, line);
    }
    return kept.items;
}

fn notFound(r: *git.Run, tool: Tool) git.Error {
    return r.fail("{s} was not found: its program {s} is not installed", .{ tool.name, tool.program });
}

/// The absolute path of the program of `tool`: on the search path git has, else where the tool
/// is installed; null where it is not there.
fn programOf(work: *Work, tool: Tool) !?[]const u8 {
    const a = work.arena;
    if (tool.in_developer_folder) {
        const folder = try developerFolder(work) orelse return null;
        const path = try std.fs.path.join(a, &.{ folder, "usr", "bin", tool.program });
        return if (runs(work.io, path)) path else null;
    }
    if (work.run.git.env.get("PATH")) |search| {
        var folders = std.mem.splitScalar(u8, search, std.fs.path.delimiter);
        while (folders.next()) |folder| {
            if (!std.fs.path.isAbsolute(folder)) continue;
            const path = try std.fs.path.join(a, &.{ folder, tool.program });
            if (runs(work.io, path)) return path;
        }
    }
    for (tool.at) |path| if (runs(work.io, path)) return path;
    return null;
}

/// The developer folder `xcode-select` names, which Xcode's programs are in; null where it names
/// none, or is not there. With the Command Line Tools alone, it names theirs, which holds no
/// FileMerge.
fn developerFolder(work: *Work) !?[]const u8 {
    const program = "/usr/bin/xcode-select";
    if (!runs(work.io, program)) return null;
    const ran = std.process.run(work.arena, work.io, .{
        .exe = .{ .path = Io.Dir.cwd() },
        .argv = &.{ program, "--print-path" },
        .environ_map = &work.run.git.env,
        .stdout_limit = .limited(64 * 1024),
        .stderr_limit = .limited(64 * 1024),
    }) catch |e| switch (e) {
        error.OutOfMemory, error.Canceled => |other| return other,
        else => return null,
    };
    if (!ran.term.success()) return null;
    const folder = std.mem.trim(u8, ran.stdout, " \r\n");
    return if (std.fs.path.isAbsolute(folder)) folder else null;
}

/// Whether `path` is a file that runs.
fn runs(io: Io, path: []const u8) bool {
    const cwd = Io.Dir.cwd();
    const stat = cwd.statFile(io, path, .{}) catch return false;
    if (stat.kind != .file) return false;
    cwd.access(io, path, .{ .execute = true }) catch return false;
    return true;
}

/// Whether the index or the last commit has the file `path`, as the diff of a change has it
/// (`changes.diff`).
fn tracked(r: *git.Run, path: []const u8) !bool {
    return r.succeeds(if (try changes.hasHead(r))
        &.{ literal, "ls-files", "--error-unmatch", "--with-tree=HEAD", "--", path }
    else
        &.{ literal, "ls-files", "--error-unmatch", "--", path });
}

/// `text` as one word of `sh`: in single quotes, each of its own written as `'\''`.
fn quoted(a: std.mem.Allocator, text: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(a);
    try out.append(a, '\'');
    for (text) |c| if (c == '\'') try out.appendSlice(a, "'\\''") else try out.append(a, c);
    try out.append(a, '\'');
    return out.toOwnedSlice(a);
}

fn concat(a: std.mem.Allocator, parts: []const []const []const u8) ![]const []const u8 {
    return std.mem.concat(a, []const u8, parts);
}

/// Starts `git <args>` beside GitDesk, in the working tree, with what it prints thrown away, and
/// returns once it started: `sh` starts it in the background and ends, and no process of GitDesk
/// waits for it.
fn beside(work: *Work, args: []const []const u8) !void {
    const r = &work.run;
    const a = work.arena;
    const argv = try concat(a, &.{
        &.{ "/bin/sh", "-c", "\"$0\" \"$@\" </dev/null >/dev/null 2>&1 &", r.git.program },
        args,
    });
    var child = std.process.spawn(work.io, .{
        .exe = .{ .path = Io.Dir.cwd() },
        .argv = argv,
        .cwd = .{ .path = r.cwd },
        .environ_map = r.env orelse &r.git.env,
        .stdin = .ignore,
        .stdout = .ignore,
        .stderr = .ignore,
        // A group of its own, which no signal to GitDesk's reaches.
        .pgid = 0,
    }) catch |e| switch (e) {
        error.Canceled, error.OutOfMemory => |other| return other,
        else => return r.fail("git could not be started in {s}, as sh could not", .{r.cwd}),
    };
    const term = try child.wait(work.io);
    if (!term.success()) return r.fail("git could not be started in {s}, as sh could not", .{r.cwd});
}

test "a word of sh keeps its quotes" {
    const a = std.testing.allocator;
    const word = try quoted(a, "/Apps/It's here/code");
    defer a.free(word);
    try std.testing.expectEqualStrings("'/Apps/It'\\''s here/code'", word);
}
