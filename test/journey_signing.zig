//! Journeys of signing (docs/decisions.md): the pane Git of the settings signs commits and tags with
//! a key picked among those found, and checks SSH signatures with the file of the allowed signers
//! picked, in git's global config; the repository settings do so in the repository's own; the
//! history shows of the commit selected whether it is signed, by whom, and
//! whether the signature holds.

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const gpg_key: t.SigningKey = .{
    .key = .{ .id = "0123456789ABCDEF01234AEE18F83AFDEB23" },
    .name = "Ada Lovelace <ada@example.com>",
    .detail = "4AEE18F83AFDEB23",
};
const ssh_key: t.SigningKey = .{
    .key = .{ .format = .ssh, .id = "/Users/ada/.ssh/id_ed25519.pub" },
    .name = "ada@example.com",
    .detail = "~/.ssh/id_ed25519.pub",
};
const agent_key: t.SigningKey = .{
    .key = .{ .format = .ssh, .id = "key::ssh-ed25519 AAAAagent" },
    .name = "ada@laptop",
};
const keys: t.SigningKeys = .{ .keys = &.{ gpg_key, ssh_key, agent_key } };

/// The choices of a pop-up of the settings by name, the one chosen marked `*`, a mark after `/`.
fn itemNames(j: *Journey, items: []const t.ProgramItem) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    const a = j.arena.allocator();
    for (items, 0..) |item, i| {
        if (i != 0) try out.appendSlice(a, ", ");
        try out.appendSlice(a, item.name);
        if (item.mark) |mark| try out.print(a, "/{s}", .{mark});
        if (item.chosen) try out.append(a, '*');
    }
    return out.items;
}

/// The field `field` of the settings changes to what `fields` holds, and applies it.
fn applySetting(j: *Journey, fields: t.AppSettingsFields, field: t.SettingsField) void {
    j.edit(.{ .AppSettingsDialog = fields });
    j.send(.@"settings.apply", .{ .field = field });
}

/// The next value the newest call of `Op.SaveSettings` writes to git's global config, answered: the
/// call ends with the last.
fn written(j: *Journey) !t.ConfigValue {
    const value = try j.step(.@"Op.SaveSettings", .@"Git.SetGlobalConfig");
    const kept: t.ConfigValue = .{ .key = value.key, .value = try j.arena.allocator().dupe(u8, value.value) };
    try j.answer(.@"Op.SaveSettings", .{ .@"Git.SetGlobalConfig" = {} });
    return kept;
}

