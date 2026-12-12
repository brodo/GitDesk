//! Journeys: branches. Creating, checking out, renaming and deleting them;
//! merging, rebasing and cherry-picking, with the conflicts they leave
//! behind; and the stash.

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const no_changes: []const t.Change = &.{};

/// What `Git.StashPush` answers where it made a stash.
const made_stash: t.Stashed = .{ .stashed = true };

test "the sidebar's branches show what each branch is" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .branches = &.{ "main", "feature-x", "local" } }) });
    // In the order of their full refs: feature-x, local, main.
    const rows = (try j.modelOf(.ChangesView)).chrome.sidebar.branches;
    try expectEqual(3, rows.len);
    try expectEqualStrings("main", rows[2].branch.?);
    try expect(rows[2].current and rows[2].isDefault and rows[2].published);
    try expectEqualStrings("feature-x", rows[0].branch.?);
    try expect(!rows[0].current and !rows[0].isDefault and rows[0].published);
    try expectEqualStrings("local", rows[1].branch.?);
    try expect(!rows[1].published);
    // The changes name the current branch, and the Branch menu merges into it.
    try expectEqualStrings("Branch: main", (try j.modelOf(.ChangesView)).branchLabel.?);
    try expect(try j.can(.@"branch.merge.open"));
}

/// The `rowsKey` of the sidebar of the history in the event.
fn sidebarKey(j: *Journey) !u64 {
    return (try j.modelOf(.HistoryView)).chrome.sidebar.rowsKey;
}

test "the sidebar's rowsKey stays while its rows do, and changes with what a row says" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const changes_key = (try j.modelOf(.ChangesView)).chrome.sidebar.rowsKey;
    // Which area is selected is not in it, nor is the same status read again.
    j.send(.@"area.select", .{ .area = .history });
    var key = try sidebarKey(j);
    try expectEqual(changes_key, key);
    j.notify(.{ .status = j.status(.{}) });
    try expectEqual(key, try sidebarKey(j));
    // Each of these changes a row: a branch, a branch not published, a count of changed files, a
    // remote's branch tracked by none, worktrees, and a branch shown.
    const statuses = [_]journey.Over{
        .{ .branches = &.{ "main", "feature-x", "local" }, .published = &.{ "main", "feature-x", "local" } },
        .{ .branches = &.{ "main", "feature-x", "local" }, .published = &.{ "main", "feature-x" } },
        .{
            .branches = &.{ "main", "feature-x", "local" },
            .published = &.{ "main", "feature-x" },
            .changes = no_changes,
        },
        .{
            .branches = &.{ "main", "feature-x", "local" },
            .published = &.{ "main", "feature-x" },
            .changes = no_changes,
            .remoteBranches = &.{
                .{ .remote = "origin", .branch = "feature-x" },
                .{ .remote = "origin", .branch = "main", .head = true, .trackedBy = "main" },
            },
        },
        .{
            .branches = &.{ "main", "feature-x", "local" },
            .published = &.{ "main", "feature-x" },
            .changes = no_changes,
            .remoteBranches = &.{
                .{ .remote = "origin", .branch = "feature-x" },
                .{ .remote = "origin", .branch = "main", .head = true, .trackedBy = "main" },
            },
            .worktrees = &.{
                .{ .path = journey.demo, .branch = "main", .head = "b2", .main = true },
                .{ .path = "/r/demo-review", .branch = "feature-x", .head = "f1" },
            },
        },
    };
    for (statuses) |over| {
        j.notify(.{ .status = j.status(over) });
        const next = try sidebarKey(j);
        try expect(next != key);
        key = next;
    }
    j.send(.@"branch.show", .{ .branch = "local" });
    try expect(try sidebarKey(j) != key);
}

test "a new branch is cleaned, created and checked out" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .changes = no_changes }) });
    j.send(.@"branch.new.open", {});
    try expect(!try j.can(.@"dialog.submit"));
    j.edit(.{ .CreateBranchDialog = .{ .name = "hot fix" } });
    const form = try j.form(.CreateBranchDialog);
    try expectEqualStrings("Will be created as hot-fix", form.hints.name.?);

    j.send(.@"dialog.submit", {});
    const create = (try j.request(.@"Op.CreateBranch")).request.@"Op.CreateBranch";
    try expectEqualStrings("hot-fix", create.name);
    try expectEqual(null, create.from);
    const branches: []const []const u8 = &.{ "main", "feature-x", "hot-fix" };
    try j.finishWith(.@"Op.CreateBranch", j.status(.{ .changes = no_changes, .branches = branches }));

    // Nothing to carry along, so the checkout follows at once.
    const checkout = (try j.request(.@"Op.CheckoutBranch")).request.@"Op.CheckoutBranch";
    try expectEqualStrings("hot-fix", checkout.branch);
    try expectEqualStrings("hot-fix", (try j.step(.@"Op.CheckoutBranch", .@"Git.Switch")).branch);
    try j.expectStack(&.{.ChangesView}); // the dialog is closed
    const on_it = j.status(.{ .changes = no_changes, .branches = branches, .branch = "hot-fix" });
    try j.finishWith(.@"Op.CheckoutBranch", on_it);
    try j.expectStack(&.{.ChangesView});
    try expectEqualStrings("hot-fix", j.app.st().branch);
    try expectEqualStrings("Branch: hot-fix", (try j.shown()).top().view_model.ChangesView.branchLabel.?);
    try expectEqual(null, j.app.created_branch.get());
    try expect(!j.state().repo.branchIsDefault and !j.state().repo.branchPublished);
}

test "a branch created from a commit starts at it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .changes = no_changes }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "a1" });
    // The menu gives it its commit as the start.
    j.send(.@"commit.createBranch", {});
    try j.expectStack(&.{ .HistoryView, .CreateBranchDialog });
    j.edit(.{ .CreateBranchDialog = .{ .name = "topic" } });
    j.send(.@"dialog.submit", {});
    const create = (try j.request(.@"Op.CreateBranch")).request.@"Op.CreateBranch";
    try expectEqualStrings("topic", create.name);
    try expectEqualStrings("a1", create.from.?);
}

test "a branch created from the cherry-pick dialog starts at the current branch, and the commit is picked onto it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .changes = no_changes }) });
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "a1" });
    j.send(.@"commit.cherryPick", {});
    j.send(.@"branch.new.open", {});
    try j.expectStack(&.{ .HistoryView, .CherryPickDialog, .CreateBranchDialog });
    j.edit(.{ .CreateBranchDialog = .{ .name = "hot fix" } });
    j.send(.@"dialog.submit", {});
    // The branch is made where HEAD is, not checked out, and the commit is picked onto it, as
    // GitHub Desktop's `startCherryPickWithBranchName` does.
    const create = try j.step(.@"Op.CreateBranchAndCherryPick", .@"Git.Branch");
    try expectEqualStrings("hot-fix", create.name);
    try expectEqual(null, create.from);
    try expectEqualStrings("Creating the branch\u{2026}", (try j.busy()).?);
    try j.answer(.@"Op.CreateBranchAndCherryPick", .{ .@"Git.Branch" = {} });
    const pick = try j.step(.@"Op.CreateBranchAndCherryPick", .@"Git.CherryPick");
    try expectEqualStrings("hot-fix", pick.branch);
    try expectEqual(1, pick.shas.len);
    try expectEqualStrings("a1", pick.shas[0]);
    try expectEqualStrings("Cherry-picking\u{2026}", (try j.busy()).?);
    const with_branch: []const []const u8 = &.{ "main", "feature-x", "hot-fix" };
    const picked = j.status(.{ .branch = "hot-fix", .branches = with_branch, .changes = no_changes });
    // A second report of the pick comes late, and changes nothing.
    try j.answerTwice(.@"Op.CreateBranchAndCherryPick", .{ .@"Git.CherryPick" = .{} });
    try j.finishWith(.@"Op.CreateBranchAndCherryPick", picked);
    try j.expectStack(&.{.HistoryView});
    try expectEqual(null, j.app.created_branch.get());

    // A pick that stops at a conflict closes both dialogs, and shows the conflicts in their place.
    j.send(.@"commit.contextMenu", .{ .sha = "a1" });
    j.send(.@"commit.cherryPick", {});
    j.send(.@"branch.new.open", {});
    j.edit(.{ .CreateBranchDialog = .{ .name = "other" } });
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.CreateBranchAndCherryPick", .{ .@"Git.Branch" = {} });
    const conflicts: []const t.Conflict = &.{.{ .path = "app.js", .head = .modified, .incoming = .modified }};
    const stopped = j.status(.{ .branch = "other", .operation = .cherryPick, .conflicts = conflicts });
    try j.failWith(.@"Op.CreateBranchAndCherryPick", .{ .name = .@"Git.Failed", .cause = "conflict" }, stopped);
    try j.expectStack(&.{ .HistoryView, .ConflictsDialog });
}

test "a new branch with uncommitted changes asks what to do with them" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.new.open", {});
    j.edit(.{ .CreateBranchDialog = .{ .name = "topic" } });
    j.send(.@"dialog.submit", {});
    try j.finishWith(.@"Op.CreateBranch", j.status(.{ .branches = &.{ "main", "feature-x", "topic" } }));
    try j.expectStack(&.{ .ChangesView, .SwitchBranchDialog });
    const asked = (try j.shown()).top().view_model.SwitchBranchDialog;
    try expectEqualStrings("Switch Branch", asked.confirmation.title);
    const message = "You have changes on main. What would you like to do with them?";
    try expectEqualStrings(message, asked.confirmation.message);
    try expect(!asked.confirmation.destructive);
    // Each choice names its branch: the one created, which is checked out next.
    try expectEqual(2, asked.changes.len);
    try expectEqual(.leave, asked.changes[0].changes); // chosen when the dialog opens
    try expectEqualStrings("Leave my changes on main", asked.changes[0].text);
    try expectEqualStrings("Bring my changes to topic", asked.changes[1].text);
    try expectEqualStrings("Bring my changes", t.LeaveOrBring.text(.bring));

    j.send(.@"branch.switch.submit", .{ .changes = .leave });
    const checkout = (try j.request(.@"Op.StashAndCheckout")).request.@"Op.StashAndCheckout";
    try expectEqualStrings("topic", checkout.branch);
    // The changes go to the stash first, then the branch is checked out.
    try j.expectSteps(&.{ .@"Git.Branch", .@"Git.Status", .@"Git.StashPush" });
    try j.answer(.@"Op.StashAndCheckout", .{ .@"Git.StashPush" = made_stash });
    try expectEqualStrings("topic", (try j.step(.@"Op.StashAndCheckout", .@"Git.Switch")).branch);
    try j.finishWith(.@"Op.StashAndCheckout", j.status(.{ .branch = "topic", .changes = no_changes, .stash = true }));
    try j.expectStack(&.{.ChangesView});
    try expect(j.state().repo.hasStash);
}

test "a checkout that is cancelled forgets the branch that was created" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.new.open", {});
    j.edit(.{ .CreateBranchDialog = .{ .name = "topic" } });
    j.send(.@"dialog.submit", {});
    try j.finishWith(.@"Op.CreateBranch", j.status(.{ .branches = &.{ "main", "feature-x", "topic" } }));
    try expectEqualStrings("topic", j.app.created_branch.get().?);
    j.send(.@"dialog.cancel", {});
    try expectEqual(null, j.app.created_branch.get());

    // The next checkout is of the branch that is picked.
    j.send(.@"branch.checkout", .{ .branch = "feature-x" });
    j.send(.@"branch.switch.submit", .{ .changes = .bring });
    const checkout = (try j.request(.@"Op.CheckoutBranch")).request.@"Op.CheckoutBranch";
    try expectEqualStrings("feature-x", checkout.branch);
}

test "a switch that leaves the changes where the branch has a stash asks to overwrite it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .stash = true }) });
    j.send(.@"branch.new.open", {});
    j.edit(.{ .CreateBranchDialog = .{ .name = "topic" } });
    j.send(.@"dialog.submit", {});
    const with_topic = j.status(.{ .branches = &.{ "main", "feature-x", "topic" }, .stash = true });
    try j.finishWith(.@"Op.CreateBranch", with_topic);
    try j.expectStack(&.{ .ChangesView, .SwitchBranchDialog });
    // Leaving the changes says it overwrites the branch's stash, as GitHub Desktop does (ADR 0247).
    const choices = (try j.shown()).top().view_model.SwitchBranchDialog.changes;
    try expectEqualStrings("Your current stash will be overwritten by creating a new stash", choices[0].warning.?);
    try expectEqual(null, choices[1].warning);

    // The branch has a stash: leaving the changes asks first, over the switch's question as GitHub
    // Desktop's stack of popups has it, and cancelling goes back to that question (ADR 0247).
    j.send(.@"branch.switch.submit", .{ .changes = .leave });
    try j.expectStack(&.{ .ChangesView, .SwitchBranchDialog, .ConfirmOverwriteStashDialog });
    const asked = (try j.shown()).top().view_model.ConfirmOverwriteStashDialog.confirmation;
    try expectEqualStrings("Overwrite Stash?", asked.title);
    try expectEqualStrings("Overwrite", asked.primary);
    try expect(asked.destructive);
    j.send(.@"dialog.cancel", {});
    try j.expectStack(&.{ .ChangesView, .SwitchBranchDialog });

    // Confirmed, the branch created is checked out, and every dialog closes.
    j.send(.@"branch.switch.submit", .{ .changes = .leave });
    j.send(.@"dialog.submit", {});
    const checkout = (try j.request(.@"Op.StashAndCheckout")).request.@"Op.StashAndCheckout";
    try expectEqualStrings("topic", checkout.branch);
    try j.answer(.@"Op.StashAndCheckout", .{ .@"Git.StashPush" = made_stash });
    try expectEqualStrings("topic", (try j.step(.@"Op.StashAndCheckout", .@"Git.Switch")).branch);
    // The stash is main's: topic shows none, and main shows it again.
    try j.finishWith(.@"Op.StashAndCheckout", j.status(.{ .branch = "topic", .changes = no_changes }));
    try j.expectStack(&.{.ChangesView});
    try expect(!j.state().repo.hasStash);
    j.send(.@"branch.checkout", .{ .branch = "main" });
    try j.finishWith(.@"Op.CheckoutBranch", j.status(.{ .changes = no_changes, .stash = true }));
    try expect(j.state().repo.hasStash);
}

