//! The order of the steps of each operation: the effect a call asks for
//! first, and the one that follows each as it ended (`succeeded`) or failed
//! (`stepFailed`) (docs/adr/index.md#0060). The commands each operation runs
//! are the command table's (steps/commands.zig), and what the model takes
//! from each step, and from a call that is done, the folds'
//! (steps/folds.zig).
//!
//! Most operations run their commands in order and end with `Git.Status`,
//! the status they leave behind. A command that fails does not end the call
//! at once: the status it left is read, and then the operation fails with the
//! command's error, as `Git.MergeConflict` where the status has conflicts, or a
//! patch that is not applied, and the operation can stop at them. What a command does is read from
//! `call.request`, which `prepare` made once, and from what the call found on
//! the way, which it keeps in `call.kept` (`Kept`), never from a model that
//! changed while it ran. The steps that read the model read what it holds when they run, because
//! that is what they are for:
//! - the first step checks the call against the model as it is once its turn comes, which may
//!   be after other calls changed it (`refusal`, ADR 0079), and keeps in `call.kept` what the
//!   call needs of it (`started`): the repository a removal leaves open, the working trees a
//!   window opens, the tags that wait for a push, the branches pinned;
//! - every step asks whether the window still shows the working tree the call was made for
//!   (`Window.dropped`): a call made for another reads nothing more for the window;
//! - the status names the tags that wait, the branches pinned and the branches the window has
//!   counted, so it says which tags and pins are gone and counts no branch again (`status`);
//! - the reads after the status read again what the window shows then: the diff, as the selection
//!   asks for it (`shownAgain`, docs/adr/index.md#0082), the comparison asked for
//!   (`comparedAgain`, ADR 0149), the first page of the branch the history shows
//!   (`branchAgain`, ADR 0215), the search of the history listed from its newest commit
//!   (`searchAgain`), the reflog where the window read it (`reflogAgain`), HEAD's tree, of the
//!   area Files with its file selected and the window's files of HEAD, where HEAD moved from the
//!   commit it read (`treeAgain` of files.zig) and, last,
//!   the issues (`issuesAgain`,
//!   docs/adr/0286-issues-are-an-area-of-the-window.md). A call that only reads the repository
//!   runs beside one that changes it, and what it read may be a state between two commands of
//!   that one;
//! - a failure is worded with the names the model holds: the remote of the branch shown and the
//!   editor or terminal the settings name (`shownRemote`, `programName`).

const std = @import("std");
const uim = @import("uim");
const gitdesk = @import("gitdesk_machine");
const core = @import("../app.zig");
const forms = @import("forms.zig");
const check = @import("check.zig");
const texts = @import("texts.zig");
const dialogs = @import("dialogs.zig");
const commands = @import("steps/commands.zig");
const folds = @import("steps/folds.zig");
const arrival = @import("arrival.zig");
const command = commands.command;
const canAsk = commands.canAsk;
/// The model of the window a call was made in, or of no window (`core.Window`).
const Window = core.Window;
const M = core.M;
const Sometimes = uim.Sometimes(M);
const Always = uim.Always;
const t = core.t;
const Rt = core.Rt;
const OpError = Rt.OpError;
const must = uim.must;
const eql = core.eql;

/// What a call of an operation with effects keeps between its steps: the
/// `keeps` of each such operation.
pub const Kept = gitdesk.Kept;

/// The next step of a call of `op`, once `last` ended (null for the first).
/// A diff it asks for is numbered: one asked for later is newer.
pub fn next(app: *Window, comptime op: M.Operation, call: Rt.StepCall(op), last: ?M.Last(op)) M.Next(op) {
    const in_order = ordered(app, op, call, last);
    const asked = if (call.stopping) stopped(app, op, call, in_order) else in_order;
    if (comptime @hasField(M.Next(op), "Git.Diff")) if (asked == .@"Git.Diff") {
        app.diff_reads += 1;
        call.kept.diff_read = app.diff_reads;
        // A diff asked for now is newer than the one shown.
        Always.at(.diff_asked_newer_than_shown, app.selection.diff_read < call.kept.diff_read);
    };
    // The status after a command couldn't be read: the model says so (ADR 0137). A call that
    // failed for that alone, with a dialog to say so, says it in that dialog.
    if (comptime @TypeOf(call.kept.*) == Kept) if (asked == .fail) if (call.kept.status_unread) |cause| {
        const said = call.mode != .concurrent and call.kept.failure == null;
        if (!app.dropped(op, call.subject)) {
            app.statusNotRead(call.id, cause, if (said) asked.fail.cause else null);
        }
    };
    if (comptime @TypeOf(call.kept.*) == Kept) inOrder(op, call.kept, asked);
    return asked;
}

/// What holds of a call after each of its steps, `asked` being the next:
/// - while the saved state is made to name what the call opens, the status read for it is held and
///   not taken, no command failed, and the step asked for is that save or the call's failure;
/// - a stash is restored only where the call's own `Git.StashPush` made one and a command after it
///   failed;
/// - a call that is done had no command fail, and holds no status the model didn't take;
/// - once the status that ends its commands is read, a call asks for no command: for the reads
///   after the status, for what records what it did, or for its end.
fn inOrder(comptime op: M.Operation, kept: *const Kept, asked: M.Next(op)) void {
    if (kept.held != null) {
        Always.at(.held_status_untaken_and_nothing_failed, !kept.status_read and kept.failure == null);
    }
    if (kept.restoring) Always.at(.own_stash_restored_after_a_failure, kept.stashed and kept.failure != null);
    switch (asked) {
        .done => Always.at(.done_call_failed_nothing_and_holds_nothing, kept.failure == null and kept.held == null),
        .fail => {},
        inline else => |_, tag| {
            if (kept.held != null) Always.at(.held_status_waits_for_the_save, comptime saves(@tagName(tag)));
            if (kept.status_read) Always.at(.no_command_after_the_status, comptime saves(@tagName(tag)) or
                (readsOnly(@tagName(tag)) and !std.mem.eql(u8, @tagName(tag), "Git.Status")));
        },
    }
}

/// Whether the step of the name `name` makes the saved state name or forget a repository.
fn saves(comptime name: []const u8) bool {
    return std.mem.eql(u8, name, "State.Open") or std.mem.eql(u8, name, "State.Forget");
}

fn ordered(app: *Window, comptime op: M.Operation, call: Rt.StepCall(op), last: ?M.Last(op)) M.Next(op) {
    // The history a request from outside GitDesk asks for reads pages until they hold its commit.
    if (comptime op == .@"Op.Arrive") return arrival.step(app, call, last);
    const ended = last orelse {
        // A call starts with nothing kept and no step asked for.
        Always.at(.call_starts_with_no_step, call.step == null);
        if (comptime @TypeOf(call.kept.*) == Kept) {
            const kept: *const Kept = call.kept;
            Always.at(
                .call_starts_with_nothing_kept,
                kept.taken == 0 and !kept.status_read and kept.failure == null and kept.held == null,
            );
            Always.at(.call_starts_with_nothing_kept, kept.candidates.len == 0 and !kept.restoring and !kept.stashed);
        }
        started(app, op, call);
        const refused = refusal(app, op, call);
        Sometimes.at(.refused_at_its_turn, refused != null);
        if (refused) |why| return .{ .fail = .{ .name = .@"Git.Failed", .cause = why } };
        // The history of the checked-out branch is HEAD's, which the status carries (ADR 0215).
        if (op == .@"Op.ShowBranch" and !app.showsOther()) return .done;
        // No text searches nothing, and a history without a commit has nothing to find.
        if (op == .@"Op.SearchHistory" and app.history.search.from.get() == null) return .done;
        // Nor does a file's history, nor Show All Commits without a text.
        if (op == .@"Op.ShowFileHistory" and app.history.search.from.get() == null) return .done;
        // Nor one person's commits, nor Show Everyone's Commits without a text or a file.
        if (op == .@"Op.ShowAuthorHistory" and app.history.search.from.get() == null) return .done;
        // The window of no repository reads nothing, nor one handed what a call read for it.
        if (comptime op == .@"Op.OpenWindow") if (call.kept.candidates.len == 0) return .done;
        // Nor does it read issues; showing the area reads them only where none were read
        // (docs/adr/0286-issues-are-an-area-of-the-window.md).
        if (op == .@"Op.ReadIssues") if ((call.subject orelse t.Subject{}).repository == null) return .done;
        if (op == .@"Op.ShowIssues") if (app.issues.get() != null) return .done;
        // A start that failed loaded no windows, nor one that has not read the saved state yet,
        // which a quit runs beside: the quit saves none over those saved.
        if (op == .@"Op.SaveWindows" and (app.shared.start_failed or !app.shared.loaded)) return .done;
        return first(app, op, call);
    };
    switch (ended) {
        inline else => |outcome, tag| {
            if (comptime std.mem.eql(u8, @tagName(tag), "asked")) return questionEnded(app, op, call, outcome);
            const effect = @field(M.Effect, @tagName(tag));
            // What ended is the step the call asked for last.
            Always.at(.step_ended_is_the_one_asked_last, std.mem.eql(u8, @tagName(call.step.?), @tagName(tag)));
            switch (outcome) {
                .result => |result| {
                    if (check.problem(result)) |why| return .{ .fail = .{ .name = .@"Result.Invalid", .cause = why } };
                    return succeeded(app, op, call, effect, result);
                },
                .failure => |err| {
                    // A read of the programs or of the tools that fails opens the settings all the
                    // same, which then know of none found (ADR 0207); the editors and the
                    // terminals are read after tools that failed.
                    // So does a read of the keys that can sign, and the repository settings, which
                    // then list none (docs/decisions.md).
                    if (comptime op == .@"Op.LoadRepositorySettings") if (err.name != .Cancelled) {
                        if (effect == .@"Git.SigningKeys") {
                            app.shared.signing_keys.clear();
                            call.kept.taken += 1;
                            return .@"Git.RepositorySettings";
                        }
                    };
                    if (comptime op == .@"Op.ListPrograms") if (err.name != .Cancelled) switch (effect) {
                        .@"Git.SigningKeys" => {
                            app.shared.signing_keys.clear();
                            call.kept.taken += 1;
                            return .@"Git.CompareTools";
                        },
                        .@"Git.CompareTools" => {
                            app.shared.compare_tools.clear();
                            call.kept.taken += 1;
                            return .@"External.Programs";
                        },
                        else => {
                            app.shared.programs.clear();
                            return .done;
                        },
                    };
                    // A read of the issues as the window opens that fails says nothing: the area
                    // says why once it is shown (`Op.ShowIssues`).
                    if (op == .@"Op.ReadIssues" or op == .@"Op.ReadArrivedIssues") return .done;
                    // Nor does a read of HEAD's files beside the area Issues: an issue's text
                    // completes and refers to the changed files alone until another read brings them.
                    if (op == .@"Op.ReadHeadFiles") return .done;
                    return stepFailed(app, op, call, effect, err);
                },
            }
        },
    }
}

