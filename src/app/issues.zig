//! The area Issues of a window: the issues and milestones read of the working tree open
//! (`Window.issues`), the filter of the list and the issue selected (`IssuesArea`), and what the
//! list, its detail and the sidebar's milestones show of them
//! (docs/adr/0286-issues-are-an-area-of-the-window.md). The functions are the window's
//! (`core.Window`), which names each.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../app.zig");
const texts = @import("texts.zig");
const forms = @import("forms.zig");
const fuzzy = @import("fuzzy.zig");
const links = @import("links.zig");
const references = @import("references.zig");
const markdown = @import("gitdesk_markdown");
const Held = @import("held.zig").Held;
const M = core.M;
const t = core.t;
const Rt = core.Rt;
const must = uim.must;
const eql = core.eql;
/// The model of the window whose issues they are.
const Window = core.Window;

/// What the list of issues shows, and the issue selected. It is not saved, and starts again when
/// another working tree opens.
pub const IssuesArea = struct {
    /// The text of the search field, without the white space around it; none while it is empty.
    search: Held([]const u8) = .{},
    state: t.IssueState = .open,
    /// The label the list is filtered by, by its name: a read that moves its place in the labels
    /// keeps it. One the issues read have none of filters nothing.
    label: Held([]const u8) = .{},
    /// The milestone the sidebar selected, by its id, whose issues alone the list shows; none for
    /// every milestone's. One the issues read have none of selects nothing.
    milestone: Held([]const u8) = .{},
    /// The issue selected, by its id. One the issues read have none of shows no detail.
    selected: Held([]const u8) = .{},
    /// The texts of the issue selected the detail edits in place, whose text typed the form
    /// `IssueForm` holds. Another issue selected, or none, ends them.
    editing: std.EnumSet(t.IssueText) = .empty,
    /// While the description is edited: how many times it was edited as the person read it,
    /// which a write of it expects, and whether a write failed as it was edited since, after
    /// which the detail shows it as it is now and this counts its edits then.
    description_edits: u32 = 0,
    description_changed: bool = false,
    /// While the description is edited: its text as the form's document was read from, which
    /// the blocks of the document name by `readFrom` and a write of it compares with
    /// (docs/adr/0303-an-issues-text-is-a-document-read-from-markdown.md).
    description_read: Held([]const u8) = .{},
    /// The commits read as related to the issue selected, as it was selected or the area was
    /// shown last; those of another issue are shown of none.
    commits: Held(Related) = .{},
    /// How the issues are laid out: a choice of the window, which another working tree opened
    /// keeps, and which is not saved.
    layout: t.IssuesLayout = .list,

    /// Everything but the layout starts again.
    pub fn clear(area: *IssuesArea) void {
        area.search.clear();
        area.state = .open;
        area.label.clear();
        area.milestone.clear();
        area.selected.clear();
        area.editing = .empty;
        area.description_changed = false;
        area.description_read.clear();
        area.commits.clear();
    }
};

/// The commits `Git.IssueCommits` read for an issue, by its id.
pub const Related = struct {
    issue: []const u8,
    read: t.IssueCommits,
};

// ---- what changes them ----

/// The area is shown, by `area.select` of every milestone's issues or by `milestone.select` of
/// that milestone's alone; by `commit.link.issue` with the issue of the link selected, and the
/// list showing it: every milestone's issues of its state, with no label nor search.
pub fn showIssues(a: Allocator, app: *Window, action: M.CallAction(.@"Op.ShowIssues")) void {
    switch (action) {
        .@"area.select" => app.issues_area.milestone.clear(),
        .@"milestone.select" => |choice| app.issues_area.milestone.set(app.gpa, choice.milestone),
        .@"commit.link.issue" => |choice| {
            // `prepare` refused a link that names no issue, in the same message.
            const issue = linkedIssue(a, app, choice) orelse return;
            const area = &app.issues_area;
            area.milestone.clear();
            area.label.clear();
            area.search.clear();
            area.state = issue.state;
            selectIssue(app, issue.id);
        },
    }
}

/// The issue of the area Issues the link `choice` names of the commit the history shows.
fn linkedIssue(a: Allocator, app: *const Window, choice: t.MessageLinkChoice) ?t.Issue {
    return switch (Window.linkOf(a, app, choice) orelse return null) {
        .issue => |issue| issue,
        .web => null,
    };
}

/// `prepare` of `Op.ShowIssues`: a milestone is one the issues read hold, and a link of a commit
/// names one of their issues.
pub fn showable(
    a: Allocator,
    app: *const Window,
    call: Rt.Call(.@"Op.ShowIssues"),
) Rt.Prepared(.@"Op.ShowIssues") {
    switch (call.action) {
        .@"area.select" => {},
        .@"milestone.select" => |choice| if (milestoneOf(app, choice.milestone) == null)
            return invalid(.@"Op.ShowIssues", "the repository has no such milestone"),
        .@"commit.link.issue" => |choice| if (linkedIssue(a, app, choice) == null)
            return invalid(.@"Op.ShowIssues", "the message has no such link"),
    }
    return .{ .request = {} };
}

// ---- the commits related to the issue selected ----

/// The request of `Op.ReadIssueCommits`, which follows a selection of an issue and a showing of the
/// area: what finds the commits of HEAD's whole history that may be related to the issue selected,
/// or to the one the link of a commit selects; none where no issue is, or HEAD has no commit.
pub fn commitsRequest(
    a: Allocator,
    app: *const Window,
    call: Rt.Call(.@"Op.ReadIssueCommits"),
) Rt.Prepared(.@"Op.ReadIssueCommits") {
    const op = .@"Op.ReadIssueCommits";
    const issue = switch (call.action) {
        .@"issue.select" => |choice| issueOf(app, choice.issue),
        .@"commit.link.issue" => |choice| linkedIssue(a, app, choice),
        else => selectedIssue(app),
    } orelse return invalid(op, "no issue is selected");
    const commits = app.st().commits;
    if (commits.len == 0) return invalid(op, "the branch has no commit");
    const searched = links.searchedBy(a, issue);
    return .{ .request = uim.typed.clone(a, t.IssueCommitsRequest{
        .issue = issue.id,
        .from = commits[0].sha,
        .fixedBy = issue.fixedBy,
        .prefix = searched.prefix,
        .numbers = searched.numbers,
    }) };
}

/// The commits related to `issue` were read: the detail shows them while it is the issue
/// selected.
pub fn takeIssueCommits(app: *Window, issue: []const u8, read: t.IssueCommits) void {
    if (!core.optionalEql(app.issues_area.selected.get(), issue)) return;
    app.issues_area.commits.set(app.gpa, .{ .issue = issue, .read = read });
}

/// The commits related to `issue`, of those read for it, newest first: the one its `Fixed-By`
/// names, and those whose summary or description names it by a link, as the history's details
/// find the links of a message.
fn relatedCommits(a: Allocator, app: *const Window, issue: t.Issue) []const t.IssueCommitItem {
    const held = app.issues_area.commits.get() orelse return &.{};
    if (!eql(held.issue, issue.id)) return &.{};
    const context = links.linkContext(a, app);
    var items: std.ArrayList(t.IssueCommitItem) = .empty;
    for (held.read.commits) |commit| {
        const fixes = issue.fixedBy != null and core.optionalEql(held.read.fixedBy, commit.sha);
        const named = links.namesIssue(a, commit.summary, context, issue.id) or
            links.namesIssue(a, commit.description orelse "", context, issue.id);
        if (!fixes and !named) continue;
        must(items.append(a, .{
            .sha = commit.sha,
            .shortSha = texts.shortSha(commit.sha),
            .summary = commit.summary,
            .author = if (commit.author) |author| author.name else "",
            .date = if (commit.author) |author| texts.when(a, author, app.shared.now) else "",
            .fixes = fixes,
        }));
    }
    return items.items;
}

