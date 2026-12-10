//! What a repository keeps of its issues and milestones under `refs/issues/`, as git-native-issuez
//! writes them, and `Git.Issues` reads them
//! (docs/adr/0286-issues-are-an-area-of-the-window.md).

const std = @import("std");
const status = @import("status.zig");
const texts = @import("../texts.zig");
const Author = status.Author;
const CommitInfo = status.CommitInfo;

/// The issues and milestones of the repository of the call's subject, and the labels and workflow
/// states they name. An issue names another, and a milestone, by its id; a label and a workflow
/// state by its place in the lists here.
pub const Issues = struct {
    /// Every issue that is not deleted, newest first, and by its id where two were made in the
    /// same second, as `git issue ls` lists them.
    issues: []const Issue = &.{},
    /// Every milestone, by its name.
    milestones: []const Milestone = &.{},
    /// The labels the issues have, by their names, each once.
    labels: []const []const u8 = &.{},
    /// The workflow states, in their order: those the settings name (`issue.workflowStates`), then
    /// those only an issue names, by their names.
    workflowStates: []const []const u8 = &.{},
    /// How many of `workflowStates`, the first, the settings name; the rest only an issue names,
    /// and a card is moved into none of them, as git-native-issuez's board moves none there.
    configuredStates: u32 = 0,
    /// Where the settings' workflow states come from.
    workflowSource: WorkflowSource = .defaults,
    /// How many issues are not pushed to the remote a fetch of the current branch uses, as
    /// git-native-issuez's status counts them (`git issue status`): written or changed here since
    /// they were last pushed there, or never pushed. Zero without a remote.
    notPushed: u32 = 0,
    /// How many issues git-native-issuez could not merge by itself, which `git issue` resolves:
    /// those a merge left with changes in conflict, and those of the remote a fetch of the current
    /// branch uses that it refused to merge (quarantined), unless one kept its own over them.
    unmerged: u32 = 0,
    /// The logins on the default mirror's forge of the people the issues name, their authors, the
    /// authors of their comments and their assignees, each e-mail once, as git-native-issuez
    /// mentions them in an issue's text (`@ada`): the login their `[person]` of `.gitissuez` has on
    /// that mirror, else the one the forge's noreply address names (`ada@users.noreply.github.com`).
    /// None without a default mirror, and none for a person neither gives one.
    logins: []const Login = &.{},
};

/// Where the workflow states the settings name come from, as git-native-issuez reads them: git's
/// config overrides `.gitissuez`, which overrides the defaults.
pub const WorkflowSource = enum {
    /// Neither names any: git-native-issuez's own, `backlog,ready,in-progress,review`.
    defaults,
    /// `[issue] workflowStates` of the work tree's `.gitissuez`, which is committed and shared.
    file,
    /// `issue.workflowStates` of git's config.
    gitConfig,
};

/// The workflow states `Git.EditWorkflowStates` writes to `[issue] workflowStates` of the work
/// tree's `.gitissuez`, unset where they are the defaults, and the issues it moves, in one batch,
/// all or none, from a state renamed to its new name. A name is lowercase letters, digits and `-`,
/// a letter first, at most 64 (`isWorkflowState`).
pub const WorkflowStatesEdit = struct {
    /// The states, in their order, each once; at least one.
    states: []const []const u8,
    /// The states renamed, each once: an issue in one, its own or, open and naming none, the first
    /// the settings named, is moved to its new name, one of `states`.
    renames: []const WorkflowRename = &.{},

    /// Why the edit is refused for what it holds alone, as the executor refuses it before it writes
    /// anything; null where it holds what it may.
    pub fn refusal(edit: WorkflowStatesEdit) ?WorkflowRefusal {
        if (edit.states.len == 0) return .{ .reason = .none };
        for (0..edit.states.len) |i| if (stateRefusal(edit.states, i)) |refused| return refused;
        for (edit.renames, 0..) |rename, i| {
            if (!isWorkflowState(rename.from)) return .{ .reason = .invalid, .name = rename.from };
            // A state is renamed to one of the list.
            for (edit.states) |state| {
                if (std.mem.eql(u8, state, rename.to)) break;
            } else return .{ .reason = .unlisted, .name = rename.to };
            for (edit.renames[0..i]) |before| {
                if (std.mem.eql(u8, before.from, rename.from)) return .{ .reason = .repeated, .name = rename.from };
                if (std.mem.eql(u8, before.to, rename.to)) return .{ .reason = .repeated, .name = rename.to };
            }
        }
        return null;
    }
};

