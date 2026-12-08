//! Journeys of the groups of the repositories
//! (docs/adr/0296-repositories-are-kept-in-groups-the-person-names.md): the settings' pane
//! Repositories adds, names and removes groups and moves a repository between them, each change
//! saved at once; the list of repositories shows the groups as its sections, the filter over them;
//! Edit Groups… opens the settings at the pane; a repository removed leaves its group.

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const engine = "/r/engine";
const tools = "/r/tools";
const kept: []const []const u8 = &.{ journey.demo, engine, tools };

/// The pane Repositories as the settings' window shows it.
fn pane(j: *Journey) !t.FormDialogModel {
    return (try j.shown()).top().view_model.AppSettingsDialog;
}

/// The groups the newest call of `Op.SaveSettings` writes.
fn written(j: *Journey) ![]const t.RepositoryGroup {
    return (try j.request(.@"Op.SaveSettings")).request.@"Op.SaveSettings".repositoryGroups.?.groups;
}

/// The place of the group of `path` the pane shows, null for none.
fn groupShown(j: *Journey, path: []const u8) !?u32 {
    for ((try pane(j)).groupedRepositories.?) |row| if (std.mem.eql(u8, row.path, path)) return row.group;
    return error.TestExpectedRepository;
}

/// The headers of the sections of the list of repositories, null for none, and the paths of each.
fn expectSections(j: *Journey, expected: []const struct { ?[]const u8, []const []const u8 }) !void {
    try expectSectionsOf((try j.modelOf(.RepositoryListFoldout)).sections, expected);
}

/// `expectSections` of the list open in the window `window`, which need not be in front.
fn expectSectionsIn(
    j: *Journey,
    window: u64,
    expected: []const struct { ?[]const u8, []const []const u8 },
) !void {
    for (j.windows()) |*w| if (w.id == window) {
        const list = w.modelOf(.RepositoryListFoldout) orelse return error.TestExpectedView;
        return expectSectionsOf(list.sections, expected);
    };
    return error.TestExpectedWindow;
}

fn expectSectionsOf(
    sections: []const t.RepositorySection,
    expected: []const struct { ?[]const u8, []const []const u8 },
) !void {
    try expectEqual(expected.len, sections.len);
    for (expected, sections) |want, section| {
        if (want[0]) |header| {
            try expectEqualStrings(header, section.header.?);
        } else try expectEqual(null, section.header);
        try expectEqual(want[1].len, section.repositories.len);
        for (want[1], section.repositories) |path, item| try expectEqualStrings(path, item.path);
    }
}

