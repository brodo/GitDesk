//! The executor of the issues a repository keeps under `refs/issues/`: git-native-issuez's module
//! `issuez` reads them, over `GitProcess`, which runs the git of the settings with the environment
//! of the working tree of the call's subject and stops once the call is told to
//! (docs/adr/0286-issues-are-an-area-of-the-window.md). The module `gitdesk_issues`
//! (src/issues.zig) turns what it read into the machine's types, and nothing of the library's
//! leaves this file.

const std = @import("std");
const issuez = @import("issuez");
const gitdesk_issues = @import("gitdesk_issues");
const shared = @import("shared.zig");
const Work = @import("work.zig").Work;
const t = shared.t;

const GitProcess = issuez.GitProcess;

/// The issues and milestones of the repository of the call's subject (`t.Issues`).
pub fn read(work: *Work) !t.Issues {
    try work.inSubject();
    const tree = work.repository.?;
    var git = GitProcess.open(work.io, work.x.git.gpa, .{
        .path = tree,
        .environ_map = work.run.env.?,
        .git = work.x.git.program,
        .cancel = &work.job.cancelled,
    }) catch |e| return failed(work, e, "");
    defer git.close();
    // Open checks the flag and keeps it not: each request of git after it does.
    git.cancel = &work.job.cancelled;
    return gitdesk_issues.read(GitProcess, work.arena, &git) catch |e| failed(work, e, git.lastStderr());
}

/// The error of the work a failure of the library is: one of git, which `Work.failure` makes the
/// machine's by what is there after it, or one the library words.
fn failed(work: *Work, e: anyerror, said: []const u8) anyerror {
    const r = &work.run;
    switch (e) {
        error.OutOfMemory, error.Canceled => return e,
        error.GitSpawnFailed => {
            r.cause = try work.arena.print("git was not found at {s}", .{work.x.git.program});
            r.git_failed = false;
            return error.GitNotFound;
        },
        error.GitFailed => if (said.len != 0) {
            r.cause = try work.arena.dupe(u8, std.mem.trim(u8, said, " \t\r\n"));
            r.git_failed = true;
            return error.GitFailed;
        },
        else => {},
    }
    const why = issuez.errors.describe(e) orelse return e;
    return r.fail("the issues of {s} can't be read: {s}", .{ work.repository.?, why });
}
