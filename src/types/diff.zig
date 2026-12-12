//! Diffs: the diff a call reads and how much of its file it shows, its hunks and lines, the rows
//! a view lists of it in either layout, the text selected of it, how much of it the next commit
//! includes, and the params of the actions on it.

const std = @import("std");
const status = @import("status.zig");
const params = @import("params.zig");
const ChangedFile = status.ChangedFile;
const Path = params.Path;
const Shas = params.Shas;
const CompareTool = @import("settings.zig").CompareTool;
const SigningFormat = @import("settings.zig").SigningFormat;

/// Rows of the diff of a file, as the list `diffLines` has them: `from` to `to`, the first row of
/// the list being 1 (docs/adr/index.md#0112).
pub const LineRange = struct {
    path: []const u8,
    from: u32,
    to: u32,
};

/// Rows of the diff of a file of the commit `sha`, as `LineRange` has them.
pub const CommitLines = struct {
    sha: []const u8,
    path: []const u8,
    from: u32,
    to: u32,
};

/// The params of the menu of a diff's gutter: the rows it was opened on, and over the diff of a
/// commit that commit
/// (docs/adr/index.md#0166).
pub const GutterParams = struct {
    path: []const u8,
    from: u32,
    to: u32,
    sha: ?[]const u8 = null,
};

pub const Hunk = struct {
    path: []const u8,
    hunk: u32,
};

/// How much the next commit includes of the changes of a file, of the changed lines of a hunk, or
/// of a changed line: all of them, some, or none. A line is included or not, never `some`.
pub const Inclusion = enum {
    all,
    some,
    none,

    /// The help of the mark that shows it, in the gutter of a diff: what the mark says, and what a
    /// click on it does (docs/adr/index.md#0141).
    pub fn text(inclusion: Inclusion) []const u8 {
        return switch (inclusion) {
            .all => "Included in the next commit: click to leave it out",
            .some => "Partly included in the next commit: click to include all of it",
            .none => "Left out of the next commit: click to include it",
        };
    }
};

/// How a diff is drawn: its lines one under the other, the old file's beside the new file's, or
/// a changed line once with the words removed and added marked in it
/// (docs/adr/0289-the-diff-compares-by-words.md).
pub const Layout = enum {
    unified,
    split,
    words,

    /// The layout as a choice of the diff settings.
    pub fn text(layout: Layout) []const u8 {
        return switch (layout) {
            .unified => "Unified",
            .split => "Split",
            .words => "Words",
        };
    }
};

/// A layout the diff settings offer, and whether diffs are shown in it.
pub const LayoutChoice = struct {
    layout: Layout,
    selected: bool,
};

/// The view model of the diff settings: the layouts to choose from, and
/// whether white space is hidden.
pub const DiffSettingsModel = struct {
    /// Every layout, in the order they are offered; one is selected.
    layouts: []const LayoutChoice,
    hideWhitespace: bool,
};

/// The view model of the menu of a diff's gutter. Its item that discards the hunk is a text of the
/// machine (docs/adr/index.md#0141).
pub const DiffGutterMenuModel = struct {
    /// The item that discards the changed lines of the rows, which counts them: "Discard Line…",
    /// "Discard 3 Lines…". Null where the rows hold no changed line, such as a hunk's header, and
    /// the menu offers the hunk alone; and over the diff of a commit, which discards nothing.
    discardLines: ?[]const u8 = null,
};

pub const DiffLineKind = enum { context, added, removed };

/// A line of a hunk, without the sign in front of it.
pub const DiffLine = struct {
    kind: DiffLineKind,
    /// The number of the line in the old file; an added line has none.
    oldLine: ?u32 = null,
    /// The number of the line in the new file; a removed line has none.
    newLine: ?u32 = null,
    text: []const u8,
    /// The file ends with this line, and without a line break.
    noNewline: bool = false,
    /// The parts of its text that its language colours, in order and apart: those of the old
    /// file for a removed line, of the new file for an added one, and for a line of context of
    /// the old file, or of the new one where the diff only adds or hides white space. None where
    /// its file's language is not known, or the time to colour it ran out before it
    /// (docs/adr/0288-the-diff-is-coloured-by-its-language.md).
    syntax: []const SyntaxSpan = &.{},
};