/// `prepare` of `Op.ShowCommit`: the commit is one the detail of the issue lists or its text refers
/// to, the blame of the file the area Files shows names, or the message of the commit the history
/// shows names; the history is searched by its sha where the commits loaded of HEAD's history don't
/// hold it, from the newest of them.
pub fn commitShown(
    a: Allocator,
    app: *const Window,
    call: Rt.Call(.@"Op.ShowCommit"),
) Rt.Prepared(.@"Op.ShowCommit") {
    const op = .@"Op.ShowCommit";
    const sha = shownBy(call.action);
    switch (call.action) {
        .@"issue.commit.select" => {
            const issue = selectedIssue(app) orelse return invalid(op, "no issue is selected");
            const listed = for (relatedCommits(a, app, issue)) |item| {
                if (eql(item.sha, sha)) break true;
            } else false;
            if (!listed and !textRefersTo(a, app, issue, .commit, sha))
                return invalid(op, "the issue lists no such commit");
        },
        .@"files.blame.select" => if (!app.blameNames(sha)) return invalid(op, "the blame names no such commit"),
        .@"commit.link.commit" => if (!Window.messageRefersTo(a, app, .commit, sha))
            return invalid(op, "the message names no such commit"),
    }
    const loaded = app.history.commits.get() orelse &.{};
    const page: ?t.HistoryPage = if (app.history.commits.of(sha) != null or loaded.len == 0) null else .{
        .from = loaded[0].sha,
        .offset = 0,
        .limit = t.page_size,
        .search = sha,
    };
    return .{ .request = uim.typed.clone(a, t.IssueCommitShown{
        .page = page,
        .diff = app.diffRequest(.{ .plain = .{ .commits = .{ .shas = &.{sha} } } }),
    }) };
}

/// What the window knows that the references of an issue's text name (`references.zig`): the
/// issues and logins read, the commits of the history loaded, those the status read and those
/// related to the issue selected, HEAD's tree as the window read it last and the changes of the
/// status. Allocated in `a`.
fn referencesKnown(a: Allocator, app: *const Window) references.Known {
    const read = app.issues.get();
    var commits: std.ArrayList([]const t.CommitInfo) = .empty;
    must(commits.append(a, app.loadedCommits()));
    must(commits.append(a, app.st().commits));
    if (app.issues_area.commits.get()) |related| must(commits.append(a, related.read.commits));
    return .{
        .issues = if (read) |all| all.issues else &.{},
        .logins = if (read) |all| all.logins else &.{},
        .commits = commits.items,
        .tree = app.headTree(),
        .changes = app.st().changes,
    };
}

/// Whether a text of `issue` as it is read, its description or a comment, refers to `to` as `kind`
/// says (`references.zig`), in `a`.
fn textRefersTo(a: Allocator, app: *const Window, issue: t.Issue, kind: t.ReferenceKind, to: []const u8) bool {
    const known = referencesKnown(a, app);
    if (references.refersTo(a, must(markdown.read(a, issue.description)), known, kind, to)) return true;
    for (issue.comments) |comment|
        if (references.refersTo(a, must(markdown.read(a, comment.text)), known, kind, to)) return true;
    return false;
}

/// The commit an action of `Op.ShowCommit` names.
pub fn shownBy(action: M.CallAction(.@"Op.ShowCommit")) []const u8 {
    return switch (action) {
        inline else => |commit| commit.sha,
    };
}

/// The history of the branch checked out shows the commit `sha` selected, as a click on its row
/// selects it, with no comparison, no branch of the sidebar and no move of commits; searched by
/// `shown.page` where the commits loaded don't hold it, which lists it once its page arrives.
pub fn showCommit(app: *Window, sha: []const u8, shown: t.IssueCommitShown) void {
    app.endMove();
    app.clearComparison();
    // History is shown of every file: a file's history ends, as another branch shown ends it.
    app.showHistory();
    if (shown.page) |page| app.startSearch(page, page.from);
    app.clearFileSelection();
    const selection = &app.selection;
    const same = if (selection.commits.get()) |before| before.len == 1 and eql(before[0], sha) else false;
    if (!same) selection.description = .{};
    selection.commits.set(app.gpa, &.{sha});
    selection.commit_files.clear();
    selection.asked.set(app.gpa, shown.diff);
}

/// `prepare` of `Op.SelectIssue`: the issue is one the issues read hold.
pub fn selectable(app: *const Window, call: Rt.Call(.@"Op.SelectIssue")) Rt.Prepared(.@"Op.SelectIssue") {
    if (issueOf(app, call.action.@"issue.select".issue) == null)
        return invalid(.@"Op.SelectIssue", "the repository has no such issue");
    return .{ .request = {} };
}

/// `prepare` of `Op.FilterIssues`: a label is a place in the labels the issues read have.
pub fn filterable(app: *const Window, call: Rt.Call(.@"Op.FilterIssues")) Rt.Prepared(.@"Op.FilterIssues") {
    switch (call.action) {
        .@"issues.label" => |choice| if (choice.label) |place| {
            const read = app.issues.get() orelse t.Issues{};
            if (place >= read.labels.len) return invalid(.@"Op.FilterIssues", "the issues have no such label");
        },
        .@"issues.search", .@"issues.state", .@"issues.layout" => {},
    }
    return .{ .request = {} };
}

/// The issue `id` is selected: the row of the list, an issue the detail named, or the one the
/// sheet New Issue made.
pub fn selectIssue(app: *Window, id: []const u8) void {
    // A text edited or a comment typed is of the issue that was selected.
    if (!core.optionalEql(app.issues_area.selected.get(), id)) {
        endIssueEdits(app);
        forgetComment(app);
        forgetSearches(app);
    }
    app.issues_area.selected.set(app.gpa, id);
}

// ---- the detail's texts, edited in place ----

/// `prepare` of `Op.EditIssueText`: an issue is selected, which the issues read hold.
pub fn textEditable(app: *const Window, _: Rt.Call(.@"Op.EditIssueText")) Rt.Prepared(.@"Op.EditIssueText") {
    if (selectedIssue(app) == null) return invalid(.@"Op.EditIssueText", "no issue is selected");
    return .{ .request = {} };
}

/// The title or the description of the issue selected is edited, the form holding it as it is,
/// the description as the document read from it, or the edit ends unwritten, as `action` says.
pub fn editIssueText(app: *Window, action: M.CallAction(.@"Op.EditIssueText")) void {
    switch (action) {
        .@"issue.text.edit" => |choice| {
            // `prepare` refused a call with no issue selected, in the same message.
            const issue = selectedIssue(app).?;
            app.issues_area.editing.insert(choice.issueText);
            switch (choice.issueText) {
                .title => app.forms.edit(.IssueForm, .{ .title = issue.title }),
                .description => {
                    app.issues_area.description_edits = issue.descriptionEdits;
                    app.issues_area.description_changed = false;
                    readDescription(app, issue.description);
                },
            }
        },
        .@"issue.text.cancel" => |choice| endIssueEdit(app, choice.issueText),
    }
}

