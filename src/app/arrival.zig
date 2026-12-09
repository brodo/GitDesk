//! The steps of a request from outside GitDesk (`outside.zig`): `Op.OpenFromOutside` leaves what
//! the window of the repository it found is to show once `Git.Locate` said what the folder holds
//! (`found`), and `Op.Arrive` shows the history it asks for there (`step`)
//! (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const outside = @import("outside.zig");
const folds = @import("steps/folds.zig");
const texts = @import("texts.zig");
const t = core.t;
const M = core.M;
const Rt = core.Rt;
const Window = core.Window;
const eql = core.eql;
const must = uim.must;
const Always = uim.Always;

/// A call of `Op.OpenFromOutside` starts: what an earlier request left goes, and a clone, which
/// looks for nothing, is what the window of none is to show.
pub fn starts(app: *Window, call: Rt.StepCall(.@"Op.OpenFromOutside")) void {
    if (call.request.shows == .clone) {
        app.shared.arrival.set(app.gpa, outside.located(call.keep, &.{}, call.request, null));
    } else app.shared.arrival.clear();
}

/// `Git.Locate` said what the folder of a call of `Op.OpenFromOutside` holds, `where`: the window
/// of the repository it found is to show what the request asks, and the call opens that window or
/// brings it to the front (`App.reopens`).
pub fn found(app: *Window, call: Rt.StepCall(.@"Op.OpenFromOutside"), where: t.Located) void {
    const shown = outside.located(call.keep, app.repositoryList(), call.request, where);
    app.shared.arrival.set(app.gpa, shown);
    if (shown.repository) |repository| call.kept.opens = must(call.keep.dupe(u8, repository));
}

/// The request of `Op.Arrive`, or the words of the window's error where what it asks can't be
/// shown.
pub const Arriving = union(enum) {
    request: t.ArriveRequest,
    problem: []const u8,
};

/// The request of `Op.Arrive`, in the window `app` of the repository `arrival` is for: the
/// history of the branch it names, or of a branch that holds its commit where what is checked out
/// doesn't.
pub fn arriveRequest(a: Allocator, app: *const Window, arrival: outside.Found) Arriving {
    if (arrival.problem) |problem| return .{ .problem = must(a.dupe(u8, problem)) };
    const current = app.st().branch;
    const branch = if (arrival.sha != null and !arrival.in_head) arrival.holders[0] else arrival.branch;
    // The branch checked out shows the history of HEAD.
    const shown = if (branch) |named| (if (eql(named, current)) null else named) else null;
    return .{ .request = .{
        .branch = if (shown) |named| must(a.dupe(u8, named)) else null,
        .sha = if (arrival.sha) |sha| must(a.dupe(u8, sha)) else null,
    } };
}

/// The next step of a call of `Op.Arrive`, once `last` ended: the history it shows, its pages
/// read until they hold the commit it selects, then that commit's diff.
pub fn step(
    app: *Window,
    call: Rt.StepCall(.@"Op.Arrive"),
    last: ?M.Last(.@"Op.Arrive"),
) M.Next(.@"Op.Arrive") {
    const op = .@"Op.Arrive";
    const r = call.request;
    const ended = last orelse {
        // What the window was to show it shows now.
        if (app.shared.arrival.get()) |arriving| {
            if (outside.shownIn(arriving, app.current.get(), app.workTree()) == .history) app.shared.arrival.clear();
        }
        if (r.branch) |branch| {
            app.showBranch(.{ .branch = branch });
            return .{ .@"Git.Log" = .{
                .from = branchRef(call.keep, branch),
                .offset = 0,
                .limit = t.page_size,
                .order = app.shared.history_options.order,
            } };
        }
        app.showHistory();
        return selected(app, call);
    };
    switch (ended) {
        .@"Git.Log" => |outcome| switch (outcome) {
            .failure => |err| return .{ .fail = err },
            .result => |page| {
                folds.fold(app, op, call, .@"Git.Log", page);
                return selected(app, call);
            },
        },
        .@"Git.Diff" => |outcome| switch (outcome) {
            .failure => |err| return .{ .fail = err },
            .result => |diff| {
                folds.fold(app, op, call, .@"Git.Diff", diff);
                return .done;
            },
        },
    }
}

/// `refs/heads/<branch>`, in `a`: the branch by its full ref, so a tag of its name is not read.
fn branchRef(a: Allocator, branch: []const u8) []const u8 {
    return must(std.fmt.allocPrint(a, "refs/heads/{s}", .{branch}));
}

/// Once the history shown holds the commit the call selects, the commit selected and its diff
/// read; before, the next page of the history; with none, nothing more.
fn selected(app: *Window, call: Rt.StepCall(.@"Op.Arrive")) M.Next(.@"Op.Arrive") {
    const sha = call.request.sha orelse return .done;
    const loaded = app.pagedList().get() orelse &.{};
    for (loaded) |commit| if (eql(commit.sha, sha)) {
        const shas = must(call.keep.dupe([]const u8, &.{sha}));
        // The commit is selected as `commit.select` selects it, and its files come with its diff.
        app.clearFileSelection();
        app.selection.description = .{};
        app.selection.commits.set(app.gpa, shas);
        app.selection.commit_files.clear();
        const asked = app.diffRequest(.{ .plain = .{ .commits = .{ .shas = shas } } });
        app.selection.asked.set(app.gpa, asked);
        return .{ .@"Git.Diff" = asked };
    };
    const total = if (app.showsOther()) app.history.branch_total else app.history.total;
    if (loaded.len == 0 or loaded.len >= total) return .{ .fail = .{
        .name = .@"Git.Failed",
        .cause = texts.notInHistory(call.keep, sha),
    } };
    const page: t.HistoryPage = .{
        .from = must(call.keep.dupe(u8, loaded[0].sha)),
        .offset = @intCast(loaded.len),
        .limit = t.page_size,
        .order = app.pagedOrder(),
    };
    // The page continues the commits loaded, as `Op.LoadHistory`'s does.
    Always.at(.page_asked_is_one_taken, folds.wanted(app, .@"Op.LoadHistory", page));
    return .{ .@"Git.Log" = page };
}
