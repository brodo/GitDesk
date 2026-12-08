//! The patterns of the files a working tree stores with Git LFS, as its `.gitattributes` names
//! them, and whether Git LFS is missing where it is needed: read from the file itself, with no
//! git and no git-lfs.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const git = @import("git.zig");

/// The most of `.gitattributes` that is read.
const limit = 1024 * 1024;

/// The patterns the top `.gitattributes` of the working tree `tree` stores with Git LFS: of each
/// line whose attributes set `filter=lfs`, its pattern as it is written, in their order, each
/// once, as `git lfs track` lists them. None where the file is not there or can't be read.
pub fn read(io: Io, a: Allocator, tree: []const u8) Allocator.Error![]const []const u8 {
    const path = try std.fs.path.join(a, &.{ tree, ".gitattributes" });
    const text = Io.Dir.cwd().readFileAlloc(io, path, a, .limited(limit)) catch |e| switch (e) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return &.{},
    };
    return parse(a, text);
}

/// The patterns of `text`, a `.gitattributes`, that set `filter=lfs`, as `read` names them.
pub fn parse(a: Allocator, text: []const u8) Allocator.Error![]const []const u8 {
    var patterns: std.ArrayList([]const u8) = .empty;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        const pattern = patternOf(line) orelse continue;
        for (patterns.items) |seen| {
            if (std.mem.eql(u8, seen, pattern)) break;
        } else try patterns.append(a, pattern);
    }
    return patterns.items;
}

/// The pattern of `line`, a line of `.gitattributes`, where its attributes set `filter=lfs`; null
/// for any other line, a comment among them.
pub fn patternOf(line: []const u8) ?[]const u8 {
    var words = std.mem.tokenizeAny(u8, line, " \t\r");
    const pattern = words.next() orelse return null;
    if (pattern[0] == '#') return null;
    while (words.next()) |word| if (std.mem.eql(u8, word, "filter=lfs")) return pattern;
    return null;
}

/// Git LFS is missing where the working tree `tree` needs it: its `.gitattributes` stores files
/// with Git LFS, and the search path git runs with holds no `git-lfs`, which git starts as their
/// filter, and the hooks Git LFS installs start.
pub fn missingIn(io: Io, a: Allocator, g: *const git.Git, tree: []const u8) Allocator.Error!bool {
    if (try g.searched(io, a, program) != null) return false;
    return (try read(io, a, tree)).len != 0;
}

/// The program of Git LFS, as git starts it for `git lfs` and for the filters of its files.
pub const program = "git-lfs";

test "the patterns that set filter=lfs, as written, each once" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const text =
        \\# Git LFS
        \\*.psd filter=lfs diff=lfs merge=lfs -text
        \\*.txt text eol=lf
        \\we[[:space:]]ird\[1\].bin  filter=lfs diff=lfs merge=lfs -text
        \\
        \\*.psd filter=lfs diff=lfs merge=lfs -text
        \\*.zip -filter
        \\
    ;
    const found = try parse(arena.allocator(), text);
    try std.testing.expectEqual(2, found.len);
    try std.testing.expectEqualStrings("*.psd", found[0]);
    try std.testing.expectEqualStrings("we[[:space:]]ird\\[1\\].bin", found[1]);
}