/// The form's description is the document read from `text`, which a write compares with.
fn readDescription(app: *Window, text: []const u8) void {
    app.issues_area.description_read.set(app.gpa, text);
    const document = must(markdown.read(app.gpa, text));
    defer markdown.free(app.gpa, document);
    app.forms.edit(.IssueForm, .{ .description = document });
}

/// The edit of `text` ends: its field of the form holds nothing again.
pub fn endIssueEdit(app: *Window, text: t.IssueText) void {
    app.issues_area.editing.remove(text);
    if (text == .description) {
        app.issues_area.description_changed = false;
        app.issues_area.description_read.clear();
    }
    var values = app.forms.get(.IssueForm) orelse return;
    switch (text) {
        .title => values.title = null,
        .description => values.description = null,
    }
    app.forms.set(.IssueForm, values);
}

/// Every edit of a text of the issue selected ends.
fn endIssueEdits(app: *Window) void {
    endIssueEdit(app, .title);
    endIssueEdit(app, .description);
}

/// The issue selected, of the issues read.
fn selectedIssue(app: *const Window) ?t.Issue {
    return issueOf(app, app.issues_area.selected.get() orelse return null);
}

/// The address of the link `choice` names of the text of the issue selected, as its document reads
/// it, in `a`: a link is the runs of a block, one after another, that link to the same address. Null
/// where there is no such link, or its address is no page of the web, as GitHub Desktop opens a link
/// of Markdown it draws only where it is one (`sandboxed-markdown.tsx`, docs/decisions.md): a
/// relative address, which no page of the issue resolves, or another scheme's, which starts a
/// program a text should not start at a click.
pub fn textLink(a: Allocator, app: *const Window, choice: t.IssueLinkChoice) ?[]const u8 {
    const issue = selectedIssue(app) orelse return null;
    const text = if (choice.comment) |place|
        if (place < issue.comments.len) issue.comments[place].text else return null
    else
        issue.description;
    const document = must(markdown.read(a, text));
    var place: u32 = 0;
    for (document.blocks) |block| {
        var previous: []const u8 = "";
        for (block.runs) |run| {
            if (run.text.len == 0) continue;
            const begins = run.link.len != 0 and !eql(run.link, previous);
            previous = run.link;
            if (!begins) continue;
            if (place == choice.link) return if (ofTheWeb(run.link)) must(a.dupe(u8, run.link)) else null;
            place += 1;
        }
    }
    return null;
}

/// Whether `address` is a page of the web.
fn ofTheWeb(address: []const u8) bool {
    return std.ascii.startsWithIgnoreCase(address, "https:") or std.ascii.startsWithIgnoreCase(address, "http:");
}

// ---- the detail's changes ----

/// The request of `Op.EditIssue`: the change of the issue selected that `call` asks for, checked
/// against the issues read, in `a`. A title that is not valid fails with `Form.Invalid`, which its
/// field says; a change that names what the issues read hold none of, or changes nothing, with
/// `Input.Invalid`, whose route is quiet.
pub fn issueEdit(a: Allocator, app: *const Window, call: Rt.Call(.@"Op.EditIssue")) Rt.Prepared(.@"Op.EditIssue") {
    const op = .@"Op.EditIssue";
    // A card names its issue, selected or not.
    if (call.action == .@"issue.move") return moveRequest(a, app, call.action.@"issue.move");
    const issue = selectedIssue(app) orelse return invalid(op, "no issue is selected");
    const read = app.issues.get().?;
    const change: t.IssueChange = switch (call.action) {
        .@"issue.text.save" => |choice| text: {
            const values = app.forms.get(.IssueForm) orelse t.IssueFields{};
            if (!app.issues_area.editing.contains(choice.issueText)) return invalid(op, "the text is not edited");
            break :text switch (choice.issueText) {
                .title => title: {
                    if (forms.titleError(values.title)) |why| return .{ .fail = .{
                        .name = .@"Form.Invalid",
                        .cause = must(a.print("title: {s}", .{why})),
                    } };
                    break :title .{ .title = forms.trimmed(values.title) };
                },
                .description => .{ .description = .{
                    .text = written(a, values.description, app.issues_area.description_read.get() orelse ""),
                    .edits = app.issues_area.description_edits,
                } },
            };
        },
        .@"issue.labels" => |picked| labels: {
            var wanted: Names = .empty;
            for (picked.labels) |place| {
                if (place >= read.labels.len) return invalid(op, forms.no_such_label);
                must(wanted.put(a, read.labels[place], {}));
            }
            for (picked.newLabels) |name| {
                if (forms.labelError(name)) |why| return invalid(op, why);
                const label = forms.trimmed(name);
                if (label.len != 0) must(wanted.put(a, label, {}));
            }
            var had: Names = .empty;
            for (issue.labels) |place| must(had.put(a, read.labels[place], {}));
            break :labels .{ .labels = additions(a, had.keys(), wanted.keys()) };
        },
        .@"issue.milestone" => |picked| .{ .milestone = .{ .id = if (forms.idOf(picked.milestone)) |id| id: {
            if (forms.openMilestone(read, id) == null) return invalid(op, forms.not_open_milestone);
            break :id id;
        } else null } },
        .@"issue.parent" => |picked| .{ .parent = .{ .id = if (forms.idOf(picked.parent)) |id| id: {
            if (forms.parentError(read, issue.id, id)) |why| return invalid(op, why);
            break :id id;
        } else null } },
        .@"issue.blockedBy" => |picked| blockers: {
            var wanted: Names = .empty;
            for (picked.blockedBy) |id| {
                // One that blocks it already stays, whatever else changed.
                if (!forms.contains(issue.blockedBy, id)) if (forms.blockerError(a, read, issue.id, id)) |why|
                    return invalid(op, why);
                must(wanted.put(a, id, {}));
            }
            break :blockers .{ .blockedBy = additions(a, issue.blockedBy, wanted.keys()) };
        },
        .@"issue.move" => unreachable,
    };
    switch (change) {
        .labels, .blockedBy => |both| if (both.add.len == 0 and both.remove.len == 0)
            return invalid(op, "nothing changes"),
        else => {},
    }
    return .{ .request = uim.typed.clone(a, t.IssueEdit{ .issue = issue.id, .change = change }) };
}

/// The request of `Op.CommentOnIssue`: the comment the form holds, written as Markdown, without the
/// white space around it, on the issue selected. The form needs a comment to be valid, which
/// `prepare` checked.
pub fn commentRequest(a: Allocator, app: *const Window) Rt.Prepared(.@"Op.CommentOnIssue") {
    const op = .@"Op.CommentOnIssue";
    const issue = selectedIssue(app) orelse return invalid(op, "no issue is selected");
    const values = app.forms.get(.IssueForm) orelse t.IssueFields{};
    const text = forms.trimmed(written(a, values.comment, ""));
    return .{ .request = uim.typed.clone(a, t.IssueEdit{ .issue = issue.id, .change = .{ .comment = text } }) };
}

/// `document` written as Markdown, in `a`: each block as `as_read` has it where it is as it was
/// read from there, the others anew (`markdown.write`); empty for none.
fn written(a: Allocator, document: ?t.Document, as_read: []const u8) []const u8 {
    return must(markdown.write(a, document orelse return "", as_read));
}

/// The request of `Op.CloseIssue` and `Op.ReopenIssue`: the issue selected, in the state `to`,
/// which it is not in.
pub fn stateRequest(a: Allocator, comptime op: M.Operation, app: *const Window, to: t.IssueState) Rt.Prepared(op) {
    const issue = selectedIssue(app) orelse return invalid(op, "no issue is selected");
    if (issue.state == to) return invalid(op, "the issue is in that state already");
    return .{ .request = uim.typed.clone(a, t.IssueEdit{ .issue = issue.id, .change = .{ .state = to } }) };
}

