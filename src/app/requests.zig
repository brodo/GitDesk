//! The request builders: what `prepare` makes of a call, once. A request has
//! the type its operation names, and is allocated in the arena of the call,
//! since the model may change while the call runs.
//!
//! No executor gets it: every step of the call reads it to make the request
//! of its effect (steps.zig). So a request holds the values themselves, such
//! as the name of the branch, not "the current one".

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const forms = @import("forms.zig");
const diffs = @import("diffs.zig");
const App = core.App;
const M = core.M;
const t = core.t;
const Rt = core.Rt;
const must = uim.must;

/// The request of a call of `op`. It holds what its steps need beside the
/// repository of the subject: the checked values of a form, and what the
/// call's params and payload name, as the values they stand for.
pub fn build(a: Allocator, comptime op: M.Operation, app: *App, call: Rt.Call(op)) Rt.Prepared(op) {
    const p = call.params;
    const request: M.OpRequestOf(op) = switch (op) {
        // A remote operation acts on the branch that is current when it is made.
        .@"Op.Fetch", .@"Op.Pull", .@"Op.Push", .@"Op.ForcePush", .@"Op.PublishBranch" => .{
            .branch = dupe(a, app.st().branch),
        },

        // ---- the app and its repositories ----
        .@"Op.CompleteWelcome" => identity(a, formValues(.WelcomeConfigureGit, app)),
        .@"Op.SaveAppSettings" => identity(a, formValues(.AppSettingsDialog, app)),
        .@"Op.CreateRepository" => create: {
            const v = formValues(.CreateRepositoryDialog, app);
            break :create .{
                .path = forms.inFolder(a, v.path, forms.trimmed(v.name)),
                .description = text(a, v.description),
                .readme = v.readme orelse false,
            };
        },
        .@"Op.AddLocalRepository" => .{ .path = text(a, formValues(.AddLocalRepositoryDialog, app).path) },
        .@"Op.CloneRepository" => clone: {
            const v = formValues(.CloneRepositoryDialog, app);
            const source = text(a, v.source);
            break :clone .{ .source = source, .path = forms.inFolder(a, v.path, forms.lastPart(source)) };
        },
        .@"Op.SaveRepositorySettings" => settings: {
            const url = text(a, formValues(.RepositorySettingsDialog, app).remoteUrl);
            break :settings .{ .remoteUrl = if (url.len != 0) url else null };
        },
        .@"Op.RemoveRepository" => remove: {
            const repository = p.repository orelse app.current.get() orelse
                return invalid(op, "no repository is open");
            const to_trash = switch (call.action) {
                .@"repository.remove.submit" => |choice| choice.moveToTrash orelse false,
                .@"repository.remove.open" => false,
            };
            if (to_trash) return cannot(op, "moving a repository to the trash is not implemented");
            break :remove .{
                .repository = dupe(a, repository),
                .moveToTrash = false,
                .current = if (currentWithout(app, repository)) |next| dupe(a, next) else null,
            };
        },
        .@"Op.SetRepositoryAlias" => .{
            .repository = dupe(a, p.repository),
            .alias = dupe(a, std.mem.trim(u8, formValues(.CreateAliasDialog, app).alias orelse "", " ")),
        },
        .@"Op.SwitchRepository" => .{ .repository = dupe(a, p.repository) },
        .@"Op.SwitchWorktree", .@"Op.RemoveWorktree" => .{ .worktree = dupe(a, p.worktree) },
        .@"Op.AddWorktree" => worktree: {
            const v = formValues(.AddWorktreeDialog, app);
            break :worktree .{
                .path = forms.inFolder(a, v.path, forms.trimmed(v.name)),
                .branch = text(a, v.branch),
            };
        },
        .@"Op.OpenExternal" => return external(a, op, app, openedBy(op, call.action), p),
        .@"Op.OpenConflictExternally" => return external(a, op, app, openedBy(op, call.action), .{ .path = p.path }),
        .@"Op.CopyToClipboard" => .{ .text = clipboardText(a, app, call) },

        // ---- branches ----
        .@"Op.CreateBranch" => .{
            .name = forms.sanitizeRef(a, formValues(.CreateBranchDialog, app).name orelse ""),
            .from = if (p.startPoint) |start| dupe(a, start) else null,
        },
        .@"Op.CheckoutBranch", .@"Op.StashAndCheckout" => .{ .branch = checkoutTarget(a, app, p.branch) },
        .@"Op.RenameBranch" => .{
            .branch = dupe(a, p.branch orelse app.st().branch),
            .name = forms.sanitizeRef(a, formValues(.RenameBranchDialog, app).name orelse ""),
        },
        .@"Op.DeleteBranch" => .{
            .branch = dupe(a, p.branch orelse app.st().branch),
            .deleteRemote = switch (call.action) {
                .@"branch.delete.submit" => |choice| choice.deleteRemote orelse false,
            },
        },
        .@"Op.Merge" => return merge(a, app, call),
        // The dialog is still open under the one that warns about the force push.
        .@"Op.Rebase" => .{ .branch = dupe(a, formValues(.RebaseDialog, app).branch orelse
            return .{ .fail = .{ .name = .@"Form.Invalid", .cause = "branch: Choose a branch" } }) },
        .@"Op.CherryPick" => return cherryPick(a, app, call),
        .@"Op.ResolveConflictedFile" => .{
            .path = dupe(a, p.path),
            .choice = switch (call.action) {
                .@"conflict.useOurs" => .ours,
                .@"conflict.useTheirs" => .theirs,
                .@"conflict.undo" => .undo,
            },
        },

        // ---- the working tree and commits ----
        .@"Op.LoadDiff" => return loadDiff(a, app, call),
        // What is shown of the working tree is read again.
        .@"Op.RefreshStatus" => .{ .diff = shownWorkingDiff(a, app) },
        // Only picking a branch compares; the other actions change what is shown of it.
        .@"Op.LoadCompare" => .{ .branch = switch (call.action) {
            .@"compare.branch.select" => dupe(a, p.branch orelse return invalid(op, "no branch is picked")),
            .@"compare.clear", .@"compare.tab.ahead", .@"compare.tab.behind" => null,
        } },
        // The layout it names, or hidden white space the other way round.
        .@"Op.SaveDiffSettings" => .{
            .layout = p.layout orelse app.layout,
            .hideWhitespace = if (p.layout == null) !app.hide_whitespace else app.hide_whitespace,
        },
        // Lines of a file, or the hunk that holds them, are named by `from`.
        .@"Op.DiscardChanges" => discard: {
            const path = p.path orelse break :discard .all;
            if (p.from != null) return cannot(op, "discarding single lines of a file is not implemented");
            break :discard .{ .file = .{ .path = dupe(a, path), .committed = committed(app, path) } };
        },
        .@"Op.IgnorePath" => .{ .pattern = switch (call.action) {
            .@"changes.file.ignoreExtension" => must(a.print("*{s}", .{
                extension(p.path) orelse return invalid(op, "path has no extension"),
            })),
            .@"changes.file.ignore" => dupe(a, p.path),
        } },
        .@"Op.Commit", .@"Op.AmendCommit" => commit(a, app),
        // The commit before the last is where the branch goes back to; its message goes into the form.
        .@"Op.UndoCommit" => undo: {
            const s = app.st();
            if (s.totalCommits < 2 or s.commits.len == 0) return cannot(op, "there is no commit to undo");
            break :undo .{ .message = dupe(a, s.commits[0].summary) };
        },
        .@"Op.ResetToCommit", .@"Op.CheckoutCommit", .@"Op.RevertCommit" => .{ .sha = dupe(a, p.sha) },
        .@"Op.ReorderCommits" => .{
            .shas = uim.typed.clone(a, p.shas),
            .onto = switch (call.action) {
                .@"reorder.drag" => |drag| dupe(a, drag.onto),
                .@"commit.drag" => |drag| switch (drag.dropTarget) {
                    .commitList => |place| if (place.sha) |sha| dupe(a, sha) else null,
                    .commit, .branch => return invalid(op, "the commits were not dropped into the list"),
                },
            },
        },
        .@"Op.SquashCommits" => .{
            .shas = uim.typed.clone(a, p.shas),
            .onto = switch (call.action) {
                .@"commit.drag" => |drag| switch (drag.dropTarget) {
                    .commit => |target| dupe(a, target.sha),
                    .commitList, .branch => return invalid(op, "the commits were not dropped on a commit"),
                },
            },
        },
        .@"Op.CreateTag" => .{
            .name = forms.sanitizeRef(a, formValues(.CreateTagDialog, app).name orelse ""),
            .sha = dupe(a, p.sha orelse head(app) orelse return invalid(op, "there is no commit to tag")),
        },
        .@"Op.DeleteTag" => .{ .tags = tagsOf(a, app, p.sha) orelse return invalid(op, "the commit has no tag") },
        // The next page starts where the loaded commits end.
        .@"Op.LoadHistory" => .{ .offset = @intCast(app.loadedCommits().len), .limit = t.page_size },
        // An operation whose request has no type; one that has a type and no builder doesn't compile.
        else => {},
    };
    return .{ .request = request };
}