/// What a call changes in the model when it starts, at its first step. A call
/// that waits for one of its subject starts once its turn comes, so the model
/// may have changed since its request was made (ADR 0079). A call that only
/// reads the repository waits for none and starts when it is made (ADR 0081):
/// so does the one below.
fn started(app: *Window, comptime op: M.Operation, call: Rt.StepCall(op)) void {
    // A call made from a confirmation whose box "Do not show this message again" is ticked turns
    // its prompt off first
    // (docs/adr/index.md#0119). The box is of a window's dialog, and a window's stack holds its
    // main view at least.
    if (comptime @hasField(M.Next(op), "State.PromptOff")) if (app.dont_show_again) {
        call.kept.prompt_off = dialogs.promptOf(call.stack[call.stack.len - 1]);
    };
    switch (op) {
        .@"Op.OpenFromOutside" => arrival.starts(app, call),
        .@"Op.LoadDiff" => {
            selectDiff(app, call);
            app.selection.asked.set(app.gpa, call.request);
        },
        // A comparison asked for ends the search, whose list it takes the place of.
        .@"Op.LoadCompare" => {
            app.history.compare_asked.setMaybe(app.gpa, call.request.branch);
            if (call.request.branch != null) app.clearSearch();
        },
        // The search is of the text typed last, from the history as it is now; its first page
        // is asked for. A comparison still loading, asked for before, is shown no more: the
        // search is offered while none is shown.
        // Of a file's history, of its commits, or all of them as the text is emptied.
        .@"Op.SearchHistory" => {
            const r = call.request;
            const searches = r.searches();
            app.startSearch(r, if (searches and r.from.len != 0) r.from else null);
            if (searches) app.clearComparison();
        },
        // A file's history, asked for in the changes, is of HEAD's: History is selected. It takes
        // the place of a comparison, a move and a search, as one by a text does. Show All Commits
        // lists the commits of the search's text, or every commit, and leaves none selected: the
        // file's diff of one was shown without the others of the commit.
        .@"Op.ShowFileHistory" => {
            const r = call.request;
            switch (call.action) {
                .@"file.history" => {
                    if (!core.Window.madeInHistory(call.stack)) app.showHistory();
                    app.clearComparison();
                    app.endMove();
                },
                .@"fileHistory.end" => {
                    app.clearFileSelection();
                    app.selection.commits.clear();
                    app.selection.commit_files.clear();
                    app.selection.description = .{};
                },
            }
            const searches = r.searches();
            app.startSearch(r, if (searches and r.from.len != 0) r.from else null);
            app.history.consistent();
        },
        // One person's commits, asked for in another area, are of HEAD's: History is selected. They
        // take the place of a comparison and a move, as a file's history does. Show Everyone's
        // Commits lists the commits of the search's text and of the file, or every commit; the
        // commits selected stay, as they are every author's commits too.
        .@"Op.ShowAuthorHistory" => {
            const r = call.request;
            if (call.action == .@"history.author") {
                if (!core.Window.madeInHistory(call.stack)) app.showHistory();
                app.clearComparison();
                app.endMove();
            }
            const searches = r.searches();
            app.startSearch(r, if (searches and r.from.len != 0) r.from else null);
            app.history.consistent();
        },
        // The dialog checks for conflicts until the read of the branch picked last arrives.
        .@"Op.PreviewMerge" => app.merge_preview.set(app.gpa, .{ .branch = call.request.branch }),
        // The branch is selected when the call starts, before its page arrives (ADR 0215).
        .@"Op.ShowBranch" => {
            const shown = core.BranchOf.shownBy(call.action);
            // `prepare` refused a branch the status doesn't hold, in the same message.
            Always.at(.branch_shown_is_in_the_status, if (shown.remote) |remote|
                app.remoteBranchOf(remote, shown.branch) != null
            else
                forms.contains(app.st().branches, shown.branch));
            app.showBranch(shown);
        },
        // The milestone shown is the one asked for, before the issues arrive.
        .@"Op.ShowIssues" => Window.showIssues(call.keep, app, call.action),
        // The history shows the commit selected before its page and its diff arrive.
        .@"Op.ShowCommit" => app.showCommit(Window.commitShownBy(call.action), call.request),
        // The file is selected before its content arrives.
        .@"Op.ShowFile" => app.selectTreeFile(call.request.path),
        .@"Op.ShowFiles" => app.filesShowStarts(call.request),
        // The worktree the repository had open, then its own folder if that one is gone.
        .@"Op.SwitchRepository" => {
            const r = call.request;
            var candidates: std.ArrayList(t.OpenRepository) = .empty;
            if (r.worktree != null) must(candidates.append(call.keep, r));
            must(candidates.append(call.keep, .{ .repository = r.repository }));
            call.kept.candidates = candidates.items;
            ownFolderLast(candidates.items, r.repository);
        },
        // The repository of the window opens with what was read for it, else is read: the worktree
        // it had open, then its own folder; one whose folder is gone leaves the window with none.
        .@"Op.OpenWindow" => if (call.params.repository) |repository| {
            // The window's start opens the repository the window was opened for.
            Always.at(.window_opens_what_it_was_opened_for, eql(app.opened_for.get().?, repository));
            if (folds.takeHanded(app, repository)) return;
            var candidates: std.ArrayList(t.OpenRepository) = .empty;
            openOrOwn(app, op, call, &candidates, repository);
            call.kept.candidates = candidates.items;
            ownFolderLast(candidates.items, repository);
            call.kept.saved = savedOpen(app, op, call, repository);
        },
        .@"Op.RemoveRepository" => removing(app, call),
        // Commits moved by the keyboard are dropped: the move ends, whatever git does (ADR 0184).
        .@"Op.ReorderCommits", .@"Op.StashAndReorder" => app.endMove(),
        .@"Op.CreateTag", .@"Op.DeleteTag", .@"Op.Push", .@"Op.ForcePush", .@"Op.PublishBranch" => {
            tagsOfCall(app, op, call);
        },
        .@"Op.SaveRepositorySettings" => if (call.request.publish != null) tagsOfCall(app, op, call),
        .@"Op.PinBranch", .@"Op.UnpinBranch", .@"Op.RenameBranch", .@"Op.DeleteBranch" => pinsOfCall(app, op, call),
        .@"Op.DeleteBranches" => pinsOfDeletions(app, op, call),
        else => {},
    }
}

/// The branches pinned to the top of the sidebar once the call `call` is done, as it starts: a
/// branch pinned is added, one unpinned or deleted leaves them, and one renamed keeps its pin on
/// its new name. A call that changes none of them leaves `pins_after` null
/// (docs/adr/0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md).
fn pinsOfCall(app: *const Window, comptime op: M.Operation, call: Rt.StepCall(op)) void {
    const kept = call.kept;
    const tree = (call.subject orelse return).repository orelse return;
    const repository = keep(op, call, listedOf(app, tree).repository);
    const pinned = app.shared.pinnedOf(repository);
    const branch = call.request.branch;
    if (op != .@"Op.PinBranch" and !forms.contains(pinned, branch)) return;
    var after: std.ArrayList([]const u8) = .empty;
    for (pinned) |name| if (!eql(name, branch)) must(after.append(call.keep, keep(op, call, name)));
    switch (op) {
        .@"Op.PinBranch" => if (forms.contains(pinned, branch)) return else {
            must(after.append(call.keep, keep(op, call, branch)));
        },
        .@"Op.RenameBranch" => if (!forms.contains(after.items, call.request.name)) {
            must(after.append(call.keep, keep(op, call, call.request.name)));
        },
        else => {},
    }
    kept.pins_of = repository;
    kept.pins_after = after.items;
}

/// The branches pinned once the review's deletions `call` are done, as it starts: those it deletes
/// leave them; a call that deletes none of them leaves `pins_after` null.
fn pinsOfDeletions(app: *const Window, comptime op: M.Operation, call: Rt.StepCall(op)) void {
    const kept = call.kept;
    const tree = (call.subject orelse return).repository orelse return;
    const repository = keep(op, call, listedOf(app, tree).repository);
    const pinned = app.shared.pinnedOf(repository);
    var after: std.ArrayList([]const u8) = .empty;
    for (pinned) |name| if (!forms.contains(call.request.branches, name)) {
        must(after.append(call.keep, keep(op, call, name)));
    };
    if (after.items.len == pinned.len) return;
    kept.pins_of = repository;
    kept.pins_after = after.items;
}

/// The tags the call `call` pushes, or changes the list of, as it starts: those of the repository
/// of its subject that wait for a push, and those that wait once it is done. A tag made waits; one
/// deleted waits no more; a push that succeeds takes them all, whichever remote it goes to, as
/// `clearTagsToPush` of GitHub Desktop forgets them
/// (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md).
fn tagsOfCall(app: *const Window, comptime op: M.Operation, call: Rt.StepCall(op)) void {
    const kept = call.kept;
    const tree = (call.subject orelse return).repository orelse return;
    const repository = keep(op, call, listedOf(app, tree).repository);
    const waiting = uim.typed.clone(call.keep, app.shared.tagsWaiting(repository));
    kept.tags_of = repository;
    kept.tags_waiting = waiting;
    var after: std.ArrayList([]const u8) = .empty;
    switch (op) {
        .@"Op.CreateTag" => {
            must(after.appendSlice(call.keep, waiting));
            const name = call.request.name;
            if (!forms.contains(waiting, name)) must(after.append(call.keep, keep(op, call, name)));
        },
        .@"Op.DeleteTag" => {
            for (waiting) |tag| if (!forms.contains(call.request.tags, tag)) must(after.append(call.keep, tag));
            if (after.items.len == waiting.len) return;
        },
        // A push with none waiting changes none.
        else => if (waiting.len == 0) return,
    }
    kept.tags_after = after.items;
}

