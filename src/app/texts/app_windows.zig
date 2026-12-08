//! The words the models of the app's own windows carry: About's name and version, and the marks
//! of the settings' choices of a program.

const shipped = @import("gitdesk_machine").shipped;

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
