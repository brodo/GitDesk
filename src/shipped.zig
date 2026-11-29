//! What the app ships, which About shows: its version, and the files at the repository's root,
//! which the build hands the machine as modules of their own (`build.zig`).
//!
//! `RELEASE_NOTES.md` is Markdown: a title, then an entry for each version, the newest first,
//! headed `## <version>` as `build.zig.zon` states the version, with a line on the version and
//! a list of what it brings. `THIRD_PARTY_NOTICES.md` names everything the app ships, with its
//! copyright notice and its license. The shell shows both as plain text.

/// The version of the app, as `build.zig.zon` states it, which the build hands the machine as an
/// option.
pub const version = @import("gitdesk_options").version;
pub const release_notes = @embedFile("release_notes");
pub const third_party_notices = @embedFile("third_party_notices");
