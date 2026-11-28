//! The executors of tags: tagging a commit, and deleting tags. Each runs in
//! the working tree of the call's subject and fails with what git said: a name
//! that is taken or that git doesn't allow, a commit or a tag that is not
//! there. A name is given to git after `--end-of-options`, so none is read as
//! an option.

const std = @import("std");
const shared = @import("shared.zig");
const Work = @import("work.zig").Work;
const t = shared.t;

/// Tags the commit `request.sha` as `request.name`. The tag is annotated, with
/// an empty message, so that a push takes it along with the commits of its
/// branch (`git push --follow-tags`).
pub fn create(work: *Work, request: t.TagRequest) !void {
    try work.inSubject();
    _ = try work.run.out(&.{ "tag", "--annotate", "--message=", "--end-of-options", request.name, request.sha });
}

/// Deletes the tags `request.tags` of the repository; the remote keeps its
/// own. A tag that is not there makes it fail, once the others are deleted.
pub fn delete(work: *Work, request: t.Tags) !void {
    try work.inSubject();
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(work.arena, &.{ "tag", "--delete", "--end-of-options" });
    try args.appendSlice(work.arena, request.tags);
    _ = try work.run.out(args.items);
}
