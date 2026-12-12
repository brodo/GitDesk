//! The request builders: what `prepare` makes of a call, once, from a model
//! they only read (ADR 0079). A request has
//! the type its operation names, and is allocated in the arena of the call,
//! since the model may change while the call runs.
//!
//! No executor gets it: every step of the call reads it to make the request
//! of its effect (steps/commands.zig). So a request holds the values themselves, such
//! as the name of the branch, not "the current one".

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const forms = @import("forms.zig");
const diffs = @import("diffs.zig");
const lines = @import("lines.zig");
const folds = @import("steps/folds.zig");
const templates = @import("templates.zig");
const texts = @import("texts.zig");
const arrival = @import("arrival.zig");
const outside = @import("outside.zig");
const lfs = @import("lfs.zig");
const links = @import("links.zig");
/// The model of the window a call was made in, or of no window (`core.Window`).
const Window = core.Window;
const M = core.M;
const t = core.t;
const Rt = core.Rt;
const must = uim.must;
const Always = uim.Always;

/// The request of a call of `op`. It holds what its steps need beside the
/// repository of the subject: the checked values of a form, and what the
/// call's params and payload name, as the values they stand for.
pub fn build(a: Allocator, comptime op: M.Operation, app: *const Window, call: Rt.Call(op)) Rt.Prepared(op) {
    const p = call.params;
    const request: M.OpRequestOf(op) = switch (op) {
        // A remote operation acts on the branch that is current when it is made: a fetch, on no
        // branch too. Sync Issues talks to the remote a fetch uses.
        .@"Op.Fetch", .@"Op.SyncIssues" => .{
            .branch = if (app.st().tip == .detached) null else dupe(a, app.st().branch),
        },
        .@"Op.Pull",
        .@"Op.StashAndPull",
        .@"Op.Push",
        .@"Op.ForcePush",
        .@"Op.PublishBranch",
        => .{
            .branch = dupe(a, app.st().branch),
        },

        // ---- the app and its repositories ----
        .@"Op.CompleteWelcome" => identity(a, formValues(.WelcomeConfigureGit, app)),
        .@"Op.SaveSettings" => appSettings(a, app),
        .@"Op.CreateRepository" => create: {
            const v = formValues(.CreateRepositoryDialog, app);
            const name = forms.trimmed(v.name);
            // The license names the author of git's identity, else the repository
            // (docs/adr/index.md#0120).
            const holder = if (app.shared.identity.get()) |who| (if (who.name.len != 0) who.name else name) else name;
            break :create .{
                .path = forms.inFolder(a, app.shared.home.get(), v.path, name),
                .description = text(a, v.description),
                .readme = v.readme orelse false,
                .gitIgnore = templates.gitIgnore(v.gitIgnore orelse .none),
                .license = templates.license(a, v.license orelse .none, forms.trimmed(v.year), holder),
            };
        },
        // The path typed; or Open Repository of the dialog that creates one, the folder that dialog
        // names, which holds a repository GitDesk knows.
        .@"Op.AddLocalRepository" => switch (call.action) {
            .@"dialog.submit" => .{
                .path = forms.wholePath(a, app.shared.home.get(), formValues(.AddLocalRepositoryDialog, app).path),
            },
            .@"repository.openKnown" => known: {
                const v = formValues(.CreateRepositoryDialog, app);
                break :known .{ .path = forms.inFolder(a, app.shared.home.get(), v.path, forms.trimmed(v.name)) };
            },
        },
        .@"Op.CloneRepository" => clone: {
            const v = formValues(.CloneRepositoryDialog, app);
            const source = text(a, v.source);
            const home = app.shared.home.get();
            const name = forms.cloneName(source) orelse
                return .{ .fail = .{ .name = .@"Form.Invalid", .cause = "source: " ++ forms.names_no_folder } };
            break :clone .{ .source = source, .path = forms.inFolder(a, home, v.path, name) };
        },
        .@"Op.SaveRepositorySettings" => repositorySettings(a, app, p),
        // ---- the remotes ----
        .@"Op.AddRemote" => added: {
            const v = formValues(.AddRemoteDialog, app);
            break :added .{ .remote = forms.sanitizeRef(a, v.name orelse ""), .remoteUrl = text(a, v.url) };
        },
        .@"Op.EditRemoteUrl" => .{
            .remote = dupe(a, p.remote),
            .remoteUrl = text(a, formValues(.EditRemoteUrlDialog, app).url),
        },
        .@"Op.RenameRemote" => .{
            .remote = dupe(a, p.remote),
            .name = forms.sanitizeRef(a, formValues(.RenameRemoteDialog, app).name orelse ""),
        },
        .@"Op.RemoveRemote", .@"Op.FetchRemote" => .{ .remote = dupe(a, p.remote) },
        // The folder goes to the trash through the shell, before GitDesk forgets it
        // (docs/adr/index.md#0122). A repository
        // that couldn't be opened is the one its dialog names, and its folder is not there to move
        // (docs/adr/index.md#0223). Repository › Remove… and its dialog remove the repository
        // open, whatever repository a menu over it names, as a submodule's menu names its folder.
        .@"Op.RemoveRepository" => remove: {
            const named = switch (call.action) {
                .@"repository.remove.open", .@"repository.remove.submit" => null,
                .@"dialog.submit", .@"missing.remove" => p.repository,
            };
            const repository = named orelse app.current.get() orelse
                return invalid(op, texts.no_repository);
            break :remove .{
                .repository = dupe(a, repository),
                .moveToTrash = switch (call.action) {
                    .@"repository.remove.submit" => |choice| choice.moveToTrash orelse false,
                    .@"repository.remove.open", .@"dialog.submit", .@"missing.remove" => false,
                },
            };
        },
        // The repository open (ADR 0172).
        .@"Op.SetRepositoryAlias" => .{
            .repository = dupe(a, app.current.get() orelse return invalid(op, texts.no_repository)),
            .alias = text(a, formValues(.CreateAliasDialog, app).alias),
        },
        .@"Op.RemoveAlias" => .{
            .repository = dupe(a, app.current.get() orelse return invalid(op, texts.no_repository)),
        },
        // A repository opens with the worktree it had open
        // (docs/adr/index.md#0115).
        .@"Op.SwitchRepository" => .{
            .repository = dupe(a, p.repository),
            .worktree = if (app.openWorktreeOf(p.repository)) |open| dupe(a, open) else null,
        },
        // The worktree opens in place of the current repository's folder; its own folder is no other.
        .@"Op.SwitchWorktree" => worktree: {
            const repository = app.current.get() orelse return invalid(op, texts.no_repository);
            const own = std.mem.eql(u8, p.worktree, repository);
            break :worktree .{ .repository = dupe(a, repository), .worktree = if (own) null else dupe(a, p.worktree) };
        },
        // The working tree a request from outside GitDesk came from, in the window of its
        // repository (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
        .@"Op.ArriveInWorktree" => worktree: {
            const found = app.shared.arrival.get() orelse return invalid(op, texts.nothing_arrives);
            if (outside.shownIn(found, app.current.get(), app.workTree()) != .worktree) {
                return invalid(op, texts.nothing_arrives);
            }
            break :worktree uim.typed.clone(a, outside.worktreeOf(found));
        },
        .@"Op.RemoveWorktree" => .{ .worktree = dupe(a, p.worktree) },
        .@"Op.UpdateSubmodule" => .{ .path = dupe(a, p.submodule) },
        .@"Op.RemoveSubmodule" => .{ .path = dupe(a, p.submodule) },
        .@"Op.AddSubmodule" => submodule: {
            const v = formValues(.AddSubmoduleDialog, app);
            break :submodule .{ .url = text(a, v.url), .path = text(a, v.path) };
        },
        .@"Op.AddWorktree" => worktree: {
            const v = formValues(.AddWorktreeDialog, app);
            break :worktree .{
                .path = forms.inFolder(a, app.shared.home.get(), v.path, forms.trimmed(v.name)),
                .branch = text(a, v.branch),
            };
        },
        .@"Op.OpenExternal" => return external(a, op, app, openedBy(op, call.action), p),
        .@"Op.OpenConflictExternally" => return external(a, op, app, openedBy(op, call.action), .{ .path = p.path }),
        .@"Op.OpenHelp" => return helpRequest(p),
        .@"Op.OpenInDiffTool" => return diffTool(a, app, call),
        // The address of the link clicked of the commit the history shows, or of the text of the
        // issue selected.
        .@"Op.OpenLink" => switch (call.action) {
            .@"commit.link.open" => |choice| switch (Window.linkOf(a, app, choice) orelse
                return invalid(op, "the message has no such link")) {
                .web => |url| .{ .web = dupe(a, url) },
                .issue => return invalid(op, "the link is of an issue"),
            },
            .@"issue.link.open" => |choice| .{
                .web = Window.issueLinkOf(a, app, choice) orelse return invalid(op, "the text has no such link"),
            },
        },
        // A request from outside GitDesk, as the app core reads it; one it can't read is the app's
        // error (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
        .@"Op.OpenFromOutside" => switch (call.action) {
            .@"app.openRequest" => |asked| outside.read(a, asked.url) orelse
                return invalid(op, texts.request_unread),
            .@"app.openFolder" => |handed| outside.folder(a, handed.path) orelse
                return invalid(op, texts.folder_not_absolute),
        },
        .@"Op.InstallCommandLineTool" => uim.typed.clone(
            a,
            app.shared.command_line_tool.get() orelse return invalid(op, texts.no_command_line_tool),
        ),
        // What the request asks the window to show; a branch or a commit the repository doesn't
        // have is the window's error.
        .@"Op.Arrive" => arriving: {
            const found = app.shared.arrival.get() orelse return invalid(op, texts.nothing_arrives);
            if (outside.shownIn(found, app.current.get(), app.workTree()) != .history) {
                return invalid(op, texts.nothing_arrives);
            }
            break :arriving switch (arrival.arriveRequest(a, app, found)) {
                .request => |request| request,
                .problem => |words| return cannot(op, words),
            };
        },
        .@"Op.CopyToClipboard" => .{ .text = clipboardText(a, app, call) },
        .@"Op.ExportArchive" => return archiveExport(a, app, p),
        .@"Op.SavePatch" => return patchExport(a, app, p.sha orelse return invalid(op, "no commit is named")),

        // ---- branches ----
        .@"Op.CreateBranch" => .{
            .name = forms.sanitizeRef(a, formValues(.CreateBranchDialog, app).name orelse ""),
            .from = if (p.startPoint) |start| dupe(a, start) else null,
            .parent = stackedOn(a, app, p.startPoint),
        },
        // A remote's branch checks out the local branch that tracks it, or makes one (ADR 0215).
        .@"Op.CheckoutBranch", .@"Op.StashAndCheckout" => uim.typed.clone(a, app.checkoutOf(p)),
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
        // The branch of the row's menu (ADR 0293).
        .@"Op.PinBranch", .@"Op.UnpinBranch" => .{ .branch = dupe(a, p.branch) },
        // A local branch, and another it can be stacked on, or none
        // (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
        .@"Op.SetParentBranch" => pick: {
            const pick = switch (call.action) {
                .@"branch.parent.set" => |picked| picked,
            };
            if (!forms.contains(app.st().branches, pick.branch)) {
                return invalid(op, "the repository has no such branch");
            }
            if (pick.parent) |parent| if (!app.canStackOn(pick.branch, parent)) {
                return invalid(op, "the branch can't be stacked on that one");
            };
            break :pick .{
                .branch = dupe(a, pick.branch),
                .parent = if (pick.parent) |parent| dupe(a, parent) else null,
            };
        },
        // git-flow's branches and prefixes as the sheet holds them; the prefix of support branches,
        // which it has no field for, as the repository keeps it, else git-flow's
        // (docs/adr/0300-branches-follow-a-workflow.md).
        .@"Op.SetUpGitFlow" => set: {
            const v = formValues(.GitFlowSetupDialog, app);
            const kept_support = if (app.st().gitFlow) |flow| flow.prefixes.support else null;
            break :set .{
                .production = forms.sanitizeRef(a, forms.trimmed(v.production)),
                .development = forms.sanitizeRef(a, forms.trimmed(v.development)),
                .prefixes = .{
                    .feature = dupe(a, forms.trimmed(v.feature)),
                    .bugfix = dupe(a, forms.trimmed(v.bugfix)),
                    .release = dupe(a, forms.trimmed(v.release)),
                    .hotfix = dupe(a, forms.trimmed(v.hotfix)),
                    .support = if (kept_support) |support| dupe(a, support) else (t.GitFlowPrefixes{}).support,
                    .versionTag = dupe(a, forms.trimmed(v.versionTag)),
                },
            };
        },
        // The branch of the kind, its prefix and the name the sheet holds, from its base, which
        // git-flow's key keeps and it is stacked on.
        .@"Op.StartGitFlowBranch" => started: {
            const flow = app.st().gitFlow orelse return invalid(op, "the repository is not set up for git-flow");
            const name = forms.sanitizeRef(a, formValues(.GitFlowStartDialog, app).name orelse "");
            const base = dupe(a, flow.baseOf(p.kind));
            break :started .{
                .name = must(std.mem.concat(a, u8, &.{ flow.prefixes.of(p.kind), name })),
                .from = base,
                .parent = base,
                .gitFlow = true,
            };
        },
        // The branch of the menu, else the one checked out, into the branch it finishes into; a
        // release and a hotfix tagged as the sheet names the tag, which the development branch
        // takes; deleted where the sheet's box says so.
        .@"Op.FinishGitFlowBranch" => finished: {
            const flow = app.st().gitFlow orelse return invalid(op, "the repository is not set up for git-flow");
            const branch = p.branch orelse app.st().branch;
            const kind = flow.kindOf(branch) orelse return invalid(op, "the branch has no prefix of git-flow's");
            const values = formValues(.GitFlowFinishDialog, app);
            const tag: ?t.GitFlowTag = if (kind.released()) .{
                .name = forms.sanitizeRef(a, forms.trimmed(values.tagName)),
                .message = dupe(a, values.tagMessage orelse ""),
                .into = dupe(a, flow.development),
            } else null;
            if (tag) |named| if (named.name.len == 0) return invalid(op, "the tag has no name");
            break :finished .{
                .branch = dupe(a, branch),
                .base = dupe(a, flow.finishesInto(branch)),
                .tag = tag,
                .deleteBranch = values.deleteBranch orelse true,
            };
        },
        // The branches the review picked that it lists, in its order (docs/decisions.md).
        .@"Op.DeleteBranches" => picked: {
            const picks = app.reviewPicks(a);
            const branches = must(a.alloc([]const u8, picks.len));
            for (branches, picks) |*name, tip| name.* = dupe(a, tip.branch);
            break :picked .{ .branches = branches };
        },
        .@"Op.Merge" => return merge(a, app, call),
        // The base of the rebase dialog, still open under the warning about the force push, or the
        // compared branch, whose rebase that warning confirmed.
        .@"Op.Rebase" => return rebaseOnto(a, op, app, p.stashFor orelse .rebase),
        // The base of the rebase dialog under the question, or the compared branch
        // (docs/adr/index.md#0210).
        .@"Op.StashAndRebase" => return rebaseOnto(a, op, app, p.stashFor),
        .@"Op.CherryPick" => return cherryPick(a, app, call),
        // The branch the dialog names, from HEAD, and the cherry-pick dialog's commit picked onto it.
        .@"Op.CreateBranchAndCherryPick" => made: {
            const name = forms.sanitizeRef(a, formValues(.CreateBranchDialog, app).name orelse "");
            const sha = p.sha orelse return invalid(op, "no commit to pick is named");
            const shas = must(a.dupe([]const u8, &.{dupe(a, sha)}));
            const create: t.CreateBranchRequest = .{ .name = name, .parent = stackedOn(a, app, null) };
            break :made .{ .create = create, .pick = .{ .shas = shas, .branch = name } };
        },
        .@"Op.ResolveConflictedFile" => .{
            .path = dupe(a, p.path),
            .choice = switch (call.action) {
                .@"conflict.useHead" => .head,
                .@"conflict.useIncoming" => .incoming,
                .@"conflict.undo" => .undo,
            },
        },
        // A file both sides changed or added: git asks on a terminal of one a side deleted, and
        // hands no tool (docs/decisions.md).
        .@"Op.OpenInMergeTool" => merge: {
            const program = app.shared.settings.mergeTool orelse return invalid(op, "the settings name no merge tool");
            const conflict = app.conflictOf(p.path) orelse return invalid(op, "the file is not conflicted");
            if (!conflict.mergeable()) return invalid(op, "a side deleted the file");
            const tool = compareTool(a, app, .mergeTool, program) orelse return invalid(op, notAdded(a, program));
            break :merge .{ .tool = tool, .path = dupe(a, p.path) };
        },

        // ---- the working tree and commits ----
        .@"Op.LoadDiff" => return loadDiff(a, app, call),
        // Picking a branch compares it; clearing the comparison reads nothing. The field sends the
        // name typed into it: one the comparison doesn't list, every branch but the current, is
        // none to compare with, and the route of `Input.Invalid` is quiet.
        .@"Op.LoadCompare" => .{ .branch = switch (call.action) {
            .@"compare.branch.select" => picked: {
                const branch = p.branch orelse return invalid(op, "no branch is picked");
                const s = app.st();
                if (!forms.contains(s.branches, branch) or core.eql(branch, s.branch))
                    return invalid(op, "no other branch has the name typed");
                break :picked dupe(a, branch);
            },
            .@"compare.clear" => null,
        } },
        // A branch of the dialog's list: one the status doesn't hold, or the current one, is none
        // to merge, and the route of every error is quiet.
        .@"Op.PreviewMerge" => preview: {
            const branch = switch (call.action) {
                .@"dialog.branch.select" => |picked| picked.branch,
            };
            const s = app.st();
            if (!forms.contains(s.branches, branch) or core.eql(branch, s.branch))
                return invalid(op, "no other branch has the name picked");
            break :preview .{ .branch = dupe(a, branch) };
        },
        // The layout it names, or hidden white space the other way round.
        .@"Op.SaveDiffSettings" => .{
            .layout = p.layout orelse app.shared.layout,
            .hideWhitespace = if (p.layout == null) !app.shared.hide_whitespace else app.shared.hide_whitespace,
            .imageCompare = app.shared.image_compare,
        },
        // The tab it names, beside how diffs are shown, which the saved state keeps with it.
        .@"Op.CompareImages" => .{
            .layout = app.shared.layout,
            .hideWhitespace = app.shared.hide_whitespace,
            .imageCompare = call.action.@"diff.image.compare".compare,
        },
        // The order it names, or the graph shown the other way round.
        .@"Op.SaveHistoryOptions" => .{
            .graph = if (p.order == null) !app.shared.history_options.graph else app.shared.history_options.graph,
            .order = p.order orelse app.shared.history_options.order,
        },
        // Rows of the diff shown, or the hunk that holds the row `from`.
        .@"Op.DiscardChanges" => discard: {
            // No file named is every change.
            const path = p.path orelse break :discard .all;
            const whole_file: t.DiscardRequest = .{
                .file = .{ .path = dupe(a, path), .committed = committed(app, path) },
            };
            const from = p.from orelse break :discard whole_file;
            const diff = shownLines(app, path) orelse return invalid(op, "the lines of the file are not shown");
            const to = p.to orelse from;
            if (to > diffs.rowCount(diff.hunks)) return invalid(op, "the diff has no such rows");
            const picked = lines.pickedRows(a, diff.hunks, from, to, p.wholeHunk == true) orelse
                return invalid(op, "no changed line is picked");
            // Every changed line of the file: the file is discarded whole.
            if (lines.inclusionOfAll(a, diff.hunks, picked) == .all) break :discard whole_file;
            // The lines are those of the diff shown, which a diff read again replaces: copies.
            const hunks = uim.typed.clone(a, lines.discardPatch(a, diff.hunks, picked));
            // Some changed lines are picked and not all: the patch takes lines back.
            Always.at(.discard_of_some_lines_takes_lines_back, hunks.len != 0);
            break :discard .{ .lines = .{ .path = dupe(a, path), .hunks = hunks } };
        },
        .@"Op.UpdatePartialSelection" => return toggled(app, call),
        .@"Op.SelectDiffText" => return textSelected(a, app, call),
        // What names an issue, a milestone or a label is one of the issues read
        // (docs/adr/0286-issues-are-an-area-of-the-window.md).
        .@"Op.ShowIssues" => return Window.issuesShowable(a, app, call),
        .@"Op.SelectIssue" => return app.issueSelectable(call),
        // What names an entry of the reflog is one of the reflog read.
        .@"Op.ResetToEntry" => return Window.resetToEntryRequest(a, app, call),
        .@"Op.ReadIssueCommits" => return Window.issueCommitsRequest(a, app, call),
        .@"Op.ShowCommit" => return Window.commitShown(a, app, call),
        // The tree of the area Files, and a file of it the tree read holds.
        .@"Op.ShowFiles" => Window.filesShown(a, app, call),
        .@"Op.ShowFile" => return Window.treeFileRequest(a, app, call),
        .@"Op.FilterIssues" => return app.issuesFilterable(call),
        .@"Op.CreateIssue" => Window.newIssue(a, app),
        .@"Op.EditIssueText" => return app.issueTextEditable(call),
        .@"Op.EditIssue" => return Window.issueEdit(a, app, call),
        .@"Op.CommentOnIssue" => return Window.commentRequest(a, app),
        .@"Op.CloseIssue" => return Window.stateRequest(a, op, app, .closed),
        .@"Op.ReopenIssue" => return Window.stateRequest(a, op, app, .open),
        // A row of the dialog Edit Columns is one of its list, and the states it holds are written.
        .@"Op.EditColumns" => return app.columnsEditable(call),
        .@"Op.EditWorkflowStates" => Window.workflowStatesEdit(a, app),
        .@"Op.IgnorePath" => ignore: {
            const file: t.Path = .{ .path = p.path };
            break :ignore .{ .pattern = switch (call.action) {
                .@"changes.file.ignoreExtension" => must(a.print("*{s}", .{
                    file.extension() orelse return invalid(op, "path has no extension"),
                })),
                .@"changes.file.ignore" => dupe(a, file.path),
            } };
        },
        // The file's pattern, or its extension's, untracked where `.gitattributes` tracks it so.
        .@"Op.TrackWithLfs" => track: {
            const file: t.Path = .{ .path = p.path };
            const pattern = switch (call.action) {
                .@"changes.file.lfsExtension" => lfs.extensionPattern(a, file.extension() orelse
                    return invalid(op, "path has no extension")),
                .@"changes.file.lfs" => lfs.pattern(a, file.path),
            };
            break :track .{
                .pattern = pattern,
                .file = if (call.action == .@"changes.file.lfs") dupe(a, file.path) else null,
                .untrack = lfs.tracked(app.st().lfsPatterns, pattern),
            };
        },
        .@"Op.Commit" => closing(a, app, commit(a, app)),
        .@"Op.AmendCommit" => commit(a, app),
        // The changes included, as a commit of them takes them, folded into the commit named: a
        // squash with the form's message where it has a summary, a fixup with none of its own.
        .@"Op.CommitFixup" => fixup: {
            if (!app.rewritable(p.sha)) return invalid(op, "the commit can't be written again");
            const how: t.FixupKind = switch (call.action) {
                .@"commit.createFixup" => .fixup,
                .@"commit.createSquash" => .squash,
            };
            var request = commit(a, app);
            if (how == .fixup or forms.trimmed(request.summary).len == 0) {
                request.summary = "";
                request.description = "";
            }
            request.fixup = .{ .how = how, .sha = dupe(a, p.sha) };
            break :fixup request;
        },
        // The `fixup!` and `squash!` commits of the loaded commits of the current branch, each
        // folded into the commit it names.
        .@"Op.Autosquash", .@"Op.StashAndAutosquash" => autosquash: {
            const found = Window.autosquashFolds(a, app);
            if (found.len == 0) return invalid(op, "the branch has no fixup or squash commit to fold in");
            break :autosquash .{ .folds = found };
        },
        // The branch of a branch's menu, else the current one, and those under it, each onto its
        // parent, the lowest first; the branch checked out before is checked out again after it
        // (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
        .@"Op.Restack", .@"Op.StashAndRestack" => restack: {
            const s = app.st();
            const branch = p.branch orelse s.branch;
            const line = app.restackLine(a, branch);
            if (line.len == 0) return invalid(op, "the branch is stacked on no other");
            const steps = must(a.alloc(t.RestackStep, line.len));
            for (steps, line) |*step, of| step.* = .{
                .branch = dupe(a, of.branch),
                .parent = dupe(a, of.parent),
                .base = if (of.base) |base| dupe(a, base) else null,
            };
            const back = s.tip == .branch and !std.mem.eql(u8, s.branch, branch);
            break :restack .{ .steps = steps, .back = if (back) dupe(a, s.branch) else null };
        },
        .@"Op.StashAll" => .{ .paths = if (p.stashPath) |path|
            must(a.dupe([]const u8, &.{dupe(a, path)}))
        else if (p.stashChecked == true)
            checkedPaths(a, app) orelse return invalid(op, "no changed file is checked")
        else
            null },
        .@"Op.RestoreStashFile" => .{
            .path = dupe(a, p.path orelse return invalid(op, "no file of the stash is named")),
        },
        .@"Op.CreatePatch" => return changesPatch(a, app),
        .@"Op.ApplyPatch" => .{ .kind = .patch, .title = M.texts.apply_patch, .prompt = M.texts.apply_button },
        // The commit before the last is where the branch goes back to, and a branch of one commit
        // to none; its message goes into the form.
        .@"Op.UndoCommit" => undo: {
            const s = app.st();
            if (s.totalCommits == 0 or s.commits.len == 0) return cannot(op, "there is no commit to undo");
            const head = s.commits[0];
            break :undo .{
                .message = dupe(a, head.summary),
                .description = dupe(a, head.description orelse ""),
                .first = if (s.totalCommits == 1) dupe(a, head.sha) else null,
            };
        },
        .@"Op.ResetToCommit", .@"Op.CheckoutCommit", .@"Op.RevertCommit" => .{ .sha = dupe(a, p.sha) },
        // The commit of the revert git refused, which the question to stash holds.
        .@"Op.StashAndRevert" => .{ .sha = dupe(a, p.sha orelse return invalid(op, "no commit to revert is named")) },
        .@"Op.ReorderCommits" => switch (call.action) {
            .@"commit.drag" => |drag| .{
                .shas = uim.typed.clone(a, p.shas orelse drag.shas),
                .before = switch (drag.dropTarget) {
                    .commitList => |place| if (place.sha) |sha| dupe(a, sha) else null,
                    .commit, .branch => return invalid(op, "the commits were not dropped into the list"),
                },
            },
            // The commits moved by the keyboard, to the place the app core holds (ADR 0184).
            .@"reorder.drop" => .{
                .shas = uim.typed.clone(a, app.moved() orelse return invalid(op, "no commits are moved")),
                .before = if (app.placeBefore()) |sha| dupe(a, sha) else null,
            },
            // What the drag that the warning of a force push confirmed dropped, else the commits
            // moved by the keyboard.
            .@"dialog.submit" => return reorder(a, op, app, p),
        },
        // The commits the drag dropped, on the commit it dropped them on, with the message of the
        // squash dialog.
        .@"Op.SquashCommits", .@"Op.StashAndSquash" => squash(
            a,
            app,
            p.shas orelse return invalid(op, "no commits were dropped"),
            switch (p.dropTarget orelse return invalid(op, "the commits were not dropped on a commit")) {
                .commit => |target| target.sha,
                .commitList, .branch => return invalid(op, "the commits were not dropped on a commit"),
            },
        ) orelse return invalid(op, "the squash has no message"),
        // What the drag that asked dropped, else the commits moved by the keyboard (ADR 0210).
        .@"Op.StashAndReorder" => return reorder(a, op, app, p),
        // The commit of the dialog that edits its message, with the message it holds.
        .@"Op.EditCommitMessage", .@"Op.StashAndEditMessage" => edit: {
            const message = app.forms.get(.EditCommitMessageDialog) orelse
                return invalid(op, "no message is edited");
            if (forms.trimmed(message.summary).len == 0) return invalid(op, "the message has no summary");
            break :edit .{
                .sha = dupe(a, p.sha orelse return invalid(op, "no commit is named")),
                .summary = dupe(a, message.summary orelse ""),
                .description = dupe(a, message.description orelse ""),
            };
        },
        .@"Op.CreateTag" => .{
            .name = forms.sanitizeRef(a, formValues(.CreateTagDialog, app).name orelse ""),
            .sha = dupe(a, p.sha),
        },
        // The one tag named, or every tag of the commit.
        .@"Op.DeleteTag" => tags: {
            const tagged = app.tagsOf(p.sha);
            if (tagged.len == 0) return invalid(op, "the commit has no tag");
            const all = uim.typed.clone(a, tagged);
            const one = p.tag orelse break :tags .{ .tags = all };
            if (!forms.contains(all, one)) return invalid(op, "the commit has no such tag");
            break :tags .{ .tags = uim.typed.clone(a, @as([]const []const u8, &.{one})) };
        },
        // The next page of the history of the newest commit loaded starts where the loaded commits
        // end. The first page comes with the status: a branch without a commit has no next one.
        // The history of HEAD, or of the branch the sidebar selected where it is not checked out.
        // Of a search, the next page of the commits it found, read from where it started.
        .@"Op.LoadHistory" => page: {
            const loaded = app.pagedList().get() orelse &.{};
            if (loaded.len == 0) return invalid(op, "no history is loaded to continue");
            const search = app.history.search;
            const page: t.HistoryPage = .{
                .from = dupe(a, search.from.get() orelse loaded[0].sha),
                .offset = @intCast(loaded.len),
                .limit = t.page_size,
                .search = if (search.text.get()) |searched| dupe(a, searched) else null,
                .file = if (search.file.get()) |path| dupe(a, path) else null,
                .author = if (search.author.get()) |email| dupe(a, email) else null,
                .order = app.pagedOrder(),
            };
            // The page asked for is one the model takes, should nothing change before it arrives.
            Always.at(.page_asked_is_one_taken, folds.wanted(app, op, page));
            break :page page;
        },
        // The first page of a branch, by its full ref, so a tag of its name is not read
        // (docs/adr/index.md#0215).
        .@"Op.ShowBranch" => page: {
            const shown = core.BranchOf.shownBy(call.action);
            const known = if (shown.remote) |remote|
                app.remoteBranchOf(remote, shown.branch) != null
            else
                forms.contains(app.st().branches, shown.branch);
            if (!known) return invalid(op, "the repository has no such branch");
            break :page .{
                .from = shown.ref(a),
                .offset = 0,
                .limit = t.page_size,
                .order = app.shared.history_options.order,
            };
        },
        // The first page of the commits found by the text typed, of the history listed: from the
        // newest commit loaded of it, or the full ref of a branch whose first page loads; from
        // nothing for a history without a commit, or without a text, which read nothing. Of the
        // file whose history is shown, its commits the text finds, or all of them without one; so
        // of the person whose commits are shown.
        .@"Op.SearchHistory" => .{
            .from = if (app.searchFrom(a)) |from| dupe(a, from) else "",
            .offset = 0,
            .limit = t.page_size,
            .search = if (core.Window.searchedBy(call.action.@"history.search".search)) |searched|
                dupe(a, searched)
            else
                null,
            .file = if (app.fileHistory()) |path| dupe(a, path) else null,
            .author = if (app.authorHistory()) |email| dupe(a, email) else null,
        },
        .@"Op.ShowFileHistory" => return fileHistoryPage(a, app, call),
        .@"Op.ShowAuthorHistory" => return authorHistoryPage(a, app, call),
        // The app core builds it of every window (`App.prepare`).
        .@"Op.SaveWindows" => comptime unreachable,
        // An operation whose request has no type; one that has a type and no builder doesn't compile.
        else => {},
    };
    return .{ .request = request };
}

