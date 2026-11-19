//! What GitDesk's view models cost to build, per event, with a long history or many changed
//! files. `zig build bench` runs it; `-Doptimize=ReleaseFast` measures what a release build costs.
//!
//! It fills an app core with the commits loaded, one of them selected, and times `App.viewModel`
//! of `HistoryView` and of `CommitContextMenu` on the selected commit, with the history alone and
//! while it compares with a branch whose commits are none of those loaded, its tab "Behind" shown.
//! The selected commit is the oldest loaded, or the oldest of the comparison. The changes view
//! is timed with that many changed files, for reference: it lists every one of them.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const uim = @import("uim");
const core = @import("gitdesk_app");
const App = core.App;
const M = core.M;
const t = core.t;
const must = uim.must;

const repository = "/bench/repository";
/// GitDesk's one window, which every view is shown in.
const window: M.WindowRef = .{ .id = uim.runtime.main_window, .window = .{ .main = {} } };
/// The model's time: a minute after the newest commit.
const now_ms: i64 = 1_800_000_060_000;

/// `count` commits, newest first, none of them a merge, each with a sha that `side` tells apart.
fn commitsOf(a: Allocator, side: u8, count: usize) []const t.CommitInfo {
    const out = must(a.alloc(t.CommitInfo, count));
    for (out, 0..) |*commit, i| commit.* = .{
        .sha = must(a.print("{c}{x:0>39}", .{ side, i *% 0x9e3779b97f4a7c15 })),
        .summary = must(a.print("Change {d}: make the thing that was asked for work as it should", .{i})),
        .pushed = i % 2 == 0,
        .tags = if (i % 100 == 0) must(a.dupe([]const u8, &.{must(a.print("v{d}", .{i}))})) else &.{},
        .author = .{
            .name = if (i % 3 == 0) "Ada Lovelace" else if (i % 3 == 1) "Grace Hopper" else "Alan Turing",
            .email = "someone@example.com",
            .time = @divTrunc(now_ms, 1000) - 60 - @as(i64, @intCast(i)) * 37,
        },
    };
    return out;
}

/// `count` changed files, in folders of 100.
fn changesOf(a: Allocator, count: usize) []const t.Change {
    const out = must(a.alloc(t.Change, count));
    const kinds = [_]t.StatusKind{ .untracked, .modified, .deleted };
    for (out, 0..) |*change, i| change.* = .{
        .path = must(a.print("src/folder{d}/file{d}.zig", .{ i / 100, i })),
        .kind = kinds[i % kinds.len],
    };
    return out;
}

/// An app core with `repository` open, its status listing `changes` and the first page of
/// `loaded`, and every commit of `loaded` loaded.
fn appWith(gpa: Allocator, loaded: []const t.CommitInfo, changes: []const t.Change) *App {
    const app = App.create(gpa, .every);
    app.setCurrent(repository, null);
    var status = core.empty_status;
    status.version = 1;
    status.repository = repository;
    status.changes = changes;
    status.commits = loaded[0..@min(loaded.len, t.page_size)];
    status.totalCommits = @intCast(loaded.len);
    app.takeStatus(status);
    app.history.commits.set(gpa, loaded);
    app.history.total = @intCast(loaded.len);
    app.now = now_ms;
    return app;
}

/// Nanoseconds per call of `App.viewModel` of `view` with `params`, over `calls` calls, each in an
/// arena of its own as an event's.
fn timeView(
    comptime view: M.View,
    io: Io,
    gpa: Allocator,
    app: *const App,
    params: M.ViewParamsOf(view),
    calls: usize,
) f64 {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    // Warm up: the arena grows to what a call takes.
    for (0..2) |_| {
        std.mem.doNotOptimizeAway(app.viewModel(arena.allocator(), view, window, params, &.{}));
        _ = arena.reset(.retain_capacity);
    }
    var ns: i96 = 0;
    for (0..calls) |_| {
        const began = Io.Timestamp.now(io, .awake);
        std.mem.doNotOptimizeAway(app.viewModel(arena.allocator(), view, window, params, &.{}));
        ns += began.durationTo(Io.Timestamp.now(io, .awake)).nanoseconds;
        _ = arena.reset(.retain_capacity);
    }
    return @as(f64, @floatFromInt(ns)) / @as(f64, @floatFromInt(calls));
}

/// Calls enough to take about the same time whatever the size, and at least 5.
fn callsFor(count: usize) usize {
    return @max(5, 2_000_000 / count);
}

fn us(ns: f64) f64 {
    return ns / 1000.0;
}

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const gpa = std.heap.smp_allocator;
    var buffer: [4096]u8 = undefined;
    var file_writer = Io.File.stdout().writer(io, &buffer);
    const out = &file_writer.interface;

    try out.print(
        \\GitDesk's view models ({t}), in µs per call of App.viewModel.
        \\history: HistoryView; menu: CommitContextMenu on the selected commit, the oldest listed.
        \\Comparing: the tab "Behind" of a branch with as many commits, none of them loaded.
        \\
    , .{@import("builtin").mode});
    try out.print("{s:>8} {s:>10} | {s:>10} {s:>10}\n", .{ "commits", "comparing", "history", "menu" });
    for ([_]usize{ 500, 5_000, 50_000 }) |count| {
        var data: std.heap.ArenaAllocator = .init(gpa);
        defer data.deinit();
        const a = data.allocator();
        const loaded = commitsOf(a, 'a', count);
        const theirs = commitsOf(a, 'b', count);
        for ([_]bool{ false, true }) |comparing| {
            const app = appWith(gpa, loaded, &.{});
            defer app.destroy();
            const listed = if (comparing) theirs else loaded;
            if (comparing) {
                app.history.comparing = true;
                app.history.compare_branch.set(gpa, "other");
                app.history.compare_asked.set(gpa, "other");
                app.history.ahead.set(gpa, &.{});
                app.history.behind.set(gpa, theirs);
                app.history.tab = .behind;
            }
            const selected = listed[listed.len - 1].sha;
            app.selection.commits.set(gpa, &.{selected});
            const calls = callsFor(count);
            const history = timeView(.HistoryView, io, gpa, app, {}, calls);
            const menu = timeView(.CommitContextMenu, io, gpa, app, .{ .sha = selected }, calls);
            try out.print("{d:>8} {s:>10} | {d:>10.1} {d:>10.1}\n", .{
                count, if (comparing) "yes" else "no", us(history), us(menu),
            });
            try out.flush();
        }
    }

    try out.print("\n{s:>8} | {s:>10}\n", .{ "files", "changes" });
    for ([_]usize{ 1_000, 10_000, 100_000 }) |count| {
        var data: std.heap.ArenaAllocator = .init(gpa);
        defer data.deinit();
        const a = data.allocator();
        const app = appWith(gpa, commitsOf(a, 'a', t.page_size), changesOf(a, count));
        defer app.destroy();
        const changes = timeView(.ChangesView, io, gpa, app, {}, callsFor(count * 10));
        try out.print("{d:>8} | {d:>10.1}\n", .{ count, us(changes) });
        try out.flush();
    }
}
