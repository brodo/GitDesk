//! Journeys: starting the app. The state loads, and the first view is the
//! onboarding, the blank slate or the changes of the last repository.

const std = @import("std");
const gitdesk_app = @import("gitdesk_app");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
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

    // Completing it writes the name, then the email, to git's global config, and saves that it is done.
    j.send(.@"dialog.submit", {});
    const request = try j.request(.@"Op.CompleteWelcome");
    try expect(request.subject.?.globalConfig);
    const name = try j.step(.@"Op.CompleteWelcome", .@"Git.SetGlobalConfig");
    try expectEqual(.userName, name.key);
    try expectEqualStrings("Ada", name.value); // what the form holds
    try expectEqual(.@"Op.CompleteWelcome", (try j.shown()).blocking().?.op);
    try expectEqualStrings("Saving your name and email\u{2026}", (try j.busy()).?);
    try j.answer(.@"Op.CompleteWelcome", .{ .@"Git.SetGlobalConfig" = {} });
    const email = try j.step(.@"Op.CompleteWelcome", .@"Git.SetGlobalConfig");
    try expectEqual(.userEmail, email.key);
    try expectEqualStrings("ada@example.com", email.value);
    try j.answer(.@"Op.CompleteWelcome", .{ .@"Git.SetGlobalConfig" = {} });
    try j.answer(.@"Op.CompleteWelcome", .{ .@"State.Welcomed" = {} });
    try j.expectSteps(&.{ .@"Git.SetGlobalConfig", .@"Git.SetGlobalConfig", .@"State.Welcomed" });
    try j.expectView(.NoRepositoriesView);
    try expect(j.state().app.welcomeCompleted);
    try expect(!j.state().app.hasRepositories);
}

test "a name of one letter is a name: the welcome and the settings write it" {
    const j = try Journey.start(.{ .welcome_completed = false, .blank = true });
    defer j.destroy();
    j.edit(.{ .WelcomeConfigureGit = .{ .name = "A" } });
    j.send(.@"dialog.submit", {});
    const name = try j.step(.@"Op.CompleteWelcome", .@"Git.SetGlobalConfig");
    try expectEqual(.userName, name.key);
    try expectEqualStrings("A", name.value);
    try j.finishEmpty(.@"Op.CompleteWelcome");
    try j.openSettings(.{});
    j.edit(.{ .AppSettingsDialog = .{ .name = "B" } });
    j.send(.@"settings.apply", .{ .field = .name });
    const again = try j.step(.@"Op.SaveSettings", .@"Git.SetGlobalConfig");
    try expectEqual(.userName, again.key);
    try expectEqualStrings("B", again.value);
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

    // A submit sent all the same is the form's to refuse: nothing runs, and the form counts it.
    j.send(.@"dialog.submit", {});
    try j.expectView(.WelcomeConfigureGit);
    try expectEqual(1, (try j.shown()).form.?.refused);
    try expectEqual(0, j.unresolved());
    j.edit(.{ .WelcomeConfigureGit = .{ .email = "ada@example.com" } });
    j.send(.@"dialog.submit", {});
    try j.finishEmpty(.@"Op.CompleteWelcome");
    try j.expectView(.NoRepositoriesView);
    try expectEqual(null, (try j.shown()).form); // the blank slate has no form
    try expectEqual(null, j.app.forms.get(.WelcomeConfigureGit)); // a closed form is forgotten
}

test "starting reads git's version, the saved state, the identity, and the status and issues of the last repository" {
    const j = try Journey.begin();
    defer j.destroy();
    try j.load(.{});
    try j.expectSteps(&.{ .@"Git.Version", .@"State.Read", .@"Git.Identity", .@"Git.Status", .@"Git.Issues" });
    try j.expectView(.ChangesView);
    const state = j.state();
    try expect(state.app.hasRepositories and state.repo.hasChanges and state.repo.hasIncludedChanges);
    try expectEqual(.upToDate, state.repo.remoteStatus);
    try expect(state.repo.branchIsDefault and state.repo.branchPublished);
    try expectEqual(.CommitMessageForm, (try j.shown()).form.?.form());
    try expectEqualStrings(demo, j.app.current.get().?);
    try expectEqual(0, j.unresolved());
}

test "a window whose repository is gone says it can't find it, and the repository stays in the list" {
    const j = try Journey.begin();
    defer j.destroy();
    var saved = j.saved(.{});
    saved.repositories = &.{ "/r/gone", demo };
    saved.windows = &.{"/r/gone"};
    try j.gitFound(journey.new_git);
    try j.answer(.@"Op.LoadAppState", .{ .@"State.Read" = saved });
    try j.answer(.@"Op.LoadAppState", .{ .@"Git.Identity" = .{} });
    try expectEqualStrings("/r/gone", (try j.step(.@"Op.OpenWindow", .@"Git.Status")).worktree);
    // The executor finds the folder gone (ADR 0165): the window says it can't find it, as GitHub
    // Desktop does, and saves nothing.
    try j.fail(.@"Op.OpenWindow", .{ .name = .@"Repository.Missing", .cause = "it doesn't exist" });
    try expectEqual(0, j.unresolved());
    try j.expectView(.MissingRepositoryView);
    const missing = try j.modelOf(.MissingRepositoryView);
    try expectEqualStrings("Can't find \u{201c}gone\u{201d}", missing.title);
    try expectEqualStrings("It was last seen at /r/gone.", missing.details);
    try expectEqual(null, (try j.shown()).@"error");
    try expectEqual(null, j.app.current.get());
    try expectEqual(2, j.app.repositoryList().len);
    try expectEqual(null, j.app.shared.identity.get()); // git's config has none

    // Check Again opens the window anew: its folder back, it opens.
    j.send(.@"missing.checkAgain", {});
    try j.answer(.@"Op.OpenWindow", .{ .@"Git.Status" = j.status(.{ .repository = "/r/gone" }) });
    try j.expectView(.ChangesView);
    try expectEqualStrings("/r/gone", j.app.current.get().?);
}