/// The first page of a file's history: of the file `file.history` is given, from the newest commit
/// of the history listed where the history asks, of HEAD's where the changes do, from nothing for a
/// history without a commit, which reads nothing. Show All Commits asks for the search's text over
/// the whole history listed again, or for nothing without one: the history lists its commits.
fn fileHistoryPage(
    a: Allocator,
    app: *const Window,
    call: Rt.Call(.@"Op.ShowFileHistory"),
) Rt.Prepared(.@"Op.ShowFileHistory") {
    const op = .@"Op.ShowFileHistory";
    switch (call.action) {
        .@"fileHistory.end" => {
            const typed = app.searchText();
            const author = app.authorHistory();
            const from = if (typed != null or author != null) app.searchFrom(a) else null;
            return .{ .request = .{
                .from = if (from) |sha| dupe(a, sha) else "",
                .offset = 0,
                .limit = t.page_size,
                .search = if (typed) |searched| dupe(a, searched) else null,
                .author = if (author) |email| dupe(a, email) else null,
            } };
        },
        .@"file.history" => {},
    }
    const path = call.params.path orelse return invalid(op, "no file is named");
    const head = app.loadedCommits();
    const in_history = core.Window.madeInHistory(call.stack);
    const from = if (in_history) app.searchFrom(a) else if (head.len != 0) head[0].sha else null;
    return .{ .request = .{
        .from = if (from) |sha| dupe(a, sha) else "",
        .offset = 0,
        .limit = t.page_size,
        .file = dupe(a, path),
        .author = if (in_history) if (app.authorHistory()) |email| dupe(a, email) else null else null,
    } };
}