test "the setting that leaves the changes asks to overwrite the branch's stash" {
    const j = try Journey.start(.{ .settings = .{ .branchSwitchBehavior = .stash } });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .stash = true }) });
    j.send(.@"branch.checkout", .{ .branch = "feature-x" });
    try j.expectStack(&.{ .ChangesView, .ConfirmOverwriteStashDialog });
    j.send(.@"dialog.submit", {});
    const checkout = (try j.request(.@"Op.StashAndCheckout")).request.@"Op.StashAndCheckout";
    try expectEqualStrings("feature-x", checkout.branch);
    try j.answer(.@"Op.StashAndCheckout", .{ .@"Git.StashPush" = made_stash });
    try j.finishWith(.@"Op.StashAndCheckout", j.status(.{ .branch = "feature-x", .changes = no_changes }));
    try j.expectStack(&.{.ChangesView});

    // A branch created over the stash asks too; cancelled, it is held no more.
    j.notify(.{ .status = j.status(.{ .stash = true }) });
    j.send(.@"branch.new.open", {});
    j.edit(.{ .CreateBranchDialog = .{ .name = "topic" } });
    j.send(.@"dialog.submit", {});
    const with_topic = j.status(.{ .branches = &.{ "main", "feature-x", "topic" }, .stash = true });
    try j.finishWith(.@"Op.CreateBranch", with_topic);
    try j.expectStack(&.{ .ChangesView, .ConfirmOverwriteStashDialog });
    try expectEqualStrings("topic", j.app.created_branch.get().?);
    j.send(.@"dialog.cancel", {});
    try expectEqual(null, j.app.created_branch.get());
}

test "off a branch nothing is stashed: a switch brings the changes, and Stash All Changes is not offered" {
    const j = try Journey.start(.{ .settings = .{ .branchSwitchBehavior = .stash } });
    defer j.destroy();
    // A detached HEAD (ADR 0247).
    j.notify(.{ .status = j.status(.{ .tip = .detached, .branch = "" }) });
    try expectEqual(.detached, j.state().repo.tip);
    try expect(!try j.can(.@"changes.stashAll"));
    j.send(.@"branch.checkout", .{ .branch = "feature-x" });
    const checkout = (try j.request(.@"Op.CheckoutBranch")).request.@"Op.CheckoutBranch";
    try expectEqualStrings("feature-x", checkout.branch);
    try j.finishWith(.@"Op.CheckoutBranch", j.status(.{ .branch = "feature-x" }));
    try expectEqual(.branch, j.state().repo.tip);
    try expect(try j.can(.@"changes.stashAll"));
    // A branch without a commit.
    j.notify(.{ .status = j.status(.{ .tip = .unborn, .commits = &.{}, .totalCommits = 0 }) });
    try expectEqual(.unborn, j.state().repo.tip);
    try expect(!try j.can(.@"changes.stashAll"));
}

test "checking out brings the changes along when the settings say so" {
    const j = try Journey.start(.{ .settings = .{ .branchSwitchBehavior = .bring } });
    defer j.destroy();
    j.send(.@"branch.checkout", .{ .branch = "feature-x" });
    const checkout = (try j.request(.@"Op.CheckoutBranch")).request.@"Op.CheckoutBranch";
    try expectEqualStrings("feature-x", checkout.branch);
    try j.finishWith(.@"Op.CheckoutBranch", j.status(.{ .branch = "feature-x" }));
    try j.expectSteps(&.{ .@"Git.Switch", .@"Git.Status" });
    try j.expectStack(&.{.ChangesView});
}

test "a switch that brings changes and whose restore conflicts shows the changes on the branch switched to" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.checkout", .{ .branch = "feature-x" });
    j.send(.@"branch.switch.submit", .{ .changes = .bring });
    // git refused to carry the changes: the executor stashed them, switched, and restored them
    // over feature-x, which conflicted, as GitHub Desktop's `checkoutAndBringChanges` leaves it.
    const restored = "The stash was restored with conflicts, and dropped.";
    const left = j.status(.{
        .branch = "feature-x",
        .operation = .conflictsLeft,
        .conflicts = journey.app_js_conflicted,
    });
    try j.failWith(.@"Op.CheckoutBranch", .{ .name = .@"Git.Failed", .cause = restored }, left);
    try j.expectSteps(&.{ .@"Git.Switch", .@"Git.Status" });
    try expectEqual(.@"Git.MergeConflict", (try j.shown()).@"error".?.name);
    // The switch dialog closes, and the changes show the conflicts with their banner, with no
    // notice: the switch is done (ADR 0248).
    try j.expectStack(&.{.ChangesView});
    const changes = (try j.shown()).top().view_model.ChangesView;
    try expect(changes.banner != null);
    try expectEqual(.conflictsLeft, j.app.st().operation.?);
    try expectEqual(null, changes.notice);
    try expectEqualStrings("feature-x", j.app.st().branch);
}

test "a switch that brings changes and fails on the branch it left keeps the dialog under the error" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.checkout", .{ .branch = "feature-x" });
    j.send(.@"branch.switch.submit", .{ .changes = .bring });
    // Conflicted files on the branch left are no restore's: git's words show, as for any failure.
    const refused = "error: you need to resolve your current index first";
    const conflicted = j.status(.{ .operation = .conflictsLeft, .conflicts = journey.app_js_conflicted });
    try j.failWith(.@"Op.CheckoutBranch", .{ .name = .@"Git.Failed", .cause = refused }, conflicted);
    try expectEqual(.@"Git.Failed", (try j.shown()).@"error".?.name);
    try j.expectStack(&.{ .ChangesView, .SwitchBranchDialog, .ErrorDialog });
    try expectEqualStrings("main", j.app.st().branch);
}

test "an executor that disagrees leaves the dialog under the error" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.new.open", {});
    j.edit(.{ .CreateBranchDialog = .{ .name = "hotfix" } });
    j.send(.@"dialog.submit", {});
    const exists: journey.Rt.OpError = .{ .name = .@"Git.Failed", .cause = "a branch named hotfix exists" };
    try j.failWith(.@"Op.CreateBranch", exists, j.status(.{}));
    try j.expectStack(&.{ .ChangesView, .CreateBranchDialog, .ErrorDialog });
    j.send(.@"dialog.submit", {});
    const form = try j.form(.CreateBranchDialog);
    try expectEqualStrings("hotfix", form.fields.name.?); // the input is kept
}

test "a branch created elsewhere makes the open form invalid" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.new.open", {});
    j.edit(.{ .CreateBranchDialog = .{ .name = "hotfix" } });
    try expect(try j.can(.@"dialog.submit"));
    j.notify(.{ .status = j.status(.{ .branches = &.{ "main", "feature-x", "hotfix" } }) }); // the file watcher
    try expect(!try j.can(.@"dialog.submit"));
    const form = try j.form(.CreateBranchDialog);
    try expectEqualStrings("A branch named hotfix already exists", form.errors.name.?);
}

test "deleting a branch the remote doesn't have offers no box to delete it there" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .published = &.{"main"} }) });
    j.send(.@"branch.contextMenu", .{ .branch = "feature-x" });
    j.send(.@"branch.delete.open", {});
    try expect(!(try j.shown()).top().view_model.DeleteBranchDialog.remoteBranchExists);
}

test "branch actions act on the branch of the context menu" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try expect(!try j.can(.@"branch.delete.open")); // the default branch can't be deleted
    j.send(.@"branch.contextMenu", .{ .branch = "feature-x" });
    try expect(!j.state().repo.actsOnDefaultBranch and j.state().repo.branchIsDefault);
    j.send(.@"branch.delete.open", {});
    try j.expectStack(&.{ .ChangesView, .DeleteBranchDialog });
    try expect(j.state().repo.actsOnDefaultBranch); // the menu is closed
    const asked = (try j.shown()).top().view_model.DeleteBranchDialog;
    try expectEqualStrings("Delete the branch feature-x? This action cannot be undone.", asked.confirmation.message);
    try expectEqualStrings("Delete", asked.confirmation.primary);
    try expect(asked.confirmation.destructive);
    try expect(asked.remoteBranchExists); // so the box shows
    try expectEqualStrings("Yes, delete this branch on the remote", asked.deleteRemote);

    j.send(.@"branch.delete.submit", .{ .deleteRemote = true });
    const request = try j.request(.@"Op.DeleteBranch");
    try expectEqualStrings("feature-x", request.call.params.@"Op.DeleteBranch".branch.?);
    try expect(request.call.payload.DeleteBranchChoice.deleteRemote.?);
    try expectEqualStrings("feature-x", request.request.@"Op.DeleteBranch".branch);
    try expect(request.request.@"Op.DeleteBranch".deleteRemote);
    try j.finishWith(.@"Op.DeleteBranch", j.status(.{ .branches = &.{"main"}, .published = &.{"main"} }));
    try j.expectStack(&.{.ChangesView});
}

test "a branch can't be renamed to its own name" {
    const j = try Journey.start(.{});
    defer j.destroy();
    // The default branch, not published, which GitHub Desktop renames too.
    j.notify(.{ .status = j.status(.{ .published = &.{"feature-x"} }) });
    j.send(.@"branch.rename.open", {});
    j.edit(.{ .RenameBranchDialog = .{ .name = "main" } });
    try expectEqualStrings("Enter a new name", (try j.form(.RenameBranchDialog)).errors.name.?);
    j.edit(.{ .RenameBranchDialog = .{ .name = "trunk" } });
    j.send(.@"dialog.submit", {});
    const rename = (try j.request(.@"Op.RenameBranch")).request.@"Op.RenameBranch";
    try expectEqualStrings("main", rename.branch); // the current branch, by its name
    try expectEqualStrings("trunk", rename.name);
    try j.finishWith(.@"Op.RenameBranch", j.status(.{ .branch = "trunk", .branches = &.{ "trunk", "feature-x" } }));
    try j.expectStack(&.{.ChangesView});
}

test "updating from the default branch merges it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try expect(!try j.can(.@"branch.updateFromDefault")); // on the default branch
    j.notify(.{ .status = j.status(.{ .branch = "feature-x", .defaultBranch = "trunk" }) });
    // The item of the Branch menu names the default branch, which the main view's model words.
    try expectEqualStrings("Update from trunk", (try j.shown()).top().view_model.ChangesView.chrome.updateFromDefault);
    j.send(.@"area.select", .{ .area = .history });
    try expectEqualStrings("Update from trunk", (try j.shown()).top().view_model.HistoryView.chrome.updateFromDefault);
    j.send(.@"area.select", .{ .area = .changes });
    j.notify(.{ .status = j.status(.{ .branch = "feature-x" }) });
    j.send(.@"branch.updateFromDefault", {});
    const request = (try j.request(.@"Op.Merge")).request.@"Op.Merge";
    try expectEqualStrings("main", request.branch);
    try expectEqual(.merge, request.strategy);
    try j.finishWith(.@"Op.Merge", j.status(.{ .branch = "feature-x", .ahead = 1 }));
    try j.expectStack(&.{.ChangesView});
}

test "a merge that conflicts leaves the conflicts to resolve" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.merge.open", {});
    var form = try j.form(.MergeDialog);
    try expectEqual(.merge, form.fields.mergeOrSquash.?);
    try expectEqual(.quiet, form.state(.branch)); // nothing picked yet, and nothing said
    try j.pick(.{ .MergeDialog = .{ .branch = "main" } });
    form = try j.form(.MergeDialog);
    try expectEqualStrings("Already on main", form.errors.branch.?);
    try j.pick(.{ .MergeDialog = .{ .branch = "feature-x" } });

    j.send(.@"dialog.submit", {});
    const request = (try j.request(.@"Op.Merge")).request.@"Op.Merge";
    try expectEqualStrings("feature-x", request.branch);
    try expectEqual(.merge, request.strategy);
    // git stops at a conflict; the status read after it has the conflict, so the merge fails as one.
    try j.failWith(
        .@"Op.Merge",
        .{ .name = .@"Git.Failed", .cause = "1 file" },
        j.status(.{ .operation = .merge, .conflicts = journey.app_js_conflicted }),
    );
    try j.expectSteps(&.{ .@"Git.Merge", .@"Git.Status" });
    try expectEqual(.@"Git.MergeConflict", (try j.shown()).@"error".?.name);
    try expectEqualStrings("1 file", (try j.shown()).@"error".?.cause);
    try j.expectStack(&.{ .ChangesView, .ConflictsDialog }); // in place of the merge dialog
    const model = (try j.shown()).top().view_model.ConflictsDialog;
    try expectEqual(.merge, j.app.st().operation.?);
    try expectEqualStrings("app.js", model.conflicts[0].path);
    try expectEqualStrings("app.js", model.conflicts[0].name);
    try expectEqual(null, model.conflicts[0].folder);
    try expect(!try j.can(.@"operation.continue"));
    // Its words name the operation, and a row the sides by what each did.
    try expectEqualStrings("Resolve conflicts before Merge", model.title);
    try expectEqualStrings("1 conflicted file", model.summary.?);
    // While a file is conflicted, the dialog says it can be resolved elsewhere
    // (docs/adr/index.md#0188).
    try expectEqualStrings(
        "Resolve the files with your tool of choice, or close this dialog to resolve them later.",
        model.elsewhere.?,
    );
    const row = model.conflicts[0];
    try expectEqualStrings("Modified on main and on the merged branch", row.conflict);
    try expectEqualStrings("Use the modified file from main", row.useHead);
    try expectEqualStrings("Use the modified file from the merged branch", row.useIncoming.?);
    try expectEqualStrings("Abort Merge", model.abortButton.?);
    try expectEqualStrings("Continue Merge", model.continueButton.?);

    j.send(.@"conflict.useIncoming", .{ .path = "app.js" });
    const resolve = (try j.request(.@"Op.ResolveConflictedFile")).request.@"Op.ResolveConflictedFile";
    try expectEqualStrings("app.js", resolve.path);
    try expectEqual(.incoming, resolve.choice);
    try j.finishWith(.@"Op.ResolveConflictedFile", j.status(.{ .operation = .merge, .resolved = &.{"app.js"} }));
    try expect(try j.can(.@"operation.continue"));
    // Every file resolved: the summary says so, and nothing is left to resolve elsewhere.
    const all_resolved = (try j.shown()).top().view_model.ConflictsDialog;
    try expectEqualStrings("All conflicted files have been resolved", all_resolved.summary.?);
    try expectEqual(null, all_resolved.elsewhere);

    // Closing the dialog leaves the merge in progress, with a banner.
    j.send(.@"dialog.cancel", {});
    const banner = (try j.shown()).top().view_model.ChangesView.banner.?;
    try expectEqual(.merge, j.app.st().operation.?);
    try expectEqualStrings("All conflicts are resolved: continue the merge", banner.text);
    j.send(.@"conflicts.view", {});
    j.send(.@"operation.continue", {});
    try j.finishWith(.@"Op.ContinueOperation", j.status(.{ .ahead = 1, .changes = no_changes }));
    try j.expectStack(&.{.ChangesView});
    try expectEqual(null, (try j.shown()).top().view_model.ChangesView.banner);
    try expect(!try j.can(.@"conflicts.view"));
}