/// The call can't be made into a request: what it names is not there.
fn invalid(comptime op: M.Operation, cause: []const u8) Rt.Prepared(op) {
    return .{ .fail = .{ .name = .@"Input.Invalid", .cause = cause } };
}

/// The call asks for what git can't do here: it fails before any step.
fn cannot(comptime op: M.Operation, cause: []const u8) Rt.Prepared(op) {
    return .{ .fail = .{ .name = .@"Git.Failed", .cause = cause } };
}

/// Whether the last commit has the file at `path`, as the status the model
/// holds says: a new file is in none.
fn committed(app: *App, path: []const u8) bool {
    const s = app.st();
    if (s.totalCommits == 0) return false;
    for (s.changes) |change| if (core.eql(change.path, path)) return change.kind != .new;
    return true;
}

fn identity(a: Allocator, values: t.IdentityFields) t.Identity {
    return .{ .name = text(a, values.name), .email = text(a, values.email) };
}

/// The sha of HEAD, if the repository has a commit.
fn head(app: *App) ?[]const u8 {
    const commits = app.st().commits;
    return if (commits.len != 0) commits[0].sha else null;
}

/// The tags of the commit `sha`, or of the commit of the open CommitContextMenu; null if it has none.
fn tagsOf(a: Allocator, app: *App, sha: ?[]const u8) ?[]const []const u8 {
    const wanted = sha orelse app.selection.commit.get() orelse return null;
    for (app.loadedCommits()) |known| {
        if (!core.eql(known.sha, wanted)) continue;
        return if (known.tags.len != 0) uim.typed.clone(a, known.tags) else null;
    }
    return null;
}

