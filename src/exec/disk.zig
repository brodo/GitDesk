//! Why the disk or the system refused what an executor did with a file or a folder, in words a
//! person reads: what a cause says after "can't be written, as" and the like, in place of the name
//! of the error.

const std = @import("std");

/// What was refused.
pub const Act = enum {
    /// A file read.
    read,
    /// A file written, made where it is missing.
    write,
    /// A folder made, with the folders on the way to it.
    make,
    /// git started in a folder.
    start,
    /// A folder watched for its changes.
    watch,
};

/// Why `act` failed, `e` being what it failed with. Null for an error that is no refusal of the
/// disk or the system, one of memory or a cancel, which the caller returns as it is.
pub fn why(e: anyerror, comptime act: Act) ?[]const u8 {
    return switch (e) {
        error.OutOfMemory, error.Canceled => null,
        error.AccessDenied, error.PermissionDenied => switch (act) {
            .read => "GitDesk may not read it",
            .write => "GitDesk may not write there",
            .make => "GitDesk may not make a folder there",
            .start, .watch => "GitDesk may not open that folder",
        },
        error.NoSpaceLeft => "the disk is full",
        error.DiskQuota => "the disk quota is used up",
        error.ReadOnlyFileSystem => "the disk is read-only",
        error.FileNotFound => switch (act) {
            .write, .make => "a folder on the way to it is missing",
            .read, .start, .watch => "it is missing",
        },
        error.NotDir, error.PathAlreadyExists => "a part of its path is a file, not a folder",
        error.IsDir => "it is a folder",
        error.NameTooLong => "its path is too long",
        error.SymLinkLoop => "its path has links that lead in a circle",
        error.FileTooBig, error.StreamTooLong => "it is too large",
        error.ProcessFdQuotaExceeded, error.SystemFdQuotaExceeded => "too many files are open",
        error.SystemResources => "the system is short of resources",
        error.FileBusy, error.DeviceBusy, error.LockViolation => "another program holds it",
        error.NoDevice => "its disk is not there",
        error.InputOutput => "the disk reported an error",
        else => switch (act) {
            .read => "the system didn't let GitDesk read it",
            .write => "the system didn't let GitDesk write it",
            .make => "the system didn't let GitDesk make it",
            .start => "the system didn't let GitDesk start git",
            .watch => "the system didn't let GitDesk watch it",
        },
    };
}

test "a refusal of the disk says why in words, and an error of memory or a cancel says nothing" {
    try std.testing.expectEqualStrings("GitDesk may not write there", why(error.AccessDenied, .write).?);
    try std.testing.expectEqualStrings("the disk is full", why(error.NoSpaceLeft, .write).?);
    try std.testing.expectEqualStrings("it is too large", why(error.StreamTooLong, .read).?);
    try std.testing.expectEqualStrings("the system didn't let GitDesk read it", why(error.Unexpected, .read).?);
    try std.testing.expectEqual(null, why(error.OutOfMemory, .write));
    try std.testing.expectEqual(null, why(error.Canceled, .read));
}

/// What an error that is none of the machine's says as the cause of `Internal`, in words, where no
/// executor expected it: an error of memory, or of what the system allows, or one GitDesk didn't
/// expect. Null for a cancel, which the host makes `Cancelled`.
pub fn unexpected(e: anyerror) ?[]const u8 {
    return switch (e) {
        error.Canceled => null,
        error.OutOfMemory => "GitDesk ran out of memory",
        error.SystemResources,
        error.ThreadQuotaExceeded,
        error.LockedMemoryLimitExceeded,
        => "the system is short of resources",
        error.ProcessFdQuotaExceeded, error.SystemFdQuotaExceeded => "too many files are open",
        else => "GitDesk met an error it didn't expect",
    };
}

test "an error no executor expected says what happened in words, and a cancel says nothing" {
    try std.testing.expectEqualStrings("GitDesk ran out of memory", unexpected(error.OutOfMemory).?);
    try std.testing.expectEqualStrings("too many files are open", unexpected(error.SystemFdQuotaExceeded).?);
    try std.testing.expectEqualStrings("GitDesk met an error it didn't expect", unexpected(error.Unexpected).?);
    try std.testing.expectEqual(null, unexpected(error.Canceled));
}