test "a rebase continued to the next commit's conflict is done, and the dialog shows that conflict" {
    // docs/adr/index.md#0187
    const j = try Journey.start(.{});
    defer j.destroy();
    const first: t.Conflict = .{ .path = "app.js", .head = .modified, .incoming = .modified };
    const second: t.Conflict = .{ .path = "README.md", .head = .modified, .incoming = .modified };
    j.notify(.{ .status = j.status(.{ .branch = "HEAD", .operation = .rebase, .conflicts = &.{first} }) });
    j.send(.@"conflicts.view", {});
    j.send(.@"conflict.useIncoming", .{ .path = "app.js" });
    try j.finishWith(.@"Op.ResolveConflictedFile", j.status(.{
        .branch = "HEAD",
        .operation = .rebase,
        .resolved = &.{"app.js"},
    }));
    // git commits the commit that stopped, goes on, and stops at the next one's conflict: the call
    // is done, no failure is shown, and the dialog stays with the next conflict's row.
    j.send(.@"operation.continue", {});
    try j.finishWith(.@"Op.ContinueOperation", j.status(.{
        .branch = "HEAD",
        .operation = .rebase,
        .conflicts = &.{second},
    }));
    try j.expectSteps(&.{ .@"Git.ResolveFile", .@"Git.Status", .@"Git.Continue", .@"Git.Status" });
    try expectEqual(null, (try j.shown()).@"error");
    try j.expectStack(&.{ .ChangesView, .ConflictsDialog });
    const model = (try j.shown()).top().view_model.ConflictsDialog;
    try expectEqualStrings("README.md", model.conflicts[0].path);
    try expectEqual(0, model.resolved.len);
    try expect(!try j.can(.@"operation.continue"));

    // Resolved and continued once more, the rebase is over, and everything closes.
    j.send(.@"conflict.useHead", .{ .path = "README.md" });
    try j.finishWith(.@"Op.ResolveConflictedFile", j.status(.{ .branch = "HEAD", .operation = .rebase }));
    j.send(.@"operation.continue", {});
    try j.finishWith(.@"Op.ContinueOperation", j.status(.{ .ahead = 2 }));
    try j.expectStack(&.{.ChangesView});
    try expectEqual(null, j.state().repo.operation);
}

test "a continue git refuses at its own step, over a file conflicted again, shows the conflict it left" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const conflicted: t.Conflict = .{ .path = "app.js", .head = .modified, .incoming = .modified };
    j.notify(.{ .status = j.status(.{ .branch = "HEAD", .operation = .rebase, .conflicts = &.{conflicted} }) });
    j.send(.@"conflicts.view", {});
    j.send(.@"conflict.useIncoming", .{ .path = "app.js" });
    try j.finishWith(.@"Op.ResolveConflictedFile", j.status(.{
        .branch = "HEAD",
        .operation = .rebase,
        .resolved = &.{"app.js"},
    }));
    try expect(try j.can(.@"operation.continue"));
    // git refuses at the step itself, and the status read after it names the file conflicted
    // again, made so from outside meanwhile: the call ends with the conflict, and the dialog shows it.
    j.send(.@"operation.continue", {});
    try j.failWith(
        .@"Op.ContinueOperation",
        .{ .name = .@"Git.Failed", .cause = "error: could not commit: a file is conflicted" },
        j.status(.{ .branch = "HEAD", .operation = .rebase, .conflicts = &.{conflicted} }),
    );
    try j.expectSteps(&.{ .@"Git.ResolveFile", .@"Git.Status", .@"Git.Continue", .@"Git.Status" });
    const failure = (try j.shown()).@"error".?;
    try expectEqual(.@"Git.MergeConflict", failure.name);
    try expectEqualStrings("error: could not commit: a file is conflicted", failure.cause);
    try j.expectStack(&.{ .ChangesView, .ConflictsDialog });
    const model = (try j.shown()).top().view_model.ConflictsDialog;
    try expectEqual(.rebase, j.app.st().operation.?);
    try expectEqualStrings("app.js", model.conflicts[0].path);
    try expect(!try j.can(.@"operation.continue"));
    try expect(try j.can(.@"operation.abort"));
}

test "a row of the conflicts dialog says what each side did, and words its choices by it" {
    // docs/adr/index.md#0167,
    // docs/adr/0246-the-sides-of-a-conflict-are-named-as-github-desktop-names-them.md
    // An operation, the branch the status names its incoming side by, what the head side and the
    // incoming side did, and the row's words: what the conflict is, the choice of the head side
    // and that of the incoming side.
    const Case = struct { t.Operation, ?[]const u8, t.SideChange, t.SideChange, [3]?[]const u8 };
    const cases = [_]Case{
        .{ .merge, null, .modified, .deleted, .{
            "Modified on main, deleted on the merged branch",
            "Use the modified file from main",
            "Delete the file, as the merged branch did",
        } },
        .{ .merge, null, .added, .added, .{
            "Added on main and on the merged branch",
            "Use the added file from main",
            "Use the added file from the merged branch",
        } },
        .{ .merge, null, .deleted, .modified, .{
            "Deleted on main, modified on the merged branch",
            "Delete the file, as main did",
            "Use the modified file from the merged branch",
        } },
        // The one branch at the commit the merge brings names its side.
        .{ .merge, "feature-x", .modified, .modified, .{
            "Modified on main and on feature-x",
            "Use the modified file from main",
            "Use the modified file from feature-x",
        } },
        // Both deleted it: the row offers one choice.
        .{ .merge, null, .deleted, .deleted, .{ "Deleted on main and on the merged branch", "Delete the file", null } },
        // In a rebase, HEAD is the base, and the commit applied is of the branch rebased; no side
        // is the current branch, which is `HEAD`.
        .{ .rebase, "feature-x", .deleted, .modified, .{
            "Deleted on the base, modified on feature-x",
            "Delete the file, as the base did",
            "Use the modified file from feature-x",
        } },
        // A rebase started on a detached HEAD rebases no branch.
        .{ .rebase, null, .modified, .modified, .{
            "Modified on the base and in the commit applied",
            "Use the modified file from the base",
            "Use the modified file from the commit applied",
        } },
        .{ .cherryPick, null, .modified, .deleted, .{
            "Modified on main, deleted in the picked commit",
            "Use the modified file from main",
            "Delete the file, as the picked commit did",
        } },
        .{ .revert, null, .added, .deleted, .{
            "Added on main, deleted by the revert",
            "Use the added file from main",
            "Delete the file, as the revert did",
        } },
        .{ .am, null, .modified, .added, .{
            "Modified on main, added in the patch",
            "Use the modified file from main",
            "Use the added file from the patch",
        } },
        .{ .conflictsLeft, null, .modified, .modified, .{
            "Modified on main and in the incoming changes",
            "Use the modified file from main",
            "Use the modified file from the incoming changes",
        } },
    };
    for (cases) |case| {
        const operation, const branch, const head, const incoming, const words = case;
        const j = try Journey.start(.{});
        defer j.destroy();
        const conflicts: []const t.Conflict = &.{.{ .path = "src/app.js", .head = head, .incoming = incoming }};
        j.notify(.{ .status = j.status(.{
            .tip = if (operation == .rebase) .detached else .branch,
            .branch = if (operation == .rebase) "" else "main",
            .operation = operation,
            .rebasedBranch = if (operation == .rebase) branch else null,
            .mergedBranch = if (operation == .merge) branch else null,
            .conflicts = conflicts,
            .commits = &.{.{ .sha = "4e99f16c0a1b", .summary = "Base", .pushed = false, .tags = &.{} }},
        }) });
        // The label over the changes names the branch a rebase rebases, as GitHub Desktop's toolbar
        // does, and the commit HEAD is at where git keeps none.
        const label = (try j.modelOf(.ChangesView)).branchLabel.?;
        try expectEqualStrings(if (operation != .rebase)
            "Branch: main"
        else if (branch) |name|
            try std.fmt.allocPrint(j.arena.allocator(), "Rebasing {s}", .{name})
        else
            "On 4e99f16", label);
        j.send(.@"conflicts.view", {});
        const row = (try j.shown()).top().view_model.ConflictsDialog.conflicts[0];
        try expectEqualStrings("src/", row.folder.?);
        try expectEqualStrings("app.js", row.name);
        try expectEqualStrings(words[0].?, row.conflict);
        try expectEqualStrings(words[1].?, row.useHead);
        if (words[2]) |use_incoming| {
            try expectEqualStrings(use_incoming, row.useIncoming.?);
        } else try expectEqual(null, row.useIncoming);
    }
}

test "a choice for a conflicted file can be undone, and the operation aborted" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .operation = .rebase, .conflicts = journey.app_js_conflicted }) });
    j.send(.@"conflicts.view", {});
    j.send(.@"conflict.undo", .{ .path = "app.js" });
    try expectEqual(.undo, (try j.request(.@"Op.ResolveConflictedFile")).request.@"Op.ResolveConflictedFile".choice);
    const again = j.status(.{ .operation = .rebase, .conflicts = journey.app_js_conflicted });
    try j.finishWith(.@"Op.ResolveConflictedFile", again);

    j.send(.@"conflict.openInEditor", .{ .path = "app.js" });
    var open = (try j.request(.@"Op.OpenConflictExternally")).request.@"Op.OpenConflictExternally";
    try expectEqual(.editor, std.meta.activeTag(open));
    try expectEqualStrings("/r/demo/app.js", open.editor.path);
    try j.finishEmpty(.@"Op.OpenConflictExternally");
    j.send(.@"conflict.openCommandLine", {});
    open = (try j.request(.@"Op.OpenConflictExternally")).request.@"Op.OpenConflictExternally";
    try expectEqual(.terminal, std.meta.activeTag(open));
    try expectEqualStrings(journey.demo, open.terminal.path);
    try j.finishEmpty(.@"Op.OpenConflictExternally");
    j.send(.@"conflict.openDefault", .{ .path = "app.js" });
    open = (try j.request(.@"Op.OpenConflictExternally")).request.@"Op.OpenConflictExternally";
    try expectEqual(.defaultProgram, std.meta.activeTag(open));
    try expectEqualStrings("/r/demo/app.js", open.defaultProgram);
    try j.finishEmpty(.@"Op.OpenConflictExternally");
    j.send(.@"conflict.reveal", .{ .path = "app.js" });
    open = (try j.request(.@"Op.OpenConflictExternally")).request.@"Op.OpenConflictExternally";
    try expectEqual(.fileManager, std.meta.activeTag(open));
    try expectEqualStrings("/r/demo/app.js", open.fileManager);
    try j.finishEmpty(.@"Op.OpenConflictExternally");
    try j.expectStack(&.{ .ChangesView, .ConflictsDialog });
    j.send(.@"operation.abort", {});
    try j.expectStack(&.{ .ChangesView, .ConflictsDialog, .ConfirmAbortOperationDialog });
    j.send(.@"dialog.submit", {});
    try j.finishWith(.@"Op.AbortOperation", j.status(.{}));
    try j.expectStack(&.{.ChangesView});
    try expectEqual(null, j.state().repo.operation);
}

test "the conflicts dialog lists the files resolved under the conflicted ones, and undoes one" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const notes_conflicted: t.Conflict = .{ .path = "src/notes.txt", .head = .deleted, .incoming = .modified };
    j.notify(.{ .status = j.status(.{
        .operation = .merge,
        .conflicts = journey.app_js_conflicted,
        .resolved = &.{"src/notes.txt"},
    }) });
    j.send(.@"conflicts.view", {});
    var model = (try j.shown()).top().view_model.ConflictsDialog;
    try expectEqual(1, model.conflicts.len);
    try expectEqual(1, model.resolved.len);
    const row = model.resolved[0];
    try expectEqualStrings("src/notes.txt", row.path);
    try expectEqualStrings("src/", row.folder.?);
    try expectEqualStrings("notes.txt", row.name);
    try expectEqualStrings("Resolved", row.resolution);
    // The summary counts the files still conflicted.
    try expectEqualStrings("1 conflicted file", model.summary.?);

    // Undone, it is conflicted again, a row with what each side did, and no longer resolved.
    j.send(.@"conflict.undo", .{ .path = "src/notes.txt" });
    const asked = (try j.request(.@"Op.ResolveConflictedFile")).request.@"Op.ResolveConflictedFile";
    try expectEqual(.undo, asked.choice);
    try expectEqualStrings("src/notes.txt", asked.path);
    const conflicts: []const t.Conflict = &.{ journey.app_js_conflicted[0], notes_conflicted };
    try j.finishWith(.@"Op.ResolveConflictedFile", j.status(.{ .operation = .merge, .conflicts = conflicts }));
    try j.expectStack(&.{ .ChangesView, .ConflictsDialog });
    model = (try j.shown()).top().view_model.ConflictsDialog;
    try expectEqual(0, model.resolved.len);
    try expectEqual(2, model.conflicts.len);
    try expectEqualStrings("Deleted on main, modified on the merged branch", model.conflicts[1].conflict);
    try expectEqualStrings("2 conflicted files", model.summary.?);

    // Both resolved: the dialog lists them under no conflicted file, and offers to continue.
    j.send(.@"conflict.useIncoming", .{ .path = "app.js" });
    try j.finishWith(.@"Op.ResolveConflictedFile", j.status(.{
        .operation = .merge,
        .resolved = &.{ "app.js", "src/notes.txt" },
    }));
    model = (try j.shown()).top().view_model.ConflictsDialog;
    try expectEqual(0, model.conflicts.len);
    try expectEqual(2, model.resolved.len);
    try expectEqual(null, model.resolved[0].folder);
    try expectEqualStrings("All conflicted files have been resolved", model.summary.?);
    try expect(try j.can(.@"operation.continue"));
    try expect(try j.can(.@"conflict.undo"));
}