/// A comment was written: the field "Add a comment" is empty again, and says nothing.
pub fn commented(app: *Window) void {
    forgetComment(app);
}

/// The field "Add a comment" holds nothing, untouched.
fn forgetComment(app: *Window) void {
    var values = app.forms.get(.IssueForm) orelse return;
    values.comment = null;
    app.forms.set(.IssueForm, values);
    app.touched.getPtr(.IssueForm).unset(@backingInt(M.FieldOf(.IssueForm).comment));
}

/// The search fields that find the parent and the blockers of the issue selected hold nothing.
fn forgetSearches(app: *Window) void {
    var values = app.forms.get(.IssueForm) orelse return;
    values.parentSearch = null;
    values.blockedBySearch = null;
    app.forms.set(.IssueForm, values);
}

/// What the conditions of Close Issue and Reopen Issue read of the issue selected: its state,
/// whether an issue under it is open, and whether one above it is closed, as git-native-issuez
/// finds them; and what Edit Columns reads, where the workflow states come from.
pub fn live(app: *const Window) t.IssuesLive {
    const read = app.issues.get() orelse return .{};
    const source: t.IssuesLive = .{ .workflowSource = read.workflowSource };
    const issue = selectedIssue(app) orelse return source;
    var out: t.IssuesLive = .{ .selected = issue.state, .workflowSource = read.workflowSource };
    // Above it: a loop someone else made ends.
    var up = issue.parent;
    var steps: usize = 0;
    while (up) |id| : (steps += 1) {
        if (steps > read.issues.len) break;
        const above = issueOf(app, id) orelse break;
        if (above.state == .closed) out.closedAbove = true;
        up = above.parent;
    }
    // Under it: each issue whose parents lead to it.
    for (read.issues) |other| {
        if (other.state != .open or eql(other.id, issue.id)) continue;
        var parent = other.parent;
        var hops: usize = 0;
        while (parent) |id| : (hops += 1) {
            if (hops > read.issues.len) break;
            if (eql(id, issue.id)) {
                out.openSubIssues = true;
                break;
            }
            parent = (issueOf(app, id) orelse break).parent;
        }
    }
    return out;
}

/// What `wanted` gives that `had` lacks, and takes away of `had`.
fn additions(a: Allocator, had: []const []const u8, wanted: []const []const u8) t.Additions {
    var add: std.ArrayList([]const u8) = .empty;
    var remove: std.ArrayList([]const u8) = .empty;
    for (wanted) |x| if (!forms.contains(had, x)) must(add.append(a, x));
    for (had) |x| if (!forms.contains(wanted, x)) must(remove.append(a, x));
    return .{ .add = add.items, .remove = remove.items };
}

/// A write of the description failed as it was edited since it was read, and the issues were read
/// again: the detail shows it as it is now, the field keeps the document edited, and a write of it
/// expects it as it is now. A document with nothing edited, which writes as the text it was read
/// from, is read again from the description as it is now: there is nothing typed to keep.
pub fn descriptionReread(app: *Window) void {
    if (!app.issues_area.editing.contains(.description)) return;
    const issue = selectedIssue(app) orelse return;
    app.issues_area.description_edits = issue.descriptionEdits;
    app.issues_area.description_changed = true;
    var arena: std.heap.ArenaAllocator = .init(app.gpa);
    defer arena.deinit();
    const was = app.issues_area.description_read.get() orelse "";
    const values = app.forms.get(.IssueForm) orelse return;
    if (eql(written(arena.allocator(), values.description, was), was)) readDescription(app, issue.description);
}

/// A call of `Op.EditIssue` is done: the text it wrote is edited no more.
pub fn issueEdited(app: *Window, action: M.CallAction(.@"Op.EditIssue")) void {
    switch (action) {
        .@"issue.text.save" => |choice| endIssueEdit(app, choice.issueText),
        else => {},
    }
}

/// The issues read of the working tree open take the place of those read before. The labels the
/// sheet New Issue has picked stay picked, by their names: the field names each by its place in the
/// labels read, which a read moves, and one no issue has any more is a new label of the sheet.
pub fn takeIssues(app: *Window, read: t.Issues) void {
    if (app.forms.get(.NewIssueDialog)) |v| if (app.issues.get()) |before| {
        var arena: std.heap.ArenaAllocator = .init(app.gpa);
        defer arena.deinit();
        const a = arena.allocator();
        var places: std.ArrayList(u32) = .empty;
        var named: std.ArrayList([]const u8) = .empty;
        must(named.appendSlice(a, v.newLabels orelse &.{}));
        for (v.labels orelse &.{}) |place| {
            if (place >= before.labels.len) continue;
            const name = before.labels[place];
            const now = for (read.labels, 0..) |label, i| {
                if (eql(label, name)) break i;
            } else null;
            if (now) |i| must(places.append(a, @intCast(i))) else must(named.append(a, name));
        }
        app.forms.edit(.NewIssueDialog, .{ .labels = places.items, .newLabels = named.items });
    };
    app.issues.set(app.gpa, read);
    // The issue whose texts are edited is gone: the edits end.
    if (selectedIssue(app) == null) endIssueEdits(app);
}

// ---- the sheet New Issue ----

/// The request of `Op.CreateIssue`: the issue the sheet New Issue holds, whose form `prepare`
/// checked, its labels by their names, each once and in the order of the names, and the issues
/// that block it each once, all in `a`.
pub fn newIssue(a: Allocator, app: *const Window) t.NewIssue {
    const v = app.forms.get(.NewIssueDialog) orelse uim.FormStore(M).initial(.NewIssueDialog);
    const read = app.issues.get() orelse t.Issues{};
    var labels: Names = .empty;
    for (v.labels orelse &.{}) |place| if (place < read.labels.len) must(labels.put(a, read.labels[place], {}));
    for (v.newLabels orelse &.{}) |name| {
        const label = forms.trimmed(name);
        if (label.len != 0) must(labels.put(a, label, {}));
    }
    std.mem.sort([]const u8, labels.keys(), {}, lessThan);
    var blockers: Names = .empty;
    for (v.blockedBy orelse &.{}) |id| must(blockers.put(a, forms.trimmed(id), {}));
    return uim.typed.clone(a, t.NewIssue{
        .title = forms.trimmed(v.title),
        .description = written(a, v.description, ""),
        .labels = labels.keys(),
        .milestone = forms.idOf(v.milestone),
        .parent = forms.idOf(v.parent),
        .blockedBy = blockers.keys(),
    });
}

