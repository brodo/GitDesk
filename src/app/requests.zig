//! The request builders: what `prepare` makes of an operation that needs
//! IO. A request has the type its operation names, and is allocated in the
//! arena of the request, since the model may change while it is in flight.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const forms = @import("forms.zig");
const App = core.App;
const M = core.M;
const t = core.t;
const Rt = core.Rt;
const must = uim.must;

/// The request of a call of `op`, which is not one the app core does itself.
pub fn build(a: Allocator, comptime op: M.Operation, app: *App, call: Rt.Call(op)) Rt.Prepared(op) {
    const request: M.RequestOf(op) = switch (op) {
        // A remote operation acts on the branch that is current when it is made.
        .@"Op.Fetch", .@"Op.Pull", .@"Op.Push", .@"Op.ForcePush", .@"Op.PublishBranch" => .{
            .branch = dupe(a, app.st().branch),
        },
        .@"Op.CreateBranch" => .{
            .name = forms.sanitizeRef(a, formValues(.CreateBranchDialog, app).name orelse ""),
            .from = if (call.params.sha) |sha| dupe(a, sha) else null,
        },
        .@"Op.CheckoutBranch" => .{ .branch = checkoutTarget(a, app, call.params.branch), .stash = false },
        .@"Op.StashAndCheckout" => .{ .branch = checkoutTarget(a, app, call.params.branch), .stash = true },
        .@"Op.Merge" => return merge(a, app, call),
        .@"Op.ResolveConflictedFile" => .{
            .path = dupe(a, call.params.path),
            .choice = if (call.action == .@"conflict.useOurs")
                .ours
            else if (call.action == .@"conflict.useTheirs")
                .theirs
            else
                .undo,
        },
        .@"Op.LoadDiff" => loadDiff(a, app, call),
        .@"Op.Commit" => commit(a, app),
        // The next page starts where the loaded commits end.
        .@"Op.LoadHistory" => .{ .offset = @intCast(app.loadedCommits().len), .limit = core.page_size },
        .@"Op.CopyToClipboard" => .{ .text = clipboardText(a, app, call) },
        .@"Op.SetRepositoryAlias" => .{
            .repository = dupe(a, call.params.repository),
            .alias = dupe(a, std.mem.trim(u8, formValues(.CreateAliasDialog, app).alias orelse "", " ")),
        },
        // An operation whose request has no type; one that has a type and no builder doesn't compile.
        else => {},
    };
    return .{ .request = request };
}

/// What a copy action puts on the clipboard.
fn clipboardText(a: Allocator, app: *App, call: Rt.Call(.@"Op.CopyToClipboard")) []const u8 {
    const p = call.params;
    const action = call.action orelse return "";
    const repository = p.repository orelse app.current.get() orelse "";
    return dupe(a, switch (action) {
        .@"repository.copyName" => app.repositoryName(repository),
        .@"repository.copyPath" => repository,
        .@"branch.copyName" => p.branch orelse app.st().branch,
        .@"commit.copySha" => p.sha orelse "",
        .@"commit.copyTag" => if (app.selectedCommit()) |selected|
            must(std.mem.join(a, ", ", selected.tags))
        else
            "",
        .@"file.copyPath" => must(a.print("{s}/{s}", .{ repository, p.path orelse "" })),
        .@"file.copyRelativePath" => p.path orelse "",
        else => p.text orelse "",
    });
}

fn dupe(a: Allocator, text: []const u8) []const u8 {
    return must(a.dupe(u8, text));
}

/// The values of `form`, or those it starts with if it is not open.
fn formValues(comptime form: M.Form, app: *App) forms.Values(form) {
    return if (@field(app.forms, @tagName(form)).get()) |open| open.values else forms.initial(form);
}

/// The branch to check out: the one picked in the UI, or the one
/// Op.CreateBranch just created, which continues with the checkout.
fn checkoutTarget(a: Allocator, app: *App, picked: ?[]const u8) []const u8 {
    return dupe(a, picked orelse app.created_branch.get() orelse app.st().branch);
}

/// What to merge into the current branch: the compared branch, the default
/// branch, or what the merge dialog holds.
fn merge(a: Allocator, app: *App, call: Rt.Call(.@"Op.Merge")) Rt.Prepared(.@"Op.Merge") {
    if (call.action == .@"compare.merge") {
        const branch = app.history.compare_branch.get() orelse
            return .{ .fail = .{ .name = .@"Input.Invalid", .cause = "no branch is compared" } };
        return .{ .request = .{ .branch = dupe(a, branch), .strategy = app.merge_strategy } };
    }
    if (call.params.mergeFrom != null) return .{ .request = .{
        .branch = dupe(a, app.st().defaultBranch),
        .strategy = .merge,
    } };
    const values = formValues(.MergeDialog, app);
    const branch = values.branch orelse
        return .{ .fail = .{ .name = .@"Form.Invalid", .cause = "branch: Choose a branch" } };
    return .{ .request = .{
        .branch = dupe(a, branch),
        .strategy = if (values.strategy == .squash) .squash else .merge,
    } };
}

/// The diff to load. A file the user selects is selected at once, before
/// its diff arrives, so its row is highlighted without waiting.
fn loadDiff(a: Allocator, app: *App, call: Rt.Call(.@"Op.LoadDiff")) t.DiffRequest {
    const p = call.params;
    const selection = &app.selection;
    const action = call.action;
    if (action == .@"commit.select") {
        app.clearFileSelection();
        return .{ .kind = .commits, .shas = uim.typed.clone(a, p.shas) };
    }
    if (action == .@"diff.expand" or action == .@"diff.expandWholeFile") return .{
        .kind = .expand,
        .path = if (selection.file.get()) |path| dupe(a, path) else null,
        .hunk = p.hunk,
        .direction = p.direction,
        .wholeFile = action == .@"diff.expandWholeFile",
    };
    const of: core.FileOf =
        if (action == .@"commitFile.select") .commit else if (action == .@"stashFile.select") .stash else .working;
    app.clearFileSelection();
    selection.file.setMaybe(app.gpa, p.path);
    selection.file_of = of;
    return .{
        .kind = switch (of) {
            .working => .working,
            .commit => .commit,
            .stash => .stash,
        },
        .path = if (p.path) |path| dupe(a, path) else null,
    };
}

fn commit(a: Allocator, app: *App) t.CommitRequest {
    const message = app.forms.CommitMessageForm.get().?.values;
    var paths: std.ArrayList([]const u8) = .empty;
    for (app.st().changes) |change| {
        if (!app.isExcluded(change.path)) must(paths.append(a, dupe(a, change.path)));
    }
    var options: std.ArrayList(t.CommitFlag) = .empty;
    if (app.bypass_hooks) must(options.append(a, .bypassHooks));
    if (app.signed_off_by) must(options.append(a, .signedOffBy));
    return .{
        .summary = dupe(a, message.summary orelse ""),
        .description = dupe(a, message.description orelse ""),
        .paths = paths.items,
        .allowEmpty = app.allow_empty_commit,
        .options = options.items,
    };
}
