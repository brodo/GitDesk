//! The operations on the changes of the working tree: discard, ignore, commit, amend, undo the
//! last commit, and stash, restore and drop the stash.

const uim = @import("uim");
const t = @import("../../types.zig");
const kept = @import("../kept.zig");
const head_moves = @import("head_moves.zig");

/// The operations of the area, those with effects keeping what `kept.Of` gives between their
/// steps.
pub const operations: []const uim.def.Operation = &.{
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
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Append a path or extension pattern to .gitignore.
    .{
        .name = .@"Op.IgnorePath",
        .effects = &.{ .@"File.AppendLine", .@"Git.Status", .@"Git.Diff" },
        .then = .back,
        .params = t.Path,
        .request = t.IgnoreRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Track a file or an extension with Git LFS in `.gitattributes`, or untrack the one tracked.
    .{
        .name = .@"Op.TrackWithLfs",
        .effects = &.{ .@"Git.LfsTrack", .@"Git.Status", .@"Git.Diff" },
        .then = .back,
        .params = t.Path,
        .request = t.LfsTrackRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // git commit with summary, description, co-author trailers and commit options: the files
    // included whole, then the lines of those included in part. A command that fails sets
    // the index back before the status is read (ADR 0113). The open issues its message closes, by a
    // closing word before each, are closed after it with it as their `Fixed-By`, and the issues are
    // read again after the status (docs/decisions.md).
    .{
        .name = .@"Op.Commit",
        .effects = head_moves.effects(&.{
            .@"State.PromptOff",
            .@"Git.ResetIndex",
            .@"Git.Add",
            .@"Git.Apply",
            .@"Git.Commit",
            .@"Git.EditIssue",
            .@"Git.Status",
            .@"Git.Compare",
            .@"Git.Issues",
        }),
        .then = .back,
        // A message that is not valid any more is found only once the confirmation about the
        // changes the filter hides is confirmed: it closes over the message (ADR 0093).
        .errors = &.{.{ .name = .@"Form.Invalid", .do = .back }},
        .request = t.CommitRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // git commit --amend.
    .{
        .name = .@"Op.AmendCommit",
        .effects = head_moves.effects(&.{
            .@"Git.ResetIndex", .@"Git.Add", .@"Git.Apply", .@"Git.Commit", .@"Git.Status", .@"Git.Compare",
        }),
        .then = .back,
        .request = t.CommitRequest,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Enter amend mode: prefill the message from HEAD.
    .{ .name = .@"Op.BeginAmend", .then = .to(.ChangesView), .mode = .concurrent },
    // The warning of the force push an amend requires confirmed: its box ticked turns Settings ›
    // Prompts › Force pushing off first, as GitHub Desktop's `WarnForcePushDialog` saves it as
    // Begin is clicked, and amend mode begins.
    .{
        .name = .@"Op.ConfirmAmend",
        .effects = &.{.@"State.PromptOff"},
        .then = .to(.@"Op.BeginAmend"),
        .keeps_of = kept.Of,
        .subject = true,
    },
    // Leave amend mode.
    .{ .name = .@"Op.StopAmend", .then = .stay, .mode = .concurrent },
    // Soft-reset HEAD~1, or delete the branch of a first commit, restoring the message into the
    // form (docs/adr/0271-the-first-commit-of-a-branch-is-undone-by-deleting-its-ref.md).
    .{
        .name = .@"Op.UndoCommit",
        .then = .back,
        .request = t.UndoCommitRequest,
        .keeps_of = kept.Of,
        .subject = true,
        .effects = head_moves.effects(&.{
            .@"State.PromptOff", .@"Git.ResetSoft", .@"Git.UndoFirstCommit", .@"Git.Status", .@"Git.Diff",
            .@"Git.Compare",
        }),
    },
    // git stash for the current branch, in place of the stash it had (ADR 0247): every change, or
    // the one file of the menu of a changed file, or the files whose boxes are checked, the others
    // left (docs/decisions.md).
    .{
        .name = .@"Op.StashAll",
        .then = .to(.ChangesView),
        .params = t.StashPath,
        .request = t.StashFiles,
        .keeps_of = kept.Of,
        .subject = true,
        .effects = &.{ .@"Git.StashPush", .@"Git.StashFiles", .@"Git.Status", .@"Git.Diff" },
    },
    // git stash pop. One that conflicts drops the stash and shows the changes, whose banner
    // opens the conflicts, as GitHub Desktop shows the changes with no dialog
    // (docs/adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md).
    .{
        .name = .@"Op.RestoreStash",
        .effects = &.{ .@"Git.StashPop", .@"Git.Status", .@"Git.Diff" },
        .then = .to(.ChangesView),
        .errors = &.{.{ .name = .@"Git.MergeConflict", .do = .to(.ChangesView) }},
        .keeps_of = kept.Of,
        .subject = true,
    },
    // The change of one file of the stash brought back into the working tree, as Tower applies a
    // file of a stash: the stash stays (docs/decisions.md).
    .{
        .name = .@"Op.RestoreStashFile",
        .effects = &.{ .@"Git.StashRestoreFile", .@"Git.Status", .@"Git.Diff" },
        .then = .back,
        // The file of its menu, or the one selected that the menu bar's item is given.
        .params = t.MaybePath,
        .request = t.Path,
        .keeps_of = kept.Of,
        .subject = true,
    },
    // git stash drop.
    .{
        .name = .@"Op.DiscardStash",
        .then = .to(.ChangesView),
        .keeps_of = kept.Of,
        .subject = true,
        .effects = &.{ .@"State.PromptOff", .@"Git.StashDrop", .@"Git.Status", .@"Git.Diff" },
    },
    // The changes included, as a commit would take them, written as `git diff --binary` writes
    // them to a file the person picks in the save panel; a patch read from a file the person picks
    // in the open panel applied to the working tree, or as commits where `git format-patch` wrote
    // it, as Tower saves and applies a patch (docs/decisions.md). A cancel of a panel does nothing
    // and shows no error.
    .{
        .name = .@"Op.CreatePatch",
        .effects = &.{ .@"External.SaveAs", .@"Git.ChangesPatch" },
        .then = .back,
        .errors = picked_cancelled,
        .request = t.ChangesPatchExport,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
    },
    .{
        .name = .@"Op.ApplyPatch",
        .effects = head_moves.effects(&.{
            .@"External.PickFile", .@"Git.ApplyPatch", .@"Git.Status", .@"Git.Diff", .@"Git.Compare",
        }),
        .then = .back,
        .errors = picked_cancelled,
        .request = t.PickFile,
        .keeps_of = kept.Of,
        .subject = true,
    },
};

/// A save panel or an open panel cancelled ends the call, with no error.
const picked_cancelled: []const uim.def.ErrorRoute = &.{.{ .name = .Cancelled, .do = .back, .quiet = true }};
