//! Journeys: git-flow set up in git-flow's keys, and a branch of each kind started from its base
//! (docs/adr/0300-branches-follow-a-workflow.md).

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const branches: []const []const u8 = &.{ "main", "develop" };

/// git-flow set up with its defaults on `main` and `develop`.
const flow: t.GitFlow = .{ .production = "main", .development = "develop", .prefixes = .{} };

test "Set Up Git-Flow writes git-flow's defaults, the default branch as the production branch" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .branches = &.{"main"} }) });
    try expect(try j.can(.@"gitflow.setup.open"));
    try expect(!try j.can(.@"gitflow.edit.open"));
    try expect(!try j.can(.@"gitflow.start.open"));
    j.send(.@"gitflow.setup.open", {});
    const model = (try j.shown()).top().view_model.GitFlowSetupDialog;
    try expectEqualStrings("Set Up Git-Flow", model.title);
    try expectEqualStrings("Set Up", model.primary);
    const values = j.app.forms.get(.GitFlowSetupDialog).?;
    try expectEqualStrings("main", values.production.?);
    try expectEqualStrings("develop", values.development.?);
    try expectEqualStrings("feature/", values.feature.?);
    try expectEqualStrings("hotfix/", values.hotfix.?);
    try expectEqualStrings("", values.versionTag.?);
    j.edit(.{ .GitFlowSetupDialog = .{ .versionTag = " v " } });
    j.send(.@"dialog.submit", {});
    const set = try j.step(.@"Op.SetUpGitFlow", .@"Git.SetUpGitFlow");
    try expectEqualStrings("main", set.production);
    try expectEqualStrings("develop", set.development);
    try expectEqualStrings("bugfix/", set.prefixes.bugfix);
    // The prefix of support branches, which the sheet has no field for, as git-flow writes it.
    try expectEqualStrings("support/", set.prefixes.support);
    try expectEqualStrings("v", set.prefixes.versionTag);
    try j.finishWith(.@"Op.SetUpGitFlow", j.status(.{ .branches = branches, .gitFlow = flow }));
    try j.expectStack(&.{.ChangesView});
    try expect(!try j.can(.@"gitflow.setup.open"));
    try expect(try j.can(.@"gitflow.edit.open"));
    try expect(try j.can(.@"gitflow.start.open"));
}

test "the setup names a local branch to release from, and another to develop on, and a prefix of each kind" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .branches = &.{"main"} }) });
    j.send(.@"gitflow.setup.open", {});
    j.edit(.{ .GitFlowSetupDialog = .{ .production = "trunk", .development = "trunk", .feature = "" } });
    const checked = try j.form(.GitFlowSetupDialog);
    try expectEqualStrings("No local branch is named trunk", checked.errors.production.?);
    try expectEqualStrings("Required", checked.errors.feature.?);
    j.edit(.{ .GitFlowSetupDialog = .{ .production = "main", .development = "main", .feature = "f/" } });
    const same = try j.form(.GitFlowSetupDialog);
    try expectEqual(null, same.errors.production);
    try expectEqualStrings("Must be another branch than the production branch", same.errors.development.?);
    j.send(.@"dialog.submit", {});
    try expectEqual(0, j.unresolved());
}

test "Edit Git-Flow opens with the setup the repository keeps" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const kept: t.GitFlow = .{
        .production = "master",
        .development = "dev",
        .prefixes = .{ .feature = "feat/", .support = "sup/", .versionTag = "v" },
    };
    j.notify(.{ .status = j.status(.{ .branches = &.{ "master", "dev" }, .gitFlow = kept }) });
    j.send(.@"gitflow.edit.open", {});
    const model = (try j.shown()).top().view_model.GitFlowSetupDialog;
    try expectEqualStrings("Edit Git-Flow", model.title);
    try expectEqualStrings("Save", model.primary);
    const values = j.app.forms.get(.GitFlowSetupDialog).?;
    try expectEqualStrings("master", values.production.?);
    try expectEqualStrings("dev", values.development.?);
    try expectEqualStrings("feat/", values.feature.?);
    try expectEqualStrings("v", values.versionTag.?);
    j.send(.@"dialog.submit", {});
    // The support branches keep the prefix the repository has.
    try expectEqualStrings("sup/", (try j.step(.@"Op.SetUpGitFlow", .@"Git.SetUpGitFlow")).prefixes.support);
}

test "Start Feature makes the branch from develop, after its prefix, keeps its base and checks it out" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .branches = branches, .gitFlow = flow }) });
    j.send(.@"gitflow.start.open", .{ .kind = .feature });
    const model = (try j.shown()).top().view_model.GitFlowStartDialog;
    try expectEqualStrings("Start Feature", model.title);
    try expectEqualStrings("Start Feature", model.primary);
    try expectEqualStrings("feature/", model.namePrefix.?);
    const unnamed = "The branch will be made from develop, stacked on it, and checked out.";
    try expectEqualStrings(unnamed, model.explanation.?);
    j.edit(.{ .GitFlowStartDialog = .{ .name = "log in" } });
    try expectEqualStrings("Will be started as feature/log-in", (try j.form(.GitFlowStartDialog)).hints.name.?);
    const named = (try j.shown()).top().view_model.GitFlowStartDialog.explanation.?;
    try expectEqualStrings("feature/log-in will be made from develop, stacked on it, and checked out.", named);
    j.send(.@"dialog.submit", {});
    const start = try j.step(.@"Op.StartGitFlowBranch", .@"Git.Branch");
    try expectEqualStrings("feature/log-in", start.name);
    try expectEqualStrings("develop", start.from.?);
    try expectEqualStrings("develop", start.parent.?);
    try expect(start.gitFlow);
    const started: []const []const u8 = &.{ "main", "develop", "feature/log-in" };
    const after = j.status(.{ .branches = started, .gitFlow = flow, .changes = &.{} });
    try j.finishWith(.@"Op.StartGitFlowBranch", after);
    // Then it is checked out, as after New Branch, with no changes to bring along.
    const checkout = (try j.request(.@"Op.CheckoutBranch")).request.@"Op.CheckoutBranch";
    try expectEqualStrings("feature/log-in", checkout.branch);
}

test "Start Hotfix makes the branch from the production branch, and refuses a name taken" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const taken: []const []const u8 = &.{ "main", "develop", "hotfix/1.2.1" };
    j.notify(.{ .status = j.status(.{ .branches = taken, .gitFlow = flow }) });
    j.send(.@"gitflow.start.open", .{ .kind = .hotfix });
    try expectEqualStrings("Start Hotfix", (try j.shown()).top().view_model.GitFlowStartDialog.title);
    j.edit(.{ .GitFlowStartDialog = .{ .name = "1.2.1" } });
    const refused = (try j.form(.GitFlowStartDialog)).errors.name.?;
    try expectEqualStrings("A branch named hotfix/1.2.1 already exists", refused);
    j.edit(.{ .GitFlowStartDialog = .{ .name = "1.2.2" } });
    j.send(.@"dialog.submit", {});
    const start = try j.step(.@"Op.StartGitFlowBranch", .@"Git.Branch");
    try expectEqualStrings("hotfix/1.2.2", start.name);
    try expectEqualStrings("main", start.from.?);
}
