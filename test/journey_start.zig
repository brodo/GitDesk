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
    try j.expectView(.WelcomeFlow);

    j.send(.@"welcome.skip", .none);
    try j.expectView(.WelcomeConfigureGit);
    const form = (try j.shown()).view_model.WelcomeConfigureGit.form.?;
    try expectEqualStrings("Ada", form.values.name.?); // git's config fills the step
    try expectEqualStrings("ada@example.com", form.values.email.?);
    try expect(form.valid);

    j.send(.@"dialog.submit", .none);
    _ = try j.request(.@"Op.CompleteWelcome");
    try expectEqual(.@"Op.CompleteWelcome", (try j.shown()).busy.?);
    try j.finishEmpty(.@"Op.CompleteWelcome");
    try j.expectView(.NoRepositoriesView);
    try expect(j.state().app.welcomeCompleted);
    try expect(!j.state().app.hasRepositories);
}

test "a form that is not valid can't be submitted, and says why" {
    const j = try Journey.start(.{ .welcome_completed = false, .blank = true });
    defer j.destroy();
    j.send(.@"welcome.skip", .none);
    j.edit(.{ .WelcomeConfigureGit = .{ .email = "ada" } });
    const form = (try j.shown()).view_model.WelcomeConfigureGit.form.?;
    try expectEqualStrings("Not an email address", form.errors.email.?);
    try expectEqualStrings("Ada", form.values.name.?); // an edit sends only what changed
    try expect(!try j.can(.@"dialog.submit"));
    const published = j.state().forms.WelcomeConfigureGit.?;
    try expect(!published.valid);
    try expectEqualStrings("email", published.errors[0].field);

    j.send(.@"dialog.submit", .none);
    try j.expectRejected(.form_not_valid);
    j.send(.@"dialog.cancel", .none);
    try j.expectView(.WelcomeFlow);
    try expectEqual(null, j.state().forms.WelcomeConfigureGit); // a closed form is not published
}

test "the last repository opens in its changes" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try j.expectView(.ChangesView);
    const state = j.state();
    try expect(state.app.hasRepositories and state.repo.hasChanges and state.repo.hasIncludedChanges);
    try expectEqual(.upToDate, state.repo.remoteStatus);
    try expect(state.repo.branchIsDefault and state.repo.branchPublished);
    try expect(state.forms.CommitMessageForm != null);
    try expectEqualStrings(demo, j.app.current.get().?);
    try expectEqual(0, j.unresolved());
}

test "the first request names no repository, and waits without a view" {
    const j = try Journey.begin();
    defer j.destroy();
    try expect(j.ev == .waiting);
    const request = try j.request(.@"Op.LoadAppState");
    try expectEqual(null, request.subject.@"Op.LoadAppState".repository);
    j.send(.@"app.quit", .none);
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

    j.send(.@"start.retry", .none);
    try expectEqual(.@"Op.LoadAppState", (try j.shown()).busy.?);
    try expectEqual(1, (try j.shown()).view_model.StartErrorView.activity.?.len);
    try j.finish(.@"Op.LoadAppState", .{ .@"Op.LoadAppState" = j.appState(.{}) });
    try j.expectView(.ChangesView);
}

test "a result that holds what its type can't rule out is not applied" {
    const j = try Journey.begin();
    defer j.destroy();
    var loaded = j.appState(.{});
    loaded.repositories = &.{""};
    try j.finish(.@"Op.LoadAppState", .{ .@"Op.LoadAppState" = loaded });
    try expect(!j.state().app.hasRepositories);
    const notice = (try j.shown()).view_model.WelcomeFlow.notice.?;
    try expectEqualStrings("Op.LoadAppState", notice.op);
    try expectEqualStrings("Result.Invalid", notice.@"error");
    try expectEqualStrings("an item of repositories must not be empty", notice.cause);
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
    j.send(.@"repository.create.open", .none);
    try j.expectStack(&.{ .NoRepositoriesView, .CreateRepositoryDialog });
    try expect(!try j.can(.@"dialog.submit")); // it has no name yet

    j.edit(.{ .CreateRepositoryDialog = .{ .name = "notes", .path = "/r" } });
    const form = (try j.shown()).view_model.CreateRepositoryDialog.form.?;
    try expectEqualStrings("The repository will be created at /r/notes", form.hints.path.?);
    j.send(.@"dialog.submit", .none);
    try expectEqual(null, (try j.request(.@"Op.CreateRepository")).subject.@"Op.CreateRepository".repository);
    const created = j.status(.{ .repository = "/r/notes", .remote = false, .changes = &.{}, .published = &.{} });
    const result: journey.t.RepositoryResult = .{ .status = created, .repository = "/r/notes" };
    try j.finish(.@"Op.CreateRepository", .{ .@"Op.CreateRepository" = result });

    try j.expectStack(&.{.ChangesView});
    try expectEqualStrings("/r/notes", j.app.current.get().?);
    try expectEqual(.unpublishedRepository, j.state().repo.remoteStatus);
    try expectEqual(null, j.state().forms.CreateRepositoryDialog);
}

test "a repository can't be created where GitDesk already has one" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.create.open", .none);
    j.edit(.{ .CreateRepositoryDialog = .{ .name = "demo", .path = "/r" } });
    const form = (try j.shown()).view_model.CreateRepositoryDialog.form.?;
    try expectEqualStrings("/r/demo already holds a repository", form.errors.name.?);
    try expect(!try j.can(.@"dialog.submit"));
}

test "removing the last repository leads to the blank slate" {
    const j = try Journey.start(.{ .settings = .{ .prompts = .{ .removingRepositories = false } } });
    defer j.destroy();
    j.send(.@"repository.remove.open", .none);
    try expectEqualStrings(demo, (try j.request(.@"Op.RemoveRepository")).subject.@"Op.RemoveRepository".repository.?);
    try j.finishEmpty(.@"Op.RemoveRepository");
    try j.expectView(.NoRepositoriesView);
    try expectEqual(null, j.app.current.get());
    try expectEqual(null, j.app.status.get());
}
