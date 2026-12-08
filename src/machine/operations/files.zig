//! The operations of the area Files: its tree read, and a file of it read with the commit that
//! last changed each of its lines (docs/decisions.md).

const uim = @import("uim");
const t = @import("../../types.zig");
const kept = @import("../kept.zig");

/// The operations of the area, those with effects keeping what `kept.Of` gives between their
/// steps.
pub const operations: []const uim.def.Operation = &.{
    // Show the area Files, its tree read again, and the file selected with it where one is; what was
    // read before shows until they arrive, but of another commit. The params name the commit a
    // commit's menu shows the files of.
    .{
        .name = .@"Op.ShowFiles",
        .then = .to(.FilesView),
        .mode = .concurrent,
        .params = t.MaybeSha,
        .request = t.FilesShown,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
        .effects = &.{ .@"Git.Files", .@"Git.FileContent", .@"Git.Blame" },
    },
    // Select a file of the tree: its content, coloured by its language, then the commit that last
    // changed each of its lines. One the tree doesn't hold selects nothing, and says nothing.
    .{
        .name = .@"Op.ShowFile",
        .then = .stay,
        .errors = &.{.{ .name = .@"Input.Invalid", .do = .stay, .quiet = true }},
        .mode = .concurrent,
        .request = t.FileAt,
        .keeps_of = kept.Of,
        .subject = true,
        .reads = true,
        .effects = &.{ .@"Git.FileContent", .@"Git.Blame" },
    },
};
