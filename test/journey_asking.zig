//! Journeys: git's questions (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md). A command
//! that talks to a remote ends its effect with what git or ssh asked, while git waits; the call
//! asks the person in a dialog over its window, and hands the answer on with `Git.Answer`, or gives
//! git up with `Git.GiveUp` after a cancel, and ends as a cancel does. A call that can't ask, a
//! task's or one that stops, gives git up at once, and git gets no helper for it.

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const M = journey.M;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const credentials: t.GitPrompt = .{ .credentials = .{ .host = "example.com" } };
const passphrase: t.GitPrompt = .{ .passphrase = .{ .key = "/Users/ada/.ssh/id_ed25519" } };
const new_host: t.GitPrompt = .{ .host = .{
    .host = "example.com",
    .keyType = "ED25519",
    .fingerprint = "SHA256:abcDEF+12/x",
} };

/// The effect the newest call of `op` waits for, a command that talks to a remote, ends with git's
/// question `prompt`.
fn asks(j: *Journey, op: M.Operation, comptime effect: M.Effect, prompt: t.GitPrompt) !void {
    try j.answer(op, @unionInit(M.Result, @tagName(effect), .{ .prompt = prompt }));
}

/// A secret with the text `text`.
fn secret(text: []const u8) t.Answer {
    return .{ .secret = .{ .text = text } };
}

test "a fetch that asks for a username and a password asks in a dialog over the view, and goes on with them" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"remote.fetch", {});
    // The person fetched in a window that shows the changes: git may ask.
    try expect((try j.step(.@"Op.Fetch", .@"Git.Fetch")).mayAsk);
    try asks(j, .@"Op.Fetch", .@"Git.Fetch", credentials);
    try j.expectStack(&.{ .ChangesView, .SignInDialog });
    try expectEqual(null, (try j.shown()).@"error");
    const entry = (try j.shown()).running[0];
    try expectEqual(.SignInDialog, entry.asking.?);
    try expectEqualStrings("Waiting for your answer\u{2026}", entry.doing);
    // The toolbar's remote stays busy while git waits.
    try expectEqual(.busy, j.state().repo.remoteStatus);
    const model = (try j.shown()).top().view_model.SignInDialog;
    try expectEqualStrings("Sign in to example.com", model.title);
    try expectEqualStrings("Sign In", model.primary);
    try expect(model.asksUsername.?);
    try expect(model.focusesFirstEmpty); // the focus starts in Username, the first field empty
    try expectEqualStrings(
        "Depending on your repository's hosting service, you might need to use a Personal Access Token (PAT) " ++
            "as your password.",
        model.message.?,
    );
    try expectEqual(null, model.explanation); // nothing is under the fields, where AutoFill draws
    // Sign In waits for both fields; one emptied says why.
    try expect(!try j.can(.@"dialog.submit"));
    try expect(try j.can(.@"dialog.cancel"));
    j.edit(.{ .SignInDialog = .{ .username = "ada" } });
    try expect(!try j.can(.@"dialog.submit"));
    try expectEqual(null, (try j.form(.SignInDialog)).errors.password); // quiet until it is typed in
    j.edit(.{ .SignInDialog = .{ .password = .{ .text = "" } } });
    try expectEqualStrings("Required", (try j.form(.SignInDialog)).errors.password.?);
    j.edit(.{ .SignInDialog = .{ .username = " ", .password = .{ .text = "secret" } } });
    try expectEqualStrings("Required", (try j.form(.SignInDialog)).errors.username.?);
    try expect(!try j.can(.@"dialog.submit"));
    j.edit(.{ .SignInDialog = .{ .username = "ada" } });
    try expect(try j.can(.@"dialog.submit"));

    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{.ChangesView});
    const answer = (try j.step(.@"Op.Fetch", .@"Git.Answer")).credentials;
    try expectEqualStrings("ada", answer.username);
    try expectEqualStrings("secret", answer.password.text);
    try expectEqual(null, (try j.shown()).running[0].asking);
    try expectEqualStrings("Fetching\u{2026}", (try j.shown()).running[0].doing);
    try j.answer(.@"Op.Fetch", .{ .@"Git.Answer" = .{} });
    try j.finishWith(.@"Op.Fetch", j.status(.{ .behind = 1 }));
    try j.expectSteps(&.{ .@"Git.Fetch", .@"Git.Answer", .@"Git.SyncIssues", .@"Git.Status", .@"Git.Issues" });
    try expectEqual(.behind, j.state().repo.remoteStatus);
    try expectEqual(null, (try j.shown()).@"error");
}