/// The first page of one person's commits: of the history listed, with the search's text and of
/// the file whose history is shown, where the history asks; of HEAD's from another area; from
/// nothing for a history without a commit, which reads nothing. Show Everyone's Commits asks for
/// the search's text and the file's history over every author's commits again, or for nothing
/// without them: the history lists its commits.
fn authorHistoryPage(
    a: Allocator,
    app: *const Window,
    call: Rt.Call(.@"Op.ShowAuthorHistory"),
) Rt.Prepared(.@"Op.ShowAuthorHistory") {
    const op = .@"Op.ShowAuthorHistory";
    const typed = app.searchText();
    const file = app.fileHistory();
    switch (call.action) {
        .@"history.author.clear" => {
            const from = if (typed != null or file != null) app.searchFrom(a) else null;
            return .{ .request = .{
                .from = if (from) |sha| dupe(a, sha) else "",
                .offset = 0,
                .limit = t.page_size,
                .search = if (typed) |searched| dupe(a, searched) else null,
                .file = if (file) |path| dupe(a, path) else null,
            } };
        },
        .@"history.author" => |chosen| {
            const email = core.Window.authorAsked(chosen.author) orelse return invalid(op, "no person is named");
            const head = app.loadedCommits();
            const in_history = core.Window.madeInHistory(call.stack);
            const from = if (in_history) app.searchFrom(a) else if (head.len != 0) head[0].sha else null;
            return .{ .request = .{
                .from = if (from) |sha| dupe(a, sha) else "",
                .offset = 0,
                .limit = t.page_size,
                .search = if (in_history) if (typed) |searched| dupe(a, searched) else null else null,
                .file = if (in_history) if (file) |path| dupe(a, path) else null else null,
                .author = dupe(a, email),
            } };
        },
    }
}

