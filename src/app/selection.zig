//! What a window has selected (`Selection`): the file and the diff shown of it, the text selected
//! of that diff, and the commits selected in the history with their files; and what is read of
//! it. The functions are the window's (`core.Window`), which names each.

const std = @import("std");
const Always = @import("uim").Always;
const core = @import("../app.zig");
const diffs = @import("diffs.zig");
const Held = @import("held.zig").Held;
const t = core.t;
const FileOf = core.FileOf;
/// The model of the window whose selection it is.
const Window = core.Window;

pub const Selection = struct {
    file: Held([]const u8) = .{},
    file_of: FileOf = .working,
    diff_shown: bool = false,
    diff_can_expand: bool = false,
    /// The diff that is shown, with its hunks.
    diff: Held(t.LoadedDiff) = .{},
    /// The diff that is shown was read hiding white space: its lines are no patch of the file.
    diff_hid_whitespace: bool = false,
    /// The number of the read of the diff that is shown (`Window.diff_reads`): a
    /// diff asked for before it is older than what is shown.
    diff_read: u64 = 0,
    /// The diff of the selection as it was asked for last: the file, and how
    /// far it is expanded, hunk by hunk or to the whole file. A call that reads
    /// the diff that is shown again asks for this, so a diff that was expanded
    /// stays so until another is selected.
    asked: Held(t.DiffRequest) = .{},
    /// The text of the diff shown that is selected, which `diff.copy` copies.
    diff_text: ?t.DiffTextSelection = null,
    /// The text selected names rows of the layout Words, which it was selected in: it holds while
    /// diffs are shown so, and none of it holds in another layout (`Window.diffText`).
    diff_text_words: bool = false,
    /// The commits selected in the history: the diff of a file of theirs is asked for with them.
    commits: Held([]const []const u8) = .{},
    /// The files the selected commits change, once their diff without a file arrived.
    commit_files: Held([]const t.ChangedFile) = .{},
    /// The signature of the commit whose diff without a file arrived last, which names it; none
    /// where it is not signed (docs/decisions.md).
    signature: Held(t.Signature) = .{},
    /// The description of the one commit selected, as its details show it: other commits selected
    /// collapse it again, and say nothing of what was measured of it, as GitHub Desktop's
    /// `SelectedCommits` resets `isExpanded` (docs/decisions.md).
    description: Description = .{},

    /// What holds of a selection between two messages: a diff is shown with its hunks and the
    /// number of its read, one that is not shown can't be expanded and is not read, and a file is
    /// selected, or a diff shown, by the request the selection keeps as asked for last. No file
    /// selected is of the working tree: the kind of a file selected before says nothing of the
    /// commits selected after it, whose diff a stash that goes would clear. The files of commits
    /// are those of the commits selected. Text selected is of the diff shown.
    pub fn consistent(selection: *const Selection, gpa: std.mem.Allocator) void {
        const diff = selection.diff.get();
        Always.at(.diff_shown_with_its_hunks, selection.diff_shown == (diff != null));
        if (diff) |shown| {
            Always.at(.diff_shown_with_the_number_of_its_read, selection.diff_read != 0);
            Always.at(.diff_expands_as_its_hunks_say, selection.diff_can_expand == shown.canExpand());
            if (selection.diff_text) |text| {
                // The rows of Words are made to be read.
                var arena: std.heap.ArenaAllocator = .init(gpa);
                defer arena.deinit();
                const problem = diffs.selectionProblem(arena.allocator(), shown.hunks, text, selection.diff_text_words);
                Always.at(.text_selected_of_the_diff_shown, problem == null);
            }
        } else {
            Always.at(.no_diff_shown_none_read_or_expanded, selection.diff_read == 0);
            Always.at(.no_diff_shown_none_read_or_expanded, !selection.diff_can_expand);
            Always.at(.no_diff_shown_none_read_or_expanded, !selection.diff_hid_whitespace);
            Always.at(.text_selected_of_the_diff_shown, selection.diff_text == null);
        }
        if (selection.asked.get() == null) {
            Always.at(.selection_by_the_request_asked_last, selection.file.get() == null and diff == null);
        }
        if (selection.file.get() == null) {
            Always.at(.no_file_selected_of_the_working_tree, selection.file_of == .working);
        }
        if (selection.commit_files.get() != null) {
            Always.at(.commit_files_of_the_commits_selected, selection.commits.get() != null);
        }
        // A file selected has a path, and commits selected are some: an empty one is refused
        // where it comes in (check.zig).
        if (selection.file.get()) |path| Always.at(.selected_file_has_a_path, path.len != 0);
        if (selection.commits.get()) |shas| {
            Always.at(.commits_selected_some_once_each, shas.len != 0 and !namesTwice(shas));
        }
    }
};

