//! The area Files: the files of a commit as a tree, the content of one of them, and the commit
//! that last changed each of its lines, as `git blame` names it; the requests and results of the
//! effects that read them, and the models the window shows them in (docs/decisions.md).

const status = @import("status.zig");
const diff = @import("diff.zig");
const models = @import("models.zig");
const Author = status.Author;
const SyntaxSpan = diff.SyntaxSpan;

/// What `Git.Files` reads: the files of the commit `rev` names, `HEAD` or a sha.
pub const FilesRequest = struct {
    rev: []const u8,
};

/// What `Op.ShowFiles` reads: the tree of the commit `rev` names, and the file at `path` of it,
/// the one selected, where one is.
pub const FilesShown = struct {
    rev: []const u8,
    path: ?[]const u8 = null,
};

/// The files of a commit, every file of its tree with its path: those of every folder, as
/// `git ls-tree -r` lists them.
pub const FileTree = struct {
    /// What was asked for, as `FilesRequest.rev` names it.
    rev: []const u8,
    /// The sha of the commit `rev` named; null where HEAD has no commit, which has no files.
    commit: ?[]const u8 = null,
    /// Its files, by path, in git's order.
    entries: []const TreeEntry = &.{},
};

/// What a file of a tree is, as its mode says.
pub const TreeEntryKind = enum {
    file,
    executable,
    /// A symbolic link, whose content is the path it points to.
    link,
    /// A submodule: a commit of another repository, with no content here.
    submodule,
};

/// A file of a tree: its path from the top of the working tree, and what it is.
pub const TreeEntry = struct {
    path: []const u8,
    kind: TreeEntryKind = .file,
};

/// A file of a commit: what `Git.FileContent` and `Git.Blame` read.
pub const FileAt = struct {
    /// The commit, `HEAD` or a sha.
    rev: []const u8,
    path: []const u8,
};

/// What the content of a file is, as `Git.FileContent` read it.
pub const FileContentKind = enum {
    /// Lines of UTF-8 text.
    text,
    /// Not text: it holds a NUL in its first 8000 bytes, as git tells a binary, or is not UTF-8.
    binary,
    /// Longer than `file_limit`.
    tooLarge,
    /// The commit has no such file, or a submodule there, which has no content in the repository.
    missing,
};

/// How long a file's content is that the viewer shows: 1 MiB, the part of a file the diff colours
/// (`src/exec/diff_syntax.zig`).
pub const file_limit = 1024 * 1024;

/// A line of a file, without its line end, and the spans of its colours by its language.
pub const TextLine = struct {
    text: []const u8,
    syntax: []const SyntaxSpan = &.{},
};

/// The content of a file of a commit.
pub const FileContent = struct {
    /// What was asked for.
    rev: []const u8,
    path: []const u8,
    content: FileContentKind = .text,
    /// Its lines, of a text: none for an empty file.
    lines: []const TextLine = &.{},
};

/// A commit `git blame` names as the last to change lines of a file.
pub const BlameCommit = struct {
    sha: []const u8,
    summary: []const u8,
    /// Who wrote it and when; null where git gave no time.
    author: ?Author = null,
};

/// The commit that last changed each line of a file of a commit, as `git blame` names it.
pub const Blame = struct {
    /// What was asked for.
    rev: []const u8,
    path: []const u8,
    /// The commits named, each once.
    commits: []const BlameCommit = &.{},
    /// For each line of the file, the place in `commits` of the commit that last changed it.
    lines: []const u32 = &.{},
};

/// A row of the tree of files the area Files lists (list `fileTree`): a folder or a file, in the
/// order a list shows them, each folder before what it holds, its folders first, then its files,
/// each by name whatever the case of its letters.
pub const FileTreeRow = struct {
    /// Its path from the top of the working tree; a folder's without a slash at its end.
    path: []const u8,
    /// The last part of its path.
    name: []const u8,
    /// The place in the list of the folder that holds it; null at the top.
    parent: ?u32 = null,
    /// How many folders hold it: 0 at the top.
    depth: u32 = 0,
    /// A folder, which holds the rows after it of a greater depth; else a file of `kind`.
    folder: bool = false,
    kind: TreeEntryKind = .file,
};