/// The call can't be made into a request: what it names is not there.
fn invalid(comptime op: M.Operation, cause: []const u8) Rt.Prepared(op) {
    return .{ .fail = .{ .name = .@"Input.Invalid", .cause = cause } };
}

/// The dialog under the call holds no branch: its form is not valid, as its field says.
fn noBranch(comptime op: M.Operation) Rt.Prepared(op) {
    return .{ .fail = .{ .name = .@"Form.Invalid", .cause = "branch: " ++ forms.choose_branch } };
}

/// The call asks for what git can't do here: it fails before any step.
fn cannot(comptime op: M.Operation, cause: []const u8) Rt.Prepared(op) {
    return .{ .fail = .{ .name = .@"Git.Failed", .cause = cause } };
}

/// Whether the last commit has the file at `path`, as the status the model
/// holds says: a new file, untracked or added, is in none.
/// The parent of a branch made at `start`, or at HEAD without one: the branch checked out, where
/// the new branch is based on it; none for a commit, a detached HEAD or a branch without a commit
/// (docs/adr/0299-a-branch-is-stacked-on-its-parent.md).
fn stackedOn(a: Allocator, app: *const Window, start: ?[]const u8) ?[]const u8 {
    const s = app.st();
    if (start != null or s.tip != .branch or s.branch.len == 0) return null;
    return dupe(a, s.branch);
}