test "Remove forgets the repository a window can't find, which then shows none" {
    const j = try Journey.begin();
    defer j.destroy();
    var saved = j.saved(.{});
    saved.repositories = &.{ "/r/gone", demo };
    saved.windows = &.{"/r/gone"};
    try j.gitFound(journey.new_git);
    try j.answer(.@"Op.LoadAppState", .{ .@"State.Read" = saved });
    try j.answer(.@"Op.LoadAppState", .{ .@"Git.Identity" = .{} });
    try j.fail(.@"Op.OpenWindow", .{ .name = .@"Repository.Missing", .cause = "it doesn't exist" });
    j.send(.@"missing.remove", {});
    const forget = try j.step(.@"Op.RemoveRepository", .@"State.Forget");
    try expectEqualStrings("/r/gone", forget.repository);
    try expect(!(try j.request(.@"Op.RemoveRepository")).request.@"Op.RemoveRepository".moveToTrash);
    try j.answer(.@"Op.RemoveRepository", .{ .@"State.Forget" = {} });
    try j.expectView(.NoRepositoriesView);
    try expectEqual(1, j.app.repositoryList().len);
}

test "the first call acts on git's global config, and waits without a view" {
    const j = try Journey.begin();
    defer j.destroy();
    try expect(j.ev == .waiting);
    const request = try j.request(.@"Op.LoadAppState");
    try expectEqual(null, request.subject.?.repository);
    try expect(request.subject.?.globalConfig);
}

test "a quit while the start loads the app's state saves no windows, and waits for the start" {
    const j = try Journey.begin();
    defer j.destroy();
    try expect(j.ev == .waiting);
    try expect(j.rt.isAvailable(null, .@"app.quit"));
    j.send(.@"app.quit", {});
    // The save is done at once: no state was read, so none is written over the windows saved.
    try expectEqual(.waiting, j.rt.quitPhase());
    try expectEqual(1, j.unresolved());
    try j.gitFound(journey.new_git);
    try expect((try j.request(.@"Op.LoadAppState")).stopping);
    try j.answer(.@"Op.LoadAppState", .{ .@"State.Read" = j.saved(.{}) });
    try j.answer(.@"Op.LoadAppState", .{ .@"Git.Identity" = .{ .identity = .{ .name = "Ada", .email = "" } } });
    // The start stops: it opens no window, and the session ends.
    try expect(j.ev == .finished);
    try j.expectSteps(&.{ .@"Git.Version", .@"State.Read", .@"Git.Identity" });
}

test "a failed start shows the error and can be tried again" {
    const j = try Journey.begin();
    defer j.destroy();
    try j.gitFound(journey.new_git);
    try j.fail(.@"Op.LoadAppState", .{ .name = .@"Git.Failed", .cause = "the settings can't be read" });
    try j.expectView(.StartErrorView);
    const shown = try j.shown();
    try expectEqual(.@"Git.Failed", shown.@"error".?.name);
    try expectEqualStrings("the settings can't be read", shown.@"error".?.cause);
    try expectEqual(0, shown.running.len);

    j.send(.@"start.retry", {});
    try expectEqual(.@"Op.LoadAppState", (try j.shown()).blocking().?.op);
    try expectEqual(1, (try j.shown()).running.len);
    try j.load(.{});
    try j.expectView(.ChangesView);
}

test "a git older than GitDesk runs with ends the start, which says so, and starts once git is updated" {
    const j = try Journey.begin();
    defer j.destroy();
    try j.gitFound(.{ .major = 2, .minor = 37, .patch = 9 });
    // Nothing else is asked of git.
    try j.expectSteps(&.{.@"Git.Version"});
    try expectEqual(0, j.unresolved());
    try j.expectView(.StartErrorView);
    const shown = try j.shown();
    try expectEqual(.@"Git.TooOld", shown.@"error".?.name);
    try expectEqualStrings(
        "The git at /usr/bin/git is version 2.37.9, and GitDesk needs git 2.38.0 or newer. " ++
            "Update git, then try again.",
        shown.@"error".?.cause,
    );
    try expect(!j.state().app.hasRepositories);
    try expect(try j.can(.@"start.retry"));

    // Trying again asks for the version again, and takes the git updated since.
    j.send(.@"start.retry", {});
    try j.load(.{});
    try j.expectSteps(&.{ .@"Git.Version", .@"State.Read", .@"Git.Identity", .@"Git.Status", .@"Git.Issues" });
    try j.expectView(.ChangesView);
    try expectEqualStrings(demo, j.app.current.get().?);
}

test "git 2.38.0, the oldest GitDesk runs with, starts" {
    const oldest: t.Version = .{ .major = 2, .minor = 38, .patch = 0 };
    try expectEqual(oldest, gitdesk_app.oldest_git);
    const j = try Journey.begin();
    defer j.destroy();
    try j.load(.{ .git = oldest });
    try j.expectView(.ChangesView);
    // A newer minor version with a lower patch, and a newer major one, are newer.
    const minor: t.Version = .{ .major = 2, .minor = 39, .patch = 0 };
    const major: t.Version = .{ .major = 3, .minor = 0, .patch = 0 };
    try expectEqual(.gt, minor.order(.{ .major = 2, .minor = 38, .patch = 5 }));
    try expectEqual(.gt, major.order(oldest));
    try expectEqual(.lt, oldest.order(.{ .major = 2, .minor = 38, .patch = 1 }));
}

