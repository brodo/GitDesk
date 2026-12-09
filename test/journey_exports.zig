//! Journeys: a commit, a branch and a tag exported as a ZIP, and commits saved as a patch, each to
//! a file the person picks in the save panel, whose name the app core proposes.

const std = @import("std");
const journey = @import("journey.zig");
const Journey = journey.Journey;
const M = journey.M;
const t = journey.t;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const expectEqualDeep = std.testing.expectEqualDeep;

const sha_c = "cccccccccccccccccccccccccccccccccccccccc";
const sha_b = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";
const sha_m = "dddddddddddddddddddddddddddddddddddddddd";
const sha_a = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";

/// The history of `demo`: a commit tagged twice, a merge, and two commits under it.
const history: []const t.CommitInfo = &.{
    .{ .sha = sha_c, .summary = "Third", .pushed = true, .tags = &.{ "v2.0", "release/2" } },
    .{ .sha = sha_m, .summary = "Merge", .pushed = true, .tags = &.{}, .merge = true },
    .{ .sha = sha_b, .summary = "Second", .pushed = true, .tags = &.{} },
    .{ .sha = sha_a, .summary = "First", .pushed = true, .tags = &.{} },
};

fn inHistory() !*Journey {
    const j = try Journey.start(.{});
    errdefer j.destroy();
    j.notify(.{ .status = j.status(.{ .commits = history, .branches = &.{ "main", "feature/login" } }) });
    j.send(.@"area.select", .{ .area = .history });
    return j;
}

test "a commit's files are exported as a ZIP to the file the save panel picked, named by its short SHA" {
    const j = try inHistory();
    defer j.destroy();
    j.send(.@"commit.contextMenu", .{ .sha = sha_c });
    const menu = try j.modelOf(.CommitContextMenu);
    try expectEqual(2, menu.exportTags.len);
    try expectEqualStrings("Export v2.0 as ZIP\u{2026}", menu.exportTags[0].title);
    j.send(.@"commit.exportZip", {});
    const save = try j.step(.@"Op.ExportArchive", .@"External.SaveAs");
    try expectEqualDeep(t.SaveAs{
        .name = "demo-ccccccc.zip",
        .kind = .zip,
        .title = "Export as ZIP",
        .prompt = "Export",
    }, save);
    try j.answer(.@"Op.ExportArchive", .{ .@"External.SaveAs" = .{ .path = "/Users/ada/demo.zip" } });
    const archive = try j.step(.@"Op.ExportArchive", .@"Git.Archive");
    try expectEqualStrings(sha_c, archive.rev);
    try expectEqualStrings("/Users/ada/demo.zip", archive.path);
    try j.finishEmpty(.@"Op.ExportArchive");
    try j.expectStack(&.{.HistoryView});
}

test "a save panel cancelled writes nothing, shows no error and closes the menu" {
    const j = try inHistory();
    defer j.destroy();
    j.send(.@"commit.contextMenu", .{ .sha = sha_b });
    j.send(.@"commit.savePatch", {});
    _ = try j.step(.@"Op.SavePatch", .@"External.SaveAs");
    try j.fail(.@"Op.SavePatch", .{ .name = .Cancelled, .cause = "" });
    try j.expectStack(&.{.HistoryView});
    try expectEqual(null, try j.busy());
    // An export as ZIP too.
    j.send(.@"commit.contextMenu", .{ .sha = sha_b });
    j.send(.@"commit.exportZip", {});
    _ = try j.step(.@"Op.ExportArchive", .@"External.SaveAs");
    try j.fail(.@"Op.ExportArchive", .{ .name = .Cancelled, .cause = "" });
    try j.expectStack(&.{.HistoryView});
    try expectEqual(null, try j.busy());
}

test "a tag's and a branch's files are exported by their full refs, named by the ref" {
    const j = try inHistory();
    defer j.destroy();
    j.send(.@"commit.contextMenu", .{ .sha = sha_c });
    j.send(.@"tag.exportZip", .{ .tag = "release/2" });
    try expectEqualStrings("demo-release-2.zip", (try j.step(.@"Op.ExportArchive", .@"External.SaveAs")).name);
    try j.answer(.@"Op.ExportArchive", .{ .@"External.SaveAs" = .{ .path = "/tmp/r.zip" } });
    try expectEqualStrings("refs/tags/release/2", (try j.step(.@"Op.ExportArchive", .@"Git.Archive")).rev);
    try j.finishEmpty(.@"Op.ExportArchive");

    j.send(.@"branch.contextMenu", .{ .branch = "feature/login" });
    try j.expectView(.BranchContextMenu);
    j.send(.@"branch.exportZip", {});
    try expectEqualStrings("demo-feature-login.zip", (try j.step(.@"Op.ExportArchive", .@"External.SaveAs")).name);
    try j.answer(.@"Op.ExportArchive", .{ .@"External.SaveAs" = .{ .path = "/tmp/b.zip" } });
    try expectEqualStrings("refs/heads/feature/login", (try j.step(.@"Op.ExportArchive", .@"Git.Archive")).rev);
    try j.finishEmpty(.@"Op.ExportArchive");
}

test "the commits selected are saved as one patch, the oldest first, without the merge among them" {
    const j = try inHistory();
    defer j.destroy();
    // A merge has no Save as Patch.
    j.send(.@"commit.contextMenu", .{ .sha = sha_m });
    try expect(!try j.can(.@"commit.savePatch"));
    try expect(try j.can(.@"commit.exportZip"));
    j.send(.dismiss, {});
    // Nor has the menu bar's, with the merge selected.
    j.send(.@"commit.select", .{ .shas = &.{sha_m} });
    try expectEqual(.merge, (try j.withheld(.@"commit.savePatch")).?.reason.commitNotMerge);
    j.send(.@"commit.select", .{ .shas = &.{ sha_c, sha_m, sha_a } });
    j.send(.@"commit.contextMenu", .{ .sha = sha_a });
    j.send(.@"commit.savePatch", {});
    try expectEqualStrings("demo-aaaaaaa-ccccccc.patch", (try j.step(.@"Op.SavePatch", .@"External.SaveAs")).name);
    try j.answer(.@"Op.SavePatch", .{ .@"External.SaveAs" = .{ .path = "/tmp/p.patch" } });
    const patch = try j.step(.@"Op.SavePatch", .@"Git.FormatPatch");
    try expectEqualDeep(@as([]const []const u8, &.{ sha_a, sha_c }), patch.shas);
    try expectEqualStrings("/tmp/p.patch", patch.path);
    try j.finishEmpty(.@"Op.SavePatch");
    // A commit not among those selected is saved alone.
    j.send(.@"commit.contextMenu", .{ .sha = sha_b });
    j.send(.@"commit.savePatch", {});
    try expectEqualStrings("demo-bbbbbbb.patch", (try j.step(.@"Op.SavePatch", .@"External.SaveAs")).name);
}

test "a file that can't be written shows the error, titled by what failed" {
    const j = try inHistory();
    defer j.destroy();
    j.send(.@"commit.contextMenu", .{ .sha = sha_b });
    j.send(.@"commit.exportZip", {});
    try j.answer(.@"Op.ExportArchive", .{ .@"External.SaveAs" = .{ .path = "/nowhere/a.zip" } });
    _ = try j.step(.@"Op.ExportArchive", .@"Git.Archive");
    try j.fail(.@"Op.ExportArchive", .{ .name = .@"Git.Failed", .cause = "fatal: could not create archive file" });
    try j.expectView(.ErrorDialog);
    try expectEqualStrings("Couldn't Export the Files", (try j.modelOf(.ErrorDialog)).title);
}