test "a squash merge sends its strategy" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.squashMerge.open", {});
    try expectEqual(.squash, (try j.form(.MergeDialog)).fields.mergeOrSquash.?);
    var model = (try j.shown()).top().view_model.MergeDialog;
    try expectEqualStrings("Merge into main", model.title);
    try expectEqualStrings("Squash and merge", model.primary); // the strategy's text
    try expectEqual(1, model.branches.len); // not the current branch
    try expectEqualStrings("feature-x", model.branches[0]);
    try expectEqual(null, model.status); // nothing is picked
    try j.pick(.{ .MergeDialog = .{ .branch = "feature-x" } });
    model = (try j.shown()).top().view_model.MergeDialog;
    try expectEqualStrings("This will squash the commits of feature-x into one commit on main", model.status.?);
    j.edit(.{ .MergeDialog = .{ .mergeOrSquash = .merge } });
    model = (try j.shown()).top().view_model.MergeDialog;
    try expectEqualStrings("Create a merge commit", model.primary);
    try expectEqualStrings("This will merge feature-x into main", model.status.?);
    j.edit(.{ .MergeDialog = .{ .mergeOrSquash = .squash } });
    j.send(.@"dialog.submit", {});
    try expectEqual(.squash, (try j.request(.@"Op.Merge")).request.@"Op.Merge".strategy);
}

test "the merge and the rebase dialogs count the commits of the branch picked, as GitHub Desktop's do" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const branches: []const []const u8 = &.{ "main", "feature-x", "behind", "level", "uncounted" };
    const counts: []const t.BranchCount = &.{
        .{ .branch = "feature-x", .tip = "f2", .counts = .{ .ahead = 1, .behind = 2 } },
        .{ .branch = "behind", .tip = "a1", .counts = .{ .ahead = 1, .behind = 0 } },
        .{ .branch = "level", .tip = "c3", .counts = .{ .ahead = 0, .behind = 3 } },
        .{ .branch = "uncounted", .tip = "u4" }, // git couldn't count it
    };
    j.notify(.{ .status = j.status(.{ .branches = branches, .branchCounts = counts, .changes = no_changes }) });
    j.send(.@"branch.merge.open", {});
    // The status line, and whether the primary button submits: not where the branch brings no commit,
    // as GitHub Desktop's `canStartOperation` has it, and with nothing said of an error.
    const Case = struct { []const u8, ?t.MergeOrSquash, []const u8, bool };
    const merges = [_]Case{
        .{ "feature-x", .merge, "This will merge 2 commits from feature-x into main", true },
        .{ "feature-x", .squash, "This will squash 2 commits from feature-x into one commit on main", true },
        .{ "behind", .merge, "main is already up to date with behind", false },
        .{ "behind", .squash, "main is already up to date with behind", false },
        .{ "uncounted", .merge, "This will merge uncounted into main", true },
    };
    for (merges) |case| {
        try j.pick(.{ .MergeDialog = .{ .branch = case[0], .mergeOrSquash = case[1] } });
        try expectEqualStrings(case[2], (try j.shown()).top().view_model.MergeDialog.status.?);
        try expectEqual(case[3], try j.can(.@"dialog.submit"));
        try expectEqual(null, (try j.form(.MergeDialog)).errors.branch);
    }
    j.send(.@"dialog.cancel", {});
    j.send(.@"branch.rebase.open", {});
    const rebases = [_]Case{
        .{ "feature-x", null, "This will update main by applying its 1 commit on top of feature-x", true },
        .{ "level", null, "This will fast-forward main by 3 commits to match level", true },
        .{ "behind", null, "main is already up to date with behind", false },
        .{ "uncounted", null, "This will update main by applying its commits on top of uncounted", true },
    };
    for (rebases) |case| {
        try j.pick(.{ .RebaseDialog = .{ .branch = case[0] } });
        try expectEqualStrings(case[2], (try j.shown()).top().view_model.RebaseDialog.status.?);
        try expectEqual(case[3], try j.can(.@"dialog.submit"));
        try expectEqual(null, (try j.form(.RebaseDialog)).errors.branch);
    }
    // A submit sent all the same is refused: nothing runs, and the status line still says why.
    try j.pick(.{ .RebaseDialog = .{ .branch = "behind" } });
    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{ .ChangesView, .RebaseDialog });
    try expectEqual(null, (try j.form(.RebaseDialog)).errors.branch);
    const after = (try j.shown()).top().view_model.RebaseDialog;
    try expectEqualStrings("main is already up to date with behind", after.status.?);
}

test "the merge and the rebase dialogs say beforehand whether files would conflict, as GitHub Desktop's does" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const branches: []const []const u8 = &.{ "main", "feature-x", "clean", "other" };
    const counts: []const t.BranchCount = &.{
        .{ .branch = "feature-x", .tip = "f2", .counts = .{ .ahead = 1, .behind = 2 } },
        .{ .branch = "clean", .tip = "c1", .counts = .{ .ahead = 0, .behind = 1 } },
        .{ .branch = "other", .tip = "o1", .counts = .{ .ahead = 1, .behind = 1 } },
    };
    j.notify(.{ .status = j.status(.{ .branches = branches, .branchCounts = counts, .changes = no_changes }) });
    j.send(.@"branch.merge.open", {});
    // A branch picked is checked, and the dialog says so until git said what a merge of it does:
    // the edit of the field starts the read.
    j.edit(.{ .MergeDialog = .{ .branch = "feature-x" } });
    try expect(!try j.can(.@"dialog.branch.select"));
    var model = (try j.shown()).top().view_model.MergeDialog;
    try expectEqualStrings("Checking for ability to merge automatically\u{2026}", model.status.?);
    try expectEqual(.loading, model.preview.?);
    try expectEqualStrings("feature-x", (try j.step(.@"Op.PreviewMerge", .@"Git.MergeTree")).branch);
    try j.answer(.@"Op.PreviewMerge", .{ .@"Git.MergeTree" = .{ .conflicts = 2 } });
    try j.expectRunning(&.{});
    model = (try j.shown()).top().view_model.MergeDialog;
    try expectEqualStrings("There will be 2 conflicted files when merging feature-x into main", model.status.?);
    try expectEqual(.conflicts, model.preview.?);
    // A merge that conflicts can start all the same, and stops at its conflicts.
    try expect(try j.can(.@"dialog.submit"));
    // A squash says the same of it.
    j.edit(.{ .MergeDialog = .{ .mergeOrSquash = .squash } });
    model = (try j.shown()).top().view_model.MergeDialog;
    try expectEqualStrings("There will be 2 conflicted files when merging feature-x into main", model.status.?);
    j.edit(.{ .MergeDialog = .{ .mergeOrSquash = .merge } });

    // A clean merge says what it brings.
    j.edit(.{ .MergeDialog = .{ .branch = "clean" } });
    try j.answer(.@"Op.PreviewMerge", .{ .@"Git.MergeTree" = .clean });
    model = (try j.shown()).top().view_model.MergeDialog;
    try expectEqualStrings("This will merge 1 commit from clean into main", model.status.?);
    try expectEqual(.clean, model.preview.?);

    // git refuses to merge unrelated histories: the dialog says so, and its submit is off, with
    // nothing said of an error.
    j.edit(.{ .MergeDialog = .{ .branch = "other" } });
    try j.answer(.@"Op.PreviewMerge", .{ .@"Git.MergeTree" = .unrelated });
    model = (try j.shown()).top().view_model.MergeDialog;
    try expectEqualStrings("Unable to merge unrelated histories in this repository", model.status.?);
    try expectEqual(.unrelated, model.preview.?);
    try expect(!try j.can(.@"dialog.submit"));
    try expectEqual(null, (try j.form(.MergeDialog)).errors.branch);

    // A git that can't say, older than 2.38, says what the merge brings, and foresees nothing.
    j.edit(.{ .MergeDialog = .{ .branch = "feature-x" } });
    try j.answer(.@"Op.PreviewMerge", .{ .@"Git.MergeTree" = .unknown });
    model = (try j.shown()).top().view_model.MergeDialog;
    try expectEqualStrings("This will merge 2 commits from feature-x into main", model.status.?);
    try expectEqual(null, model.preview);
    try expect(try j.can(.@"dialog.submit"));
    // A branch that is no other one reads nothing, and says nothing.
    j.edit(.{ .MergeDialog = .{ .branch = "main" } });
    j.edit(.{ .MergeDialog = .{ .branch = "gone" } });
    try j.expectRunning(&.{});
    try j.expectStack(&.{ .ChangesView, .MergeDialog });

    // The rebase dialog foresees the conflicts of the merge of the two as likely, and rebases onto
    // a branch with no commit in common.
    j.send(.@"dialog.cancel", {});
    j.send(.@"branch.rebase.open", {});
    // What the merge dialog read went with it.
    var rebase = (try j.shown()).top().view_model.RebaseDialog;
    try expectEqual(null, rebase.preview);
    j.edit(.{ .RebaseDialog = .{ .branch = "feature-x" } });
    rebase = (try j.shown()).top().view_model.RebaseDialog;
    try expectEqualStrings("Checking for ability to rebase automatically\u{2026}", rebase.status.?);
    try j.answer(.@"Op.PreviewMerge", .{ .@"Git.MergeTree" = .{ .conflicts = 1 } });
    rebase = (try j.shown()).top().view_model.RebaseDialog;
    try expectEqualStrings("There will likely be 1 conflicted file when rebasing main onto feature-x", rebase.status.?);
    try expectEqual(.conflicts, rebase.preview.?);
    j.edit(.{ .RebaseDialog = .{ .branch = "other" } });
    try j.answer(.@"Op.PreviewMerge", .{ .@"Git.MergeTree" = .unrelated });
    rebase = (try j.shown()).top().view_model.RebaseDialog;
    try expectEqualStrings("This will update main by applying its 1 commit on top of other", rebase.status.?);
    try expectEqual(null, rebase.preview);
    try expect(try j.can(.@"dialog.submit"));
}

test "rebasing a published branch warns about the force push first" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .changes = no_changes }) });
    j.send(.@"branch.rebase.open", {});
    try j.pick(.{ .RebaseDialog = .{ .branch = "gone" } });
    try expectEqualStrings(
        "Branch gone no longer exists",
        (try j.form(.RebaseDialog)).errors.branch.?,
    );
    try expectEqual(null, (try j.shown()).top().view_model.RebaseDialog.status); // no branch to pick is picked
    try j.pick(.{ .RebaseDialog = .{ .branch = "feature-x" } });
    const model = (try j.shown()).top().view_model.RebaseDialog;
    try expectEqualStrings("Rebase main", model.title);
    try expectEqualStrings("Start Rebase", model.primary);
    try expectEqualStrings("This will update main by applying its commits on top of feature-x", model.status.?);
    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{ .ChangesView, .RebaseDialog, .ConfirmRebaseForcePushDialog });
    // The warning names the base the dialog under it holds.
    const rebase_force_push = "main is on the remote. Rebasing it onto feature-x rewrites its commits, " ++
        "so you will need to force push it afterwards.";
    const warned = (try j.shown()).top().view_model.ConfirmRebaseForcePushDialog.confirmation;
    try expectEqualStrings(rebase_force_push, warned.message);
    j.send(.@"dialog.submit", {});
    // The base is read from the dialog under the warning.
    try expectEqualStrings("feature-x", (try j.request(.@"Op.Rebase")).request.@"Op.Rebase".branch);
    try j.finishWith(.@"Op.Rebase", j.status(.{ .ahead = 1, .behind = 1 }));
    try j.expectStack(&.{.ChangesView});
    try expectEqual(.diverged, j.state().repo.remoteStatus);
}

test "a rebase warns of the force push only where the upstream holds a commit it writes again" {
    const j = try Journey.start(.{});
    defer j.destroy();
    // main has one commit its upstream lacks, b2, and one that feature-x lacks; `ahead` and
    // `behind` the cases give, as the status counts them against the upstream, then the counts
    // of feature-x against HEAD, and whether the rebase onto it warns.
    const Case = struct { ahead: u32, behind: u32, counts: ?t.AheadBehind, warns: bool };
    const cases = [_]Case{
        // b2 alone is rewritten, which the upstream lacks.
        .{ .ahead = 1, .behind = 0, .counts = .{ .ahead = 1, .behind = 1 }, .warns = false },
        // b2 and a1 are rewritten, and the upstream holds a1.
        .{ .ahead = 1, .behind = 0, .counts = .{ .ahead = 2, .behind = 1 }, .warns = true },
        // The upstream has a commit of its own: it can't be told.
        .{ .ahead = 1, .behind = 1, .counts = .{ .ahead = 1, .behind = 1 }, .warns = true },
        // feature-x is not counted: it can't be told.
        .{ .ahead = 1, .behind = 0, .counts = null, .warns = true },
        // The upstream lacks more commits than are loaded before a merge: it can't be told.
        .{ .ahead = 3, .behind = 0, .counts = .{ .ahead = 1, .behind = 1 }, .warns = true },
    };
    for (cases) |case| {
        j.notify(.{ .status = j.status(.{
            .changes = no_changes,
            .ahead = case.ahead,
            .behind = case.behind,
            .branchCounts = &.{.{ .branch = "feature-x", .tip = "f1", .counts = case.counts }},
        }) });
        j.send(.@"branch.rebase.open", {});
        try j.pick(.{ .RebaseDialog = .{ .branch = "feature-x" } });
        try expectEqual(case.warns, j.state().repo.rebaseRewritesUpstream);
        j.send(.@"dialog.submit", {});
        if (case.warns) {
            try j.expectStack(&.{ .ChangesView, .RebaseDialog, .ConfirmRebaseForcePushDialog });
            j.send(.@"dialog.cancel", {});
            j.send(.@"dialog.cancel", {});
        } else {
            try expectEqualStrings("feature-x", (try j.request(.@"Op.Rebase")).request.@"Op.Rebase".branch);
            try j.finishWith(.@"Op.Rebase", j.status(.{ .changes = no_changes, .ahead = 1 }));
        }
        try j.expectStack(&.{.ChangesView});
    }
    // A branch without an upstream warns of nothing, whatever the counts.
    j.notify(.{ .status = j.status(.{ .changes = no_changes, .published = main_unpublished }) });
    j.send(.@"branch.rebase.open", {});
    try j.pick(.{ .RebaseDialog = .{ .branch = "feature-x" } });
    try expect(!j.state().repo.rebaseRewritesUpstream);
    j.send(.@"dialog.submit", {});
    _ = try j.request(.@"Op.Rebase");
}