/// The view model of the sheet New Issue: what its fields offer, of the issues read, and what its
/// form picked of them.
pub fn newIssueModel(a: Allocator, app: *const Window) t.NewIssueModel {
    const v = app.forms.get(.NewIssueDialog) orelse uim.FormStore(M).initial(.NewIssueDialog);
    const read = app.issues.get() orelse t.Issues{};
    const labels = must(a.alloc(t.LabelItem, read.labels.len));
    for (labels, read.labels, 0..) |*item, name, place| item.* = .{
        .name = name,
        .selected = std.mem.findScalar(u32, v.labels orelse &.{}, @intCast(place)) != null,
    };
    const milestone = forms.idOf(v.milestone);
    var milestones: std.ArrayList(t.MilestoneOption) = .empty;
    for (read.milestones) |m| if (m.status == .open) must(milestones.append(a, .{
        .id = m.id,
        .name = m.name,
        .selected = core.optionalEql(milestone, m.id),
    }));
    const parent = forms.idOf(v.parent);
    const blocked_by = v.blockedBy orelse &.{};
    var parents: std.ArrayList(Candidate) = .empty;
    const blockers = must(a.alloc(Candidate, read.issues.len));
    for (read.issues, blockers) |issue, *blocker| {
        if (forms.parentError(read, null, issue.id) == null)
            must(parents.append(a, .{ .issue = issue, .picked = core.optionalEql(parent, issue.id) }));
        blocker.* = .{ .issue = issue, .picked = holdsId(blocked_by, issue.id) };
    }
    var blocked_links: std.ArrayList(t.IssueLink) = .empty;
    for (blocked_by) |id| if (forms.issueIndex(read, forms.trimmed(id))) |place|
        must(blocked_links.append(a, linkOf(read.issues[place])));
    return .{
        .title = M.texts.new_issue,
        .primary = M.texts.create_issue,
        .labels = labels,
        .milestones = milestones.items,
        .parent = if (parent) |id| if (forms.issueIndex(read, id)) |at| linkOf(read.issues[at]) else null else null,
        .blockedBy = blocked_links.items,
        .parentPicker = picker(a, parents.items, v.parentSearch, .one),
        .blockerPicker = picker(a, blockers, v.blockedBySearch, .several),
        .completion = Window.completion(a, app, .NewIssueDialog),
        .completionHelp = Window.completionHelp(.NewIssueDialog),
    };
}

/// An issue a field that finds issues can take, and whether the field holds it.
const Candidate = struct { issue: t.Issue, picked: bool };

/// How many issues a field that finds issues holds: one at most, or several.
const Holds = enum { one, several };

/// Whether the ids of a field, `ids`, hold `id`, each without the white space around it.
fn holdsId(ids: []const []const u8, id: []const u8) bool {
    for (ids) |x| if (eql(forms.trimmed(x), id)) return true;
    return false;
}

/// The field that finds an issue, of `candidates`, in the list's order, by what is `typed` in its
/// search field: those that match it, the closest first, as `t.IssuePicker.matches` says; a field
/// of `one` issue at most starts its list with None while nothing is typed.
fn picker(a: Allocator, candidates: []const Candidate, typed: ?[]const u8, holds: Holds) t.IssuePicker {
    const text = forms.trimmed(typed);
    const Ranked = struct {
        score: fuzzy.Score,
        candidate: Candidate,

        fn closer(_: void, x: @This(), y: @This()) bool {
            return x.score.closer(y.score);
        }
    };
    var ranked: std.ArrayList(Ranked) = .empty;
    for (candidates) |candidate| if (closeness(candidate.issue, text)) |score|
        must(ranked.append(a, .{ .score = score, .candidate = candidate }));
    // Stable: those as close as each other stay in the list's order.
    std.mem.sort(Ranked, ranked.items, {}, Ranked.closer);
    const listed = must(a.alloc(t.IssueMatch, ranked.items.len));
    for (listed, ranked.items) |*match, r| match.* = .{
        .id = r.candidate.issue.id,
        .shortId = r.candidate.issue.shortId,
        .title = r.candidate.issue.title,
        .state = r.candidate.issue.state,
        .picked = r.candidate.picked,
    };
    const none = holds == .one and text.len == 0;
    return .{
        .matches = listed,
        .none = none,
        .empty = if (listed.len == 0 and !none) texts.nonePickable(text.len != 0) else null,
    };
}

/// How close `issue` is to `typed`: its title as `fuzzy` ranks it, or an id that starts with it,
/// with a `#` before it or not, as close as a title that does; null where neither matches.
fn closeness(issue: t.Issue, typed: []const u8) ?fuzzy.Score {
    const id = if (typed.len != 0 and typed[0] == '#') typed[1..] else typed;
    if (id.len != 0 and std.ascii.startsWithIgnoreCase(issue.id, id)) return .{ .tier = .prefix };
    return fuzzy.score(issue.title, typed);
}

/// Names, each once, in the order they were put.
const Names = std.StringArrayHashMapUnmanaged(void);

fn lessThan(_: void, x: []const u8, y: []const u8) bool {
    return std.mem.lessThan(u8, x, y);
}

/// The search text, which issues the list shows, the label, or the layout, as `action` sets it.
pub fn filterIssues(app: *Window, action: M.CallAction(.@"Op.FilterIssues")) void {
    const area = &app.issues_area;
    switch (action) {
        .@"issues.search" => |typed| {
            const text = std.mem.trim(u8, typed.search, " \t\n");
            if (text.len == 0) area.search.clear() else area.search.set(app.gpa, text);
        },
        .@"issues.state" => |choice| area.state = choice.state,
        .@"issues.layout" => |choice| area.layout = choice.issuesLayout,
        .@"issues.label" => |choice| if (choice.label) |place| {
            // `prepare` refused a place the labels read don't have, in the same message.
            area.label.set(app.gpa, app.issues.get().?.labels[place]);
        } else area.label.clear(),
    }
}

fn invalid(comptime op: M.Operation, cause: []const u8) Rt.Prepared(op) {
    return .{ .fail = .{ .name = .@"Input.Invalid", .cause = cause } };
}

// ---- the board ----

/// The request of `Op.EditIssue` that moves the issue of a card as `choice` says, checked against
/// the board of the issues read, as git-native-issuez's board checks a drop: the issue is one of
/// them; the column is one of the board's, and one a card of another column lands in; the card it
/// lands before is another of that column's; the issue goes to done work only while no issue under
/// it is open, and out of it only while no issue above it is closed; and it lands somewhere else
/// than it is, as a write of the place it has would still write its key. Else it fails with
/// `Input.Invalid`, whose route is quiet.
fn moveRequest(a: Allocator, app: *const Window, choice: t.IssueMoveChoice) Rt.Prepared(.@"Op.EditIssue") {
    const op = .@"Op.EditIssue";
    const read = app.issues.get() orelse return invalid(op, "no issues were read");
    const index = indexOf(a, read);
    const place = index.get(choice.issue) orelse return invalid(op, "the repository has no such issue");
    const issue = read.issues[place];
    const states: u32 = @intCast(read.workflowStates.len);
    if (choice.column > states) return invalid(op, "the board has no such column");
    const done = choice.column == states;
    const columns = boardOf(a, read);
    const cards = columns[choice.column].items;
    const at = std.mem.findScalar(u32, cards, place);
    if (at == null and !done and choice.column >= @min(read.configuredStates, states))
        return invalid(op, "git's config names no such workflow state");
    const family = kinOf(a, read, &index);
    if (done and issue.state == .open and family.open_under[place])
        return invalid(op, "an issue under it is open");
    if (!done and issue.state == .closed and family.closed_above[place])
        return invalid(op, "an issue above it is closed");
    if (choice.before) |id| {
        const anchor = index.get(id) orelse return invalid(op, "the repository has no such issue");
        if (anchor == place) return invalid(op, "a card lands before another");
        if (std.mem.findScalar(u32, cards, anchor) == null) return invalid(op, "the column has no such card");
    }
    // Where it is: right before the card it names, or last.
    if (at) |i| {
        const next: ?[]const u8 = if (i + 1 < cards.len) read.issues[cards[i + 1]].id else null;
        if (core.optionalEql(next, choice.before)) return invalid(op, "the card would land where it is");
    }
    const move: t.IssueMove = .{
        .to = if (done) .done else .{ .workflow = read.workflowStates[choice.column] },
        .place = if (choice.before) |id| .{ .before = id } else .last,
    };
    return .{ .request = uim.typed.clone(a, t.IssueEdit{ .issue = issue.id, .change = .{ .move = move } }) };
}