test "a username the URL names fills its field, which the dialog doesn't ask for" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 1 }) });
    j.send(.@"remote.push", {});
    try asks(j, .@"Op.Push", .@"Git.Push", .{ .credentials = .{ .host = "example.com", .username = "ada" } });
    try expect(!(try j.shown()).top().view_model.SignInDialog.asksUsername.?);
    try expectEqualStrings("ada", (try j.form(.SignInDialog)).fields.username.?);
    j.edit(.{ .SignInDialog = .{ .password = .{ .text = "secret" } } });
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("ada", (try j.step(.@"Op.Push", .@"Git.Answer")).credentials.username);
    // A password the remote refuses fails the push as one that asked nothing, in the push's words.
    try j.failWith(
        .@"Op.Push",
        .{ .name = .@"Remote.Failed", .cause = "fatal: Authentication failed for 'https://example.com/'" },
        j.status(.{ .ahead = 1 }),
    );
    const failed = (try j.shown()).@"error".?;
    try expectEqual(.@"Remote.Failed", failed.name);
    try expect(std.mem.startsWith(u8, failed.cause, "Pushing main to the remote origin failed. Git said: fatal: "));
}

test "Cancel of git's question gives git up, and the fetch ends as a cancel does, with no error" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"remote.fetch", {});
    try asks(j, .@"Op.Fetch", .@"Git.Fetch", credentials);
    j.send(.@"dialog.cancel", {});
    try j.expectStack(&.{.ChangesView});
    _ = try j.step(.@"Op.Fetch", .@"Git.GiveUp");
    try j.finishWith(.@"Op.Fetch", j.status(.{}));
    try j.expectSteps(&.{ .@"Git.Fetch", .@"Git.GiveUp", .@"Git.Status" });
    try j.expectRunning(&.{});
    try expectEqual(null, (try j.shown()).@"error");
    try expectEqual(null, (try j.shown()).top().view_model.ChangesView.notice);
    try expectEqual(.upToDate, j.state().repo.remoteStatus);
}

test "a fetch of a remote from its menu, and of all remotes, asks in the dialog as Fetch does" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"remote.contextMenu", .{ .remote = "origin" });
    j.send(.@"remote.fetchRemote", {});
    try asks(j, .@"Op.FetchRemote", .@"Git.Fetch", credentials);
    try j.expectStack(&.{ .ChangesView, .SignInDialog });
    j.edit(.{ .SignInDialog = .{ .username = "ada", .password = .{ .text = "secret" } } });
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("ada", (try j.step(.@"Op.FetchRemote", .@"Git.Answer")).credentials.username);
    try j.answer(.@"Op.FetchRemote", .{ .@"Git.Answer" = .{} });
    try j.finishWith(.@"Op.FetchRemote", j.status(.{}));
    try j.expectSteps(&.{ .@"Git.Fetch", .@"Git.Answer", .@"Git.Status" });

    j.send(.@"remote.fetchAll", {});
    try asks(j, .@"Op.FetchAllRemotes", .@"Git.Fetch", credentials);
    j.send(.@"dialog.cancel", {});
    _ = try j.step(.@"Op.FetchAllRemotes", .@"Git.GiveUp");
    try j.finishWith(.@"Op.FetchAllRemotes", j.status(.{}));
    try j.expectSteps(&.{ .@"Git.Fetch", .@"Git.GiveUp", .@"Git.Status" });
    try expectEqual(null, (try j.shown()).@"error");
}

test "Cancel pressed as git asks for a password opens no dialog: one Cancel gives git up" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"remote.fetch", {});
    _ = try j.step(.@"Op.Fetch", .@"Git.Fetch");
    // Cancel in the progress, and git had asked already: the question meets the cancel.
    j.cancel(try j.idOf(.@"Op.Fetch"));
    try expect((try j.shown()).running[0].cancelling);
    try asks(j, .@"Op.Fetch", .@"Git.Fetch", credentials);
    try j.expectStack(&.{.ChangesView});
    try expectEqual(null, (try j.shown()).running[0].asking);
    _ = try j.step(.@"Op.Fetch", .@"Git.GiveUp");
    try j.finishWith(.@"Op.Fetch", j.status(.{}));
    try j.expectSteps(&.{ .@"Git.Fetch", .@"Git.GiveUp", .@"Git.Status" });
    try j.expectRunning(&.{});
    try expectEqual(null, (try j.shown()).@"error");
    try expectEqual(null, (try j.shown()).top().view_model.ChangesView.notice);
}

test "Cancel in the progress while git's question is shown gives git up, and closes the question" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"remote.fetch", {});
    try asks(j, .@"Op.Fetch", .@"Git.Fetch", credentials);
    try j.expectStack(&.{ .ChangesView, .SignInDialog });
    j.cancel(try j.idOf(.@"Op.Fetch"));
    try j.expectStack(&.{.ChangesView});
    try j.expectSteps(&.{ .@"Git.Fetch", .@"Git.GiveUp" });
    try j.finishWith(.@"Op.Fetch", j.status(.{}));
    try j.expectSteps(&.{.@"Git.Status"});
    try j.expectRunning(&.{});
    try expectEqual(null, (try j.shown()).@"error");
}