test "a git that is not there ends the start with Git.Missing, which says what ends it, on the same view" {
    const j = try Journey.begin();
    defer j.destroy();
    try j.fail(.@"Op.LoadAppState", .{ .name = .@"Git.Missing", .cause = "git was not found at /usr/bin/git" });
    try j.expectSteps(&.{.@"Git.Version"});
    try expectEqual(0, j.unresolved());
    try j.expectView(.StartErrorView);
    const shown = try j.shown();
    try expectEqual(.@"Git.Missing", shown.@"error".?.name);
    try expectEqualStrings(
        "Git can't be started: GitDesk finds no git it can run. Install git, then try again. Until git is " ++
            "there, everything that needs it fails this way. git was not found at /usr/bin/git",
        shown.@"error".?.cause,
    );
    j.send(.@"start.retry", {});
    try j.load(.{});
    try j.expectView(.ChangesView);
}

test "a git whose version can't be read fails the start as git that failed, on the same view" {
    const j = try Journey.begin();
    defer j.destroy();
    const unread = "the version of the git at /usr/bin/git can't be read: it says \"hub\"";
    try j.fail(.@"Op.LoadAppState", .{ .name = .@"Git.Failed", .cause = unread });
    try j.expectView(.StartErrorView);
    try expectEqual(.@"Git.Failed", (try j.shown()).@"error".?.name);
    try expectEqualStrings(unread, (try j.shown()).@"error".?.cause);
}

test "a status that fails as a repository locked as its window opens leaves it with none, as one gone" {
    const j = try Journey.begin();
    defer j.destroy();
    var saved = j.saved(.{});
    saved.repositories = &.{ "/r/busy", demo };
    saved.windows = &.{ "/r/busy", demo };
    try j.gitFound(journey.new_git);
    try j.answer(.@"Op.LoadAppState", .{ .@"State.Read" = saved });
    try j.answer(.@"Op.LoadAppState", .{ .@"Git.Identity" = .{} });
    // Each window reads its own repository; the one of the other window opens.
    const of_demo = try j.idOf(.@"Op.OpenWindow");
    try j.answer(.@"Op.OpenWindow", .{ .@"Git.Status" = j.status(.{}) });
    // The call of the window opened first is the one before.
    j.resolve(of_demo - 1, .{ .failure = .{ .name = .@"Repository.Locked", .cause = "index.lock" } });
    // The window that opened reads its issues; the one with none reads none.
    try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = .{} });
    try expectEqual(0, j.unresolved());
    try expectEqual(2, j.windows().len);
    try expectEqual(null, j.core.ofId(j.windows()[0].id).current.get());
    try expectEqualStrings(demo, j.core.ofId(j.windows()[1].id).current.get().?);
    try expectEqual(2, j.app.repositoryList().len);
}

test "the windows a quit saved open once each, those of repositories the list doesn't hold not at all" {
    const j = try Journey.begin();
    defer j.destroy();
    var saved = j.saved(.{});
    saved.repositories = &.{ "/r/busy", demo };
    saved.windows = &.{ "/r/forgotten", demo, "/r/busy", demo };
    try j.gitFound(journey.new_git);
    try j.answer(.@"Op.LoadAppState", .{ .@"State.Read" = saved });
    try j.answer(.@"Op.LoadAppState", .{ .@"Git.Identity" = .{} });
    try expectEqual(2, j.windows().len);
    try expectEqualStrings(demo, j.core.ofId(j.windows()[0].id).opened_for.get().?);
    try expectEqualStrings("/r/busy", j.core.ofId(j.windows()[1].id).opened_for.get().?);
}

test "git missing as a window reads its repository leaves the window with none, and says why" {
    const j = try Journey.begin();
    defer j.destroy();
    try j.gitFound(journey.new_git);
    try j.answer(.@"Op.LoadAppState", .{ .@"State.Read" = j.saved(.{}) });
    try j.answer(.@"Op.LoadAppState", .{ .@"Git.Identity" = .{} });
    try expectEqualStrings(demo, (try j.step(.@"Op.OpenWindow", .@"Git.Status")).worktree);
    try j.fail(.@"Op.OpenWindow", .{ .name = .@"Git.Missing", .cause = "git was not found at /usr/bin/git" });
    try expectEqual(0, j.unresolved());
    try j.expectView(.NoRepositoriesView);
    try expectEqual(.@"Git.Missing", (try j.shown()).@"error".?.name);
}

test "a result that holds what its type can't rule out is refused, and goes the way of a failure" {
    const j = try Journey.begin();
    defer j.destroy();
    j.expects_internal = true;
    var saved = j.saved(.{});
    saved.repositories = &.{""};
    try j.gitFound(journey.new_git);
    try j.answer(.@"Op.LoadAppState", .{ .@"State.Read" = saved });
    try expect(!j.state().app.hasRepositories);
    try j.expectView(.StartErrorView);
    const shown = try j.shown();
    try expectEqual(.@"Result.Invalid", shown.@"error".?.name);
    try expectEqualStrings("an item of repositories must not be empty", shown.@"error".?.cause);
}

test "a refused result of a concurrent call is a notice" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.expects_internal = true;
    j.send(.@"app.activated", {});
    try j.answer(.@"Op.RefreshStatus", .{ .@"Git.Status" = j.status(.{ .branch = "" }) });
    try j.expectView(.ChangesView);
    try expectEqualStrings("main", j.app.st().branch); // the status is not taken
    const failure = j.app.notice.get().?;
    try expectEqual(.@"Op.RefreshStatus", failure.op);
    try expectEqual(.@"Result.Invalid", failure.err.name);
    try expectEqualStrings("branch must not be empty", failure.err.cause);
    const notice = (try j.shown()).top().view_model.ChangesView.notice.?;
    try expectEqualStrings("Couldn't read the changes: branch must not be empty", notice.text);
}

test "a status snapshot older than the one held is ignored" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const old = j.status(.{ .branch = "old" });
    const new = j.status(.{ .branch = "new" });
    j.notify(.{ .status = new });
    j.notify(.{ .status = old }); // a watcher that reported late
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

