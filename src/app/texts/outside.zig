//! The words of what comes from outside GitDesk: a request of the command line tool, a folder the
//! Dock or `open` hands the app, and the link Install Command Line Tool… makes
//! (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).

const std = @import("std");
const Allocator = std.mem.Allocator;
const must = @import("uim").must;
const shortSha = @import("words.zig").shortSha;

/// The causes of a request the app core can't take, which the app's error shows.
pub const request_unread = "the request is none the command line tool sends";
pub const folder_not_absolute = "the folder is not named by its absolute path";
pub const no_command_line_tool = "GitDesk ships no command line tool";
pub const nothing_arrives = "no request from outside GitDesk waits to be shown in the window";

/// A branch the command line tool named that the repository `name` doesn't have.
pub fn noBranch(a: Allocator, branch: []const u8, name: []const u8) []const u8 {
    return must(a.print("There is no branch \"{s}\" in {s}.", .{ branch, name }));
}

/// A revision the command line tool named that names no commit of the repository `name`.
pub fn noCommit(a: Allocator, revision: []const u8, name: []const u8) []const u8 {
    return must(a.print("There is no commit \"{s}\" in {s}.", .{ revision, name }));
}

/// A commit no local branch holds, nor what is checked out.
pub fn noBranchHolds(a: Allocator, sha: []const u8) []const u8 {
    return must(a.print("No branch holds the commit {s}.", .{shortSha(sha)}));
}

/// A commit the pages of the history shown don't hold, though a branch of it does: the history
/// changed since the request was read.
pub fn notInHistory(a: Allocator, sha: []const u8) []const u8 {
    return must(a.print("The history doesn't hold the commit {s}.", .{shortSha(sha)}));
}

/// The title of the alert Install Command Line Tool… ends with.
pub fn toolTitle(installed: bool) []const u8 {
    return if (installed) "Command Line Tool Installed" else "Command Line Tool Not Installed";
}

/// What the alert says: the link made, or what was at its place and stays, a link to `links_to`
/// or, for null, a file.
pub fn toolMessage(a: Allocator, link: []const u8, installed: bool, links_to: ?[]const u8) []const u8 {
    const name = std.fs.path.basename(link);
    const folder = std.fs.path.dirname(link) orelse link;
    if (installed) return must(a.print("The command line tool \u{201c}{s}\u{201d} is installed in {s}.", .{
        name,
        folder,
    }));
    if (links_to) |target| return must(a.print(
        "{s} is a link to {s}, which is no GitDesk app. It is left as it is.",
        .{ link, target },
    ));
    return must(a.print("{s} is a file GitDesk didn't make. It is left as it is.", .{link}));
}