/// A hunk of the diff of one file: where it starts in the old and the new
/// file, how many lines of each it holds, its lines, and whether it can still grow.
pub const DiffHunk = struct {
    /// The line that begins the hunk in a patch: `@@ -4,7 +4,8 @@ fn main()`.
    header: []const u8,
    oldStart: u32,
    oldLines: u32,
    newStart: u32,
    newLines: u32,
    lines: []const DiffLine,
    /// A line of the file right above the hunk is not shown: it is not at the first line, nor
    /// right under the hunk before it. False in the diff of a file that is new or deleted, which
    /// shows it whole.
    growsUp: bool = false,
    /// A line of the file right below the hunk is not shown: it is not at the last line, nor
    /// right above the hunk after it.
    growsDown: bool = false,
};

/// What a diff holds: the lines of a text file, the versions of an image, or none, because the
/// file is binary or its patch, or a version of its image, is longer than the executor reads.
/// What a diff of a file is of: lines of text, a binary file, an image, a patch longer than is
/// read, or a pointer of Git LFS, which git holds in place of a file Git LFS stores.
pub const DiffContent = enum { text, binary, image, tooLong, lfs };

/// The sizes of the files a diff of a pointer of Git LFS stands for, in bytes: the old file's,
/// null where the diff adds it, and the new file's, null where it deletes it.
pub const LfsSizes = struct {
    before: ?u64 = null,
    after: ?u64 = null,
};

/// A format of image whose diff shows the image, by the extension of its file, as GitHub Desktop
/// has them (`imageFileExtensions` of `app/src/lib/git/diff.ts`, docs/decisions.md).
pub const ImageFormat = enum { png, jpeg, gif, ico, webp, bmp, avif };

/// The width and the height of an image, in pixels.
pub const Pixels = struct {
    width: u32,
    height: u32,
};

/// A version of an image a diff shows: the old file's or the new file's.
pub const Image = struct {
    format: ImageFormat,
    /// The bytes of the file in base64, as a text of the C ABI holds them, and as GitHub Desktop
    /// hands an image to its view, in a data URL. A log holds none of it (`logged`).
    base64: []const u8,
    /// How many bytes the file has.
    bytes: u64,
    /// Its width and its height, as its header says them; null where the executor can't read them.
    pixels: ?Pixels = null,
    /// What its bytes are, as a number: the same for the same bytes, so a shell decodes an image
    /// it holds once.
    key: u64,

    /// The image as a log holds it: without its bytes, which nothing the app core decides reads.
    pub fn logged(image: Image) Image {
        var kept = image;
        kept.base64 = "";
        return kept;
    }
};

/// What a row of a diff is: the header of a hunk, a line of context, an added or a removed line,
/// or in the layout Words a changed line drawn once, with the words removed and added marked in
/// it (`DiffRow.words`).
pub const DiffRowKind = enum { hunk, context, added, removed, changed };

/// The controls a hunk's header has, which stand for the lines of the file hidden above the hunk,
/// or the row after the last hunk, as GitHub Desktop has them (`DiffHunkExpansionType`,
/// docs/decisions.md). A control that grows a hunk up names the row's hunk in `diff.expand`, one
/// that grows a hunk down names the hunk `above`. Their help is `expand_up`, `expand_down` and
/// `expand_all` of the texts.
pub const HunkExpansion = enum {
    /// No line of the file is hidden above the hunk, or the view expands nothing.
    none,
    /// The first hunk, under lines that are hidden: one control, which grows it up.
    up,
    /// The row after the last hunk, over lines that are hidden: one control, which grows the last
    /// hunk down.
    down,
    /// More lines than one expansion shows (`diffs.expand_step`) are hidden between the hunk above
    /// and this one: a control that grows the hunk above down, then one that grows this one up.
    both,
    /// As many lines as one expansion shows, or fewer, are hidden between the hunk above and this
    /// one: one control, which shows them all by growing this hunk up, and it joins the hunk above.
    short,
};

