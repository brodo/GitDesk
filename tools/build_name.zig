//! gitdesk-build-name: prints, as a Zig file, the build GitDesk is made from: the commit
//! `git rev-parse --short HEAD` names, with `+changes` where `git status --porcelain` lists a
//! change, or none where git can't say, as outside a repository
//! ([ADR 0281](../docs/adr/0281-a-log-names-the-build-it-was-recorded-on.md)).
//!
//!     pub const build: ?[]const u8 = "69a82c9d+changes";
//!
//! `build.zig` runs it in the repository's folder at every build, and the core, the replay and
//! the simulation import what it prints as `gitdesk_build`: the first line of a log, and the head
//! of a history the simulator keeps, name it.

const std = @import("std");
const Allocator = std.mem.Allocator;

pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    const io = init.io;
    var buffer: [256]u8 = undefined;
    var out = std.Io.File.stdout().writer(io, &buffer);
    const w = &out.interface;
    if (try git(gpa, io, &.{ "git", "rev-parse", "--short", "HEAD" })) |commit| {
        defer gpa.free(commit);
        const status = try git(gpa, io, &.{ "git", "status", "--porcelain" });
        defer if (status) |text| gpa.free(text);
        const changes = if (status) |text| text.len != 0 else false;
        try w.print("pub const build: ?[]const u8 = \"{s}{s}\";\n", .{
            std.mem.trimEnd(u8, commit, "\r\n"),
            if (changes) "+changes" else "",
        });
    } else try w.writeAll("pub const build: ?[]const u8 = null;\n");
    try w.flush();
}

/// What git printed for `argv`, null where it could not be run or failed.
fn git(gpa: Allocator, io: std.Io, argv: []const []const u8) Allocator.Error!?[]u8 {
    const result = std.process.run(gpa, io, .{ .argv = argv }) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return null,
    };
    gpa.free(result.stderr);
    if (result.term == .exited and result.term.exited == 0) return result.stdout;
    gpa.free(result.stdout);
    return null;
}