/// The repository that is current once `removed` is forgotten: the current
/// one, or the first of the others if that is the one removed.
fn currentWithout(app: *const App, removed: []const u8) ?[]const u8 {
    if (app.current.get()) |current| if (!core.eql(current, removed)) return current;
    for (app.repositoryList()) |known| if (!core.eql(known, removed)) return known;
    return null;
}

/// The extension of the file at `path`, with its dot.
fn extension(path: []const u8) ?[]const u8 {
    const file = forms.lastPart(path);
    const dot = std.mem.findScalarLast(u8, file, '.') orelse return null;
    return if (dot == 0 or dot + 1 == file.len) null else file[dot..];
}

/// The commits to pick and the branch to pick them onto: what the dialog
/// holds, or what a drag dropped on a branch.
fn cherryPick(a: Allocator, app: *App, call: Rt.Call(.@"Op.CherryPick")) Rt.Prepared(.@"Op.CherryPick") {
    const op = .@"Op.CherryPick";
    const no_branch: Rt.Prepared(op) = .{ .fail = .{ .name = .@"Form.Invalid", .cause = "branch: Choose a branch" } };
    const p = call.params;
    const branch = switch (call.action) {
        .@"dialog.submit" => formValues(.CherryPickDialog, app).branch orelse return no_branch,
        .@"commit.drag" => |drag| switch (drag.dropTarget) {
            .branch => |target| target.branch,
            .commitList, .commit => return invalid(op, "the commits were not dropped on a branch"),
        },
    };
    const one: [1][]const u8 = .{p.sha orelse ""};
    const shas: []const []const u8 = p.shas orelse &one;
    if (p.shas == null and p.sha == null) return invalid(op, "no commit to pick is named");
    return .{ .request = .{ .shas = uim.typed.clone(a, shas), .branch = dupe(a, branch) } };
}

/// What an action opens outside GitDesk, and whether it is a file of the repository.
const Opened = struct { target: t.ExternalTarget, file: bool = false };