/// Bytes of a text, a line's of a diff or a field's, `start` to before `end`, each at the start
/// of a character.
pub const TextSpan = struct {
    start: u32,
    end: u32,
};

/// What a part of a line of code is, by its language: a case for each colour GitHub Desktop gives a
/// diff's text. The executors read it from a grammar's scopes, the innermost of a token's that
/// begins with a name of their table (`src/syntax/scopes.zig`), and an operator's by its text, a
/// word a keyword; a token of none, such as a variable, a symbol that is an operator or
/// punctuation, has no case
/// (docs/adr/0288-the-diff-is-coloured-by-its-language.md).
pub const SyntaxScope = enum {
    keyword,
    string,
    comment,
    type,
    function,
    constant,
    property,
    attribute,
    tag,
    link,
    heading,
    quote,
};

/// A part of a line of code that its language colours: its bytes, and what it is.
pub const SyntaxSpan = struct {
    span: TextSpan,
    scope: SyntaxScope,
};

/// Whether words a row of Words marks were removed or added, or are a line break that was removed,
/// which the row shows as a glyph of its own (`diffs.removed_line_break`), not as words of the old
/// line.
pub const WordKind = enum { removed, added, removedLineBreak };

/// Words of a row of Words that were removed or added: bytes of the row's text, and which. A line
/// break that was removed is the text "⏎" among the removed words, marked `removedLineBreak`
/// (docs/adr/0289-the-diff-compares-by-words.md).
pub const WordMark = struct {
    span: TextSpan,
    kind: WordKind,
};

/// Rows `from` to `to` of the list `diffLines`, the first being 1.
pub const RowSpan = struct {
    from: u32,
    to: u32,
};

/// A row of a diff as a view lists it: the header of a hunk, then its lines.
pub const DiffRow = struct {
    kind: DiffRowKind,
    /// The index of the hunk the row belongs to: what the controls that grow it up name in
    /// `diff.expand`.
    hunk: u32,
    /// The controls of a hunk's header, which show the lines of the file hidden above the hunk, or
    /// of the row after the last hunk, which show those below it. None on a line, and in the
    /// stash's view, which expands nothing (docs/adr/index.md#0102).
    expansion: HunkExpansion = .none,
    /// The hunk the control that grows a hunk down names in `diff.expand`: the hunk above the
    /// header, or the last hunk on the row after it. The row's own hunk where it has no such
    /// control.
    above: u32 = 0,
    /// Where the row is in the list `diffLines`, the first being 1: what `diff.line.toggleInclude`
    /// and the menu of the gutter name it by in the unified and the split layout (`LineRange`). A
    /// row of `diffWords` has its place in that list, which the text selected of it names
    /// (`DiffTextSelection`), and names rows of `diffLines` by `lines`.
    row: u32,
    /// The rows of `diffLines` a row of `diffWords` stands for, which a click in its gutter and its
    /// gutter's menu name (`LineRange`): those of its run of changed lines, from the first to the
    /// last, whose lines are next to each other there; a row's own of a line of context, of the
    /// header of a hunk, and of a run too long to compare, whose rows are those of the unified
    /// layout. Null in `diffLines` and `diffPairs`, whose rows name their own `row`
    /// (docs/adr/0289-the-diff-compares-by-words.md).
    lines: ?RowSpan = null,
    oldLine: ?u32 = null,
    newLine: ?u32 = null,
    /// The header of the hunk, or the line without its sign.
    text: []const u8,
    noNewline: bool = false,
    /// How much of the row the next commit includes: of an added or a removed line `all` or
    /// `none`, of the header of a hunk how many of its changed lines, and of a row of `diffWords`
    /// that stands for a run how many of the run's lines. Null for a line of context, and in a
    /// diff that is not of a change of the working tree.
    inclusion: ?Inclusion = null,
    /// A click in the gutter of the row includes or leaves out what it is: the line, with
    /// `diff.line.toggleInclude`, or the hunk, with `diff.hunk.toggleInclude`. False for a line
    /// of context, and wherever the diff's `selectable` is.
    toggles: bool = false,
    /// The part of an added or a removed line that differs from the line it stands beside in the
    /// split layout: what is left between the two lines' common start and common end. Only where
    /// the run of changed lines it is in removes as many lines as it adds, and both lines are
    /// shorter than `diffs.intraline_limit`, as in GitHub Desktop; null where the part is empty
    /// (docs/decisions.md). Null in the layout Words, whose rows mark `words`.
    changed: ?TextSpan = null,
    /// The words of a row of the kind `changed` that were removed and added, in the order of its
    /// text and apart; none on another row.
    words: []const WordMark = &.{},
    /// The part of the row's text the selection of the diff's text holds (`DiffTextSelection`):
    /// all of it where the selection runs on past the row both ways, which an empty line shows as
    /// an empty span. Null for a row the selection doesn't reach, or a line of the other side.
    selected: ?TextSpan = null,
    /// The parts of the line's text its language colours, its line's (`DiffLine.syntax`): a colour
    /// of the text, which `changed`, `words` and `selected` lie over. Those of a row of the kind
    /// `changed` are its removed words' of their old lines, and the rest of its added line's. None
    /// on the header of a hunk.
    syntax: []const SyntaxSpan,
};

