//! The executors under a person's git config that changes what git prints: what they read is what
//! they read under git's defaults (docs/architecture-executors.md, "git's config").

const std = @import("std");
const sandbox = @import("sandbox.zig");
const Sandbox = sandbox.Sandbox;
const t = sandbox.t;
const expect = std.testing.expect;
const expectEqualStrings = std.testing.expectEqualStrings;

/// A global config that sets, to the value that changes git's output most, each key that changes
/// what a command the executors read prints: those GitDesk fixes and those it reads around.
const hostile =
    \\[init]
    \\defaultBranch = main
    \\[color]
    \\ui = always
    \\diff = always
    \\status = always
    \\branch = always
    \\decorate = always
    \\[diff]
    \\suppressBlankEmpty = true
    \\noprefix = true
    \\mnemonicPrefix = true
    \\external = /bin/false
    \\renames = copies
    \\relative = true
    \\context = 10
    \\[log]
    \\showRoot = false
    \\showSignature = true
    \\date = relative
    \\decorate = short
    \\abbrevCommit = true
    \\excludeDecoration = refs/tags/*
    \\[format]
    \\pretty = oneline
    \\[status]
    \\showUntrackedFiles = no
    \\renames = copies
    \\aheadBehind = false
    \\[core]
    \\quotePath = true
    \\[i18n]
    \\logOutputEncoding = ISO-8859-1
    \\
;

/// What the executors read of the repository `repo`: the diff of a change whose context holds a
/// blank line, the diffs of the first commit, which has no parent, and of the one after it, the
/// first page of the history, the status and a comparison.
const Reads = struct {
    working: t.LoadedDiff,
    first_file: t.LoadedDiff,
    first_files: t.LoadedDiff,
    second_file: t.LoadedDiff,
    history: t.HistoryResult,
    status: t.Status,
    compared: t.Compared,

    fn of(s: *Sandbox, repo: []const u8, first: []const u8, second: []const u8) !Reads {
        var status = try s.status(repo);
        // Each read is counted.
        status.version = 0;
        const file = "notes.txt";
        return .{
            .working = try s.call(.@"Git.Diff", repo, plain(.{ .working = .{ .path = file } })),
            .first_file = try s.call(.@"Git.Diff", repo, plain(.{ .commit = .{ .shas = &.{first}, .path = file } })),
            .first_files = try s.call(.@"Git.Diff", repo, plain(.{ .commits = .{ .shas = &.{first} } })),
            .second_file = try s.call(.@"Git.Diff", repo, plain(.{ .commit = .{ .shas = &.{second}, .path = file } })),
            .history = try s.call(.@"Git.Log", repo, .{ .from = "HEAD", .offset = 0, .limit = 50 }),
            .status = status,
            .compared = try s.call(.@"Git.Compare", repo, .{ .branch = "topic" }),
        };
    }

    /// `other` reads the same as `reads`; each read that differs is named.
    fn expectSame(reads: Reads, other: Reads) !void {
        var differs = false;
        inline for (@typeInfo(Reads).@"struct".field_names) |name| {
            std.testing.expectEqualDeep(@field(reads, name), @field(other, name)) catch {
                std.debug.print("^ {s} differs under the config\n", .{name});
                differs = true;
            };
        }
        if (differs) return error.TestExpectedEqual;
    }
};

/// Has the repository `name` sign its commits with a key of ssh's, made in the sandbox; none where
/// the system has no `ssh-keygen`.
fn signCommits(s: *Sandbox, name: []const u8) !void {
    const search_path = s.git_environment.searchPath orelse return;
    const keygen = try sandbox.findProgram(s.arena(), s.io, search_path, "ssh-keygen") orelse return;
    const key = try s.path("signing-key");
    var child = try std.process.spawn(s.io, .{
        .argv = &.{ keygen, "-q", "-t", "ed25519", "-N", "", "-C", "test", "-f", key },
        .stdin = .ignore,
        .stdout = .ignore,
        .stderr = .ignore,
    });
    _ = try child.wait(s.io);
    _ = try s.git(name, &.{ "config", "gpg.format", "ssh" });
    _ = try s.git(name, &.{ "config", "user.signingKey", try s.arena().print("{s}.pub", .{key}) });
    _ = try s.git(name, &.{ "config", "commit.gpgSign", "true" });
}

fn plain(of: t.DiffOf) t.DiffRequest {
    return .{ .extent = .{ .plain = of } };
}

test "a person's git config changes nothing of a diff, the history, the status or a comparison" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.originAndClones(&.{
        .{ .file = "notes.txt", .data = "one\n\nthree\nfour\nfive\nsix\n", .summary = "Café au lait" },
    });
    const first = try s.revParse("work", "HEAD");
    _ = try s.git("work", &.{ "tag", "--annotate", "--message=", "v1" });
    // The commits after it are signed, with a key of ssh's made here, whose check
    // `log.showSignature` would print before each.
    try signCommits(s, "work");
    try s.commitFile("work", "notes.txt", "one\n\n3\nfour\nfive\nsix\n", "Three as a number");
    const second = try s.revParse("work", "HEAD");
    _ = try s.git("work", &.{ "branch", "topic", first });
    _ = try s.git("work", &.{ "switch", "--quiet", "topic" });
    try s.commitFile("work", "other.txt", "other\n", "Other");
    _ = try s.git("work", &.{ "switch", "--quiet", "main" });
    // A change whose context has the blank line above it, and a file git doesn't track.
    try s.write("work/notes.txt", "one\n\n3\nfour\n5\nsix\n");
    try s.write("work/naïve.txt", "new\n");

    const defaults = try Reads.of(s, repo, first, second);
    // What git's defaults print is what the app shows.
    try expect(defaults.first_file.hunks.len == 1 and defaults.first_file.hunks[0].lines.len == 6);
    try expect(defaults.working.hunks[0].lines[0].text.len == 0);
    const oldest = defaults.history.commits[defaults.history.commits.len - 1];
    try expectEqualStrings("Café au lait", oldest.summary);
    try expectEqualStrings("v1", oldest.tags[0]);
    try expect(defaults.status.changes.len == 2 and defaults.status.ahead == 1);
    try expect(defaults.compared.ahead.len == 1 and defaults.compared.behind.len == 1);

    try s.write(sandbox.global_config, hostile);
    try defaults.expectSame(try Reads.of(s, repo, first, second));
}

test "a commit keeps the lines of its message that start with #, whatever commit.cleanup says" {
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.write("work/a.txt", "a\n");
    try s.write(sandbox.global_config, "[init]\ndefaultBranch = main\n[commit]\ncleanup = strip\n");
    _ = try s.commit(repo, .{
        .summary = "#1 First",
        .description = "# kept\n\nmore  ",
        .amend = false,
        .allowEmpty = false,
        .options = &.{},
    }, &.{"a.txt"});
    // `%B` and the line end of the format after it.
    try expectEqualStrings("#1 First\n\n# kept\n\nmore\n\n", try s.git("work", &.{ "log", "-1", "--format=%B" }));
}

test "a pull that rebases interactively runs no sequence editor of the person's, and no editor of the message" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.originAndClones(&.{.{ .file = "a.txt", .data = "a\n", .summary = "First" }});
    try s.commitFile("other", "b.txt", "b\n", "Add b");
    _ = try s.git("other", &.{ "push", "--quiet", "origin", "main" });
    try s.commitFile("work", "c.txt", "c\n", "Add c");
    // Editors that would wait for a person, as a terminal's editor does, and say that they ran.
    try s.writeScript("editor", try s.arena().print("echo ran >> '{s}'; exit 1", .{try s.path("ran")}));
    const editor = try s.path("editor");
    try s.write(sandbox.global_config, try s.arena().print(
        "[init]\ndefaultBranch = main\n[pull]\nrebase = interactive\n[sequence]\neditor = {s}\n[core]\neditor = {s}\n",
        .{ editor, editor },
    ));
    try s.call(.@"Git.Pull", repo, .{ .branch = "main" });
    try std.testing.expect(!try s.exists("ran"));
    try expectEqualStrings("Add c\nAdd b\nFirst\n", try s.git("work", &.{ "log", "--format=%s" }));
}

test "the first commit's file has its patch by the arguments of its command, whatever config git is handed" {
    if (@import("builtin").os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    const repo = try s.init("work");
    try s.commitFile("work", "a.txt", "a\nb\n", "First");
    const first = try s.revParse("work", "HEAD");
    // A git handed config on its command line, which git sets over the config GitDesk hands
    // every command.
    try s.writeScript("git-with-config", try s.arena().print(
        "exec '{s}' -c log.showRoot=false -c log.showSignature=true \"$@\"",
        .{s.git_program},
    ));
    s.git_program = try s.path("git-with-config");
    try s.restart();
    const file = try s.call(.@"Git.Diff", repo, plain(.{ .commit = .{ .shas = &.{first}, .path = "a.txt" } }));
    try std.testing.expectEqual(1, file.hunks.len);
    try std.testing.expectEqual(2, file.hunks[0].lines.len);
    const files = try s.call(.@"Git.Diff", repo, plain(.{ .commits = .{ .shas = &.{first} } }));
    try sandbox.expectFiles(&.{.{ .path = "a.txt", .kind = .new }}, files.files);
}