fn committed(app: *const Window, path: []const u8) bool {
    const s = app.st();
    if (s.totalCommits == 0) return false;
    for (s.changes) |change| if (core.eql(change.path, path)) return change.kind.seen() != .new;
    return true;
}

fn identity(a: Allocator, values: t.IdentityFields) t.Identity {
    return .{ .name = text(a, values.name), .email = text(a, values.email) };
}

/// What of the app's settings waits to be saved, each value as it was applied, checked and as git
/// takes it: the identity, the branch a new repository starts on and the signing, each where it
/// waits, and the
/// settings the core keeps with what waits of them over those saved, the commit templates among
/// them, the parts of the sidebar View shows and the pane shown, where any of them waits. A call
/// that replaced one in flight writes what that one would have, as what waits waits until a call
/// that wrote it is done
/// (docs/adr/0260-the-settings-apply-a-change-at-once-in-a-pane-per-region.md).
fn appSettings(a: Allocator, app: *const Window) t.AppSettingsRequest {
    const shared = app.shared;
    const v: t.AppSettingsFields = shared.pending.get() orelse .{};
    const keys = if (shared.signing_keys.get()) |found| found.keys else &.{};
    var out: t.AppSettingsRequest = .{
        .name = if (v.name) |name| dupe(a, name) else null,
        .email = if (v.email) |email| dupe(a, email) else null,
        .defaultBranch = if (v.defaultBranch) |branch| dupe(a, branch) else null,
        .signCommits = v.signCommits,
        .signTags = v.signTags,
        .signingKey = if (v.signingKey) |choice| .{
            .key = uim.typed.clone(a, forms.keyOf(choice, keys, shared.globalSigning().key)),
        } else null,
        .allowedSigners = if (v.allowedSigners) |path| dupe(a, path) else null,
        // The groups of the repositories, which the saved state keeps beside the settings (ADR 0296).
        .repositoryGroups = if (shared.pending_groups.get()) |groups|
            .{ .groups = uim.typed.clone(a, groups) }
        else
            null,
    };
    const commit_templates = shared.pending_templates.get();
    const custom_tools = shared.pending_tools.get();
    var waits = shared.pane_waits or shared.sections_wait or commit_templates != null or custom_tools != null or
        v.branchSwitchBehavior != null;
    inline for (forms.ProgramKind.all) |kind| waits = waits or @field(v, @tagName(kind)) != null;
    inline for (@typeInfo(t.StatePrompts).@"struct".field_names) |name| waits = waits or @field(v, name) != null;
    if (!waits) return out;
    var settings = uim.typed.clone(a, shared.liveSettings());
    settings.pane = shared.pane;
    if (commit_templates) |list| settings.commitTemplates = uim.typed.clone(a, list);
    if (custom_tools) |list| settings.customTools = uim.typed.clone(a, list);
    if (v.branchSwitchBehavior) |behavior| settings.branchSwitchBehavior = behavior;
    inline for (@typeInfo(t.StatePrompts).@"struct".field_names) |name| {
        if (@field(v, name)) |on| @field(settings.prompts, name) = on;
    }
    // A program chosen is kept with its name: the one that was found, else the one the settings
    // name (docs/adr/index.md#0207).
    const found = shared.found();
    inline for (forms.ProgramKind.all) |kind| {
        if (@field(v, @tagName(kind))) |choice| @field(settings, @tagName(kind)) = switch (choice) {
            .default => null,
            .program => |id| if (forms.programOf(found, shared.settings, kind, id)) |program|
                uim.typed.clone(a, program)
            else
                @field(settings, @tagName(kind)),
        };
    }
    out.settings = settings;
    return out;
}

/// What the repository settings change: what the form holds that differs from what was read when
/// they opened, and the branch to publish where they were opened to give the repository a remote
/// (docs/adr/index.md#0121).
fn repositorySettings(a: Allocator, app: *const Window, p: t.RepositorySettingsParams) t.RepositorySettingsRequest {
    const v = formValues(.RepositorySettingsDialog, app);
    const read: t.RepositorySettings = app.repository_settings.get() orelse .{};
    const url = text(a, v.remoteUrl);
    const had = read.remoteUrl;
    var out: t.RepositorySettingsRequest = .{};
    if (url.len == 0) {
        out.removeRemote = had != null;
    } else if (had == null or !core.eql(had.?, url)) out.remoteUrl = url;
    if (v.ignored) |ignored| if (!core.eql(ignored, read.ignored)) {
        out.ignored = dupe(a, ignored);
    };
    // A local config writes its name and email, and its signing, where each differs from what the
    // form opened with: the repository's own, else the global config's, which it doesn't write.
    // Its name and email are written as it is picked, as GitHub Desktop does, unless the form
    // opened on a local config for a signing of the repository's own.
    const shared = app.shared;
    const local = v.gitConfig == .local;
    const was_identity = read.identity orelse if (read.signing != null) shared.identity.get() else null;
    const now_identity: ?t.Identity = if (local) identity(a, .{ .name = v.name, .email = v.email }) else null;
    const same_identity = if (now_identity) |now| (if (was_identity) |was| core.eql(now.name, was.name) and
        core.eql(now.email, was.email) else false) else read.identity == null;
    if (!same_identity) out.localConfig = .{ .identity = now_identity };
    const was_signing: t.Signing = read.signing orelse shared.globalSigning();
    const keys = if (shared.signing_keys.get()) |found| found.keys else &.{};
    const named = if (read.signing) |signing| signing.key else shared.globalSigning().key;
    const allowed = text(a, v.allowedSigners);
    const now_signing: ?t.Signing = if (local) .{
        .commits = v.signCommits orelse false,
        .tags = v.signTags orelse false,
        .key = uim.typed.clone(a, forms.keyOf(v.signingKey orelse .default, keys, named)),
        .allowedSigners = if (allowed.len == 0) null else allowed,
    } else null;
    const same_signing = if (now_signing) |now| sameSigning(now, was_signing) else read.signing == null;
    if (!same_signing) out.localSigning = .{ .signing = now_signing };
    // The current branch, while it is one the remote doesn't have, once a remote is set.
    const s = app.st();
    const publishes = p.publishBranch == true and url.len != 0 and
        forms.contains(s.branches, s.branch) and !forms.contains(s.published, s.branch);
    if (publishes) out.publish = dupe(a, s.branch);
    return out;
}

/// Whether two configs sign alike: the same of commits and of tags, with the same file of the
/// allowed signers or none, and the same key or none.
fn sameSigning(one: t.Signing, other: t.Signing) bool {
    if (one.commits != other.commits or one.tags != other.tags) return false;
    if (!core.eql(one.allowedSigners orelse "", other.allowedSigners orelse "")) return false;
    const key = one.key orelse return other.key == null;
    const was = other.key orelse return false;
    return key.format == was.format and core.eql(key.id, was.id);
}