test "the pane Repositories adds, names, fills and removes groups, each change saved at once" {
    const j = try Journey.start(.{ .repositories = kept, .settings = .{ .pane = .repositories } });
    defer j.destroy();
    const repository = j.window.?;
    try j.openSettings(.{});
    var model = try pane(j);
    try expectEqual(.repositories, model.pane.?);
    try expectEqualStrings("Repositories", model.title);
    try expectEqual(0, model.groups.?.len);
    try expectEqual(null, model.selectedGroup);
    try expectEqual(3, model.groupedRepositories.?.len);
    try expectEqualStrings("engine", model.groupedRepositories.?[1].name);
    try expectEqual(null, try groupShown(j, engine));
    try expect(!try j.can(.@"settings.group.remove"));

    // + adds an empty group, selected, which is saved at once.
    j.send(.@"settings.group.add", {});
    model = try pane(j);
    try expectEqualStrings("New Group", model.groups.?[0]);
    try expectEqual(0, model.selectedGroup.?);
    try expect(try j.can(.@"settings.group.remove"));
    try expectEqualStrings("New Group", (try j.form(.AppSettingsDialog)).fields.groupName.?);
    try expectEqual(0, (try written(j))[0].repositories.len);
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqual(1, j.app.shared.groups.get().?.len);
    try expectEqual(null, j.app.shared.pending_groups.get());

    // Renamed, without the white space around the name.
    j.edit(.{ .AppSettingsDialog = .{ .groupName = " Work " } });
    j.send(.@"settings.apply", .{ .field = .groupName });
    try expectEqualStrings("Work", (try written(j))[0].name);
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqualStrings("Work", (try pane(j)).groups.?[0]);

    // A repository's pop-up moves it into the group.
    j.send(.@"settings.repository.group", .{ .repository = engine, .group = 0 });
    try expectEqualStrings(engine, (try written(j))[0].repositories[0]);
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqual(0, (try groupShown(j, engine)).?);

    // The list of repositories shows the group as a section, and the others under Other.
    j.sendIn(repository, .@"repositoryList.open", {});
    try expectSectionsIn(j, repository, &.{ .{ "Work", &.{engine} }, .{ "Other", &.{ journey.demo, tools } } });
    j.sendIn(repository, .@"repositoryList.toggle", {});

    // A second group, named apart; a name is required and not another group's, whatever the case.
    j.send(.@"settings.group.add", {});
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqualStrings("New Group", (try pane(j)).groups.?[1]);
    try expectEqual(1, (try pane(j)).selectedGroup.?);
    j.edit(.{ .AppSettingsDialog = .{ .groupName = "work" } });
    j.send(.@"settings.apply", .{ .field = .groupName });
    try expectEqualStrings("A group named Work already exists", (try j.form(.AppSettingsDialog)).errors.groupName.?);
    try expectEqual(null, j.app.shared.pending_groups.get());
    j.edit(.{ .AppSettingsDialog = .{ .groupName = "  " } });
    j.send(.@"settings.apply", .{ .field = .groupName });
    try expectEqualStrings("Required", (try j.form(.AppSettingsDialog)).errors.groupName.?);
    j.edit(.{ .AppSettingsDialog = .{ .groupName = "Mine" } });
    j.send(.@"settings.apply", .{ .field = .groupName });
    try j.finishEmpty(.@"Op.SaveSettings");

    // Moved to another group, it leaves the first, which stays, empty, and has no section.
    j.send(.@"settings.repository.group", .{ .repository = engine, .group = 1 });
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqual(1, (try groupShown(j, engine)).?);
    try expectEqual(2, j.app.shared.groups.get().?.len);
    try expectEqual(0, j.app.shared.groups.get().?[0].repositories.len);
    j.sendIn(repository, .@"repositoryList.open", {});
    try expectSectionsIn(j, repository, &.{ .{ "Mine", &.{engine} }, .{ "Other", &.{ journey.demo, tools } } });
    j.sendIn(repository, .@"repositoryList.toggle", {});

    // A row selects its group, whose name the field shows, whatever was typed in it.
    j.edit(.{ .AppSettingsDialog = .{ .groupName = "typed" } });
    j.send(.@"settings.group.select", .{ .place = 0 });
    try expectEqualStrings("Work", (try j.form(.AppSettingsDialog)).fields.groupName.?);
    try expectEqual(null, (try j.form(.AppSettingsDialog)).errors.groupName);

    // Out of every group, with None.
    j.send(.@"settings.repository.group", .{ .repository = engine, .group = null });
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqual(null, try groupShown(j, engine));
    j.sendIn(repository, .@"repositoryList.open", {});
    // No group holds a repository: one section, with no header.
    try expectSectionsIn(j, repository, &.{.{ null, kept }});
    j.sendIn(repository, .@"repositoryList.toggle", {});

    // − removes the group selected, after no question, and its repositories are in none.
    j.send(.@"settings.repository.group", .{ .repository = tools, .group = 0 });
    try j.finishEmpty(.@"Op.SaveSettings");
    j.send(.@"settings.group.select", .{ .place = 0 });
    j.send(.@"settings.group.remove", {});
    try j.expectStack(&.{.AppSettingsDialog});
    try expectEqual(1, (try written(j)).len);
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqual(null, try groupShown(j, tools));
    try expectEqualStrings("Mine", (try j.form(.AppSettingsDialog)).fields.groupName.?);
    j.send(.@"settings.group.remove", {});
    try j.finishEmpty(.@"Op.SaveSettings");
    try expectEqual(0, (try pane(j)).groups.?.len);
    try expectEqual(null, (try pane(j)).selectedGroup);
    try expect(!try j.can(.@"settings.group.remove"));
}