/// Why the state at `at` of `states` is refused: it has no name, its name is none of a workflow
/// state, or a state before it has that name. Null where it is one the list may hold there.
pub fn stateRefusal(states: []const []const u8, at: usize) ?WorkflowRefusal {
    const state = states[at];
    if (state.len == 0) return .{ .reason = .unnamed };
    if (!isWorkflowState(state)) return .{ .reason = .invalid, .name = state };
    for (states[0..at]) |before| {
        if (std.mem.eql(u8, before, state)) return .{ .reason = .repeated, .name = state };
    }
    return null;
}

/// Whether `name` is one of a workflow state, as git-native-issuez takes it (`isSlug`): lowercase
/// letters, digits and `-`, a letter first, at most 64.
pub fn isWorkflowState(name: []const u8) bool {
    if (name.len == 0 or name.len > 64 or !std.ascii.isLower(name[0])) return false;
    for (name) |c| if (!std.ascii.isLower(c) and !std.ascii.isDigit(c) and c != '-') return false;
    return true;
}

/// What git-native-issuez says a workflow state's name is (`settings.workflow_states_rule`).
pub const workflow_states_rule = "states are lowercase letters, digits and '-'";

/// Why an edit of the workflow states is refused, before anything is written, with the name it is
/// refused for, where one is: the executor's refusal, and the error of a row of the dialog Edit
/// Columns, in the same words.
pub const WorkflowRefusal = struct {
    reason: Reason,
    name: []const u8 = "",

    pub const Reason = enum {
        /// The list names no state.
        none,
        /// A state has no name.
        unnamed,
        /// A name is not one of a workflow state.
        invalid,
        /// A state is renamed to one the list doesn't hold.
        unlisted,
        /// A name is in the list twice, or two renames are of one state or to one.
        repeated,
        /// The repository has no working tree, whose `.gitissuez` holds them.
        noWorkTree,
        /// git's config sets them, which overrides `.gitissuez`.
        overridden,
    };

    /// Why, in words, allocated in `a`.
    pub fn text(refusal: WorkflowRefusal, a: std.mem.Allocator) std.mem.Allocator.Error![]const u8 {
        return switch (refusal.reason) {
            .none => "the list names no workflow state",
            .unnamed => "a workflow state has no name",
            .invalid => std.fmt.allocPrint(a, "{s} is not a workflow state: {s}, a letter first", .{
                refusal.name,
                workflow_states_rule,
            }),
            .unlisted => std.fmt.allocPrint(a, "a state is renamed to {s}, which the list doesn't hold", .{
                refusal.name,
            }),
            .repeated => std.fmt.allocPrint(a, "{s} is named twice", .{refusal.name}),
            .noWorkTree => "the repository has no working tree, whose .gitissuez holds the workflow states",
            .overridden => "git's config sets issue.workflowStates, which overrides .gitissuez",
        };
    }
};

/// A workflow state in the list of the dialog Edit Columns: the name it is given, and the one it
/// had as the settings named it, which tells a rename, whose issues move with it, from a state
/// removed and another added; null for a state added.
pub const WorkflowColumn = struct {
    name: []const u8,
    was: ?[]const u8 = null,
};

/// A workflow state renamed: `from` is its name before, `to` its name in the new list.
pub const WorkflowRename = struct {
    from: []const u8,
    to: []const u8,
};

/// A person's login on the default mirror's forge.
pub const Login = struct {
    /// Their e-mail address, as an issue names them.
    email: []const u8,
    login: []const u8,
};

/// An issue is open work, or done: closed, or in a state git's config counts as done
/// (`issue.doneStates`, `wontfix` and `duplicate` where it names none).
pub const IssueState = enum {
    open,
    closed,

    /// Its words: "Open", "Closed", the list's choice of what it shows and the detail's state.
    pub fn text(state: IssueState) []const u8 {
        return switch (state) {
            .open => texts.issue_open,
            .closed => texts.issue_closed,
        };
    }

    /// The help of its choice over the list: "Show the open issues".
    pub fn help(state: IssueState) []const u8 {
        return switch (state) {
            .open => texts.issue_open_help,
            .closed => texts.issue_closed_help,
        };
    }
};

/// How the area Issues lays out the issues the filter shows: as a list, nested under their
/// parents, or as a board, a column per workflow state and done work last.
pub const IssuesLayout = enum {
    list,
    board,

    /// Its words, as the toolbar's control names it: "List", "Board".
    pub fn text(layout: IssuesLayout) []const u8 {
        return switch (layout) {
            .list => texts.issues_list,
            .board => texts.issues_board,
        };
    }

    /// The title of its item of View: "Show as List", "Show as Board".
    pub fn item(layout: IssuesLayout) []const u8 {
        return switch (layout) {
            .list => texts.show_as_list,
            .board => texts.show_as_board,
        };
    }
};