/// The commits to pick and the branch to pick them onto: what the dialog
/// holds, or what a drag dropped on a branch.
fn cherryPick(a: Allocator, app: *const Window, call: Rt.Call(.@"Op.CherryPick")) Rt.Prepared(.@"Op.CherryPick") {
    const op = .@"Op.CherryPick";
    const p = call.params;
    const branch = switch (call.action) {
        .@"dialog.submit" => formValues(.CherryPickDialog, app).branch orelse return noBranch(op),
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

/// The repository of GitDesk on the web, which is its help.
const repository_page = "https://github.com/brodo/GitDesk";

/// The page of the web `topic` opens: the repository, and its issues to report one.
fn helpPage(topic: t.HelpTopic) []const u8 {
    return switch (topic) {
        .userGuides => repository_page,
        .reportIssue => repository_page ++ "/issues",
    };
}

/// The request of `Op.OpenHelp`: the address of the page of the topic.
fn helpRequest(p: t.HelpOpen) Rt.Prepared(.@"Op.OpenHelp") {
    return .{ .request = .{ .web = helpPage(p.topic) } };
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
            .@"worktree.showInFinder" => .{ .target = .fileManager },
            .@"file.openInEditor" => .{ .target = .editor, .file = true },
            .@"file.reveal" => .{ .target = .fileManager, .file = true },
            .@"file.openDefault" => .{ .target = .defaultProgram, .file = true },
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

/// The file of the call compared in the diff tool the settings name: of the changes, a change of
/// the working tree, and of the history, a file of the commits selected, as the diff of each shows
/// it; one the view no longer lists is refused (docs/decisions.md).
fn diffTool(a: Allocator, app: *const Window, call: Rt.Call(.@"Op.OpenInDiffTool")) Rt.Prepared(.@"Op.OpenInDiffTool") {
    const op = .@"Op.OpenInDiffTool";
    const program = app.shared.settings.diffTool orelse return invalid(op, "the settings name no diff tool");
    const tool = compareTool(a, app, .diffTool, program) orelse return invalid(op, notAdded(a, program));
    const path = call.params.path orelse return invalid(op, "no file is named");
    const view = call.view orelse return invalid(op, "no view names the file");
    const of_commit = switch (view) {
        .ChangesView, .ChangedFileContextMenu => false,
        .HistoryView, .CommittedFileContextMenu => true,
        // The gutter's menu is over the diff shown.
        .DiffGutterContextMenu => switch (app.diffShownOf() orelse return invalid(op, "no diff is shown")) {
            .working => false,
            .commit => true,
            .stash => return invalid(op, "a file of the stash has nothing to be compared with"),
        },
        else => return invalid(op, "the view shows no file to compare"),
    };
    const of: t.DiffToolOf = switch (of_commit) {
        false => working: {
            if (!app.isChanged(path)) return invalid(op, "the file is no change");
            break :working .{ .working = .{ .path = dupe(a, path) } };
        },
        true => commit: {
            if (!app.listsCommitFile(path)) return invalid(op, "the history lists no such file");
            const shas = app.selection.commits.get() orelse return invalid(op, "no commit is selected");
            break :commit .{ .commit = .{ .shas = uim.typed.clone(a, shas), .path = dupe(a, path) } };
        },
    };
    return .{ .request = .{ .tool = tool, .of = of } };
}

/// The tool `program` of `kind` the settings name, as the executor is handed it: one the person
/// added by its command, else one GitDesk knows by its id. Null for one the person added that is
/// gone from the sheet Custom Tools, or has no command of the kind any more
/// (docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md).
fn compareTool(a: Allocator, app: *const Window, kind: forms.ProgramKind, program: t.Program) ?t.CompareTool {
    if (forms.customOf(app.shared.found(), kind, program.id)) |tool| return .{ .custom = .{
        .name = dupe(a, tool.name),
        .cmd = dupe(a, forms.commandOf(tool, kind).?),
        .trustsExitCode = tool.trustsExitCode,
    } };
    if (forms.isCustomId(program.id)) return null;
    return .{ .known = dupe(a, program.id) };
}

/// Why a tool the person added can't open: it is no longer one, as a tool uninstalled is not found.
fn notAdded(a: Allocator, program: t.Program) []const u8 {
    return must(a.print("{s} was not found: it is not among the custom tools", .{program.name}));
}

/// The request that opens `opened`. It names what is opened and carries
/// the values it needs; the executor knows where it is
/// (docs/adr/index.md#0040).
fn external(
    a: Allocator,
    comptime op: M.Operation,
    app: *const Window,
    opened: Opened,
    p: t.OpenExternalParams,
) Rt.Prepared(op) {
    switch (opened.target) {
        // A page of the web is the help's, which `Op.OpenHelp` opens (`helpRequest`), or a link's,
        // which `Op.OpenLink` opens.
        .web => unreachable,
        // The editor and the terminal are those the settings name as the call starts
        // (docs/adr/index.md#0207).
        .gitConfig => return .{ .request = .{ .gitConfig = .{
            .paths = gitConfigPaths(a, app.shared.home.get(), app.shared.config_home.get()),
            .program = programId(a, app, .editor),
        } } },
        inline .editor, .terminal, .fileManager, .defaultProgram, .chooser => |target| {
            // The worktree the params name, else the working tree that is open.
            const repository = p.worktree orelse app.workTree() orelse
                return invalid(op, texts.no_repository);
            const path = if (opened.file)
                must(a.print("{s}/{s}", .{ repository, p.path orelse return invalid(op, "no file is named") }))
            else
                dupe(a, repository);
            const value = switch (target) {
                .editor, .terminal => t.OpenIn{
                    .path = path,
                    .program = programId(a, app, @field(forms.ProgramKind, @tagName(target))),
                },
                else => path,
            };
            return .{ .request = @unionInit(t.OpenRequest, @tagName(target), value) };
        },
    }
}

/// The files of git's global config, where git run with the `HOME` and the `XDG_CONFIG_HOME` the
/// settings name for it looks, in its order: `.gitconfig` in the home, then `git/config` in the
/// XDG config folder, `.config` in the home where they name none. Git writes the first, unless
/// only the second is there. None without a home.
fn gitConfigPaths(a: Allocator, home: ?[]const u8, config_home: ?[]const u8) []const []const u8 {
    const folder = home orelse return &.{};
    const xdg = if (config_home) |base|
        must(a.print("{s}/git/config", .{base}))
    else
        must(a.print("{s}/.config/git/config", .{folder}));
    return must(a.dupe([]const u8, &.{ must(a.print("{s}/.gitconfig", .{folder})), xdg }));
}

test gitConfigPaths {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqual(0, gitConfigPaths(a, null, "/x").len);
    const classic = gitConfigPaths(a, "/home/ada", null);
    try std.testing.expectEqualStrings("/home/ada/.gitconfig", classic[0]);
    try std.testing.expectEqualStrings("/home/ada/.config/git/config", classic[1]);
    const xdg = gitConfigPaths(a, "/home/ada", "/cfg");
    try std.testing.expectEqualStrings("/home/ada/.gitconfig", xdg[0]);
    try std.testing.expectEqualStrings("/cfg/git/config", xdg[1]);
}

/// The id of the program of `kind` the settings name; null for the default.
fn programId(a: Allocator, app: *const Window, comptime kind: forms.ProgramKind) ?[]const u8 {
    const program = forms.named(app.shared.settings, kind) orelse return null;
    return dupe(a, program.id);
}

/// What a copy action puts on the clipboard.
fn clipboardText(a: Allocator, app: *const Window, call: Rt.Call(.@"Op.CopyToClipboard")) []const u8 {
    const p = call.params;
    // A repository is named as the list names it; its path and a file's are of the working tree open.
    const repository = app.current.get() orelse "";
    const tree = app.workTree() orelse "";
    return dupe(a, switch (call.action) {
        .@"repository.copyName" => app.repositoryName(repository),
        .@"repository.copyPath" => tree,
        // A remote's branch, of its row's menu, by its remote and its name: `origin/feature`.
        .@"branch.copyName" => if (p.branch) |branch|
            (core.BranchOf{ .branch = branch, .remote = p.remote }).name(a)
        else
            app.st().branch,
        .@"commit.copySha" => p.sha orelse "",
        // The tags of the commit the menu names, or the menu bar's item is given.
        .@"commit.copyTag" => if (if (p.sha) |sha| app.commitOf(sha) else null) |tagged|
            must(std.mem.join(a, ", ", tagged.tags))
        else
            "",
        .@"file.copyPath" => must(a.print("{s}/{s}", .{ tree, p.path orelse "" })),
        .@"file.copyRelativePath" => p.path orelse "",
        // The action is offered while text of the diff shown is selected.
        .@"diff.copy" => diffs.selectedText(a, app.shownHunks(), app.diffText().?, app.shared.layout == .words),
    });
}

/// The files Export as ZIP… writes: those of the tag its item carries, else of the branch of the
/// menu, else of the commit, each by its full name; the file proposed is named by the tag, the
/// branch or the commit's short SHA.
fn archiveExport(a: Allocator, app: *const Window, p: t.ExportParams) Rt.Prepared(.@"Op.ExportArchive") {
    const op = .@"Op.ExportArchive";
    const rev: []const u8, const what: []const u8 = if (p.tag) |tag|
        .{ must(a.print("refs/tags/{s}", .{tag})), tag }
    else if (p.branch) |branch|
        .{ must(a.print("refs/heads/{s}", .{branch})), branch }
    else if (p.sha) |sha|
        .{ dupe(a, sha), texts.shortSha(sha) }
    else
        return invalid(op, "nothing to export is named");
    const repository = app.current.get() orelse return invalid(op, texts.no_repository);
    return .{ .request = .{ .rev = rev, .save = .{
        .name = texts.savedName(a, forms.lastPart(repository), what, .zip),
        .kind = .zip,
        .title = M.texts.export_as_zip,
        .prompt = M.texts.export_button,
    } } };
}

/// The commits Save as Patch… writes, the oldest first: those selected, where the menu's commit
/// `sha` is one of them, else that one, without merges, of which git writes no patch. The file
/// proposed is named by the short SHA of the one, or of the oldest and the newest.
fn patchExport(a: Allocator, app: *const Window, sha: []const u8) Rt.Prepared(.@"Op.SavePatch") {
    const op = .@"Op.SavePatch";
    const repository = app.current.get() orelse return invalid(op, texts.no_repository);
    const picked = app.selection.commits.get() orelse &.{};
    var shas: std.ArrayList([]const u8) = .empty;
    if (forms.contains(picked, sha)) {
        // The list is the newest first.
        const listed = app.listedCommits();
        var i = listed.len;
        while (i > 0) {
            i -= 1;
            const one = listed[i];
            if (!one.merge and forms.contains(picked, one.sha)) must(shas.append(a, dupe(a, one.sha)));
        }
    } else if (!(if (app.commitOf(sha)) |one| one.merge else false)) {
        must(shas.append(a, dupe(a, sha)));
    }
    if (shas.items.len == 0) return invalid(op, "git writes no patch of a merge");
    const oldest = texts.shortSha(shas.items[0]);
    const what = if (shas.items.len == 1)
        oldest
    else
        must(a.print("{s}-{s}", .{ oldest, texts.shortSha(shas.items[shas.items.len - 1]) }));
    return .{ .request = .{ .shas = shas.items, .save = .{
        .name = texts.savedName(a, forms.lastPart(repository), what, .patch),
        .kind = .patch,
        .title = M.texts.save_as_patch,
        .prompt = M.texts.save_button,
    } } };
}

/// A selection of the text of the diff shown holds places of its rows, of the layout Words in
/// Words: one of other rows is refused (ADR 0038), and all of a diff that has none. It needs no
/// request.
fn textSelected(
    a: Allocator,
    app: *const Window,
    call: Rt.Call(.@"Op.SelectDiffText"),
) Rt.Prepared(.@"Op.SelectDiffText") {
    const op = .@"Op.SelectDiffText";
    const hunks = app.shownHunks();
    const words = app.shared.layout == .words;
    switch (call.action) {
        .@"diff.text.select" => |selection| if (diffs.selectionProblem(a, hunks, selection, words)) |why|
            return invalid(op, why),
        .@"diff.text.selectAll" => if (diffs.rowCount(hunks) == 0) return invalid(op, "the diff has no rows"),
    }
    return .{ .request = {} };
}

fn dupe(a: Allocator, value: []const u8) []const u8 {
    return must(a.dupe(u8, value));
}

/// The text of a form field as it is sent: without the white space around it.
fn text(a: Allocator, value: ?[]const u8) []const u8 {
    return dupe(a, forms.trimmed(value));
}

/// The values of `form`, or those it starts with if it is not open.
fn formValues(comptime form: M.Form, app: *const Window) M.FieldsOf(form) {
    return app.forms.get(form) orelse uim.FormStore(M).initial(form);
}

/// A squash of `shas` into `onto`, with the message the squash dialog holds; null where the dialog
/// is not open or its summary is blank.
fn squash(a: Allocator, app: *const Window, shas: []const []const u8, onto: []const u8) ?t.SquashRequest {
    const message = app.forms.get(.SquashDialog) orelse return null;
    if (forms.trimmed(message.summary).len == 0) return null;
    return .{
        .shas = uim.typed.clone(a, shas),
        .onto = dupe(a, onto),
        .summary = dupe(a, message.summary orelse ""),
        .description = dupe(a, message.description orelse ""),
    };
}

/// The reorder of `op` a question asked about: the commits the drag of `dropped` dropped where it
/// dropped them, else those moved by the keyboard, to the place the app core holds.
fn reorder(a: Allocator, comptime op: M.Operation, app: *const Window, dropped: t.StashedDrop) Rt.Prepared(op) {
    const target = dropped.dropTarget orelse return .{ .request = .{
        .shas = uim.typed.clone(a, app.moved() orelse return invalid(op, "no commits are moved")),
        .before = if (app.placeBefore()) |sha| dupe(a, sha) else null,
    } };
    return .{ .request = .{
        .shas = uim.typed.clone(a, dropped.shas orelse return invalid(op, "no commits were dropped")),
        .before = switch (target) {
            .commitList => |place| if (place.sha) |sha| dupe(a, sha) else null,
            .commit, .branch => return invalid(op, "the commits were not dropped into the list"),
        },
    } };
}

/// What `op` rebases the current branch onto, as what it is for says: the base of the rebase
/// dialog, or the compared branch.
fn rebaseOnto(a: Allocator, comptime op: M.Operation, app: *const Window, stash_for: t.StashFor) Rt.Prepared(op) {
    return .{ .request = .{ .branch = switch (stash_for) {
        .rebase => dupe(a, formValues(.RebaseDialog, app).branch orelse return noBranch(op)),
        .rebaseOntoCompared => dupe(a, app.history.compare_branch.get() orelse
            return invalid(op, "no branch is compared")),
        .reorder,
        .squash,
        .editMessage,
        .autosquash,
        .restack,
        .pull,
        .pullMerge,
        .revert,
        .stash,
        .checkout,
        => return invalid(
            op,
            "no rebase was asked for",
        ),
    } } };
}

/// What to merge into the current branch: the compared branch, the default
/// branch, or what the merge dialog holds.
fn merge(a: Allocator, app: *const Window, call: Rt.Call(.@"Op.Merge")) Rt.Prepared(.@"Op.Merge") {
    switch (call.action) {
        .@"compare.merge" => {
            const branch = app.history.compare_branch.get() orelse
                return invalid(.@"Op.Merge", "no branch is compared");
            return .{ .request = .{ .branch = dupe(a, branch), .strategy = app.merge_strategy } };
        },
        .@"branch.updateFromDefault" => return .{ .request = .{
            .branch = dupe(a, app.st().defaultBranch),
            .strategy = .merge,
        } },
        .@"dialog.submit" => {},
    }
    const values = formValues(.MergeDialog, app);
    const branch = values.branch orelse return noBranch(.@"Op.Merge");
    return .{ .request = .{
        .branch = dupe(a, branch),
        .strategy = if (values.mergeOrSquash == .squash) .squash else .merge,
    } };
}

/// The diff to load, hiding white space as the diff settings say. The call selects its file, or
/// its commits, when it starts (steps.zig).
fn loadDiff(a: Allocator, app: *const Window, call: Rt.Call(.@"Op.LoadDiff")) Rt.Prepared(.@"Op.LoadDiff") {
    const op = .@"Op.LoadDiff";
    const of: core.FileOf, const path = switch (call.action) {
        .@"commit.select" => |picked| {
            // A row of the history is selected once.
            if (core.namesTwice(picked.shas)) return invalid(op, "a commit is selected twice");
            // Of a file's history, one commit is shown with the diff of the file, by the path it
            // has in that commit; several with their files, as in the history.
            if (picked.shas.len == 1) if (app.fileAt(picked.shas[0])) |path| {
                return .{ .request = app.diffRequest(.{ .plain = .{ .commit = .{
                    .shas = uim.typed.clone(a, picked.shas),
                    .path = dupe(a, path),
                } } }) };
            };
            return .{ .request = app.diffRequest(.{ .plain = .{ .commits = .{
                .shas = uim.typed.clone(a, picked.shas),
            } } }) };
        },
        // An entry of the reflog selects its commit, as a row of the history does; one the reflog
        // read doesn't hold is refused.
        .@"reflog.entry.select" => |choice| {
            const entry = app.reflogEntry(choice.entry) orelse return invalid(op, "the reflog has no such entry");
            const shas = must(a.alloc([]const u8, 1));
            shas[0] = dupe(a, entry.commit.sha);
            return .{ .request = app.diffRequest(.{ .plain = .{ .commits = .{ .shas = shas } } }) };
        },
        .@"diff.expandWholeFile" => return .{ .request = app.diffRequest(.{ .wholeFile = shownDiff(a, app) }) },
        // The lines shown around the hunks are hidden again, as the diff was before it grew.
        .@"diff.collapseExpanded" => return .{ .request = app.diffRequest(.{ .plain = shownDiff(a, app) }) },
        .@"diff.expand" => |grown| {
            // The hunk grows by the lines its direction names; the others stay as they are shown.
            const hunks = app.shownHunks();
            const shown = diffs.spans(a, hunks, grown) orelse return invalid(op, "the diff has no such hunk");
            // The way it grows shows a line that is not shown.
            const hunk = hunks[grown.hunk];
            const grows = switch (grown.direction) {
                .up => hunk.growsUp,
                .down => hunk.growsDown,
            };
            if (!grows) return invalid(op, "the hunk shows every line of the file that way");
            return .{ .request = app.diffRequest(.{ .expanded = .{ .of = shownDiff(a, app), .shown = shown } }) };
        },
        .@"commitFile.select" => |file| selected: {
            // A row of a file of commits since selected again, or of a diff of them that failed.
            if (!app.listsCommitFile(file.path)) return invalid(op, "the history lists no such file");
            break :selected .{ .commit, file.path };
        },
        .@"stashFile.select" => |file| selected: {
            // A row of a file of a stash a status since says is gone, or another.
            if (!app.stashChanges(file.path)) return invalid(op, "the stash doesn't change the file");
            break :selected .{ .stash, file.path };
        },
        .@"changes.file.select" => |file| selected: {
            // A row of a file a status since says is no change.
            if (!app.isChanged(file.path)) return invalid(op, "the file is no change");
            break :selected .{ .working, file.path };
        },
    };
    return .{ .request = app.diffRequest(.{ .plain = diffOf(a, app, of, path) }) };
}

/// The diff of the file `path` of `of`; a file of commits is one of the selected commits.
fn diffOf(a: Allocator, app: *const Window, of: core.FileOf, path: []const u8) t.DiffOf {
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
fn shownDiff(a: Allocator, app: *const Window) t.DiffOf {
    const selection = &app.selection;
    const path = selection.file.get() orelse
        return .{ .commits = .{ .shas = uim.typed.clone(a, selection.commits.get() orelse &.{}) } };
    return diffOf(a, app, selection.file_of, path);
}

/// The changed files whose boxes are checked, those included in part too, which a stash takes
/// whole, as git stashes files and Tower the files selected (docs/decisions.md); null where none is.
fn checkedPaths(a: Allocator, app: *const Window) ?[]const []const u8 {
    var paths: std.ArrayList([]const u8) = .empty;
    for (app.st().changes) |change| {
        if (!app.isExcluded(change.path)) must(paths.append(a, dupe(a, change.path)));
    }
    return if (paths.items.len == 0) null else paths.items;
}

/// A commit, or the amended last commit, from the commit form and the files that are included:
/// whole, or the patch of their lines that are. While an operation waits, the index holds its
/// result and is kept, and no lines are picked: a file is included whole.
fn commit(a: Allocator, app: *const Window) t.CommitRequest {
    const message = app.forms.get(.CommitMessageForm).?;
    var options: std.ArrayList(t.CommitFlag) = .empty;
    if (app.commit_options.contains(.bypassHooks)) must(options.append(a, .bypassHooks));
    if (app.commit_options.contains(.signedOffBy)) must(options.append(a, .signedOffBy));
    const keep_index = app.st().operation != null;
    const taken = included(a, app, keep_index);
    // While an operation waits, no lines are picked.
    Always.at(.no_lines_picked_while_an_operation_waits, !keep_index or taken.lines.len == 0);
    return .{
        .summary = dupe(a, message.summary orelse ""),
        .description = dupe(a, message.description orelse ""),
        .paths = taken.paths,
        .lines = taken.lines,
        .allowEmpty = app.commit_options.contains(.allowEmpty),
        .options = options.items,
        .keepIndex = keep_index,
    };
}

/// `request` with the open issues its summary and its description close, each once, as the links
/// of the history's details find them (`links.closedIssues`): none while View hides the Issues.
fn closing(a: Allocator, app: *const Window, request: t.CommitRequest) t.CommitRequest {
    const context = links.linkContext(a, app);
    var ids: std.ArrayList([]const u8) = .empty;
    for ([_][]const u8{ request.summary, request.description }) |message| {
        for (links.closedIssues(a, message, context)) |issue| {
            const again = for (ids.items) |id| {
                if (core.eql(id, issue.id)) break true;
            } else false;
            if (!again) must(ids.append(a, dupe(a, issue.id)));
        }
    }
    var out = request;
    out.closes = ids.items;
    return out;
}

/// The changes that are included: the files whole, and the patch of the lines of those included in
/// part; with `whole`, as while an operation waits, every file is taken whole.
fn included(a: Allocator, app: *const Window, whole: bool) struct {
    paths: []const []const u8,
    lines: []const t.FilePatch,
} {
    var paths: std.ArrayList([]const u8) = .empty;
    var patches: std.ArrayList(t.FilePatch) = .empty;
    for (app.st().changes) |change| {
        if (app.isExcluded(change.path)) continue;
        const partly = if (whole) null else app.partialOf(change.path);
        if (partly) |file| {
            // The lines of the patch are the model's, which a diff read again replaces: the request
            // keeps copies.
            const hunks = uim.typed.clone(a, lines.stagePatch(a, file.hunks, file.picks));
            if (hunks.len != 0) must(patches.append(a, .{ .path = dupe(a, file.path), .hunks = hunks }));
        } else must(paths.append(a, dupe(a, change.path)));
    }
    // A changed file is taken whole or in part, never both, and one left out not at all.
    Always.at(.file_committed_whole_or_in_part, paths.items.len + patches.items.len <= app.includedCount());
    return .{ .paths = paths.items, .lines = patches.items };
}

/// The patch Create Patch… writes: the changes included, as a commit takes them. The file proposed
/// is named by the repository's folder: "gitdesk-changes.patch".
fn changesPatch(a: Allocator, app: *const Window) Rt.Prepared(.@"Op.CreatePatch") {
    const op = .@"Op.CreatePatch";
    const repository = app.current.get() orelse return invalid(op, texts.no_repository);
    const taken = included(a, app, false);
    if (taken.paths.len + taken.lines.len == 0) return invalid(op, "no change is included");
    return .{ .request = .{ .paths = taken.paths, .lines = taken.lines, .save = .{
        .name = texts.savedName(a, forms.lastPart(repository), "changes", .patch),
        .kind = .patch,
        .title = M.texts.create_patch,
        .prompt = M.texts.save_button,
    } } };
}

/// The diff of the file at `path` shown in the changes view, if its lines can be picked.
fn shownLines(app: *const Window, path: []const u8) ?t.LoadedDiff {
    const diff = app.selectableDiff() orelse return null;
    return if (core.eql(app.selection.file.get().?, path)) diff else null;
}

/// A toggle of lines or a hunk names the file whose diff is shown, and rows or a hunk of it: one
/// that names another is refused (ADR 0038). Its checkboxes need no request.
fn toggled(
    app: *const Window,
    call: Rt.Call(.@"Op.UpdatePartialSelection"),
) Rt.Prepared(.@"Op.UpdatePartialSelection") {
    const op = .@"Op.UpdatePartialSelection";
    switch (call.action) {
        .@"changes.includeAll.toggle" => {},
        // A row of a file a status since says is no change.
        .@"changes.file.toggleInclude" => |file| {
            if (!app.isChanged(file.path)) return invalid(op, "the file is no change");
        },
        .@"diff.line.toggleInclude" => |range| {
            const diff = shownLines(app, range.path) orelse return invalid(op, "the lines of the file are not shown");
            if (range.to > diffs.rowCount(diff.hunks)) return invalid(op, "the diff has no such rows");
        },
        .@"diff.hunk.toggleInclude" => |hunk| {
            const diff = shownLines(app, hunk.path) orelse return invalid(op, "the lines of the file are not shown");
            if (hunk.hunk >= diff.hunks.len) return invalid(op, "the diff has no such hunk");
        },
    }
    return .{ .request = {} };
}
