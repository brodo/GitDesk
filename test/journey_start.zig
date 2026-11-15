//! Journeys: starting the app. The state loads, and the first view is the
//! onboarding, the blank slate or the changes of the last repository.

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const demo = journey.demo;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

test "the first run shows the onboarding, then the blank slate" {
    const j = try Journey.start(.{ .welcome_completed = false, .blank = true });
    defer j.destroy();
    try j.expectView(.WelcomeConfigureGit);
    const form = try j.form(.WelcomeConfigureGit);
    try expectEqualStrings("Ada", form.fields.name.?); // git's config fills the step
    try expectEqualStrings("ada@example.com", form.fields.email.?);
    try expect((try j.shown()).form.?.valid);

    j.send(.@"dialog.submit", {});
    const identity = (try j.request(.@"Op.CompleteWelcome")).payload.@"Op.CompleteWelcome";
    try expectEqualStrings("Ada", identity.name); // the executor gets what the form holds
    try expectEqualStrings("ada@example.com", identity.email);
    try expectEqual(.@"Op.CompleteWelcome", (try j.shown()).blocking().?.op);
    try expectEqualStrings("Saving your name and email\u{2026}", (try j.busy()).?);
    try j.finishEmpty(.@"Op.CompleteWelcome");
    try j.expectView(.NoRepositoriesView);
    try expect(j.state().app.welcomeCompleted);
    try expect(!j.state().app.hasRepositories);
}

test "a form that is not valid can't be submitted, and says why" {
    const j = try Journey.start(.{ .welcome_completed = false, .blank = true });
    defer j.destroy();
    j.edit(.{ .WelcomeConfigureGit = .{ .email = "ada" } });
    const form = try j.form(.WelcomeConfigureGit);
    try expectEqualStrings("Not an email address", form.errors.email.?);
    try expectEqualStrings("Ada", form.fields.name.?); // an edit sends only what changed
    try expect(!try j.can(.@"dialog.submit"));
    const shown_form = (try j.shown()).form.?;
    try expect(!shown_form.valid); // the library decides it from the errors
    try expectEqual(1, shown_form.edits);

    j.send(.@"dialog.submit", {});
    try j.expectRejected(.form_not_valid);
    j.edit(.{ .WelcomeConfigureGit = .{ .email = "ada@example.com" } });
    j.send(.@"dialog.submit", {});
    try j.finishEmpty(.@"Op.CompleteWelcome");
    try j.expectView(.NoRepositoriesView);
    try expectEqual(null, (try j.shown()).form); // the blank slate has no form
    try expectEqual(null, j.app.forms.get(.WelcomeConfigureGit)); // a closed form is forgotten
}

test "the last repository opens in its changes" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try j.expectView(.ChangesView);
    const state = j.state();
    try expect(state.app.hasRepositories and state.repo.hasChanges and state.repo.hasIncludedChanges);
    try expectEqual(.upToDate, state.repo.remoteStatus);
    try expect(state.repo.branchIsDefault and state.repo.branchPublished);
    try expectEqual(.CommitMessageForm, (try j.shown()).form.?.form());
    try expectEqualStrings(demo, j.app.current.get().?);
    try expectEqual(0, j.unresolved());
}

test "the first request names no repository, and waits without a view" {
    const j = try Journey.begin();
    defer j.destroy();
    try expect(j.ev == .waiting);
    const request = try j.request(.@"Op.LoadAppState");
    try expectEqual(null, request.subject.?.repository);
    j.send(.@"app.quit", {});
    try j.expectRejected(.busy);
}

test "a failed start shows the error and can be tried again" {
    const j = try Journey.begin();
    defer j.destroy();
    try j.fail(.@"Op.LoadAppState", .{ .name = .@"Git.Failed", .cause = "the settings can't be read" });
    try j.expectView(.StartErrorView);
    const shown = try j.shown();
    try expectEqual(.@"Git.Failed", shown.@"error".?.name);
    try expectEqualStrings("the settings can't be read", shown.@"error".?.cause);
    try expectEqual(null, shown.view_model.StartErrorView.activity);

    j.send(.@"start.retry", {});
    try expectEqual(.@"Op.LoadAppState", (try j.shown()).blocking().?.op);
    try expectEqual(1, (try j.shown()).view_model.StartErrorView.activity.?.len);
    try j.finish(.@"Op.LoadAppState", .{ .@"Op.LoadAppState" = j.appState(.{}) });
    try j.expectView(.ChangesView);
}