/// A side of a diff: the old file's, its removed lines and those of context, or the new file's,
/// its added lines and those of context. The header of a hunk is of both.
pub const DiffSide = enum { old, new };

/// A place in the text of a diff: before the byte `offset` of the text of the row `row` of
/// `diffLines`, the first row being 1, at the start of a character.
pub const TextPlace = struct {
    row: u32,
    offset: u32,
};

/// Text of the diff shown, selected from `start` to before `end`, the rows between whole: of
/// every row in the unified layout, or of one side's in the split layout, as GitHub Desktop
/// selects within the column a selection starts in (docs/decisions.md). The rows are those of
/// `diffLines` in both; in the layout Words, which has no side, those of `diffWords`, their text
/// as drawn, removed words included. A match a search finds is text so too.
pub const DiffTextSelection = struct {
    /// The side whose lines the selection holds; null for every line.
    side: ?DiffSide = null,
    start: TextPlace,
    end: TextPlace,
};

/// The side the text of a diff is selected on, or its menu opened on: null in the unified layout.
pub const DiffTextSide = struct {
    side: ?DiffSide = null,
};

/// The rows of a diff: how many there are, and the first of them. The
/// list `diffLines` has them all, or `diffWords` those of the layout Words.
pub const DiffRows = struct {
    total: u32,
    items: []const DiffRow,
};

/// A row of the split layout: the header of a hunk across both sides, or a line of the old file
/// on the left beside a line of the new file on the right, each a row of `diffLines`. A line of
/// context stands on both sides. In a run of changed lines between two lines of context, the
/// first removed line stands beside the first added one, the second beside the second, and the
/// lines the longer side has more beside nothing, removed ones before added ones, as in GitHub
/// Desktop (docs/decisions.md).
pub const DiffPair = struct {
    /// The header of the hunk, which runs across both sides; null for a pair of lines.
    header: ?DiffRow = null,
    /// The line of the old file: removed, or of context. Null beside an added line that replaces
    /// none, and for a header.
    left: ?DiffRow = null,
    /// The line of the new file: added, or of context. Null beside a removed line that nothing
    /// replaces, and for a header.
    right: ?DiffRow = null,
};

/// The rows of the split layout: how many there are, and the first of them. The list
/// `diffPairs` has them all.
pub const DiffPairs = struct {
    total: u32,
    items: []const DiffPair,
};