/// What holds of the working trees a call that opens `repository` reads, in their order: the
/// worktree the repository had open, if it had one, and then its own folder, which opens where
/// that worktree is gone.
fn ownFolderLast(candidates: []const t.OpenRepository, repository: []const u8) void {
    Always.at(.a_worktree_then_the_own_folder, candidates.len == 1 or candidates.len == 2);
    for (candidates, 0..) |candidate, i| {
        Always.at(.candidates_of_the_repository_opened, eql(candidate.repository, repository));
        Always.at(.a_worktree_then_the_own_folder, (candidate.worktree == null) == (i == candidates.len - 1));
    }
}

/// The repositories a removal reads. The current one removed, the one the request names opens in
/// its place, with the worktree it has open, else the next of the others that opens; the saved
/// state forgets the one removed once it is known which opens. Another one removed leaves the
/// current one, which the saved state names at once
/// (docs/adr/index.md#0138).
fn removing(app: *const Window, call: Rt.StepCall(.@"Op.RemoveRepository")) void {
    const op = .@"Op.RemoveRepository";
    const r = call.request;
    const current = app.current.get() orelse return;
    // The repository of the window removed, the window shows none.
    if (eql(current, r.repository)) return;
    const open: t.OpenRepository = .{
        .repository = keep(op, call, current),
        .worktree = if (app.worktree.get()) |worktree| keep(op, call, worktree) else null,
    };
    call.kept.candidates = must(call.keep.dupe(t.OpenRepository, &.{open}));
    call.kept.saved = open;
}

/// Why git would refuse a call of `op` that starts now, as the model says: the core asks for no
/// command git refuses. A call that waits for its turn starts once the calls before it changed the
/// repository, so this is checked when it starts, not when its request is made. Null for a call
/// the model doesn't refuse, and for one made for a repository that is no longer the current one,
/// whose status the model doesn't hold.
fn refusal(app: *const Window, comptime op: M.Operation, call: Rt.StepCall(op)) ?[]const u8 {
    if (app.dropped(op, call.subject)) return null;
    const r = call.request;
    return switch (op) {
        // docs/adr/index.md#0107; a commit adds a file resolved by hand, as a continue does.
        .@"Op.Commit", .@"Op.CommitFixup" => if (app.st().unresolved() != 0) texts.commit_conflicted else null,
        .@"Op.AmendCommit" => if (app.st().conflicts.len != 0) texts.commit_conflicted else null,
        // docs/adr/index.md#0108
        // Those that stash first are checked before the stash and before the rewrite; the pop after
        // the rewrite is not one (docs/adr/index.md#0210).
        .@"Op.ReorderCommits", .@"Op.SquashCommits", .@"Op.StashAndReorder", .@"Op.StashAndSquash" => {
            const reorder = op == .@"Op.ReorderCommits" or op == .@"Op.StashAndReorder";
            const stashes = op == .@"Op.StashAndReorder" or op == .@"Op.StashAndSquash";
            if (stashes and call.kept.taken > 1) return null;
            const named: ?[]const u8 = if (reorder) r.before else r.onto;
            if (!writesMergeAgain(app, r.shas, named)) return null;
            return texts.rewrites_merge;
        },
        // An edit of an older commit's message is a rebase from it, as a reorder of it is; HEAD's
        // is an amend, which writes no other commit.
        .@"Op.EditCommitMessage", .@"Op.StashAndEditMessage" => {
            if (op == .@"Op.StashAndEditMessage" and call.kept.taken > 1) return null;
            if (!writesMergeAgain(app, &.{r.sha}, null)) return null;
            return texts.rewrites_merge;
        },
        else => null,
    };
}

/// Whether a reorder or a squash of `shas` that names the commit `also` too, the one a reorder
/// moves them right before or the one a squash squashes them into, writes a merge again, as the
/// loaded history says: the rebase writes again the commits from the oldest it names up to HEAD.
/// A commit that is not loaded is older than those loaded, which are then all written again; a
/// merge among the commits not loaded is git's to refuse. A reorder names only loaded commits,
/// the place under the last row too, so it is counted exactly.
fn writesMergeAgain(app: *const Window, shas: []const []const u8, also: ?[]const u8) bool {
    const loaded = app.loadedCommits();
    var oldest: usize = 0;
    var all_loaded = true;
    for (shas) |sha| {
        if (app.commitIndex(sha)) |i| oldest = @max(oldest, i) else all_loaded = false;
    }
    if (also) |target| {
        if (app.commitIndex(target)) |i| oldest = @max(oldest, i) else all_loaded = false;
    }
    const written = if (!all_loaded) loaded.len else oldest + 1;
    return app.rewritableCount() < @min(written, loaded.len);
}

/// A file the user selects is selected when its call starts, before its diff
/// arrives, so its row is highlighted without waiting for it; so are the
/// commits of the history, which the diff of a file of theirs is asked with.
fn selectDiff(app: *Window, call: Rt.StepCall(.@"Op.LoadDiff")) void {
    const selection = &app.selection;
    const of: core.FileOf, const path = switch (call.action) {
        .@"commit.select" => |picked| {
            app.clearFileSelection();
            // `prepare` refused a selection of no commits (check.zig), and one that names a
            // commit twice (requests.zig).
            Always.at(.commits_selected_some_once_each, picked.shas.len != 0 and !core.namesTwice(picked.shas));
            // Other commits selected collapse the description again (docs/decisions.md).
            const same = if (selection.commits.get()) |before| eqlShas(before, picked.shas) else false;
            if (!same) selection.description = .{};
            selection.commits.set(app.gpa, picked.shas);
            // Their files come with their diff.
            selection.commit_files.clear();
            // The window has one selection: the entry of the reflog selected is so no more.
            app.reflog_selected = null;
            // Of a file's history, one commit is shown with the diff of that file alone
            // (requests.zig).
            if (call.request.of().path()) |path| {
                selection.file.set(app.gpa, path);
                selection.file_of = .commit;
            }
            return;
        },
        // An entry of the reflog selects its commit, whose files come with its diff; the request
        // names it, of the entry the reflog read holds (requests.zig).
        .@"reflog.entry.select" => |choice| {
            app.clearFileSelection();
            const shas = call.request.extent.plain.commits.shas;
            const same = if (selection.commits.get()) |before| eqlShas(before, shas) else false;
            if (!same) selection.description = .{};
            selection.commits.set(app.gpa, shas);
            selection.commit_files.clear();
            app.selectReflogEntry(choice.entry);
            return;
        },
        .@"diff.expandWholeFile", .@"diff.collapseExpanded", .@"diff.expand" => return,
        .@"commitFile.select" => |file| .{ .commit, file.path },
        .@"stashFile.select" => |file| .{ .stash, file.path },
        .@"changes.file.select" => |file| .{ .working, file.path },
    };
    app.clearFileSelection();
    // `prepare` refused a file without a path (check.zig), and a changed file or a file of the
    // stash the status doesn't hold, or a file of commits the history doesn't list, in the same
    // message: a call that reads starts when it is made.
    Always.at(.selected_file_has_a_path, path.len != 0);
    switch (of) {
        .working => Always.at(.selected_file_is_changed, app.isChanged(path)),
        .stash => Always.at(.selected_file_is_of_the_stash, app.stashChanges(path)),
        .commit => Always.at(.selected_file_is_of_the_commits, app.listsCommitFile(path)),
    }
    selection.file.set(app.gpa, path);
    selection.file_of = of;
}

/// Whether `x` and `y` name the same commits in the same order.
fn eqlShas(x: []const []const u8, y: []const []const u8) bool {
    if (x.len != y.len) return false;
    for (x, y) |a, b| if (!eql(a, b)) return false;
    return true;
}

/// The first step: the first command, or the status, or nothing at all.
fn first(app: *const Window, comptime op: M.Operation, call: Rt.StepCall(op)) M.Next(op) {
    if (comptime @typeInfo(M.EffectOf(op)).@"enum".field_names.len == 0) return .done;
    if (comptime actsOnCurrent(op)) {
        const subject = call.subject orelse return noRepository(op);
        if (subject.repository == null) return noRepository(op);
    }
    // Clearing a comparison reads nothing.
    if (op == .@"Op.LoadCompare") {
        if (call.request.branch == null) return .done;
    }
    return command(op, call, 0) orelse status(app, op, call) orelse noneOpened(op, call);
}

/// `text`, copied to live as long as the call.
fn keep(comptime op: M.Operation, call: Rt.StepCall(op), text: []const u8) []const u8 {
    return must(call.keep.dupe(u8, text));
}

fn noRepository(comptime op: M.Operation) M.Next(op) {
    return .{ .fail = .{ .name = .@"Git.Failed", .cause = texts.no_repository } };
}

