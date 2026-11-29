//! The operations on the changes of the working tree: discard, ignore, commit, amend, undo the
//! last commit, and stash, restore and drop the stash.

const uim = @import("uim");
const t = @import("../../types.zig");

/// The operations of the area, those with effects keeping `Kept` between their steps
/// (src/machine.zig).
pub fn operations(comptime Kept: type) []const uim.def.Operation {
    return &.{
        // Discard the changes of a file, of some of its lines, or all changes.
        .{
            .name = .@"Op.DiscardChanges",
            .effects = &.{
                .@"State.PromptOff",
                .@"Git.ResetHard",
                .@"Git.Clean",
                .@"Git.ResetIndex",
                .@"Git.RestoreFile",
                .@"Git.Apply",
                .@"Git.Status",
                .@"Git.Diff",
            },
            .then = .back,
            .params = t.DiscardParams,
            .request = t.DiscardRequest,
            .keeps = Kept,
            .subject = true,
        },
        // Append a path or extension pattern to .gitignore.
        .{
            .name = .@"Op.IgnorePath",
            .effects = &.{ .@"File.AppendLine", .@"Git.Status", .@"Git.Diff" },
            .then = .back,
            .params = t.Path,
            .request = t.IgnoreRequest,
            .keeps = Kept,
            .subject = true,
        },
        // git commit with summary, description, co-author trailers and commit options: the files
        // included whole, then the lines of those included in part. A command that fails sets
        // the index back before the status is read (ADR 0113).
        .{
            .name = .@"Op.Commit",
            .effects = &.{
                .@"State.PromptOff",
                .@"Git.ResetIndex",
                .@"Git.Add",
                .@"Git.Apply",
                .@"Git.Commit",
                .@"Git.Status",
                .@"Git.Compare",
            },
            .then = .back,
            // A message that is not valid any more is found only once the confirmation about the
            // changes the filter hides is confirmed: it closes over the message (ADR 0093).
            .errors = &.{.{ .name = .@"Form.Invalid", .do = .back }},
            .request = t.CommitRequest,
            .keeps = Kept,
            .subject = true,
        },
        // git commit --amend.
        .{
            .name = .@"Op.AmendCommit",
            .effects = &.{
                .@"Git.ResetIndex", .@"Git.Add", .@"Git.Apply", .@"Git.Commit", .@"Git.Status", .@"Git.Compare",
            },
            .then = .back,
            .request = t.CommitRequest,
            .keeps = Kept,
            .subject = true,
        },
        // Enter amend mode: prefill the message from HEAD.
        .{ .name = .@"Op.BeginAmend", .then = .to(.ChangesView), .mode = .concurrent },
        // Leave amend mode.
        .{ .name = .@"Op.StopAmend", .then = .stay, .mode = .concurrent },
        // Soft-reset HEAD~1, or delete the branch of a first commit, restoring the message into the
        // form (docs/adr/0271-the-first-commit-of-a-branch-is-undone-by-deleting-its-ref.md).
        .{
            .name = .@"Op.UndoCommit",
            .then = .back,
            .request = t.UndoCommitRequest,
            .keeps = Kept,
            .subject = true,
            .effects = &.{
                .@"State.PromptOff", .@"Git.ResetSoft", .@"Git.UndoFirstCommit", .@"Git.Status", .@"Git.Diff",
                .@"Git.Compare",
            },
        },
        // git stash for the current branch, in place of the stash it had (ADR 0247).
        .{
            .name = .@"Op.StashAll",
            .then = .to(.ChangesView),
            .keeps = Kept,
            .subject = true,
            .effects = &.{ .@"Git.StashPush", .@"Git.Status", .@"Git.Diff" },
        },
        // git stash pop. One that conflicts drops the stash and shows the changes, whose banner
        // opens the conflicts, as GitHub Desktop shows the changes with no dialog
        // (docs/adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md).
        .{
            .name = .@"Op.RestoreStash",
            .effects = &.{ .@"Git.StashPop", .@"Git.Status", .@"Git.Diff" },
            .then = .to(.ChangesView),
            .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .to(.ChangesView) }},
            .keeps = Kept,
            .subject = true,
        },
        // git stash drop.
        .{
            .name = .@"Op.DiscardStash",
            .then = .to(.ChangesView),
            .keeps = Kept,
            .subject = true,
            .effects = &.{ .@"State.PromptOff", .@"Git.StashDrop", .@"Git.Status", .@"Git.Diff" },
        },
    };
}