test "a clone that blocks asks over its dialog, lets the dialog's actions through, and blocks again" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.clone.open", {});
    // A dialog that asks no question of git's starts its focus where the platform does.
    try expect(!(try j.shown()).top().view_model.CloneRepositoryDialog.focusesFirstEmpty);
    j.edit(.{ .CloneRepositoryDialog = .{ .source = "https://example.com/ada/engine.git", .path = "/r" } });
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("Cloning\u{2026}", (try j.busy()).?);
    try expect((try j.step(.@"Op.CloneRepository", .@"Git.Clone")).mayAsk);
    const id = try j.idOf(.@"Op.CloneRepository");
    j.progress(id, .{ .@"Git.Clone" = .{ .percent = 10 } });
    try asks(j, .@"Op.CloneRepository", .@"Git.Clone", credentials);
    try j.expectStack(&.{ .ChangesView, .CloneRepositoryDialog, .SignInDialog });
    // Nothing blocks over the question: its dialog takes its actions.
    try expectEqual(null, try j.busy());
    try expectEqual(null, (try j.shown()).running[0].progress);
    j.edit(.{ .SignInDialog = .{ .username = "ada", .password = .{ .text = "secret" } } });
    try expect(try j.can(.@"dialog.submit"));
    // What would leave the dialog under it is not offered.
    try expect(!try j.can(.@"repository.create.open"));
    j.send(.@"dialog.submit", {});
    try j.expectStack(&.{ .ChangesView, .CloneRepositoryDialog });
    try expectEqualStrings("Cloning\u{2026}", (try j.busy()).?);
    try j.answer(.@"Op.CloneRepository", .{ .@"Git.Answer" = .{} });
    try j.finishWith(.@"Op.CloneRepository", j.status(.{ .repository = "/r/engine", .changes = &.{} }));
    try j.expectSteps(&.{ .@"Git.Clone", .@"Git.Answer", .@"Git.Status", .@"State.Open", .@"Git.Issues" });
    try j.expectStack(&.{.ChangesView});
    try expectEqualStrings("/r/engine", j.app.current.get().?);
}

test "a clone asks for a passphrase, and a fetch of a remote asks git's question, each over its view" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"repository.clone.open", {});
    j.edit(.{ .CloneRepositoryDialog = .{ .source = "git@example.com:ada/engine.git", .path = "/r" } });
    j.send(.@"dialog.submit", {});
    try asks(j, .@"Op.CloneRepository", .@"Git.Clone", passphrase);
    try j.expectStack(&.{ .ChangesView, .CloneRepositoryDialog, .PassphraseDialog });
    j.edit(.{ .PassphraseDialog = .{ .passphrase = .{ .text = "pass phrase" } } });
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("pass phrase", (try j.step(.@"Op.CloneRepository", .@"Git.Answer")).secret.text);
    try j.answer(.@"Op.CloneRepository", .{ .@"Git.Answer" = .{} });
    try j.finishWith(.@"Op.CloneRepository", j.status(.{ .repository = "/r/engine", .changes = &.{} }));
    try j.expectStack(&.{.ChangesView});

    j.send(.@"remote.contextMenu", .{ .remote = "origin" });
    j.send(.@"remote.fetchRemote", {});
    try asks(j, .@"Op.FetchRemote", .@"Git.Fetch", .{ .other = .{ .text = "Verification code: " } });
    try j.expectStack(&.{ .ChangesView, .GitQuestionDialog });
    j.edit(.{ .GitQuestionDialog = .{ .answer = .{ .text = "123456" } } });
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("123456", (try j.step(.@"Op.FetchRemote", .@"Git.Answer")).secret.text);
    try j.answer(.@"Op.FetchRemote", .{ .@"Git.Answer" = .{} });
    try j.finishWith(.@"Op.FetchRemote", j.status(.{ .repository = "/r/engine", .changes = &.{} }));
    try expectEqual(null, (try j.shown()).@"error");
}

test "a fetch of a remote from its menu asks for a passphrase, which unlocks the key" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"remote.contextMenu", .{ .remote = "origin" });
    j.send(.@"remote.fetchRemote", {});
    try asks(j, .@"Op.FetchRemote", .@"Git.Fetch", passphrase);
    try j.expectStack(&.{ .ChangesView, .PassphraseDialog });
    j.edit(.{ .PassphraseDialog = .{ .passphrase = .{ .text = "pass phrase" } } });
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("pass phrase", (try j.step(.@"Op.FetchRemote", .@"Git.Answer")).secret.text);
    try j.answer(.@"Op.FetchRemote", .{ .@"Git.Answer" = .{} });
    try j.finishWith(.@"Op.FetchRemote", j.status(.{}));
    try j.expectSteps(&.{ .@"Git.Fetch", .@"Git.Answer", .@"Git.Status" });
    try expectEqual(null, (try j.shown()).@"error");
}

