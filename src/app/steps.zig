//! The steps of each operation: the effect a call asks for first, the one
//! that follows each, and what the model takes from each
//! (docs/adr/index.md#0060).
//!
//! Most operations run their commands in order and end with `Git.Status`,
//! the status they leave behind. A command that fails does not end the call
//! at once: the status it left is read, and then the operation fails with the
//! command's error, as `Git.MergeConflict` where the status has conflicts, or a
//! patch that is not applied, and the operation can stop at them. What a step asks for is read from
//! `call.request`, which `prepare` made once, and from what the call found on
//! the way, which it keeps in `call.kept` (`Kept`), never from a model that
//! changed while it ran. The one step that reads the model is the diff that
//! is shown, which a refresh and an operation that can change it read again
//! after their status, as the selection asks for it then: a call that only
//! reads the repository runs beside one that changes it, and what it read may
//! be a state between two commands of that one
//! (docs/adr/index.md#0082).

const std = @import("std");
const assert = std.debug.assert;
const uim = @import("uim");
const gitdesk = @import("gitdesk_machine");
const core = @import("../app.zig");
const forms = @import("forms.zig");
const check = @import("check.zig");
const texts = @import("texts.zig");
const lines = @import("lines.zig");
const diffs = @import("diffs.zig");
const dialogs = @import("dialogs.zig");
/// The model of the window a call was made in, or of no window (`core.Window`).
const App = core.Window;
const M = core.M;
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
pub fn next(app: *App, comptime op: M.Operation, call: Rt.StepCall(op), last: ?M.Last(op)) M.Next(op) {
    const in_order = ordered(app, op, call, last);
    const asked = if (call.stopping) stopped(app, op, call, in_order) else in_order;
    if (comptime @hasField(M.Next(op), "Git.Diff")) if (asked == .@"Git.Diff") {
        app.diff_reads += 1;
        call.kept.diff_read = app.diff_reads;
        // A diff asked for now is newer than the one shown.
        assert(app.selection.diff_read < call.kept.diff_read);
    };
    // The status after a command couldn't be read: the model says so (ADR 0137). A call that
    // failed for that alone, with a dialog to say so, says it in that dialog.
    if (comptime @TypeOf(call.kept.*) == Kept) if (asked == .fail) if (call.kept.status_unread) |cause| {
        const said = call.mode != .concurrent and call.kept.failure == null;
        if (!app.dropped(op, call.subject)) app.statusNotRead(cause, said);
    };
    if (comptime @TypeOf(call.kept.*) == Kept) inOrder(op, call.kept, asked);
    return asked;
}

/// What holds of a call after each of its steps, `asked` being the next:
/// - while the saved state is made to name what the call opens, the status read for it is held and
///   not taken, no command failed, and the step asked for is that save or the call's failure;
/// - a stash is restored only where the call's own push made one and a command after it failed;
/// - a call that is done had no command fail, and holds no status the model didn't take;
/// - once the status that ends its commands is read, a call asks for no command: for the reads
///   after the status, for what records what it did, or for its end.
fn inOrder(comptime op: M.Operation, kept: *const Kept, asked: M.Next(op)) void {
    if (kept.held != null) assert(!kept.status_read and kept.failure == null);
    if (kept.restoring) assert(kept.stashed and kept.failure != null);
    switch (asked) {
        .done => assert(kept.failure == null and kept.held == null),
        .fail => {},
        inline else => |_, tag| {
            if (kept.held != null) assert(comptime saves(@tagName(tag)));
            if (kept.status_read) assert(comptime saves(@tagName(tag)) or
                (readsOnly(@tagName(tag)) and !std.mem.eql(u8, @tagName(tag), "Git.Status")));
        },
    }
}

/// Whether the step of the name `name` makes the saved state name or forget a repository.
fn saves(comptime name: []const u8) bool {
    return std.mem.eql(u8, name, "State.Open") or std.mem.eql(u8, name, "State.Forget");
}

