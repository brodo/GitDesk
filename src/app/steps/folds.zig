//! What the model takes from each step of a call, and from a call that is
//! done: the saved state, the diff, the history, the comparison, the
//! repositories open, and what the app core does itself (`finished`). Which
//! step comes next is the order's (steps.zig).

const std = @import("std");
const uim = @import("uim");
const core = @import("../../app.zig");
const forms = @import("../forms.zig");
const commit_list = @import("../commit_list.zig");
const lines = @import("../lines.zig");
const diffs = @import("../diffs.zig");
/// The model of the window a call was made in, or of no window (`core.Window`).
const Window = core.Window;
const M = core.M;
const Sometimes = uim.Sometimes(M);
const Always = uim.Always;
const t = core.t;
const Rt = core.Rt;
const must = uim.must;
const eql = core.eql;

/// The model takes what the step `effect` of a call of `op` brought, `result`.
pub fn fold(
    app: *Window,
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
            shared.image_compare = saved.diff.imageCompare;
            shared.history_options = saved.history;
            shared.keepSettings(saved.settings);
            // The settings open at the pane they showed last (ADR 0260).
            shared.pane = saved.settings.pane;
            shared.showSections(saved.settings);
            shared.open_worktrees.set(app.gpa, saved.worktrees);
            shared.tags_to_push.set(app.gpa, saved.tagsToPush);
            shared.pinned_branches.set(app.gpa, saved.pinnedBranches);
            shared.keepGroups(saved.repositoryGroups);
            // The windows a quit saved open again, those of the repositories the list holds; with
            // none, the window of no repository opens
            // (docs/adr/0235-what-gitdesk-saves-on-disk.md).
            var restored: std.ArrayList([]const u8) = .empty;
            defer restored.deinit(app.gpa);
            // The executor reads a repository a state file names twice once (`Store.read`).
            for (saved.repositories, 0..) |path, i| {
                Always.at(.saved_repositories_named_once, !forms.contains(saved.repositories[0..i], path));
            }
            for (saved.windows) |path| {
                if (forms.contains(saved.repositories, path) and !forms.contains(restored.items, path))
                    must(restored.append(app.gpa, path));
            }
            shared.opens.set(app.gpa, restored.items);
        },
        .@"Git.Identity" => {
            app.shared.identity.setMaybe(app.gpa, result.identity);
            app.shared.default_branch.setMaybe(app.gpa, result.defaultBranch);
            app.shared.signing.set(app.gpa, result.signing);
        },
        .@"Git.SigningKeys" => app.shared.signing_keys.set(app.gpa, result),
        .@"Git.TopLevel", .@"Git.Init" => {
            // The call finds the top of one working tree, once.
            Always.at(.top_found_once, kept.top == null);
            kept.top = must(call.keep.dupe(u8, result.path));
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
        } else if (op == .@"Op.CompareImages") {
            // How the images are compared is the app's, as the layout of a diff is (ADR 0302).
            app.shared.image_compare = call.request.imageCompare;
        },
        // Every window lists its commits so from now on; the pages of another order a read brings
        // after it are dropped (`continues`, `takeStatus`).
        .@"State.HistoryOptions" => if (op == .@"Op.SaveHistoryOptions") {
            app.shared.history_options = call.request;
        },
        // The settings as they were saved (ADR 0119), and what of git's global config a change of
        // them wrote, each as its step ends (ADR 0260).
        .@"State.Settings" => app.shared.keepSettings(call.step.?.@"State.Settings"),
        .@"State.RepositoryGroups" => app.shared.keepGroups(call.step.?.@"State.RepositoryGroups".groups),
        .@"Git.SetGlobalConfig" => if (op == .@"Op.SaveSettings") {
            app.shared.configWritten(call.step.?.@"Git.SetGlobalConfig");
        },
        .@"State.PromptOff" => app.shared.setPrompt(call.step.?.@"State.PromptOff".prompt, false),
        .@"State.TagsToPush" => {
            const saved = call.step.?.@"State.TagsToPush";
            app.shared.setTagsWaiting(saved.repository, saved.tags);
            app.recountTagsWaiting(saved.repository);
        },
        .@"State.PinnedBranches" => {
            const saved = call.step.?.@"State.PinnedBranches";
            app.shared.setPinned(saved.repository, saved.branches);
        },
        .@"Git.RepositorySettings" => app.repository_settings.set(app.gpa, result),
        // What the folder of a request from outside GitDesk holds is the request's
        // (app/arrival.zig, `found`).
        .@"CommandLineTool.Install" => app.tool_installed.set(app.gpa, result),
        .@"Git.Issues" => {
            app.takeIssues(result);
            // Read after a write of the description that another's edit refused.
            if (kept.failure) |failure| if (failure.name == .@"Issue.Changed") app.descriptionReread();
        },
        .@"Git.Reflog" => app.takeReflog(result),
        // A tree of HEAD is the window's files of HEAD, whichever call read it; the area takes the
        // trees of its own calls, and one read again where it holds one.
        .@"Git.Files" => {
            app.takeHeadTree(result);
            if (op == .@"Op.ShowFiles" or app.files.tree.get() != null) app.takeTree(result);
        },
        .@"Git.FileContent" => app.takeFileContent(result),
        .@"Git.Blame" => app.takeBlame(result),
        .@"Git.IssueCommits" => app.takeIssueCommits(call.step.?.@"Git.IssueCommits".issue, result),
        // The issue made is selected, before it is read (docs/adr/0286-issues-are-an-area-of-the-window.md).
        .@"Git.CreateIssue" => app.selectIssue(result.id),
        .@"External.Programs" => app.shared.programs.set(app.gpa, result),
        .@"Git.CompareTools" => app.shared.compare_tools.set(app.gpa, result),
        // The file the call writes: the save panel answers once.
        .@"External.SaveAs" => {
            Always.at(.saved_to_picked_once, kept.saved_to == null);
            kept.saved_to = must(call.keep.dupe(u8, result.path));
        },
        // The file the call reads: the open panel answers once.
        .@"External.PickFile" => {
            Always.at(.file_picked_once, kept.picked == null);
            kept.picked = must(call.keep.dupe(u8, result.path));
        },
        .@"Git.Diff" => if (op == .@"Op.LoadDiff") {
            diffLoaded(app, kept.diff_read, call.request, result);
        } else if (op == .@"Op.ShowCommit") {
            diffLoaded(app, kept.diff_read, call.request.diff, result);
        } else {
            diffRefreshed(app, kept.diff_read, call.step.?.@"Git.Diff", result);
        },
        .@"Git.Log" => historyLoaded(app, call.step.?.@"Git.Log", result),
        .@"Git.Compare" => compared(app, call.step.?.@"Git.Compare".branch, result),
        // What a merge of the branch the dialog picked last would do; one picked before is not
        // shown (a later call of `Op.PreviewMerge` replaced the call that read it).
        .@"Git.MergeTree" => if (app.merge_preview.get()) |asked| {
            if (eql(asked.branch, call.step.?.@"Git.MergeTree".branch)) {
                app.merge_preview.set(app.gpa, .{ .branch = asked.branch, .merge = result });
            }
        },
        else => {},
    }
}