test "a passphrase that is wrong is asked for again, its field empty, and the key is named from ~" {
    const j = try Journey.start(.{ .given = .{ .can = .full, .home = "/Users/ada", .started = journey.started } });
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .behind = 1 }) });
    j.send(.@"remote.pull", {});
    try asks(j, .@"Op.Pull", .@"Git.Pull", passphrase);
    try j.expectStack(&.{ .ChangesView, .PassphraseDialog });
    const model = (try j.shown()).top().view_model.PassphraseDialog;
    try expectEqualStrings("SSH Key Passphrase", model.title);
    try expectEqualStrings("Enter the passphrase for the key ~/.ssh/id_ed25519.", model.message.?);
    try expectEqualStrings("Unlock", model.primary);
    try expect(!try j.can(.@"dialog.submit")); // Unlock waits for the passphrase
    j.edit(.{ .PassphraseDialog = .{ .passphrase = .{ .text = "wrong" } } });
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("wrong", (try j.step(.@"Op.Pull", .@"Git.Answer")).secret.text);
    // ssh asks again: so does the dialog, empty.
    try asks(j, .@"Op.Pull", .@"Git.Answer", passphrase);
    try j.expectStack(&.{ .ChangesView, .PassphraseDialog });
    try expect((try j.form(.PassphraseDialog)).fields.passphrase == null);
    try expect(!try j.can(.@"dialog.submit"));
    j.edit(.{ .PassphraseDialog = .{ .passphrase = .{ .text = "pass phrase" } } });
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("pass phrase", (try j.step(.@"Op.Pull", .@"Git.Answer")).secret.text);
    try j.answer(.@"Op.Pull", .{ .@"Git.Answer" = .{} });
    try j.finishWith(.@"Op.Pull", j.status(.{}));
    try j.expectSteps(&.{
        .@"Git.Pull",       .@"Git.Answer", .@"Git.Answer",
        .@"Git.SyncIssues", .@"Git.Status", .@"Git.Issues",
    });
    try expectEqual(null, (try j.shown()).@"error");
}

test "a new host is trusted, and ssh's next question is asked in its own dialog" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const branches: []const []const u8 = &.{ "main", "feature-y" };
    j.notify(.{ .status = j.status(.{ .branch = "feature-y", .branches = branches, .published = &.{"main"} }) });
    j.send(.@"remote.push", {});
    try asks(j, .@"Op.PublishBranch", .@"Git.Push", new_host);
    try j.expectStack(&.{ .ChangesView, .TrustHostDialog });
    const asked = (try j.shown()).top().view_model.TrustHostDialog.confirmation;
    try expectEqualStrings("Trust example.com?", asked.title);
    try expectEqualStrings(
        "The authenticity of host 'example.com' can't be established. ED25519 key fingerprint is " ++
            "SHA256:abcDEF+12/x. Are you sure you want to continue connecting?",
        asked.message,
    );
    try expectEqualStrings("Trust", asked.primary);
    try expect(!asked.destructive);
    j.send(.@"dialog.submit", {});
    try expectEqual(.trust, (try j.step(.@"Op.PublishBranch", .@"Git.Answer")));
    // Any other question shows git's words, and takes an empty answer.
    try asks(j, .@"Op.PublishBranch", .@"Git.Answer", .{ .other = .{ .text = "Verification code: \r\n" } });
    try j.expectStack(&.{ .ChangesView, .GitQuestionDialog });
    const other = (try j.shown()).top().view_model.GitQuestionDialog;
    try expectEqualStrings("Git Asks", other.title);
    try expectEqualStrings("Verification code:", other.message.?);
    try expectEqual(null, other.explanation);
    try expectEqualStrings("OK", other.primary);
    try expect(try j.can(.@"dialog.submit"));
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("", (try j.step(.@"Op.PublishBranch", .@"Git.Answer")).secret.text);
    try j.answer(.@"Op.PublishBranch", .{ .@"Git.Answer" = .{} });
    try j.finishWith(.@"Op.PublishBranch", j.status(.{ .branch = "feature-y", .branches = branches }));
    try j.expectSteps(&.{
        .@"Git.Push",       .@"Git.Answer", .@"Git.Answer",
        .@"Git.SyncIssues", .@"Git.Status", .@"Git.Issues",
    });
}