test "the settings sign commits and tags with a key picked among those found, in git's global config" {
    const j = try Journey.start(.{});
    defer j.destroy();
    try j.openSettingsKeys(keys, .{}, .{});
    var model = (try j.shown()).top().view_model.AppSettingsDialog;
    try expectEqualStrings(
        "None*, Ada Lovelace <ada@example.com>/GPG · 4AEE18F83AFDEB23, " ++
            "ada@example.com/SSH · ~/.ssh/id_ed25519.pub, ada@laptop/SSH · Agent",
        try itemNames(j, model.signingKeys.?),
    );
    var form = try j.form(.AppSettingsDialog);
    try expect(!form.fields.signCommits.? and !form.fields.signTags.?);
    try expectEqualStrings("Sign commits", journey.M.labelOf(.AppSettingsDialog, .signCommits).?);

    // A box checked writes git's global config at once.
    applySetting(j, .{ .signCommits = true }, .signCommits);
    var value = try written(j);
    try expectEqual(.commitGpgSign, value.key);
    try expectEqualStrings("true", value.value);
    applySetting(j, .{ .signTags = true }, .signTags);
    value = try written(j);
    try expectEqual(.tagGpgSign, value.key);
    // A key picked writes it and its kind.
    applySetting(j, .{ .signingKey = .{ .program = ssh_key.key.id } }, .signingKey);
    value = try written(j);
    try expectEqual(.userSigningKey, value.key);
    try expectEqualStrings(ssh_key.key.id, value.value);
    value = try written(j);
    try expectEqual(.gpgFormat, value.key);
    try expectEqualStrings("ssh", value.value);
    // The file of the allowed signers, as it is picked or typed, without the white space around it;
    // GitDesk writes none of its lines.
    try expectEqualStrings("Allowed signers file", journey.M.labelOf(.AppSettingsDialog, .allowedSigners).?);
    form = try j.form(.AppSettingsDialog);
    try expectEqualStrings("", form.fields.allowedSigners.?);
    try expect(std.mem.startsWith(u8, form.hints.allowedSigners.?, "Lists the SSH keys git checks"));
    applySetting(j, .{ .allowedSigners = " ~/.ssh/allowed_signers " }, .allowedSigners);
    value = try written(j);
    try expectEqual(.gpgSshAllowedSignersFile, value.key);
    try expectEqualStrings("~/.ssh/allowed_signers", value.value);
    const signing = j.app.shared.signing.get().?;
    try expect(signing.commits and signing.tags);
    try expectEqual(.ssh, signing.key.?.format);
    try expectEqualStrings("~/.ssh/allowed_signers", signing.allowedSigners.?);

    // The settings open with what was written.
    j.send(.@"window.close", {});
    try j.openSettingsKeys(keys, .{}, .{});
    model = (try j.shown()).top().view_model.AppSettingsDialog;
    try expectEqualStrings(
        "None, Ada Lovelace <ada@example.com>/GPG · 4AEE18F83AFDEB23, " ++
            "ada@example.com/SSH · ~/.ssh/id_ed25519.pub*, ada@laptop/SSH · Agent",
        try itemNames(j, model.signingKeys.?),
    );
    form = try j.form(.AppSettingsDialog);
    try expect(form.fields.signCommits.? and form.fields.signTags.?);
    try expectEqualStrings("~/.ssh/allowed_signers", form.fields.allowedSigners.?);

    // Emptied, the file is unset; left as it was, nothing is written.
    applySetting(j, .{ .allowedSigners = "" }, .allowedSigners);
    value = try written(j);
    try expectEqual(.gpgSshAllowedSignersFile, value.key);
    try expectEqualStrings("", value.value);
    try expectEqual(null, j.app.shared.signing.get().?.allowedSigners);
    applySetting(j, .{ .allowedSigners = "" }, .allowedSigners);
    try expectEqual(0, j.unresolved());

    // None unsets the key and its kind.
    applySetting(j, .{ .signingKey = .default }, .signingKey);
    value = try written(j);
    try expectEqual(.userSigningKey, value.key);
    try expectEqualStrings("", value.value);
    value = try written(j);
    try expectEqual(.gpgFormat, value.key);
    try expectEqualStrings("", value.value);
    try expectEqual(null, j.app.shared.signing.get().?.key);
}

test "a key picked where git's config named none is GPG's, written whole by a call that replaced another" {
    const j = try Journey.start(.{});
    defer j.destroy();
    // git's global config signs commits, with no key named. What the key would hold is undefined,
    // as a copy that set none leaves it where the target doesn't zero it: its bytes have every bit
    // set here, all but the flag after them that says it is none. Read as a key, its kind is SSH
    // or none at all.
    j.app.shared.signing.set(j.app.gpa, .{ .commits = true });
    const none = &j.app.shared.signing.value.?.key;
    @memset(std.mem.asBytes(none)[0..@sizeOf(t.SigningKeyId)], 0xff);
    try expectEqual(null, none.*);
    try j.openSettingsKeys(keys, .{}, .{});
    // A key none of those found: the config names it, of GPG's kind until its kind is written.
    applySetting(j, .{ .signingKey = .{ .program = "DEADBEEF" } }, .signingKey);
    var value = try written(j);
    try expectEqual(.userSigningKey, value.key);
    try expectEqual(.openpgp, j.app.shared.signing.get().?.key.?.format);
    // A group added while the key's kind is written: the newer call writes the key and its kind
    // again, once the effect of the one it replaced ended, then the groups.
    const replaced = try j.idOf(.@"Op.SaveSettings");
    j.send(.@"settings.group.add", {});
    j.resolve(replaced, .{ .result = .{ .@"Git.SetGlobalConfig" = {} } });
    value = try written(j);
    try expectEqual(.userSigningKey, value.key);
    try expectEqualStrings("DEADBEEF", value.value);
    value = try written(j);
    try expectEqual(.gpgFormat, value.key);
    try expectEqualStrings("openpgp", value.value);
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqual(.openpgp, j.app.shared.signing.get().?.key.?.format);
    try expectEqual(1, j.app.shared.groups.get().?.len);
}

test "a key git's global config names that is not found is listed by its id, and marked so" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.app.shared.signing.set(j.app.gpa, .{ .commits = true, .key = .{ .id = "DEADBEEF" } });
    try j.openSettingsKeys(.{ .keys = &.{ssh_key} }, .{}, .{});
    const model = (try j.shown()).top().view_model.AppSettingsDialog;
    try expectEqualStrings(
        "None, ada@example.com/SSH · ~/.ssh/id_ed25519.pub, DEADBEEF/Not found*",
        try itemNames(j, model.signingKeys.?),
    );
}