/// A row of the file shown (list `fileLines`): its line, its colours, and beside it, in the gutter,
/// the commit that last changed it.
pub const FileLineRow = struct {
    /// Its number, the first being 1.
    line: u32,
    text: []const u8,
    syntax: []const SyntaxSpan = &.{},
    /// The commit that last changed it; null until the blame was read, and where it can't be.
    blame: ?BlameCell = null,
};

/// The gutter of a line: the commit that last changed it, which a click shows in the history
/// (`files.blame.select`). A run of lines of one commit says who and when on its first line, and
/// what on its second.
pub const BlameCell = struct {
    sha: []const u8,
    /// What the gutter says on this line: "Julian Dax · 3 days ago" on the first line of its run,
    /// "4e99f16 Fix the tree" on the second, nothing on the others.
    text: ?[]const u8 = null,
    /// The line is the first of its run: a rule over it parts it from the run before.
    starts: bool = false,
    /// The help of the gutter: the commit's short sha and summary, and who wrote it when, in full.
    help: []const u8,
};

/// The area Files: the tree of the files of HEAD's commit, or of a commit a commit's menu named,
/// and the file selected with its lines and the commit that last changed each (docs/decisions.md).
/// A row of the tree sends `files.file.select` with its path, and its menu `files.file.contextMenu`.
pub const FilesModel = struct {
    notice: ?models.Notice = null,
    chrome: models.Chrome,
    /// The commit the files are of, over the tree: "Files of 3e05b23 Add the app", beside the
    /// button that sends `files.end`; null while they are HEAD's.
    atCommit: ?[]const u8 = null,
    /// How many files the tree has, in words: "128 files"; "Loading…" while the first read runs.
    count: []const u8,
    /// How many rows the list `fileTree` has, its folders among them; null until the tree was read.
    rows: ?u32 = null,
    /// What the rows are, as a number: rows that are the same have the same key, so a shell that
    /// read them reads them again only where it changed.
    rowsKey: u64 = 0,
    /// The place in `fileTree` of the file selected; null while none is, or the tree lacks it.
    selectedRow: ?u32 = null,
    /// The file selected, or why none shows.
    file: FileArea = .nothingSelected,
};

/// What the detail of the area Files shows: the lines of the file selected, or why there are none.
pub const FileArea = union(enum) {
    /// No file is selected.
    nothingSelected,
    /// The file selected is read, and nothing of it shows yet.
    loading,
    /// The file selected, with its lines.
    lines: FileView,
    binary,
    tooLarge,
    /// The file has no lines.
    empty,
    /// The commit has no such file: a submodule, or one a read of the tree since left out.
    missing,

    /// What the detail says in place of the lines: nothing for `lines`.
    pub fn text(area: @import("std").meta.Tag(FileArea)) []const u8 {
        return switch (area) {
            .nothingSelected => "Select a file to see its lines",
            .loading => "Loading the file\u{2026}",
            .lines => "",
            .binary => "This is a binary file",
            .tooLarge => "This file is too large to show",
            .empty => "This file is empty",
            .missing => "This file has no content in the repository",
        };
    }
};

/// The file the area Files shows: its path, and its lines, which the list `fileLines` holds.
pub const FileView = struct {
    path: []const u8,
    /// The folder of its path, and its name, as a file row has them.
    folder: ?[]const u8 = null,
    name: []const u8,
    /// How many lines it has.
    lines: u32,
    /// What its rows are, as a number, as `FilesModel.rowsKey` is.
    rowsKey: u64,
    /// What the gutter says while it has no commits: "Loading the blame…" while it is read;
    /// null once it is, and where a failure left none.
    blameNote: ?[]const u8 = null,
};