/// The column of the board `issue` of `read` is in, by its place in the board's columns: done
/// work, the last, for one that is done, else its workflow state's; none where `read` names no
/// workflow state of it.
fn columnOf(read: t.Issues, issue: t.Issue) ?u32 {
    const states: u32 = @intCast(read.workflowStates.len);
    if (issue.state == .closed) return states;
    const place = issue.workflow orelse 0;
    return if (place < states) place else null;
}

/// The issues of `read` on the board, by their places, a column per workflow state and done work
/// last, each in the person's order (`rankLess`).
fn boardOf(a: Allocator, read: t.Issues) []std.ArrayList(u32) {
    const columns = must(a.alloc(std.ArrayList(u32), read.workflowStates.len + 1));
    @memset(columns, .empty);
    for (read.issues, 0..) |issue, place| if (columnOf(read, issue)) |c| must(columns[c].append(a, @intCast(place)));
    for (columns) |column| std.mem.sort(u32, column.items, read, rankLess);
    return columns;
}

/// The order of `git issue ls --sort rank` (`Issue.rank`), of the issues of `read` at `x` and `y`:
/// those with a key first, by their keys' bytes, then those without, the oldest made first; by id
/// where two are the same.
fn rankLess(read: t.Issues, x: u32, y: u32) bool {
    const one = read.issues[x];
    const other = read.issues[y];
    const by: std.math.Order = if (one.rank != null and other.rank != null)
        std.mem.order(u8, one.rank.?, other.rank.?)
    else if (one.rank != null)
        .lt
    else if (other.rank != null)
        .gt
    else
        std.math.order(one.author.time, other.author.time);
    return (if (by != .eq) by else std.mem.order(u8, one.id, other.id)) == .lt;
}

/// The moves of the calls of `running` that write one, put on `columns`, the board of `read`, in
/// the order the calls were made: each card at the place its move puts it, as the write will.
fn withMoves(
    a: Allocator,
    read: t.Issues,
    index: *const Index,
    columns: []std.ArrayList(u32),
    running: []const core.Running,
) void {
    const Moved = struct {
        call: u64,
        issue: []const u8,
        move: t.IssueMove,

        fn earlier(_: void, x: @This(), y: @This()) bool {
            return x.call < y.call;
        }
    };
    var moves: std.ArrayList(Moved) = .empty;
    for (running) |*r| {
        const call = r.call(.@"Op.EditIssue") orelse continue;
        const edit = call.request orelse continue;
        switch (edit.change) {
            .move => |move| must(moves.append(a, .{ .call = r.id, .issue = edit.issue, .move = move })),
            else => {},
        }
    }
    std.mem.sort(Moved, moves.items, {}, Moved.earlier);
    for (moves.items) |moved| {
        const place = index.get(moved.issue) orelse continue;
        const to: u32 = switch (moved.move.to) {
            .done => @intCast(read.workflowStates.len),
            .workflow => |name| for (read.workflowStates, 0..) |state, i| {
                if (eql(state, name)) break @intCast(i);
            } else continue,
        };
        for (columns) |*column| if (std.mem.findScalar(u32, column.items, place)) |i| {
            _ = column.orderedRemove(i);
        };
        const cards = &columns[to];
        const at: usize = switch (moved.move.place) {
            .last => cards.items.len,
            inline .before, .after => |id, side| at: {
                const anchor = index.get(id) orelse break :at cards.items.len;
                const i = std.mem.findScalar(u32, cards.items, anchor) orelse break :at cards.items.len;
                break :at if (side == .after) i + 1 else i;
            },
        };
        must(cards.insert(a, at, place));
    }
}

/// Of each issue of `read`, by its place: whether an issue under it is open, and whether one
/// above it is closed, as git-native-issuez finds them.
const Kin = struct { open_under: []bool, closed_above: []bool };

fn kinOf(a: Allocator, read: t.Issues, index: *const Index) Kin {
    const kin: Kin = .{
        .open_under = must(a.alloc(bool, read.issues.len)),
        .closed_above = must(a.alloc(bool, read.issues.len)),
    };
    @memset(kin.open_under, false);
    @memset(kin.closed_above, false);
    for (read.issues, 0..) |issue, place| {
        var up = issue.parent;
        // A loop someone else made ends.
        var hops: usize = 0;
        while (up) |id| : (hops += 1) {
            if (hops > read.issues.len) break;
            const above = index.get(id) orelse break;
            if (issue.state == .open) kin.open_under[above] = true;
            if (read.issues[above].state == .closed) kin.closed_above[place] = true;
            up = read.issues[above].parent;
        }
    }
    return kin;
}

/// The columns of the board of `read`, with the moves of `running` on them, of the issues the
/// filter shows, each card at its place.
fn boardColumns(
    a: Allocator,
    app: *const Window,
    read: t.Issues,
    index: *const Index,
    sub_issues: SubIssues,
    running: []const core.Running,
) []const t.IssueColumnItem {
    const columns = boardOf(a, read);
    withMoves(a, read, index, columns, running);
    const family = kinOf(a, read, index);
    const states: u32 = @intCast(read.workflowStates.len);
    const selected = app.issues_area.selected.get();
    const items = must(a.alloc(t.IssueColumnItem, columns.len));
    for (items, columns, 0..) |*item, column, c| {
        const done = c == states;
        var cards: std.ArrayList(t.IssueCard) = .empty;
        for (column.items) |place| {
            // In done work, or out of it, as its move puts it.
            var issue = read.issues[place];
            issue.state = if (done) .closed else .open;
            if (!showsIssue(app, issue)) continue;
            must(cards.append(a, .{
                .id = issue.id,
                .shortId = issue.shortId,
                .forgeIds = texts.forgeIds(a, issue.forgeIds),
                .title = issue.title,
                .state = issue.state,
                .labels = issue.labels,
                .assignees = assigneesOf(a, read, issue),
                .subIssuesDone = sub_issues.done[place],
                .subIssuesTotal = sub_issues.total[place],
                .progress = sub_issues.progress(a, place),
                .blocked = blocked(read, index, issue),
                .selected = core.optionalEql(selected, issue.id),
                .staysOpen = read.issues[place].state == .open and family.open_under[place],
                .staysDone = read.issues[place].state == .closed and family.closed_above[place],
            }));
        }
        const hidden: ?[]const u8 = switch (app.issues_area.state) {
            .open => if (done) M.texts.done_work_hidden else null,
            .closed => if (done) null else M.texts.open_work_hidden,
        };
        item.* = .{
            .name = if (done) M.texts.done_work else read.workflowStates[c],
            .done = done,
            .count = @intCast(cards.items.len),
            .cards = cards.items,
            .empty = if (cards.items.len != 0) null else hidden orelse M.texts.no_cards,
            .takesCards = done or c < @min(read.configuredStates, states),
        };
    }
    return items;
}