test "a result that holds what its type can't rule out is refused, and goes the way of a failure" {
    const j = try Journey.begin();
    defer j.destroy();
    var loaded = j.appState(.{});
    loaded.repositories = &.{""};
    try j.finish(.@"Op.LoadAppState", .{ .@"Op.LoadAppState" = loaded });
    try expect(!j.state().app.hasRepositories);
    try j.expectView(.StartErrorView);
    const shown = try j.shown();
    try expectEqual(.@"Result.Invalid", shown.@"error".?.name);
    try expectEqualStrings("an item of repositories must not be empty", shown.@"error".?.cause);
}

test "a refused result of a concurrent request is a notice" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"app.activated", {});
    try j.finish(.@"Op.RefreshStatus", .{ .@"Op.RefreshStatus" = .{ .status = j.status(.{ .branch = "" }) } });
    try j.expectView(.ChangesView);
    try expectEqualStrings("main", j.app.st().branch); // the status is not taken
    const notice = (try j.shown()).view_model.ChangesView.notice.?;
    try expectEqualStrings("Op.RefreshStatus", notice.op);
    try expectEqualStrings("Result.Invalid", notice.@"error");
    try expectEqualStrings("branch must not be empty", notice.cause);
    try expectEqualStrings("Couldn't read the changes: branch must not be empty", notice.text);
}

test "a status snapshot older than the one held is ignored" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const old = j.status(.{ .branch = "old" });
    const new = j.status(.{ .branch = "new" });
    j.notify(.{ .status = new });
    j.notify(.{ .status = old }); // a slow request that finished late
    try expectEqualStrings("new", j.app.st().branch);
}

test "a status snapshot of another repository is ignored" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .repository = "/r/other", .branch = "theirs" }) });
    try expectEqualStrings("main", j.app.st().branch);
    j.notify(.{ .status = j.status(.{ .repository = null }) });
    j.notify(.{ .status = j.status(.{ .branch = "" }) }); // not a status at all
    try expectEqualStrings("main", j.app.st().branch);
}

test "settings from outside replace what they hold and keep the rest" {
    const j = try Journey.start(.{ .settings = .{ .branchSwitchBehavior = .stash } });
    defer j.destroy();
    try expectEqual(.stash, j.state().settings.branchSwitchBehavior);
    j.notify(.{ .settings = .{ .prompts = .{ .forcePushing = false } } });
    const settings = j.state().settings;
    try expect(!settings.prompts.forcePushing and settings.prompts.undoCommit);
    try expectEqual(.stash, settings.branchSwitchBehavior);
}

test "creating the first repository opens its changes" {
    const j = try Journey.start(.{ .blank = true });
    defer j.destroy();
    try j.expectView(.NoRepositoriesView);
    j.send(.@"repository.create.open", {});
    try j.expectStack(&.{ .NoRepositoriesView, .CreateRepositoryDialog });
    try expect(!try j.can(.@"dialog.submit")); // it has no name yet

    j.edit(.{ .CreateRepositoryDialog = .{ .name = "notes", .path = "/r" } });
    const form = try j.form(.CreateRepositoryDialog);
    try expectEqualStrings("The repository will be created at /r/notes", form.hints.path.?);
    j.send(.@"dialog.submit", {});
    const request = try j.request(.@"Op.CreateRepository");
    try expectEqual(null, request.subject.?.repository);
    try expectEqualStrings("/r/notes", request.payload.@"Op.CreateRepository".path);
    try expectEqualStrings("", request.payload.@"Op.CreateRepository".description);
    try expect(!request.payload.@"Op.CreateRepository".readme);
    const created = j.status(.{ .repository = "/r/notes", .remote = false, .changes = &.{}, .published = &.{} });
    const result: journey.t.RepositoryResult = .{ .status = created, .repository = "/r/notes" };
    try j.finish(.@"Op.CreateRepository", .{ .@"Op.CreateRepository" = result });

    try j.expectStack(&.{.ChangesView});
    try expectEqualStrings("/r/notes", j.app.current.get().?);
    try expectEqual(.noRemote, j.state().repo.remoteStatus);
    try expectEqual(null, j.app.forms.get(.CreateRepositoryDialog));
}