test "the settings come with the saved state, and a first start has the defaults" {
    const j = try Journey.start(.{ .settings = .{
        .prompts = .{ .forcePushing = false },
        .branchSwitchBehavior = .stash,
    } });
    defer j.destroy();
    const settings = j.state().settings;
    try expect(!settings.prompts.forcePushing and settings.prompts.undoCommit);
    try expectEqual(.stash, settings.branchSwitchBehavior);

    const first = try Journey.start(.{ .blank = true });
    defer first.destroy();
    // every prompt shown, a switch asks, no template
    try std.testing.expectEqualDeep(t.StateSettings{}, first.state().settings);
    try expect(first.state().settings.prompts.removingRepositories);
}

test "creating the first repository opens its changes" {
    const j = try Journey.start(.{ .blank = true });
    defer j.destroy();
    const id = j.window.?;
    try j.expectView(.NoRepositoriesView);
    j.send(.@"repository.create.open", {});
    try j.expectStack(&.{ .NoRepositoriesView, .CreateRepositoryDialog });
    try expect(!try j.can(.@"dialog.submit")); // it has no name yet

    j.edit(.{ .CreateRepositoryDialog = .{ .name = "notes", .path = "/r", .readme = true } });
    const form = try j.form(.CreateRepositoryDialog);
    try expectEqualStrings("The repository will be created at /r/notes", form.hints.path.?);
    j.send(.@"dialog.submit", {});
    const request = try j.request(.@"Op.CreateRepository");
    try expectEqualStrings("/r/notes", request.subject.?.repository.?); // the call acts on the new one
    try expectEqualStrings("/r/notes", request.request.@"Op.CreateRepository".path);
    try expectEqualStrings("/r/notes", (try j.step(.@"Op.CreateRepository", .@"Git.Init")).path);
    try j.answer(.@"Op.CreateRepository", .{ .@"Git.Init" = .{ .path = "/r/notes" } });
    // A README, which the app core writes, and its first commit.
    const readme = try j.step(.@"Op.CreateRepository", .@"File.Write");
    try expectEqualStrings("README.md", readme.path);
    try expectEqualStrings("# notes\n", readme.text);
    try j.answer(.@"Op.CreateRepository", .{ .@"File.Write" = {} });
    try j.answer(.@"Op.CreateRepository", .{ .@"Git.Add" = {} });
    try expectEqualStrings("Initial commit", (try j.step(.@"Op.CreateRepository", .@"Git.Commit")).summary);
    try j.answer(.@"Op.CreateRepository", .{ .@"Git.Commit" = {} });
    // Its status is read, and the saved state names it once that worked (ADR 0138).
    try expectEqualStrings("/r/notes", (try j.step(.@"Op.CreateRepository", .@"Git.Status")).worktree);
    const created = j.status(.{ .repository = "/r/notes", .remote = false, .changes = &.{}, .published = &.{} });
    try j.answer(.@"Op.CreateRepository", .{ .@"Git.Status" = created });
    try expectEqualStrings("/r/notes", (try j.step(.@"Op.CreateRepository", .@"State.Open")).repository);
    try j.answer(.@"Op.CreateRepository", .{ .@"State.Open" = {} });
    // The window opens it with that status, and reads its issues after it.
    try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = .{} });
    try j.expectSteps(&.{
        .@"Git.Init", .@"File.Write", .@"Git.Add", .@"Git.Commit", .@"Git.Status", .@"State.Open", .@"Git.Issues",
    });

    try j.expectStack(&.{.ChangesView});
    try expectEqualStrings("/r/notes", j.app.current.get().?);
    try expectEqual(.noRemote, j.state().repo.remoteStatus);
    // It opened in the window of none it was made in, which keeps its id and takes it for its own,
    // with the status read: nothing more is read than its issues
    // (docs/adr/0239-a-window-takes-the-params-a-call-found.md).
    try expectEqual(0, j.unresolved());
    try expectEqual(1, j.windows().len);
    try expectEqual(id, j.window.?);
    try expectEqualStrings("/r/notes", j.windows()[0].params.Repository.repository.?);
    try expectEqual(null, j.app.forms.get(.CreateRepositoryDialog));
}

test "a description of one letter goes into the README" {
    const j = try Journey.start(.{ .blank = true });
    defer j.destroy();
    j.send(.@"repository.create.open", {});
    j.edit(.{ .CreateRepositoryDialog = .{ .name = "notes", .path = "/r", .readme = true, .description = "A" } });
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.CreateRepository", .{ .@"Git.Init" = .{ .path = "/r/notes" } });
    try expectEqualStrings("# notes\n\nA\n", (try j.step(.@"Op.CreateRepository", .@"File.Write")).text);
}

test "a new repository starts with the .gitignore and the license picked, in its first commit" {
    const j = try Journey.start(.{ .blank = true });
    defer j.destroy();
    j.send(.@"repository.create.open", {});
    j.edit(.{ .CreateRepositoryDialog = .{ .name = "notes", .path = "/r", .gitIgnore = .zig, .license = .mit } });
    // A license names its year, which the form holds: it opens with this year
    // (test/journey_dialogs.zig), and a year cleared is asked for.
    j.edit(.{ .CreateRepositoryDialog = .{ .year = "" } });
    var form = try j.form(.CreateRepositoryDialog);
    try expectEqualStrings("Enter the year the license names", form.errors.license.?);
    try expect(!try j.can(.@"dialog.submit"));
    j.edit(.{ .CreateRepositoryDialog = .{ .year = "26" } });
    form = try j.form(.CreateRepositoryDialog);
    try expectEqualStrings("Not a year", form.errors.year.?);
    j.edit(.{ .CreateRepositoryDialog = .{ .year = " 2026 " } });
    try expectEqualStrings("MIT License", t.License.text(.mit));
    try expectEqualStrings("Git Ignore", journey.M.labelOf(.CreateRepositoryDialog, .gitIgnore).?);
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.CreateRepository", .{ .@"Git.Init" = .{ .path = "/r/notes" } });
    const ignored = try j.step(.@"Op.CreateRepository", .@"File.Write");
    try expectEqualStrings(".gitignore", ignored.path);
    try expectEqualStrings("# Zig\n.zig-cache/\nzig-out/\n", ignored.text);
    try j.answer(.@"Op.CreateRepository", .{ .@"File.Write" = {} });
    const license = try j.step(.@"Op.CreateRepository", .@"File.Write");
    try expectEqualStrings("LICENSE", license.path);
    // The author of git's identity holds the copyright.
    try expect(std.mem.startsWith(u8, license.text, "MIT License\n\nCopyright (c) 2026 Ada\n"));
    try j.answer(.@"Op.CreateRepository", .{ .@"File.Write" = {} });
    const added = (try j.step(.@"Op.CreateRepository", .@"Git.Add")).paths;
    try expectEqual(2, added.len);
    try expectEqualStrings("LICENSE", added[1]);
    try j.answer(.@"Op.CreateRepository", .{ .@"Git.Add" = {} });
    try expectEqualStrings("Initial commit", (try j.step(.@"Op.CreateRepository", .@"Git.Commit")).summary);
}