/// What the action behind a call of `op` opens.
fn openedBy(comptime op: M.Operation, action: M.CallAction(op)) Opened {
    return switch (op) {
        .@"Op.OpenExternal" => switch (action) {
            .@"repository.openInEditor" => .{ .target = .editor },
            .@"repository.showInFinder" => .{ .target = .fileManager },
            .@"repository.openInTerminal", .@"error.openInTerminal" => .{ .target = .terminal },
            .@"repository.openWith" => .{ .target = .chooser },
            .@"file.openInEditor" => .{ .target = .editor, .file = true },
            .@"file.reveal" => .{ .target = .fileManager, .file = true },
            .@"file.openDefault" => .{ .target = .defaultProgram, .file = true },
            .@"help.open" => .{ .target = .help },
            .@"git.config.edit" => .{ .target = .gitConfig },
        },
        .@"Op.OpenConflictExternally" => switch (action) {
            .@"conflict.openCommandLine" => .{ .target = .terminal },
            .@"conflict.openInEditor" => .{ .target = .editor, .file = true },
            .@"conflict.reveal" => .{ .target = .fileManager, .file = true },
            .@"conflict.openDefault" => .{ .target = .defaultProgram, .file = true },
        },
        else => comptime unreachable,
    };
}

/// The request that opens `opened`. It names what is opened and carries
/// the values it needs; the executor knows where it is
/// (docs/adr/0040-an-open-request-names-its-target.md).
fn external(
    a: Allocator,
    comptime op: M.Operation,
    app: *App,
    opened: Opened,
    p: t.OpenExternalParams,
) Rt.Prepared(op) {
    switch (opened.target) {
        .help => return .{ .request = .{ .help = p.topic orelse return invalid(op, "no help topic is named") } },
        .gitConfig => return .{ .request = .gitConfig },
        inline .editor, .terminal, .fileManager, .defaultProgram, .chooser => |target| {
            const repository = p.repository orelse app.current.get() orelse
                return invalid(op, "no repository is open");
            const path = if (opened.file)
                must(a.print("{s}/{s}", .{ repository, p.path orelse return invalid(op, "no file is named") }))
            else
                dupe(a, repository);
            return .{ .request = @unionInit(t.OpenRequest, @tagName(target), path) };
        },
    }
}

/// What a copy action puts on the clipboard.
fn clipboardText(a: Allocator, app: *App, call: Rt.Call(.@"Op.CopyToClipboard")) []const u8 {
    const p = call.params;
    const repository = p.repository orelse app.current.get() orelse "";
    return dupe(a, switch (call.action) {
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
        .@"diff.copy" => p.text orelse "",
    });
}

fn dupe(a: Allocator, value: []const u8) []const u8 {
    return must(a.dupe(u8, value));
}

/// The text of a form field as it is sent: without the white space around it.
fn text(a: Allocator, value: ?[]const u8) []const u8 {
    return dupe(a, forms.trimmed(value));
}

/// The values of `form`, or those it starts with if it is not open.
fn formValues(comptime form: M.Form, app: *App) M.FieldsOf(form) {
    return app.forms.get(form) orelse uim.FormStore(M).initial(form);
}

/// The branch to check out: the one picked in the UI, or the one
/// Op.CreateBranch just created, which continues with the checkout.
fn checkoutTarget(a: Allocator, app: *App, picked: ?[]const u8) []const u8 {
    return dupe(a, picked orelse app.created_branch.get() orelse app.st().branch);
}

/// What to merge into the current branch: the compared branch, the default
/// branch, or what the merge dialog holds.
fn merge(a: Allocator, app: *App, call: Rt.Call(.@"Op.Merge")) Rt.Prepared(.@"Op.Merge") {
    switch (call.action) {
        .@"compare.merge" => {
            const branch = app.history.compare_branch.get() orelse
                return .{ .fail = .{ .name = .@"Input.Invalid", .cause = "no branch is compared" } };
            return .{ .request = .{ .branch = dupe(a, branch), .strategy = app.merge_strategy } };
        },
        .@"branch.updateFromDefault" => return .{ .request = .{
            .branch = dupe(a, app.st().defaultBranch),
            .strategy = .merge,
        } },
        .@"dialog.submit" => {},
    }
    const values = formValues(.MergeDialog, app);
    const branch = values.branch orelse
        return .{ .fail = .{ .name = .@"Form.Invalid", .cause = "branch: Choose a branch" } };
    return .{ .request = .{
        .branch = dupe(a, branch),
        .strategy = if (values.mergeOrSquash == .squash) .squash else .merge,
    } };
}