/// A diff of a text file with lines, as a view shows it: of a change, of a file of the selected
/// commits or of a file of the stash.
pub const DiffView = struct {
    /// The file the diff is of, its folder and its name, as a file row has them.
    path: []const u8,
    folder: ?[]const u8 = null,
    name: []const u8,
    layout: Layout,
    /// The rows of the unified layout, which the actions on lines name in either layout.
    lines: DiffRows,
    /// The rows of the split layout: none while the layout is another.
    pairs: DiffPairs = .{ .total = 0, .items = &.{} },
    /// The rows of the layout Words: none while the layout is another. A line of context and the
    /// header of a hunk are a row each, as in the unified layout; a run of changed lines between
    /// two of context that removes lines and adds some is a row of the kind `changed` for each
    /// line it adds, the line's words with the removed words before its line break; a run that
    /// only adds or only removes is a row of its kind for each of its lines; a run with a side of
    /// `diffs.word_limit` bytes or more is not compared, and is the rows of the unified layout
    /// (docs/adr/0289-the-diff-compares-by-words.md).
    words: DiffRows = .{ .total = 0, .items = &.{} },
    /// The row after the last hunk, in any layout, where lines of the file below it are hidden:
    /// a row of the kind `hunk` without text, whose control grows the last hunk down (`down`). It
    /// is in no list, and no action on lines names it; its `row` is the one after the last of the
    /// list shown. Null where the last hunk reaches the end of the file, and where the view
    /// expands nothing.
    end: ?DiffRow = null,
    /// Its lines and hunks can be included in the next commit and left out one by one, and
    /// discarded from the gutter's menu: in the changes view, for a file that is new or modified
    /// and not conflicted, while no operation waits and white space is shown, and whose lines are
    /// all UTF-8 (docs/adr/index.md#0112,
    /// docs/adr/index.md#0150).
    selectable: bool = false,
    /// What the rows of `diffLines`, `diffPairs` and `diffWords` are made of, as a number: the
    /// same in two events of a window only where the rows of the three lists are the same, so a
    /// shell that holds the rows of one reads none of the others. Rows that are the same may have
    /// another one, where the diff was read again. It is made of the diff held and of what the
    /// rows say of it, the lines the next commit picks, the text selected and the list it names
    /// rows of, and whether lines toggle and hunks grow (`diffs.rowsKey`).
    rowsKey: u64,
};

/// How the diff of an image that changed sets the old image against the new one, as GitHub
/// Desktop's tabs of `ImageDiffType` do (docs/decisions.md).
pub const ImageCompare = enum {
    /// Side by side, each with its size.
    twoUp,
    /// One over the other, the new image from a slider's place to the right, the old one left of it.
    swipe,
    /// The new image over the old one, as opaque as a slider says.
    onionSkin,
    /// The difference of the two, which is black where they are the same.
    difference,

    /// Its name, as a tab over the images has it.
    pub fn text(compare: ImageCompare) []const u8 {
        return switch (compare) {
            .twoUp => "2-up",
            .swipe => "Swipe",
            .onionSkin => "Onion Skin",
            .difference => "Difference",
        };
    }
};

/// The payload of `diff.image.compare`: how the images are compared.
pub const ImageCompareChoice = struct {
    compare: ImageCompare,
};

/// How the size of an image changed, as the words under its two versions say it.
pub const SizeChange = enum { grew, shrank, same };

/// A version of an image, as the diff area shows it.
pub const ImageSide = struct {
    image: Image,
    /// Over it: "Deleted" for the old file's, "Added" for the new file's, as GitHub Desktop heads
    /// them.
    title: []const u8,
    /// Under it, its width, its height and its size: "W: 120px | H: 80px | Size: 4.2 KiB". Null
    /// where the images are compared otherwise than side by side, which shows none.
    caption: ?[]const u8 = null,
};

/// The diff of an image, as a view shows it: the old version, the new one, or both, compared as
/// `compare` says.
pub const ImageDiffView = struct {
    /// The file the diff is of, its folder and its name, as a file row has them.
    path: []const u8,
    folder: ?[]const u8 = null,
    name: []const u8,
    /// The old image; none where the diff adds it.
    previous: ?ImageSide = null,
    /// The new image; none where the diff deletes it.
    current: ?ImageSide = null,
    /// How the two are compared; null where there is one.
    compare: ?ImageCompare = null,
    /// What changed of the size, under the two side by side: "Diff: +1.5 KiB (150%)", or
    /// "Diff: No size difference". Null where they are not side by side.
    sizeChange: ?[]const u8 = null,
    /// Whether the size grew or shrank, which colours the words of `sizeChange`.
    sizeChanged: SizeChange = .same,
};