test "a license without a line of copyright asks for no year, and is written as its official text" {
    const j = try Journey.start(.{ .blank = true });
    defer j.destroy();
    j.send(.@"repository.create.open", {});
    // Six licenses, each offered by its name.
    const offered = [_][]const u8{
        "None",                       "MIT License",        "ISC License",
        "BSD 2-Clause License",       "Apache License 2.0", "GNU General Public License v3.0",
        "Mozilla Public License 2.0",
    };
    for (std.enums.values(t.License), offered) |which, name| try expectEqualStrings(name, which.text());
    // The model says whether the license picked names a year, which the year's field asks for, and
    // the form keeps the year while it names none
    // (docs/adr/index.md#0193).
    try expectEqual(false, (try j.shown()).top().view_model.CreateRepositoryDialog.licenseNamesYear);
    j.edit(.{ .CreateRepositoryDialog = .{ .license = .mit, .year = "2026" } });
    try expectEqual(true, (try j.shown()).top().view_model.CreateRepositoryDialog.licenseNamesYear);
    for ([_]t.License{ .apache2, .gpl3, .mpl2 }) |which| {
        j.edit(.{ .CreateRepositoryDialog = .{ .name = "notes", .path = "/r", .license = which } });
        const form = try j.form(.CreateRepositoryDialog);
        try expectEqual(null, form.errors.license);
        try expect(try j.can(.@"dialog.submit"));
        try expectEqual(false, (try j.shown()).top().view_model.CreateRepositoryDialog.licenseNamesYear);
        try expectEqualStrings("2026", form.fields.year.?);
    }
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.CreateRepository", .{ .@"Git.Init" = .{ .path = "/r/notes" } });
    const license = try j.step(.@"Op.CreateRepository", .@"File.Write");
    try expectEqualStrings("LICENSE", license.path);
    try expect(std.mem.startsWith(u8, license.text, "Mozilla Public License Version 2.0\n"));
    try expect(std.mem.find(u8, license.text, "Ada") == null); // it names no one
}

test "New Repository in the dialog that adds one takes that dialog's place" {
    const j = try Journey.start(.{ .given = .{ .can = .full, .home = "/Users/ada", .started = journey.started } });
    defer j.destroy();
    j.send(.@"repository.addLocal.open", {});
    try j.expectStack(&.{ .ChangesView, .AddLocalRepositoryDialog });
    j.send(.@"repository.create.open", {});
    try j.expectStack(&.{ .ChangesView, .CreateRepositoryDialog });
    // Cancel leaves no dialog of the two behind.
    j.send(.@"dialog.cancel", {});
    try j.expectStack(&.{.ChangesView});
    // Without a path, the dialog that creates one starts as File › New Repository… starts it.
    j.send(.@"repository.addLocal.open", {});
    j.send(.@"repository.create.open", {});
    const form = try j.form(.CreateRepositoryDialog);
    try expectEqualStrings("", form.fields.name.?);
    try expectEqualStrings("/Users/ada/Documents/GitDesk", form.fields.path.?);
}

test "New Repository in the dialog that adds one is given the path, as name and folder" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.addLocal.open", {});
    j.edit(.{ .AddLocalRepositoryDialog = .{ .path = " /Users/ada/notes/ " } });
    j.send(.@"repository.create.open", {});
    try j.expectStack(&.{ .ChangesView, .CreateRepositoryDialog });
    const form = try j.form(.CreateRepositoryDialog);
    try expectEqualStrings("notes", form.fields.name.?);
    try expectEqualStrings("/Users/ada", form.fields.path.?);
    try expectEqualStrings("The repository will be created at /Users/ada/notes", form.hints.path.?);
    try expect(try j.can(.@"dialog.submit"));
    // Given once: the dialog opened again by the menu starts empty.
    j.send(.@"dialog.cancel", {});
    j.send(.@"repository.create.open", {});
    try expectEqualStrings("", (try j.form(.CreateRepositoryDialog)).fields.name.?);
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

test "the dialog that creates a repository offers to open the one GitDesk knows in its folder" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.create.open", {});
    // Offered while the folder holds the repository, and not before or after.
    try expect(!try j.can(.@"repository.openKnown"));
    j.edit(.{ .CreateRepositoryDialog = .{ .name = "dem", .path = "/r" } });
    try expect(!try j.can(.@"repository.openKnown"));
    j.edit(.{ .CreateRepositoryDialog = .{ .name = " demo ", .path = "/r/" } });
    try expect(try j.can(.@"repository.openKnown"));
    try expect(!try j.can(.@"dialog.submit"));
    // It opens the folder named, as Add opens a repository GitDesk knows: here, in this window.
    j.send(.@"repository.openKnown", {});
    try expectEqualStrings(demo, (try j.step(.@"Op.AddLocalRepository", .@"Git.TopLevel")).path);
    try j.answer(.@"Op.AddLocalRepository", .{ .@"Git.TopLevel" = .{ .path = demo } });
    try j.answer(.@"Op.AddLocalRepository", .{ .@"Git.Status" = j.status(.{}) });
    // The window opens it again, as one picked from the list, with its status read.
    try j.answer(.@"Op.OpenWindow", .{ .@"Git.Status" = j.status(.{}) });
    try j.expectStack(&.{.ChangesView});
    try expectEqualStrings(demo, j.app.current.get().?);
    try expectEqual(null, j.app.forms.get(.CreateRepositoryDialog));
}