/// A step ended with `result`: the model takes it, and the call goes on.
fn succeeded(
    app: *Window,
    comptime op: M.Operation,
    call: Rt.StepCall(op),
    comptime effect: M.Effect,
    result: M.ResultOf(effect),
) M.Next(op) {
    const kept = call.kept;
    const dropped = app.dropped(op, call.subject);
    // The saved state forgot the repository removed: so does the model (ADR 0138).
    if (comptime op == .@"Op.RemoveRepository" and effect == .@"State.Forget") {
        folds.forgotten(app, call);
        if (kept.held) |held| return taken(app, op, call, held);
        if (kept.status_read) return end(op, call);
        // Another than the window's was forgotten, among the commands: the window's own is
        // forgotten with the status of what opens held, or as the last the call does.
        Always.at(.removal_of_another_keeps_the_own_saved, kept.saved != null);
    }
    // The saved state names what the call opens: the model takes the status held for it (ADR 0138).
    if (kept.held) |held| {
        // The step that ended is the one that saved it.
        Always.at(.held_status_waits_for_the_save, comptime saves(@tagName(effect)));
        return taken(app, op, call, held);
    }
    // git asked, and waits: the call asks the person with the dialog of the question. One that
    // can't ask gives git up, and fails as git does where nothing answers (ADR 0252).
    if (comptime M.ResultOf(effect) == t.RemoteEnd) if (result.prompt) |prompt| {
        if (comptime M.asks(op)) if (canAsk(op, call)) return .{ .ask = questionOf(op, call, prompt) };
        const said = texts.askedOf(call.keep, prompt, app.shared.home.get());
        const cause = texts.lastingFailure(call.keep, .@"Remote.Failed", lastingOf(app, op, call), said);
        // The sync of the issues behind a fetch, a pull or a push that can't ask, the
        // background's: it is given up and fails as a sync does, and the call goes on past it.
        if (ofSync(op, call, effect)) {
            if (!dropped) app.issuesNotSynced(op, call.id, call.task, .{ .name = .@"Remote.Failed", .cause = cause });
            kept.taken += 1;
            return .@"Git.GiveUp";
        }
        kept.failure = .{ .name = .@"Remote.Failed", .cause = cause };
        return .@"Git.GiveUp";
    };
    // A pull fetched, and merged nothing, as changes are in the way of its merge: the status is
    // read, and the call fails. A pull of its own asks to stash them (`Pull.ChangesInTheWay`), and
    // the model keeps what is in the way for the question; one that stashed first restores the
    // stash, as after any command that did nothing (`restoresAfter`), and says why in git's way.
    if (comptime M.ResultOf(effect) == t.RemoteEnd) if (result.inTheWay.len != 0) {
        const asks = op == .@"Op.Pull" and !dropped;
        if (asks) app.in_the_way.set(app.gpa, result.inTheWay);
        kept.failure = .{
            .name = if (asks) .@"Pull.ChangesInTheWay" else .@"Git.Failed",
            .cause = texts.inTheWay(call.keep, .merge, result.inTheWay),
        };
        return status(app, op, call) orelse end(op, call);
    };
    // git refused a revert or a cherry-pick over changes in its way, and nothing moved: the status
    // is read, and the call fails in the app's words. A revert of its own asks to stash them
    // (`Revert.ChangesInTheWay`), as a pull does; one that stashed first restores the stash.
    if (comptime M.ResultOf(effect) == t.PickEnd) if (result.inTheWay.len != 0) {
        const asks = op == .@"Op.RevertCommit" and !dropped;
        if (asks) app.in_the_way.set(app.gpa, result.inTheWay);
        const refused: texts.Refused = if (effect == .@"Git.Revert") .revert else .@"cherry-pick";
        kept.failure = .{
            .name = if (asks) .@"Revert.ChangesInTheWay" else .@"Git.Failed",
            .cause = texts.inTheWay(call.keep, refused, result.inTheWay),
        };
        return status(app, op, call) orelse end(op, call);
    };
    // A call that stops recorded what it made with no status read (`recordOf`): the list of every
    // window takes it, and no window opens it, the one of the call closing or the app quitting.
    if (comptime effect == .@"State.Open") if (call.stopping) folds.listed(app, call.step.?.@"State.Open", true);
    // A git older than the oldest GitDesk runs with ends the start (ADR 0162).
    if (comptime effect == .@"Git.Version") if (tooOld(op, call, result)) |err| return .{ .fail = err };
    if (effect == .@"Git.Status") {
        // The status read is of the first of the working trees left that may open.
        if (comptime looksAmongCandidates(op)) {
            const candidate = kept.candidates[0];
            const read = call.step.?.@"Git.Status";
            const first_candidate = candidate.worktree orelse candidate.repository;
            Always.at(.status_read_of_the_first_candidate, eql(read.worktree, first_candidate));
            Always.at(.status_read_of_the_first_candidate, eql(read.repository, candidate.repository));
        }
        // What a call opens, the saved state names first, unless it does already.
        if (comptime core.isRepositoryOp(op)) if (kept.failure == null) {
            if (opening(op, call, result)) |open| if (!names(kept.saved, open) and !folds.madeKnown(app, op, open)) {
                kept.held = uim.typed.clone(call.keep, result);
                return saveOf(op, call, uim.typed.clone(call.keep, open));
            };
        };
        return taken(app, op, call, result);
    }
    // Whether `Git.StashPush` made a stash is the call's, whatever repository is shown (ADR 0218).
    if (comptime effect == .@"Git.StashPush") kept.stashed = result.stashed;
    // A prompt turned off, the tags that wait for a push, the branches pinned and the groups of
    // the repositories are the app's, whatever repository is shown.
    const apps = effect == .@"State.PromptOff" or effect == .@"State.TagsToPush" or
        effect == .@"State.PinnedBranches" or effect == .@"State.RepositoryGroups";
    if (!dropped or apps) folds.fold(app, op, call, effect, result);
    // What the folder of a request from outside GitDesk holds is the request's.
    if (comptime op == .@"Op.OpenFromOutside" and effect == .@"Git.Locate") arrival.found(app, call, result);
    // A sync of the issues went through, or the answer to its question: one that fails after it
    // says so again, and the notice that the issues were not synced goes.
    if (!dropped and syncStep(op, call, effect)) app.issuesSynced();
    if (op == .@"Op.LoadAppState" and effect == .@"Git.Identity") return status(app, op, call) orelse .done;
    // The issues read as the area Issues shows, and HEAD's files beside them, end their calls.
    if (op == .@"Op.ShowIssues" or op == .@"Op.ReadHeadFiles") return .done;
    // A command given up did not end: a stash pushed before it is restored as after one that failed
    // (`restoresAfter`).
    if (effect != .@"Git.GiveUp") kept.taken += 1;
    if (kept.status_read) return readAfter(app, op, call, effect);
    // A sync of the issues given up as it asked may have merged some: they are read again.
    if (comptime writesIssues(op) and effect == .@"Git.GiveUp") if (kept.failure != null) return .@"Git.Issues";
    // The index was set back after a command failed: the status follows.
    if (kept.failure != null) return status(app, op, call) orelse end(op, call);
    const next_command = command(op, call, kept.taken) orelse return status(app, op, call) orelse noneOpened(op, call);
    // What the model learned since the call started, from a call that reads beside it, can make git
    // refuse the next command: the call fails as if it had, once the status is read.
    if (refusal(app, op, call)) |why| {
        Sometimes.at(.refused_between_commands, true);
        kept.failure = .{ .name = .@"Git.Failed", .cause = why };
        if (kept.taken > 1) if (indexSetBack(op, call)) |reset| return reset;
        return status(app, op, call) orelse .{ .fail = kept.failure.? };
    }
    return next_command;
}

// ---- git's questions (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md) ----

/// The dialog that asks `prompt`, git's question, with its params.
fn questionOf(comptime op: M.Operation, call: Rt.StepCall(op), prompt: t.GitPrompt) M.AskOf(op) {
    const a = call.keep;
    return switch (prompt) {
        .credentials => |asked| .{ .SignInDialog = uim.typed.clone(a, asked) },
        .passphrase => |asked| .{ .PassphraseDialog = uim.typed.clone(a, asked) },
        .host => |asked| .{ .TrustHostDialog = uim.typed.clone(a, asked) },
        .other => |asked| .{ .GitQuestionDialog = uim.typed.clone(a, asked) },
    };
}

/// The question a call asked ended. Answered, the answer is handed to git, as the form of the
/// dialog holds it while it is still open. Cancelled, by the person, by the driver, or by the
/// close of its window or a quit, git is given up, and the call ends as a cancel does: the status
/// the command left is read where the call doesn't stop, and it fails with `Cancelled`, whose route
/// is quiet.
fn questionEnded(app: *const Window, comptime op: M.Operation, call: Rt.StepCall(op), how: M.Asked(op)) M.Next(op) {
    // It asked after a command that asked, and took no step since.
    Always.at(.question_asked_with_no_step_since, call.step == null);
    switch (how) {
        .failure => |err| {
            call.kept.failure = .{ .name = err.name, .cause = keep(op, call, err.cause) };
            return .@"Git.GiveUp";
        },
        .result => |answered| switch (answered) {
            inline else => |_, tag| return .{ .@"Git.Answer" = answerIn(app, op, call, @field(M.View, @tagName(tag))) },
        },
    }
}

/// The answer the dialog `view` hands to git, from its form, copied for the call.
fn answerIn(app: *const Window, comptime op: M.Operation, call: Rt.StepCall(op), comptime view: M.View) t.Answer {
    const a = call.keep;
    const secret = struct {
        fn of(arena: std.mem.Allocator, typed: ?uim.Secret) uim.Secret {
            return .{ .text = must(arena.dupe(u8, if (typed) |s| s.text else "")) };
        }
    }.of;
    return switch (view) {
        .SignInDialog => {
            const values = app.forms.get(.SignInDialog) orelse t.SignInFields{};
            return .{ .credentials = .{
                .username = keep(op, call, values.username orelse ""),
                .password = secret(a, values.password),
            } };
        },
        .PassphraseDialog => {
            const values = app.forms.get(.PassphraseDialog) orelse t.PassphraseFields{};
            return .{ .secret = secret(a, values.passphrase) };
        },
        .TrustHostDialog => .trust,
        .GitQuestionDialog => {
            const values = app.forms.get(.GitQuestionDialog) orelse t.AnswerFields{};
            return .{ .secret = secret(a, values.answer) };
        },
        else => @compileError(@tagName(view) ++ " asks no question of git's"),
    };
}

/// The request of the command whose question a call asked or gave up: the call's command at
/// `kept.taken`, which counts those that ended before it.
fn askedBy(comptime op: M.Operation, call: Rt.StepCall(op)) ?M.Request {
    const asking = command(op, call, call.kept.taken) orelse return null;
    switch (asking) {
        inline else => |value, tag| {
            const name = @tagName(tag);
            if (comptime !@hasField(M.Request, name)) return null;
            return @unionInit(M.Request, name, value);
        },
    }
}

