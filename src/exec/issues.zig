//! The executors of the issues a repository keeps under `refs/issues/`: git-native-issuez's module
//! `issuez` reads and writes them, over `GitProcess`, which runs the git of the settings with the
//! environment of the working tree of the call's subject
//! (docs/adr/0286-issues-are-an-area-of-the-window.md). A read stops once the call is told to; a
//! write runs to its end. The module `gitdesk_issues` (src/issues.zig) turns what was read into
//! the machine's types and a request into the library's write, and nothing of the library's
//! leaves this file.

const std = @import("std");
const issuez = @import("issuez");
const gitdesk_issues = @import("gitdesk_issues");
const shared = @import("shared.zig");
const remote_file = @import("remote.zig");
const stash = @import("stash.zig");
const Work = @import("work.zig").Work;
const t = shared.t;

const GitProcess = issuez.GitProcess;

/// The issues and milestones of the repository of the call's subject (`t.Issues`), with how many
/// are not pushed to the remote a fetch of the current branch uses.
pub fn read(work: *Work) !t.Issues {
    var git = try open(work, .read);
    defer git.close();
    // Open checks the flag and keeps it not: each request of git after it does.
    git.cancel = &work.job.cancelled;
    const remote = try remote_file.remoteNamed(work, try stash.currentBranch(&work.run));
    return gitdesk_issues.read(GitProcess, work.arena, &git, remote) catch |e|
        failed(work, e, git.lastStderr(), .read);
}

/// A new issue of the repository of the call's subject, by whom git's identity names (`t.NewIssue`).
pub fn create(work: *Work, request: t.NewIssue) !t.CreatedIssue {
    var git = try open(work, .write);
    defer git.close();
    return gitdesk_issues.create(GitProcess, work.arena, &git, request) catch |e|
        failed(work, e, git.lastStderr(), .write);
}

/// A change of an issue of the repository of the call's subject, by whom git's identity names
/// (`t.IssueEdit`).
pub fn edit(work: *Work, request: t.IssueEdit) !void {
    var git = try open(work, .write);
    defer git.close();
    return gitdesk_issues.edit(GitProcess, work.arena, &git, request) catch |e|
        failed(work, e, git.lastStderr(), .write);
}

const Access = enum { read, write };

/// The library's backend over the working tree of the call's subject; a read's stops once the call
/// is told to.
fn open(work: *Work, access: Access) !GitProcess {
    try work.inSubject();
    return GitProcess.open(work.io, work.x.git.gpa, .{
        .path = work.repository.?,
        .environ_map = work.run.env.?,
        .git = work.x.git.program,
        .cancel = if (access == .read) &work.job.cancelled else null,
    }) catch |e| failed(work, e, "", access);
}

/// The error of the work a failure of the library is: one of git, which `Work.failure` makes the
/// machine's by what is there after it, or one the library words. Where git names no one to write
/// as, git said so, and that is the failure, as a commit's is.
fn failed(work: *Work, e: anyerror, said: []const u8, access: Access) anyerror {
    const r = &work.run;
    switch (e) {
        error.OutOfMemory, error.Canceled => return e,
        error.GitSpawnFailed => {
            r.cause = try work.arena.print("git was not found at {s}", .{work.x.git.program});
            r.git_failed = false;
            return error.GitNotFound;
        },
        // A description edited since it was read (`expect_edits`).
        error.VersionMismatch => {
            r.cause = issuez.errors.describe(e).?;
            r.git_failed = false;
            return error.IssueChanged;
        },
        error.GitFailed, error.IdentityUnknown => if (said.len != 0) {
            r.cause = try work.arena.dupe(u8, std.mem.trim(u8, said, " \t\r\n"));
            r.git_failed = true;
            return error.GitFailed;
        },
        else => {},
    }
    const why = issuez.errors.describe(e) orelse return e;
    return switch (access) {
        .read => r.fail("the issues of {s} can't be read: {s}", .{ work.repository.?, why }),
        .write => r.fail("{s}", .{why}),
    };
}