test "Add, for a repository GitDesk knows, says that it opens it" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.addLocal.open", {});
    try expectEqualStrings("Add Repository", (try j.shown()).top().view_model.AddLocalRepositoryDialog.primary);
    j.edit(.{ .AddLocalRepositoryDialog = .{ .path = " /r/demo/ " } });
    try expectEqualStrings("Open Repository", (try j.shown()).top().view_model.AddLocalRepositoryDialog.primary);
    try expectEqualStrings("GitDesk has this repository already", (try j.form(.AddLocalRepositoryDialog)).hints.path.?);
    j.edit(.{ .AddLocalRepositoryDialog = .{ .path = "/r/other" } });
    try expectEqualStrings("Add Repository", (try j.shown()).top().view_model.AddLocalRepositoryDialog.primary);
    try expectEqual(null, (try j.form(.AddLocalRepositoryDialog)).hints.path);
}

test "removing the last repository leads to the blank slate" {
    const j = try Journey.start(.{ .settings = .{ .prompts = .{ .removingRepositories = false } } });
    defer j.destroy();
    j.send(.@"repository.remove.open", {});
    const request = try j.request(.@"Op.RemoveRepository");
    try expectEqualStrings(demo, request.subject.?.repository.?);
    const forget = try j.step(.@"Op.RemoveRepository", .@"State.Forget");
    try expectEqualStrings(demo, forget.repository);
    try j.answer(.@"Op.RemoveRepository", .{ .@"State.Forget" = {} });
    try j.expectSteps(&.{.@"State.Forget"}); // no status: no repository is current
    try j.expectView(.NoRepositoriesView);
    try expectEqual(null, j.app.current.get());
    try expectEqual(null, j.app.status.get());
}

test "removing the repository of a window leaves it with none, and the other window as it is" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const first = j.window.?;
    // A new window, of none, where the repository is added.
    j.send(.@"window.new", {});
    const second = j.window.?;
    try expect(second != first);
    j.send(.@"repository.addLocal.open", {});
    j.edit(.{ .AddLocalRepositoryDialog = .{ .path = " /r/other/src " } });
    j.send(.@"dialog.submit", {});
    // git says where the top of the working tree around the folder is.
    try expectEqualStrings("/r/other/src", (try j.step(.@"Op.AddLocalRepository", .@"Git.TopLevel")).path);
    try j.answer(.@"Op.AddLocalRepository", .{ .@"Git.TopLevel" = .{ .path = "/r/other" } });
    try expectEqualStrings("/r/other", (try j.step(.@"Op.AddLocalRepository", .@"Git.Status")).worktree);
    const other = j.status(.{ .repository = "/r/other", .changes = &.{} });
    try j.answer(.@"Op.AddLocalRepository", .{ .@"Git.Status" = other });
    try expectEqualStrings("/r/other", (try j.step(.@"Op.AddLocalRepository", .@"State.Open")).repository);
    try j.answer(.@"Op.AddLocalRepository", .{ .@"State.Open" = {} });
    // It opens in the window it was added in, with the status read, and its issues are read
    // (docs/adr/0239-a-window-takes-the-params-a-call-found.md).
    try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = .{} });
    try expectEqual(2, j.windows().len);
    try expectEqual(second, j.window.?);
    try expectEqualStrings("/r/other", j.app.current.get().?);
    try j.expectStack(&.{.ChangesView});
    try expectEqualStrings(demo, j.core.ofId(first).current.get().?);

    j.asked.clearRetainingCapacity();
    j.send(.@"repository.remove.open", {});
    try j.expectStack(&.{ .ChangesView, .RemoveRepositoryDialog }); // Settings › Prompts asks first
    // The shell moves the folder to the trash first; a folder it can't move keeps the repository
    // (docs/adr/index.md#0122).
    j.send(.@"repository.remove.submit", .{ .moveToTrash = true });
    try expectEqualStrings("/r/other", (try j.step(.@"Op.RemoveRepository", .@"Folder.Trash")).path);
    try j.fail(.@"Op.RemoveRepository", .{ .name = .@"Shell.Refused", .cause = "The folder is in use." });
    const refused = (try j.shown()).@"error".?;
    const why = "Couldn't remove the folder /r/other: the system didn't do it. The folder is in use.";
    try expectEqualStrings(why, refused.cause);
    try j.expectSteps(&.{.@"Folder.Trash"}); // nothing is forgotten, and no status is read
    try expectEqual(2, j.app.repositoryList().len);
    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{ .ChangesView, .RemoveRepositoryDialog });
    j.send(.@"repository.remove.submit", .{ .moveToTrash = true });
    try j.answer(.@"Op.RemoveRepository", .{ .@"Folder.Trash" = {} });
    // The saved state forgets it, and no status is read: the window shows none.
    const forget = try j.step(.@"Op.RemoveRepository", .@"State.Forget");
    try expectEqualStrings("/r/other", forget.repository);
    try expectEqualStrings("/r/other", j.app.current.get().?); // until the saved state forgot it
    try j.answer(.@"Op.RemoveRepository", .{ .@"State.Forget" = {} });
    try j.expectStack(&.{.NoRepositoriesView});
    try expectEqual(null, j.app.current.get());
    try expectEqual(1, j.app.repositoryList().len);
    try expectEqualStrings(demo, j.core.ofId(first).current.get().?);
    try expectEqual(0, j.unresolved());
}