/// The status that ends a call's commands is read: the model takes it, and the reads after it
/// follow.
fn taken(app: *Window, comptime op: M.Operation, call: Rt.StepCall(op), result: t.Status) M.Next(op) {
    const kept = call.kept;
    // The status that ends a call's commands is taken once.
    Always.at(.status_taken_once, !kept.status_read);
    kept.held = null;
    kept.status_read = true;
    if (!app.dropped(op, call.subject)) takeStatus(app, op, call, result);
    if (comptime restoresStash(op)) if (restoresAfter(kept, result)) {
        kept.restoring = true;
        kept.status_read = false;
        return .@"Git.StashPop";
    };
    if (kept.failure) |failure| {
        const restored = kept.restoring or switchedAndRestored(op, call, result);
        kept.failure = conflictOr(op, failure, result, restored);
    }
    return readAfter(app, op, call, .@"Git.Status");
}

/// Whether a switch that brings the changes failed on the branch it switched to, `after` says:
/// the executor stashed the changes git refused to carry, switched, and restored them there, which
/// conflicted where `after` has conflicts, as GitHub Desktop's `checkoutAndBringChanges` leaves
/// them (docs/adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md).
fn switchedAndRestored(comptime op: M.Operation, call: Rt.StepCall(op), after: t.Status) bool {
    if (comptime op == .@"Op.CheckoutBranch") return std.mem.eql(u8, after.branch, call.request.branch);
    return false;
}

/// Whether a call of an operation that stashes before its command restores the stash once the
/// status `after` is read: the push stashed, the command after it failed or was refused, and
/// nothing waits, so nothing was rewritten or switched
/// (docs/adr/index.md#0218).
/// A command that stopped leaves the stash, as ADR 0210 decides.
fn restoresAfter(kept: *const Kept, after: t.Status) bool {
    if (kept.failure == null or !kept.stashed or kept.restoring) return false;
    // The push ended, and the command after it did not.
    if (kept.taken != 1) return false;
    // A status names what waits wherever a file is conflicted or a patch is not applied
    // (`t.Operation`).
    return after.operation == null;
}

/// The operations that stash the changes before a command, and restore them where it did nothing:
/// those whose effects are both a stash and its restore.
pub fn restoresStash(comptime op: M.Operation) bool {
    return @hasField(M.Next(op), "Git.StashPush") and @hasField(M.Next(op), "Git.StashPop");
}

/// The error a call of `op` fails with once git's version is `found`: `Git.TooOld`, with the git
/// found, where it is older than the oldest GitDesk runs with; null where it is not
/// (docs/adr/index.md#0162).
fn tooOld(comptime op: M.Operation, call: Rt.StepCall(op), found: t.GitVersion) ?OpError {
    if (found.version.order(core.oldest_git) != .lt) return null;
    const kept = uim.typed.clone(call.keep, found);
    const failure: M.Failure = .{ .@"Git.TooOld" = kept };
    return .of(failure, texts.gitTooOld(call.keep, kept, core.oldest_git));
}

/// The working tree a call of `op` opens once `read`, the status of it, was read: the repository
/// and the worktree open in it. Null for an operation that opens none.
fn opening(comptime op: M.Operation, call: Rt.StepCall(op), read: t.Status) ?t.OpenRepository {
    return switch (op) {
        .@"Op.OpenWindow", .@"Op.RemoveRepository", .@"Op.SwitchRepository" => call.kept.candidates[0],
        .@"Op.SwitchWorktree", .@"Op.ArriveInWorktree" => call.request,
        .@"Op.CreateRepository", .@"Op.AddLocalRepository", .@"Op.CloneRepository" => .{
            .repository = read.repository orelse return null,
        },
        else => null,
    };
}

/// The operations that read the status of the first of the working trees their call keeps as
/// those that may open (`Kept.candidates`).
fn looksAmongCandidates(comptime op: M.Operation) bool {
    return switch (op) {
        .@"Op.OpenWindow", .@"Op.RemoveRepository", .@"Op.SwitchRepository" => true,
        else => false,
    };
}

/// The step that makes the saved state name `open` as the current working tree: a removal saves it
/// as it forgets the repository removed, another operation opens it.
fn saveOf(comptime op: M.Operation, call: Rt.StepCall(op), open: t.OpenRepository) M.Next(op) {
    if (comptime op == .@"Op.RemoveRepository") {
        return .{ .@"State.Forget" = .{ .repository = call.request.repository } };
    }
    return .{ .@"State.Open" = open };
}

/// Whether the saved state names `open` as the current working tree, as far as the call knows.
fn names(saved: ?t.OpenRepository, open: t.OpenRepository) bool {
    const named = saved orelse return false;
    return eql(named.repository, open.repository) and core.optionalEql(named.worktree, open.worktree);
}

/// The step that sets the index back to the last commit after a command of a commit failed, or
/// was refused, once the commit began to fill the index: GitDesk leaves nothing in it between its
/// calls (docs/adr/index.md#0113). Null
/// for another operation, and for a commit that keeps the index of an operation that waits.
fn indexSetBack(comptime op: M.Operation, call: Rt.StepCall(op)) ?M.Next(op) {
    if (comptime op != .@"Op.Commit" and op != .@"Op.AmendCommit" and op != .@"Op.CommitFixup") return null;
    if (call.request.keepIndex) return null;
    return .{ .@"Git.ResetIndex" = .{} };
}

/// The end of a call whose status was read: it fails with the error of a
/// command that failed, if one did.
fn end(comptime op: M.Operation, call: Rt.StepCall(op)) M.Next(op) {
    return if (call.kept.failure) |failure| .{ .fail = failure } else .done;
}

/// The reads after the status that ends a call's commands, in their order: the diff that is
/// shown, the comparison asked for, the first page of the branch the history shows, the search of
/// the history listed, the reflog, the tree of the area Files with the content and the blame of its
/// file selected, and last the issues. Each is read where the call can have changed it and the
/// window shows it.
const ReadAgain = enum { diff, comparison, branch, search, reflog, tree, content, blame, issues };

/// The read that follows `after`, the status that ends a call's commands or a read after it: the
/// first of the reads after the one that ended that is wanted; the end of the call once none is,
/// or once the call is made for a working tree that is not open any more.
fn readAfter(app: *const Window, comptime op: M.Operation, call: Rt.StepCall(op), comptime after: M.Effect) M.Next(op) {
    const dropped = app.dropped(op, call.subject);
    Sometimes.at(.dropped_after_its_status, dropped);
    if (dropped) return end(op, call);
    const ended = readEnded(op, call, after);
    inline for (comptime std.enums.values(ReadAgain)) |read| {
        const follows = if (ended) |last| @backingInt(read) > @backingInt(last) else true;
        if (follows) if (readAgain(app, op, call, read, ended)) |next_read| return next_read;
    }
    return end(op, call);
}

/// The read after the status that `after` is, the step that ended; null for the status itself.
fn readEnded(comptime op: M.Operation, call: Rt.StepCall(op), comptime after: M.Effect) ?ReadAgain {
    return switch (after) {
        .@"Git.Diff" => .diff,
        .@"Git.Compare" => .comparison,
        // A page of the search names what it searches; one of the branch shown, nothing.
        .@"Git.Log" => {
            const page = call.step.?.@"Git.Log";
            return if (page.searches()) .search else .branch;
        },
        .@"Git.Reflog" => .reflog,
        .@"Git.Files" => .tree,
        .@"Git.FileContent" => .content,
        .@"Git.Blame" => .blame,
        .@"Git.Issues" => .issues,
        else => null,
    };
}

/// The step that reads `read` again for a call of `op`, once `ended` did; null where it is not
/// wanted. The file selected in the area Files is read right after its tree was read again, and its
/// blame right after its content.
fn readAgain(
    app: *const Window,
    comptime op: M.Operation,
    call: Rt.StepCall(op),
    comptime read: ReadAgain,
    ended: ?ReadAgain,
) ?M.Next(op) {
    if (comptime (read == .tree or read == .content or read == .blame) and !readsTreeAgain(op)) return null;
    return switch (read) {
        .diff => {
            if (comptime !readsAgain(op)) return null;
            return .{ .@"Git.Diff" = shownAgain(op, call, app) orelse return null };
        },
        .comparison => comparedAgain(op, call, app),
        .branch => branchAgain(op, call, app),
        .search => searchAgain(op, call, app),
        .reflog => reflogAgain(op, app),
        .tree => .{ .@"Git.Files" = app.treeAgain() orelse return null },
        .content => {
            // A tree of HEAD read for the window's files alone leaves the area's commit as it is.
            if (ended != .tree or app.files.at.get() != null) return null;
            return .{ .@"Git.FileContent" = Window.treeFileAgain(call.keep, app) orelse return null };
        },
        .blame => {
            if (ended != .content) return null;
            return .{ .@"Git.Blame" = Window.treeFileAgain(call.keep, app) orelse return null };
        },
        .issues => issuesAgain(op, call),
    };
}

/// Whether a call of `op` reads the tree of the area Files, and its file selected, again after its
/// status: the operations that list `Git.Files` among their effects, as `head_moves.effects` of the
/// machine lists it. Showing the area reads its own, and so does a file selected; the task
/// `ReadHeadFiles` reads HEAD's files alone.
fn readsTreeAgain(comptime op: M.Operation) bool {
    return op != .@"Op.ShowFiles" and op != .@"Op.ShowFile" and op != .@"Op.ReadHeadFiles" and
        @hasField(M.Next(op), "Git.Files");
}

/// HEAD's reflog read again after the status of a call that can have moved HEAD, or of a refresh,
/// whether its command failed or not, where the window read it: the operations that list
/// `Git.Reflog` among their effects, as `head_moves.effects` of the machine lists it
/// (docs/decisions.md). Null for another operation, and while the window has read none.
fn reflogAgain(comptime op: M.Operation, app: *const Window) ?M.Next(op) {
    if (comptime !readsReflogAgain(op)) return null;
    if (app.reflog.get() == null) return null;
    return .@"Git.Reflog";
}

/// Whether a call of `op` reads the reflog again after its status. Showing it reads its own.
fn readsReflogAgain(comptime op: M.Operation) bool {
    return op != .@"Op.ShowReflog" and @hasField(M.Next(op), "Git.Reflog");
}