/// What a call that is done changes in the model beside what its steps brought.
pub fn finished(app: *Window, comptime op: M.Operation, call: Rt.StepCall(op)) void {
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
        // The description of the commit shown: whole or collapsed, and what the shell measured
        // of it collapsed (docs/decisions.md).
        .@"Op.ShowDescription" => switch (call.action) {
            .@"commitDescription.toggle" => app.selection.description.expanded = !app.selection.description.expanded,
            .@"commitDescription.measured" => |measured| app.selection.description.overflows = measured.overflows,
        },
        .@"Op.UpdatePartialSelection" => partialSelection(app, call),
        // `prepare` refused a selection the diff shown can't hold (requests.zig), and all of a diff
        // without rows. The text of the layout Words names its rows.
        .@"Op.SelectDiffText" => {
            const hunks = app.shownHunks();
            const words = app.shared.layout == .words;
            var arena: std.heap.ArenaAllocator = .init(app.gpa);
            defer arena.deinit();
            app.selection.diff_text = switch (call.action) {
                .@"diff.text.select" => |selection| selection,
                .@"diff.text.selectAll" => |of| diffs.selectAll(arena.allocator(), hunks, of.side, words),
            };
            app.selection.diff_text_words = words;
            app.selection.consistent(app.gpa);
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
        .@"Op.FilterRepositories" => {
            const text = call.action.@"repositoryList.filter".filter;
            if (text.len == 0) app.repository_filter.clear() else app.repository_filter.set(app.gpa, text);
        },
        .@"Op.FilterCompareBranches" => {
            const text = call.action.@"compareList.filter".filter;
            if (text.len == 0) app.compare_filter.clear() else app.compare_filter.set(app.gpa, text);
        },
        // What the field held before its caret, or the list closed (docs/decisions.md).
        .@"Op.Complete" => switch (call.action) {
            .@"commit.complete" => |at| app.completing.set(app.gpa, .{ .form = .CommitMessageForm, .at = at }),
            .@"issue.complete" => |at| app.completing.set(app.gpa, .{ .form = .IssueForm, .at = at }),
            .@"issue.new.complete" => |at| app.completing.set(app.gpa, .{ .form = .NewIssueDialog, .at = at }),
            .@"commit.completion.close", .@"issue.completion.close", .@"issue.new.completion.close" => {
                app.completing.clear();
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
            app.startFromTemplate();
        },
        .@"Op.Commit", .@"Op.AmendCommit" => {
            app.amends.clear();
            app.clearExcluded();
            app.clearFileSelection();
            app.forms.open(.CommitMessageForm);
            app.untouch(.CommitMessageForm);
            app.startFromTemplate();
        },
        // The form's message stays, but where a squash took it.
        .@"Op.CommitFixup" => {
            app.clearExcluded();
            app.clearFileSelection();
            if (call.request.summary.len != 0) {
                app.forms.open(.CommitMessageForm);
                app.untouch(.CommitMessageForm);
                app.startFromTemplate();
            }
        },
        // The checkout that follows reads the branch that was created.
        .@"Op.CreateBranch", .@"Op.StartGitFlowBranch" => app.created_branch.set(app.gpa, call.request.name),
        .@"Op.CheckoutBranch", .@"Op.StashAndCheckout" => app.created_branch.clear(),
        .@"Op.SetMergeStrategy" => app.merge_strategy = call.params.strategy,
        // The message of the commit that was undone goes back into the form.
        .@"Op.UndoCommit" => {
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
            .@"settings.template.add" => app.showTemplate(.add),
            .@"settings.template.remove" => app.showTemplate(.remove),
            .@"settings.group.add" => app.showGroup(.add),
            .@"settings.group.remove" => app.showGroup(.remove),
            .@"settings.repository.group" => |move| app.shared.moveToGroup(move.repository, move.group),
            // The sheet Custom Tools (docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md).
            .@"customTool.apply" => |applied| app.applyCustomTool(applied.toolField),
            .@"customTool.add" => app.showCustomTool(.add),
            .@"customTool.remove" => app.showCustomTool(.remove),
        },
        .@"Op.ShowSettingsPane" => switch (call.action) {
            .@"settings.pane.select" => |picked| app.shared.showPane(picked.pane),
        },
        // View shows or hides a part of the sidebar in every window, and the save follows
        // (docs/decisions.md).
        .@"Op.ToggleSidebarSection" => app.shared.toggleSection(switch (call.action) {
            .@"sidebar.issues.toggle" => .issues,
            .@"sidebar.milestones.toggle" => .milestones,
            .@"sidebar.reflog.toggle" => .reflog,
        }),
        .@"Op.SelectTemplate" => app.showTemplate(.{ .select = call.action.@"settings.template.select".place }),
        .@"Op.SelectCustomTool" => app.showCustomTool(.{ .select = call.action.@"customTool.select".place }),
        .@"Op.EditTemplates" => app.shared.showPane(.templates),
        .@"Op.SelectGroup" => app.showGroup(.{ .select = call.action.@"settings.group.select".place }),
        .@"Op.EditGroups" => app.shared.showPane(.repositories),
        .@"Op.PickCommitTemplate" => app.pickTemplate(call.params),
        .@"Op.SaveSettings" => app.shared.settingsSaved(call.request),
        .@"Op.ToggleDontShowAgain" => app.dont_show_again = !app.dont_show_again,
        .@"Op.ToggleReviewPick" => app.toggleReviewPick(call.action.@"branchesReview.toggle".branch),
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
        .@"Op.ShowHistory", .@"Op.CompareToBranch" => app.showHistory(),
        // `prepare` refused an issue or a label the issues read don't have, in the same message
        // (docs/adr/0286-issues-are-an-area-of-the-window.md).
        .@"Op.SelectIssue" => app.selectIssue(call.action.@"issue.select".issue),
        .@"Op.FilterIssues" => app.filterIssues(call.action),
        .@"Op.EditColumns" => app.editColumns(call.action),
        .@"Op.EditIssueText" => app.editIssueText(call.action),
        .@"Op.EditIssue" => app.issueEdited(call.action),
        .@"Op.CommentOnIssue" => app.commented(),
        else => {},
    }
}

// ---- the reads that are shown only while they are wanted ----

/// Whether what a call of `op` with `request` reads is still wanted, for a
/// read whose result is shown only if it is: a page that continues the
/// commits loaded, and a comparison or a diff that is what was asked for last.
/// A read that is not wanted ends quietly: what it read is dropped, and so is
/// its failure (docs/adr/index.md#0094).
/// Every other call is wanted.
pub fn wanted(app: *const Window, comptime op: M.Operation, request: M.OpRequestOf(op)) bool {
    return switch (op) {
        .@"Op.LoadHistory" => continues(app, request),
        .@"Op.ShowBranch" => branchAsked(app, request),
        .@"Op.SearchHistory", .@"Op.ShowFileHistory", .@"Op.ShowAuthorHistory" => searchAsked(app, request),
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
/// Of a search, the page is of the search shown, and starts where the commits it found end. Of a
/// history, it is in the order of the commits loaded.
fn continues(app: *const Window, asked: t.HistoryPage) bool {
    const loaded = app.pagedList().get() orelse &.{};
    if (loaded.len == 0 or asked.offset != loaded.len) return false;
    if (!sameSearch(app, asked)) return false;
    if (!app.searching() and asked.order != app.pagedOrder()) return false;
    return app.searching() or eql(loaded[0].sha, asked.from);
}

/// Whether the page `asked` is of the search the history shows, by its text, of its file and by
/// its author, from where it started, or of no search while none is.
fn sameSearch(app: *const Window, asked: t.HistoryPage) bool {
    if (!app.searching()) return !asked.searches();
    const from = app.history.search.from.get() orelse return false;
    return searchedBySame(app, asked) and eql(asked.from, from);
}

/// Whether the page `asked` searches by the text, of the file and by the author the history's
/// search does.
fn searchedBySame(app: *const Window, asked: t.HistoryPage) bool {
    return core.optionalEql(asked.search, app.searchText()) and core.optionalEql(asked.file, app.fileHistory()) and
        core.optionalEql(asked.author, app.authorHistory());
}

/// Whether the page `asked` is the first of the search the history shows, whose first page has
/// not arrived: one asked for before another text was typed, of another file or by another
/// author, is not shown.
fn searchAsked(app: *const Window, asked: t.HistoryPage) bool {
    return asked.searches() and asked.offset == 0 and sameSearch(app, asked) and
        app.history.search.found.get() == null;
}

/// Whether the page `asked` is the first of the search the history shows, by its text, of its
/// file and by its author, read again from the newest commit of the history listed, which it
/// started from no more (`searchAgain` of steps.zig).
fn searchedAgain(app: *const Window, asked: t.HistoryPage) bool {
    if (!asked.searches()) return false;
    if (asked.offset != 0 or !app.searching()) return false;
    if (!searchedBySame(app, asked)) return false;
    var arena: std.heap.ArenaAllocator = .init(app.gpa);
    defer arena.deinit();
    const tip = app.searchFrom(arena.allocator()) orelse return false;
    return eql(asked.from, tip) and !eql(asked.from, app.history.search.from.get() orelse "");
}

/// The paths of a file's history beside its commits `loaded`, then those of the commits of `page`
/// they don't hold, in `gpa`, as `commit_list.joined` joins the commits: the path the page names
/// of each, or the file's own where it names none.
fn pathsJoined(
    gpa: std.mem.Allocator,
    loaded: *const commit_list.CommitList,
    paths: []const []const u8,
    page: t.HistoryResult,
    file: []const u8,
) []const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    must(out.appendSlice(gpa, paths));
    for (page.commits, 0..) |commit, i| {
        if (loaded.placeOf(commit.sha) == null) must(out.append(gpa, if (i < page.paths.len) page.paths[i] else file));
    }
    return must(out.toOwnedSlice(gpa));
}

/// Whether the page `asked` is the first of the branch the history shows, which is not checked
/// out: one of a branch asked for before another is not shown
/// (docs/adr/index.md#0215). The first page is asked for by the branch's ref, and the next ones
/// by the sha of the newest commit loaded (`continues`), and each in the order the history options
/// name: one read in another before they changed is not shown either.
fn branchAsked(app: *const Window, asked: t.HistoryPage) bool {
    if (!app.showsOther()) return false;
    if (asked.order != app.shared.history_options.order) return false;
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
fn historyLoaded(app: *Window, asked: t.HistoryPage, page: t.HistoryResult) void {
    const h = &app.history;
    if (searchAsked(app, asked)) {
        if (asked.file) |file| {
            const paths = pathsJoined(app.gpa, &h.search.found, &.{}, page, file);
            defer app.gpa.free(paths);
            h.search.paths.set(app.gpa, paths);
        }
        h.search.found.set(app.gpa, page.commits);
        h.search.total = page.total;
        h.consistent();
        return;
    }
    // The search read again after a call that moved the history it lists starts from its newest
    // commit: what it found takes the place of what it found before.
    if (searchedAgain(app, asked)) {
        const none: commit_list.CommitList = .{};
        const paths = if (asked.file) |file| pathsJoined(app.gpa, &none, &.{}, page, file) else null;
        defer if (paths) |each| app.gpa.free(each);
        if (paths) |each| h.search.paths.set(app.gpa, each);
        h.search.from.set(app.gpa, asked.from);
        h.search.found.set(app.gpa, page.commits);
        h.search.total = page.total;
        h.consistent();
        return;
    }
    // A page of a branch read again after a call is of its history, whatever a search shows.
    if (!asked.searches() and branchAsked(app, asked)) {
        const loaded = h.branch_commits.get() orelse &.{};
        if (asked.order == h.branch_order and core.startsWith(loaded, page.commits)) {
            const merged = commit_list.joined(app.gpa, page.commits, loaded[page.commits.len..]);
            defer app.gpa.free(merged);
            h.branch_commits.set(app.gpa, merged);
        } else h.branch_commits.set(app.gpa, page.commits);
        h.branch_total = page.total;
        h.branch_order = asked.order;
        return;
    }
    if (!continues(app, asked)) return;
    const searched = app.searching();
    const list = if (searched) &h.search.found else if (app.showsOther()) &h.branch_commits else &h.commits;
    const loaded = list.get().?;
    const before = loaded.len;
    // Of a file's history, the path of each commit the page adds, after those loaded.
    if (asked.file) |file| {
        const paths = pathsJoined(app.gpa, list, h.search.paths.get() orelse &.{}, page, file);
        defer app.gpa.free(paths);
        h.search.paths.set(app.gpa, paths);
    }
    const more = commit_list.joined(app.gpa, loaded, page.commits);
    defer app.gpa.free(more);
    list.set(app.gpa, more);
    if (searched) {
        h.search.total = page.total;
    } else if (app.showsOther()) h.branch_total = page.total else h.total = page.total;
    // A page adds to the commits loaded, after them: none goes, and the newest stays the one the
    // page was asked from, or of a search the one it found first.
    const now = list.get().?;
    Sometimes.at(.history_past_its_first_page, before != 0 and now.len > before);
    Always.at(.page_adds_after_the_commits_loaded, now.len >= before and now.len <= before + page.commits.len);
    if (!searched) Always.at(.newest_commit_the_one_asked_from, eql(now[0].sha, asked.from));
}

/// The comparison with `branch` arrived, of `Op.LoadCompare` or read again after a call that can
/// have changed its commits. It is
/// shown if it is the comparison asked for last: clearing it, switching to another repository and
/// back, or to another branch, leaves none asked for
/// (docs/adr/index.md#0086).
fn compared(app: *Window, branch: []const u8, result: t.Compared) void {
    const history = &app.history;
    if (!wanted(app, .@"Op.LoadCompare", .{ .branch = branch })) return;
    // Commits are moved in the history, and a comparison shown ends a move (ADR 0184).
    app.endMove();
    history.comparing = true;
    history.compare_branch.set(app.gpa, branch);
    history.ahead.set(app.gpa, result.ahead);
    history.behind.set(app.gpa, result.behind);
    history.merge = result.merge;
    // The comparison shown is the one asked for last, and no commits are moved under it.
    Always.at(
        .comparison_shown_is_the_one_asked_last,
        eql(history.compare_branch.get().?, history.compare_asked.get().?),
    );
    Always.at(.no_commits_moved_under_a_comparison, app.moved() == null);
    history.consistent();
}

/// `repository` is shown as `alias` from now on, or by the last part of its path where `alias` is
/// null.
fn setAlias(app: *Window, repository: []const u8, alias: ?[]const u8) void {
    const added: ?t.RepositoryAlias = if (alias) |name| .{ .repository = repository, .alias = name } else null;
    app.shared.aliases.setAllBut(app.gpa, &.{"repository"}, repository, added);
    // The repository has the one alias, or none.
    Always.at(.repository_has_one_alias, core.optionalEql(app.aliasOf(repository), alias));
}

// ---- the diff ----

/// The diff numbered `read` that Op.LoadDiff asked for arrived. Only the
/// latest call of Op.LoadDiff takes steps, so it is the one to show, unless
/// the selection was cleared since, by a switch to another repository and
/// back, a commit or a status that says its file is no change (ADR 0086), or
/// the diff was read again since, after a call that changed the repository.
fn diffLoaded(app: *Window, read: u64, asked: t.DiffRequest, diff: t.LoadedDiff) void {
    const selection = &app.selection;
    if (!wanted(app, .@"Op.LoadDiff", asked)) return;
    if (read < selection.diff_read) return;
    if (asked.of().path()) |path| {
        // The status the model holds says the file is no change any more.
        if (selection.file_of == .working and !app.isChanged(path)) return app.clearFileSelection();
        // Nor does the stash, gone or another.
        if (selection.file_of == .stash and !app.stashChanges(path)) return app.clearFileSelection();
        selection.file.set(app.gpa, path);
    } else selection.file.clear();
    // The diff of commits without a file names the files they change, which the history lists.
    if (asked.of() == .commits) {
        selection.commit_files.set(app.gpa, diff.files);
        selection.signature.setMaybe(app.gpa, diff.signature);
    }
    shows(app, read, asked, diff);
}

/// The diff that is shown, numbered `read`, was read again as the selection
/// asked for it. It replaces the one shown if the same file is still
/// selected, of the working tree, of the stash or of the same commits, and no diff asked for
/// after it is shown. It shows the diff of a file that is still loading too: the
/// call that loads it asked for it earlier, and its diff is dropped.
fn diffRefreshed(app: *Window, read: u64, asked: t.DiffRequest, diff: t.LoadedDiff) void {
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
fn shows(app: *Window, read: u64, asked: t.DiffRequest, diff: t.LoadedDiff) void {
    const selection = &app.selection;
    // The read was numbered when it was asked for, and no diff asked for after it is shown.
    Always.at(.diff_read_was_asked_for, read != 0 and read <= app.diff_reads);
    Always.at(.diff_shown_no_older_than_before, read >= selection.diff_read);
    defer selection.consistent(app.gpa);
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
fn linesReadAgain(app: *Window, path: []const u8, diff: t.LoadedDiff) void {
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
fn partialSelection(app: *Window, call: Rt.StepCall(.@"Op.UpdatePartialSelection")) void {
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
            for (shown) |change| {
                const inclusion = app.inclusionOf(change.path);
                Always.at(.file_toggled_whole_or_not_at_all, inclusion == if (whole) t.Inclusion.none else .all);
            }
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
            const inclusion = app.inclusionOf(path);
            Always.at(.file_toggled_whole_or_not_at_all, inclusion == if (whole) t.Inclusion.none else .all);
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
fn toggleLines(app: *Window, path: []const u8, toggled: Toggled) void {
    const diff = app.selectableDiff() orelse return;
    var arena: std.heap.ArenaAllocator = .init(app.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const all = lines.flat(a, diff.hunks);
    const picks = app.picksOf(a, path, diff.hunks);
    // A pick for each line of the diff shown.
    Always.at(.a_pick_for_each_line, picks.len == all.len);
    const default = if (app.partialOf(path)) |file| file.default else !app.isExcluded(path);
    const changed = switch (toggled) {
        .rows => |range| lines.toggleRows(picks, diff.hunks, all, range.from, range.to),
        .hunk => |index| lines.toggleHunk(picks, diff.hunks, all, index),
    };
    if (changed) app.pickLines(must(a.dupe(u8, path)), diff.hunks, picks, default);
}

// ---- the repositories open ----

/// `open.repository` is the current repository now, with `open.worktree` open in it, and the
/// repository keeps that worktree open (docs/adr/index.md#0115).
/// With `add`, it is one GitDesk knows.
pub fn opened(app: *Window, open: t.OpenRepository, add: bool) void {
    listed(app, open, add);
    app.setCurrent(open.repository, open.worktree);
    // The working tree the calls act on from now on is the one opened.
    Always.at(.calls_act_on_the_working_tree_opened, eql(app.workTree().?, open.worktree orelse open.repository));
}

/// `open.repository` keeps `open.worktree` open, and with `add` it is one GitDesk knows.
pub fn listed(app: *Window, open: t.OpenRepository, add: bool) void {
    const known = app.repositoryList();
    if (add and !forms.contains(known, open.repository)) {
        const more = must(std.mem.concat(app.gpa, []const u8, &.{ known, &.{open.repository} }));
        defer app.gpa.free(more);
        app.shared.repositories.set(app.gpa, more);
    }
    keepsOpen(app, open.repository, open.worktree);
}

/// The operations whose working tree opens in their window anew once they are done: a switch's,
/// and what a clone, a create or an add made
/// (docs/adr/0239-a-window-takes-the-params-a-call-found.md).
pub fn handsOver(comptime op: M.Operation) bool {
    return switch (op) {
        .@"Op.SwitchRepository", .@"Op.CloneRepository", .@"Op.CreateRepository", .@"Op.AddLocalRepository" => true,
        else => false,
    };
}

/// `open`, whose status `s` was read, is GitDesk's, and the next window that opens takes it with
/// that status: the window of the call, which reopens with it. Where the window holds a newer one
/// of that working tree, as a change from outside brought while the call ran, it takes that one;
/// a status that names no repository is of no working tree the window could hold a newer one of.
pub fn handOver(app: *Window, open: t.OpenRepository, s: t.Status) void {
    listed(app, open, true);
    const held = app.status.get();
    const newer = s.repository != null and held != null and held.?.version > s.version and
        eql(held.?.repository orelse "", s.repository.?);
    app.shared.handoff.set(app.gpa, .{ .open = open, .status = if (newer) held.? else s });
}

/// A clone, a create or an add of `open`, a repository GitDesk knows, made nothing new: the list
/// and the saved state keep it as they hold it.
pub fn madeKnown(app: *const Window, comptime op: M.Operation, open: t.OpenRepository) bool {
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
pub fn openedAgain(app: *Window) void {
    app.made = true;
}

/// The window of `Op.OpenWindow` opens what a call of another window read for it; true where it
/// was handed one of its repository.
pub fn takeHanded(app: *Window, repository: []const u8) bool {
    const handed = app.handed.get() orelse return false;
    defer app.handed.clear();
    if (!eql(handed.open.repository, repository)) return false;
    opened(app, handed.open, false);
    app.takeStatus(handed.status);
    return true;
}

/// The repository a removal names is forgotten in the model, as the saved state forgot it: none is
/// current until one opens, if it was the current one, unless the removal stops.
pub fn forgotten(app: *Window, call: Rt.StepCall(.@"Op.RemoveRepository")) void {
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

/// The repository `repository` has `worktree` open from now on, or its own folder for null.
fn keepsOpen(app: *Window, repository: []const u8, worktree: ?[]const u8) void {
    const added: ?t.RepositoryWorktree = if (worktree) |path| .{ .repository = repository, .worktree = path } else null;
    app.shared.open_worktrees.setAllBut(app.gpa, &.{"repository"}, repository, added);
    // The repository keeps the one worktree open, or none.
    Always.at(.repository_keeps_one_worktree_open, core.optionalEql(app.openWorktreeOf(repository), worktree));
}

/// GitDesk forgot the repository `removed`: the list holds the others.
fn repositoryRemoved(app: *Window, removed: []const u8) void {
    app.shared.repositories.setAllBut(app.gpa, &.{}, removed, null);
    keepsOpen(app, removed, null);
    // Its tags wait for no push, as the saved state forgot them with it (ADR 0253).
    app.shared.setTagsWaiting(removed, &.{});
    // Nor has it a branch pinned (ADR 0293).
    app.shared.setPinned(removed, &.{});
    // It leaves its group, which stays (ADR 0296).
    app.shared.ungroup(removed);
    // Nor does any of its working trees keep a commit form.
    app.shared.dropDraftsOf(removed);
    // The list holds it no more, and lost nothing else.
    Always.at(.repository_forgotten_left_the_list, !forms.contains(app.repositoryList(), removed));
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

test "what a call made is handed over with its status, or with a newer one the window holds" {
    const app = core.testApp(&.{}, 0);
    defer app.destroy();
    var s = core.testStatus(1, &.{}, 0);
    // The window holds status 1 of "/r": a status of "/r" read before it is not handed over.
    s.version = 0;
    handOver(app, .{ .repository = "/r" }, s);
    try std.testing.expectEqual(1, app.shared.handoff.get().?.status.version);
    // A status that names no repository is handed over as it is.
    s.repository = null;
    handOver(app, .{ .repository = "/r" }, s);
    try std.testing.expectEqual(null, app.shared.handoff.get().?.status.repository);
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