test "the warning of a force push ticked not to show again turns its prompt off as it is confirmed" {
    const j = try Journey.start(.{});
    defer j.destroy();
    // Over changes: confirmed, the warning turns the prompt off, then the question to stash
    // takes its place; cancelled there, the prompt stays off, as GitHub Desktop saves it on Begin.
    j.send(.@"branch.rebase.open", {});
    try j.pick(.{ .RebaseDialog = .{ .branch = "feature-x" } });
    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{ .ChangesView, .RebaseDialog, .ConfirmRebaseForcePushDialog });
    const box = (try j.shown()).top().view_model.ConfirmRebaseForcePushDialog.dontShowAgain.?;
    try expectEqualStrings("Do not show this message again", box.text);
    try expect(!box.checked);
    j.send(.@"prompt.dontShowAgain.toggle", {});
    try expect((try j.shown()).top().view_model.ConfirmRebaseForcePushDialog.dontShowAgain.?.checked);
    j.send(.@"dialog.submit", {});
    try expectEqual(.forcePushing, (try j.step(.@"Op.BeginRewrite", .@"State.PromptOff")).prompt);
    try expectEqualStrings("Saving the settings\u{2026}", (try j.busy()).?);
    try j.finishEmpty(.@"Op.BeginRewrite");
    try j.expectStack(&.{ .ChangesView, .RebaseDialog, .StashBeforeRebaseDialog });
    try expect(!j.state().settings.prompts.forcePushing);
    j.send(.@"dialog.cancel", {});
    try expect(!j.state().settings.prompts.forcePushing);
    // The prompt off, the rebase warns of nothing, and the reorder neither.
    j.notify(.{ .status = j.status(.{ .changes = no_changes }) });
    try expect(j.state().repo.rebaseRewritesUpstream);
    j.send(.@"dialog.submit", {});
    _ = try j.request(.@"Op.Rebase");
    try j.finishWith(.@"Op.Rebase", j.status(.{ .changes = no_changes }));
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.drag", .{ .shas = &.{"b2"}, .dropTarget = .{ .commitList = .{} } });
    _ = try j.request(.@"Op.ReorderCommits");
}

test "the warning of a force push confirmed with its box clear turns nothing off" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .changes = no_changes }) });
    j.send(.@"branch.rebase.open", {});
    try j.pick(.{ .RebaseDialog = .{ .branch = "feature-x" } });
    j.send(.@"dialog.submit", {});
    j.send(.@"dialog.submit", {});
    // The confirmation's call asks for nothing, and the rebase goes on in the same message.
    _ = try j.request(.@"Op.Rebase");
    try j.finishWith(.@"Op.Rebase", j.status(.{ .changes = no_changes }));
    for (j.asked.items) |asked| try expect(asked.effect != .@"State.PromptOff");
    try expect(j.state().settings.prompts.forcePushing);
}

test "a rebase that stops at a conflict fails as one, and shows the conflicts in place of its dialog" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .changes = no_changes, .published = &.{"feature-x"} }) });
    j.send(.@"branch.rebase.open", {});
    try j.pick(.{ .RebaseDialog = .{ .branch = "feature-x" } });
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("feature-x", (try j.request(.@"Op.Rebase")).request.@"Op.Rebase".branch);
    // git stops at a conflict and waits; the status read after it names the rebase.
    try j.failWith(
        .@"Op.Rebase",
        .{ .name = .@"Git.Failed", .cause = "could not apply b2" },
        j.status(.{ .branch = "HEAD", .operation = .rebase, .conflicts = journey.app_js_conflicted }),
    );
    try j.expectSteps(&.{ .@"Git.Rebase", .@"Git.Status" });
    try expectEqual(.@"Git.MergeConflict", (try j.shown()).@"error".?.name);
    try j.expectStack(&.{ .ChangesView, .ConflictsDialog });
    try expectEqual(.rebase, j.app.st().operation.?);
}

/// Opens the rebase dialog over a working tree without changes, picks `feature-x` and submits
/// it: main is published, so the warning about the force push opens over the dialog.
fn openRebaseWarning(j: *Journey) !void {
    j.notify(.{ .status = j.status(.{ .changes = no_changes }) });
    j.send(.@"branch.rebase.open", {});
    try j.pick(.{ .RebaseDialog = .{ .branch = "feature-x" } });
    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{ .ChangesView, .RebaseDialog, .ConfirmRebaseForcePushDialog });
}

/// Confirms the warning over a base that is no longer valid: the rebase fails
/// with `Form.Invalid` before any step, the warning closes, and the dialog
/// under it shows why on its field.
fn expectInvalidBase(j: *Journey, why: []const u8) !void {
    j.send(.@"dialog.submit", {});
    try expectEqual(0, j.unresolved()); // git is asked for nothing
    try j.expectStack(&.{ .ChangesView, .RebaseDialog });
    const shown = try j.shown();
    const failure = shown.@"error".?;
    try expectEqual(.@"Form.Invalid", failure.name);
    try expectEqualStrings(try std.fmt.allocPrint(j.arena.allocator(), "branch: {s}", .{why}), failure.cause);
    const form = try j.form(.RebaseDialog);
    try expectEqualStrings(why, form.errors.branch.?);
    try expect(!form.valid());
    try expectEqual(null, shown.top().view_model.RebaseDialog.status); // no base to rebase onto is picked
    try expect(!try j.can(.@"dialog.submit"));
}

test "a base edited under the warning about the force push to one that doesn't exist fails the rebase" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try openRebaseWarning(j);
    try j.pick(.{ .RebaseDialog = .{ .branch = "gone" } });
    try expectInvalidBase(j, "Branch gone no longer exists");
    // Another base is picked, and the warning names it.
    try j.pick(.{ .RebaseDialog = .{ .branch = "feature-x" } });
    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{ .ChangesView, .RebaseDialog, .ConfirmRebaseForcePushDialog });
    const warning = (try j.shown()).top().view_model.ConfirmRebaseForcePushDialog.confirmation;
    try expect(std.mem.indexOf(u8, warning.message, "onto feature-x") != null);
    try expectEqual(null, (try j.shown()).@"error");
}

test "a base deleted while the warning about the force push is open fails the rebase" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try openRebaseWarning(j);
    j.notify(.{ .status = j.status(.{ .branches = &.{"main"}, .changes = no_changes }) });
    try j.expectStack(&.{ .ChangesView, .RebaseDialog, .ConfirmRebaseForcePushDialog });
    try expectInvalidBase(j, "Branch feature-x no longer exists");
}

/// The status of `demo` while its branch, main, is not on the remote.
const main_unpublished: []const []const u8 = &.{"feature-x"};

/// Opens the rebase dialog over the changes of the journeys' start, while main is not published,
/// picks `feature-x` and submits it: the question of the stash opens over the dialog.
fn openStashQuestion(j: *Journey) !void {
    j.notify(.{ .status = j.status(.{ .published = main_unpublished }) });
    j.send(.@"branch.rebase.open", {});
    try j.pick(.{ .RebaseDialog = .{ .branch = "feature-x" } });
    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{ .ChangesView, .RebaseDialog, .StashBeforeRebaseDialog });
}

test "a rebase over changes asks to stash them, then stashes, rebases and restores them" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try openStashQuestion(j);
    const asked = (try j.shown()).top().view_model.StashBeforeRebaseDialog;
    try expectEqualStrings("Stash Changes and Rebase", asked.confirmation.title);
    try expectEqualStrings(
        "Your changes are stashed on main before the rebase, and restored after it. If the rebase stops at a " ++
            "conflict, they stay stashed: restore them from the stashed changes once it is done.",
        asked.confirmation.message,
    );
    try expectEqualStrings("Stash Changes and Rebase", asked.confirmation.primary);
    try expect(!asked.confirmation.destructive);
    try expectEqual(null, asked.dontShowAgain); // the setting of a switch of branches is not asked
    try expectEqual(0, j.unresolved());

    j.send(.@"dialog.submit", {});
    // The base is read from the dialog under the question
    // (docs/adr/index.md#0210).
    try expectEqualStrings("feature-x", (try j.request(.@"Op.StashAndRebase")).request.@"Op.StashAndRebase".branch);
    try expectEqualStrings("Stashing the changes\u{2026}", (try j.busy()).?);
    try j.answer(.@"Op.StashAndRebase", .{ .@"Git.StashPush" = made_stash });
    try expectEqualStrings("feature-x", (try j.step(.@"Op.StashAndRebase", .@"Git.Rebase")).branch);
    try expectEqualStrings("Rebasing\u{2026}", (try j.busy()).?);
    try j.answer(.@"Op.StashAndRebase", .{ .@"Git.Rebase" = {} });
    _ = try j.step(.@"Op.StashAndRebase", .@"Git.StashPop");
    try expectEqualStrings("Restoring the stashed changes\u{2026}", (try j.busy()).?);
    try j.finishWith(.@"Op.StashAndRebase", j.status(.{ .published = main_unpublished, .ahead = 1 }));
    try j.expectSteps(&.{ .@"Git.StashPush", .@"Git.Rebase", .@"Git.StashPop", .@"Git.Status" });
    try j.expectStack(&.{.ChangesView});
    try expect(!j.state().repo.hasStash);
    try expect(j.state().repo.hasChanges);
}

test "a rebase of a published branch over changes warns, then asks, and cancelling goes back to its dialog" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.rebase.open", {});
    try j.pick(.{ .RebaseDialog = .{ .branch = "feature-x" } });
    j.send(.@"dialog.submit", {});
    // The warning of the force push first; confirmed, the question takes its place.
    try j.expectStack(&.{ .ChangesView, .RebaseDialog, .ConfirmRebaseForcePushDialog });
    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{ .ChangesView, .RebaseDialog, .StashBeforeRebaseDialog });
    try expectEqual(0, j.unresolved());
    j.send(.@"dialog.cancel", {});
    try j.expectStack(&.{ .ChangesView, .RebaseDialog });
    try j.expectSteps(&.{});
    try expectEqualStrings("feature-x", (try j.form(.RebaseDialog)).fields.branch.?);

    // Asked again, it rebases onto the base of the dialog.
    j.send(.@"dialog.submit", {});
    j.send(.@"dialog.submit", {});
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("feature-x", (try j.request(.@"Op.StashAndRebase")).request.@"Op.StashAndRebase".branch);
}

test "a rebase over changes that stops at a conflict keeps the stash, and one whose restore conflicts drops it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try openStashQuestion(j);
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.StashAndRebase", .{ .@"Git.StashPush" = made_stash });
    // The rebase stops: the restore is not run, and the stash stays on git's stack.
    const stopped = j.status(.{
        .published = main_unpublished,
        .changes = no_changes,
        .stash = true,
        .operation = .rebase,
        .conflicts = journey.app_js_conflicted,
    });
    try j.failWith(.@"Op.StashAndRebase", .{ .name = .@"Git.Failed", .cause = "CONFLICT in app.js" }, stopped);
    try j.expectSteps(&.{ .@"Git.StashPush", .@"Git.Rebase", .@"Git.Status" });
    try expectEqual(.@"Git.MergeConflict", (try j.shown()).@"error".?.name);
    // The conflicts take the question's place over the rebase dialog, as over the warning of a
    // force push.
    try j.expectStack(&.{ .ChangesView, .RebaseDialog, .ConflictsDialog });
    try expectEqual(.rebase, j.app.st().operation.?);
    try expect(j.state().repo.hasStash);
    j.send(.@"dialog.cancel", {});
    try j.expectStack(&.{ .ChangesView, .RebaseDialog });

    // Rebased to its end, the restore conflicts: the conflicts are left, and the stash is dropped,
    // as GitHub Desktop drops it.
    j.notify(.{ .status = j.status(.{ .published = main_unpublished }) });
    j.send(.@"dialog.submit", {});
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.StashAndRebase", .{ .@"Git.StashPush" = made_stash });
    try j.answer(.@"Op.StashAndRebase", .{ .@"Git.Rebase" = {} });
    const left = j.status(.{
        .published = main_unpublished,
        .operation = .conflictsLeft,
        .conflicts = journey.app_js_conflicted,
    });
    try j.failWith(.@"Op.StashAndRebase", .{ .name = .@"Git.Failed", .cause = "CONFLICT in app.js" }, left);
    try j.expectSteps(&.{ .@"Git.StashPush", .@"Git.Rebase", .@"Git.StashPop", .@"Git.Status" });
    try expectEqual(.@"Git.MergeConflict", (try j.shown()).@"error".?.name);
    // The dialogs close, and the changes show the conflicts with their banner and no dialog, as
    // after a Restore (ADR 0248). The rebase is done: no notice.
    try j.expectStack(&.{.ChangesView});
    const changes = (try j.shown()).top().view_model.ChangesView;
    try expect(changes.banner != null);
    try expectEqual(.conflictsLeft, j.app.st().operation.?);
    try expectEqual(null, changes.notice);
    try expect(!j.state().repo.hasStash);
}

test "a base deleted while the question of the stash is open fails the rebase before anything is stashed" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try openStashQuestion(j);
    j.notify(.{ .status = j.status(.{ .published = main_unpublished, .branches = &.{"main"} }) });
    j.send(.@"dialog.submit", {});
    try expectEqual(0, j.unresolved()); // git is asked for nothing
    try j.expectStack(&.{ .ChangesView, .RebaseDialog });
    try expectEqual(.@"Form.Invalid", (try j.shown()).@"error".?.name);
    try expectEqualStrings("Branch feature-x no longer exists", (try j.form(.RebaseDialog)).errors.branch.?);
}

test "a base deleted while the question that overwrites the stash is open closes both questions" {
    const j = try Journey.start(.{});
    defer j.destroy();
    // main has a stash: the question to stash is followed by the one that overwrites it (ADR 0247).
    j.notify(.{ .status = j.status(.{ .published = main_unpublished, .stash = true }) });
    j.send(.@"branch.rebase.open", {});
    try j.pick(.{ .RebaseDialog = .{ .branch = "feature-x" } });
    j.send(.@"dialog.submit", {});
    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{ .ChangesView, .RebaseDialog, .StashBeforeRebaseDialog, .ConfirmOverwriteStashDialog });
    j.notify(.{ .status = j.status(.{ .published = main_unpublished, .branches = &.{"main"}, .stash = true }) });
    j.send(.@"dialog.submit", {});
    try expectEqual(0, j.unresolved()); // git is asked for nothing
    try j.expectStack(&.{ .ChangesView, .RebaseDialog });
    try expectEqual(.@"Form.Invalid", (try j.shown()).@"error".?.name);
    try expectEqualStrings("Branch feature-x no longer exists", (try j.form(.RebaseDialog)).errors.branch.?);
}