test "a removal of the repository of a window saves its window with none" {
    const j = try Journey.begin();
    defer j.destroy();
    var saved = j.saved(.{});
    saved.repositories = &.{ demo, "/r/gone" };
    try j.gitFound(journey.new_git);
    try j.answer(.@"Op.LoadAppState", .{ .@"State.Read" = saved });
    try j.answer(.@"Op.LoadAppState", .{ .@"Git.Identity" = .{} });
    try j.answer(.@"Op.OpenWindow", .{ .@"Git.Status" = j.status(.{}) });
    try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = .{} });

    j.asked.clearRetainingCapacity();
    j.send(.@"repository.remove.open", {});
    // A choice that doesn't say to move the folder to the trash leaves it where it is.
    j.send(.@"repository.remove.submit", .{});
    try expect(!(try j.request(.@"Op.RemoveRepository")).request.@"Op.RemoveRepository".moveToTrash);
    const none = try j.step(.@"Op.RemoveRepository", .@"State.Forget");
    try expectEqualStrings(demo, none.repository);
    try j.answer(.@"Op.RemoveRepository", .{ .@"State.Forget" = {} });
    try j.expectSteps(&.{.@"State.Forget"});
    try expectEqual(0, j.unresolved());
    try expectEqual(null, j.app.current.get());
    try expectEqual(1, j.app.repositoryList().len);
    // The blank slate shows while none is open, and offers the list of the one kept
    // (docs/adr/index.md#0191).
    try j.expectStack(&.{.NoRepositoriesView});
    try expect(!j.state().app.repositoryOpen and j.state().app.hasRepositories);
    try expect(try j.can(.@"repositoryList.open"));
    try expect(!try j.can(.@"repositoryList.toggle")); // the blank slate is no global view
}

/// The global actions that act on the repository open.
const of_the_repository_open = [_]journey.M.Action{
    .@"app.activated",            .@"repository.settings.open",  .@"repository.alias.edit",
    .@"repository.alias.remove",  .@"area.select",               .@"branch.compare",
    .@"remoteMenu.toggle",        .@"remote.primary",            .@"remote.fetch",
    .@"remote.pull",              .@"remote.push",               .@"remote.forcePush",
    .@"branch.new.open",          .@"branch.rename.open",        .@"branch.delete.open",
    .@"branch.merge.open",        .@"branch.squashMerge.open",   .@"branch.rebase.open",
    .@"branch.updateFromDefault", .@"changes.discardAll",        .@"changes.stashAll",
    .@"worktree.new.open",        .@"conflicts.view",            .@"repository.openInEditor",
    .@"repository.showInFinder",  .@"repository.openInTerminal", .@"repository.openWith",
    .@"repository.copyName",      .@"repository.copyPath",       .@"branch.copyName",
    .@"diff.copy",                .@"repository.remove.open",    .@"changes.stashChecked",
};

/// The global actions offered whether a repository is open or not: the app's own, the list and the
/// help.
const of_the_app = [_]journey.M.Action{
    .@"app.settings.open",          .@"app.about.open",        .@"app.quit",
    .@"repository.create.open",     .@"repository.clone.open", .@"repository.addLocal.open",
    .@"repositoryList.toggle",      .@"repositoryList.open",   .@"help.open",
    .@"app.keyboardShortcuts.open",
};

test "a start whose saved window doesn't open shows the blank slate" {
    const j = try Journey.begin();
    defer j.destroy();
    var saved = j.saved(.{});
    saved.repositories = &.{ "/r/gone", "/r/lost" };
    saved.windows = &.{"/r/gone"};
    try j.gitFound(journey.new_git);
    try j.answer(.@"Op.LoadAppState", .{ .@"State.Read" = saved });
    try j.answer(.@"Op.LoadAppState", .{ .@"Git.Identity" = .{} });
    try expectEqualStrings("/r/gone", (try j.step(.@"Op.OpenWindow", .@"Git.Status")).worktree);
    try j.fail(.@"Op.OpenWindow", .{ .name = .@"Repository.Missing", .cause = "it doesn't exist" });
    try expectEqual(0, j.unresolved());
    try j.expectStack(&.{.MissingRepositoryView});
    // Both stay in the saved state, and in the list the window offers: one whose folder is back
    // opens at the next start.
    try expectEqual(2, j.app.repositoryList().len);
    try expect(try j.can(.@"repositoryList.open"));
}

/// The repository at `path` is picked from the list open, and its status fails as one whose folder
/// is gone: the dialog that asks whether to remove it is on top
/// (docs/adr/index.md#0223).
fn pickGone(j: *Journey, path: []const u8) !void {
    j.send(.@"repository.select", .{ .repository = path });
    try expectEqualStrings(path, (try j.step(.@"Op.SwitchRepository", .@"Git.Status")).worktree);
    try j.fail(.@"Op.SwitchRepository", .{ .name = .@"Repository.Missing", .cause = "it doesn't exist" });
    try j.expectView(.RemoveMissingRepositoryDialog);
    // The route is quiet: the dialog says what failed, and the event carries no error (ADR 0208).
    try expectEqual(null, (try j.shown()).@"error");
    const asked = (try j.modelOf(.RemoveMissingRepositoryDialog)).confirmation;
    try expectEqualStrings("Repository Not Found", asked.title);
    const message = try std.fmt.allocPrint(j.arena.allocator(), "{s} can't be opened: its folder {s} is not " ++
        "there any more, or holds no repository. Do you want to remove it from GitDesk?", .{
        std.fs.path.basename(path), path,
    });
    try expectEqualStrings(message, asked.message);
    try expectEqualStrings("Remove", asked.primary);
    try expect(try j.can(.@"dialog.submit") and try j.can(.@"dialog.cancel"));
}

