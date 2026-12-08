//! What a call of an operation with effects keeps between its steps, until it ends: what the
//! app core's `step` found on the way (src/app/steps.zig). It stays in the core. What it points
//! to is allocated with the call's `keep`. The operations name `Of` as their `keeps_of`, so the
//! library hands it the compiled machine, and this file imports no machine.

const t = @import("../types.zig");

/// What a call keeps, for the compiled machine `M`.
pub fn Of(comptime M: type) type {
    return struct {
        /// How many of its commands ended with a result. The answer to a command's question ends
        /// that command; giving it up ends none.
        taken: u32 = 0,
        /// The status that ends the call was read.
        status_read: bool = false,
        /// The error a command failed with: the operation fails with it once the status is read,
        /// and the diff that is shown after it.
        failure: ?M.OpError = null,
        /// The number of the diff the call asked for last: diffs are numbered as they are asked
        /// for (`Window.diff_reads`), and one asked for later is newer.
        diff_read: u64 = 0,
        /// The working tree the call found or made: the top of a folder, a new repository.
        top: ?[]const u8 = null,
        /// Op.CloneRepository, Op.CreateRepository and Op.AddLocalRepository: the repository the
        /// window of the call takes once it is done, what it made or added, as its status names it
        /// (docs/adr/0239-a-window-takes-the-params-a-call-found.md).
        opens: ?[]const u8 = null,
        /// Op.OpenWindow, Op.RemoveRepository and Op.SwitchRepository: the repositories that may
        /// still open, each with the worktree to open, the first of them being read.
        candidates: []const t.OpenRepository = &.{},
        /// The prompt the call turns off first: it was made from a confirmation whose box "Do not
        /// show this message again" was ticked.
        prompt_off: ?t.Prompt = null,
        /// The status after a command failed to be read once, and is read again; once that fails
        /// too, the call says the status is not read, and why
        /// (docs/adr/index.md#0137).
        status_retried: bool = false,
        status_unread: ?[]const u8 = null,
        /// What the saved state names as the current working tree, as far as the call knows: what
        /// it read, or what it saved; null where it names none or another than the call opens
        /// (docs/adr/index.md#0138).
        saved: ?t.OpenRepository = null,
        /// The status of the working tree an operation of `isRepositoryOp` opens, held while the
        /// saved state is made to name it: the model takes it once that is done.
        held: ?t.Status = null,
        /// The call's `Git.StashPush` made a stash: only then is it restored (ADR 0218).
        stashed: bool = false,
        /// The command after the push failed without stopping, or was refused, and the stash it
        /// made is restored before the status is read again (ADR 0218).
        restoring: bool = false,
        /// Op.CreateTag, Op.DeleteTag and the pushes: the repository of the list the call acts on,
        /// the tags of it that wait for a push as the call started, and those that wait once it is
        /// done; null where the call changes none of them
        /// (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md).
        tags_of: ?[]const u8 = null,
        tags_waiting: []const []const u8 = &.{},
        tags_after: ?[]const []const u8 = null,
        /// Op.PinBranch, Op.UnpinBranch, Op.RenameBranch, Op.DeleteBranch and Op.DeleteBranches:
        /// the repository of the list the call acts on, and its branches pinned once the call is
        /// done; null where the call changes none of them
        /// (docs/adr/0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md).
        pins_of: ?[]const u8 = null,
        pins_after: ?[]const []const u8 = null,
        /// Op.ExportArchive and Op.SavePatch: the file the person picked in the save panel, which
        /// the call writes; null until the panel answered.
        saved_to: ?[]const u8 = null,
        /// Op.ApplyPatch: the file the person picked in the open panel, which the call reads; null
        /// until the panel answered.
        picked: ?[]const u8 = null,
    };
}