test "a deletion of a branch on its remote that asks goes on with a password, a passphrase, or a host trusted" {
    inline for (.{ credentials, passphrase, new_host }) |prompt| {
        const j = try Journey.start(.{});
        defer j.destroy();
        j.send(.@"branch.contextMenu", .{ .branch = "feature-x" });
        j.send(.@"branch.delete.open", {});
        j.send(.@"branch.delete.submit", .{ .deleteRemote = true });
        _ = try j.step(.@"Op.DeleteBranch", .@"Git.BranchDelete");
        try asks(j, .@"Op.DeleteBranch", .@"Git.BranchDelete", prompt);
        switch (prompt) {
            .credentials => {
                try j.expectStack(&.{ .ChangesView, .DeleteBranchDialog, .SignInDialog });
                j.edit(.{ .SignInDialog = .{ .username = "ada", .password = .{ .text = "secret" } } });
                j.send(.@"dialog.submit", {});
                const answer = try j.step(.@"Op.DeleteBranch", .@"Git.Answer");
                try expectEqualStrings("secret", answer.credentials.password.text);
            },
            .host => {
                try j.expectStack(&.{ .ChangesView, .DeleteBranchDialog, .TrustHostDialog });
                j.send(.@"dialog.submit", {});
                try expectEqual(.trust, (try j.step(.@"Op.DeleteBranch", .@"Git.Answer")));
            },
            else => {
                try j.expectStack(&.{ .ChangesView, .DeleteBranchDialog, .PassphraseDialog });
                j.edit(.{ .PassphraseDialog = .{ .passphrase = .{ .text = "pass phrase" } } });
                j.send(.@"dialog.submit", {});
                try expectEqualStrings("pass phrase", (try j.step(.@"Op.DeleteBranch", .@"Git.Answer")).secret.text);
            },
        }
        try j.answer(.@"Op.DeleteBranch", .{ .@"Git.Answer" = .{} });
        try j.finishWith(.@"Op.DeleteBranch", j.status(.{ .branches = &.{"main"}, .published = &.{"main"} }));
        try j.expectSteps(&.{ .@"Git.BranchDelete", .@"Git.Answer", .@"Git.Status" });
        try expectEqual(null, (try j.shown()).@"error");
    }
}

test "a deletion of a branch on its remote that git asks another question goes on with OK, or gives up" {
    inline for (.{ true, false }) |answered| {
        const j = try Journey.start(.{});
        defer j.destroy();
        j.send(.@"branch.contextMenu", .{ .branch = "feature-x" });
        j.send(.@"branch.delete.open", {});
        j.send(.@"branch.delete.submit", .{ .deleteRemote = true });
        try asks(j, .@"Op.DeleteBranch", .@"Git.BranchDelete", .{ .other = .{ .text = "Verification code: " } });
        try j.expectStack(&.{ .ChangesView, .DeleteBranchDialog, .GitQuestionDialog });
        try expectEqualStrings("Verification code:", (try j.shown()).top().view_model.GitQuestionDialog.message.?);
        if (answered) {
            j.send(.@"dialog.submit", {});
            try expectEqualStrings("", (try j.step(.@"Op.DeleteBranch", .@"Git.Answer")).secret.text);
            try j.answer(.@"Op.DeleteBranch", .{ .@"Git.Answer" = .{} });
            try j.finishWith(.@"Op.DeleteBranch", j.status(.{ .branches = &.{"main"}, .published = &.{"main"} }));
            try j.expectSteps(&.{ .@"Git.BranchDelete", .@"Git.Answer", .@"Git.Status" });
        } else {
            j.send(.@"dialog.cancel", {});
            _ = try j.step(.@"Op.DeleteBranch", .@"Git.GiveUp");
            try j.finishWith(.@"Op.DeleteBranch", j.status(.{}));
        }
        try expectEqual(null, (try j.shown()).@"error");
    }
}

test "Stashed Changes whose stash goes while a deletion runs gives way to the changes once git asks" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .stash = true }) });
    j.send(.@"area.select", .{ .area = .stash });
    j.send(.@"branch.contextMenu", .{ .branch = "feature-x" });
    j.send(.@"branch.delete.open", {});
    j.send(.@"branch.delete.submit", .{ .deleteRemote = true });
    _ = try j.step(.@"Op.DeleteBranch", .@"Git.BranchDelete");
    // The stash goes while the window waits for the deletion: nothing moves.
    j.notify(.{ .status = j.status(.{}) });
    try expect(!j.state().repo.hasStash);
    try j.expectStack(&.{ .StashView, .DeleteBranchDialog });
    // git asks: the window waits for the person, and Stashed Changes gives way to the changes
    // under the dialog and its question.
    try asks(j, .@"Op.DeleteBranch", .@"Git.BranchDelete", credentials);
    try j.expectStack(&.{ .ChangesView, .DeleteBranchDialog, .SignInDialog });
    j.edit(.{ .SignInDialog = .{ .username = "ada", .password = .{ .text = "secret" } } });
    j.send(.@"dialog.submit", {});
    _ = try j.step(.@"Op.DeleteBranch", .@"Git.Answer");
    try j.answer(.@"Op.DeleteBranch", .{ .@"Git.Answer" = .{} });
    try j.finishWith(.@"Op.DeleteBranch", j.status(.{ .branches = &.{"main"}, .published = &.{"main"} }));
    // The deletion goes back from its dialog to the changes.
    try j.expectStack(&.{.ChangesView});
}