fn ordered(app: *App, comptime op: M.Operation, call: Rt.StepCall(op), last: ?M.Last(op)) M.Next(op) {
    const ended = last orelse {
        // A call starts with nothing kept and no step asked for.
        assert(call.step == null);
        if (comptime @TypeOf(call.kept.*) == Kept) {
            const kept: *const Kept = call.kept;
            assert(kept.taken == 0 and !kept.status_read and kept.failure == null and kept.held == null);
            assert(kept.candidates.len == 0 and !kept.restoring and !kept.stashed);
        }
        started(app, op, call);
        if (refusal(app, op, call)) |why| return .{ .fail = .{ .name = .@"Git.Failed", .cause = why } };
        // The history of the checked-out branch is HEAD's, which the status carries (ADR 0215).
        if (op == .@"Op.ShowBranch" and !app.showsOther()) return .done;
        // The window of no repository reads nothing, nor one handed what a call read for it.
        if (comptime op == .@"Op.OpenWindow") if (call.kept.candidates.len == 0) return .done;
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
            assert(std.mem.eql(u8, @tagName(call.step.?), @tagName(tag)));
            switch (outcome) {
                .result => |result| {
                    if (check.problem(result)) |why| return .{ .fail = .{ .name = .@"Result.Invalid", .cause = why } };
                    return succeeded(app, op, call, effect, result);
                },
                .failure => |err| {
                    // A read of the programs that fails opens the settings all the same, which
                    // then know of no program found (ADR 0207).
                    if (op == .@"Op.ListPrograms" and err.name != .Cancelled) {
                        app.shared.programs.clear();
                        return .done;
                    }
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
fn started(app: *App, comptime op: M.Operation, call: Rt.StepCall(op)) void {
    // A call made from a confirmation whose box "Do not show this message again" is ticked turns
    // its prompt off first
    // (docs/adr/index.md#0119).
    if (comptime @hasField(M.Next(op), "State.PromptOff")) if (app.dont_show_again and call.stack.len != 0) {
        call.kept.prompt_off = dialogs.promptOf(call.stack[call.stack.len - 1]);
    };
    switch (op) {
        .@"Op.LoadDiff" => {
            selectDiff(app, call);
            app.selection.asked.set(app.gpa, call.request);
        },
        .@"Op.LoadCompare" => app.history.compare_asked.setMaybe(app.gpa, call.request.branch),
        // The branch is selected when the call starts, before its page arrives (ADR 0215).
        .@"Op.ShowBranch" => app.showBranch(core.BranchOf.shownBy(call.action)),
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
            assert(eql(app.opened_for.get().?, repository));
            if (takeHanded(app, repository)) return;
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
        else => {},
    }
}

/// The tags the call `call` pushes, or changes the list of, as it starts: those of the repository
/// of its subject that wait for a push, and those that wait once it is done. A tag made waits; one
/// deleted waits no more; a push that succeeds takes them all, whichever remote it goes to, as
/// `clearTagsToPush` of GitHub Desktop forgets them
/// (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md).
fn tagsOfCall(app: *const App, comptime op: M.Operation, call: Rt.StepCall(op)) void {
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

/// The step that saves the tags that wait once the call's command is done: null where it changes
/// none of them.
fn tagsSaved(comptime op: M.Operation, kept: *const Kept) ?M.Next(op) {
    const after = kept.tags_after orelse return null;
    return .{ .@"State.TagsToPush" = .{ .repository = kept.tags_of.?, .tags = after } };
}

/// What holds of the working trees a call that opens `repository` reads, in their order: the
/// worktree the repository had open, if it had one, and then its own folder, which opens where
/// that worktree is gone.
fn ownFolderLast(candidates: []const t.OpenRepository, repository: []const u8) void {
    assert(candidates.len == 1 or candidates.len == 2);
    for (candidates, 0..) |candidate, i| {
        assert(eql(candidate.repository, repository));
        assert((candidate.worktree == null) == (i == candidates.len - 1));
    }
}

/// The repositories a removal reads. The current one removed, the one the request names opens in
/// its place, with the worktree it has open, else the next of the others that opens; the saved
/// state forgets the one removed once it is known which opens. Another one removed leaves the
/// current one, which the saved state names at once
/// (docs/adr/index.md#0138).
fn removing(app: *const App, call: Rt.StepCall(.@"Op.RemoveRepository")) void {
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
fn refusal(app: *const App, comptime op: M.Operation, call: Rt.StepCall(op)) ?[]const u8 {
    if (app.dropped(op, call.subject)) return null;
    const r = call.request;
    return switch (op) {
        // docs/adr/index.md#0107
        .@"Op.Commit", .@"Op.AmendCommit" => if (app.st().conflicts.len != 0)
            "a file is conflicted: resolve it before committing"
        else
            null,
        // docs/adr/index.md#0108
        // Those that stash first are checked before the stash and before the rewrite; the pop after
        // the rewrite is not one (docs/adr/index.md#0210).
        .@"Op.ReorderCommits", .@"Op.SquashCommits", .@"Op.StashAndReorder", .@"Op.StashAndSquash" => {
            const reorder = op == .@"Op.ReorderCommits" or op == .@"Op.StashAndReorder";
            const stashes = op == .@"Op.StashAndReorder" or op == .@"Op.StashAndSquash";
            if (stashes and call.kept.taken > 1) return null;
            const named: ?[]const u8 = if (reorder) r.before else r.onto;
            if (!writesMergeAgain(app, r.shas, named)) return null;
            return "a merge is among the commits this would write again, and a rebase leaves merges out";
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
fn writesMergeAgain(app: *const App, shas: []const []const u8, also: ?[]const u8) bool {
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
fn selectDiff(app: *App, call: Rt.StepCall(.@"Op.LoadDiff")) void {
    const selection = &app.selection;
    const of: core.FileOf, const path = switch (call.action) {
        .@"commit.select" => |picked| {
            app.clearFileSelection();
            // `prepare` refused a selection of no commits (check.zig).
            assert(picked.shas.len != 0);
            selection.commits.set(app.gpa, picked.shas);
            // Their files come with their diff.
            selection.commit_files.clear();
            return;
        },
        .@"diff.expandWholeFile", .@"diff.collapseExpanded", .@"diff.expand" => return,
        .@"commitFile.select" => |file| .{ .commit, file.path },
        .@"stashFile.select" => |file| .{ .stash, file.path },
        .@"changes.file.select" => |file| .{ .working, file.path },
    };
    app.clearFileSelection();
    // `prepare` refused a file without a path (check.zig).
    assert(path.len != 0);
    selection.file.set(app.gpa, path);
    selection.file_of = of;
}

/// The first step: the first command, or the status, or nothing at all.
fn first(app: *const App, comptime op: M.Operation, call: Rt.StepCall(op)) M.Next(op) {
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
    return .{ .fail = .{ .name = .@"Git.Failed", .cause = "no repository is open" } };
}

/// A step ended with `result`: the model takes it, and the call goes on.
fn succeeded(
    app: *App,
    comptime op: M.Operation,
    call: Rt.StepCall(op),
    comptime effect: M.Effect,
    result: M.ResultOf(effect),
) M.Next(op) {
    const kept = call.kept;
    const dropped = app.dropped(op, call.subject);
    // The saved state forgot the repository removed: so does the model (ADR 0138).
    if (comptime op == .@"Op.RemoveRepository" and effect == .@"State.Forget") {
        forgotten(app, call);
        if (kept.held) |held| return taken(app, op, call, held);
        if (kept.status_read) return end(op, call);
        // Another than the window's was forgotten, among the commands: the window's own is
        // forgotten with the status of what opens held, or as the last the call does.
        assert(kept.saved != null);
    }
    // The saved state names what the call opens: the model takes the status held for it (ADR 0138).
    if (kept.held) |held| {
        // The step that ended is the one that saved it.
        assert(comptime saves(@tagName(effect)));
        return taken(app, op, call, held);
    }
    // git asked, and waits: the call asks the person with the dialog of the question. One that
    // can't ask gives git up, and fails as git does where nothing answers (ADR 0252).
    if (comptime M.ResultOf(effect) == t.RemoteEnd) if (result.prompt) |prompt| {
        if (comptime M.asks(op)) if (canAsk(op, call)) return .{ .ask = questionOf(op, call, prompt) };
        const said = texts.askedOf(call.keep, prompt, app.shared.home.get());
        const cause = texts.lastingFailure(call.keep, .@"Remote.Failed", lastingOf(app, op, call), said);
        kept.failure = .{ .name = .@"Remote.Failed", .cause = cause };
        return .@"Git.GiveUp";
    };
    // A pull fetched, and merged nothing, as changes are in the way of its merge: the status is
    // read, and the call fails. A pull of its own asks to stash them (`Pull.ChangesInTheWay`), and
    // the model keeps what is in the way for the question; one that stashed first restores the
    // stash, as after any command that did nothing (`restoresAfter`), and says why in git's way.
    if (comptime M.ResultOf(effect) == t.RemoteEnd) if (result.inTheWay.len != 0) {
        const asks = op == .@"Op.Pull" and !dropped;
        if (asks) app.pull_in_the_way.set(app.gpa, result.inTheWay);
        kept.failure = .{
            .name = if (asks) .@"Pull.ChangesInTheWay" else .@"Git.Failed",
            .cause = texts.inTheWay(call.keep, result.inTheWay),
        };
        return status(app, op, call) orelse end(op, call);
    };
    // A call that stops recorded what it made with no status read (`recordOf`): the list of every
    // window takes it, and no window opens it, the one of the call closing or the app quitting.
    if (comptime effect == .@"State.Open") if (call.stopping) listed(app, call.step.?.@"State.Open", true);
    // A git older than the oldest GitDesk runs with ends the start (ADR 0162).
    if (comptime effect == .@"Git.Version") if (tooOld(op, call, result)) |err| return .{ .fail = err };
    if (effect == .@"Git.Status") {
        // The status read is of the first of the working trees left that may open.
        if (comptime looksAmongCandidates(op)) {
            const candidate = kept.candidates[0];
            const read = call.step.?.@"Git.Status";
            assert(eql(read.worktree, candidate.worktree orelse candidate.repository));
            assert(eql(read.repository, candidate.repository));
        }
        // What a call opens, the saved state names first, unless it does already.
        if (comptime core.isRepositoryOp(op)) if (kept.failure == null) {
            if (opening(op, call, result)) |open| if (!names(kept.saved, open) and !madeKnown(app, op, open)) {
                kept.held = uim.typed.clone(call.keep, result);
                return saveOf(op, call, uim.typed.clone(call.keep, open));
            };
        };
        return taken(app, op, call, result);
    }
    // Whether the push made a stash is the call's, whatever repository is shown (ADR 0218).
    if (comptime effect == .@"Git.StashPush") kept.stashed = result.stashed;
    // A prompt turned off, and the tags that wait for a push, are the app's, whatever repository is
    // shown.
    const apps = effect == .@"State.PromptOff" or effect == .@"State.TagsToPush";
    if (!dropped or apps) fold(app, op, call, effect, result);
    if (op == .@"Op.LoadAppState" and effect == .@"Git.Identity") return status(app, op, call) orelse .done;
    // A command given up did not end: a stash pushed before it is restored as after one that failed
    // (`restoresAfter`).
    if (effect != .@"Git.GiveUp") kept.taken += 1;
    if (kept.status_read) return readAfter(app, op, call, effect);
    // The index was set back after a command failed: the status follows.
    if (kept.failure != null) return status(app, op, call) orelse end(op, call);
    const next_command = command(op, call, kept.taken) orelse return status(app, op, call) orelse noneOpened(op, call);
    // What the model learned since the call started, from a call that reads beside it, can make git
    // refuse the next command: the call fails as if it had, once the status is read.
    if (refusal(app, op, call)) |why| {
        kept.failure = .{ .name = .@"Git.Failed", .cause = why };
        if (kept.taken > 1) if (indexSetBack(op, call)) |reset| return reset;
        return status(app, op, call) orelse .{ .fail = kept.failure.? };
    }
    return next_command;
}

// ---- git's questions (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md) ----

/// Whether a call of `op` can ask the person now (ADR 0251): one of an operation that asks, made
/// by the person in a window that showed a view, that doesn't stop. A task's call, a concurrent
/// one and one of no window ask nothing, and git gets no helper for them (`FetchRequest.mayAsk`).
fn canAsk(comptime op: M.Operation, call: Rt.StepCall(op)) bool {
    if (comptime !M.asks(op)) return false;
    return call.task == null and call.mode != .concurrent and call.window != null and !call.stopping and
        call.stack.len != 0;
}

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
fn questionEnded(app: *const App, comptime op: M.Operation, call: Rt.StepCall(op), how: M.Asked(op)) M.Next(op) {
    // It asked after a command that asked, and took no step since.
    assert(call.step == null);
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
fn answerIn(app: *const App, comptime op: M.Operation, call: Rt.StepCall(op), comptime view: M.View) t.Answer {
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
fn taken(app: *App, comptime op: M.Operation, call: Rt.StepCall(op), result: t.Status) M.Next(op) {
    const kept = call.kept;
    // The status that ends a call's commands is taken once.
    assert(!kept.status_read);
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

/// The operations that stash the changes before a command, and restore them where it did nothing.
pub fn restoresStash(comptime op: M.Operation) bool {
    return switch (op) {
        .@"Op.StashAndCheckout",
        .@"Op.StashAndRebase",
        .@"Op.StashAndReorder",
        .@"Op.StashAndSquash",
        .@"Op.StashAndPull",
        => true,
        else => false,
    };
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
        .@"Op.SwitchWorktree" => call.request,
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

/// The repository a removal names is forgotten in the model, as the saved state forgot it: none is
/// current until one opens, if it was the current one, unless the removal stops.
fn forgotten(app: *App, call: Rt.StepCall(.@"Op.RemoveRepository")) void {
    const removed = call.request.repository;
    const was_current = if (app.current.get()) |current| eql(current, removed) else false;
    repositoryRemoved(app, removed);
    // A removal that stops leaves its window as it is, which closes or quits with the app: the
    // list every window shares forgets it, as the saved state did
    // (docs/adr/0237-a-call-of-a-window-that-closes-hears-how-its-effect-ended.md).
    if (call.stopping) return;
    if (was_current) app.setCurrent(null, null);
    // The repository the window can't find, removed: the window shows none.
    if (app.opened_for.get()) |of_window| if (eql(of_window, removed)) {
        app.missing = false;
    };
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
    if (comptime op != .@"Op.Commit" and op != .@"Op.AmendCommit") return null;
    if (call.request.keepIndex) return null;
    return .{ .@"Git.ResetIndex" = .{} };
}

/// The end of a call whose status was read: it fails with the error of a
/// command that failed, if one did.
fn end(comptime op: M.Operation, call: Rt.StepCall(op)) M.Next(op) {
    return if (call.kept.failure) |failure| .{ .fail = failure } else .done;
}

/// The read that follows `after`, the status that ends a call's commands or a read after it: the
/// diff that is shown, then the comparison asked for, then the first page of the branch the history
/// shows; the end of the call once none is wanted, or once the call is made for a working tree that
/// is not open any more.
fn readAfter(app: *const App, comptime op: M.Operation, call: Rt.StepCall(op), comptime after: M.Effect) M.Next(op) {
    if (app.dropped(op, call.subject)) return end(op, call);
    if (comptime after == .@"Git.Status" and readsAgain(op)) if (shownAgain(op, call, app)) |diff| {
        return .{ .@"Git.Diff" = diff };
    };
    if (comptime after == .@"Git.Status" or after == .@"Git.Diff") if (comparedAgain(op, call, app)) |next_read| {
        return next_read;
    };
    if (comptime after != .@"Git.Log") if (branchAgain(op, call, app)) |next_read| return next_read;
    return end(op, call);
}

/// The first page of the branch the history shows, read again after the status of a call that can
/// have moved it or switched away from it, whether its command failed or not: the operations that
/// list `Git.Log` among their effects
/// (docs/adr/index.md#0215).
/// Null for another operation, and where the history shows no branch that is not checked out.
fn branchAgain(comptime op: M.Operation, call: Rt.StepCall(op), app: *const App) ?M.Next(op) {
    if (comptime !readsBranchAgain(op)) return null;
    if (!app.showsOther()) return null;
    return .{ .@"Git.Log" = .{ .from = app.shownRef(call.keep).?, .offset = 0, .limit = t.page_size } };
}

/// Whether a call of `op` reads the first page of the branch the history shows again after its
/// status. Loading a page reads its own.
fn readsBranchAgain(comptime op: M.Operation) bool {
    return op != .@"Op.LoadHistory" and op != .@"Op.ShowBranch" and @hasField(M.Next(op), "Git.Log");
}

/// The comparison asked for, read again after the status of a call that can have changed the
/// commits of either branch, whether its command failed or not: the operations that list
/// `Git.Compare` among their effects
/// (docs/adr/index.md#0149).
/// Null for another operation, and while no comparison is asked for.
fn comparedAgain(comptime op: M.Operation, call: Rt.StepCall(op), app: *const App) ?M.Next(op) {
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
fn shownAgain(comptime op: M.Operation, call: Rt.StepCall(op), app: *const App) ?t.DiffRequest {
    const selection = &app.selection;
    const asked = selection.asked.get() orelse return null;
    const path = asked.of().path() orelse return null;
    const whitespace_toggled = comptime op == .@"Op.SaveDiffSettings";
    if (whitespace_toggled and call.action != .@"diffSettings.hideWhitespace.toggle") return null;
    switch (selection.file_of) {
        .working => if (!app.isChanged(path)) return null,
        .stash => if (!app.st().stash) return null,
        .commit => if (!whitespace_toggled) return null,
    }
    return app.diffRequest(uim.typed.clone(call.keep, asked.extent));
}

/// The name of the editor or the terminal the request of an open names, as the settings keep it or
/// the shell listed it; null for a request that names none, or one of an id the model doesn't know
/// (docs/adr/index.md#0207).
fn programName(app: *const App, request: M.Request) ?[]const u8 {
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
    const programs: t.Programs = app.shared.programs.get() orelse .{};
    const program = forms.programOf(programs, app.shared.settings, kind, id) orelse return null;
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
    app: *App,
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
            (effect == .@"Git.Log" and readsBranchAgain(op));
        if (after_commands) return readAfter(app, op, call, effect);
        return .{ .fail = err };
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

/// What a failure whose cause lasts is about, as the call knows it (ADR 0165): the working tree the
/// step ran in; the command that talks to a remote, with the branch a push or a deletion on the
/// remote is of; and the remote it talked to, the URL a clone names, or the remote of the branch
/// the model shows where a fetch, a pull or a push is of that branch.
fn lastingOf(app: *const App, comptime op: M.Operation, call: Rt.StepCall(op)) texts.Lasting {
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
            .remote = shownRemote(app, op, call, of.branch),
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
        else => .{ .repository = of_subject },
    };
}

/// The remote of `branch`, as the model's status names it, where the call is made for the working
/// tree shown and `branch` is its current branch.
fn shownRemote(
    app: *const App,
    comptime op: M.Operation,
    call: Rt.StepCall(op),
    branch: []const u8,
) ?texts.Lasting.Remote {
    if (app.dropped(op, call.subject)) return null;
    const s = app.st();
    if (!s.remote or !eql(s.branch, branch)) return null;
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
/// stop, the executor runs one that writes to its end, and kills one that talks to a remote.
fn stopped(app: *const App, comptime op: M.Operation, call: Rt.StepCall(op), asked: M.Next(op)) M.Next(op) {
    if (comptime @TypeOf(call.kept.*) != Kept) return asked;
    const read = switch (asked) {
        inline else => |_, tag| comptime readsOnly(@tagName(tag)),
    };
    if (!read) return asked;
    return recordOf(app, op, call) orelse end(op, call);
}

/// Whether the step of the name `name` is a read that follows a call's commands: the status, the
/// diff shown, the comparison and the history.
fn readsOnly(comptime name: []const u8) bool {
    for ([_][]const u8{ "Git.Status", "Git.Diff", "Git.Log", "Git.Compare" }) |read| {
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
fn recordOf(app: *const App, comptime op: M.Operation, call: Rt.StepCall(op)) ?M.Next(op) {
    const kept = call.kept;
    // A status held waits for the saved state to name what it opens, which is no read.
    assert(kept.held == null);
    if (kept.status_read or kept.failure != null) return null;
    if (comptime op == .@"Op.RemoveRepository") {
        // The status read is of the window's repository, which a removal of another reads: the
        // one removed was forgotten among the commands.
        assert(kept.saved != null);
        return null;
    }
    if (comptime !@hasField(M.Next(op), "State.Open")) return null;
    const made: []const u8 = switch (op) {
        .@"Op.CloneRepository" => if (kept.taken != 0) call.request.path else return null,
        .@"Op.CreateRepository", .@"Op.AddLocalRepository" => kept.top orelse return null,
        else => return null,
    };
    if (madeKnown(app, op, .{ .repository = made })) return null;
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

// ---- what each operation asks for ----

/// The `i`-th command of a call of `op`, beside the status that ends it;
/// null once there are no more.
fn command(comptime op: M.Operation, call: Rt.StepCall(op), i: u32) ?M.Next(op) {
    const N = M.Next(op);
    const r = call.request;
    const kept = call.kept;
    // git may ask the person only where the call can (ADR 0252).
    const may_ask = canAsk(op, call);
    // The prompt the call turns off first, if its confirmation said so (ADR 0119).
    const off: ?N = if (comptime @hasField(N, "State.PromptOff"))
        (if (kept.prompt_off) |prompt| .{ .@"State.PromptOff" = .{ .prompt = prompt } } else null)
    else
        null;
    // What `prepare` hands (requests.zig): a commit that keeps the index of an operation that waits
    // picks no lines, and a discard of lines has lines to take back.
    if (comptime op == .@"Op.Commit" or op == .@"Op.AmendCommit") assert(!r.keepIndex or r.lines.len == 0);
    if (comptime op == .@"Op.DiscardChanges") switch (r) {
        .lines => |file| assert(file.hunks.len != 0),
        .all, .file => {},
    };
    const steps: []const ?N = switch (op) {
        // git's version first: an older git than GitDesk runs with ends the start (ADR 0162).
        .@"Op.LoadAppState" => &.{ .@"Git.Version", .@"State.Read", .@"Git.Identity" },
        // The status of what the window opens is read first (`status`), and saved once it was.
        .@"Op.OpenWindow" => &.{},
        .@"Op.SaveWindows" => &.{.{ .@"State.Windows" = r }},
        .@"Op.CompleteWelcome" => &.{
            if (r.name.len != 0) .{ .@"Git.SetGlobalConfig" = .{ .key = .userName, .value = r.name } } else null,
            if (r.email.len != 0) .{ .@"Git.SetGlobalConfig" = .{ .key = .userEmail, .value = r.email } } else null,
            .@"State.Welcomed",
        },
        // What waits of git's global config, then the settings, where any waits (ADR 0260).
        .@"Op.SaveSettings" => &.{
            if (r.name) |name| .{ .@"Git.SetGlobalConfig" = .{ .key = .userName, .value = name } } else null,
            if (r.email) |email| .{ .@"Git.SetGlobalConfig" = .{ .key = .userEmail, .value = email } } else null,
            if (r.defaultBranch) |branch|
                .{ .@"Git.SetGlobalConfig" = .{ .key = .initDefaultBranch, .value = branch } }
            else
                null,
            if (r.settings) |settings| .{ .@"State.Settings" = settings } else null,
        },
        .@"Op.ListPrograms" => &.{.@"External.Programs"},
        .@"Op.OpenExternal", .@"Op.OpenConflictExternally", .@"Op.OpenHelp" => &.{.{ .@"External.Open" = r }},
        .@"Op.CopyToClipboard" => &.{.{ .@"Clipboard.Copy" = r }},

        // ---- repositories ----
        // git init, then a README, a .gitignore and a license if the form asks for them, and a first
        // commit of those (docs/adr/index.md#0120).
        .@"Op.CreateRepository" => &.{
            .{ .@"Git.Init" = .{ .path = r.path } },
            if (r.readme) .{ .@"File.Write" = .{ .path = "README.md", .text = readme(op, call, r) } } else null,
            if (r.gitIgnore) |ignored| .{ .@"File.Write" = .{ .path = ".gitignore", .text = ignored } } else null,
            if (r.license) |license| .{ .@"File.Write" = .{ .path = "LICENSE", .text = license } } else null,
            if (firstFiles(op, call, r)) |paths| .{ .@"Git.Add" = .{ .paths = paths } } else null,
            if (firstFiles(op, call, r) != null) .{ .@"Git.Commit" = .{
                .summary = "Initial commit",
                .description = "",
                .amend = false,
                .allowEmpty = false,
                .options = &.{},
            } } else null,
        },
        // The folder may be inside the working tree: git says where its top is.
        .@"Op.AddLocalRepository" => &.{.{ .@"Git.TopLevel" = .{ .path = r.path } }},
        .@"Op.CloneRepository" => &.{.{ .@"Git.Clone" = .{ .source = r.source, .path = r.path, .mayAsk = may_ask } }},
        // The status of what opens is read first, and the saved state names it once it was (ADR 0138).
        .@"Op.SwitchRepository", .@"Op.SwitchWorktree" => &.{},
        // The folder goes to the trash first: one that stays keeps the repository in the list
        // (docs/adr/index.md#0122).
        .@"Op.RemoveRepository" => &.{
            off,
            if (r.moveToTrash) .{ .@"Folder.Trash" = .{ .path = r.repository } } else null,
            // Another than the window's is forgotten at once, and the window's status read after;
            // the window's own once its folder is in the trash, and the window shows none.
            if (kept.saved != null) .{ .@"State.Forget" = .{ .repository = r.repository } } else null,
        },
        .@"Op.SetRepositoryAlias" => &.{.{ .@"State.Rename" = .{ .repository = r.repository, .alias = r.alias } }},
        // Saved with no alias, the repository is named by the last part of its path (ADR 0172).
        .@"Op.RemoveAlias" => &.{.{ .@"State.Rename" = .{ .repository = r.repository } }},
        .@"Op.SaveDiffSettings" => &.{.{ .@"State.ShowDiffs" = r }},
        .@"Op.LoadRepositorySettings" => &.{.@"Git.RepositorySettings"},
        // What changed, then the branch published to the remote just set
        // (docs/adr/index.md#0121).
        .@"Op.SaveRepositorySettings" => &.{
            if (r.removeRemote) .@"Git.RemoveRemote" else null,
            if (r.remoteUrl) |url| .{ .@"Git.SetRemote" = .{ .remoteUrl = url } } else null,
            if (r.ignored) |ignored| .{ .@"File.Write" = .{ .path = ".gitignore", .text = ignored } } else null,
            if (r.localConfig) |config| .{ .@"Git.SetLocalConfig" = config } else null,
            if (r.publish) |branch| .{ .@"Git.Push" = .{
                .branch = branch,
                .kind = .publish,
                .tags = kept.tags_waiting,
                .mayAsk = may_ask,
            } } else null,
            tagsSaved(op, kept),
        },
        .@"Op.AddWorktree" => &.{.{ .@"Git.WorktreeAdd" = r }},
        .@"Op.RemoveWorktree" => &.{ off, .{ .@"Git.WorktreeRemove" = r } },

        // ---- the remote ----
        .@"Op.Fetch" => &.{.{ .@"Git.Fetch" = .{ .branch = r.branch, .mayAsk = may_ask } }},
        .@"Op.Pull" => &.{.{ .@"Git.Pull" = .{ .branch = r.branch, .mayAsk = may_ask } }},
        // The changes are stashed, the branch pulled, and the changes restored, as before a rewrite:
        // a pull that fails, or stops at a conflict, ends the commands, and the stash stays
        // (docs/adr/index.md#0210); restored only where the push made a stash (ADR 0218).
        .@"Op.StashAndPull" => &.{
            .@"Git.StashPush",
            .{ .@"Git.Pull" = .{ .branch = r.branch, .mayAsk = may_ask } },
            popped(op, kept),
        },
        // A push names the tags that wait for it, and the saved state forgets them once it is done
        // (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md).
        .@"Op.Push" => &.{ pushOf(op, call, .plain, may_ask), tagsSaved(op, kept) },
        .@"Op.ForcePush" => &.{ off, pushOf(op, call, .force, may_ask), tagsSaved(op, kept) },
        .@"Op.PublishBranch" => &.{ pushOf(op, call, .publish, may_ask), tagsSaved(op, kept) },

        // ---- branches and conflicts ----
        .@"Op.CreateBranch" => &.{.{ .@"Git.Branch" = r }},
        .@"Op.CheckoutBranch" => &.{.{ .@"Git.Switch" = r }},
        .@"Op.StashAndCheckout" => &.{ .@"Git.StashPush", .{ .@"Git.Switch" = r } },
        .@"Op.RenameBranch" => &.{.{ .@"Git.BranchRename" = r }},
        .@"Op.DeleteBranch" => &.{.{ .@"Git.BranchDelete" = .{
            .branch = r.branch,
            .deleteRemote = r.deleteRemote,
            .mayAsk = may_ask and r.deleteRemote,
        } }},
        .@"Op.Merge" => &.{.{ .@"Git.Merge" = r }},
        .@"Op.Rebase" => &.{.{ .@"Git.Rebase" = r }},
        .@"Op.CherryPick" => &.{.{ .@"Git.CherryPick" = r }},
        .@"Op.ResolveConflictedFile" => &.{.{ .@"Git.ResolveFile" = r }},
        .@"Op.ContinueOperation" => &.{.@"Git.Continue"},
        .@"Op.SkipPatch" => &.{.@"Git.Skip"},
        .@"Op.AbortOperation" => &.{.@"Git.Abort"},

        // ---- the working tree and commits ----
        .@"Op.LoadDiff" => &.{.{ .@"Git.Diff" = r }},
        .@"Op.RefreshStatus" => &.{},
        .@"Op.LoadCompare" => &.{.{ .@"Git.Compare" = .{ .branch = r.branch.? } }},
        .@"Op.LoadHistory", .@"Op.ShowBranch" => &.{.{ .@"Git.Log" = r }},
        // The index is set back to the last commit, the files are added to it, and the lines of
        // those included in part; while the status names an operation, the index holds its result
        // and is kept.
        .@"Op.Commit", .@"Op.AmendCommit" => &.{
            off,
            if (!r.keepIndex) .{ .@"Git.ResetIndex" = .{} } else null,
            if (r.paths.len != 0) .{ .@"Git.Add" = .{ .paths = r.paths } } else null,
            if (r.lines.len != 0) .{ .@"Git.Apply" = .{ .files = r.lines, .action = .stage } } else null,
            .{ .@"Git.Commit" = .{
                .summary = r.summary,
                .description = r.description,
                .amend = op == .@"Op.AmendCommit",
                .allowEmpty = r.allowEmpty,
                .options = r.options,
            } },
        },
        // All changes, or those of one file: it leaves the index as the last commit has it, and
        // the working tree follows, from the last commit or by deleting a file it doesn't have.
        // Lines of a file are taken back out of the working tree, and the index stays.
        .@"Op.DiscardChanges" => switch (r) {
            .all => &.{ off, .@"Git.ResetHard", .{ .@"Git.Clean" = .{} } },
            .file => |file| &.{
                off,
                .{ .@"Git.ResetIndex" = .{ .path = file.path } },
                if (file.committed)
                    .{ .@"Git.RestoreFile" = .{ .path = file.path } }
                else
                    .{ .@"Git.Clean" = .{ .path = file.path } },
            },
            .lines => |file| &.{ off, .{ .@"Git.Apply" = .{
                .files = must(call.keep.dupe(t.FilePatch, &.{file})),
                .action = .discard,
            } } },
        },
        .@"Op.IgnorePath" => &.{.{ .@"File.AppendLine" = .{ .path = ".gitignore", .line = r.pattern } }},
        .@"Op.UndoCommit" => &.{ off, .@"Git.ResetSoft" },
        .@"Op.StashAll" => &.{.@"Git.StashPush"},
        .@"Op.RestoreStash" => &.{.@"Git.StashPop"},
        .@"Op.DiscardStash" => &.{ off, .@"Git.StashDrop" },
        .@"Op.ResetToCommit" => &.{.{ .@"Git.ResetMixed" = r }},
        .@"Op.CheckoutCommit" => &.{ off, .{ .@"Git.CheckoutDetached" = r } },
        .@"Op.RevertCommit" => &.{.{ .@"Git.Revert" = r }},
        .@"Op.ReorderCommits" => &.{.{ .@"Git.Reorder" = r }},
        .@"Op.SquashCommits" => &.{.{ .@"Git.Squash" = r }},
        // The changes are stashed, the branch written again, and the changes restored: a rewrite
        // that fails, or stops at a conflict, ends the commands, and the stash stays
        // (docs/adr/index.md#0210); restored only where
        // the push made a stash (ADR 0218).
        .@"Op.StashAndRebase" => &.{ .@"Git.StashPush", .{ .@"Git.Rebase" = r }, popped(op, kept) },
        .@"Op.StashAndReorder" => &.{ .@"Git.StashPush", .{ .@"Git.Reorder" = r }, popped(op, kept) },
        .@"Op.StashAndSquash" => &.{ .@"Git.StashPush", .{ .@"Git.Squash" = r }, popped(op, kept) },
        .@"Op.CreateTag" => &.{ .{ .@"Git.Tag" = r }, tagsSaved(op, kept) },
        .@"Op.DeleteTag" => &.{ .{ .@"Git.TagDelete" = r }, tagsSaved(op, kept) },
        // The app core does these itself.
        .@"Op.SelectDiffText",
        .@"Op.UpdatePartialSelection",
        .@"Op.FilterChanges",
        .@"Op.SetCommitOption",
        .@"Op.SetMergeStrategy",
        .@"Op.ShowCompareTab",
        .@"Op.BeginAmend",
        .@"Op.StopAmend",
        .@"Op.BeginReorder",
        .@"Op.MoveReorderPlace",
        .@"Op.StopReorder",
        .@"Op.ShowHistory",
        .@"Op.ToggleDontShowAgain",
        .@"Op.CarryPath",
        .@"Op.ApplySetting",
        .@"Op.ShowSettingsPane",
        => &.{},
    };
    var at: u32 = 0;
    for (steps) |maybe| if (maybe) |s| {
        if (at == i) return s;
        at += 1;
    };
    // A call asks for its commands in their order, each once: it is past the last, and no further.
    assert(i == at);
    return null;
}

/// The push of the branch of a call of `op`, with the tags that wait for it.
fn pushOf(comptime op: M.Operation, call: Rt.StepCall(op), kind: t.PushKind, may_ask: bool) M.Next(op) {
    return .{ .@"Git.Push" = .{
        .branch = call.request.branch,
        .kind = kind,
        .tags = call.kept.tags_waiting,
        .mayAsk = may_ask,
    } };
}

/// The pop that restores what the call's own push stashed: null where it stashed nothing.
fn popped(comptime op: M.Operation, kept: *const Kept) ?M.Next(op) {
    return if (kept.stashed) .@"Git.StashPop" else null;
}

/// The status that ends a call of `op`, once its commands ended: of the
/// repository it acts on or makes current. Null for an operation without one,
/// and once it was read.
fn status(app: *const App, comptime op: M.Operation, call: Rt.StepCall(op)) ?M.Next(op) {
    if (comptime !@hasField(M.Next(op), "Git.Status")) return null;
    const kept = call.kept;
    if (kept.status_read) return null;
    // The working tree read in, and the repository of the list it is of (ADR 0244).
    const read: ?t.OpenRepository = switch (op) {
        .@"Op.OpenWindow", .@"Op.RemoveRepository", .@"Op.SwitchRepository" => if (kept.candidates.len != 0)
            kept.candidates[0]
        else
            null,
        .@"Op.CreateRepository", .@"Op.AddLocalRepository" => if (kept.top) |top| .{ .repository = top } else null,
        .@"Op.CloneRepository" => .{ .repository = call.request.path },
        .@"Op.SwitchWorktree" => call.request,
        else => if ((call.subject orelse return null).repository) |tree| listedOf(app, tree) else null,
    };
    const of = read orelse return null;
    const worktree = of.worktree orelse of.repository;
    // A path that came in empty was refused where it came in (check.zig).
    assert(worktree.len != 0 and of.repository.len != 0);
    // The status says which of the tags that wait for a push are gone (ADR 0253).
    const tags = uim.typed.clone(call.keep, app.shared.tagsWaiting(of.repository));
    // The counts of the branches the window holds of this working tree are not counted again.
    const counted = uim.typed.clone(call.keep, app.countedBranches(call.keep, worktree));
    return .{ .@"Git.Status" = .{
        .worktree = worktree,
        .repository = of.repository,
        .tags = tags,
        .counted = counted,
    } };
}

/// The working tree `tree` with the repository of the list it is of: the current repository where
/// `tree` is the one open, else the repository a window has it open in, else `tree` itself.
fn listedOf(app: *const App, tree: []const u8) t.OpenRepository {
    if (app.workTree()) |shown| if (eql(shown, tree)) {
        const current = app.current.get().?;
        return .{ .repository = current, .worktree = if (eql(current, tree)) null else tree };
    };
    for (app.shared.open_worktrees.get() orelse &.{}) |open| {
        if (eql(open.worktree, tree)) return .{ .repository = open.repository, .worktree = tree };
    }
    return .{ .repository = tree };
}

/// The files the first commit of a new repository takes, in the order they are written; null for
/// none, and then there is no first commit.
fn firstFiles(comptime op: M.Operation, call: Rt.StepCall(op), r: t.CreateRepositoryRequest) ?[]const []const u8 {
    var paths: std.ArrayList([]const u8) = .empty;
    if (r.readme) must(paths.append(call.keep, "README.md"));
    if (r.gitIgnore != null) must(paths.append(call.keep, ".gitignore"));
    if (r.license != null) must(paths.append(call.keep, "LICENSE"));
    return if (paths.items.len != 0) paths.items else null;
}

/// The README of a new repository: its name, and the description of the form.
fn readme(comptime op: M.Operation, call: Rt.StepCall(op), r: t.CreateRepositoryRequest) []const u8 {
    const a = call.keep;
    const name = std.fs.path.basename(call.kept.top orelse r.path);
    if (r.description.len != 0) return must(a.print("# {s}\n\n{s}\n", .{ name, r.description }));
    return must(a.print("# {s}\n", .{name}));
}

// ---- what the model takes from each step ----

fn fold(
    app: *App,
    comptime op: M.Operation,
    call: Rt.StepCall(op),
    comptime effect: M.Effect,
    result: M.ResultOf(effect),
) void {
    const kept = call.kept;
    switch (effect) {
        .@"State.Read" => {
            const saved: t.SavedState = result;
            const shared = app.shared;
            shared.welcome_completed = saved.welcomeCompleted;
            shared.start_failed = false;
            shared.loaded = true;
            shared.repositories.set(app.gpa, saved.repositories);
            shared.aliases.set(app.gpa, saved.aliases);
            shared.layout = saved.diff.layout;
            shared.hide_whitespace = saved.diff.hideWhitespace;
            shared.keepSettings(saved.settings);
            // The settings open at the pane they showed last (ADR 0260).
            shared.pane = saved.settings.pane;
            shared.open_worktrees.set(app.gpa, saved.worktrees);
            shared.tags_to_push.set(app.gpa, saved.tagsToPush);
            // The windows a quit saved open again, those of the repositories the list holds; with
            // none, the window of no repository opens
            // (docs/adr/0235-what-gitdesk-saves-on-disk.md).
            var restored: std.ArrayList([]const u8) = .empty;
            defer restored.deinit(app.gpa);
            for (saved.windows) |path| {
                if (forms.contains(saved.repositories, path) and !forms.contains(restored.items, path))
                    must(restored.append(app.gpa, path));
            }
            shared.opens.set(app.gpa, restored.items);
        },
        .@"Git.Identity" => {
            app.shared.identity.setMaybe(app.gpa, result.identity);
            app.shared.default_branch.setMaybe(app.gpa, result.defaultBranch);
        },
        .@"Git.TopLevel", .@"Git.Init" => {
            // The call finds the top of one working tree, once.
            assert(kept.top == null);
            kept.top = keep(op, call, result.path);
        },
        .@"State.Rename" => {
            const renamed = call.step.?.@"State.Rename";
            setAlias(app, renamed.repository, renamed.alias);
        },
        .@"State.ShowDiffs" => if (op == .@"Op.SaveDiffSettings") {
            app.shared.layout = call.request.layout;
            // White space hidden or shown again leaves out every file the next commit includes in
            // part, as GitHub Desktop does (docs/decisions.md, "Hide Whitespace").
            if (app.shared.hide_whitespace != call.request.hideWhitespace) app.leavePartialOut();
            app.shared.hide_whitespace = call.request.hideWhitespace;
        },
        // The settings as they were saved (ADR 0119), and what of git's global config a change of
        // them wrote, each as its step ends (ADR 0260).
        .@"State.Settings" => app.shared.keepSettings(call.step.?.@"State.Settings"),
        .@"Git.SetGlobalConfig" => if (op == .@"Op.SaveSettings") {
            app.shared.configWritten(call.step.?.@"Git.SetGlobalConfig");
        },
        .@"State.PromptOff" => app.shared.setPrompt(call.step.?.@"State.PromptOff".prompt, false),
        .@"State.TagsToPush" => {
            const saved = call.step.?.@"State.TagsToPush";
            app.shared.setTagsWaiting(saved.repository, saved.tags);
            app.recountTagsWaiting(saved.repository);
        },
        .@"Git.RepositorySettings" => app.repository_settings.set(app.gpa, result),
        .@"External.Programs" => app.shared.programs.set(app.gpa, result),
        .@"Git.Diff" => if (op == .@"Op.LoadDiff") {
            diffLoaded(app, kept.diff_read, call.request, result);
        } else {
            diffRefreshed(app, kept.diff_read, call.step.?.@"Git.Diff", result);
        },
        .@"Git.Log" => historyLoaded(app, call.step.?.@"Git.Log", result),
        .@"Git.Compare" => compared(app, call.step.?.@"Git.Compare".branch, result),
        else => {},
    }
}

/// What the saved state names of the repository `repository`: that one with the worktree the model
/// knows it keeps open, where the list holds it; null where it doesn't.
fn savedOpen(
    app: *const App,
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
    app: *const App,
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
fn takeStatus(app: *App, comptime op: M.Operation, call: Rt.StepCall(op), s: t.Status) void {
    // The candidate read is the first left.
    if (call.kept.failure == null) if (opening(op, call, s)) |open| {
        // Stopping, its window closes or the app quits: the list takes it, and no window opens it.
        if (comptime handsOver(op)) {
            // What a clone, a create or an add made, its window takes once the call is done.
            if (comptime op != .@"Op.SwitchRepository") call.kept.opens = keep(op, call, open.repository);
            if (madeKnown(app, op, open)) return if (!call.stopping) openedAgain(app);
            return if (call.stopping) listed(app, open, true) else handOver(app, open, s);
        }
        // A window that opens one the list doesn't hold, as a removal that ran before its start
        // forgot it, saved it first: the list holds it again, as the saved state does.
        opened(app, open, op != .@"Op.RemoveRepository");
    };
    // The branch the history shows, renamed, is shown by its new name (ADR 0215).
    if (op == .@"Op.RenameBranch" and call.kept.failure == null) if (app.shownLocal()) |shown| {
        const r = call.request;
        if (eql(shown, r.branch) and forms.contains(s.branches, r.name)) app.history.branch.set(app.gpa, r.name);
    };
    app.takeStatus(s);
}

/// What a call that is done changes in the model beside what its steps brought.
pub fn finished(app: *App, comptime op: M.Operation, call: Rt.StepCall(op)) void {
    switch (op) {
        .@"Op.LoadCompare" => switch (call.action) {
            .@"compare.branch.select" => {},
            // A comparison still loading is a call of this operation, which this one replaced: it
            // takes no step after this (ADR 0084).
            .@"compare.clear" => app.clearComparison(),
        },
        // The comparison holds the commits of both tabs: a comparison still loading goes on.
        .@"Op.ShowCompareTab" => app.history.tab = switch (call.action) {
            .@"compare.tab.ahead" => .ahead,
            .@"compare.tab.behind" => .behind,
        },
        .@"Op.UpdatePartialSelection" => partialSelection(app, call),
        // `prepare` refused a selection the diff shown can't hold (requests.zig), and all of a diff
        // without rows.
        .@"Op.SelectDiffText" => {
            const hunks = app.shownHunks();
            app.selection.diff_text = switch (call.action) {
                .@"diff.text.select" => |selection| selection,
                .@"diff.text.selectAll" => |of| diffs.selectAll(hunks, of.side),
            };
            app.selection.consistent();
        },
        // The text, an option, or nothing (docs/adr/index.md#0153).
        .@"Op.FilterChanges" => switch (call.action) {
            .@"changes.filter" => |set| if (set.filter.len == 0)
                app.filter.text.clear()
            else
                app.filter.text.set(app.gpa, set.filter),
            .@"changesFilter.toggle" => |toggled| app.filter.options.toggle(toggled.filterOption),
            .@"changes.filter.clear" => {
                app.filter.text.clear();
                app.filter.options = .empty;
            },
        },
        .@"Op.SetCommitOption" => app.commit_options.toggle(call.params.option),
        // Amend mode starts with the message of the commit it amends, and not where a conflict
        // waits, which would end it (`endAmendOffHead`).
        .@"Op.BeginAmend" => {
            const commits = app.st().commits;
            const last: ?t.CommitInfo = if (commits.len != 0) commits[0] else null;
            app.amends.setMaybe(app.gpa, if (last) |commit| commit.sha else null);
            app.endAmendOffHead();
            app.forms.edit(.CommitMessageForm, .{
                .summary = if (last) |commit| commit.summary else "",
                .description = if (last) |commit| commit.description orelse "" else "",
            });
            app.untouch(.CommitMessageForm);
        },
        .@"Op.StopAmend" => {
            app.amends.clear();
            app.forms.open(.CommitMessageForm);
            app.untouch(.CommitMessageForm);
        },
        .@"Op.Commit", .@"Op.AmendCommit" => {
            app.can_undo_commit = op == .@"Op.Commit";
            app.amends.clear();
            app.clearExcluded();
            app.clearFileSelection();
            app.forms.open(.CommitMessageForm);
            app.untouch(.CommitMessageForm);
        },
        // The checkout that follows reads the branch that was created.
        .@"Op.CreateBranch" => app.created_branch.set(app.gpa, call.request.name),
        .@"Op.CheckoutBranch", .@"Op.StashAndCheckout" => app.created_branch.clear(),
        .@"Op.SetMergeStrategy" => app.merge_strategy = call.params.strategy,
        // A pushed commit can't be undone.
        .@"Op.Push", .@"Op.ForcePush" => app.can_undo_commit = false,
        // The message of the commit that was undone goes back into the form.
        .@"Op.UndoCommit" => {
            app.can_undo_commit = false;
            app.forms.edit(.CommitMessageForm, .{
                .summary = call.request.message,
                .description = call.request.description,
            });
            app.untouch(.CommitMessageForm);
        },
        .@"Op.CompleteWelcome" => {
            app.shared.welcome_completed = true;
            app.shared.identity.set(app.gpa, call.request);
        },
        // A change of the settings applies at once: it waits to be saved, and the save follows
        // (docs/adr/0260-the-settings-apply-a-change-at-once-in-a-pane-per-region.md).
        .@"Op.ApplySetting" => switch (call.action) {
            .@"settings.apply" => |applied| app.applySetting(applied.field),
        },
        .@"Op.ShowSettingsPane" => switch (call.action) {
            .@"settings.pane.select" => |picked| app.shared.showPane(picked.pane),
        },
        .@"Op.SaveSettings" => app.shared.settingsSaved(call.request),
        .@"Op.ToggleDontShowAgain" => app.dont_show_again = !app.dont_show_again,
        // The path of the dialog that adds a repository, where it has one, for the dialog that
        // creates one (docs/decisions.md).
        .@"Op.CarryPath" => {
            const values = app.forms.get(.AddLocalRepositoryDialog) orelse return;
            const path = forms.trimmed(values.path);
            if (path.len != 0) app.carried.set(app.gpa, path);
        },
        // Commits moved by the keyboard (ADR 0184).
        // The commit of the menu, else the first of those selected, with which the others move
        // (docs/adr/0259-the-menu-bar-acts-on-what-is-selected.md).
        .@"Op.BeginReorder" => {
            const selected = if (app.selection.commits.get()) |shas| shas[0] else null;
            if (call.params.sha orelse selected) |sha| app.beginMove(sha);
        },
        .@"Op.MoveReorderPlace" => app.movePlace(switch (call.action) {
            .@"reorder.up" => true,
            .@"reorder.down" => false,
        }),
        .@"Op.StopReorder" => app.endMove(),
        // docs/adr/index.md#0222
        .@"Op.ShowHistory" => app.showHistory(),
        else => {},
    }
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
        .@"Op.ListPrograms",
        .@"Op.OpenExternal",
        .@"Op.OpenHelp",
        .@"Op.CopyToClipboard",
        .@"Op.OpenConflictExternally",
        => false,
        else => !core.isRepositoryOp(op),
    };
}

/// Operations that can stop at conflicts and say so with `Git.MergeConflict`.
fn canConflict(comptime op: M.Operation) bool {
    return switch (op) {
        .@"Op.Pull",
        .@"Op.Merge",
        .@"Op.Rebase",
        .@"Op.CherryPick",
        .@"Op.ContinueOperation",
        .@"Op.SkipPatch",
        .@"Op.RestoreStash",
        .@"Op.RevertCommit",
        .@"Op.ReorderCommits",
        .@"Op.SquashCommits",
        .@"Op.StashAndRebase",
        .@"Op.StashAndReorder",
        .@"Op.StashAndSquash",
        .@"Op.StashAndPull",
        => true,
        else => false,
    };
}

// ---- the folds ----

/// Whether what a call of `op` with `request` reads is still wanted, for a
/// read whose result is shown only if it is: a page that continues the
/// commits loaded, and a comparison or a diff that is what was asked for last.
/// A read that is not wanted ends quietly: what it read is dropped, and so is
/// its failure (docs/adr/index.md#0094).
/// Every other call is wanted.
pub fn wanted(app: *const App, comptime op: M.Operation, request: M.OpRequestOf(op)) bool {
    return switch (op) {
        .@"Op.LoadHistory" => continues(app, request),
        .@"Op.ShowBranch" => branchAsked(app, request),
        .@"Op.LoadCompare" => if (request.branch) |branch|
            eql(app.history.compare_asked.get() orelse return false, branch)
        else
            true,
        // One asked for before white space was hidden or shown is still of what is selected: the
        // read the change of the setting made replaces it.
        .@"Op.LoadDiff" => uim.typed.eql((app.selection.asked.get() orelse return false).extent, request.extent),
        else => true,
    };
}

/// Whether the page `asked` continues the commits loaded of the history listed, HEAD's or that of
/// the branch the history shows: it is of the history of the newest commit loaded, and starts
/// where they end (docs/adr/index.md#0083).
/// A status since the request that started the history over, or a page
/// asked for before another was added, continues no history loaded now.
fn continues(app: *const App, asked: t.HistoryPage) bool {
    const loaded = app.pagedList().get() orelse &.{};
    return loaded.len != 0 and eql(loaded[0].sha, asked.from) and asked.offset == loaded.len;
}

/// Whether the page `asked` is the first of the branch the history shows, which is not checked
/// out: one of a branch asked for before another is not shown
/// (docs/adr/index.md#0215).
fn branchAsked(app: *const App, asked: t.HistoryPage) bool {
    if (!app.showsOther() or asked.offset != 0) return false;
    const shown = app.shownBranch().?;
    const prefix = "refs/heads/";
    const from = std.mem.cutPrefix(u8, asked.from, prefix) orelse {
        // `refs/remotes/<remote>/<name>`: a remote's name may hold a slash, so both parts are
        // matched whole.
        const remote = shown.remote orelse return false;
        const rest = std.mem.cutPrefix(u8, asked.from, "refs/remotes/") orelse return false;
        const name = std.mem.cutPrefix(u8, rest, remote) orelse return false;
        return name.len != 0 and name[0] == '/' and eql(name[1..], shown.branch);
    };
    return shown.remote == null and eql(from, shown.branch);
}

/// Takes a page of the history: the first page of the branch the history shows, which keeps the
/// pages loaded after it while it is unchanged, or a page that continues the commits loaded of the
/// history listed. Any other is dropped.
fn historyLoaded(app: *App, asked: t.HistoryPage, page: t.HistoryResult) void {
    const h = &app.history;
    if (branchAsked(app, asked)) {
        const loaded = h.branch_commits.get() orelse &.{};
        if (core.startsWith(loaded, page.commits)) {
            const merged = must(std.mem.concat(app.gpa, t.CommitInfo, &.{ page.commits, loaded[page.commits.len..] }));
            defer app.gpa.free(merged);
            h.branch_commits.set(app.gpa, merged);
        } else h.branch_commits.set(app.gpa, page.commits);
        h.branch_total = page.total;
        // The branch's commits start with its first page, as it was read.
        assert(h.branch_commits.get().?.len >= page.commits.len);
        return;
    }
    if (!continues(app, asked)) return;
    const list = if (app.showsOther()) &h.branch_commits else &h.commits;
    const loaded = list.get().?;
    const before = loaded.len;
    var more: std.ArrayList(t.CommitInfo) = .empty;
    defer more.deinit(app.gpa);
    must(more.appendSlice(app.gpa, loaded));
    for (page.commits) |commit| {
        if (list.placeOf(commit.sha) == null) must(more.append(app.gpa, commit));
    }
    list.set(app.gpa, more.items);
    if (app.showsOther()) h.branch_total = page.total else h.total = page.total;
    // A page adds to the commits loaded, after them: none goes, and the newest stays the one the
    // page was asked from.
    const now = list.get().?;
    assert(now.len >= before and now.len <= before + page.commits.len);
    assert(eql(now[0].sha, asked.from));
}

/// The comparison with `branch` arrived, of `Op.LoadCompare` or read again after a call that can
/// have changed its commits. It is
/// shown if it is the comparison asked for last: clearing it, switching to another repository and
/// back, or to another branch, leaves none asked for
/// (docs/adr/index.md#0086).
fn compared(app: *App, branch: []const u8, result: t.Compared) void {
    const history = &app.history;
    if (!wanted(app, .@"Op.LoadCompare", .{ .branch = branch })) return;
    // Commits are moved in the history, and a comparison shown ends a move (ADR 0184).
    app.endMove();
    history.comparing = true;
    history.compare_branch.set(app.gpa, branch);
    history.ahead.set(app.gpa, result.ahead);
    history.behind.set(app.gpa, result.behind);
    // The comparison shown is the one asked for last, and no commits are moved under it.
    assert(eql(history.compare_branch.get().?, history.compare_asked.get().?));
    assert(app.moved() == null);
    history.consistent();
}

/// `repository` is shown as `alias` from now on, or by the last part of its path where `alias` is
/// null.
fn setAlias(app: *App, repository: []const u8, alias: ?[]const u8) void {
    var others: std.ArrayList(t.RepositoryAlias) = .empty;
    defer others.deinit(app.gpa);
    for (app.shared.aliases.get() orelse &.{}) |held| {
        if (!eql(held.repository, repository)) must(others.append(app.gpa, held));
    }
    if (alias) |name| must(others.append(app.gpa, .{ .repository = repository, .alias = name }));
    app.shared.aliases.set(app.gpa, others.items);
    // The repository has the one alias, or none.
    assert(core.optionalEql(app.aliasOf(repository), alias));
}

/// The diff numbered `read` that Op.LoadDiff asked for arrived. Only the
/// latest call of Op.LoadDiff takes steps, so it is the one to show, unless
/// the selection was cleared since, by a switch to another repository and
/// back, a commit or a status that says its file is no change (ADR 0086), or
/// the diff was read again since, after a call that changed the repository.
fn diffLoaded(app: *App, read: u64, asked: t.DiffRequest, diff: t.LoadedDiff) void {
    const selection = &app.selection;
    if (!wanted(app, .@"Op.LoadDiff", asked)) return;
    if (read < selection.diff_read) return;
    if (asked.of().path()) |path| {
        // The status the model holds says the file is no change any more.
        if (selection.file_of == .working and !app.isChanged(path)) return app.clearFileSelection();
        selection.file.set(app.gpa, path);
    } else selection.file.clear();
    // The diff of commits without a file names the files they change, which the history lists.
    if (asked.of() == .commits) selection.commit_files.set(app.gpa, diff.files);
    shows(app, read, asked, diff);
}

/// The diff that is shown, numbered `read`, was read again as the selection
/// asked for it. It replaces the one shown if the same file is still
/// selected, of the working tree, of the stash or of the same commits, and no diff asked for
/// after it is shown. It shows the diff of a file that is still loading too: the
/// call that loads it asked for it earlier, and its diff is dropped.
fn diffRefreshed(app: *App, read: u64, asked: t.DiffRequest, diff: t.LoadedDiff) void {
    const selection = &app.selection;
    if (read < selection.diff_read) return;
    const of: core.FileOf = switch (asked.of()) {
        .working => .working,
        .stash => .stash,
        .commit => |file| of: {
            const commits = selection.commits.get() orelse return;
            if (!uim.typed.eql(commits, file.shas)) return;
            break :of .commit;
        },
        .commits => return,
    };
    const selected = selection.file.get() orelse return;
    if (selection.file_of != of or !eql(selected, asked.of().path().?)) return;
    shows(app, read, asked, diff);
}

/// `diff`, the read numbered `read` of what `asked` names, is shown. A diff that was expanded
/// stays so until another is selected: the selection asks for it as it was asked for last.
fn shows(app: *App, read: u64, asked: t.DiffRequest, diff: t.LoadedDiff) void {
    const selection = &app.selection;
    // The read was numbered when it was asked for, and no diff asked for after it is shown.
    assert(read != 0 and read <= app.diff_reads);
    assert(read >= selection.diff_read);
    defer selection.consistent();
    // Text selected stays so while the rows it is of read the same.
    if (selection.diff.get()) |before| {
        if (!diffs.sameText(before.hunks, diff.hunks)) selection.diff_text = null;
    }
    selection.diff_shown = true;
    selection.diff_can_expand = diff.canExpand();
    selection.diff.set(app.gpa, diff);
    selection.diff_hid_whitespace = asked.hideWhitespace;
    selection.diff_read = read;
    // Lines read hiding white space are no patch of the file: the lines picked keep those they
    // were picked on.
    if (asked.of() == .working and !asked.hideWhitespace) linesReadAgain(app, asked.of().path().?, diff);
}

/// The diff of a change the next commit includes some lines of was read again: each changed
/// line keeps whether it is included, and one that is new to it takes what the file's lines were
/// before any was picked. A diff without lines, or with a line that is not UTF-8, includes the file
/// whole
/// (docs/adr/index.md#0112).
fn linesReadAgain(app: *App, path: []const u8, diff: t.LoadedDiff) void {
    const file = app.partialOf(path) orelse return;
    if (diff.content != .text or diff.notUtf8 or diff.hunks.len == 0) return app.setPartial(path, null);
    var arena: std.heap.ArenaAllocator = .init(app.gpa);
    defer arena.deinit();
    const picks = lines.rekeyed(arena.allocator(), file, diff.hunks);
    app.pickLines(path, diff.hunks, picks, file.default);
}

/// Which files, and which lines of them, the next commit includes
/// (docs/adr/index.md#0112). A file's checkbox includes it whole
/// unless it is included whole already, and then leaves it out; the one of all files does so for
/// every file that shows, and leaves those the filter hides as they are
/// (docs/adr/index.md#0153).
fn partialSelection(app: *App, call: Rt.StepCall(.@"Op.UpdatePartialSelection")) void {
    const gpa = app.gpa;
    const excluded = app.excluded.get() orelse &.{};
    var left_out: std.ArrayList([]const u8) = .empty;
    defer left_out.deinit(gpa);
    switch (call.action) {
        .@"changes.includeAll.toggle" => {
            var arena: std.heap.ArenaAllocator = .init(gpa);
            defer arena.deinit();
            const shown = app.shownChanges(arena.allocator());
            const whole = for (shown) |change| {
                if (app.inclusionOf(change.path) != .all) break false;
            } else true;
            for (excluded) |path| {
                const hidden = for (shown) |change| {
                    if (eql(change.path, path)) break false;
                } else true;
                if (hidden) must(left_out.append(gpa, path));
            }
            for (shown) |change| {
                if (whole) must(left_out.append(gpa, change.path));
                app.setPartial(change.path, null);
            }
            app.setExcluded(left_out.items);
            // Every file that shows is included alike after it: whole, or not at all.
            for (shown) |change| assert(app.inclusionOf(change.path) == if (whole) t.Inclusion.none else .all);
            return;
        },
        .@"changes.file.toggleInclude" => |file| {
            const path = file.path;
            for (excluded) |other| {
                if (!eql(other, path)) must(left_out.append(gpa, other));
            }
            const whole = left_out.items.len == excluded.len and app.partialOf(path) == null;
            if (whole) must(left_out.append(gpa, path));
            app.setPartial(path, null);
            app.setExcluded(left_out.items);
            // The file is included whole unless it was, and then not at all: never in part.
            assert(app.inclusionOf(path) == if (whole) t.Inclusion.none else .all);
            return;
        },
        .@"diff.line.toggleInclude" => |range| return toggleLines(app, range.path, .{ .rows = range }),
        .@"diff.hunk.toggleInclude" => |hunk| return toggleLines(app, hunk.path, .{ .hunk = hunk.hunk }),
    }
}

/// The lines of the diff shown a gutter toggles: rows, or a hunk.
const Toggled = union(enum) { rows: t.LineRange, hunk: u32 };

/// Toggles lines of the diff of the file at `path`, which `prepare` found shown with lines that
/// can be picked.
fn toggleLines(app: *App, path: []const u8, toggled: Toggled) void {
    const diff = app.selectableDiff() orelse return;
    var arena: std.heap.ArenaAllocator = .init(app.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const all = lines.flat(a, diff.hunks);
    const picks = app.picksOf(a, path, diff.hunks);
    // A pick for each line of the diff shown.
    assert(picks.len == all.len);
    const default = if (app.partialOf(path)) |file| file.default else !app.isExcluded(path);
    const changed = switch (toggled) {
        .rows => |range| lines.toggleRows(picks, diff.hunks, all, range.from, range.to),
        .hunk => |index| lines.toggleHunk(picks, diff.hunks, all, index),
    };
    if (changed) app.pickLines(must(a.dupe(u8, path)), diff.hunks, picks, default);
}

/// `open.repository` is the current repository now, with `open.worktree` open in it, and the
/// repository keeps that worktree open (docs/adr/index.md#0115).
/// With `add`, it is one GitDesk knows.
pub fn opened(app: *App, open: t.OpenRepository, add: bool) void {
    listed(app, open, add);
    app.setCurrent(open.repository, open.worktree);
    // The working tree the calls act on from now on is the one opened.
    assert(eql(app.workTree().?, open.worktree orelse open.repository));
}

/// `open.repository` keeps `open.worktree` open, and with `add` it is one GitDesk knows.
fn listed(app: *App, open: t.OpenRepository, add: bool) void {
    const known = app.repositoryList();
    if (add and !forms.contains(known, open.repository)) {
        const more = must(std.mem.concat(app.gpa, []const u8, &.{ known, &.{open.repository} }));
        defer app.gpa.free(more);
        app.shared.repositories.set(app.gpa, more);
        // The list grew by the one, at its end.
        const now = app.repositoryList();
        assert(now.len == known.len + 1 and eql(now[now.len - 1], open.repository));
    }
    keepsOpen(app, open.repository, open.worktree);
}

/// The operations whose working tree opens in their window anew once they are done: a switch's,
/// and what a clone, a create or an add made
/// (docs/adr/0239-a-window-takes-the-params-a-call-found.md).
fn handsOver(comptime op: M.Operation) bool {
    return switch (op) {
        .@"Op.SwitchRepository", .@"Op.CloneRepository", .@"Op.CreateRepository", .@"Op.AddLocalRepository" => true,
        else => false,
    };
}

/// `open`, whose status `s` was read, is GitDesk's, and the next window that opens takes it with
/// that status: the window of the call, which reopens with it. Where the window holds a newer one
/// of that working tree, as a change from outside brought while the call ran, it takes that one.
fn handOver(app: *App, open: t.OpenRepository, s: t.Status) void {
    listed(app, open, true);
    const newer = if (app.status.get()) |held| held.version > s.version and
        eql(held.repository orelse "", s.repository orelse return) else false;
    app.shared.handoff.set(app.gpa, .{ .open = open, .status = if (newer) app.status.get().? else s });
}

/// A clone, a create or an add of `open`, a repository GitDesk knows, made nothing new: the list
/// and the saved state keep it as they hold it.
fn madeKnown(app: *const App, comptime op: M.Operation, open: t.OpenRepository) bool {
    return switch (op) {
        .@"Op.CloneRepository", .@"Op.CreateRepository", .@"Op.AddLocalRepository" => forms.contains(
            app.repositoryList(),
            open.repository,
        ),
        else => false,
    };
}

/// A repository GitDesk knows opens as one picked from the list does: the window open on it comes
/// forward, and the dialog that named it closes; or the window of the call reads it with the
/// worktree it keeps open.
fn openedAgain(app: *App) void {
    app.made = true;
}

/// The window of `Op.OpenWindow` opens what a call of another window read for it; true where it
/// was handed one of its repository.
pub fn takeHanded(app: *App, repository: []const u8) bool {
    const handed = app.handed.get() orelse return false;
    defer app.handed.clear();
    if (!eql(handed.open.repository, repository)) return false;
    opened(app, handed.open, false);
    app.takeStatus(handed.status);
    return true;
}

/// The repository `repository` has `worktree` open from now on, or its own folder for null.
fn keepsOpen(app: *App, repository: []const u8, worktree: ?[]const u8) void {
    var others: std.ArrayList(t.RepositoryWorktree) = .empty;
    defer others.deinit(app.gpa);
    for (app.shared.open_worktrees.get() orelse &.{}) |held| {
        if (!eql(held.repository, repository)) must(others.append(app.gpa, held));
    }
    if (worktree) |path| must(others.append(app.gpa, .{ .repository = repository, .worktree = path }));
    app.shared.open_worktrees.set(app.gpa, others.items);
    // The repository keeps the one worktree open, or none.
    assert(core.optionalEql(app.openWorktreeOf(repository), worktree));
}

/// GitDesk forgot the repository `removed`: the list holds the others.
fn repositoryRemoved(app: *App, removed: []const u8) void {
    var rest: std.ArrayList([]const u8) = .empty;
    defer rest.deinit(app.gpa);
    for (app.repositoryList()) |known| {
        if (!eql(known, removed)) must(rest.append(app.gpa, known));
    }
    app.shared.repositories.set(app.gpa, rest.items);
    keepsOpen(app, removed, null);
    // Its tags wait for no push, as the saved state forgot them with it (ADR 0253).
    app.shared.setTagsWaiting(removed, &.{});
    // Nor does any of its working trees keep a commit form.
    app.shared.dropDraftsOf(removed);
    // The list holds it no more, and lost nothing else.
    assert(!forms.contains(app.repositoryList(), removed));
}

test "a page of the history adds the commits it continues with, each at its place" {
    const c = core.testCommit;
    const app = core.testApp(&.{ c("c3"), c("c2") }, 5);
    defer app.destroy();
    historyLoaded(app, .{ .from = "c3", .offset = 2, .limit = t.page_size }, .{
        .commits = &.{ c("c2"), c("c1"), c("c0") },
        .total = 5,
    });
    try std.testing.expect(app.commitListsAgree());
    try std.testing.expectEqual(4, app.loadedCommits().len);
    try std.testing.expectEqual(1, app.commitIndex("c2"));
    try std.testing.expectEqual(3, app.commitIndex("c0"));
    // A page that continues no history loaded now adds nothing.
    historyLoaded(app, .{ .from = "x", .offset = 4, .limit = t.page_size }, .{ .commits = &.{c("y")}, .total = 6 });
    try std.testing.expect(app.commitListsAgree());
    try std.testing.expectEqual(null, app.commitIndex("y"));
}

test "a comparison that arrives sets each side and the places of its commits" {
    const c = core.testCommit;
    const app = core.testApp(&.{c("c1")}, 1);
    defer app.destroy();
    app.history.compare_asked.set(app.gpa, "other");
    compared(app, "other", .{ .ahead = &.{c("c1")}, .behind = &.{ c("b2"), c("b1") } });
    try std.testing.expect(app.commitListsAgree());
    try std.testing.expectEqual(1, app.history.behind.placeOf("b1"));
    try std.testing.expectEqual(0, app.history.ahead.placeOf("c1"));
    // Read again, it replaces both sides.
    compared(app, "other", .{ .ahead = &.{}, .behind = &.{c("b3")} });
    try std.testing.expect(app.commitListsAgree());
    try std.testing.expectEqual(null, app.history.ahead.placeOf("c1"));
    try std.testing.expectEqual(null, app.commitOf("b1"));
    try std.testing.expectEqual(0, app.history.behind.placeOf("b3"));
}