pub const Issue = struct {
    /// The id git-native-issuez gave it, whole: a UUID.
    id: []const u8,
    /// Its id as git-native-issuez shortens it, which `git issue` takes in its place: the first
    /// characters.
    shortId: []const u8,
    /// Its ids on the forges the repository's `.gitissuez` mirrors its issues to (`gh#40`), in the
    /// order it lists the mirrors: on each, the number the first of its `Provider-ID`s that names
    /// that mirror's repository gives, as git-native-issuez's `show` lists them.
    forgeIds: []const ForgeId = &.{},
    /// Its number on the default mirror's forge (the only mirror, or the one `[mirrors] default`
    /// names), which `#40` names; null where it is not there.
    number: ?u64 = null,
    /// Every `Provider-ID` of its history as it was written (`github:owner/repo#40`), its root's
    /// first.
    providerIds: []const []const u8 = &.{},
    title: []const u8,
    state: IssueState,
    /// Its labels, each by its place in `Issues.labels`, in the order of the names.
    labels: []const u32 = &.{},
    /// The id of its milestone, one of `Issues.milestones`: its own, else its parent's, which a
    /// sub-issue is in unless it names another or none. Null for none, one that is not there, and
    /// one given up (`retired`).
    milestone: ?[]const u8 = null,
    /// The id of the issue it is a sub-issue of, one of `Issues.issues`; null for none, or one that
    /// is not there or would make a cycle.
    parent: ?[]const u8 = null,
    /// The ids of the issues that block it, each of `Issues.issues`, open or done.
    blockedBy: []const []const u8 = &.{},
    /// Its workflow state, by its place in `Issues.workflowStates`: the one it names, else the
    /// first. Null for an issue that is done.
    workflow: ?u32 = null,
    /// Its place in the order the person gave the issues of its column, its workflow state's or
    /// done work's, as git-native-issuez writes it (`X-Rank`): a key of digits and lowercase
    /// letters. Null for one with none, and for one that is not valid. The order is
    /// `git issue ls --sort rank`'s: those with a key first, by their keys' bytes, then those
    /// without, the oldest made first; by id where two are the same.
    rank: ?[]const u8 = null,
    /// Who wrote it, and when.
    author: Author,
    /// The e-mail addresses of the people it is assigned to, in their order, as git-native-issuez
    /// names them (`X-Assignees`).
    assignees: []const []const u8 = &.{},
    /// The text under the title; empty for none.
    description: []const u8 = "",
    /// How many times its description was edited after it was written, as git-native-issuez
    /// counts them: an edit of it fails where it was edited since (`DescriptionEdit.edits`).
    descriptionEdits: u32 = 0,
    /// What was written on it, oldest first: no change of a field or of its state alone, and no
    /// comment deleted.
    comments: []const IssueComment = &.{},
    /// The commit it was closed with, as its `Fixed-By` names it, as it was written (`git issue
    /// close --fixed-by`): a sha or a part of one; null for none.
    fixedBy: ?[]const u8 = null,
};

/// The commits of the history of a commit that may be related to an issue, which
/// `Git.IssueCommits` finds: the commit its `Fixed-By` names, and those whose message holds one of
/// the texts that name it (docs/adr/0286-issues-are-an-area-of-the-window.md). The app core keeps
/// those whose message names it as the links of a message resolve them.
pub const IssueCommitsRequest = struct {
    /// The id of the issue, one of `Issues.issues`.
    issue: []const u8,
    /// The sha of the newest commit of the history searched, the whole of it: HEAD's.
    from: []const u8,
    /// The issue's `Fixed-By`; null for none.
    fixedBy: ?[]const u8 = null,
    /// The first characters of the issue's id, which every text that names it by its id holds,
    /// whatever the case of its letters.
    prefix: []const u8,
    /// The numbers of the issue on the forges, each once: a message that holds `#` and one of them
    /// with no digit after it may name it (`gh#40`, `#40`, `github:owner/repo#40`).
    numbers: []const u64 = &.{},
};

/// The commits `Git.IssueCommits` found, newest first, each once.
pub const IssueCommits = struct {
    /// The commit of the history searched whose sha the `Fixed-By` starts with, as git finds a
    /// commit by a part of its sha; null where it names none of it.
    fixedBy: ?[]const u8 = null,
    /// That commit first, then those whose message, the summary or the description, holds the
    /// issue's prefix whatever the case of its letters, or `#` and one of its numbers with no digit
    /// after it.
    commits: []const CommitInfo = &.{},
};