test "every command of the remote the person starts may ask, and asks with the dialog of the question" {
    const Case = struct { over: journey.Over, action: M.Action, op: M.Operation, effect: M.Effect };
    const branches: []const []const u8 = &.{ "main", "feature-y" };
    const cases = [_]Case{
        .{
            .over = .{ .ahead = 1, .behind = 1 },
            .action = .@"remote.forcePush",
            .op = .@"Op.ForcePush",
            .effect = .@"Git.Push",
        },
        .{
            .over = .{ .branch = "feature-y", .branches = branches, .published = &.{"main"} },
            .action = .@"remote.push",
            .op = .@"Op.PublishBranch",
            .effect = .@"Git.Push",
        },
    };
    inline for (cases) |case| {
        const j = try Journey.start(.{});
        defer j.destroy();
        j.notify(.{ .status = j.status(case.over) });
        j.send(case.action, {});
        if (case.op == .@"Op.ForcePush") {
            j.send(.@"dialog.submit", {});
            _ = try j.step(case.op, .@"Git.Push");
        }
        try expect((try j.step(case.op, case.effect)).mayAsk);
        try asks(j, case.op, case.effect, passphrase);
        try j.expectStack(&.{ .ChangesView, .PassphraseDialog });
        j.send(.@"dialog.cancel", {});
        _ = try j.step(case.op, .@"Git.GiveUp");
    }

    // The deletion of a branch on its remote, from its dialog.
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"branch.contextMenu", .{ .branch = "feature-x" });
    j.send(.@"branch.delete.open", {});
    try j.expectStack(&.{ .ChangesView, .DeleteBranchDialog });
    j.send(.@"branch.delete.submit", .{ .deleteRemote = true });
    const deletion = try j.step(.@"Op.DeleteBranch", .@"Git.BranchDelete");
    try expect(deletion.mayAsk and deletion.deleteRemote);
    try asks(j, .@"Op.DeleteBranch", .@"Git.BranchDelete", credentials);
    try j.expectStack(&.{ .ChangesView, .DeleteBranchDialog, .SignInDialog });
    j.send(.@"dialog.cancel", {});
    _ = try j.step(.@"Op.DeleteBranch", .@"Git.GiveUp");
    try j.finishWith(.@"Op.DeleteBranch", j.status(.{}));
    try expectEqual(null, (try j.shown()).@"error");

    // The publish of the save of the repository settings, answered, and then one cancelled.
    inline for (.{ true, false }) |answered| {
        const k = try Journey.start(.{ .status = null });
        defer k.destroy();
        k.notify(.{ .status = k.status(.{ .remote = false, .published = &.{} }) });
        k.send(.@"remote.push", {});
        try k.loadRepositorySettings(.{});
        k.edit(.{ .RepositorySettingsDialog = .{ .remoteUrl = "https://example.com/ada/demo.git" } });
        k.send(.@"dialog.submit", {});
        try k.answer(.@"Op.SaveRepositorySettings", .{ .@"Git.SetRemote" = {} });
        try expect((try k.step(.@"Op.SaveRepositorySettings", .@"Git.Push")).mayAsk);
        try asks(k, .@"Op.SaveRepositorySettings", .@"Git.Push", credentials);
        try k.expectStack(&.{ .ChangesView, .RepositorySettingsDialog, .SignInDialog });
        if (answered) {
            k.edit(.{ .SignInDialog = .{ .username = "ada", .password = .{ .text = "secret" } } });
            k.send(.@"dialog.submit", {});
            try k.answer(.@"Op.SaveRepositorySettings", .{ .@"Git.Answer" = .{} });
            try k.finishWith(.@"Op.SaveRepositorySettings", k.status(.{}));
            try k.expectStack(&.{.ChangesView});
        } else {
            k.send(.@"dialog.cancel", {});
            _ = try k.step(.@"Op.SaveRepositorySettings", .@"Git.GiveUp");
            try k.finishWith(.@"Op.SaveRepositorySettings", k.status(.{ .published = &.{} }));
            try k.expectStack(&.{ .ChangesView, .RepositorySettingsDialog });
        }
        try expectEqual(null, (try k.shown()).@"error");
    }
}