// ---- a stash push says whether it stashed, and a stash is restored where nothing was rewritten ----
// docs/adr/index.md#0218

test "a question of the stash confirmed after the changes are gone rewrites, and pops nothing" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try openStashQuestion(j);
    j.send(.@"dialog.submit", {});
    // Committed in a terminal meanwhile: the push makes no stash, and the rebase is not followed by
    // a pop, which would take an older stash.
    try j.answer(.@"Op.StashAndRebase", .{ .@"Git.StashPush" = .{ .stashed = false } });
    try j.answer(.@"Op.StashAndRebase", .{ .@"Git.Rebase" = {} });
    _ = try j.step(.@"Op.StashAndRebase", .@"Git.Status");
    try j.answer(.@"Op.StashAndRebase", .{ .@"Git.Status" = j.status(.{
        .published = main_unpublished,
        .changes = no_changes,
        .stash = true,
        .ahead = 1,
    }) });
    try j.expectSteps(&.{ .@"Git.StashPush", .@"Git.Rebase", .@"Git.Status" });
    try j.expectStack(&.{.ChangesView});
    try expectEqual(null, (try j.shown()).@"error");
}

test "a rebase that fails without stopping restores the stash, and fails with its error" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try openStashQuestion(j);
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.StashAndRebase", .{ .@"Git.StashPush" = made_stash });
    // git refuses the base, and nothing waits: the stash is restored before the call ends.
    const gone = "fatal: invalid upstream 'feature-x'";
    try j.failWith(.@"Op.StashAndRebase", .{ .name = .@"Git.Failed", .cause = gone }, j.status(.{
        .published = main_unpublished,
        .changes = no_changes,
        .stash = true,
    }));
    _ = try j.step(.@"Op.StashAndRebase", .@"Git.StashPop");
    try expectEqualStrings("Restoring the stashed changes\u{2026}", (try j.busy()).?);
    try j.answer(.@"Op.StashAndRebase", .{ .@"Git.StashPop" = {} });
    try j.answer(.@"Op.StashAndRebase", .{ .@"Git.Status" = j.status(.{ .published = main_unpublished }) });
    try j.expectSteps(&.{ .@"Git.StashPush", .@"Git.Rebase", .@"Git.Status", .@"Git.StashPop", .@"Git.Status" });
    const failure = (try j.shown()).@"error".?;
    try expectEqual(.@"Git.Failed", failure.name);
    try expectEqualStrings(gone, failure.cause);
    try expect(!j.state().repo.hasStash);
    try expect(j.state().repo.hasChanges);
}

test "a rebase and its restore that both fail end with the rebase's error, and a restore that conflicts shows it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try openStashQuestion(j);
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.StashAndRebase", .{ .@"Git.StashPush" = made_stash });
    const locked = "fatal: Unable to create '.git/index.lock': File exists.";
    const nothing_waits = j.status(.{ .published = main_unpublished, .changes = no_changes, .stash = true });
    try j.failWith(.@"Op.StashAndRebase", .{ .name = .@"Git.Failed", .cause = locked }, nothing_waits);
    // The restore fails too: the error is the rebase's, and its cause says both.
    const kept = "error: could not restore untracked files from stash";
    try j.failWith(.@"Op.StashAndRebase", .{ .name = .@"Git.Failed", .cause = kept }, nothing_waits);
    try j.expectSteps(&.{ .@"Git.StashPush", .@"Git.Rebase", .@"Git.Status", .@"Git.StashPop", .@"Git.Status" });
    const failure = (try j.shown()).@"error".?;
    try expectEqual(.@"Git.Failed", failure.name);
    try expectEqualStrings(locked ++ "\n" ++ kept, failure.cause);
    try expect(j.state().repo.hasStash);
    try j.expectStack(&.{ .ChangesView, .RebaseDialog, .StashBeforeRebaseDialog, .ErrorDialog });
    j.send(.@"dialog.cancel", {});

    // Again, over the stash kept, which the new one overwrites once asked over the question
    // (ADR 0247), the restore conflicts: every dialog closes, the changes show the conflicts with
    // their banner, a notice says why the rebase failed (ADR 0248), and the stash is dropped, as
    // GitHub Desktop drops it.
    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{ .ChangesView, .RebaseDialog, .StashBeforeRebaseDialog, .ConfirmOverwriteStashDialog });
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.StashAndRebase", .{ .@"Git.StashPush" = made_stash });
    try j.failWith(.@"Op.StashAndRebase", .{ .name = .@"Git.Failed", .cause = locked }, nothing_waits);
    const left = j.status(.{
        .published = main_unpublished,
        .operation = .conflictsLeft,
        .conflicts = journey.app_js_conflicted,
    });
    try j.failWith(.@"Op.StashAndRebase", .{ .name = .@"Git.Failed", .cause = "CONFLICT in app.js" }, left);
    try expectEqual(.@"Git.MergeConflict", (try j.shown()).@"error".?.name);
    try j.expectStack(&.{.ChangesView});
    const changes = (try j.shown()).top().view_model.ChangesView;
    try expect(changes.banner != null);
    try expectEqual(.conflictsLeft, j.app.st().operation.?);
    try expectEqualStrings("Couldn't rebase: " ++ locked ++ "\nCONFLICT in app.js", changes.notice.?.text);
    try expect(!j.state().repo.hasStash);
}

test "a switch that fails restores the changes it stashed" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.checkout", .{ .branch = "feature-x" });
    try j.expectStack(&.{ .ChangesView, .SwitchBranchDialog });
    j.send(.@"branch.switch.submit", .{ .changes = .leave });
    try j.answer(.@"Op.StashAndCheckout", .{ .@"Git.StashPush" = made_stash });
    const refused = "error: Your local changes to the following files would be overwritten by checkout";
    try j.failWith(.@"Op.StashAndCheckout", .{ .name = .@"Git.Failed", .cause = refused }, j.status(.{
        .changes = no_changes,
        .stash = true,
    }));
    _ = try j.step(.@"Op.StashAndCheckout", .@"Git.StashPop");
    try expectEqualStrings("Restoring the stashed changes\u{2026}", (try j.busy()).?);
    try j.answer(.@"Op.StashAndCheckout", .{ .@"Git.StashPop" = {} });
    try j.answer(.@"Op.StashAndCheckout", .{ .@"Git.Status" = j.status(.{}) });
    try j.expectSteps(&.{ .@"Git.StashPush", .@"Git.Switch", .@"Git.Status", .@"Git.StashPop", .@"Git.Status" });
    try expectEqual(.@"Git.Failed", (try j.shown()).@"error".?.name);
    try expectEqualStrings("main", j.app.st().branch);
    try expect(!j.state().repo.hasStash);
    try expect(j.state().repo.hasChanges);
}

test "a switch that fails and whose restore conflicts shows the changes, a notice and no dialog" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.checkout", .{ .branch = "feature-x" });
    j.send(.@"branch.switch.submit", .{ .changes = .leave });
    try j.answer(.@"Op.StashAndCheckout", .{ .@"Git.StashPush" = made_stash });
    const refused = "error: Your local changes to the following files would be overwritten by checkout";
    try j.failWith(.@"Op.StashAndCheckout", .{ .name = .@"Git.Failed", .cause = refused }, j.status(.{
        .changes = no_changes,
        .stash = true,
    }));
    // The restore conflicts: the conflicts are left, and the stash is dropped, as GitHub Desktop
    // drops it.
    const left = j.status(.{ .operation = .conflictsLeft, .conflicts = journey.app_js_conflicted });
    try j.failWith(.@"Op.StashAndCheckout", .{ .name = .@"Git.Failed", .cause = "CONFLICT in app.js" }, left);
    try j.expectSteps(&.{ .@"Git.StashPush", .@"Git.Switch", .@"Git.Status", .@"Git.StashPop", .@"Git.Status" });
    const failure = (try j.shown()).@"error".?;
    try expectEqual(.@"Git.MergeConflict", failure.name);
    try expectEqualStrings(refused ++ "\nCONFLICT in app.js", failure.cause);
    // The switch dialog closes, and the changes show the conflicts with their banner, as after a
    // Restore; a notice says why the switch failed (ADR 0248).
    try j.expectStack(&.{.ChangesView});
    const changes = (try j.shown()).top().view_model.ChangesView;
    try expect(changes.banner != null);
    try expectEqual(.conflictsLeft, j.app.st().operation.?);
    try expectEqualStrings("Couldn't switch branch: " ++ refused ++ "\nCONFLICT in app.js", changes.notice.?.text);
    try expectEqualStrings("main", j.app.st().branch);
    try expect(!j.state().repo.hasStash);
    j.send(.@"conflicts.view", {});
    try j.expectStack(&.{ .ChangesView, .ConflictsDialog });
    try expectEqual(.conflictsLeft, j.app.st().operation.?);
}

test "a switch over the branch's stash that fails and whose restore conflicts closes both questions" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .stash = true }) });
    j.send(.@"branch.checkout", .{ .branch = "feature-x" });
    j.send(.@"branch.switch.submit", .{ .changes = .leave });
    try j.expectStack(&.{ .ChangesView, .SwitchBranchDialog, .ConfirmOverwriteStashDialog });
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.StashAndCheckout", .{ .@"Git.StashPush" = made_stash });
    const refused = "error: Your local changes to the following files would be overwritten by checkout";
    try j.failWith(.@"Op.StashAndCheckout", .{ .name = .@"Git.Failed", .cause = refused }, j.status(.{
        .changes = no_changes,
        .stash = true,
    }));
    const left = j.status(.{ .operation = .conflictsLeft, .conflicts = journey.app_js_conflicted });
    try j.failWith(.@"Op.StashAndCheckout", .{ .name = .@"Git.Failed", .cause = "CONFLICT in app.js" }, left);
    // Both questions close, and the changes show the conflicts with their banner (ADR 0248).
    try j.expectStack(&.{.ChangesView});
    try expect((try j.shown()).top().view_model.ChangesView.banner != null);
    try expectEqual(.conflictsLeft, j.app.st().operation.?);
}

test "a cherry-pick that conflicts shows the conflicts over the history" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "a1" });
    j.send(.@"commit.cherryPick", {});
    try j.expectStack(&.{ .HistoryView, .CherryPickDialog });
    j.edit(.{ .CherryPickDialog = .{ .branch = "feature-x" } });
    const model = (try j.shown()).top().view_model.CherryPickDialog;
    try expectEqualStrings("Cherry-pick 1 Commit to a Branch", model.title);
    try expectEqualStrings("Cherry-pick 1 Commit", model.primary);
    try expectEqualStrings("This will apply a1 \u{201c}Initial commit\u{201d} to feature-x", model.status.?);
    j.send(.@"dialog.submit", {});
    const request = try j.request(.@"Op.CherryPick");
    try expectEqualStrings("a1", request.call.params.@"Op.CherryPick".sha.?);
    try expectEqual(1, request.request.@"Op.CherryPick".shas.len);
    try expectEqualStrings("a1", request.request.@"Op.CherryPick".shas[0]);
    try expectEqualStrings("feature-x", request.request.@"Op.CherryPick".branch);
    try j.failWith(
        .@"Op.CherryPick",
        .{ .name = .@"Git.Failed", .cause = "conflict" },
        j.status(.{ .operation = .cherryPick, .conflicts = journey.app_js_conflicted }),
    );
    try j.expectStack(&.{ .HistoryView, .ConflictsDialog });
    try expectEqual(.cherryPick, j.app.st().operation.?);
}

test "a revert that stops at a conflict shows its conflicts, and is continued or aborted" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.contextMenu", .{ .sha = "b2" });
    j.send(.@"commit.revert", {});
    try expectEqualStrings("b2", (try j.request(.@"Op.RevertCommit")).request.@"Op.RevertCommit".sha);
    // git stops at a conflict and waits; the status read after it names the revert.
    try j.failWith(
        .@"Op.RevertCommit",
        .{ .name = .@"Git.Failed", .cause = "could not revert b2" },
        j.status(.{ .operation = .revert, .conflicts = journey.app_js_conflicted }),
    );
    try j.expectSteps(&.{ .@"Git.Revert", .@"Git.Status" });
    try expectEqual(.@"Git.MergeConflict", (try j.shown()).@"error".?.name);
    try j.expectStack(&.{ .HistoryView, .ConflictsDialog });
    try expectEqual(.revert, j.app.st().operation.?);
    try expect(!try j.can(.@"operation.continue"));
    try expect(try j.can(.@"operation.abort"));

    j.send(.@"conflict.useHead", .{ .path = "app.js" });
    try j.finishWith(.@"Op.ResolveConflictedFile", j.status(.{ .operation = .revert }));
    try expect(try j.can(.@"operation.continue"));
    j.send(.@"operation.continue", {});
    try j.finishWith(.@"Op.ContinueOperation", j.status(.{ .ahead = 1 }));
    try j.expectSteps(&.{ .@"Git.ResolveFile", .@"Git.Status", .@"Git.Continue", .@"Git.Status" });
    try j.expectStack(&.{.HistoryView});
    try expectEqual(null, j.state().repo.operation);

    // Stopped again, and aborted from the banner of the changes view.
    j.send(.@"area.select", .{ .area = .changes });
    j.notify(.{ .status = j.status(.{ .operation = .revert, .conflicts = journey.app_js_conflicted }) });
    const stopped = (try j.shown()).top().view_model.ChangesView.banner.?;
    try expectEqualStrings("Resolve 1 conflicted file to continue the revert", stopped.text);
    j.send(.@"conflicts.view", {});
    j.send(.@"operation.abort", {});
    j.send(.@"dialog.submit", {});
    // A second report of the abort comes late, and changes nothing.
    try j.answerTwice(.@"Op.AbortOperation", .{ .@"Git.Abort" = {} });
    try j.finishWith(.@"Op.AbortOperation", j.status(.{}));
    try j.expectSteps(&.{ .@"Git.Abort", .@"Git.Status" });
    try j.expectStack(&.{.ChangesView});
    try expectEqual(null, j.state().repo.operation);
    try expect(!j.state().repo.conflicted);
}