/// The diff of a file stored with Git LFS, which shows no lines: what it says in their place.
pub const LfsDiffView = struct {
    /// The words of `DiffArea.text`, and on a line of its own the file's size, or the old size and
    /// the new one: "Size: 4.2 MiB", "Size: 1.5 MiB → 4.2 MiB".
    text: []const u8,
};

/// What the diff area of the changes view, the history or the stash shows:
/// the rows of a diff, or why there are none.
pub const DiffArea = union(enum) {
    /// The working tree has no changes.
    noChanges,
    /// There are files to pick, and none of them is selected: of the changes,
    /// of the selected commits, or of the stash.
    nothingSelected,
    /// The diff of the selected file, with its rows.
    lines: DiffView,
    /// The diff of the selected file, an image, with its versions.
    image: ImageDiffView,
    /// The selected file is binary.
    binary,
    /// The selected file is stored with Git LFS: its diff is of the pointer git holds.
    lfs: LfsDiffView,
    /// The patch of the selected file is longer than the executor reads.
    tooLong,
    /// The diff of the selected file has no lines, such as an empty new file.
    noLinesChanged,
    /// White space is hidden, and the selected file changes nothing else.
    onlyWhitespace,
    /// The history has no commit selected.
    noCommitSelected,
    /// A call in flight reads the diff of the selected file, or the files of the selected
    /// commits, and nothing of them is shown yet.
    loading,

    /// What the diff area says in place of the rows: nothing for `lines`,
    /// which shows the rows.
    pub fn text(area: std.meta.Tag(DiffArea)) []const u8 {
        return switch (area) {
            .noChanges => "No local changes",
            .noCommitSelected => "No commit selected",
            .loading => "Loading the changes\u{2026}",
            .nothingSelected => "Select a file to see its changes",
            .lines, .image => "",
            .lfs => "This file is stored with Git LFS",
            .binary => "This is a binary file",
            .tooLong => "This diff is too long to show",
            .noLinesChanged => "No lines changed",
            .onlyWhitespace => "Only whitespace changes found",
        };
    }
};

pub const Direction = enum { up, down };

pub const ExpandDiff = struct {
    hunk: u32,
    direction: Direction,
};

pub const DiffLayout = struct {
    layout: Layout,
};

pub const DiscardParams = struct {
    path: ?[]const u8 = null,
    from: ?u32 = null,
    to: ?u32 = null,
    /// The whole hunk around the lines `from` to `to` is meant, not the lines alone.
    wholeHunk: ?bool = null,
};

/// The signature of a commit, as git checks it: `%G?`, with the signer, `%GS`, and the key, `%GK`,
/// each null where git names none (docs/decisions.md).
pub const Signature = struct {
    /// The commit signed.
    sha: []const u8,
    /// The kind of key it was made with, as the signature says.
    format: SigningFormat,
    check: SignatureCheck,
    signer: ?[]const u8 = null,
    key: ?[]const u8 = null,
};

/// What git says of a signature, a case per letter of `%G?` but `N`.
pub const SignatureCheck = enum {
    /// `G`: good, by a key that is trusted.
    good,
    /// `U`: good, by a key whose validity is unknown; of an SSH key, one the allowed signers don't
    /// name.
    untrusted,
    /// `X`: good, and expired.
    expired,
    /// `Y`: good, by a key that has expired.
    expiredKey,
    /// `R`: good, by a key that was revoked.
    revokedKey,
    /// `E`: it can't be checked, as the key is missing.
    missingKey,
    /// `B`: bad.
    bad,
    /// `N` of a commit that is signed: git checked nothing, as it checks no SSH signature without
    /// `gpg.ssh.allowedSignersFile`.
    unchecked,
};

/// A file of the selected commits.
pub const CommitsFile = struct {
    shas: []const []const u8,
    path: []const u8,
};