/// The issues read again, last, after the status of a refresh, whether something before failed
/// or not: a change from outside, as `git issue` makes, shows in the area Issues and in the count
/// of the sidebar, whether the area was shown or not
/// (docs/adr/0286-issues-are-an-area-of-the-window.md); and after the status of a fetch, a pull or
/// a push that synced them, which each does once its command went through, whether the sync
/// failed or not. Null for another operation, and for one that synced nothing.
fn issuesAgain(comptime op: M.Operation, call: Rt.StepCall(op)) ?M.Next(op) {
    if (comptime !readsIssuesAgain(op)) return null;
    if (comptime @hasField(M.Next(op), "Git.SyncIssues")) {
        if (call.kept.failure != null) return null;
    }
    // A commit reads them where its message closes some, whether its closes went through or not.
    if (comptime closesIssues(op)) if (call.request.closes.len == 0) return null;
    return .@"Git.Issues";
}

/// Whether a call of `op` reads the issues again after its status. Reading them as a window
/// opens, and showing them, read their own, and so does a write of them, which reads no status.
fn readsIssuesAgain(comptime op: M.Operation) bool {
    return op != .@"Op.ReadIssues" and op != .@"Op.ReadArrivedIssues" and op != .@"Op.ShowIssues" and
        !writesIssues(op) and
        @hasField(M.Next(op), "Git.Issues");
}

/// Whether `op` writes the issues the repository keeps, and reads them after its write: a write
/// of one, and Sync Issues. A commit that closes some reads them after its status, and so does a
/// write of the workflow states, to `.gitissuez` of the working tree.
fn writesIssues(comptime op: M.Operation) bool {
    if (closesIssues(op)) return false;
    return @hasField(M.Next(op), "Git.CreateIssue") or @hasField(M.Next(op), "Git.EditIssue") or
        op == .@"Op.SyncIssues";
}

/// Whether a call of `op` closes the open issues its commit's message closes, after its commit.
fn closesIssues(comptime op: M.Operation) bool {
    return op == .@"Op.Commit";
}

/// The first page of the branch the history shows, read again after the status of a call that can
/// have moved it or switched away from it, whether its command failed or not: the operations that
/// list `Git.Log` among their effects
/// (docs/adr/index.md#0215). It reads as many commits as are loaded of it where more are, so the
/// tags and the marks of a remote of each follow, as a status reads those of HEAD's history.
/// Null for another operation, and where the history shows no branch that is not checked out.
fn branchAgain(comptime op: M.Operation, call: Rt.StepCall(op), app: *const Window) ?M.Next(op) {
    if (comptime !readsBranchAgain(op)) return null;
    if (!app.showsOther()) return null;
    if (comptime op == .@"Op.SaveHistoryOptions") if (call.action != .@"history.order.set") return null;
    const loaded: []const t.CommitInfo = app.history.branch_commits.get() orelse &.{};
    Sometimes.at(.branch_read_again, true);
    const limit = @max(t.page_size, @as(u32, @intCast(loaded.len)));
    return .{ .@"Git.Log" = .{
        .from = app.shownRef(call.keep).?,
        .offset = 0,
        .limit = limit,
        .order = app.shared.history_options.order,
    } };
}

/// The first page of the search of the history listed, read again after the status of a call that
/// can have moved HEAD or the branch the history shows, or after that branch's first page read
/// again: from the newest commit of the history listed, where the search started from another. It
/// reads as many commits as it found where more were, as `branchAgain` does. Null for another
/// operation, and while no search is shown.
fn searchAgain(comptime op: M.Operation, call: Rt.StepCall(op), app: *const Window) ?M.Next(op) {
    if (comptime !readsBranchAgain(op)) return null;
    if (!app.searching()) return null;
    const tip = app.searchFrom(call.keep) orelse return null;
    if (eql(tip, app.history.search.from.get() orelse "")) return null;
    const found: []const t.CommitInfo = app.history.search.found.get() orelse &.{};
    return .{ .@"Git.Log" = .{
        .from = keep(op, call, tip),
        .offset = 0,
        .limit = @max(t.page_size, @as(u32, @intCast(found.len))),
        .search = if (app.searchText()) |text| keep(op, call, text) else null,
        .file = if (app.fileHistory()) |path| keep(op, call, path) else null,
        .author = if (app.authorHistory()) |email| keep(op, call, email) else null,
    } };
}

/// Whether a call of `op` reads the first page of the branch the history shows, and the search of
/// the history listed, again after its status: the operations that list `Git.Log` among their
/// effects. Loading a page reads its own, and so do a search, a file's history and one person's.
fn readsBranchAgain(comptime op: M.Operation) bool {
    return op != .@"Op.LoadHistory" and op != .@"Op.ShowBranch" and op != .@"Op.SearchHistory" and
        op != .@"Op.ShowFileHistory" and op != .@"Op.ShowAuthorHistory" and @hasField(M.Next(op), "Git.Log");
}

/// The comparison asked for, read again after the status of a call that can have changed the
/// commits of either branch, whether its command failed or not: the operations that list
/// `Git.Compare` among their effects
/// (docs/adr/index.md#0149).
/// Null for another operation, and while no comparison is asked for.
fn comparedAgain(comptime op: M.Operation, call: Rt.StepCall(op), app: *const Window) ?M.Next(op) {
    if (comptime !readsComparisonAgain(op)) return null;
    const branch = app.history.compare_asked.get() orelse return null;
    return .{ .@"Git.Compare" = .{ .branch = keep(op, call, branch) } };
}

/// Whether a call of `op` reads the comparison asked for again after its status. Loading a
/// comparison reads its own.
fn readsComparisonAgain(comptime op: M.Operation) bool {
    return op != .@"Op.LoadCompare" and @hasField(M.Next(op), "Git.Compare");
}

/// Whether a call of `op` reads the diff that is shown again after its status:
/// a refresh does, and so does an operation that can change what it shows.
/// Loading a diff reads its own.
fn readsAgain(comptime op: M.Operation) bool {
    return op != .@"Op.LoadDiff" and @hasField(M.Next(op), "Git.Diff");
}

/// The diff that is shown, as the selection asks for it now and hiding white space as the diff
/// settings say, if it can have changed: the diff of a file of the working tree that is still a
/// change, or of a file of the stash while there is one. The diff of commits names them by their
/// shas, and reads the same whenever it is read, until white space is hidden or shown: then the
/// diff of a file of theirs is read again too, and a change of the layout reads none. It is asked
/// for while it loads too: what the call that loads it reads may be older.
fn shownAgain(comptime op: M.Operation, call: Rt.StepCall(op), app: *const Window) ?t.DiffRequest {
    const selection = &app.selection;
    const asked = selection.asked.get() orelse return null;
    const path = asked.of().path() orelse return null;
    const whitespace_toggled = comptime op == .@"Op.SaveDiffSettings";
    if (whitespace_toggled and call.action != .@"diffSettings.hideWhitespace.toggle") return null;
    switch (selection.file_of) {
        .working => if (!app.isChanged(path)) return null,
        .stash => if (!app.stashChanges(path)) return null,
        .commit => if (!whitespace_toggled) return null,
    }
    return app.diffRequest(uim.typed.clone(call.keep, asked.extent));
}

/// The name of the editor or the terminal the request of an open names, as the settings keep it or
/// the shell listed it; null for a request that names none, or one of an id the model doesn't know
/// (docs/adr/index.md#0207).
fn programName(app: *const Window, request: M.Request) ?[]const u8 {
    const open = switch (request) {
        .@"External.Open" => |open| open,
        else => return null,
    };
    const kind: forms.ProgramKind, const id = switch (open) {
        .editor => |in| .{ .editor, in.program orelse return null },
        .terminal => |in| .{ .terminal, in.program orelse return null },
        .gitConfig => |in| .{ .editor, in.program orelse return null },
        else => return null,
    };
    const program = forms.programOf(app.shared.found(), app.shared.settings, kind, id) orelse return null;
    return program.name;
}

