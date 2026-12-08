//! The words the models of the app's own windows carry: About's name and version, and the marks
//! of the settings' choices of a program and of a key that signs.

const std = @import("std");
const Allocator = std.mem.Allocator;
const must = @import("uim").must;
const shipped = @import("gitdesk_machine").shipped;
const t = @import("../../app.zig").t;
const SigningKey = t.SigningKey;
const SigningKeyId = t.SigningKeyId;

/// The app's name and its version, as `build.zig.zon` states it, which About shows
/// (`AboutModel`).
pub const about_name = "GitDesk";
pub const about_version = "Version " ++ shipped.version;

/// The first choice of the editor and of the terminal in the settings, and the mark of a program
/// the settings name that the shell didn't find (`FormDialogModel.editors`, `.terminals`,
/// docs/adr/index.md#0207).
pub const default_program = "Default";
/// The first choice of the diff tool and of the merge tool, which opens no file in one
/// (`FormDialogModel.diffTools`, `.mergeTools`, docs/decisions.md).
pub const no_tool = "None";
pub const program_not_found = "Not found";

/// The mark of a key that can sign, in the choices of the settings (`FormDialogModel.signingKeys`):
/// its kind and what tells it from the others, "GPG · 4AEE18F83AFDEB23", "SSH · ~/.ssh/id.pub",
/// and "SSH · Agent" for one the agent alone holds.
pub fn keyMark(a: Allocator, key: SigningKey) []const u8 {
    const detail = if (key.detail.len != 0) key.detail else "Agent";
    return must(a.print("{s} · {s}", .{ key.key.format.text(), detail }));
}

/// The name of a key the config names that none found is: an SSH key the config holds itself, by
/// its kind; any other by its id, as `user.signingKey` has it.
pub fn keyName(a: Allocator, key: SigningKeyId) []const u8 {
    if (std.mem.startsWith(u8, key.id, "key::")) return must(a.print("{s} key", .{key.format.text()}));
    return key.id;
}