test "a force push that asks for a username and a password goes on with them" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.notify(.{ .status = j.status(.{ .ahead = 1, .behind = 1 }) });
    j.send(.@"remote.forcePush", {});
    j.send(.@"dialog.submit", {});
    try asks(j, .@"Op.ForcePush", .@"Git.Push", credentials);
    try j.expectStack(&.{ .ChangesView, .SignInDialog });
    j.edit(.{ .SignInDialog = .{ .username = "ada", .password = .{ .text = "secret" } } });
    j.send(.@"dialog.submit", {});
    try expectEqualStrings("secret", (try j.step(.@"Op.ForcePush", .@"Git.Answer")).credentials.password.text);
    try j.answer(.@"Op.ForcePush", .{ .@"Git.Answer" = .{} });
    try j.finishWith(.@"Op.ForcePush", j.status(.{}));
    try j.expectSteps(&.{ .@"Git.Push", .@"Git.Answer", .@"Git.SyncIssues", .@"Git.Status", .@"Git.Issues" });
    try expectEqual(null, (try j.shown()).@"error");
}

test "the save of the repository settings that publishes asks with the dialog of each question" {
    inline for (.{ passphrase, new_host, t.GitPrompt{ .other = .{ .text = "Verification code: " } } }) |prompt| {
        inline for (.{ true, false }) |answered| {
            const k = try Journey.start(.{ .status = null });
            defer k.destroy();
            k.notify(.{ .status = k.status(.{ .remote = false, .published = &.{} }) });
            k.send(.@"remote.push", {});
            try k.loadRepositorySettings(.{});
            k.edit(.{ .RepositorySettingsDialog = .{ .remoteUrl = "git@example.com:ada/demo.git" } });
            k.send(.@"dialog.submit", {});
            try k.answer(.@"Op.SaveRepositorySettings", .{ .@"Git.SetRemote" = {} });
            try asks(k, .@"Op.SaveRepositorySettings", .@"Git.Push", prompt);
            const dialog: M.View = switch (prompt) {
                .passphrase => .PassphraseDialog,
                .host => .TrustHostDialog,
                else => .GitQuestionDialog,
            };
            try k.expectStack(&.{ .ChangesView, .RepositorySettingsDialog, dialog });
            if (answered) {
                if (prompt == .passphrase) {
                    k.edit(.{ .PassphraseDialog = .{ .passphrase = .{ .text = "pass phrase" } } });
                }
                k.send(.@"dialog.submit", {});
                _ = try k.step(.@"Op.SaveRepositorySettings", .@"Git.Answer");
                try k.answer(.@"Op.SaveRepositorySettings", .{ .@"Git.Answer" = .{} });
                try k.finishWith(.@"Op.SaveRepositorySettings", k.status(.{}));
                try k.expectStack(&.{.ChangesView});
            } else {
                k.send(.@"dialog.cancel", {});
                _ = try k.step(.@"Op.SaveRepositorySettings", .@"Git.GiveUp");
                try k.finishWith(.@"Op.SaveRepositorySettings", k.status(.{ .published = &.{} }));
                try k.expectStack(&.{ .ChangesView, .RepositorySettingsDialog });
            }
            try expectEqual(null, (try k.shown()).@"error");
        }
    }
}

test "an AutoFetch gets no helper and fails with git's words as its notice; one that asks gives git up" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try j.startTask(.AutoFetch);
    try expect(!(try j.step(.@"Op.Fetch", .@"Git.Fetch")).mayAsk);
    const said = "fatal: could not read Username for 'https://example.com': terminal prompts disabled";
    try j.failWith(.@"Op.Fetch", .{ .name = .@"Remote.Failed", .cause = said }, j.status(.{}));
    try j.expectStack(&.{.ChangesView});
    try expectEqual(null, (try j.shown()).@"error");
    const notice = (try j.shown()).top().view_model.ChangesView.notice.?.text;
    try expect(std.mem.find(u8, notice, said) != null);

    // A question of its git, which a shell may yet report, is given up: no dialog opens unasked, and
    // the notice says what git asked.
    const k = try Journey.start(.{});
    defer k.destroy();
    try k.startTask(.AutoFetch);
    try asks(k, .@"Op.Fetch", .@"Git.Fetch", credentials);
    try k.expectStack(&.{.ChangesView});
    _ = try k.step(.@"Op.Fetch", .@"Git.GiveUp");
    try k.finishWith(.@"Op.Fetch", k.status(.{}));
    try k.expectStack(&.{.ChangesView});
    try k.expectRunning(&.{});
    try expectEqualStrings(
        "Couldn't fetch: Fetching from the remote origin failed. Git said: it asked for a username and a " ++
            "password for example.com, and nothing answered.",
        (try k.shown()).top().view_model.ChangesView.notice.?.text,
    );

    // The key is named as the passphrase's dialog names it, from ~.
    const p = try Journey.start(.{ .given = .{ .can = .full, .home = "/Users/ada", .started = journey.started } });
    defer p.destroy();
    try p.startTask(.AutoFetch);
    try asks(p, .@"Op.Fetch", .@"Git.Fetch", passphrase);
    _ = try p.step(.@"Op.Fetch", .@"Git.GiveUp");
    try p.finishWith(.@"Op.Fetch", p.status(.{}));
    try expectEqualStrings(
        "Couldn't fetch: Fetching from the remote origin failed. Git said: it asked for the passphrase of " ++
            "the key ~/.ssh/id_ed25519, and nothing answered.",
        (try p.shown()).top().view_model.ChangesView.notice.?.text,
    );
}