/// A step ended with `failed`. A command's error waits until the status it
/// left is read, if the operation reads one. A failure of the platform is
/// worded here, from the effect's request and what the platform said
/// (ADR 0065), and so is a failure whose cause lasts, from what the call
/// knows of it and what git said (ADR 0165). A status that fails with
/// `Git.Failed`, `Repository.Missing` or `Repository.Locked` skips a
/// repository that is gone; only `Git.Failed` becomes a conflict.
fn stepFailed(
    app: *Window,
    comptime op: M.Operation,
    call: Rt.StepCall(op),
    comptime effect: M.Effect,
    failed: OpError,
) M.Next(op) {
    const kept = call.kept;
    const asked = M.requestOf(op, call.step.?);
    const err: OpError = if (texts.byPlatform(failed.name)) .{
        .name = failed.name,
        .cause = texts.shellFailure(call.keep, failed.name, asked, programName(app, asked), failed.cause),
    } else if (texts.lasts(failed.name)) .{
        .name = failed.name,
        .cause = texts.lastingFailure(call.keep, failed.name, lastingOf(app, op, call), failed.cause),
    } else failed;
    // A fetch or a push of the branch went through, and the sync of the issues after it failed, or
    // the answer to its question: the fetch or the push counts as done, and a notice says the
    // issues were not synced, and why (decided by the person, issue cd5e39f). A cancel ends the
    // call as one does.
    if (err.name != .Cancelled and ofSync(op, call, effect)) {
        if (!app.dropped(op, call.subject)) app.issuesNotSynced(op, call.id, call.task, err);
        return status(app, op, call) orelse end(op, call);
    }
    // A close of an issue after a commit that went through failed: the commit counts as done, a
    // notice says the issue was not closed, and why, and the next close follows.
    if (comptime closesIssues(op) and effect == .@"Git.EditIssue") {
        const issue = call.step.?.@"Git.EditIssue".issue;
        if (!app.dropped(op, call.subject)) app.issueNotClosed(op, call.id, call.task, issue, err);
        kept.taken += 1;
        return command(op, call, kept.taken) orelse status(app, op, call) orelse end(op, call);
    }
    // The saved state couldn't be made to name what the call opens: nothing opens (ADR 0138). The
    // status read for it is taken where it is of the working tree the window shows, as of the
    // repository open picked again: it is newer than the one the window holds.
    if (kept.held) |held| {
        app.takeStatus(held);
        return .{ .fail = err };
    }
    if (effect == .@"Git.Status") {
        // A repository that is gone stays in the list; the next one that opens is the current one.
        // So it is at the start, and once the current one was removed and none is current yet.
        // A switch to a repository whose worktree is gone opens its own folder.
        // A removal of the current one looks on past any failure: the one removed is gone already.
        const removes_current = op == .@"Op.RemoveRepository" and kept.saved == null;
        const looks_for_one = op == .@"Op.OpenWindow" or removes_current or
            (op == .@"Op.SwitchRepository" and kept.candidates.len > 1);
        const skips = removes_current or switch (err.name) {
            .@"Git.Failed", .@"Repository.Missing", .@"Repository.Locked" => true,
            else => false,
        };
        if (looks_for_one and skips and kept.candidates.len != 0) {
            kept.candidates = kept.candidates[1..];
            return status(app, op, call) orelse noneOpened(op, call);
        }
        // After a command that happened, the status is read once more, and then the call says it
        // is not read: what is shown is from before the command
        // (docs/adr/index.md#0137).
        // A command that was cancelled may have done part of its work; the user stopped the call,
        // so it is not read again.
        if (commandHappened(op, kept)) {
            const cancelled = if (kept.failure) |failure| failure.name == .Cancelled else false;
            if (!kept.status_retried and !cancelled) {
                kept.status_retried = true;
                if (status(app, op, call)) |again| return again;
            }
            // Of the working tree shown, the model says so; one a call makes or opens isn't shown.
            const shown = app.workTree() orelse "";
            if (eql(call.step.?.@"Git.Status".worktree, shown)) kept.status_unread = keep(op, call, err.cause);
            return .{ .fail = kept.failure orelse .{
                .name = if (texts.lasts(err.name)) err.name else .@"Git.Failed",
                .cause = texts.statusUnread(call.keep, err.cause),
            } };
        }
        return .{ .fail = kept.failure orelse err };
    }
    if (kept.status_read) {
        // The diff that is shown, or the comparison, read again after the commands of an operation
        // that changes the repository says nothing of them: it stays as it is, and the call ends as
        // they did.
        const after_commands = comptime (effect == .@"Git.Diff" and readsAgain(op) and op != .@"Op.RefreshStatus") or
            (effect == .@"Git.Compare" and readsComparisonAgain(op)) or
            (effect == .@"Git.Log" and readsBranchAgain(op)) or
            (effect == .@"Git.Reflog" and readsReflogAgain(op)) or
            ((effect == .@"Git.Files" or effect == .@"Git.FileContent" or effect == .@"Git.Blame") and
                readsTreeAgain(op)) or
            (effect == .@"Git.Issues" and readsIssuesAgain(op));
        if (after_commands) return readAfter(app, op, call, effect);
        return .{ .fail = err };
    }
    // A write of the issues that failed reads them again, as they are now, which another may have
    // changed, and the call fails with its error; a read after a write that failed fails with the
    // write's, and one after a write that ended ends the call, which keeps what was read
    // (docs/adr/0286-issues-are-an-area-of-the-window.md).
    if (comptime writesIssues(op)) {
        if (effect != .@"Git.Issues") {
            // A description edited since it was read is worded for the person, who sees it next.
            const changed = err.name == .@"Issue.Changed";
            const cause = if (changed) texts.description_changed else keep(op, call, err.cause);
            kept.failure = .{ .name = err.name, .cause = cause };
            return .@"Git.Issues";
        }
        return if (kept.failure) |failure| .{ .fail = failure } else .done;
    }
    // A removal whose folder stays, or that the saved state didn't take, changed nothing to read
    // (docs/adr/index.md#0122).
    if (op == .@"Op.RemoveRepository") return .{ .fail = err };
    // A command of a commit that fills the index failed: the index is set back before the status
    // is read. If that fails too, the call fails with the first error.
    const setting_back = effect == .@"Git.ResetIndex" and kept.failure != null;
    // Giving up a command that asked fails with the failure of its question, as setting back does.
    const giving_up = effect == .@"Git.GiveUp" and kept.failure != null;
    // A restore after a command that failed fails too: the call ends with the command's error, and
    // its cause says both (ADR 0218).
    if (kept.restoring) if (kept.failure) |command_failed| {
        const both = must(call.keep.print("{s}\n{s}", .{ command_failed.cause, err.cause }));
        kept.failure = .{ .name = command_failed.name, .cause = both };
        return status(app, op, call) orelse .{ .fail = kept.failure.? };
    };
    if (!setting_back and !giving_up) kept.failure = .{ .name = err.name, .cause = keep(op, call, err.cause) };
    if (effect != .@"Git.ResetIndex") if (indexSetBack(op, call)) |reset| return reset;
    return status(app, op, call) orelse .{ .fail = kept.failure.? };
}

/// Whether the step `effect` that ended of a call of `op` is the sync of the issues behind a fetch,
/// a pull or a push, or the answer to its question: one whose failure leaves the call done.
fn ofSync(comptime op: M.Operation, call: Rt.StepCall(op), comptime effect: M.Effect) bool {
    if (comptime writesIssues(op)) return false;
    return syncStep(op, call, effect);
}

/// Whether the step `effect` that ended of a call of `op` is a sync of the issues, or the answer to
/// its question: Sync Issues' own, or one behind a fetch, a pull or a push.
fn syncStep(comptime op: M.Operation, call: Rt.StepCall(op), comptime effect: M.Effect) bool {
    if (comptime !@hasField(M.Next(op), "Git.SyncIssues")) return false;
    return switch (effect) {
        .@"Git.SyncIssues" => true,
        .@"Git.Answer" => if (askedBy(op, call)) |command_asked| command_asked == .@"Git.SyncIssues" else false,
        else => false,
    };
}

/// What a failure whose cause lasts is about, as the call knows it (ADR 0165): the working tree the
/// step ran in; the command that talks to a remote, with the branch a push or a deletion on the
/// remote is of; and the remote it talked to, the URL a clone names, the remote a fetch of one
/// remote names, or the remote of the branch the model shows where a fetch, a pull or a push is of
/// that branch.
fn lastingOf(app: *const Window, comptime op: M.Operation, call: Rt.StepCall(op)) texts.Lasting {
    const stepped = M.requestOf(op, call.step.?);
    const request = switch (stepped) {
        // The answer to a command's question, and its giving up, fail as the command does (ADR 0252).
        .@"Git.Answer", .@"Git.GiveUp" => askedBy(op, call) orelse stepped,
        else => stepped,
    };
    const of_subject = if (call.subject) |subject| subject.repository else null;
    return switch (request) {
        .@"Git.Status" => |read| .{ .repository = read.worktree },
        .@"Git.Clone" => |clone| .{ .remote = .{ .url = clone.source }, .command = .clone },
        .@"Git.Fetch", .@"Git.Pull" => |of| .{
            .repository = of_subject,
            .remote = switch (of.remotes) {
                .ofBranch => shownRemote(app, op, call, of.branch),
                .named => |name| .{ .name = name },
                .all => null,
            },
            .command = .fetch,
        },
        .@"Git.Push" => |push| .{
            .repository = of_subject,
            .remote = shownRemote(app, op, call, push.branch),
            .command = .push,
            .branch = push.branch,
        },
        .@"Git.BranchDelete" => |deletion| .{
            .repository = of_subject,
            .command = if (deletion.deleteRemote) .deletion else null,
            .branch = deletion.branch,
        },
        .@"Git.SyncIssues" => |of| .{
            .repository = of_subject,
            .remote = shownRemote(app, op, call, of.branch),
            .command = .syncIssues,
        },
        else => .{ .repository = of_subject },
    };
}

/// The remote of `branch`, as the model's status names it, where the call is made for the working
/// tree shown and `branch` is its current branch.
fn shownRemote(
    app: *const Window,
    comptime op: M.Operation,
    call: Rt.StepCall(op),
    branch: ?[]const u8,
) ?texts.Lasting.Remote {
    if (app.dropped(op, call.subject)) return null;
    const s = app.st();
    if (!s.remote or !eql(s.branch, branch orelse "")) return null;
    return .{ .name = s.remoteName orelse return null };
}

/// Whether a command of a call of `op` happened before the status it reads: one ended, or failed,
/// or was cancelled, which may have left part of its work. Loading the app's state and a diff run
/// no command.
fn commandHappened(comptime op: M.Operation, kept: *const Kept) bool {
    switch (op) {
        .@"Op.LoadAppState", .@"Op.OpenWindow", .@"Op.LoadDiff" => return false,
        else => return kept.failure != null or kept.taken != 0,
    }
}

/// No repository opened of those a call looked for, or there was none to look for. A removal is
/// saved with none current (ADR 0138); the start leaves the one the saved state names, which
/// opens once its folder is back.
fn noneOpened(comptime op: M.Operation, call: Rt.StepCall(op)) M.Next(op) {
    if (comptime op == .@"Op.RemoveRepository") if (!call.kept.status_read) {
        call.kept.status_read = true;
        return .{ .@"State.Forget" = .{ .repository = call.request.repository } };
    };
    return .done;
}

/// The step a call asks for in place of `asked` once it stops, its window closing or the app
/// quitting (docs/adr/0237-a-call-of-a-window-that-closes-hears-how-its-effect-ended.md): no
/// read, since the status of a working tree no window shows is read when one shows it, and in
/// its place what records what the call did, else the end. A command it asks for runs: told to
/// stop, the executor runs one that writes to its end, and kills one that talks to a remote. The
/// sync of the issues behind a fetch, a pull or a push, the last of its commands, is left out too:
/// no window waits for it.
fn stopped(app: *const Window, comptime op: M.Operation, call: Rt.StepCall(op), asked: M.Next(op)) M.Next(op) {
    if (comptime @TypeOf(call.kept.*) != Kept) return asked;
    const read = switch (asked) {
        inline else => |_, tag| comptime readsOnly(@tagName(tag)) or
            (std.mem.eql(u8, @tagName(tag), "Git.SyncIssues") and !writesIssues(op)),
    };
    if (!read) return asked;
    return recordOf(app, op, call) orelse end(op, call);
}