/// The diff to load. A file the user selects is selected at once, before
/// its diff arrives, so its row is highlighted without waiting; so are the
/// commits of the history, which the diff of a file of theirs is asked with.
fn loadDiff(a: Allocator, app: *App, call: Rt.Call(.@"Op.LoadDiff")) Rt.Prepared(.@"Op.LoadDiff") {
    const op = .@"Op.LoadDiff";
    const p = call.params;
    const selection = &app.selection;
    const of: core.FileOf, const path = switch (call.action) {
        .@"commit.select" => |picked| {
            app.clearFileSelection();
            selection.commits.set(app.gpa, picked.shas);
            return .{ .request = .{ .plain = .{ .commits = .{ .shas = uim.typed.clone(a, picked.shas) } } } };
        },
        .@"diff.expandWholeFile" => return .{ .request = .{ .wholeFile = shownDiff(a, app) } },
        .@"diff.expand" => {
            // The hunk grows by the lines its direction names; the others stay as they are shown.
            const shown = diffs.spans(a, app.shownHunks(), p.hunk orelse 0, p.direction) orelse
                return invalid(op, "the diff has no such hunk");
            return .{ .request = .{ .expanded = .{ .of = shownDiff(a, app), .shown = shown } } };
        },
        .@"commitFile.select" => |file| .{ .commit, file.path },
        .@"stashFile.select" => |file| .{ .stash, file.path },
        .@"changes.file.select" => |file| .{ .working, file.path },
    };
    app.clearFileSelection();
    selection.file.set(app.gpa, path);
    selection.file_of = of;
    return .{ .request = .{ .plain = diffOf(a, app, of, path) } };
}

/// The diff of the file `path` of `of`; a file of commits is one of the selected commits.
fn diffOf(a: Allocator, app: *App, of: core.FileOf, path: []const u8) t.DiffOf {
    return switch (of) {
        .working => .{ .working = .{ .path = dupe(a, path) } },
        .stash => .{ .stash = .{ .path = dupe(a, path) } },
        .commit => .{ .commit = .{
            .shas = uim.typed.clone(a, app.selection.commits.get() orelse &.{}),
            .path = dupe(a, path),
        } },
    };
}

/// The diff that is shown: of the selected file, or of the selected commits
/// if no file is selected.
fn shownDiff(a: Allocator, app: *App) t.DiffOf {
    const selection = &app.selection;
    const path = selection.file.get() orelse
        return .{ .commits = .{ .shas = uim.typed.clone(a, selection.commits.get() orelse &.{}) } };
    return diffOf(a, app, selection.file_of, path);
}

/// The request that loads the diff of the working tree that is shown, as
/// it is shown: with the lines it was expanded to. Null if none is shown.
fn shownWorkingDiff(a: Allocator, app: *App) ?t.DiffRequest {
    const selection = &app.selection;
    if (!selection.diff_shown or selection.file_of != .working) return null;
    const path = selection.file.get() orelse return null;
    const of = diffOf(a, app, .working, path);
    if (selection.whole_file) return .{ .wholeFile = of };
    if (selection.expanded) return .{ .expanded = .{
        .of = of,
        .shown = diffs.spans(a, app.shownHunks(), null, null) orelse &.{},
    } };
    return .{ .plain = of };
}

/// The changed files the next commit includes.
fn includedPaths(a: Allocator, app: *App) []const []const u8 {
    var paths: std.ArrayList([]const u8) = .empty;
    for (app.st().changes) |change| {
        if (!app.isExcluded(change.path)) must(paths.append(a, dupe(a, change.path)));
    }
    return paths.items;
}

/// A commit, or the amended last commit, from the commit form and the files that are included.
fn commit(a: Allocator, app: *App) t.CommitRequest {
    const message = app.forms.get(.CommitMessageForm).?;
    var options: std.ArrayList(t.CommitFlag) = .empty;
    if (app.bypass_hooks) must(options.append(a, .bypassHooks));
    if (app.signed_off_by) must(options.append(a, .signedOffBy));
    return .{
        .summary = dupe(a, message.summary orelse ""),
        .description = dupe(a, message.description orelse ""),
        .paths = includedPaths(a, app),
        .allowEmpty = app.allow_empty_commit,
        .options = options.items,
        .keepIndex = app.st().operation != null,
    };
}