/// An issue's id on a forge a mirror of `.gitissuez` names: `gh#40`.
pub const ForgeId = struct {
    /// The mirror's name in `.gitissuez`.
    mirror: []const u8,
    /// What the id is shown with: the mirror's alias, else its name.
    label: []const u8,
    /// The issue's number on that forge.
    number: u64,
};

pub const IssueComment = struct {
    /// Who wrote it, and when.
    author: Author,
    text: []const u8,
};

/// An issue `Git.CreateIssue` writes, by whom git's identity names, now: its labels by their names,
/// the milestone, the parent and the issues that block it by their ids.
pub const NewIssue = struct {
    title: []const u8,
    /// The text under the title; empty for none.
    description: []const u8 = "",
    labels: []const []const u8 = &.{},
    /// An open milestone of `Issues.milestones`; null for none, and its parent's for a sub-issue.
    milestone: ?[]const u8 = null,
    parent: ?[]const u8 = null,
    blockedBy: []const []const u8 = &.{},
};

/// The issue `Git.CreateIssue` made.
pub const CreatedIssue = struct {
    /// The id git-native-issuez gave it, whole.
    id: []const u8,
};

/// A change of an issue `Git.EditIssue` writes, by whom git's identity names, now.
pub const IssueEdit = struct {
    /// The id of the issue, one of `Issues.issues`.
    issue: []const u8,
    change: IssueChange,
};

/// What a change of an issue changes. Labels and blockers are given and taken away, so that
/// those another gave or took meanwhile stay as they are.
pub const IssueChange = union(enum) {
    /// Its title, one line.
    title: []const u8,
    /// The text under its title, which fails where it was edited since it was read.
    description: DescriptionEdit,
    /// Labels, by their names.
    labels: Additions,
    /// An open milestone; none for none, not even its parent's.
    milestone: MaybeId,
    /// The issue it is a sub-issue of; none for none.
    parent: MaybeId,
    /// The issues that block it, by their ids.
    blockedBy: Additions,
    /// A comment on it, as it was written.
    comment: []const u8,
    /// Closed, or open again.
    state: IssueState,
    /// Closed, with the commit HEAD names as its `Fixed-By`, as `git issue close --fixed-by`
    /// writes it: the commit just made, whose message closes it. HEAD naming none, it is closed
    /// with none.
    closedByHead,
    /// To a workflow state or to done work, at a place in the person's order there.
    move: IssueMove,
};

/// An issue moved to a column, a workflow state's or done work's, and placed in the order there
/// (`Issue.rank`), as `git issue edit --workflow --before` writes it: its own change and the keys
/// of those the place needs keys for, in one write, all or none.
pub const IssueMove = struct {
    to: IssueColumn,
    place: IssuePlace,
};

/// A column of the issues: the open ones in a workflow state, or the done ones.
pub const IssueColumn = union(enum) {
    /// A workflow state of git's config, one of `Issues.workflowStates`, by its name. An issue that
    /// is done is open again in it.
    workflow: []const u8,
    /// Done work: an issue that is open is closed.
    done,
};

/// Where in its column's order an issue goes, among the others of the column. Those above it
/// that have no key get keys, as the order shows them.
pub const IssuePlace = union(enum) {
    /// Right before the issue of this id, in the order of that issue's column.
    before: []const u8,
    /// Right after the issue of this id, in the order of that issue's column.
    after: []const u8,
    /// After every other issue of the column.
    last,
};

/// A new description of an issue, written where it was edited as many times as `edits` says, as
/// the person read it; else `Git.EditIssue` fails with `Issue.Changed`, and writes nothing
/// (git-native-issuez's `expect_edits`).
pub const DescriptionEdit = struct {
    /// Empty for none.
    text: []const u8,
    edits: u32,
};

/// An issue or a milestone a change names, by its id; null for none.
pub const MaybeId = struct {
    id: ?[]const u8 = null,
};

/// Names or ids given, and taken away.
pub const Additions = struct {
    add: []const []const u8 = &.{},
    remove: []const []const u8 = &.{},
};

/// A text of an issue the detail edits in place.
pub const IssueText = enum { title, description };

/// Whether a milestone is worked on, done, or given up.
pub const MilestoneStatus = enum { open, completed, retired };

pub const Milestone = struct {
    /// The id git-native-issuez gave it, whole: a UUID.
    id: []const u8,
    name: []const u8,
    status: MilestoneStatus,
    /// Of the issues in it, those that have no sub-issue, its own and those of its issues':
    /// how many are done, and how many there are.
    done: u32,
    total: u32,
};