test "a restored stash that conflicts shows the changes and their banner, and ends with the last file resolved" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.edit(.{ .CommitMessageForm = .{ .summary = "Update" } });
    j.notify(.{ .status = j.status(.{ .stash = true }) });
    j.send(.@"area.select", .{ .area = .stash });
    j.send(.@"stash.restore", {});
    // git keeps nothing of the pop: the status names the conflicts it left, and the stash is
    // dropped, as GitHub Desktop drops it.
    const left = j.status(.{ .operation = .conflictsLeft, .conflicts = journey.app_js_conflicted });
    try j.failWith(.@"Op.RestoreStash", .{ .name = .@"Git.Failed", .cause = "CONFLICT in app.js" }, left);
    try j.expectSteps(&.{ .@"Git.StashPop", .@"Git.Status" });
    try expectEqual(.@"Git.MergeConflict", (try j.shown()).@"error".?.name);
    // The changes show at once, with no dialog, as GitHub Desktop shows them; their banner names
    // the file left conflicted and opens the conflicts (ADR 0248).
    try j.expectStack(&.{.ChangesView});
    try expect(!j.state().repo.hasStash);
    const banner = (try j.shown()).top().view_model.ChangesView.banner.?;
    try expectEqual(.conflictsLeft, j.app.st().operation.?);
    try expectEqualStrings("1 conflicted file left", banner.text);
    try expect(!try j.can(.@"commit.submit"));
    j.send(.@"conflicts.view", {});
    try j.expectStack(&.{ .ChangesView, .ConflictsDialog });
    const model = (try j.shown()).top().view_model.ConflictsDialog;
    try expectEqual(.conflictsLeft, j.app.st().operation.?);
    try expect(!j.state().repo.hasStash);
    try expectEqualStrings("Resolve conflicts", model.title);
    // Nothing waits to be continued or aborted, as GitHub Desktop offers neither for a stash pop's
    // conflicts (ADR 0248): the dialog has no such buttons, and its files are resolved, or left as
    // they are once it is closed.
    try expectEqual(null, model.abortButton);
    try expectEqual(null, model.continueButton);
    try expect(!try j.can(.@"operation.continue"));
    try expect(!try j.can(.@"operation.abort"));
    try expect(try j.can(.@"dialog.cancel"));

    j.send(.@"conflict.useIncoming", .{ .path = "app.js" });
    try j.finishWith(.@"Op.ResolveConflictedFile", j.status(.{}));
    // With the last file resolved, nothing is left: no operation, nothing to continue or abort, and
    // no row of a file resolved, since the status names none while nothing waits.
    try expectEqual(.ConflictsDialog, (try j.top()).view);
    try expectEqual(null, j.app.st().operation);
    try expectEqual(0, (try j.shown()).top().view_model.ConflictsDialog.resolved.len);
    try expect(!try j.can(.@"operation.continue"));
    try expect(!try j.can(.@"operation.abort"));
    j.send(.@"dialog.cancel", {});
    try j.expectStack(&.{.ChangesView});
    try expect(!try j.can(.@"conflicts.view"));
    try expect(!j.state().repo.hasStash);
    try expectEqual(null, (try j.shown()).top().view_model.ChangesView.banner);
    try expect(try j.can(.@"commit.submit"));
}

test "the conflicts a stash pop in a terminal left are resolved, not aborted, and the stash git kept stays" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.edit(.{ .CommitMessageForm = .{ .summary = "Update" } });
    const left = j.status(.{ .stash = true, .operation = .conflictsLeft, .conflicts = journey.app_js_conflicted });
    j.notify(.{ .status = left });
    const banner = (try j.shown()).top().view_model.ChangesView.banner.?;
    try expectEqual(.conflictsLeft, j.app.st().operation.?);
    try expectEqualStrings("1 conflicted file left", banner.text); // nothing waits to be continued
    // No commit while the file is conflicted.
    try expect(!try j.can(.@"commit.submit"));
    // As for those of a restore GitDesk made, nothing is offered to abort, as GitHub Desktop
    // offers nothing for conflicts without a merge, a rebase or a cherry-pick (ADR 0248).
    j.send(.@"conflicts.view", {});
    try expectEqual(null, (try j.shown()).top().view_model.ConflictsDialog.abortButton);
    try expect(!try j.can(.@"operation.abort"));
    // Closed, the conflicts are left as they are, and the banner opens them again.
    j.send(.@"dialog.cancel", {});
    try j.expectStack(&.{.ChangesView});
    j.send(.@"conflicts.view", {});
    j.send(.@"conflict.useHead", .{ .path = "app.js" });
    try j.finishWith(.@"Op.ResolveConflictedFile", j.status(.{ .stash = true }));
    try j.expectSteps(&.{ .@"Git.ResolveFile", .@"Git.Status" });
    j.send(.@"dialog.cancel", {});
    try j.expectStack(&.{.ChangesView});
    try expectEqual(null, j.state().repo.operation);
    try expect(try j.can(.@"commit.submit"));
    try expect(j.state().repo.hasStash);
}

test "changes go to the stash and come back" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try expect(!listsArea((try j.modelOf(.ChangesView)).chrome.sidebar, .stash));
    j.send(.@"changes.stashAll", {});
    _ = try j.request(.@"Op.StashAll");
    try j.answer(.@"Op.StashAll", .{ .@"Git.StashPush" = made_stash });
    const stashed = journey.app_js_modified;
    try j.finishWith(.@"Op.StashAll", j.status(.{ .changes = no_changes, .stash = true, .stashFiles = stashed }));
    try j.expectStack(&.{.ChangesView});
    try expect(listsArea((try j.modelOf(.ChangesView)).chrome.sidebar, .stash));

    j.send(.@"area.select", .{ .area = .stash });
    try j.expectView(.StashView);
    try expectEqualStrings("main", j.app.st().branch);
    j.send(.@"stashFile.select", .{ .path = "app.js" });
    try expectEqualStrings("app.js", (try j.request(.@"Op.LoadDiff")).request.@"Op.LoadDiff".extent.plain.stash.path);
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .path = "app.js" } }, j.status(.{
        .changes = no_changes,
        .stash = true,
        .stashFiles = stashed,
    }));
    // A file of the stash stays selected though the working tree has no such change.
    try expectEqualStrings("app.js", j.app.selection.file.get().?);

    j.send(.@"stash.restore", {});
    try j.finishWith(.@"Op.RestoreStash", j.status(.{}));
    try j.expectStack(&.{.ChangesView});
    try expect(!j.state().repo.hasStash);
    try expect(!listsArea((try j.modelOf(.ChangesView)).chrome.sidebar, .stash));
}

test "a changed file is stashed alone, and a file of the stash restored with the stash kept" {
    // docs/decisions.md: Tower's "Stash <file>", and a change of a stash applied alone.
    const j = try Journey.start(.{});
    defer j.destroy();
    // The menu bar's item stashes nothing while no changed file is selected.
    try expect(!try j.can(.@"changes.file.stash"));
    j.send(.@"changes.file.contextMenu", .{ .path = "app.js" });
    try expect(try j.can(.@"changes.file.stash"));
    j.send(.@"changes.file.stash", {});
    try expectPaths(&.{"app.js"}, (try j.step(.@"Op.StashAll", .@"Git.StashFiles")).paths);
    // A second report of the stash comes late, and changes nothing.
    try j.answerTwice(.@"Op.StashAll", .{ .@"Git.StashFiles" = made_stash });
    const stashed = journey.app_js_modified;
    try j.finishWith(.@"Op.StashAll", j.status(.{ .stash = true, .stashFiles = stashed }));
    try j.expectStack(&.{.ChangesView});

    // Where the branch has a stash, the menu bar's item, on the file selected, asks first.
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    try expect(try j.can(.@"changes.file.stash"));
    j.send(.@"changes.file.stash", {});
    try j.expectView(.ConfirmOverwriteStashDialog);
    j.send(.@"dialog.submit", {});
    try expectPaths(&.{"app.js"}, (try j.step(.@"Op.StashAll", .@"Git.StashFiles")).paths);
    try j.answer(.@"Op.StashAll", .{ .@"Git.StashFiles" = made_stash });
    try j.finishWith(.@"Op.StashAll", j.status(.{ .changes = no_changes, .stash = true, .stashFiles = stashed }));
    try j.expectStack(&.{.ChangesView});
    // Stash All Changes stashes every change, as it did.
    j.notify(.{ .status = j.status(.{ .stash = true, .stashFiles = stashed }) });
    j.send(.@"changes.stashAll", {});
    j.send(.@"dialog.submit", {});
    _ = try j.step(.@"Op.StashAll", .@"Git.StashPush");
    try j.answer(.@"Op.StashAll", .{ .@"Git.StashPush" = made_stash });
    try j.finishWith(.@"Op.StashAll", j.status(.{ .changes = no_changes, .stash = true, .stashFiles = stashed }));

    // The menu of a file of the stash restores it, and the stash stays; so does the menu bar's
    // item on the file of the stash selected, which needs one.
    j.send(.@"area.select", .{ .area = .stash });
    try expect(!try j.can(.@"stashFile.restore"));
    j.send(.@"stashFile.contextMenu", .{ .path = "app.js" });
    try j.expectView(.StashFileContextMenu);
    j.send(.@"stashFile.restore", {});
    try expectEqualStrings("app.js", (try j.step(.@"Op.RestoreStashFile", .@"Git.StashRestoreFile")).path);
    // A second report of the restore comes late, and changes nothing.
    try j.answerTwice(.@"Op.RestoreStashFile", .{ .@"Git.StashRestoreFile" = {} });
    try j.finishWith(.@"Op.RestoreStashFile", j.status(.{ .stash = true, .stashFiles = stashed }));
    try j.expectStack(&.{.StashView});
    j.send(.@"stashFile.select", .{ .path = "app.js" });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .path = "app.js" } }, j.status(.{
        .stash = true,
        .stashFiles = stashed,
    }));
    j.send(.@"stashFile.restore", {});
    try expectEqualStrings("app.js", (try j.step(.@"Op.RestoreStashFile", .@"Git.StashRestoreFile")).path);
}

test "the files whose boxes are checked are stashed, the others left" {
    // docs/decisions.md: Stash Checked Files, as Tower stashes the files selected.
    const j = try Journey.start(.{});
    defer j.destroy();
    // Every box is checked: Stash All Changes stashes them all.
    try expectEqualStrings(
        "Every file is checked: Stash All Changes stashes them",
        (try j.withheld(.@"changes.stashChecked")).?.why,
    );
    j.send(.@"changes.file.toggleInclude", .{ .path = "notes.txt" });
    try expect(try j.can(.@"changes.stashChecked"));
    j.send(.@"changes.stashChecked", {});
    try expectPaths(&.{"app.js"}, (try j.step(.@"Op.StashAll", .@"Git.StashFiles")).paths);
    try j.answer(.@"Op.StashAll", .{ .@"Git.StashFiles" = made_stash });
    const notes: []const t.Change = &.{.{ .path = "notes.txt", .kind = .modified }};
    const stashed = journey.app_js_modified;
    try j.finishWith(.@"Op.StashAll", j.status(.{ .changes = notes, .stash = true, .stashFiles = stashed }));
    try j.expectStack(&.{.ChangesView});
    // The file left is not checked, as it was not.
    try expectEqualStrings(
        "No file is checked: check the files to stash",
        (try j.withheld(.@"changes.stashChecked")).?.why,
    );

    // The menu of a changed file stashes the files checked too, and asks first where the branch
    // has a stash.
    j.notify(.{ .status = j.status(.{ .stash = true, .stashFiles = stashed }) });
    j.send(.@"changes.file.toggleInclude", .{ .path = "notes.txt" });
    j.send(.@"changes.file.toggleInclude", .{ .path = "app.js" });
    j.send(.@"changes.file.contextMenu", .{ .path = "app.js" });
    try expect(try j.can(.@"changes.stashChecked"));
    j.send(.@"changes.stashChecked", {});
    try j.expectView(.ConfirmOverwriteStashDialog);
    j.send(.@"dialog.submit", {});
    try expectPaths(&.{"notes.txt"}, (try j.step(.@"Op.StashAll", .@"Git.StashFiles")).paths);
}

test "under the stash and the menu of a file of it, the menu bar stashes the files checked and says why not" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const stashed = journey.app_js_modified;
    // A repository with no remote, whose branch has a stash.
    const no_remote = j.status(.{
        .remote = false,
        .remoteName = null,
        .published = &.{},
        .remotes = &.{},
        .remoteBranches = &.{},
        .stash = true,
        .stashFiles = stashed,
    });
    j.notify(.{ .status = no_remote });
    j.send(.@"changes.file.toggleInclude", .{ .path = "notes.txt" });
    j.send(.@"area.select", .{ .area = .stash });
    try j.expectView(.StashView);
    try expect(try j.can(.@"changes.stashChecked"));
    j.send(.@"stashFile.contextMenu", .{ .path = "app.js" });
    try j.expectView(.StashFileContextMenu);
    try expectEqual(.noRemote, (try j.withheld(.@"remote.fetch")).?.reason.canFetch);
    try expectEqual(.noRemote, (try j.withheld(.@"remote.pull")).?.reason.canPull);
    // The branch has a stash: Stash Checked Files asks first, as it does from the changes.
    j.send(.@"changes.stashChecked", {});
    try j.expectView(.ConfirmOverwriteStashDialog);
    j.send(.@"dialog.cancel", {});

    // No file checked: neither the stash nor the menu of a file of it stashes.
    j.send(.@"area.select", .{ .area = .changes });
    j.send(.@"changes.file.toggleInclude", .{ .path = "app.js" });
    j.send(.@"area.select", .{ .area = .stash });
    try expectEqual(.noneChecked, (try j.withheld(.@"changes.stashChecked")).?.reason.checkedStashable);
    j.send(.@"stashFile.contextMenu", .{ .path = "app.js" });
    try expectEqual(.noneChecked, (try j.withheld(.@"changes.stashChecked")).?.reason.checkedStashable);
    j.send(.dismiss, {});

    // A merge that waits, with the stash of the branch: nothing is stashed or patched.
    j.send(.@"area.select", .{ .area = .changes });
    j.send(.@"changes.file.toggleInclude", .{ .path = "app.js" });
    j.send(.@"area.select", .{ .area = .stash });
    j.notify(.{ .status = j.status(.{
        .stash = true,
        .stashFiles = stashed,
        .operation = .merge,
        .mergedBranch = "feature-x",
    }) });
    j.send(.@"stashFile.contextMenu", .{ .path = "app.js" });
    try j.expectView(.StashFileContextMenu);
    try expectEqual(.waiting, (try j.withheld(.@"changes.stashAll")).?.reason.changesOnBranch);
    try expectEqual(.waiting, (try j.withheld(.@"changes.stashChecked")).?.reason.checkedStashable);
    try expectEqual(.waiting, (try j.withheld(.@"changes.createPatch")).?.reason.changesPatchable);
    try expectEqual(.waiting, (try j.withheld(.@"changes.applyPatch")).?.reason.patchApplicable);
    // A rebase that waits, of a branch checked out where it is: no branch is made.
    j.notify(.{ .status = j.status(.{
        .stash = true,
        .stashFiles = stashed,
        .operation = .rebase,
        .rebasedBranch = "feature-x",
    }) });
    try j.expectView(.StashFileContextMenu);
    try expectEqual(.rebasing, (try j.withheld(.@"branch.new.open")).?.reason.canCreateBranch);
}

