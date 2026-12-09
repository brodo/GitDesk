//! The executors of submodules: one updated from its row's menu, and those a checkout and a pull
//! bring along and a discard sets back to the commits the repository records for them, as GitHub
//! Desktop and `git pull --recurse-submodules` do (docs/decisions.md). Each runs in the working tree of its
//! call; what a checkout and a pull run does nothing where the working tree has no `.gitmodules`.
//! git may clone a submodule or fetch its commits from its remote on the way, so a failure is the
//! remote's (`Run.talk`).

const std = @import("std");
const Io = std.Io;
const git = @import("git.zig");
const shared = @import("shared.zig");
const Work = @import("work.zig").Work;
const t = shared.t;
const Run = git.Run;

/// How the submodules are brought to the commits recorded, and those within them so too.
pub const Update = enum {
    /// Those not initialized are cloned, then each checks out the commit recorded: after a
    /// checkout, as GitHub Desktop's `updateSubmodulesAfterOperation` runs it.
    init,
    /// Those initialized check out the commit recorded: after a pull that merged, as
    /// `git pull --recurse-submodules` does.
    checkout,
    /// Those initialized have their own commits rebased onto the commit recorded: after a pull
    /// that rebased, as `git pull --recurse-submodules` does.
    rebase,
};

/// Brings the submodules of the working tree `r` runs in to the commits recorded, as `how` says.
pub fn bringAlong(r: *Run, how: Update) git.Error!void {
    if (!try hasSubmodules(r)) return;
    const mode = switch (how) {
        .init => "--init",
        .checkout => "--checkout",
        .rebase => "--rebase",
    };
    _ = try r.talk(&.{ "submodule", "update", "--recursive", mode });
}

/// Checks out in the submodules of the working tree `r` runs in, those within them too, the commit
/// recorded, throwing away the changes of their working trees, after a discard, as GitHub Desktop's
/// `resetSubmodulePaths` runs it: the one at `path`, or all of them. A path that is no submodule, and
/// one not initialized, are left as they are, as git does.
pub fn reset(r: *Run, path: ?[]const u8) git.Error!void {
    if (!try hasSubmodules(r)) return;
    if (path) |one| {
        _ = try r.out(&.{ git.literal, "submodule", "update", "--recursive", "--force", "--", one });
    } else {
        _ = try r.out(&.{ "submodule", "update", "--recursive", "--force" });
    }
}

/// Updates the submodule at `request.path` of the working tree of the call's subject: cloned where
/// it is not initialized, then at the commit recorded, and so those within it. A path is given to
/// git after `--`, so none is read as an option; one that is no submodule, as one removed since
/// the menu opened, updates nothing, as git does.
pub fn update(work: *Work, request: t.SubmoduleUpdateRequest) !void {
    try work.inSubject();
    work.watch();
    _ = try work.run.talk(&.{ "submodule", "update", "--init", "--recursive", "--progress", "--", request.path });
}

/// Adds the repository at `request.url` as a submodule at `request.path` of the working tree of the
/// call's subject: git clones it there, and stages it and `.gitmodules`. A path of a submodule
/// removed before has its repository in `.git/modules` still, and git refuses it, with its words:
/// `--force`, which would take that repository whatever URL is given, is not passed.
pub fn add(work: *Work, request: t.SubmoduleAddRequest) !void {
    try work.inSubject();
    work.watch();
    _ = try work.run.talk(&.{ "submodule", "add", "--progress", "--", request.url, request.path });
}

/// Removes the submodule at `request.path` from the working tree of the call's subject: git
/// deinitializes it, which deletes its folder's files, and removes it from the index and
/// `.gitmodules`, staged. Its repository stays in `.git/modules`.
pub fn remove(work: *Work, request: t.SubmoduleRemoveRequest) !void {
    try work.inSubject();
    work.watch();
    _ = try work.run.out(&.{ "submodule", "deinit", "--force", "--quiet", "--", request.path });
    _ = try work.run.out(&.{ "rm", "--force", "--quiet", "--", request.path });
}

/// Whether the working tree `r` runs in has a `.gitmodules` at its top.
pub fn hasSubmodules(r: *Run) git.Error!bool {
    Io.Dir.cwd().access(r.io, try r.absolute(".gitmodules"), .{}) catch |e| return switch (e) {
        error.Canceled => error.Canceled,
        else => false,
    };
    return true;
}