/// Closes the window the journey follows while its call runs: it waits for it, closing.
fn close(j: *Journey) !void {
    const id = j.window.?;
    j.sendIn(id, .@"window.close", {});
    for (j.windows()) |w| if (w.id == id) return expect(w.closing);
    return error.TestExpectedWindow;
}

test "a window closed while git's question is open gives git up, and the window closes" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"remote.fetch", {});
    try asks(j, .@"Op.Fetch", .@"Git.Fetch", credentials);
    try close(j);
    // The question closed with the call's step, which gives git up, stopping.
    const id = try j.idOf(.@"Op.Fetch");
    try expect((try j.request(.@"Op.Fetch")).stopping);
    _ = try j.step(.@"Op.Fetch", .@"Git.GiveUp");
    // The close asked for it: it is the call's second step.
    j.resolveAt(id, j.rt.stepAt(id).?, .{ .result = .{ .@"Git.GiveUp" = {} } });
    try expectEqual(0, j.windows().len);
    try expectEqual(0, j.unresolved());
}

test "a question of a command whose window closes while it runs is given up, and asks nothing" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"remote.fetch", {});
    try close(j);
    try asks(j, .@"Op.Fetch", .@"Git.Fetch", credentials);
    _ = try j.step(.@"Op.Fetch", .@"Git.GiveUp");
    j.resolve(try j.idOf(.@"Op.Fetch"), .{ .result = .{ .@"Git.GiveUp" = {} } });
    try j.expectSteps(&.{ .@"Git.Fetch", .@"Git.GiveUp" });
    try expectEqual(0, j.windows().len);
    try expectEqual(0, j.unresolved());
}

test "a window whose start waits for a clone that asks closes, with what was read for it untaken" {
    const j = try Journey.start(.{});
    defer j.destroy();
    const first = j.window.?;
    j.send(.@"repository.create.open", {});
    j.edit(.{ .CreateRepositoryDialog = .{ .name = "notes", .path = "/r" } });
    j.send(.@"dialog.submit", {});
    // Another window clones into the folder the first creates: the clone waits for the creation.
    j.send(.@"window.new", {});
    const second = j.window.?;
    try expect(second != first);
    j.send(.@"repository.clone.open", {});
    j.edit(.{ .CloneRepositoryDialog = .{ .source = "https://example.com/ada/notes", .path = "/r" } });
    j.send(.@"dialog.submit", {});
    try j.answer(.@"Op.CreateRepository", .{ .@"Git.Init" = .{ .path = "/r/notes" } });
    try j.finishWith(.@"Op.CreateRepository", j.status(.{ .repository = "/r/notes", .changes = &.{} }));
    // The first window takes what it made, and its start waits for the clone, which asks.
    try asks(j, .@"Op.CloneRepository", .@"Git.Clone", credentials);
    j.sendIn(first, .@"window.close", {});
    j.sendIn(second, .@"dialog.cancel", {});
    const id = try j.idOf(.@"Op.CloneRepository");
    j.resolveAt(id, j.rt.stepAt(id).?, .{ .result = .{ .@"Git.GiveUp" = {} } });
    if (j.rt.awaits(id)) try j.finishWith(.@"Op.CloneRepository", j.status(.{ .repository = "/r/notes" }));
    for (j.windows()) |w| try expect(w.id != first);
}

test "a quit while git's question is open gives git up, and the session ends" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"remote.fetch", {});
    try asks(j, .@"Op.Fetch", .@"Git.Fetch", credentials);
    j.send(.@"app.quit", {});
    try j.answer(.@"Op.SaveWindows", .{ .@"State.Windows" = {} });
    try expect((try j.request(.@"Op.Fetch")).stopping);
    _ = try j.step(.@"Op.Fetch", .@"Git.GiveUp");
    try j.answer(.@"Op.Fetch", .{ .@"Git.GiveUp" = {} });
    try expect(j.ev == .finished);
    try j.expectSteps(&.{ .@"Git.Fetch", .@"State.Windows", .@"Git.GiveUp" });
}
