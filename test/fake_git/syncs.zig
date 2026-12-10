//! What the world knows of the syncs of the issues, and the notice it holds from them: "The issues
//! were not synced: …", which a window says once a sync behind a fetch, a pull or a push that went
//! through failed, until a sync goes through.
//!
//! The world hears how each step of a sync ended, by its call and its step (`Syncs.heard`): the
//! sync itself, and each answer to its question, which the calls handed to a check tell from the
//! answers of the command before it, as they come after the sync's step. The calls a check is
//! handed tell which of those steps the app core took since the check before: a step its call no
//! longer waits for, of a call no newer one replaced. A check runs after every message the core
//! handles, so the one that took the step is the last, and the window of its call shows what it
//! showed as it took it: the step is of the working tree the window shows, or the core drops it.
//!
//! Of the steps it took, the world keeps per window what the core does (`Window.sync_failed`,
//! `Failure.issues`): the working tree and the remote whose last sync failed with `Remote.Failed`,
//! behind which the next that fails so, behind the background's fetch, says nothing new; and
//! whether the notice says that the issues were not synced. A sync that fails, but by a cancel,
//! makes the notice say so; a sync that goes through, Sync Issues' own among them, ends it, and so
//! does a window that opens another working tree, or the same by another name, as its main worktree
//! named after none, a window reopened, which has a new model, and another notice that takes its
//! place, which the world takes from the core. A sync of Sync Issues that fails fails its call, which says so as
//! the call's own failure. git asks only a call that can ask, which then asks the person: one that
//! stops meanwhile gives git up, in a window that closes or an app that quits, whose notice is not
//! held.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const gitdesk_app = @import("gitdesk_app");
const App = gitdesk_app.App;
const Window = gitdesk_app.Window;
const M = gitdesk_app.M;
const Rt = gitdesk_app.Rt;
const eql = gitdesk_app.eql;
const optionalEql = gitdesk_app.optionalEql;

/// A step of a call: the call's id, and the number of its step.
pub const Key = struct { call: u64, step: u32 };

/// How a step of a sync ended, as the world heard it first: a report of it that comes late, which
/// the core refuses, says nothing.
pub const Ended = union(enum) {
    /// It went through.
    through,
    /// git asked, and waits for the answer.
    asked,
    /// It failed with this error.
    failed: M.Error,
};

/// A step of a sync a call waited for, as the calls handed to a check showed it: of which window,
/// operation and task, and of which working tree.
const Waited = struct {
    key: Key,
    window: u64,
    op: M.Operation,
    task: ?M.Task,
    tree: []const u8,
};

/// The working tree and the remote of its branch as its status names it, whose last sync failed
/// with `Remote.Failed` (`notices.FetchedRemote`).
const Failed = struct {
    tree: []const u8,
    remote: ?[]const u8,

    fn eqlTo(x: Failed, y: Failed) bool {
        return eql(x.tree, y.tree) and optionalEql(x.remote, y.remote);
    }
};

/// What the world holds of the notice of a window.
const OfWindow = struct {
    /// The notice says that the issues were not synced.
    not_synced: bool = false,
    /// Whose last sync failed with `Remote.Failed`, of the working trees the window showed.
    failed: ?Failed = null,
    /// The repository the window showed at the check before, and the worktree it had open in it,
    /// as the core names them (`Window.current`, `Window.worktree`): the main worktree named, and
    /// named by none, are the same working tree, which opened again ends the notice too.
    repository: ?[]const u8 = null,
    worktree: ?[]const u8 = null,
    /// The working tree the window showed at the check before.
    tree: ?[]const u8 = null,
    /// The repository the window's params named at the check before, as the runtime holds it: a
    /// window reopened, as a switch to another repository or to the one it shows reopens it, is
    /// closed and opened under its id, and has a new model, with no notice and no sync that
    /// failed. The runtime copies the params of a window it reopens anew, and keeps the copy
    /// before until the next message, so the copy a reopen made is not where the one of the check
    /// before was. The model's address tells no reopen: the model before is freed as the new one
    /// is made, and the backing of the simulation's allocator (`std.heap.page_allocator`) only
    /// hints where it maps, so the new one may be where the old one was.
    params: ?[*]const u8 = null,
};

/// Where the runtime holds the repository the params of the window `id` name, which a reopen
/// copies anew (`Rt.windowOf`; a picture of the windows holds copies of its own).
fn paramsAt(runtime: *const Rt, id: u64) ?[*]const u8 {
    const window = runtime.windowOf(id) orelse return null;
    return switch (window.window) {
        .Repository => |params| if (params.repository) |path| path.ptr else null,
        else => null,
    };
}