/// The columns of the board the issue of `read` at `place` can be moved to, as its detail offers
/// them: each with the move a pick of it sends, last in that column, none for the column it is in,
/// with the moves of `running` on the board, and none for one it lands not in, as a card of the
/// board lands not.
fn workflowOptions(
    a: Allocator,
    read: t.Issues,
    index: *const Index,
    running: []const core.Running,
    place: u32,
) []const t.WorkflowOption {
    const columns = boardOf(a, read);
    withMoves(a, read, index, columns, running);
    const family = kinOf(a, read, index);
    const issue = read.issues[place];
    const stays_open = issue.state == .open and family.open_under[place];
    const stays_done = issue.state == .closed and family.closed_above[place];
    const states: u32 = @intCast(read.workflowStates.len);
    const options = must(a.alloc(t.WorkflowOption, columns.len));
    for (options, columns, 0..) |*option, column, c| {
        const done = c == states;
        const here = std.mem.findScalar(u32, column.items, place) != null;
        const takes = (done or c < @min(read.configuredStates, states)) and (if (done) !stays_open else !stays_done);
        option.* = .{
            .name = if (done) M.texts.done_work else read.workflowStates[c],
            .done = done,
            .selected = here,
            .move = if (here or !takes) null else .{ .issue = issue.id, .column = @intCast(c) },
        };
    }
    return options;
}

/// Who `issue` of `read` is assigned to, as a card names them: "@" and the login of the default
/// mirror's forge where `read` knows it, else the part of the e-mail address before its `@`.
fn assigneesOf(a: Allocator, read: t.Issues, issue: t.Issue) []const []const u8 {
    const names = must(a.alloc([]const u8, issue.assignees.len));
    for (names, issue.assignees) |*name, email| {
        const login = for (read.logins) |known| {
            if (eql(known.email, email)) break known.login;
        } else email[0 .. std.mem.findScalar(u8, email, '@') orelse email.len];
        name.* = texts.assignee(a, login);
    }
    return names;
}

// ---- what is read of them ----

/// The issue `id` of the issues read, if they hold it.
pub fn issueOf(app: *const Window, id: []const u8) ?t.Issue {
    const read = app.issues.get() orelse return null;
    for (read.issues) |issue| if (eql(issue.id, id)) return issue;
    return null;
}

/// The milestone `id` of the issues read, if they hold it.
fn milestoneOf(app: *const Window, id: []const u8) ?t.Milestone {
    const read = app.issues.get() orelse return null;
    for (read.milestones) |milestone| if (eql(milestone.id, id)) return milestone;
    return null;
}

/// The milestone whose issues alone the list shows: the one the sidebar selected, where the issues
/// read hold it.
pub fn shownMilestone(app: *const Window) ?t.Milestone {
    return milestoneOf(app, app.issues_area.milestone.get() orelse return null);
}

/// The label the list is filtered by, by its place in the labels read, where they have it.
fn shownLabel(app: *const Window) ?u32 {
    const name = app.issues_area.label.get() orelse return null;
    const read = app.issues.get() orelse return null;
    for (read.labels, 0..) |label, place| if (eql(label, name)) return @intCast(place);
    return null;
}

/// How many of the issues read are open: the count beside the row Issues.
pub fn openIssues(app: *const Window) usize {
    const read = app.issues.get() orelse return 0;
    var count: usize = 0;
    for (read.issues) |issue| count += @intFromBool(issue.state == .open);
    return count;
}

/// Whether the list shows `issue`, of the issues read: it is in the state the list shows and in
/// the milestone shown, has the label the list is filtered by, and holds the search text.
pub fn showsIssue(app: *const Window, issue: t.Issue) bool {
    const area = &app.issues_area;
    if (issue.state != area.state) return false;
    if (shownMilestone(app)) |milestone| if (!core.optionalEql(issue.milestone, milestone.id)) return false;
    if (shownLabel(app)) |label| if (std.mem.findScalar(u32, issue.labels, label) == null) return false;
    if (area.search.get()) |text| if (!matches(issue, text)) return false;
    return true;
}

/// Whether `issue` holds the search text `text`: its title holds it, whatever the case of its
/// letters, or its id starts with it, with a `#` before it or not.
fn matches(issue: t.Issue, text: []const u8) bool {
    if (std.ascii.findIgnoreCase(issue.title, text) != null) return true;
    const id = if (text[0] == '#') text[1..] else text;
    return id.len != 0 and std.ascii.startsWithIgnoreCase(issue.id, id);
}

/// Whether an open issue of `read` blocks `issue`.
fn blocked(read: t.Issues, index: *const Index, issue: t.Issue) bool {
    for (issue.blockedBy) |id| if (index.get(id)) |place| if (read.issues[place].state == .open) return true;
    return false;
}

/// The places of the issues read by their ids.
const Index = std.StringHashMapUnmanaged(u32);

fn indexOf(a: Allocator, read: t.Issues) Index {
    var index: Index = .empty;
    must(index.ensureTotalCapacity(a, @intCast(read.issues.len)));
    for (read.issues, 0..) |issue, place| index.putAssumeCapacity(issue.id, @intCast(place));
    return index;
}

// ---- the view models ----

/// The open milestones of the issues read as the sidebar's group Milestones lists them, by their
/// names, the one whose issues the area shows selected where `shown`, the area being the main
/// view shown.
pub fn milestoneItems(a: Allocator, app: *const Window, shown: bool) []const t.MilestoneItem {
    const read = app.issues.get() orelse return &.{};
    const selected: ?[]const u8 = if (!shown) null else if (shownMilestone(app)) |m| m.id else null;
    var items: std.ArrayList(t.MilestoneItem) = .empty;
    for (read.milestones) |milestone| {
        if (milestone.status != .open) continue;
        must(items.append(a, .{
            .id = milestone.id,
            .name = milestone.name,
            .done = milestone.done,
            .total = milestone.total,
            .progress = texts.progress(a, milestone.done, milestone.total),
            .selected = core.optionalEql(selected, milestone.id),
        }));
    }
    return items.items;
}

/// The view model of the area, framed by `chrome`.
pub fn model(a: Allocator, app: *const Window, chrome: t.Chrome, running: []const core.Running) t.IssuesModel {
    const area = &app.issues_area;
    const label = shownLabel(app);
    var out: t.IssuesModel = .{
        .chrome = chrome,
        .title = if (shownMilestone(app)) |milestone| milestone.name else M.texts.issues,
        .search = area.search.get() orelse "",
        .state = area.state,
        .layout = area.layout,
        .rowsLabel = "",
        .completionHelp = Window.completionHelp(.IssueForm),
    };
    const read = app.issues.get() orelse {
        for (running) |*r| if (r.call(.@"Op.ShowIssues") != null or r.call(.@"Op.ReadIssues") != null or
            r.call(.@"Op.ReadArrivedIssues") != null)
        {
            out.rowsLabel = texts.loading;
        };
        return out;
    };
    const labels = must(a.alloc(t.LabelItem, read.labels.len));
    for (labels, read.labels, 0..) |*item, name, place| item.* = .{
        .name = name,
        .selected = if (label) |shown| shown == place else false,
    };
    out.labels = labels;
    const index = indexOf(a, read);
    const sub_issues: SubIssues = .of(a, read, &index);
    const rows = issueRows(a, app, read, &index, sub_issues);
    out.rows = rows;
    if (area.layout == .board) out.columns = boardColumns(a, app, read, &index, sub_issues, running);
    out.rowsLabel = texts.issueCount(a, area.state, rows.len);
    if (rows.len == 0 and read.issues.len != 0) {
        out.empty = texts.noneShown(area.state, area.search.get() != null or label != null);
    }
    if (read.notPushed != 0 and app.st().remote) out.notPushed = texts.notPushed(a, read.notPushed);
    if (read.unmerged != 0) out.unmerged = texts.unmerged(a, read.unmerged);
    const selected = if (area.selected.get()) |id| index.get(id) else null;
    if (selected) |place| {
        out.issue = details(a, app, read, &index, running, place);
        out.completion = Window.completion(a, app, .IssueForm);
    } else out.placeholder = if (read.issues.len == 0) M.texts.no_issues_yet else M.texts.no_issue_selected;
    return out;
}