/// That `paths` are `expected`, in order.
fn expectPaths(expected: []const []const u8, paths: []const []const u8) !void {
    try expectEqual(expected.len, paths.len);
    for (expected, paths) |want, path| try expectEqualStrings(want, path);
}

/// Whether `sidebar` has a row of `area`.
fn listsArea(sidebar: t.Sidebar, area: t.Area) bool {
    for (sidebar.areas) |item| if (item.area == area) return true;
    return false;
}

/// The areas `sidebar` lists, in order, and the one selected.
fn expectAreas(sidebar: t.Sidebar, areas: []const t.Area, selected: t.Area) !void {
    try expectEqual(areas.len, sidebar.areas.len);
    for (sidebar.areas, areas) |item, area| {
        try expectEqual(area, item.area);
        try expectEqual(area == selected, item.selected);
    }
}

test "the sidebar lists the areas of the repository open, the one shown selected" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const all: []const t.Area = &.{ .changes, .history, .issues, .reflog, .files };
    try expectAreas((try j.modelOf(.ChangesView)).chrome.sidebar, all, .changes);
    j.send(.@"area.select", .{ .area = .history });
    try expectAreas((try j.modelOf(.HistoryView)).chrome.sidebar, all, .history);

    // Stashed Changes is listed while the current branch has a stash, under Issues.
    j.notify(.{ .status = j.status(.{ .stash = true }) });
    const stashed: []const t.Area = &.{ .changes, .history, .issues, .stash, .reflog, .files };
    try expectAreas((try j.modelOf(.HistoryView)).chrome.sidebar, stashed, .history);
    j.send(.@"area.select", .{ .area = .stash });
    try expectAreas((try j.modelOf(.StashView)).chrome.sidebar, stashed, .stash);
    j.send(.@"area.select", .{ .area = .changes });
    try expectAreas((try j.modelOf(.ChangesView)).chrome.sidebar, stashed, .changes);

    // Each row is worded by the core.
    try expectEqualStrings("Stashed Changes", t.Area.stash.text());
    try expectEqualStrings("Show the history of the current branch", t.Area.history.help());
}

test "the sidebar's row of the changes counts the changed files, in every area" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try expectEqualStrings("2", (try j.modelOf(.ChangesView)).chrome.sidebar.areas[0].badge.?);
    try expectEqual(null, (try j.modelOf(.ChangesView)).chrome.sidebar.areas[1].badge);
    j.notify(.{ .status = j.status(.{ .stash = true }) });
    j.send(.@"area.select", .{ .area = .history });
    try expectEqualStrings("2", (try j.modelOf(.HistoryView)).chrome.sidebar.areas[0].badge.?);
    j.send(.@"area.select", .{ .area = .stash });
    try expectEqualStrings("2", (try j.modelOf(.StashView)).chrome.sidebar.areas[0].badge.?);
    try expectEqual(null, (try j.modelOf(.StashView)).chrome.sidebar.areas[3].badge);
    // Without a changed file, the row has no count.
    j.notify(.{ .status = j.status(.{ .changes = no_changes, .stash = true }) });
    try expectEqual(null, (try j.modelOf(.StashView)).chrome.sidebar.areas[0].badge);
}

test "area.select goes to each area, stays on the one shown, and shows the changes for a stash that is gone" {
    const j = try Journey.start(.{});
    defer j.destroy();
    // Offered on the area shown too, where it stays: the selection is kept.
    try expect(try j.can(.@"area.select"));
    j.send(.@"changes.file.select", .{ .path = "app.js" });
    j.send(.@"area.select", .{ .area = .changes });
    try j.expectStack(&.{.ChangesView});
    try expectEqualStrings("app.js", j.app.selection.file.get().?);

    j.send(.@"area.select", .{ .area = .history });
    try j.expectStack(&.{.HistoryView});
    j.send(.@"area.select", .{ .area = .history });
    try j.expectStack(&.{.HistoryView});

    // The stash's area without a stash, as a row drawn before it was gone sends it.
    try expect(!j.state().repo.hasStash);
    j.send(.@"area.select", .{ .area = .stash });
    try j.expectStack(&.{.ChangesView});

    j.notify(.{ .status = j.status(.{ .stash = true }) });
    j.send(.@"area.select", .{ .area = .stash });
    try j.expectStack(&.{.StashView});
    j.send(.@"area.select", .{ .area = .stash });
    try j.expectStack(&.{.StashView});

    // Over a foldout the area is shown, and the foldout closes.
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"area.select", .{ .area = .history });
    try j.expectStack(&.{.HistoryView});
}

test "the stash view lists the files of the stash and shows the diff of the one picked" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const stashed: []const t.ChangedFile = &.{
        .{ .path = "app.js", .kind = .modified },
        .{ .path = "new.txt", .kind = .new },
    };
    j.notify(.{ .status = j.status(.{ .changes = no_changes, .stash = true, .stashFiles = stashed }) });
    j.send(.@"area.select", .{ .area = .stash });
    var model = (try j.shown()).top().view_model.StashView;
    try expectEqual(2, model.files.?.len);
    try expectEqual(.new, model.files.?[1].kind);
    try expectEqual(.nothingSelected, std.meta.activeTag(model.diff));
    try expectEqualStrings("Fetch origin", model.chrome.remote.title);

    j.send(.@"stashFile.select", .{ .path = "new.txt" });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{
        .path = "new.txt",
        .hunks = &.{.{
            .header = "@@ -0,0 +1 @@",
            .oldStart = 0,
            .oldLines = 0,
            .newStart = 1,
            .newLines = 1,
            .lines = &.{.{ .kind = .added, .newLine = 1, .text = "new" }},
        }},
    } }, j.status(.{ .changes = no_changes, .stash = true, .stashFiles = stashed }));
    model = (try j.shown()).top().view_model.StashView;
    try expect(model.files.?[1].selected and !model.files.?[0].selected);
    try expectEqual(2, model.diff.lines.lines.total);
    try expectEqual(2, j.slice(j.arena.allocator(), .diffLines, 0, 10, null).?.len);
    // A diff of the stash is not the changes view's.
    j.send(.@"area.select", .{ .area = .changes });
    try expectEqual(.noChanges, std.meta.activeTag((try j.shown()).top().view_model.ChangesView.diff));
}

test "the stash view closes when the stash is gone" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .stash = true }) });
    j.send(.@"area.select", .{ .area = .stash });
    j.send(.@"stash.discard", {});
    try j.expectStack(&.{ .StashView, .ConfirmDiscardStashDialog });
    j.send(.@"dialog.cancel", {});
    j.notify(.{ .status = j.status(.{}) }); // dropped in a terminal
    try j.expectStack(&.{.ChangesView});
}

test "under a sheet the stash view gives way to the changes when the stash goes, and the sheet stays" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .stash = true }) });
    j.send(.@"area.select", .{ .area = .stash });
    j.send(.@"stash.discard", {});
    j.notify(.{ .status = j.status(.{}) }); // dropped in a terminal
    try j.expectStack(&.{ .ChangesView, .ConfirmDiscardStashDialog });
    // Discard drops nothing where the branch has no stash, as GitHub Desktop's does, and closes.
    j.send(.@"dialog.submit", {});
    try j.finishWith(.@"Op.DiscardStash", j.status(.{}));
    try j.expectStack(&.{.ChangesView});
    try expectEqual(null, (try j.shown()).@"error");
    // A sheet the menu bar opens over the stash view, which the person types in, stays too.
    j.notify(.{ .status = j.status(.{ .branch = "feature-x", .stash = true }) });
    j.send(.@"area.select", .{ .area = .stash });
    j.send(.@"branch.rename.open", {});
    j.notify(.{ .status = j.status(.{ .branch = "feature-x" }) });
    try j.expectStack(&.{ .ChangesView, .RenameBranchDialog });
}

test "with its prompt off, the stash is discarded without a confirmation" {
    var settings: t.StateSettings = .{};
    settings.prompts.discardingStash = false;
    const j = try Journey.start(.{ .settings = settings });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .stash = true }) });
    j.send(.@"area.select", .{ .area = .stash });
    j.send(.@"stash.discard", {});
    try j.expectStack(&.{.StashView});
    try j.finishWith(.@"Op.DiscardStash", j.status(.{}));
    try j.expectStack(&.{.ChangesView});
    try expect(!j.state().repo.hasStash);
}

test "a branch of a menu is renamed by its name" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.contextMenu", .{ .branch = "feature-x" });
    j.send(.@"branch.rename.open", {});
    j.edit(.{ .RenameBranchDialog = .{ .name = "feature y" } });
    j.send(.@"dialog.submit", {});
    const rename = (try j.request(.@"Op.RenameBranch")).request.@"Op.RenameBranch";
    try expectEqualStrings("feature-x", rename.branch);
    try expectEqualStrings("feature-y", rename.name); // cleaned, as the form says it will be
}

test "the items of the Branch menu open their dialogs from every main view, in the core's words" {
    const texts = journey.M.texts;
    try expectEqualStrings("Branch", texts.branch_menu);
    try expectEqualStrings("Repository", texts.repository_menu);
    try expectEqualStrings("Rebase Current Branch\u{2026}", texts.rebase_current_branch_ellipsis);
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .branch = "feature-x", .stash = true }) });
    const Item = struct { journey.M.Action, journey.M.View };
    const items = [_]Item{
        .{ .@"branch.merge.open", .MergeDialog },
        .{ .@"branch.squashMerge.open", .MergeDialog },
        .{ .@"branch.rebase.open", .RebaseDialog },
        .{ .@"branch.rename.open", .RenameBranchDialog },
        .{ .@"branch.delete.open", .DeleteBranchDialog },
    };
    j.refresh();
    for (0..3) |round| {
        // The changes view, the history, the stash.
        if (round == 1) j.send(.@"area.select", .{ .area = .history });
        if (round == 2) j.send(.@"area.select", .{ .area = .stash });
        const under = (try j.top()).view;
        inline for (items) |item| {
            try expect(try j.can(item[0]));
            j.send(item[0], {});
            try j.expectStack(&.{ under, item[1] });
            j.send(.@"dialog.cancel", {});
        }
    }
    // The squash and merge opens the merge dialog with its strategy.
    j.send(.@"branch.squashMerge.open", {});
    try expectEqualStrings("Squash and merge", (try j.shown()).top().view_model.MergeDialog.primary);
}

// ---- the sidebar's branches ----
// docs/adr/index.md#0215

test "the sidebar lists the local branches as a tree, folders before what they hold, in the order of their refs" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const worktrees: []const t.WorktreeInfo = &.{
        .{ .path = journey.demo, .branch = "main", .main = true },
        .{ .path = "/r/wt-1", .branch = "feature/a" },
    };
    j.notify(.{ .status = j.status(.{
        .branches = &.{ "main", "feature/b/c", "zeta", "feature/a", "feature-x" },
        .published = &.{ "main", "feature/a" },
        .worktrees = worktrees,
    }) });
    const rows = (try j.shown()).top().view_model.ChangesView.chrome.sidebar.branches;
    const Want = struct { kind: t.BranchRowKind, id: []const u8, name: []const u8, parent: ?u32 };
    const want = [_]Want{
        .{ .kind = .branch, .id = "refs/heads/feature-x", .name = "feature-x", .parent = null },
        .{ .kind = .folder, .id = "refs/heads/feature/", .name = "feature", .parent = null },
        .{ .kind = .branch, .id = "refs/heads/feature/a", .name = "a", .parent = 1 },
        .{ .kind = .folder, .id = "refs/heads/feature/b/", .name = "b", .parent = 1 },
        .{ .kind = .branch, .id = "refs/heads/feature/b/c", .name = "c", .parent = 3 },
        .{ .kind = .branch, .id = "refs/heads/main", .name = "main", .parent = null },
        .{ .kind = .branch, .id = "refs/heads/zeta", .name = "zeta", .parent = null },
    };
    try expectEqual(want.len, rows.len);
    for (want, rows) |w, row| {
        try expectEqual(w.kind, row.kind);
        try expectEqualStrings(w.id, row.id);
        try expectEqualStrings(w.name, row.name);
        try expectEqual(w.parent, row.parent);
        try expectEqual(null, row.remote);
        try expectEqual(null, row.trackedBy);
        try expect(!row.selected);
    }
    // A folder carries no branch and no mark; a branch its whole name.
    try expectEqual(null, rows[1].branch);
    try expect(rows[1].published and !rows[1].current);
    try expectEqualStrings("feature/b/c", rows[4].branch.?);
    // The marks: the branch checked out and the default one, one not published, one of a worktree.
    try expect(rows[5].current and rows[5].isDefault and rows[5].published);
    try expect(!rows[0].current and !rows[0].isDefault and !rows[0].published);
    try expectEqualStrings("In wt-1", rows[2].worktree.?);
    try expectEqual(null, rows[5].worktree); // the worktree open has it, which is no other
    // A detached HEAD marks no row.
    j.notify(.{ .status = j.status(.{ .tip = .detached, .branch = "" }) });
    for ((try j.shown()).top().view_model.ChangesView.chrome.sidebar.branches) |row| try expect(!row.current);
}

test "a rebase of a published branch warns of the force push only while Settings › Prompts asks for it" {
    const j = try Journey.start(.{ .settings = .{ .prompts = .{ .forcePushing = false } } });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .changes = no_changes }) });
    j.send(.@"branch.rebase.open", {});
    try j.pick(.{ .RebaseDialog = .{ .branch = "feature-x" } });
    j.send(.@"dialog.submit", {});
    // As GitHub Desktop's `startRebase` reads `askForConfirmationOnForcePush`.
    try expectEqualStrings("feature-x", (try j.request(.@"Op.Rebase")).request.@"Op.Rebase".branch);
    try j.expectStack(&.{ .ChangesView, .RebaseDialog });
}
