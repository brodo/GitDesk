//! The submodules a checkout and a pull bring along to the commits the repository records for them,
//! as GitHub Desktop and `git pull --recurse-submodules` do (docs/decisions.md). Each runs in the
//! working tree of its call, and does nothing where the working tree has no `.gitmodules`. git
//! may fetch a submodule's commits from its remote on the way, so a failure is the remote's
//! (`Run.talk`).

const std = @import("std");
const Io = std.Io;
const git = @import("git.zig");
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

/// Whether the working tree `r` runs in has a `.gitmodules` at its top.
pub fn hasSubmodules(r: *Run) git.Error!bool {
    Io.Dir.cwd().access(r.io, try r.absolute(".gitmodules"), .{}) catch |e| return switch (e) {
        error.Canceled => error.Canceled,
        else => false,
    };
    return true;
}