test "a repository can't be created where GitDesk already has one" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.create.open", {});
    j.edit(.{ .CreateRepositoryDialog = .{ .name = "demo", .path = "/r" } });
    const form = try j.form(.CreateRepositoryDialog);
    try expectEqualStrings("/r/demo already holds a repository", form.errors.name.?);
    try expect(!try j.can(.@"dialog.submit"));
}

test "removing the last repository leads to the blank slate" {
    const j = try Journey.start(.{ .settings = .{ .prompts = .{ .removingRepositories = false } } });
    defer j.destroy();
    j.send(.@"repository.remove.open", {});
    const request = try j.request(.@"Op.RemoveRepository");
    try expectEqualStrings(demo, request.subject.?.repository.?);
    const remove = request.payload.@"Op.RemoveRepository";
    try expectEqualStrings(demo, remove.repository);
    try expect(!remove.moveToTrash);
    try expectEqual(null, remove.current); // none is left
    try j.finish(.@"Op.RemoveRepository", .{ .@"Op.RemoveRepository" = .{} });
    try j.expectView(.NoRepositoriesView);
    try expectEqual(null, j.app.current.get());
    try expectEqual(null, j.app.status.get());
}

test "removing the current repository shows the next one with its status at once" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.addLocal.open", {});
    j.edit(.{ .AddLocalRepositoryDialog = .{ .path = " /r/other " } });
    j.send(.@"dialog.submit", {});
    const add = (try j.request(.@"Op.AddLocalRepository")).payload.@"Op.AddLocalRepository";
    try expectEqualStrings("/r/other", add.path);
    const added: journey.t.RepositoryResult = .{
        .status = j.status(.{ .repository = "/r/other", .changes = &.{} }),
        .repository = "/r/other",
    };
    try j.finish(.@"Op.AddLocalRepository", .{ .@"Op.AddLocalRepository" = added });
    try expectEqualStrings("/r/other", j.app.current.get().?);

    j.send(.@"repository.remove.open", {});
    try j.expectStack(&.{ .ChangesView, .RemoveRepositoryDialog }); // Settings › Prompts asks first
    j.send(.@"repository.remove.submit", .{ .moveToTrash = true });
    const remove = (try j.request(.@"Op.RemoveRepository")).payload.@"Op.RemoveRepository";
    try expectEqualStrings("/r/other", remove.repository);
    try expect(remove.moveToTrash);
    try expectEqualStrings(demo, remove.current.?); // the executor returns the status of this one

    const next = j.status(.{ .branch = "trunk", .branches = &.{"trunk"}, .published = &.{"trunk"} });
    try j.finish(.@"Op.RemoveRepository", .{ .@"Op.RemoveRepository" = .{ .status = next } });
    try j.expectStack(&.{.ChangesView});
    try expectEqualStrings(demo, j.app.current.get().?);
    try expectEqual(1, j.app.repositoryList().len);
    try expectEqualStrings("trunk", (try j.shown()).view_model.ChangesView.branch.?); // not an empty status
    try expect(j.state().repo.hasChanges);
}

test "removing a repository that is not the current one leaves the current one" {
    const j = try Journey.start(.{ .settings = .{ .prompts = .{ .removingRepositories = false } } });
    defer j.destroy();
    j.send(.@"repositoryList.toggle", {});
    j.send(.@"repository.contextMenu", .{ .repository = "/r/gone" });
    j.send(.@"repository.remove.open", {});
    const remove = (try j.request(.@"Op.RemoveRepository")).payload.@"Op.RemoveRepository";
    try expectEqualStrings("/r/gone", remove.repository);
    try expectEqualStrings(demo, remove.current.?);
    try j.finish(.@"Op.RemoveRepository", .{ .@"Op.RemoveRepository" = .{ .status = j.status(.{ .ahead = 3 }) } });
    try expectEqualStrings(demo, j.app.current.get().?);
    try expectEqual(.ahead, j.state().repo.remoteStatus);
}
