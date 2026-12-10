//! The notice of a window: the last failure of a task or a concurrent operation, which no dialog
//! says (`Failure`), and the fetch GitDesk started by itself that fails as the last one did, which
//! says nothing new (`FetchedRemote`). The functions are the window's (`core.Window`), which names
//! each.

const std = @import("std");
const core = @import("../app.zig");
const steps = @import("steps.zig");
const folds = @import("steps/folds.zig");
const texts = @import("texts.zig");
const t = core.t;
const M = core.M;
const Rt = core.Rt;
const OpError = core.OpError;
const eql = core.eql;
const optionalEql = core.optionalEql;
/// The model of the window whose notice it is.
const Window = core.Window;

/// A call that failed with no dialog to say so: what a notice shows.
pub const Failure = struct {
    op: M.Operation,
    /// The id of the call that failed: a call of `op` that began before it and ends well says
    /// nothing of what failed after it began, and leaves the notice.
    call: u64,
    /// The task that made the call, if one did.
    task: ?M.Task = null,
    err: OpError,
    /// What failed and why, in the app's words: the `text` of the notice.
    text: []const u8,
    /// It says that the status after a command couldn't be read (`statusNotRead`), which holds
    /// until a status is taken.
    unread: bool = false,
    /// The cause the call that set it failed with, where it failed with no failure of its own but
    /// that the status couldn't be read and a dialog says why: an error dialog that holds an error
    /// of this cause says what this says.
    said: ?[]const u8 = null,
    /// It says that the issues were not synced behind a fetch, a pull or a push that went through
    /// (`issuesNotSynced`), which holds until a sync goes through: a call of `op` that ends well
    /// after it ends it not.
    issues: bool = false,
};

/// The remote a fetch reached for: the working tree it was made for, and the remote of its branch,
/// as the status names it.
pub const FetchedRemote = struct {
    work_tree: []const u8,
    remote: ?[]const u8,

    fn eql(x: FetchedRemote, y: FetchedRemote) bool {
        return std.mem.eql(u8, x.work_tree, y.work_tree) and optionalEql(x.remote, y.remote);
    }
};

/// The notice a view of the window shows. The error dialog, which holds the error of
/// `shown`, the cause it shows, shows none where its error says what the notice does: the
/// cause the notice said its call would fail with, or the notice's own.
pub fn noticeOf(app: *const Window, shown: ?[]const u8) ?t.Notice {
    const failure = app.notice.get() orelse return null;
    if (shown) |cause| {
        if (failure.said) |said| if (eql(said, cause)) return null;
        if (cause.len != 0 and eql(failure.err.cause, cause)) return null;
    }
    return .{ .text = failure.text };
}

/// The call of `op` failed with `err`: its subject, stack, mode and task
/// are read. `step` hands it `call.read()`.
pub fn failed(app: *Window, comptime op: M.Operation, call: Rt.Call(op), err: OpError) void {
    // The save a quit runs first, whose call runs beside the others as a concurrent one: the
    // app quits once it failed, or the quit is withdrawn where it ended `Cancelled`, and no
    // window says it failed.
    if (comptime op == M.at_quit) return;
    if (app.dropped(op, call.subject)) return;
    // A read whose result would be dropped ends quietly: what it was for is not wanted (ADR 0094).
    if (call.request) |request| if (!folds.wanted(app, op, request)) return;
    // A dialog that asked for the checkout stays, and may try it again (ADR 0247).
    const from_dialog = std.mem.findScalar(M.View, call.stack, .SwitchBranchDialog) != null or
        std.mem.findScalar(M.View, call.stack, .ConfirmOverwriteStashDialog) != null;
    if (comptime isCheckout(op)) if (!from_dialog) app.created_branch.clear();
    if (op == .@"Op.Fetch" and fetchFailedAgain(app, call.task, err)) return;
    // The restore after a command that failed left conflicts: the changes show them with no
    // dialog, and a notice says why the command failed
    // (docs/adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md).
    if (comptime steps.restoresStash(op)) if (call.kept) |kept| {
        if (kept.restoring and err.name == .@"Git.MergeConflict") setNotice(app, op, call.id, call.task, err);
    };
    // No dialog shows the failure of a concurrent call.
    if (call.mode == .concurrent and err.name != .Cancelled and err.name != .Superseded)
        setNotice(app, op, call.id, call.task, err);
}