/// Whether `shas` names a commit twice, as a row of the history is selected once: a selection
/// that does is refused where it comes in (requests.zig).
pub fn namesTwice(shas: []const []const u8) bool {
    for (shas, 0..) |sha, i| {
        for (shas[i + 1 ..]) |other| if (std.mem.eql(u8, sha, other)) return true;
    }
    return false;
}

/// The description of the commit the history shows.
pub const Description = struct {
    /// It is shown whole (`commitDescription.toggle`).
    expanded: bool = false,
    /// Collapsed, it is longer than its box, as the shell measured it
    /// (`commitDescription.measured`).
    overflows: bool = false,

    /// It has its button: expanded, or longer than its box collapsed.
    pub fn toggles(description: Description) bool {
        return description.expanded or description.overflows;
    }
};

/// The one commit selected whose details the history shows with a description: the list shows
/// it, and it has one.
pub fn describedCommit(app: *const Window) ?t.CommitInfo {
    const shas = app.selection.commits.get() orelse return null;
    if (shas.len != 1) return null;
    if (app.listedList().placeOf(shas[0]) == null) return null;
    const commit = app.commitOf(shas[0]) orelse return null;
    return if (commit.description != null) commit else null;
}

/// The read of the diff `extent` names, hiding white space as the diff settings say now.
pub fn diffRequest(app: *const Window, extent: t.DiffExtent) t.DiffRequest {
    return .{ .extent = extent, .hideWhitespace = app.shared.hide_whitespace };
}

/// The hunks of the diff that is shown.
pub fn shownHunks(app: *const Window) []const t.DiffHunk {
    return if (app.selection.diff.get()) |diff| diff.hunks else &.{};
}

pub fn clearFileSelection(app: *Window) void {
    app.selection.file.clear();
    app.selection.file_of = .working;
    app.selection.diff_shown = false;
    app.selection.diff_can_expand = false;
    app.selection.diff_text = null;
    app.selection.diff.clear();
    app.selection.diff_hid_whitespace = false;
    app.selection.diff_read = 0;
    app.selection.asked.clear();
    app.selection.consistent(app.gpa);
}

/// The text selected of the diff shown, where it names rows of the layout diffs are shown in: of
/// Words in Words, and of the unified rows in the others (`Selection.diff_text_words`).
pub fn diffText(app: *const Window) ?t.DiffTextSelection {
    const text = app.selection.diff_text orelse return null;
    return if (app.selection.diff_text_words == (app.shared.layout == .words)) text else null;
}

/// The diff that is shown, if it is of a file of `of`: the view of that
/// kind shows it with its rows. The diff of commits without a file shows
/// their files, and no rows.
pub fn shownDiffOf(app: *const Window, of: FileOf) ?t.LoadedDiff {
    if (app.diffShownOf() != of) return null;
    return app.selection.diff.get();
}

/// The changed file selected, which the menu bar's items of a file are given in the changes;
/// null while none is (docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).
pub fn selectedChangedFile(app: *const Window) ?[]const u8 {
    if (app.selection.file_of != .working) return null;
    return app.selection.file.get();
}

/// The one commit the history has selected, which the menu bar's items of a commit are given;
/// null while none or several are selected, or one the history doesn't list any more, as
/// after a reorder that wrote it again.
pub fn selectedCommit(app: *const Window) ?[]const u8 {
    const shas = app.selection.commits.get() orelse return null;
    if (shas.len != 1 or app.commitOf(shas[0]) == null) return null;
    return shas[0];
}