/// Of each issue of `read`, by its place, how many sub-issues it has, and how many of them are
/// done, whether the filter shows them or not.
const SubIssues = struct {
    done: []const u32,
    total: []const u32,

    fn of(a: Allocator, read: t.Issues, index: *const Index) SubIssues {
        const done = must(a.alloc(u32, read.issues.len));
        const total = must(a.alloc(u32, read.issues.len));
        @memset(done, 0);
        @memset(total, 0);
        for (read.issues) |issue| if (issue.parent) |id| if (index.get(id)) |p| {
            total[p] += 1;
            done[p] += @intFromBool(issue.state == .closed);
        };
        return .{ .done = done, .total = total };
    }

    /// Of the issue at `place`, in words: "1/3"; null where it has none.
    fn progress(sub_issues: SubIssues, a: Allocator, place: u32) ?[]const u8 {
        const total = sub_issues.total[place];
        return if (total != 0) texts.progress(a, sub_issues.done[place], total) else null;
    }
};

/// The rows of the issues the list shows, of `read`: each issue at the top in the order read, and
/// after it the rows of its sub-issues the list shows, in that order too, a level deeper. An issue
/// whose parent the list doesn't show is at the top.
fn issueRows(
    a: Allocator,
    app: *const Window,
    read: t.Issues,
    index: *const Index,
    sub_issues: SubIssues,
) []const t.IssueRow {
    const count = read.issues.len;
    const shown = must(a.alloc(bool, count));
    for (shown, read.issues) |*s, issue| s.* = showsIssue(app, issue);
    // Of each issue, the sub-issues the list shows, which follow its row.
    const under = must(a.alloc(std.ArrayList(u32), count));
    @memset(under, .empty);
    var top: std.ArrayList(u32) = .empty;
    for (read.issues, 0..) |issue, i| {
        const parent = if (issue.parent) |id| index.get(id) else null;
        if (!shown[i]) continue;
        const listed_under = if (parent) |p| (if (shown[p]) p else null) else null;
        if (listed_under) |p| must(under[p].append(a, @intCast(i))) else must(top.append(a, @intCast(i)));
    }
    // Depth first, each issue once, which a parent that is no ancestor of itself keeps so.
    const Visit = struct { place: u32, parent: ?u32, depth: u32 };
    var stack: std.ArrayList(Visit) = .empty;
    var it = std.mem.reverseIterator(top.items);
    while (it.next()) |place| must(stack.append(a, .{ .place = place, .parent = null, .depth = 0 }));
    const seen = must(a.alloc(bool, count));
    @memset(seen, false);
    var rows: std.ArrayList(t.IssueRow) = .empty;
    const selected = app.issues_area.selected.get();
    while (stack.pop()) |visit| {
        if (seen[visit.place]) continue;
        seen[visit.place] = true;
        const issue = read.issues[visit.place];
        const row: u32 = @intCast(rows.items.len);
        must(rows.append(a, .{
            .id = issue.id,
            .shortId = issue.shortId,
            .forgeIds = texts.forgeIds(a, issue.forgeIds),
            .title = issue.title,
            .state = issue.state,
            .labels = issue.labels,
            .parent = visit.parent,
            .depth = visit.depth,
            .folder = under[visit.place].items.len != 0,
            .subIssuesDone = sub_issues.done[visit.place],
            .subIssuesTotal = sub_issues.total[visit.place],
            .progress = sub_issues.progress(a, visit.place),
            .blocked = blocked(read, index, issue),
            .selected = core.optionalEql(selected, issue.id),
        }));
        var sub = std.mem.reverseIterator(under[visit.place].items);
        while (sub.next()) |place| must(stack.append(a, .{ .place = place, .parent = row, .depth = visit.depth + 1 }));
    }
    return rows.items;
}

/// The detail of the issue of `read` at `place`, the issue selected.
fn details(
    a: Allocator,
    app: *const Window,
    read: t.Issues,
    index: *const Index,
    running: []const core.Running,
    place: u32,
) t.IssueDetails {
    const issue = read.issues[place];
    var milestones: std.ArrayList(t.MilestoneOption) = .empty;
    for (read.milestones) |m| if (m.status == .open) must(milestones.append(a, .{
        .id = m.id,
        .name = m.name,
        .selected = core.optionalEql(issue.milestone, m.id),
    }));
    var parents: std.ArrayList(Candidate) = .empty;
    var blockers: std.ArrayList(Candidate) = .empty;
    for (read.issues) |other| {
        if (forms.parentError(read, issue.id, other.id) == null) must(parents.append(a, .{
            .issue = other,
            .picked = core.optionalEql(issue.parent, other.id),
        }));
        const blocks_it = forms.contains(issue.blockedBy, other.id);
        if (blocks_it or forms.blockerError(a, read, issue.id, other.id) == null)
            must(blockers.append(a, .{ .issue = other, .picked = blocks_it }));
    }
    const searched = app.forms.get(.IssueForm) orelse t.IssueFields{};
    var blocks: std.ArrayList(t.IssueLink) = .empty;
    for (read.issues) |other| for (other.blockedBy) |id| if (eql(id, issue.id)) {
        must(blocks.append(a, linkOf(other)));
        break;
    };
    var blocked_by: std.ArrayList(t.IssueLink) = .empty;
    for (issue.blockedBy) |id| if (index.get(id)) |at| must(blocked_by.append(a, linkOf(read.issues[at])));
    const known = referencesKnown(a, app);
    const comments = must(a.alloc(t.IssueCommentItem, issue.comments.len));
    for (comments, issue.comments) |*item, comment| item.* = .{
        .author = comment.author.name,
        .date = texts.when(a, comment.author, app.shared.now),
        .text = comment.text,
        .document = references.named(a, must(markdown.read(a, comment.text)), known),
    };
    const milestone: ?[]const u8 = if (issue.milestone) |id| for (read.milestones) |m| {
        if (eql(m.id, id)) break m.name;
    } else null else null;
    return .{
        .id = issue.id,
        .shortId = issue.shortId,
        .forgeIds = texts.forgeIds(a, issue.forgeIds),
        .title = issue.title,
        .state = issue.state,
        .workflow = if (issue.workflow) |state| read.workflowStates[state] else null,
        .workflowStates = workflowOptions(a, read, index, running, place),
        .author = issue.author.name,
        .date = texts.when(a, issue.author, app.shared.now),
        .labels = issue.labels,
        .milestone = milestone,
        .parent = if (issue.parent) |id| if (index.get(id)) |at| linkOf(read.issues[at]) else null else null,
        .blockedBy = blocked_by.items,
        .blocks = blocks.items,
        .description = issue.description,
        .document = references.named(a, must(markdown.read(a, issue.description)), known),
        .comments = comments,
        .commits = relatedCommits(a, app, issue),
        .editingTitle = app.issues_area.editing.contains(.title),
        .editingDescription = app.issues_area.editing.contains(.description),
        .descriptionChanged = if (app.issues_area.description_changed) texts.description_changed else null,
        .milestones = milestones.items,
        .parentPicker = picker(a, parents.items, searched.parentSearch, .one),
        .blockerPicker = picker(a, blockers.items, searched.blockedBySearch, .several),
    };
}

fn linkOf(issue: t.Issue) t.IssueLink {
    return .{ .id = issue.id, .shortId = issue.shortId, .title = issue.title, .state = issue.state };
}
