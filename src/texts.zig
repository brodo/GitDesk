//! The app's words that never change, the same on every platform: the
//! machine's `texts`, which the header exports as `GD_TEXT_<name>`. Words
//! with values in them are formatted by the app core (src/app/texts.zig), the
//! label of a field of a form is declared by its fields type (src/types.zig),
//! and the words of a platform stay in its shell.

// The onboarding.
pub const welcome_title = "Welcome to GitDesk";
pub const welcome_explanation = "Git puts a name and an email address on every commit you make.";
pub const name = "Name";
pub const email = "Email";
pub const finish = "Finish";
pub const quit = "Quit";

// The blank slate.
pub const no_repositories_title = "No repositories";
pub const no_repositories_explanation = "Add a repository from your disk to see its changes and commit them.";
pub const add_local_repository_ellipsis = "Add Local Repository\u{2026}";

// A start that failed.
pub const start_failed_title = "GitDesk couldn't start";
pub const try_again = "Try Again";

// Adding a local repository.
pub const add_local_repository = "Add Local Repository";
pub const local_path = "Local path";
pub const repository_path = "Repository path";
pub const add_repository = "Add Repository";

// The error dialog.
pub const error_title = "Error";
pub const open_in_terminal = "Open in Terminal";

// The changes view.
pub const commit_summary = "Summary (required)";
pub const commit_description = "Description";
pub const show_more_above = "Show more lines above";
pub const show_more_below = "Show more lines below";

// The tabs of the main window (`view.changes`, `view.history`).
pub const changes = "Changes";
pub const history = "History";

// The changes view: undoing the commit just made (`commit.undo`).
pub const undo = "Undo";

// Items of the menus that open a dialog.
pub const new_branch_ellipsis = "New Branch\u{2026}";
pub const discard_all_changes_ellipsis = "Discard All Changes\u{2026}";

// The banner of an operation that waits, or of conflicted files a command left.
pub const view_conflicts = "View Conflicts";

// The conflicts dialog. Its title, the count of the files, the items that take one side and its
// buttons name the operation and are its model's; undoing a choice is `undo`.
pub const open_in_command_line = "Open in command line";
pub const resolve_elsewhere = "Resolve the files with your tool of choice, or close this dialog to resolve them later.";

// The about dialog. The version is the core's, the one the macOS shell's Info.plist names.
pub const about_title = "About GitDesk";
pub const about_version = "Version 0.1";
pub const check_for_updates = "Check for Updates";

// The settings.
pub const grant_permission = "Grant permission";
pub const edit_git_config = "Edit your global Git config file";

// The menu of a changed file. The item that ignores its extension is the view model's.
pub const discard_changes = "Discard Changes\u{2026}";
pub const ignore_file = "Ignore File (Add to .gitignore)";
pub const open_in_editor = "Open in Editor";
pub const copy_path = "Copy File Path";
pub const copy_relative_path = "Copy Relative File Path";

// The diff settings. A layout's text is its case's (`Layout.text`).
pub const whitespace = "Whitespace";
pub const hide_whitespace = "Hide Whitespace";
pub const diff_display = "Diff display";