test "the filter shows in each section the repositories it matches, and a section with none is not listed" {
    const j = try Journey.start(.{
        .repositories = kept,
        .repository_groups = &.{
            .{ .name = "Work", .repositories = &.{ tools, engine } },
            .{ .name = "Empty" },
        },
    });
    defer j.destroy();
    j.send(.@"repositoryList.open", {});
    // The repositories of a group in the order they are kept; the empty group has no section.
    try expectSections(j, &.{ .{ "Work", &.{ engine, tools } }, .{ "Other", &.{journey.demo} } });
    j.send(.@"repositoryList.filter", .{ .filter = "o" });
    try expectSections(j, &.{ .{ "Work", &.{tools} }, .{ "Other", &.{journey.demo} } });
    j.send(.@"repositoryList.filter", .{ .filter = "dem" });
    try expectSections(j, &.{.{ "Other", &.{journey.demo} }});
    j.send(.@"repositoryList.filter", .{ .filter = "eng" });
    try expectSections(j, &.{.{ "Work", &.{engine} }});
    j.send(.@"repositoryList.filter", .{ .filter = "xyz" });
    try expectSections(j, &.{});
    try expect((try j.modelOf(.RepositoryListFoldout)).noneFound);
}

test "a change of the groups that fails to save leaves those saved, the one selected among them" {
    const j = try Journey.start(.{
        .repositories = kept,
        .settings = .{ .pane = .repositories },
        .repository_groups = &.{.{ .name = "Work", .repositories = &.{engine} }},
    });
    defer j.destroy();
    try j.openSettings(.{});
    try expectEqual(0, (try pane(j)).selectedGroup.?);
    // A group added and not saved goes, and the selection with it.
    j.send(.@"settings.group.add", {});
    try expectEqual(1, (try pane(j)).selectedGroup.?);
    try j.fail(.@"Op.SaveSettings", .{ .name = .@"Git.Failed", .cause = "The disk is full." });
    try expectEqual(1, (try pane(j)).groups.?.len);
    try expectEqual(0, (try pane(j)).selectedGroup.?);
    try expectEqualStrings("Work", (try j.form(.AppSettingsDialog)).fields.groupName.?);
    try expectEqual(null, j.app.shared.pending_groups.get());
    // A move not saved leaves the repository where it was.
    j.send(.@"settings.repository.group", .{ .repository = tools, .group = 0 });
    try expectEqual(0, (try groupShown(j, tools)).?);
    try j.fail(.@"Op.SaveSettings", .{ .name = .@"Git.Failed", .cause = "The disk is full." });
    try expectEqual(null, try groupShown(j, tools));
    try expectEqual(null, j.app.shared.pending_groups.get());
}

test "Edit Groups… ends the list of repositories and opens the settings at the pane Repositories" {
    const j = try Journey.start(.{ .settings = .{ .pane = .git } });
    defer j.destroy();
    const repository = j.window.?;
    j.send(.@"repositoryList.open", {});
    try expect(try j.can(.@"repositoryList.editGroups"));
    j.send(.@"repositoryList.editGroups", {});
    try j.answer(.@"Op.ListPrograms", .{ .@"Git.CompareTools" = .{} });
    try j.answer(.@"Op.ListPrograms", .{ .@"External.Programs" = .{} });
    try expect(j.window.? != repository);
    try j.expectStack(&.{.AppSettingsDialog});
    try expectEqual(.repositories, (try pane(j)).pane.?);
    // The list closed in the repository's window.
    for (j.windows()) |w| if (w.id == repository) try expectEqual(1, w.stack.len);
}

test "a repository removed leaves its group, which stays" {
    const j = try Journey.start(.{
        .settings = .{ .prompts = .{ .removingRepositories = false } },
        .repository_groups = &.{.{ .name = "Work", .repositories = &.{journey.demo} }},
    });
    defer j.destroy();
    j.send(.@"repository.remove.open", {});
    _ = try j.step(.@"Op.RemoveRepository", .@"State.Forget");
    try j.answer(.@"Op.RemoveRepository", .{ .@"State.Forget" = {} });
    const groups = j.app.shared.groups.get().?;
    try expectEqual(1, groups.len);
    try expectEqualStrings("Work", groups[0].name);
    try expectEqual(0, groups[0].repositories.len);
}