test "the keys that can't be read leave the settings with none to pick, and they open" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"app.settings.open", {});
    try j.fail(.@"Op.ListPrograms", .{ .name = .@"Git.Failed", .cause = "No keys." });
    try j.answer(.@"Op.ListPrograms", .{ .@"Git.CompareTools" = .{} });
    try j.answer(.@"Op.ListPrograms", .{ .@"External.Programs" = .{} });
    try j.expectStack(&.{.AppSettingsDialog});
    const model = (try j.shown()).top().view_model.AppSettingsDialog;
    try expectEqualStrings("None*", try itemNames(j, model.signingKeys.?));
}

test "the repository settings sign in the repository's own config, and unset it with the global one" {
    const j = try Journey.start(.{});
    defer j.destroy();
    // git's global config signs commits with the GPG key; the repository's own says nothing.
    j.app.shared.signing.set(j.app.gpa, .{ .commits = true, .key = gpg_key.key });
    j.send(.@"repository.settings.open", {});
    try j.answer(.@"Op.LoadRepositorySettings", .{ .@"Git.SigningKeys" = keys });
    try j.answer(.@"Op.LoadRepositorySettings", .{ .@"Git.RepositorySettings" = .{} });
    var form = try j.form(.RepositorySettingsDialog);
    try expectEqual(.global, form.fields.gitConfig.?);
    // The fields show the global config's signing, and can't be changed while it is picked.
    try expect(form.fields.signCommits.? and !form.fields.signTags.?);
    var model = (try j.shown()).top().view_model.RepositorySettingsDialog;
    try expectEqual(false, model.identityEditable);
    try expectEqualStrings(
        "None, Ada Lovelace <ada@example.com>/GPG · 4AEE18F83AFDEB23*, " ++
            "ada@example.com/SSH · ~/.ssh/id_ed25519.pub, ada@laptop/SSH · Agent",
        try itemNames(j, model.signingKeys.?),
    );
    // A local config that signs with the SSH key, and not commits.
    j.edit(.{ .RepositorySettingsDialog = .{
        .gitConfig = .local,
        .signCommits = false,
        .signingKey = .{ .program = ssh_key.key.id },
        .allowedSigners = " /work/allowed_signers ",
    } });
    model = (try j.shown()).top().view_model.RepositorySettingsDialog;
    try expectEqual(true, model.identityEditable);
    j.send(.@"dialog.submit", {});
    const saved = (try j.request(.@"Op.SaveRepositorySettings")).request.@"Op.SaveRepositorySettings";
    // Its name and email are git's global config's, written as a local config is picked.
    try expect(saved.localConfig != null);
    _ = try j.step(.@"Op.SaveRepositorySettings", .@"Git.SetLocalConfig");
    try j.answer(.@"Op.SaveRepositorySettings", .{ .@"Git.SetLocalConfig" = {} });
    const local = (try j.step(.@"Op.SaveRepositorySettings", .@"Git.SetLocalSigning")).signing.?;
    try expect(!local.commits and !local.tags);
    try expectEqual(.ssh, local.key.?.format);
    try expectEqualStrings(ssh_key.key.id, local.key.?.id);
    try expectEqualStrings("/work/allowed_signers", local.allowedSigners.?);
    // A second report of the keys written comes late, and changes nothing.
    try j.answerTwice(.@"Op.SaveRepositorySettings", .{ .@"Git.SetLocalSigning" = {} });
    try j.finishWith(.@"Op.SaveRepositorySettings", j.status(.{}));

    // Opened again on a repository whose own config signs and has no name: a local config, whose
    // name and email, git's global config's, are not written again.
    j.send(.@"repository.settings.open", {});
    try j.answer(.@"Op.LoadRepositorySettings", .{ .@"Git.SigningKeys" = keys });
    try j.answer(.@"Op.LoadRepositorySettings", .{ .@"Git.RepositorySettings" = .{
        .signing = .{ .tags = true, .key = ssh_key.key, .allowedSigners = "/work/allowed_signers" },
    } });
    form = try j.form(.RepositorySettingsDialog);
    try expectEqual(.local, form.fields.gitConfig.?);
    try expect(!form.fields.signCommits.? and form.fields.signTags.?);
    try expectEqualStrings("/work/allowed_signers", form.fields.allowedSigners.?);
    j.send(.@"dialog.submit", {});
    var request = (try j.request(.@"Op.SaveRepositorySettings")).request.@"Op.SaveRepositorySettings";
    try expectEqual(null, request.localConfig);
    try expectEqual(null, request.localSigning);
    try j.finishWith(.@"Op.SaveRepositorySettings", j.status(.{}));

    // The global config picked unsets the repository's own signing.
    j.send(.@"repository.settings.open", {});
    try j.answer(.@"Op.LoadRepositorySettings", .{ .@"Git.SigningKeys" = keys });
    try j.answer(.@"Op.LoadRepositorySettings", .{ .@"Git.RepositorySettings" = .{
        .signing = .{ .tags = true, .key = ssh_key.key },
    } });
    j.edit(.{ .RepositorySettingsDialog = .{ .gitConfig = .global } });
    j.send(.@"dialog.submit", {});
    request = (try j.request(.@"Op.SaveRepositorySettings")).request.@"Op.SaveRepositorySettings";
    try expectEqual(null, request.localConfig);
    try expectEqual(null, (try j.step(.@"Op.SaveRepositorySettings", .@"Git.SetLocalSigning")).signing);
    try j.finishWith(.@"Op.SaveRepositorySettings", j.status(.{}));

    // A write of the signing that fails says so.
    j.send(.@"repository.settings.open", {});
    try j.answer(.@"Op.LoadRepositorySettings", .{ .@"Git.SigningKeys" = keys });
    try j.answer(.@"Op.LoadRepositorySettings", .{ .@"Git.RepositorySettings" = .{
        .signing = .{ .tags = true, .key = ssh_key.key },
    } });
    j.edit(.{ .RepositorySettingsDialog = .{ .gitConfig = .global } });
    j.send(.@"dialog.submit", {});
    _ = try j.step(.@"Op.SaveRepositorySettings", .@"Git.SetLocalSigning");
    const failed: journey.Rt.OpError = .{ .name = .@"Git.Failed", .cause = "could not lock config file" };
    try j.failWith(.@"Op.SaveRepositorySettings", failed, j.status(.{}));
    try expectEqual(.@"Git.Failed", (try j.shown()).@"error".?.name);
}