test "the blank slate opens the list, where a repository whose folder is gone asks to be removed" {
    const j = try Journey.begin();
    defer j.destroy();
    var saved = j.saved(.{});
    saved.repositories = &.{"/r/gone"};
    saved.windows = &.{};
    try j.gitFound(journey.new_git);
    try j.answer(.@"Op.LoadAppState", .{ .@"State.Read" = saved });
    try j.answer(.@"Op.LoadAppState", .{ .@"Git.Identity" = .{} });
    try j.expectStack(&.{.NoRepositoriesView});

    j.send(.@"repositoryList.open", {});
    try j.expectStack(&.{ .NoRepositoriesView, .RepositoryListFoldout });
    const list = try j.modelOf(.RepositoryListFoldout);
    try expectEqual(null, list.current);
    try expectEqualStrings("/r/gone", list.sections[0].repositories[0].path);
    // The list is global: over the blank slate, it offers the menu bar's actions but those that act
    // on the repository open.
    for (of_the_repository_open) |action| if (try j.can(action)) {
        std.debug.print("offered over the blank slate: {t}\n", .{action});
        return error.TestUnexpectedResult;
    };
    for (of_the_app) |action| if (!try j.can(action)) {
        std.debug.print("not offered over the blank slate: {t}\n", .{action});
        return error.TestUnexpectedResult;
    };

    // Picked, it fails to open, and asks; Remove forgets it, with nothing to move to the trash.
    try pickGone(j, "/r/gone");
    try expect(!try j.can(.@"repository.copyPath") and !try j.can(.@"area.select"));
    j.send(.@"dialog.submit", {});
    const removing = (try j.request(.@"Op.RemoveRepository")).request.@"Op.RemoveRepository";
    try expect(!removing.moveToTrash);
    const forget = try j.step(.@"Op.RemoveRepository", .@"State.Forget");
    try expectEqualStrings("/r/gone", forget.repository);
    try j.answer(.@"Op.RemoveRepository", .{ .@"State.Forget" = {} });
    try expectEqual(0, j.unresolved());
    try j.expectStack(&.{.NoRepositoriesView});
    try expectEqual(0, j.app.repositoryList().len);
    try expect(!try j.can(.@"repositoryList.open"));
}

test "a repository whose folder is gone is kept by Cancel, and the one open stays" {
    const j = try Journey.begin();
    defer j.destroy();
    var saved = j.saved(.{});
    saved.repositories = &.{ demo, "/r/gone" };
    try j.gitFound(journey.new_git);
    try j.answer(.@"Op.LoadAppState", .{ .@"State.Read" = saved });
    try j.answer(.@"Op.LoadAppState", .{ .@"Git.Identity" = .{} });
    try j.answer(.@"Op.OpenWindow", .{ .@"Git.Status" = j.status(.{ .ahead = 2 }) });
    try j.answer(.@"Op.ReadIssues", .{ .@"Git.Issues" = .{} });
    try j.expectStack(&.{.ChangesView});
    j.send(.@"repositoryList.toggle", {});
    try pickGone(j, "/r/gone");
    j.send(.@"dialog.cancel", {});
    try expectEqual(0, j.unresolved());
    try j.expectStack(&.{.ChangesView});
    try expectEqualStrings(demo, j.app.current.get().?);
    try expectEqual(.ahead, j.state().repo.remoteStatus);
    try expectEqual(2, j.app.repositoryList().len);
    try expect(listed(j.app.repositoryList(), "/r/gone"));
}

test "with a repository open, the global actions that act on it are offered" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try expect(j.state().app.repositoryOpen);
    j.send(.@"repositoryList.toggle", {});
    for ([_]journey.M.Action{
        .@"app.activated",           .@"repository.settings.open", .@"repository.alias.edit", .@"area.select",
        .@"remote.primary",          .@"branch.new.open",          .@"changes.discardAll",    .@"repository.copyName",
        .@"repository.openInEditor",
    }) |action| if (!try j.can(action)) {
        std.debug.print("not offered with a repository open: {t}\n", .{action});
        return error.TestUnexpectedResult;
    };
}

test "removing a repository whose folder is gone leaves the current one" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repositoryList.toggle", {});
    try pickGone(j, "/r/gone");
    j.send(.@"dialog.submit", {});
    const forget = try j.step(.@"Op.RemoveRepository", .@"State.Forget");
    try expectEqualStrings("/r/gone", forget.repository);
    try j.finishWith(.@"Op.RemoveRepository", j.status(.{ .ahead = 3 }));
    try expectEqualStrings(demo, j.app.current.get().?);
    try expectEqual(.ahead, j.state().repo.remoteStatus);
}

test "a report of the forgetting of a repository that comes once the removal went on is refused as stale" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repositoryList.toggle", {});
    try pickGone(j, "/r/gone");
    j.send(.@"dialog.submit", {});
    const id = try j.idOf(.@"Op.RemoveRepository");
    _ = try j.step(.@"Op.RemoveRepository", .@"State.Forget");
    const forgetting = j.stepOf(id);
    try j.answer(.@"Op.RemoveRepository", .{ .@"State.Forget" = {} });
    // The removal reads the status of the current repository after it; a second report of the
    // forgetting comes late, as an executor's may, and changes nothing.
    _ = try j.step(.@"Op.RemoveRepository", .@"Git.Status");
    j.resolveAt(id, forgetting, .{ .result = .{ .@"State.Forget" = {} } });
    try j.expectRejected(.stale);
    j.resolveAt(id, forgetting, .{ .failure = .{ .name = .@"Git.Failed", .cause = "late" } });
    try j.expectRejected(.stale);
    try j.answer(.@"Op.RemoveRepository", .{ .@"Git.Status" = j.status(.{ .ahead = 3 }) });
    try expectEqual(null, (try j.shown()).@"error");
    try expectEqual(0, j.unresolved());
    try expectEqualStrings(demo, j.app.current.get().?);
    try expect(!listed(j.app.repositoryList(), "/r/gone"));
    try expectEqual(.ahead, j.state().repo.remoteStatus);
}

/// Whether `list` holds `path`.
fn listed(list: []const []const u8, path: []const u8) bool {
    for (list) |item| if (std.mem.eql(u8, item, path)) return true;
    return false;
}