/// Whether the step of the name `name` is a read that follows a call's commands: the status, the
/// diff shown, the comparison, the history, the reflog, the files of the area Files, the issues and
/// the commits related to one.
fn readsOnly(comptime name: []const u8) bool {
    const reads = [_][]const u8{
        "Git.Status",      "Git.Diff",  "Git.Log",    "Git.Compare",      "Git.Reflog", "Git.Files",
        "Git.FileContent", "Git.Blame", "Git.Issues", "Git.IssueCommits",
    };
    for (reads) |read| {
        if (std.mem.eql(u8, name, read)) return true;
    }
    return false;
}

/// What records what a call that stops did, where the status would have come first: the saved
/// state names a repository a clone, a new repository or one added made, once its git ended
/// with no error, which the list then holds and no window opens. Null where nothing is to be
/// recorded, or it was. A removal reads a status only where it removes another repository than
/// the window's, which it forgot among its commands; it forgets the window's own with no status
/// read (`noneOpened`). A switch
/// of repository or worktree records nothing here: it runs no command and knows what opens from
/// its status alone, so one stopped before the status showed nothing and wrote nothing, and the
/// saved state names what is shown (ADR 0138); one that read it asks `State.Open`, which is no
/// read, as it would have, and its window takes nothing of it. A repository GitDesk knows is
/// recorded already, with the worktree it keeps open.
fn recordOf(app: *const Window, comptime op: M.Operation, call: Rt.StepCall(op)) ?M.Next(op) {
    const kept = call.kept;
    // A status held waits for the saved state to name what it opens, which is no read.
    Always.at(.held_status_waits_for_the_save, kept.held == null);
    if (kept.failure != null) return null;
    if (comptime op == .@"Op.RemoveRepository") {
        // The status read is of the window's repository, which a removal of another reads: the
        // one removed was forgotten among the commands.
        Always.at(.removal_of_another_keeps_the_own_saved, kept.saved != null);
        return null;
    }
    if (comptime !@hasField(M.Next(op), "State.Open")) return null;
    const made: []const u8 = switch (op) {
        .@"Op.CloneRepository" => if (kept.taken != 0) call.request.path else return null,
        .@"Op.CreateRepository", .@"Op.AddLocalRepository" => kept.top orelse return null,
        else => return null,
    };
    // A call that records reads nothing after its status, nor after it recorded: it comes here
    // before either.
    Always.at(.recorded_before_the_status_is_read, !kept.status_read);
    if (folds.madeKnown(app, op, .{ .repository = made })) return null;
    kept.status_read = true;
    return .{ .@"State.Open" = .{ .repository = made } };
}

/// The error a call fails with after the status `after` was read: a conflict
/// if the command stopped at one, or at a patch that is not applied, and the operation can
/// (docs/adr/index.md#0177), or a stash restored
/// after a command that failed left conflicts (`restored`, ADR 0218).
fn conflictOr(comptime op: M.Operation, failure: OpError, after: t.Status, restored: bool) OpError {
    if (!canConflict(op) and !restored) return failure;
    if (failure.name != .@"Git.Failed") return failure;
    if (after.conflicts.len == 0 and !after.patchNotApplied) return failure;
    return .{ .name = .@"Git.MergeConflict", .cause = failure.cause };
}

// ---- the status that ends a call's commands ----

/// The status that ends a call of `op`, once its commands ended: of the
/// repository it acts on or makes current. Null for an operation without one,
/// and once it was read.
fn status(app: *const Window, comptime op: M.Operation, call: Rt.StepCall(op)) ?M.Next(op) {
    if (comptime !@hasField(M.Next(op), "Git.Status")) return null;
    const kept = call.kept;
    if (kept.status_read) return null;
    // A change of the layout of a diff reads nothing: its rows are made of the diff held.
    if (comptime op == .@"Op.SaveDiffSettings") if (call.action != .@"diffSettings.hideWhitespace.toggle") return null;
    // Nor does the graph shown or hidden: its rows are made of the commits held.
    if (comptime op == .@"Op.SaveHistoryOptions") if (call.action != .@"history.order.set") return null;
    // The working tree read in, and the repository of the list it is of (ADR 0244).
    const read: ?t.OpenRepository = switch (op) {
        .@"Op.OpenWindow", .@"Op.RemoveRepository", .@"Op.SwitchRepository" => if (kept.candidates.len != 0)
            kept.candidates[0]
        else
            null,
        .@"Op.CreateRepository", .@"Op.AddLocalRepository" => if (kept.top) |top| .{ .repository = top } else null,
        .@"Op.CloneRepository" => .{ .repository = call.request.path },
        .@"Op.SwitchWorktree", .@"Op.ArriveInWorktree" => call.request,
        else => if ((call.subject orelse return null).repository) |tree| listedOf(app, tree) else null,
    };
    const of = read orelse return null;
    const worktree = of.worktree orelse of.repository;
    // A path that came in empty was refused where it came in (check.zig).
    Always.at(.paths_opened_not_empty, worktree.len != 0 and of.repository.len != 0);
    // The status says which of the tags that wait for a push are gone (ADR 0253).
    const tags = uim.typed.clone(call.keep, app.shared.tagsWaiting(of.repository));
    // And which of the branches pinned are (ADR 0293).
    const pinned = uim.typed.clone(call.keep, app.shared.pinnedOf(of.repository));
    // The counts of the branches the window holds of this working tree are not counted again.
    const counted = uim.typed.clone(call.keep, app.countedBranches(call.keep, worktree));
    return .{ .@"Git.Status" = .{
        .worktree = worktree,
        .repository = of.repository,
        .tags = tags,
        .pinned = pinned,
        .counted = counted,
        .commits = app.commitsToRead(worktree),
        .order = app.shared.history_options.order,
    } };
}

/// The working tree `tree` with the repository of the list it is of: the current repository where
/// `tree` is the one open, else the repository a window has it open in, else `tree` itself.
fn listedOf(app: *const Window, tree: []const u8) t.OpenRepository {
    if (app.workTree()) |shown| if (eql(shown, tree)) {
        const current = app.current.get().?;
        return .{ .repository = current, .worktree = if (eql(current, tree)) null else tree };
    };
    for (app.shared.open_worktrees.get() orelse &.{}) |open| {
        if (eql(open.worktree, tree)) return .{ .repository = open.repository, .worktree = tree };
    }
    return .{ .repository = tree };
}

/// What the saved state names of the repository `repository`: that one with the worktree the model
/// knows it keeps open, where the list holds it; null where it doesn't.
fn savedOpen(
    app: *const Window,
    comptime op: M.Operation,
    call: Rt.StepCall(op),
    repository: []const u8,
) ?t.OpenRepository {
    if (!forms.contains(app.repositoryList(), repository)) return null;
    const worktree = app.openWorktreeOf(repository);
    return .{ .repository = keep(op, call, repository), .worktree = if (worktree) |w| keep(op, call, w) else null };
}

/// Adds to `candidates` the repository `repository` with the worktree it had open, if any, and then
/// with its own folder, which opens if that worktree is gone.
fn openOrOwn(
    app: *const Window,
    comptime op: M.Operation,
    call: Rt.StepCall(op),
    candidates: *std.ArrayList(t.OpenRepository),
    repository: []const u8,
) void {
    const path = keep(op, call, repository);
    if (app.openWorktreeOf(repository)) |worktree| {
        must(candidates.append(call.keep, .{ .repository = path, .worktree = keep(op, call, worktree) }));
    }
    must(candidates.append(call.keep, .{ .repository = path }));
}

/// The status that ends a call. An operation that makes a repository
/// current makes it so first, unless a command of it failed; one that reopens its window with it
/// hands it over to that window.
fn takeStatus(app: *Window, comptime op: M.Operation, call: Rt.StepCall(op), s: t.Status) void {
    // The candidate read is the first left.
    if (call.kept.failure == null) if (opening(op, call, s)) |open| {
        // Stopping, its window closes or the app quits: the list takes it, and no window opens it.
        if (comptime folds.handsOver(op)) {
            // What a clone, a create or an add made, its window takes once the call is done.
            if (comptime op != .@"Op.SwitchRepository") call.kept.opens = keep(op, call, open.repository);
            if (folds.madeKnown(app, op, open)) return if (!call.stopping) folds.openedAgain(app);
            return if (call.stopping) folds.listed(app, open, true) else folds.handOver(app, open, s);
        }
        // A window that opens one the list doesn't hold, as a removal that ran before its start
        // forgot it, saved it first: the list holds it again, as the saved state does.
        folds.opened(app, open, op != .@"Op.RemoveRepository");
    };
    // The branch the history shows, renamed, is shown by its new name (ADR 0215).
    if (op == .@"Op.RenameBranch" and call.kept.failure == null) if (app.shownLocal()) |shown| {
        const r = call.request;
        if (eql(shown, r.branch) and forms.contains(s.branches, r.name)) app.history.branch.set(app.gpa, r.name);
    };
    app.takeStatus(s);
}

// ---- what the operations are ----

/// Operations that act on the repository that is current when they are made:
/// without one, they fail at their first step.
fn actsOnCurrent(comptime op: M.Operation) bool {
    return switch (op) {
        .@"Op.LoadAppState",
        .@"Op.SaveWindows",
        .@"Op.CompleteWelcome",
        .@"Op.SaveSettings",
        .@"Op.CompareImages",
        .@"Op.ListPrograms",
        .@"Op.OpenExternal",
        .@"Op.OpenHelp",
        .@"Op.OpenLink",
        .@"Op.CopyToClipboard",
        .@"Op.OpenConflictExternally",
        .@"Op.OpenFromOutside",
        .@"Op.InstallCommandLineTool",
        => false,
        else => !core.isRepositoryOp(op),
    };
}

/// Operations that can stop at conflicts and say so with `Git.MergeConflict`: those whose errors
/// route it, but a switch, whose `Git.Switch` stops at no conflict of its own and conflicts only
/// where the changes it restores do (`conflictOr`'s `restored`).
fn canConflict(comptime op: M.Operation) bool {
    return routesError(op, .@"Git.MergeConflict") and !@hasField(M.Next(op), "Git.Switch");
}

/// Whether an error route of `op`'s own routes `err`.
fn routesError(comptime op: M.Operation, comptime err: M.Error) bool {
    for (M.machine.operations[@backingInt(op)].errors) |route| {
        if (route.@"error") |routed| if (routed == @backingInt(err)) return true;
    }
    return false;
}