test "the history shows of the commit selected whether it is signed, by whom, and whether it holds" {
    const j = try Journey.start(.{});
    defer j.destroy();
    j.send(.@"area.select", .{ .area = .history });
    j.send(.@"commit.select", .{ .shas = &.{"b2"} });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{
        .files = journey.app_js_modified,
        .signature = .{ .sha = "b2", .format = .ssh, .check = .good, .signer = "ada@example.com", .key = "SHA256:x" },
    } }, j.status(.{}));
    var line = (try j.shown()).top().view_model.HistoryView.commit.?.signature.?;
    try expectEqual(.good, line.standing);
    try expectEqualStrings("Good signature", line.text);
    try expectEqualStrings("ada@example.com · SSH key SHA256:x", line.detail);
    // An SSH signature git can't check without a file of the allowed signers.
    j.send(.@"commit.select", .{ .shas = &.{"a1"} });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{
        .files = journey.app_js_modified,
        .signature = .{ .sha = "a1", .format = .ssh, .check = .unchecked },
    } }, j.status(.{}));
    line = (try j.shown()).top().view_model.HistoryView.commit.?.signature.?;
    try expectEqual(.doubtful, line.standing);
    try expectEqualStrings("Signed, and can't be checked: git has no allowed signers file", line.text);
    try expectEqualStrings("", line.detail);
    // One that is bad; and one not signed shows none.
    j.send(.@"commit.select", .{ .shas = &.{"b2"} });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{
        .files = journey.app_js_modified,
        .signature = .{ .sha = "b2", .format = .openpgp, .check = .bad, .key = "4AEE18F83AFDEB23" },
    } }, j.status(.{}));
    line = (try j.shown()).top().view_model.HistoryView.commit.?.signature.?;
    try expectEqual(.bad, line.standing);
    try expectEqualStrings("GPG key 4AEE18F83AFDEB23", line.detail);
    j.send(.@"commit.select", .{ .shas = &.{"a1"} });
    try j.finishRead(.@"Op.LoadDiff", .{ .@"Git.Diff" = .{ .files = journey.app_js_modified } }, j.status(.{}));
    try expectEqual(null, (try j.shown()).top().view_model.HistoryView.commit.?.signature);
}