/// A fetch of the working tree shown failed with `err`: whether it is one GitDesk started by
/// itself, `task`, that fails as the last fetch of its remote did, with `Remote.Failed`, and so
/// says nothing new. A fetch that failed otherwise ends that; one that didn't run leaves it
/// (docs/adr/index.md#0165).
fn fetchFailedAgain(app: *Window, task: ?M.Task, err: OpError) bool {
    return failedAgain(app, &app.fetch_failed, task, err);
}

/// Whether a failure `err` of a call of `task` is one GitDesk started by itself that fails as the
/// last one kept in `last` did, of the remote of the working tree shown, with `Remote.Failed`;
/// `last` keeps this one's remote where it is that, and none where it failed otherwise.
fn failedAgain(app: *Window, last: *core.Held(FetchedRemote), task: ?M.Task, err: OpError) bool {
    switch (err.name) {
        .@"Remote.Failed" => {},
        .Cancelled, .Busy, .Superseded => return false,
        else => {
            last.clear();
            return false;
        },
    }
    const now: FetchedRemote = .{ .work_tree = app.workTree() orelse "", .remote = app.st().remoteName };
    const again = if (last.get()) |was| was.eql(now) else false;
    last.set(app.gpa, now);
    return again and task == .AutoFetch;
}

/// A fetch or a push of the call `call` of `op` went through, and the sync of the issues after it
/// failed with `err`: the call counts as done, and the notice says that the issues were not synced,
/// and why, until a sync goes through (`issuesSynced`). Behind a fetch GitDesk starts by itself, a
/// sync that fails as the last one of its remote did says nothing new, as such a fetch does
/// (`fetchFailedAgain`): the notice stays as it is, and a notice of a fetch that failed goes as the
/// fetch ends done.
pub fn issuesNotSynced(app: *Window, op: M.Operation, call: u64, task: ?M.Task, err: OpError) void {
    if (failedAgain(app, &app.sync_failed, task, err)) return;
    const text = texts.issuesNotSynced(app.gpa, err.cause);
    defer app.gpa.free(text);
    app.notice.set(app.gpa, .{ .op = op, .call = call, .task = task, .err = err, .text = text, .issues = true });
}

/// A commit of the call `call` of `op` went through, and the close of the issue `issue`, by its id,
/// that its message closes failed with `err`: the commit counts as done, and the notice says which
/// issue was not closed, by its short id, and why, until a later commit ends well.
pub fn issueNotClosed(app: *Window, op: M.Operation, call: u64, task: ?M.Task, issue: []const u8, err: OpError) void {
    const read: []const t.Issue = if (app.issues.get()) |issues| issues.issues else &.{};
    const short_id = for (read) |each| {
        if (eql(each.id, issue)) break each.shortId;
    } else issue;
    const text = texts.issueNotClosed(app.gpa, short_id, err.cause);
    defer app.gpa.free(text);
    app.notice.set(app.gpa, .{ .op = op, .call = call, .task = task, .err = err, .text = text });
}

/// A sync of the issues of the working tree shown went through: one that fails after it says so
/// again, and the notice that the issues were not synced goes.
pub fn issuesSynced(app: *Window) void {
    app.sync_failed.clear();
    if (app.notice.get()) |failure| if (failure.issues) app.notice.clear();
}

fn setNotice(app: *Window, op: M.Operation, call: u64, task: ?M.Task, err: OpError) void {
    const text = texts.notice(app.gpa, op, err.cause);
    defer app.gpa.free(text);
    app.notice.set(app.gpa, .{ .op = op, .call = call, .task = task, .err = err, .text = text });
}

fn isCheckout(op: M.Operation) bool {
    return op == .@"Op.CheckoutBranch" or op == .@"Op.StashAndCheckout";
}