/// The syncs the world heard of, and what it holds of each window's notice, in the world's arena.
pub const Syncs = struct {
    ended: std.AutoHashMapUnmanaged(Key, Ended) = .empty,
    /// The steps of a sync the calls waited for, which the core has not taken yet.
    waited: std.ArrayList(Waited) = .empty,
    /// The step of each call's sync, after which an answer is the sync's.
    synced_at: std.AutoHashMapUnmanaged(u64, u32) = .empty,
    windows: std.AutoHashMapUnmanaged(u64, OfWindow) = .empty,

    /// The step `key` of a sync, or an answer that may be one's, ended so.
    pub fn heard(s: *Syncs, a: Allocator, key: Key, ended: Ended) !void {
        const got = try s.ended.getOrPut(a, key);
        if (!got.found_existing) got.value_ptr.* = ended;
    }

    /// Takes what the last message the core handled did to each window's notice: the working tree
    /// it opened, the notice that took the place of the one that says the issues were not synced,
    /// or the step of a sync it took. `calls` are those the `runtime` holds, and `superseded` the
    /// calls a newer one replaced, whose outcome reaches nobody.
    pub fn take(
        s: *Syncs,
        a: Allocator,
        app: *const App,
        runtime: *const Rt,
        calls: []const Rt.InTurn,
        superseded: *const std.AutoHashMapUnmanaged(u64, void),
    ) !void {
        // A window reopened starts anew; one that opens another working tree says nothing of the
        // one before, and another notice takes the place of the one that says the issues were not
        // synced.
        for (app.windows.keys(), app.windows.values()) |id, model| {
            const params = paramsAt(runtime, id);
            const got = try s.windows.getOrPut(a, id);
            if (!got.found_existing or got.value_ptr.params != params) got.value_ptr.* = .{ .params = params };
            const of = got.value_ptr;
            const repository = model.current.get();
            const worktree = model.worktree.get();
            if (!optionalEql(of.repository, repository) or !optionalEql(of.worktree, worktree)) {
                of.not_synced = false;
                of.repository = if (repository) |path| try a.dupe(u8, path) else null;
                of.worktree = if (worktree) |path| try a.dupe(u8, path) else null;
                of.tree = if (model.workTree()) |path| try a.dupe(u8, path) else null;
            }
            if (model.notice.get()) |failure| if (!failure.issues) {
                of.not_synced = false;
            };
        }
        // The steps the core took since the check before.
        var i: usize = 0;
        while (i < s.waited.items.len) {
            const step = s.waited.items[i];
            if (waitsAt(calls, step.key)) {
                i += 1;
                continue;
            }
            _ = s.waited.orderedRemove(i);
            if (superseded.contains(step.key.call)) continue;
            const ended = s.ended.get(step.key) orelse continue;
            try s.took(a, app, step, ended);
        }
        // The steps of a sync the calls wait for now.
        for (calls) |held| {
            if (held.turn == .draining) continue;
            const r = held.request;
            const effect = r.waitsFor() orelse continue;
            const window = r.call.window orelse continue;
            const tree = (r.subject orelse continue).repository orelse continue;
            switch (effect) {
                .@"Git.SyncIssues" => try s.synced_at.put(a, r.call.id, r.step),
                .@"Git.Answer" => if ((s.synced_at.get(r.call.id) orelse continue) >= r.step) continue,
                else => continue,
            }
            const key: Key = .{ .call = r.call.id, .step = r.step };
            const known = for (s.waited.items) |step| {
                if (std.meta.eql(step.key, key)) break true;
            } else false;
            if (known) continue;
            try s.waited.append(a, .{
                .key = key,
                .window = window.id,
                .op = r.call.op,
                .task = r.call.task,
                .tree = try a.dupe(u8, tree),
            });
        }
    }

    /// The core took `step`, which ended as `ended`.
    fn took(s: *Syncs, a: Allocator, app: *const App, step: Waited, ended: Ended) !void {
        const model = app.windows.get(step.window) orelse return;
        const of = s.windows.getPtr(step.window) orelse return;
        // The core drops what a step of a working tree the window no longer shows brought.
        if (!optionalEql(model.workTree(), step.tree)) return;
        switch (ended) {
            // The call asks the person, and the answer is a step of its own.
            .asked => {},
            .through => {
                of.not_synced = false;
                of.failed = null;
            },
            .failed => |name| {
                if (name == .Cancelled or step.op == .@"Op.SyncIssues") return;
                const again = switch (name) {
                    .@"Remote.Failed" => again: {
                        const now: Failed = .{ .tree = step.tree, .remote = model.st().remoteName };
                        const was = if (of.failed) |last| last.eqlTo(now) else false;
                        of.failed = .{
                            .tree = step.tree,
                            .remote = if (now.remote) |remote| try a.dupe(u8, remote) else null,
                        };
                        break :again was and step.task == .AutoFetch;
                    },
                    .Busy, .Superseded => false,
                    else => again: {
                        of.failed = null;
                        break :again false;
                    },
                };
                if (!again) of.not_synced = true;
            },
        }
    }

    /// The notice of the window `id` says the issues were not synced exactly where the world holds
    /// that it does.
    pub fn check(s: *const Syncs, id: u64, model: *const Window, problems: *uim.sim.Problems) !void {
        const of = s.windows.get(id) orelse return;
        const says = if (model.notice.get()) |failure| failure.issues else false;
        if (says and !of.not_synced) try problems.add(
            "the notice says the issues were not synced, and no sync of {?s} failed since one went " ++
                "through, the window opened it or another notice came",
            .{of.tree},
        );
        if (!says and of.not_synced) try problems.add(
            "a sync of the issues of {?s} failed, and no notice says the issues were not synced",
            .{of.tree},
        );
    }
};

/// Whether a call of `calls` waits at the step `key` for its effect.
fn waitsAt(calls: []const Rt.InTurn, key: Key) bool {
    for (calls) |held| if (held.request.call.id == key.call) {
        return held.request.step == key.step and held.request.effect != null;
    };
    return false;
}
