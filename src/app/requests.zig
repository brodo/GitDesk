//! The request builders: what `prepare` makes of an operation that needs
//! IO. A request is the case of its operation in `M.Request`, allocated in
//! the arena of the request, since the model may change while it is in
//! flight.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const forms = @import("forms.zig");
const App = core.App;
const M = core.M;
const t = core.t;
const OpCall = core.OpCall;
const must = uim.must;

pub const Built = union(enum) {
    request: M.Request,
    fail: core.OpError,
};

/// The request of `call`, which is not one the app core does itself.
pub fn build(a: Allocator, app: *App, call: *const OpCall) Built {
    return switch (call.op) {
        // A remote operation acts on the branch that is current when it is made.
        inline .@"Op.Fetch", .@"Op.Pull", .@"Op.Push", .@"Op.ForcePush", .@"Op.PublishBranch" => |op| .{
            .request = @unionInit(M.Request, @tagName(op), .{ .branch = dupe(a, app.st().branch) }),
        },
        .@"Op.CreateBranch" => .{ .request = .{ .@"Op.CreateBranch" = .{
            .name = forms.sanitizeRef(a, formValues(.CreateBranchDialog, app).name orelse ""),
            .from = if (call.params.@"Op.CreateBranch".sha) |sha| dupe(a, sha) else null,
        } } },
        .@"Op.CheckoutBranch" => .{ .request = .{ .@"Op.CheckoutBranch" = .{
            .branch = checkoutTarget(a, app, call.params.@"Op.CheckoutBranch".branch),
            .stash = false,
        } } },
        .@"Op.StashAndCheckout" => .{ .request = .{ .@"Op.StashAndCheckout" = .{
            .branch = checkoutTarget(a, app, call.params.@"Op.StashAndCheckout".branch),
            .stash = true,
        } } },
        .@"Op.Merge" => merge(a, app, call),
        .@"Op.ResolveConflictedFile" => .{ .request = .{ .@"Op.ResolveConflictedFile" = .{
            .path = dupe(a, call.params.@"Op.ResolveConflictedFile".path),
            .choice = if (is(call, .@"conflict.useOurs"))
                .ours
            else if (is(call, .@"conflict.useTheirs"))
                .theirs
            else
                .undo,
        } } },
        .@"Op.LoadDiff" => .{ .request = .{ .@"Op.LoadDiff" = loadDiff(a, app, call) } },
        .@"Op.Commit" => .{ .request = .{ .@"Op.Commit" = commit(a, app) } },
        // The next page starts where the loaded commits end.
        .@"Op.LoadHistory" => .{ .request = .{ .@"Op.LoadHistory" = .{
            .offset = @intCast(app.loadedCommits().len),
            .limit = core.page_size,
        } } },
        .@"Op.CopyToClipboard" => .{ .request = .{ .@"Op.CopyToClipboard" = .{
            .text = clipboardText(a, app, call),
        } } },
        .@"Op.SetRepositoryAlias" => .{ .request = .{ .@"Op.SetRepositoryAlias" = .{
            .repository = dupe(a, call.params.@"Op.SetRepositoryAlias".repository),
            .alias = dupe(a, std.mem.trim(u8, formValues(.CreateAliasDialog, app).alias orelse "", " ")),
        } } },
        // An operation whose request has no type; one that has a type and no builder doesn't compile.
        inline else => |op| .{ .request = @unionInit(M.Request, @tagName(op), {}) },
    };
}

/// What a copy action puts on the clipboard.
fn clipboardText(a: Allocator, app: *App, call: *const OpCall) []const u8 {
    const p = call.params.@"Op.CopyToClipboard";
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

fn is(call: *const OpCall, action: M.Action) bool {
    return call.action == action;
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
fn merge(a: Allocator, app: *App, call: *const OpCall) Built {
    if (is(call, .@"compare.merge")) {
        const branch = app.history.compare_branch.get() orelse
            return .{ .fail = .{ .name = .@"Input.Invalid", .cause = "no branch is compared" } };
        return .{ .request = .{ .@"Op.Merge" = .{ .branch = dupe(a, branch), .strategy = app.merge_strategy } } };
    }
    if (call.params.@"Op.Merge".mergeFrom != null) return .{ .request = .{ .@"Op.Merge" = .{
        .branch = dupe(a, app.st().defaultBranch),
        .strategy = .merge,
    } } };
    const values = formValues(.MergeDialog, app);
    const branch = values.branch orelse
        return .{ .fail = .{ .name = .@"Form.Invalid", .cause = "branch: Choose a branch" } };
    return .{ .request = .{ .@"Op.Merge" = .{
        .branch = dupe(a, branch),
        .strategy = if (values.strategy == .squash) .squash else .merge,
    } } };
}

/// The diff to load. A file the user selects is selected at once, before
/// its diff arrives, so its row is highlighted without waiting.
fn loadDiff(a: Allocator, app: *App, call: *const OpCall) t.DiffRequest {
    const p = call.params.@"Op.LoadDiff";
    const selection = &app.selection;
    if (is(call, .@"commit.select")) {
        app.clearFileSelection();
        return .{ .kind = .commits, .shas = must(uim.typed.clone(a, p.shas)) };
    }
    if (is(call, .@"diff.expand") or is(call, .@"diff.expandWholeFile")) return .{
        .kind = .expand,
        .path = if (selection.file.get()) |path| dupe(a, path) else null,
        .hunk = p.hunk,
        .direction = p.direction,
        .wholeFile = is(call, .@"diff.expandWholeFile"),
    };
    const of: core.FileOf =
        if (is(call, .@"commitFile.select")) .commit else if (is(call, .@"stashFile.select")) .stash else .working;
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