/// Whether the history shows the commits selected: some are, and the list shows every one of
/// them, not one of a tab of the comparison that isn't shown, nor one a merge from the
/// comparison took out of its tab (docs/adr/index.md#0144).
pub fn showsSelectedCommits(app: *const Window) bool {
    const picked = app.selection.commits.get() orelse return false;
    for (picked) |sha| if (app.listedList().placeOf(sha) == null) return false;
    return picked.len != 0;
}

/// The files the history lists of the commits selected: those their diff named, while it shows
/// them; null while it shows none.
pub fn listedCommitFiles(app: *const Window) ?[]const t.ChangedFile {
    return if (app.showsSelectedCommits()) app.selection.commit_files.get() else null;
}

/// The files the Reflog lists of the commit of the entry selected: those its diff named, while it
/// shows them; null while it shows none, or is not open.
pub fn entryCommitFiles(app: *const Window) ?[]const t.ChangedFile {
    if (!app.reflog_open) return null;
    return if (app.entryShowsSelectedCommit()) app.selection.commit_files.get() else null;
}

/// The signature of the commit `sha`, while the files of the commits selected that it is the one of
/// are shown; null where it is not signed or not read.
pub fn signatureOf(app: *const Window, sha: []const u8) ?t.Signature {
    if (app.selection.commit_files.get() == null) return null;
    const signature = app.selection.signature.get() orelse return null;
    return if (std.mem.eql(u8, signature.sha, sha)) signature else null;
}

/// Whether the history, or the Reflog, lists the file at `path` of the commits selected.
pub fn listsCommitFile(app: *const Window, path: []const u8) bool {
    const listed = app.listedCommitFiles() orelse app.entryCommitFiles() orelse &.{};
    for (listed) |file| if (std.mem.eql(u8, file.path, path)) return true;
    return false;
}

/// Whether the diff shown is of the file at `path`.
pub fn diffIsOfPath(app: *const Window, path: []const u8) bool {
    if (app.diffShownOf() == null) return false;
    return std.mem.eql(u8, app.selection.file.get().?, path);
}

/// Whether the diff shown is of a file of the one commit selected, `sha`, which the history shows.
pub fn diffIsOfCommit(app: *const Window, sha: []const u8) bool {
    if (app.diffShownOf() != .commit or !app.showsSelectedCommits()) return false;
    const shas = app.selection.commits.get() orelse return false;
    return shas.len == 1 and std.mem.eql(u8, shas[0], sha);
}

/// Whether the diff shown has the row `row`, the first being 1, as a gutter names its rows.
pub fn diffHasRow(app: *const Window, row: u32) bool {
    if (app.diffShownOf() == null) return false;
    return row <= diffs.rowCount(app.shownHunks());
}

/// How many of the commits selected the history lists.
pub fn selectedCount(app: *const Window) u32 {
    var count: u32 = 0;
    for (app.selection.commits.get() orelse &.{}) |sha| count += @intFromBool(app.commitOf(sha) != null);
    return count;
}

/// Every commit the history has selected can be written again by a reorder, and some are.
pub fn selectedRewritable(app: *const Window) bool {
    const shas = app.selection.commits.get() orelse return false;
    for (shas) |sha| if (!app.rewritable(sha)) return false;
    return shas.len != 0;
}

/// The file of a commit the history has selected, which the menu bar's items of a file are
/// given there; null while none is
/// (docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).
pub fn selectedCommitFile(app: *const Window) ?[]const u8 {
    if (app.selection.file_of != .commit) return null;
    return app.selection.file.get();
}

/// The file of the stash selected, which Restore File of the menu bar is given there; null while
/// none is (docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md).
pub fn selectedStashFile(app: *const Window) ?[]const u8 {
    if (app.selection.file_of != .stash) return null;
    return app.selection.file.get();
}

/// The kind of the file whose diff is shown, which says the view that shows it; null while
/// the diff of no file is: the diff of commits without a file shows their files.
pub fn diffShownOf(app: *const Window) ?FileOf {
    const selection = &app.selection;
    if (!selection.diff_shown or selection.file.get() == null) return null;
    return selection.file_of;
}