/// Whose diff: a file of the working tree, a file of the selected commits,
/// the selected commits with all their files, or a file of the stash.
pub const DiffOf = union(enum) {
    working: Path,
    commit: CommitsFile,
    commits: Shas,
    stash: Path,

    /// The file the diff is of; null for the diff of commits with all their files.
    pub fn path(of: DiffOf) ?[]const u8 {
        return switch (of) {
            .working, .stash => |file| file.path,
            .commit => |file| file.path,
            .commits => null,
        };
    }
};

/// A file compared in the diff tool the settings name, one GitDesk knows by its id or one the
/// person added by its command: a change of the working tree, against the last commit, or a file of
/// the commits selected, from before the oldest to the newest, as the diff of each shows it
/// (docs/decisions.md, docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md).
pub const DiffToolRequest = struct {
    tool: CompareTool,
    of: DiffToolOf,
};

/// What a diff tool compares: the cases of `DiffOf` that are of one file and of no stash.
pub const DiffToolOf = union(enum) {
    working: Path,
    commit: CommitsFile,

    pub fn path(of: DiffToolOf) []const u8 {
        return switch (of) {
            .working => |file| file.path,
            .commit => |file| file.path,
        };
    }
};

/// A diff that shows more of its file than the context around its changes.
pub const ExpandedDiff = struct {
    of: DiffOf,
    /// The lines of the new file to show beside the changes and the context around them.
    shown: []const LineSpan,
};

/// The diff to read and how much of its file it shows.
pub const DiffExtent = union(enum) {
    /// The changes and the context around them.
    plain: DiffOf,
    /// The changes, the context around them, and more lines of the file.
    expanded: ExpandedDiff,
    /// The whole file.
    wholeFile: DiffOf,
};

/// The diff to read, how much of its file it shows, and whether it hides white space.
pub const DiffRequest = struct {
    extent: DiffExtent,
    /// A change of white space alone is no change, as `git diff -w` reads it: a line whose white
    /// space alone changed is a line of context, as the new file has it
    /// (docs/decisions.md, "Hide Whitespace").
    hideWhitespace: bool = false,

    /// Whose diff it is.
    pub fn of(request: DiffRequest) DiffOf {
        return switch (request.extent) {
            .plain, .wholeFile => |diff| diff,
            .expanded => |diff| diff.of,
        };
    }
};

/// The lines `from` to `to` of a file, counted from 1.
pub const LineSpan = struct {
    from: u32,
    to: u32,
};

/// The diff of one file. A diff of commits without a file has no hunks.
pub const LoadedDiff = struct {
    path: ?[]const u8 = null,
    content: DiffContent = .text,
    hunks: []const DiffHunk = &.{},
    /// The files a diff of commits without a file changes, in the order git lists them; empty for
    /// the diff of a file.
    files: []const ChangedFile = &.{},
    /// A line of it is not UTF-8: its text has U+FFFD in place of the bytes that are not, so its
    /// lines are no patch git applies, and none of them can be picked
    /// (docs/adr/index.md#0150).
    notUtf8: bool = false,
    /// It was read hiding white space, and the file changes nothing but white space: it has no
    /// hunks (docs/decisions.md, "Hide Whitespace").
    onlyWhitespace: bool = false,
    /// The versions of the image of a diff of the content `image`: the old file's, none where the
    /// diff adds it, and the new file's, none where it deletes it. One of them at least.
    oldImage: ?Image = null,
    newImage: ?Image = null,
    /// Of the diff of one commit without a file, the commit's signature, as git checks it; null
    /// for a commit that is not signed, and for any other diff.
    signature: ?Signature = null,
    /// The sizes of the files of a diff of the content `lfs`, which has no hunks.
    lfsSizes: LfsSizes = .{},

    /// A line of the file is not shown: a hunk can still grow up or down.
    pub fn canExpand(diff: LoadedDiff) bool {
        for (diff.hunks) |hunk| if (hunk.growsUp or hunk.growsDown) return true;
        return false;
    }
};

pub const SaveDiffSettingsParams = struct {
    layout: ?Layout = null,
};
