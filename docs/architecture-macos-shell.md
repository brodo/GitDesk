# 6.6 The macOS shell

Section 6.6 of [GitDesk's architecture](architecture.md), under
[section 6, Threads, the core actor and the C ABI](architecture-core-abi.md).

Why: [ADR 0045](adr/index.md#0045).

## Build and files

- **Build.** `shells/macos` is a Swift package. Its target `CGitDesk` is a module map for
  `CGitDesk.h`, which includes `gitdesk.h`, and the app links `libgitdesk.a`, both where
  `zig build` installed them, as a shell's build finds the core
  ([section 6](architecture-core-abi.md)): `build.zig` passes `shells/macos/build.sh` the paths
  of the library, the header's folder, the askpass helper and the command line tool, and
  `build.sh` hands the first two
  to `Package.swift` as `GITDESK_CORE_LIBRARY` and `GITDESK_CORE_INCLUDE`, which are `zig-out`'s
  where they are not set, as when an editor reads the package. `zig build shell`
  builds both and wraps the app as `shells/macos/.build/GitDesk.app`, with
  `THIRD_PARTY_NOTICES.md` among its resources, `Contents/Resources/THIRD_PARTY_NOTICES.md`,
  which names with its license each part of the app GitDesk didn't write: Zig's standard library
  and compiler-rt, what they ported from musl and LLVM, and nightwatch
  ([ADR 0155](adr/index.md#0155)); the smoke test checks the bundle has it as the repository
  does. The app ships no git, and links macOS's frameworks and Swift runtime. Its
  icon is drawn in layers, the desk, the sheet and the branch, in the Icon Composer document
  `shells/macos/GitDesk.icon`; `shells/macos/icon.sh` compiles it with Xcode's `actool` into
  `Assets.car`, the layers macOS draws as glass, dark and tinted, which `CFBundleIconName` names,
  and `GitDesk.icns`, flat images of them, and both are kept in the repository, so a build needs
  no Xcode for them. The icons of the sidebar that are GitDesk's own are the SVGs of
  `shells/macos/Icons`, copied to `Contents/Resources`, where `NSImage(named:)` finds them
  ([the conventions](ux/macos-conventions.md#icons)). It has the askpass
  helper `zig build` builds as `Contents/Helpers/gitdesk-askpass`, where a bundle keeps a
  helper tool, and the command line tool as `Contents/Helpers/gitdesk`
  ([ADR 0294](adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md)), beside the app's
  executable in `Contents/MacOS` and signed as it is, ad hoc by the linker
  ([ADR 0252](adr/0252-git-asks-for-credentials-in-a-dialog.md)); Git LFS as
  `Contents/Helpers/lfs/git-lfs`, the releases of Git LFS for arm64 and for x86_64, which
  `build.zig.zon` names by their URLs and hashes, made one program by `lipo` after `build.zig`
  checks that GitHub signed each, and signed so; the shell appends that folder to the `PATH` it
  passes the core, so git runs a Git LFS of the person's first, and the app's where they have none
  ([ADR 0301](adr/0301-git-lfs-is-shipped-with-the-app.md)); and its
  `Info.plist`'s `CFBundleShortVersionString` written from the version `build.zig.zon` states,
  which `build.zig` passes to `shells/macos/build.sh`; `zig build run` runs it. Swift builds
  the shell as Zig builds the core: for debugging, or with `-Doptimize=ReleaseSafe` as a
  release on a core with Zig's safety checks, which is the app that ships. `build.zig` builds
  no core without them
  ([ADR 0242](adr/0242-the-core-asserts-what-must-hold-where-it-holds.md)). The app is built
  for macOS 26, whatever newer system it is built on: `Package.swift` names it as the
  deployment target, `build.zig` as the least system of the core's and the helper's target, and
  `build.sh` as the bundle's `LSMinimumSystemVersion`. It is built for the processor of the Mac
  it is built on, and what ships is built on Apple silicon. `zig build install-app` builds the
  app as it ships, running itself again with `-Doptimize=ReleaseSafe` where it was given
  another, and puts it in the user's `~/Applications`, which `build.zig` reads from `HOME` and
  which is made where it is missing: a `GitDesk.app` there is removed whole and the bundle
  copied by `ditto`, its executable and helper keeping the signatures the linker gave them.
- **Files.** The Swift files of `shells/macos/Sources/GitDesk`, by area:
  - the app and the core: `main.swift` (the app's delegate), `Bridge.swift` (the session, its
    inbox and the messages it sends), `Values.swift` (what the core hands the shell and how a
    view reads it), `Effects.swift` (the shell effects), `AppError.swift` (the app's error) and
    `UIScript.swift` (the script that drives the app for the smoke test)
  - the windows: `Windows.swift` (a window per window of the event), `Shell.swift` (a window of a
    repository, its sheets and menus), `Window.swift` (its sidebar, list and detail),
    `Toolbar.swift`, `Settings.swift` (the settings' window) and `Shortcuts.swift` (the window
    Keyboard Shortcuts)
  - the sidebar: `Sidebar.swift` and `SidebarCells.swift`
  - the main views: `Screens.swift` (the onboarding, the blank slate, a start that failed, a
    repository that can't be found), `ChangesScreen.swift`, `HistoryScreen.swift` with
    `CommitCell.swift` (a commit's row and its part of the graph, `GraphView`),
    `CommitDetails.swift`, `Compare.swift` (the comparison, whose button the toolbar's center holds) and
    `MovedCommits.swift`,
    `StashScreen.swift`, `CommittedFiles.swift`, the files of a commit or of the stash, and
    `IssuesScreen.swift` with `IssueDetail.swift` and `IssuesBoard.swift`, the area Issues as a
    list or a board, and `RichTextEditor.swift`
    with `RichDocument.swift`, the rich text editor of an issue's text and the mapping of its
    document to an attributed string, `RichTextReader.swift`, the same text read,
    `ReferenceChip.swift`, a reference of it, or of a commit's message, drawn as a chip,
    `RichTable.swift`, a table of it drawn as a grid, and `RichTableEdit.swift`, the grid edited,
    and
    `FilesScreen.swift`, the
    area Files: the tree of a commit's files and the lines of one beside their commits, with
    `FileLines.swift`, the lines' text view, a line to a row (`RowLayout`), which selects, copies
    and finds as a text view does, and its gutter of the commits and the numbers, the ruler of its
    scroll view, whose cells are placed beside the lines in sight
  - the diff: `Diff.swift` (its pane), `DiffSides.swift` (a side, its scroll view and find bar),
    `DiffLines.swift` (the text, its selection and the gestures of its gutters), `DiffText.swift`
    (the rows read), `DiffSyntax.swift` (the colours of a language's scopes) and
    `DiffGutter.swift`
  - the dialogs and menus: `Sheets.swift` (the dialogs), `ColumnsSheet.swift` (the sheet Edit
    Columns of the board), `Forms.swift` (the fields of a form),
    `Menus.swift` (the menus and the menu bar), `Controls.swift` (small controls the views
    share) and `Placeholders.swift` (a placeholder of a text drawn as a pill)

## The bridge, threads and actors

- **A core that ends.** The core runs in the shell's process. Where an assertion of it fails,
  it writes what failed and where to the standard error and aborts, and the process ends with
  it: the shell does nothing more, and macOS writes its crash report. The app starts again on
  its saved state.
- **Bridge.** `Bridge.swift` owns the `gd_core`. It fills `gd_settings` from
  `ProcessInfo.processInfo.environment`: the folder `GITDESK_STATE_DIR` names, if that is set,
  else `GitDesk` in the user's Application Support folder; the first executable `git` in an
  absolute folder of its `PATH`, else `/usr/bin/git`; and `PATH`, `HOME`, `USER`, `TMPDIR`,
  `SSH_AUTH_SOCK`, `XDG_CONFIG_HOME` and `GIT_CONFIG_NOSYSTEM` for git, each left out if it is
  not set ([ADR 0250](adr/0250-a-setting-turns-gits-system-config-off.md)). It names the
  askpass helper of the bundle by its absolute path, `askpass`, and none where the file isn't
  there, as for the executable run outside the bundle, where git asks nothing
  ([ADR 0252](adr/0252-git-asks-for-credentials-in-a-dialog.md)). It names the command line
  tool of the bundle the same way, `commandLineTool.tool`, with the link to make,
  `GITDESK_COMMAND_LINE_LINK` for a test, else `/usr/local/bin/gitdesk`. It passes the time it makes
  the core at, `started`, from `Date().timeIntervalSince1970` in whole milliseconds, and the
  system's time zone, `utcOffset`, from `TimeZone.current.secondsFromGMT()`
  ([ADR 0272](adr/0272-the-shell-passes-the-time-and-a-new-license-names-this-year.md)). Of `can` it names
  `chooseProgram`, the chooser of the program a folder opens with, its one case. It passes
  the session's inbox (`Inbox`) as the context of the callbacks with `gd_start`; the core holds
  it, and it the session, until `gd_destroy`.
  It passes no stop of an effect: none of its effects can be cancelled or replaced, and none of
  the platform's calls can be stopped, so it runs each to its end
  ([ADR 0212](adr/index.md#0212)).
  Each callback puts its event or effect into an
  object of `Values.swift` that owns it and releases it in `deinit`, and queues the object in
  the inbox for the main thread; of the `shown` events that wait, the newest is kept. The views read the C
  structs through the header's typed functions (`gd_shown_ChangesView`, `gd_form_…`) for as
  long as they keep the event. The session (`Session`) owns the core; a `Core` sends the messages
  of one window, with the revision of the event that window rendered last, or of the app with
  none, and every message is a typed `gd_send_<action>` or `gd_edit_<Form>_<field>` to its window
  with that revision
  ([ADR 0216](adr/index.md#0216),
  [ADR 0236](adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md)).
  The views read the window, `gd_shown_<View>(window)` and `gd_form_<Form>(window)`, and the
  overlay the call it waits for, `gd_blocking(event, window)`.
  `gd_slice` is called on the main thread, and a range is kept like an event.
- **Threads and actors.** The shell is built in Swift 6 language mode (`Package.swift`), so the
  compiler checks its use of the main actor and its data races, and fails on either. What draws, sends or keeps
  the state of a window is the main actor's: the views and their controllers, the windows, the
  menus, the effects, the UI script, the `Session` and each `Core`, and the protocols a view
  conforms to (`Screen`, `Sheet`, `PopoverContent`, `WindowShell`). Two types are used on the
  core thread, each `Sendable` and under a lock of its own: the session's `Inbox`, whose
  callbacks queue each event and effect and hand them to the main queue in the order they came,
  the one place a value crosses from the core thread to the main thread; and `LogFile`, which
  appends each line of a recorded session's log there and is closed from the main thread. What
  crosses is a `Delivery`, an `Event` or an `Effect`: the object that owns what the callback was
  handed, `Sendable` unchecked in that one place on a rule of the C ABI, that it is one
  allocation the core no longer touches, released once from any thread
  ([uim's docs/shells.md](https://github.com/brodo/uim/blob/main/docs/shells.md), section 15).
  A `Shown`, a `ListRange` and the C
  pointers into them are not `Sendable`, and stay on the main thread. What runs off it is
  handed values alone: the Trash is asked on a task of its own with the folder's path, and
  `NSWorkspace` opens on its own; each effect's outcome is reported back on the main actor. A
  block the main run loop runs, as a menu opened from it, runs on the main actor
  (`RunLoop.performOnMain`), and so does an observer on the main queue.

## Views

- **Views.** `Shell.swift` shows the main view at the bottom of the last event's stack, a list
  and a detail beside the sidebar of the repository's areas, or the whole window where no
  repository is open (`Window.swift`,
  [ADR 0213](adr/index.md#0213)). In the sidebar (`Sidebar.swift`), the groups Pinned, Branches
  and Remote Branches draw the rows of `Sidebar.pinnedBranches`, `Sidebar.branches` and
  `Sidebar.remoteBranches`, an item made once per row's id, which no two groups share; a row
  of a remote's branch, which carries its `remote`, sends `remoteBranch.show`, `.checkout` and
  `.contextMenu` where a local branch's sends `branch.*`; a local branch's marks "Fully merged",
  "Stale" and "Behind parent" are the row's `merged`, `stale` and `behindParent`, in the core's
  words (`GD_TEXT_fully_merged`, `GD_TEXT_stale`, `GD_TEXT_behind_parent`). The review of the
  branches (`BranchesReviewSheet` of `Sheets.swift`) draws `BranchesReviewModel`: a box per
  row, which sends `branchesReview.toggle` with its branch and shows what the core says is
  picked. The submenu Parent Branch of a local branch's menu draws `BranchMenuModel.parents`, and
  Branch › Parent Branch the main view's `Chrome.parentBranches`, made again where they changed:
  each item sends `branch.parent.set` with the branch and the parent it carries (`ParentPick`).
  Restack of the branch's menu, of Branch and of the bar of the history, which draws
  `HistoryModel.behindParent`, sends `branch.restack`, which acts on the branch of the menu
  while it is open and on the current branch otherwise. The history's bar of one person's
  commits draws `HistoryModel.authorFilter` beside Show Everyone's Commits, which sends
  `history.author.clear`, as View's item of the same title does; a commit's menu ends with
  `CommitMenuModel.authorCommits`, whose item sends the history's `history.author` with its
  `author`, the action of the view under the menu, which the core closes first. Branch › Git-Flow sends
  `gitflow.setup.open`, `gitflow.edit.open` and `gitflow.start.open` with the kind of each Start,
  each item enabled as the core offers it, and `gitflow.finish.open` from its Finish, titled by
  `Chrome.gitFlowFinish`, and from a branch's menu where `BranchMenuModel.gitFlowFinish` names
  one; the sheets of the setup, of a Start and of a Finish are forms (`Forms.swift`), the name of
  a Start after `FormDialogModel.namePrefix`, the tag's fields of a Finish shown while
  `FormDialogModel.finishTags` is true. The sidebar reads the
  rows of its groups,
  and draws its rows again, only where the model's `Sidebar.rowsKey` differs from that of the rows
  drawn; it reads the areas, which are few, in every event, as which one is selected is not in the
  key. The history reads its commits past the
  first page with `gd_slice`, a range of 200 at a time, and keeps the ranges read and the rows
  drawn while the model's `CommitList.rowsKey` is that of the rows drawn; it differs where a row
  may have changed: a commit selected, a page loaded, other commits read, a tag that waits for
  the push, a minute passed.
  The details of the commit selected draw its description in a box of eight lines that scrolls,
  or whole where the model's `toggle` says it is expanded, with a disclosure button beside it
  while the model has `toggle`, which sends `commitDescription.toggle`
  ([conventions](ux/macos-conventions.md#disclosure-buttons)). The shell measures the
  description collapsed, at the width it draws it, as it lays it out and as that width changes,
  and sends `commitDescription.measured` with whether it is longer than its box where the model
  says otherwise: the one measure of its layout it reports, since the button shows by it.
  Commits dragged from the history carry
  their shas on the pasteboard (`HistoryScreen.commitType`) with whether each can be written
  again, which the list's own drop reads; a local branch's row takes them and sends `commit.drag`
  with the branch as its drop target. While commits are moved by the keyboard, the history draws
  the place of the model's `moving` as the table's drop line would be drawn there, a copy
  (`PlaceLine`), as the table draws its own only under a drag, and over the list, just under the
  line, the rows of `moving.shas` lifted (`CarriedRows`): the `draggingImageComponents` of a
  `CommitCell` of each row, the cells the table would drag, on a backing of the list's color
  shaped as a row's selection, with a shadow and the count's badge for several, made again in
  another appearance or width and kept at the line as the list scrolls
  ([conventions](ux/macos-conventions.md#a-drop-within-a-list)).
  The remotes and folders open in the sidebar's trees are kept in the user
  defaults, `sidebar.folders.<path>`, by the path of the repository the model's `chrome.sidebar.repository`
  names, so that each repository opens with those it had, and not at all under a UI script
  ([ADR 0215](adr/index.md#0215), [ADR 0154](adr/index.md#0154)). They are kept by the
  sidebar, not by `NSOutlineView.autosaveExpandedItems`, which keeps one set for the outline and
  restores it as it reloads, beside the remotes and folders the sidebar opens itself for the
  branch checked out or selected. The groups the user closed by their headers' disclosure
  control are the sidebar's too, kept so in `sidebar.groups.<path>` by the group's name; the
  core lists a group's rows whether it is open or not. In a driven session a group, a remote and a
  folder open and close at once, without the animation that slides the rows under them, which
  after a click of the driver can leave those rows where they were, over the rows added. The
  group Milestones, under the areas,
  draws the rows of `Sidebar.milestones`, which it reads in every event as it reads the areas,
  each with the milestone's `progress` as its badge; a click on one sends `milestone.select`
  with its id, and the one the model marks `selected` is selected in place of the row Issues.
  The area Issues (`IssuesScreen.swift`, `IssueDetail.swift`,
  [ADR 0286](adr/0286-issues-are-an-area-of-the-window.md)) draws the `IssuesModel`: its search
  field sends `issues.search` as the changes' filter sends its text, Open and Closed, a segmented
  control of `IssueState.text`, `issues.state`, and the pop-up of the labels, "All Labels"
  (`GD_TEXT_all_labels`) then the model's `labels`, `issues.label` with the place of the label
  picked, or none. Its rows are an outline built from each row's `parent`, a row that is a
  `folder` expandable, and are drawn again only where what they show differs from the rows drawn,
  as the shell compares them; the parents open are the shell's, kept by the issue's id in
  `issues.folders.<path>` as the sidebar keeps its folders, and the parents of the issue selected
  open as it is newly selected. Open and Closed have `gd_IssueState_help` as their segments' help.
  The search, the filter, the header and the status lines are an `IssuesFilter`, one over the
  list and one over the board, each drawn from every event. List | Board, the toolbar's
  `IssuesLayoutControl` in its center while the area is shown, and View's Show as List and Show
  as Board, checked by `IssuesModel.layout`, send `issues.layout`. On the board
  (`IssuesBoard.swift`) the screen's content is `ScreenContent.wide`, one pane beside the sidebar
  that `WindowContent` puts in place of the list and the detail, the window putting a main view's
  content again whenever its views change; the pane (`IssueBoardPane`) is a split view of the
  board and, while `IssuesModel.issue` is there, the same `IssueDetailView`, moved into it. The
  columns (`BoardColumnView`) draw `IssuesModel.columns` again where they differ, keeping a card's
  view (`BoardCardView`) by its issue's id; a click on a card or an arrow key of the board's view
  (`BoardDocument`), which takes the focus, sends `issue.select`. A card's labels, ids and count
  are the row's pieces (`IssueMarks`). A card is the source of a drag (`NSDraggingSource`, within
  the app alone, a move) once the pointer moved three points from its press, carrying its image
  drawn as a card not selected and its issue's id in `IssueBoard.cardType`; each column is a
  destination of that type, which takes a card of its own board only. Where a card lands is read
  from the model's fields alone (`CardPlaces`: `takesCards`, `staysOpen`, `staysDone` and the
  card's own place), and the column draws a `DropLine` there while the drag is over it, scrolling
  near its top and bottom, the board sideways near its edges; the drop sends `issue.move` with the
  column's place and the card it lands before (`CardMove`). A card's context menu and the menu bar's
  Issue (`CardMenu`, `MainMenu.renderMoves`) have Move to, a submenu of the columns, and Move Up
  and Move Down, built from `IssuesModel.columns` for the card and sending the same move, worded
  by `GD_TEXT_move_to`, `GD_TEXT_move_up` and `GD_TEXT_move_down`. In the list, the detail's
  workflow state is a `PickButton` of `IssueDetails.workflowStates`, the one checked its title
  and one without a move dimmed, and Issue › Move to is built from the same where the board's
  columns are empty (`MainMenu.moveTargets`), each pick sending the option's `move`. The board's `IssuesFilter`
  has the button that sends `issues.columns.open`, a column header's context menu
  (`CardMenu.header`) the same item, and View › Edit Columns… too, each enabled by the event and
  explained by its reason. The sheet Edit Columns (`ColumnsSheet.swift`) draws `EditColumnsModel`
  with the rows of its form, `EditColumnsFields.columns`: a table whose names are text fields
  edited in place, each keystroke sent as the whole list (`Core.edit(_:columns:_:)`), the row
  being edited left as typed while the event's rows differ only in its name; + and − send
  `issues.columns.add` and `issues.columns.remove`, a drag of a row within the table, its context
  menu and ⌥⌘↑, ⌥⌘↓ `issues.columns.move` with the row it lands before. The row selected is the
  shell's: after a change it sent, the sheet selects the row it waited for once the event has it,
  and edits the name of a row added.
  The detail draws `IssuesModel.issue`, laid out again only where
  it differs, so a selection of its text stays, its links sending `issue.select`, and the
  description and each comment drawn from their `document` (`RichTextReader.swift`): a text view
  that is selected and not edited, on the editor's layout manager, with the attributed text
  `RichText.attributed` builds and the editor's inset, as tall as its text; each run of the same
  `.richLink` is a link of its place among the text's links, which a click sends with the comment's
  place, none for the description, as `issue.link.open`. Each table is one character of the text,
  a `TableAttachment` on a line of its own (`RichTable.swift`,
  [ADR 0304](adr/0304-a-table-of-an-issues-text-is-cells-of-the-document.md)): `RichPiece` gathers
  the cells that follow a cell at row 0 and column 0, and `RichText.attributed` makes them one
  paragraph of the attachment, which carries the block the cells share. Its cell reserves the
  table's size at the width the line leaves, and `TableHost`, the layout manager's delegate, puts
  the table's view, a `TableScroll` of a `TableGrid`, over the rect TextKit 1 gave that glyph after
  each layout, named `<text>.table:<n>`, and takes it away when the text no longer holds it. The
  grid is a text view per cell, each on TextKit 1 with the cell's runs drawn as the text's, its
  columns fitted to their content down to their longest word, and wider than the text it scrolls
  sideways, passing a scroll mostly up or down on. A cell's link is numbered in the same count, in
  the order of the blocks, the table's cells in theirs, and a click on it sends the same action. The
  reader marks a table its selection holds, which the grid outlines; it and a cell copy rich and
  plain text, each table as its rows of cells separated by tabs (`TableLooks.copied`), as no call
  of the core writes Markdown of blocks. To accessibility the grid is an AXTable of AXRows of
  AXCells, each holding its cell's text view, the header's cells its column headers, and a child of
  the reader. A run of the document read that refers (`gd_Run.reference`, `refersTo`) is a
  `ReferenceChip` (`ReferenceChip.swift`, docs/ux/macos-conventions.md, "A reference in a text"):
  one attachment character, in the text or in a cell, whose cell draws the kind's symbol and the
  run's words on a rounded fill, in the font the text gives that character, as tall as the font's
  ascender and descender on the baseline. A character, not a drawn range of the words, keeps the
  chip whole: never broken, selected whole and cut in its middle where it is wide, while the copy
  (`TableLooks.copied`) and the text's accessibility value put its words back. Each event offers
  the chips their kind's action, `issue.select`, `history.author`, `issue.path.show` or
  `issue.commit.select` (`RichTextReader.offer`): a chip offered carries itself as its `.link`, so
  the text view gives it the pointing hand and its click, which the detail sends; one withheld has
  no link, is drawn dimmed and has the view's reason as its tooltip. The reader's text and its
  cells draw a link's color and underline from the text's own attributes, the text view adding the
  pointer alone. Tab and ⇧Tab of the reader or of a cell select the next and the previous link or
  chip, through the cells in the order of the text, and Return follows the one selected; each link
  and chip is an AXLink child of its text view (`LinkElement`), labelled by the core's word for
  its kind (`GD_TEXT_reference_*`), its words its value, as the shell builds no words of its own.
  A commit's message in the history's details (`MessageText`, `CommitDetails.swift`) draws each
  part that refers (`gd_MessagePart.reference`) as the same chip (`ReferenceChip.made`), in the
  summary's or the description's font, its tooltip the part's `help` where the core gives one;
  `MessageText.offer` offers it `commit.link.issue`, `history.author`, `commit.link.path` or
  `commit.link.commit`, a part with an address stays a link, and the keyboard
  (`NSTextView.followLinks`), the copy and accessibility take it as the reader does. The editor's
  document names no reference, so the editor shows the words as text. The editor's `TableHost`
  makes the cells editable (`RichTableEdit.swift`), each named
  `<text>.table:<n>.cell:<row>.<column>`: `RichText.blocks(of:trailing:)` reads a table's line
  back as its grid's cells, each a `tableCell` block with the block the table was read from, so
  the core writes a table nobody changed as it was read; `normalize` keeps the table's block on its
  line and no other. The grid takes a cell's keys before its text view (Tab, Return, the arrows at
  a cell's edges), and the editor's `commands` before it, so the completion list and ⌘Return work
  in a cell, whose text before its caret is the block the core completes and whose text view the
  list stands under. The text's keys beside a table (`RichTextView.tableCommand`) move the caret
  into it and select it before Delete deletes it. Each command of a table (`TableCommand`, Format ›
  Table and the cell's context menu) remakes the grid's rows and columns of the same cells' views
  as one step of the window's undo manager, which the text and the cells' typing share. The
  format bar and the Format menu act on the cell with the focus, which the host tracks. While a
  cell has the focus its table's columns keep at least the widths they had (`TableGrid.floors`).
  Copy in the editor writes the selection's blocks too (`RichBlocks`, a private pasteboard type),
  which a paste into an editor makes a table again, and into a cell one line. The detail draws the
  model's `placeholder` while none is selected, with New Issue… (`GD_TEXT_new_issue_ellipsis`)
  under it where the repository has none: the model has read rows, none of them, and no `empty`.
  The detail writes in the form `IssueForm`, whose fields are made once and kept as the page is
  laid out again: Edit (`GD_TEXT_edit`) beside the title and the heading of the description, the
  form's label, sends `issue.text.edit`; while `editingTitle` or `editingDescription` says so, the
  text is a field with Cancel and Save (`GD_TEXT_save`), `issue.text.cancel` and
  `issue.text.save`, Return saving the title and ⌘Return the description, Escape cancelling, the
  title's error under it, which dims Save, and `descriptionChanged` over the description's field
  after a warning symbol; the field takes the focus as its edit begins. The description edited is
  the rich text editor (`RichTextEditor.swift`, with `RichDocument.swift`,
  [ADR 0303](adr/0303-an-issues-text-is-a-document-read-from-markdown.md)): a TextKit 1 text view
  whose paragraphs are the form's document, each carrying its block, kind, depths, marker, number
  and `readFrom` as it came, as the attribute `.richBlock`, and each character its styles as
  attributes of their own; fonts, colors and paragraph styles are drawn from them (`RichText.restyle`)
  and never read back, and its layout manager draws the markers, checkboxes, quote bars and code
  fills beside the text, which holds none of them. A code block and an opaque block are as many
  paragraphs as lines, sharing one block. A table's cell is a paragraph with its row, column and
  alignment ([ADR 0304](adr/0304-a-table-of-an-issues-text-is-cells-of-the-document.md)), and
  Return after it makes a paragraph, as after a heading. After each change it makes each paragraph one block
  again (`RichText.normalize`): a paragraph that comes to share the block of one before it, as
  Return splits one, takes the block after it, read from none, so the first part keeps
  `readFrom`, and two paragraphs joined keep the first's; it then sends the whole document
  (`Core.edit(_:blocks:_:)`). It shows the form's document where it changed since the last event
  that included every edit and differs from what it holds, so a comment written empties it and
  the echo of what is typed keeps its caret. Its bar of format controls and the Format menu send
  to it; ⌘I, New Issue's elsewhere, is Italic's while it has the focus (`MainMenu.italicTakesKey`),
  as one item holds it at a time, and a window that becomes key gives it by its own focus, as a
  sheet that ends resigns no focus. The comment's field is the same editor, with the core's
  placeholder over it while it is empty and its paragraph body text, and so is New Issue's
  description (`FormFields.Form.document`), whose ⌘Return presses the sheet's default button.
  Tab and ⇧Tab outside a list and a code block move the focus to the next or the previous
  control (`RichTextView.leave`). Labels
  and Milestone end
  in a pull-down button of their picks (`PickButton`), the labels of the list's `labels` and the
  detail's `milestones`, those in effect checked, after None (`GD_TEXT_none`) for Milestone; a
  pick sends `issue.labels` with those then checked, `issue.milestone` with the one picked or
  none. Parent and Blocked by end in a button (`PopoverButton`) that opens the picker that finds
  an issue by typing (`IssuePicker`, `IssuePicker.swift`): a transient popover below the button,
  above it for the last field of a sheet (`SheetWindow.isLast`), as tall as its rows up to
  eight and fitted again with each event, of a search field,
  whose text is the form's `parentSearch` or `blockedBySearch`, sent as an edit at each keystroke
  and shown as a `FormField` shows its value, over a table of the model's `parentPicker` or
  `blockerPicker`, None first where it says so, the matches each checked where `picked`, and its
  `empty` in their place; ↓ and ↑ move the selection from the field, Return or a click picks, a
  pick sends `issue.parent` with the one picked or none and closes the popover, or
  `issue.blockedBy` with the blockers the detail shows and the one picked added or taken away,
  and leaves it open. The two pickers and their buttons are made once and shown apart from the
  page, so what is typed doesn't lay the page out again. The detail's popover is positioned on
  the pane, below the rows of its field and with its arrow at the button, and shown there again
  after a pick lays the page out, so it stays open and moves down with a row added. Under the
  comments the field "Add a comment" (`gd_IssueForm_placeholder`), with
  Close Issue or Reopen Issue, by the issue's state, and Comment, which ⌘Return presses. The toolbar
  has New Issue (`GD_TEXT_new_issue`) while the area is shown, and Repository › New Issue… ⌘I sends
  `issue.new.open` too; after it Sync Issues (`GD_TEXT_sync_issues`, its help
  `GD_TEXT_sync_issues_help`) sends `issues.sync`, as Repository › Sync Issues ⌘R does, and gives its
  place to a spinner while a call of `Op.SyncIssues` the window made is in flight
  (`Shown.runs`). Under the list, after a rule, the model's `notPushed` and `unmerged`, each a
  line of small secondary text after its symbol while the model has it; with neither the list
  reaches the pane's bottom. The notice of a sync that failed with a fetch or a push is the
  window's notice, which the detail draws over itself. `NewIssueSheet` draws the `NewIssueModel`
  of `NewIssueDialog` with the
  rows of its form: Labels a pull-down button, titled by those picked or None, New Labels a token
  field, Milestone a pop-up button after None, and Parent and Blocked by a `PopoverButton` each,
  titled by the model's `parent` and `blockedBy` or None, which opens the `IssuePicker` of the
  model's `parentPicker` and `blockerPicker` as the detail's do; each pick an edit of the form, a
  list of places or ids by `Core.edit(_:numbers:_:)` and `Core.edit(_:texts:_:)`, and what is
  typed an edit of `parentSearch` or `blockedBySearch`.
  The view is drawn
  with the sidebar, the toolbar and the window's title from its entry in every event, under a
  dialog, a menu or a popover too
  ([ADR 0169](adr/index.md#0169)), its controls enabled and their help by what its own entry
  offers and withholds now, and the commit form from its entry, whatever covers it
  (`Shown.drawing`, [ADR 0279](adr/0279-each-open-view-says-what-it-offers.md)); a
  sheet for a dialog, an `NSMenu` for the menu of a changed file, each drawn from its entry
  (`gd_top`, `gd_model_<View>`), and a sheet under a menu or a popover stays open, drawn from its
  entry, with the menu or the popover over it. A click on a control of the view under a popover
  goes through, as the platform lets it: the popover closes and the action is sent, which the
  core takes there, closing the popover first; the dismiss the popover's close sends waits until
  the click's mouse goes up, and the core refuses it as stale where the click's action closed
  the popover. A popover the user closed is not opened again while the core still shows it: a
  click on its own button, which the core takes as opening it again, dismisses it, as the button
  closes its popover. A menu or a popover opens under the control of the main view or of the
  toolbar that opens it, and where the pointer is while that control is in the toolbar's
  overflow menu; the list of the branches to compare with, which Branch › Compare to Branch opens
  over the History as its button does, from any area, is dismissed there instead
  (`Shell.openMenu`), as the overflow menu's item offers the branches as its submenu; where the
  History came in the same event, the window is laid out first, so that the button the toolbar
  just shows is in it. And an overlay while a call in the event's
  `running` is blocking, which `gd_blocking` finds. The overlay says what the call is
  doing: the `doing` of that entry, the words of the app core's `doing` hook, whatever the
  view. Once the call's effect reports progress, it shows the phase and the percent of that
  entry's `progress`, which `gd_progress_as_Progress` reads for every effect that reports a
  `gd_Progress`, naming none
  ([ADR 0064](adr/index.md#0064),
  [ADR 0068](adr/index.md#0068)). The overlay, and a call's row of the pill of the calls beside
  the user, has Cancel where the entry is `cancellable`, disabled while it is `cancelling`
  ([conventions](ux/macos-conventions.md#progress)). A call that asks the person, whose entry has `asking`, is no
  blocking call to `gd_blocking`: while a clone asks git's question, the question's dialog is
  the sheet and no overlay covers it or takes its keys, and once it is answered the overlay of
  the clone shows again
  ([ADR 0252](adr/0252-git-asks-for-credentials-in-a-dialog.md)).
  It draws every main view. A dialog, menu or popover it doesn't draw is a sheet that can only
  be closed; `zig build shell-report` lists what it doesn't draw and the actions it doesn't send
  ([section 5](architecture-testing.md)).

## The changes view

- **The changes view** lists the files the model lists with a checkbox each, named by the file's
  name and with the text of its `Inclusion` as its help, which Space toggles for the file
  selected while the list has the focus, as a click does, sending `changes.file.toggleInclude`
  ([conventions](ux/macos-conventions.md#accessibility)), under the filter's
  field and the button of its options, the diff of the selected file and the commit form. The
  field sends `changes.filter` with each keystroke, and empty from its clear button and Escape,
  and shows the text of the model while it is not being typed into; the button opens
  `ChangesFilterPopover`, a popover with a box per option as its model words it, and shows
  whether an option is on as `filterOptionOn` of the changes view's model says it; the list and
  the button under the popover follow an option toggled in it while it is open, drawn from the
  changes view's entry of each event; while the filter hides every file, the list says so with
  `filterHidesAll` and a button that clears the filter. The shell filters nothing (ADR 0153).
  The summary and the description send `commit.complete` with each keystroke, their field and
  the text before the caret, and `CompletionList.swift` draws the model's `completion` under the
  caret of its field while that field has the focus, a child panel that never becomes key: the
  field's commands ↓, ↑, Return, Tab and Escape go to it while it shows, and a row inserted
  replaces the model's `word` in the field as typing does, which sends the edit
  ([conventions](ux/macos-conventions.md#a-word-completed-as-it-is-typed)). Escape, and a caret
  moved while the text stays as it was, by a click or an arrow, close it and send
  `commit.completion.close`. An issue's description edited in the detail and its comment field
  do the same with `issue.complete` and `issue.completion.close` and the `completion` of the
  issues view's model, and New Issue's description with `issue.new.complete` and
  `issue.new.completion.close` and that of `NewIssueModel`; `CompletingFields` ties each view's
  fields to its list, and a command with ⌘ held, such as ⌘Return, stays the field's while the
  list shows. The shell ranks nothing. Each model's `completionHelp` says the prefixes its fields
  take: `CompletingFields` shows its `legend`, each prefix and its word, in the lines of help it
  made by the fields (`KeyLegend`, which draws each prefix as a key), and its `sentence` as their
  tooltip and as the accessibility label of the lines and the help of the fields.
  By the commit button, a button sends `commitOptions.open`, with `GD_TEXT_commit_options_help`
  as its help and the `label` of the model's `commitOptions` beside its symbol while an option is
  on; `CommitOptionsMenu` is an
  `NSMenu` under it with an item per entry of its model, in the model's words and checked while
  it is on, and a pick sends `commitOptions.toggle` with the option
  ([ADR 0171](adr/index.md#0171)). Under the description, a button sends `commitTemplates.open`;
  `CommitTemplatesMenu` is an `NSMenu` under it with an item per entry of its model, a pick
  sending `commitTemplate.pick` with the item's `pick`, a separator, and *Edit Templates…*, which
  sends `commitTemplates.edit`. Before a pick the shell registers on the window's undo manager
  an undo that sends `edit` with the summary and the description the form held, so ⌘Z brings
  them back ([ADR 0292](adr/0292-gitdesk-keeps-commit-templates-of-its-own.md)). The
  placeholders the model names, `summaryPlaceholders` and `descriptionPlaceholders`, are drawn
  as pills (`Placeholders.swift`, [the conventions](ux/macos-conventions.md#a-placeholder-in-a-text)):
  each span of UTF-8 is turned into the field's UTF-16 range and set as an attribute of its
  characters, which moves with what is typed until the next event names them again, and the text
  keeps `<#name#>`, so the field reports what the core holds. A `PillLayout`, a layout manager of
  TextKit 1, lays out each mark, `<#` and `#>`, as a narrow blank and fills the pill behind the
  name; a `PillTextView` takes a pill whole into a selection that reaches into it, removes it
  whole at Delete beside it, and reads it to VoiceOver as its name. The description is one, and
  the summary a `PillField`, whose cell edits in a `PillTextView` of its own and draws the pills
  the same way while it is not edited. The first event of a new `selectPlaceholder.pick` focuses
  its field and selects its placeholder; Tab and ⇧Tab select the next and the previous pill across
  both fields, before the fields' own Tab. The settings' Message draws `templatePlaceholders` so
  ([ADR 0307](adr/0307-a-placeholder-in-a-template-is-written-as-xcode-writes-one.md)). The
  diff is a text view for each side
  ([ADR 0255](adr/0255-part-of-a-line-of-a-diff-is-selected-each-side-a-text-view.md)): the
  unified layout one, the split layout one per side in scroll views that scroll up and down
  together, and the layout Words one, of the rows `words`, the list `diffWords`. A side's text
  has a line per row, each as
  tall as a row, laid out by TextKit as it scrolls into view. The rows are read only where the
  view model's `rowsKey` differs from that of the rows shown, which it does where they may have
  changed: a selection, a line toggled, the diff read again, not a keystroke elsewhere in the
  window. The event carries the first rows,
  and the others are read with `gd_slice` at once; the shell keeps of them a copy of their text
  and of what it draws and sends, and lets the range go. A side's text is laid out anew only
  where its lines changed. In the split layout
  the rows are the core's pairs, `pairs` and the list `diffPairs`: the old side shows the line
  of the old file, the new side the line of the new one, each a hunk's header, and an empty
  line where it has none. What is not text is drawn under the lines and in each side's gutter,
  the ruler of its scroll view, which stays as the text scrolls sideways: the tints, the signs,
  the line numbers and the check column. A gesture in a side's gutter names that side's row of
  the unified rows, which the pair carries; the shell pairs nothing itself. The part of a line
  that changed, `changed`, is tinted more in either layout. A row of Words of the kind `changed`
  has no sign and no tint of its line: its `words`, each a span of bytes of its text removed or
  added or a removed line break, are kept with its text as its `syntax` is, a removed one struck
  through over the stronger red, a removed line break over that red unstruck, and an added one
  over the stronger green, in the label colour; its gutter's
  gestures and menus name the rows of `diffLines` its `lines` holds, its whole change
  ([conventions](ux/macos-conventions.md#a-diff-by-words),
  [ADR 0289](adr/0289-the-diff-compares-by-words.md)). A row's `syntax`, the parts its
  language colours, each a span of bytes of its text and a `SyntaxScope`, is kept with its text
  (`DiffText`), turned into UTF-16 offsets in one walk of the line, and drawn as the foreground
  colour of its scope (`DiffSyntax.swift`): a colour of GitHub Desktop's for the light and the
  dark appearance and one for each with Increase Contrast, by a dynamic provider; the part that
  changed is drawn in the label colour over its tint
  ([conventions](ux/macos-conventions.md#the-colours-of-a-diffs-text),
  [ADR 0288](adr/0288-the-diff-is-coloured-by-its-language.md)). The
  header of a hunk has the controls its row's `expansion` names, in its gutter,
  enabled while `diff.expand` is offered, in either layout: a control that grows a hunk up sends
  the row's `hunk`, and one that grows a hunk down the row's `above`. The view model's `end` is
  the row after the last hunk, which a side's text has after the rows as an empty line drawn as
  a header, with the control that grows the last hunk down. A text view selects characters as
  the platform's do, and sends what it selects as `diff.text.select`: its UTF-16 offsets as
  places of the unified rows, a row and a byte of its text, of its side in the split layout, and
  places of the rows of `diffWords` in Words; it
  shows the selection the rows say they hold, `selected`, and tints it itself. A text view takes
  Edit › Copy and Select All (`copy:`, `selectAll:`) while it has the focus, enabled as the event
  offers `diff.copy` and `diff.text.selectAll`, and a right click on the text sends
  `diff.text.contextMenu`; the row after the last hunk is no text, and takes neither
  ([conventions](ux/macos-conventions.md#selecting-and-copying-a-diffs-text)). Edit › Find is
  each text view's own: its find bar (`usesFindBar`, `isIncrementalSearchingEnabled`), in its
  scroll view above the text and the gutter, searches the text the shell holds of that side and,
  as it closes, selects the match it marked as the mouse selects, which sends it as
  `diff.text.select`; the core has no search of a diff. As the bar closes the text takes the
  focus back. In the split layout the other side's scroll view starts its text as far
  down (`contentInsets`), so the rows stay level
  ([conventions](ux/macos-conventions.md#finding-in-a-view-of-text)). What the
  diff area shows
  is the view model's `diff`, a tagged union
  ([ADR 0061](adr/index.md#0061)):
  its case `lines` points to the diff with its rows, its case `image` to the versions of an
  image, which `DiffImages.swift` decodes from their base64 once per key and draws as the view
  model's `compare` says ([conventions](ux/macos-conventions.md#an-image-compared)), and the
  other cases say why there are none
  (no changes, no file selected, a binary file, a diff too long, no lines changed, the changes
  of the selection loading). The shell
  shows the rows where `lines` is not `NULL`, and `gd_DiffArea_text` of the tag, which is empty
  for the rows; the commit button's title is the view model's `commitButton`. In amend mode the
  form shows the model's `amending` over its fields, with a button that sends `amend.stop`.

## Words

- **Words** ([ADR 0058](adr/index.md#0058)).
  The app's words are the core's, the same on every platform. What never changes is a text of
  the machine (`src/texts.zig`), a `GD_TEXT_<name>` of the header: the titles, explanations,
  labels, placeholders and buttons of the views but the labels of the fields of a form, the
  tabs, the items of the menu of a changed file that are the app's own, the diff settings, and
  the controls that open a dialog. The menus Repository and Branch of the menu bar are the
  app's, and so are their names and items
  (`GD_TEXT_repository_menu`, `GD_TEXT_branch_menu`, `GD_TEXT_merge_into_current_branch_ellipsis`,
  `GD_TEXT_copy_repository_name`, …), as are File › New Repository… and Clone Repository…, Help ›
  GitDesk Help and Report Issue… after a separator, which send `help.open`, an action of the app,
  with their topic (`GD_TEXT_gitdesk_help`, `GD_TEXT_report_issue_ellipsis`), from any window
  and with none, and Help › Show Keyboard Shortcuts between them, after the separator, which
  sends `app.keyboardShortcuts.open` (`GD_TEXT_show_keyboard_shortcuts`); none has a key, as
  ⇧⌘/ is the system's search of the Help menu, the
  button that leaves amend mode, the buttons drawn with the hint of commits moved by the keyboard
  ("Move Here", "Cancel"), and the items of a commit's menu
  ([ADR 0098](adr/index.md#0098)), the help of the mark of a merge commit and of a commit not
  pushed, and that of the button that ends a comparison, and what VoiceOver says of a control
  that shows a symbol alone and of the checkmark of the branch checked out and the worktree open
  ([conventions](ux/macos-conventions.md#accessibility)). The marks of a branch's row of the
  sidebar are texts too, each shown where the row's bool says so: "Default"
  (`GD_TEXT_default_branch`) where `BranchRow.isDefault`, and "Not published" (`GD_TEXT_not_published`) where
  `BranchRow.published` is false; a row can have both, and a published branch has no mark
  ([ADR 0192](adr/index.md#0192)); the worktree that has it and, on a remote's branch, the local
  branch that tracks it are the core's words of `BranchRow.worktree` and `BranchRow.trackedBy`.
  A case of an enum or a union has its text
  (`DiffArea.text`, `Layout.text`, `SettingsPane.text`, the name of a pane of the
  settings, `ChangeKind.text`, the help and the accessibility label of the mark of a file's kind),
  and the text of an `Inclusion` is the help of a mark of the
  diff's gutter and of the checkbox of a changed file: what it says and what a click on it does
  ([ADR 0141](adr/index.md#0141)). A case has its other words too: a row of the sidebar's areas
  is titled by `gd_Area_text` and has `gd_Area_help` as its help
  ([ADR 0261](adr/0261-the-header-has-every-word-of-an-enum.md)). What has values in
  it is formatted by the app core (`src/app/texts.zig`, a file per area in `src/app/texts/`): the
  commit button, the branch, the commit just made, the commit amend mode amends ("Amending: Fix it"), the banner of an
  operation that waits ("Resolve 2 conflicted files to continue the merge"), what each side did
  to a conflicted file and the choices of a side in its
  row of the conflicts dialog ("Modified on main, deleted on the merged branch", "Delete the
  file, as the merged branch did"; one choice, "Delete the file", where both deleted it,
  [ADR 0167](adr/index.md#0167); a side by a branch where GitHub Desktop names one,
  [ADR 0246](adr/0246-the-sides-of-a-conflict-are-named-as-github-desktop-names-them.md)), the item of
  a file's menu that ignores its extension ("Ignore All *.txt
  Files (Add to .gitignore)"), the remote's button with its counts ("Push origin", "2↑") and the
  items of the menu under it, which each main view's model carries in its `chrome`
  ([ADR 0096](adr/index.md#0096)), the name of
  the repository open, its alias or the last part of its path, which those models carry as
  `chrome.repository` for the toolbar's repository button, one line with a pull-down's chevron, whose
  accessibility label is "Current Repository", and
  which the list of repositories gives each repository beside its path, the open one marked
  `current`; the button opens and closes the list, which opens under it, and so does View › Show
  Repository List
  ([ADR 0164](adr/index.md#0164)); after the repositories the list, a menu, has Clone
  Repository…, New Repository… and Add Local Repository…, the File menu's, which it offers as a
  global view;
  Repository › Edit Alias… opens the alias dialog for the repository open, its field starting
  with the alias the repository has, its `FormDialogModel` titled "Edit Alias" with the button
  "Save" for a repository that has one and "Create Alias" for one without, and Repository ›
  Remove Alias, offered while it has one,
  names it by the last part of its path again
  ([ADR 0172](adr/index.md#0172)),
  the help of the remote's button, which says what GitHub Desktop's subtitle says, as the
  toolbar's button has one line: "Publish this branch to origin", "Hang on…" while a call of the
  remote runs ([ADR 0104](adr/index.md#0104)) and when the
  repository was last fetched ("Last fetched 5 minutes ago", §7.5), who wrote a commit and how
  long ago, and the initials of the author
  ([ADR 0105](adr/index.md#0105)), the count of the
  commits, of the changes and of a commit's files, the item of a commit's menu that moves commits,
  which counts them, and the hint of a move (ADR 0184), the item of a commit's menu that deletes
  its tags
  ([ADR 0097](adr/index.md#0097))
  and, for a commit with several, the item that deletes each one, and *Update from {default}*
  of the Branch menu, which the main views' models carry
  ([ADR 0123](adr/index.md#0123)), and which is the machine's "Update from Default Branch"
  while no main view is shown (`GD_TEXT_update_from_default_branch`), the button
  under the branch list that opens the merge dialog ("Choose a branch to merge into main"), the
  item of the gutter's menu that counts the lines it discards (ADR 0141), what each strategy of
  a comparison's merge does with its branches
  ([ADR 0142](adr/index.md#0142)),
  and a notice, which the view model carries, the cause of a failure of the
  platform, which the error carries, and what a call in flight
  is doing, which its entry in the event's `running` carries, and why an action is withheld,
  which its entry in the `withheld` of the view's entry carries, worded by the `whyNot` hook
  ([ADR 0178](adr/index.md#0178)): every control and item of the menu bar an event enables
  shows it as its help while it is dimmed, and its own help otherwise, through one place
  (`NSView.explain`, `NSControl.enable` and `NSMenuItem.explain` in `Controls.swift`). A dialog of a kind that many
  views share carries all its words in the model of that kind, so one piece of code draws them
  all ([ADR 0075](adr/index.md#0075)), and reads
  the model of its entry by its type, `gd_model_as_<Type>`, naming none of the views
  ([ADR 0130](adr/index.md#0130)): a dialog that
  asks before it acts has a `ConfirmModel`, whose `confirmation` holds the title, the message
  with what it names, the text of the primary button and whether that button is `destructive`,
  and, for a confirmation a setting can turn off, `dontShowAgain`: the words of the box "Do not
  show this message again" and whether it is ticked, which `prompt.dontShowAgain.toggle`
  changes ([ADR 0119](adr/index.md#0119));
  `DeleteBranchModel` and `SwitchBranchModel` add the words of the choice their submit carries;
  a choice of `SwitchBranchModel` may carry a `warning`, which the sheet shows under the choices
  while that choice is chosen, after a warning symbol (ADR 0247).
  The `ConfirmModel` of `RemoveRepositoryDialog` has `moveToTrash`, the words of the box that
  moves the folder to the trash, with the name of the trash of the platform the core is built
  for; the sheet shows the box where the model has it, and its submit then sends
  `repository.remove.submit` with the box's state
  ([ADR 0256](adr/0256-the-core-words-the-remove-dialogs-box.md)).
  A dialog with a form has a `FormDialogModel` (title, primary button, a message the sheet draws
  over the fields, an explanation it draws under them, and for the
  repository settings whether their name and email can be edited, which they can't while git's
  global config is picked:
  [ADR 0143](adr/index.md#0143)), one that
  picks a branch a `BranchPickModel` (also the branches to pick from and what a submit does with
  the one picked, which the sheet shows in secondary text; the error of the branch picked, as
  `gd_<Form>_error` reads it, is in red under the list, as a form's field has its error under it),
  and the label of each field is declared by the form's fields type
  (`src/types/forms.zig`), which the header has as `gd_<Form>_label(field)`
  ([ADR 0076](adr/index.md#0076)). `ConflictsModel` words the title, the count of the files, the
  items that take one side and the buttons, by the operation and the branch, and says what a
  row of a file resolved is, "Resolved", whose undo is `undo`
  ([ADR 0173](adr/index.md#0173)).
  It carries the line on resolving the files elsewhere, `elsewhere`, while a file is conflicted,
  and the summary only where a file was conflicted or a patch is not applied: where a field is
  null, the shell hides what draws it
  ([ADR 0188](adr/index.md#0188)). The version the
  about dialog shows is the version `build.zig.zon` states, which the build hands the machine,
  and the header's generator, in the module of options `gitdesk_options`
  ([ADR 0183](adr/index.md#0183)), and which its `AboutModel` carries with the name, as the app
  core words them (`about_version`, `about_name`). Its buttons
  open the release notes and the third-party notices, each a `ShippedTextModel` the shell draws
  in a sheet (`ShippedTextSheet`): the files at the repository's root, which the build hands
  the machine as modules it embeds (`src/shipped.zig`), as it hands it the version. It has no
  Close, as the system's About panel has none, and no check for updates
  ([ADR 0254](adr/0254-gitdesk-checks-for-no-updates.md)), and the settings have the five
  panes their `FormDialogModel` lists for it, Integrations, Git, Prompts, Templates and
  Repositories, named by
  `gd_SettingsPane_text`
  ([ADR 0175](adr/index.md#0175)). `SettingsPanel` (`Settings.swift`) draws them in the
  window of the settings: a toolbar of the system's style of a settings window with a button
  per pane, which sends `settings.pane.select` and can't be customized or hidden, the pane the
  model shows marked, the window titled by the model and as large as the pane; each control of
  a pane sends its edit and `settings.apply` with its field, a text field once it ends its
  editing, which the window's close and Escape end first
  ([ADR 0260](adr/0260-the-settings-apply-a-change-at-once-in-a-pane-per-region.md)).
  Integrations has a popup each for the editor and the terminal, of the choices the model lists
  (`editors`, `terminals`): their names, the mark of one not found under its name, and the one
  chosen selected
  ([ADR 0207](adr/index.md#0207)); under the popups of the diff and the merge tool, Custom
  Tools… sends `customTools.open`, which pushes `CustomToolsDialog`, drawn by `CustomToolsSheet`
  as a sheet: a `NameList` of the kind `customTools`, the model's `customTools` with `selectedCustomTool`
  selected, which sends `customTool.select`, `customTool.add` and `customTool.remove`, beside the
  fields of its form, each sending `customTool.apply` with its `toolField` as a pane's field
  sends `settings.apply`; its Done, the default button, ends the editing of a field and sends
  `dialog.cancel`, as Escape does
  ([ADR 0297](adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md)).
  Templates, wider than the others, has a `NameList`, the names of GitDesk's commit templates
  the model lists (`templates`) with the row of `selectedTemplate` selected, a row selected by the
  person sending `settings.template.select`, and + and − under it, `settings.template.add` and
  `settings.template.remove`; beside it the fields `templateName` and `templateText`, which can't
  be edited while none is selected, the message a text view that applies once it is left. The
  commit form's button Templates (`ChangesScreen.swift`) opens `CommitTemplatesMenu`, whose items
  `Menus.swift` draws from its model and sends with the pick each holds, then Edit Templates…; a
  pick registers the message the form held with the window's undo manager, which sends it back as
  the person's edits on ⌘Z
  ([ADR 0292](adr/0292-gitdesk-keeps-commit-templates-of-its-own.md)).
  Repositories, as wide, has the same list of the kind `groups` (`NameList`): the names of the
  groups (`groups`), `selectedGroup` selected, `settings.group.select`, `settings.group.add` and
  `settings.group.remove`; beside it the field `groupName`, which can't be edited while none is
  selected, over `GroupedRepositoryList`, a row per repository of `groupedRepositories` with its
  name, its path as its help, and a pop-up button of None and the groups, its group selected,
  which sends `settings.repository.group` with the repository and the group picked; a row
  dragged carries the repository's path, and dropped on a group of `NameList` sends the same
  action with that group. The list of
  repositories (`Menus.swift`) draws `RepositoryListModel.sections`, each after a separator and
  under `NSMenuItem.sectionHeader` where it has a header, and ends with Edit Groups…
  ([ADR 0296](adr/0296-repositories-are-kept-in-groups-the-person-names.md)).
  The shell keeps the words of its platform: the
  app, File, Edit, View, Window and Help menus by their names and their standard items (the
  app menu's Services, Hide GitDesk, Hide Others and Show All; File › Close; Edit's Delete and
  Find; View's Show Toolbar or Hide Toolbar, which the window words; the Window menu's
  Minimize, Zoom and Bring All to Front; AppKit fills the Help menu with its search), Finder
  and the default program in the file menu, Finder in the Repository menu and
  "Settings…" on the blank slate, "Settings", the title of the settings' window while it shows
  no pane, as under the error of a start of the window that failed, the standard buttons
  (OK, Cancel, Choose…), and the labels of the panel that chooses a program, Choose Application
  and Open, as Finder words them. The button that closes
  a dialog with nothing to cancel and the error dialog's, "Close", is the core's (`GD_TEXT_close`),
  as are the error dialog's title and message, which its model words from the error the dialog
  holds, and so is the
  sentence it shows on a view it doesn't draw, beside the name of its id
  (`GD_TEXT_view_not_built`; [ADR 0189](adr/index.md#0189)). The alerts the shell shows with no
  core are worded by the core too, as the header's constants, which need none: "GitDesk can't
  start" when the core can't be created (`GD_TEXT_core_not_created_title`), whose message is the
  core's sentence for the kind `gd_create` gives in its `gd_create_failure`, "GitDesk's settings
  could not be read." for `GD_CREATE_FAILURE_SETTINGS` (`GD_TEXT_core_not_created_settings` and
  the four others), or that failure's `text` for a kind the shell doesn't know; the shell writes
  the kind and the `text` to the system's log with `NSLog`, which Console shows
  ([ADR 0275](adr/0275-the-librarys-create-says-why-it-made-no-core.md)); and "GitDesk stopped
  working" when the session ends
  with `failed` (`GD_TEXT_core_failed_title`), whose message is the failure's `cause`; their
  button is AppKit's OK. An effect
  that failed it reports with an error of the machine and what the platform said, and writes no
  sentence of its own. A test holds the shell to this from its source: a literal a person reads
  is one of the platform's words it lists, no text is built, and only `Bridge.swift`,
  `Effects.swift` and `UIScript.swift` do IO; `UIScript.swift` alone reads whether a script
  drives the app, which the views ask it (`UIScript.drives`) before they keep their dividers,
  the sidebar, its folders and the issues' parents open in the user defaults
  ([section 5](architecture-testing.md)).
  What the platform's controls do by themselves stays the shell's: the badge of the commits moved
  by the keyboard formats their count as the system's badge of a drag of them does, in the user's
  locale.

## Rules and effects

- **Rules.** A control is enabled if the event lists its action. A field of a form sends an
  edit with every keystroke and shows the value and the error the core answers with, once the
  form's `edits` count every edit the bridge sent for the form: the core counts the ones it
  refuses too. It reads the error of a field with `gd_<Form>_error`, and shows it where there
  is one: a field that is empty and untouched is quiet, and has none (ADR 0101). Its label is
  its accessibility label too, of the control typed into or picked from, and of a group of radio
  buttons ([conventions](ux/macos-conventions.md#accessibility)). A field of a
  secret (`gd_Secret`), the password, the passphrase and the answer of git's questions, is an
  `NSSecureTextField`, and its edit hands the core a C copy of the text that the bridge
  overwrites once the core has it (`Core.edit(_:secret:_:)`); the shell writes a secret
  nowhere else: not to a log of its own, the console, the pasteboard, which a secure field gives
  no copy to, the user defaults or the state the windows restore. A dialog whose
  `FormDialogModel` has `focusesFirstEmpty`, as each of git's questions has, opens with the focus
  in its first empty field that shows
  ([ADR 0252](adr/0252-git-asks-for-credentials-in-a-dialog.md),
  [conventions](ux/macos-conventions.md#dialogs-that-ask-for-a-password)).
- **Effects.** The shell copies text to the clipboard (`Clipboard.Copy`), moves the folder of a
  repository removed to the Trash of its volume (`Folder.Trash`, with `FileManager.trashItem` off
  the main thread), and opens a path in
  Finder, the default program, an editor or a terminal (`External.Open`), git's
  global config in that editor, from the first of the files the request names that is there:
  the core names them in git's order from the `HOME` and `XDG_CONFIG_HOME` the bridge passes,
  `~/.gitconfig` and then `git/config` under the XDG config folder. An editor or a terminal is
  the application of the bundle identifier the request names, and without one the program for
  plain text or Terminal. It lists the editors and the terminals it knows by their bundle
  identifiers and finds installed with `NSWorkspace.urlForApplication(withBundleIdentifier:)`
  (`External.Programs`), each named by its bundle's display name: TextEdit, Visual Studio Code,
  Xcode, Sublime Text 4, Zed, BBEdit and Nova; Terminal, iTerm2, Ghostty, kitty, WezTerm and
  Warp (ADR 0207). A folder opened with a program the person picks (`chooser`) is opened with
  the application chosen in the platform's open panel (`ProgramChooser`,
  [conventions](ux/macos-conventions.md#open-panels)), and resolved with nothing opened where
  the panel is cancelled, which is no failure. The panel is modal to no more than its window, so
  a second opens beside the first and each resolves its own effect; a UI script answers the
  panels in place of a person, the first opened first. The place a file is saved at
  (`External.SaveAs`) is picked in the platform's save panel (`SavePanel`,
  [conventions](ux/macos-conventions.md#save-panels)), with the name, title and button the core
  words, and is resolved with the path picked, or failed as `Cancelled` where the panel is
  cancelled; a UI script answers it as it answers the chooser. The file a call reads
  (`External.PickFile`) is picked in the platform's open panel (`FilePicker`,
  [conventions](ux/macos-conventions.md#open-panels)), of the type the core names, with its title
  and button, and is resolved and answered as the save panel's place is. An address on the web (`web`) opens in
  the default browser with `NSWorkspace.open` (`Browser`); under a UI script no browser opens,
  and the script answers the addresses as opened or as refused, in the order they were asked. It
  resolves each with `gd_resolve_<Effect>`, under the id of the call and the `step` of the
  effect it was handed
  ([ADR 0161](adr/index.md#0161)). It fails one with
  `gd_fail`, under both too, and `Path.Missing` where
  the path is not there, `Program.Missing` where no application has the bundle identifier the
  request names, and `Shell.Refused` where `NSWorkspace`, the pasteboard or the Trash returns
  failure, with the `localizedDescription` of the `NSError` it gave, if any, as the cause. It
  fails every other effect at once with `Shell.Unsupported` and no cause.

## Becoming active, windows and quitting

- **Becoming active.** The shell sends `app.activated` to each window of a repository whose
  event lists the action when the app becomes active.
- **Windows** ([ADR 0236](adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md)).
  `Windows.swift` makes a window for each window of the event that shows a view: a `Shell` for
  a window of a repository, and a `PanelShell` for the settings, About and the keyboard
  shortcuts, which draws its view as the dialog it is in a window of its own and a dialog over
  it as a sheet. The keyboard shortcuts' view (`KeyboardShortcutsPanel`, `Shortcuts.swift`) has a
  model that words its title alone: the list under it is the shell's, read from the menu bar as
  `MainMenu.make` makes it, before AppKit adds its items and a model words one
  (`MainMenu.shortcuts`): per menu, in their order, its items that have a key, a submenu's among
  them, each with its title and its key as a menu writes it, so the list can't say other than
  the menus do
  ([conventions](ux/macos-conventions.md#the-list-of-keyboard-shortcuts)). It brings forward,
  in the order of their numbers, the windows whose `front` grew, and closes those the event
  leaves out; one brought forward while another app is active stays behind that app's window,
  as the smoke part `behind` holds ([conventions](ux/macos-conventions.md#windows)). A close
  button and ⌘W send `window.close` and keep the window; the core closes it. The app stays
  with no window open. The menu bar sends to the key window, and with none to the app (`Core`
  of the window 0); Edit › Find › Search Issues sends nothing, and gives the focus to the issues'
  search field, enabled while the event offers `issues.search` (`Entry.focus`); Edit › Find ›
  Find…, where no text with a find bar has the focus, reaches the window's delegate,
  `Shell.performTextFinderAction`, which gives the focus to the history's search field, enabled
  while the history is shown and the event offers `history.search`. The app's error,
  which no window shows (a page of the help that didn't open), is an alert of `AppError.swift`
  drawn from the model the core words it with (`gd_app_error_model`): its title says what
  failed, "Couldn't Open the Page", and its informative text is the error's cause
  ([ADR 0270](adr/0270-the-apps-error-has-a-model-the-app-core-builds.md)); a UI script finds
  them as `apperror.title` and `apperror.message`. It is a sheet of the key window, else a
  window of its own. Its OK sends
  `app.error.dismiss`, which clears it; an error the core clears otherwise closes the alert.
- **Quitting** ([ADR 0200](adr/index.md#0200),
  [ADR 0265](adr/0265-a-quit-runs-the-machines-quit-operation-whatever-blocks.md)).
  The Quit item and its key send `app.quit` to the app, unless a quit is on its way (the event's
  `quit` is not none); they are not AppKit's `terminate:`, which does nothing while a window has
  a sheet, as a dialog of the core is. The system asking the app to end
  (`applicationShouldTerminate`) sends it so too, and answers later. The core
  takes the quit whatever runs, the start among it: it saves the windows open first, then waits
  for the calls that run. The shell ends nothing by itself while the core lives. While the core
  waits for the calls, the event's `quit` is `waiting`, and each window draws it as the overlay
  of a blocking call with what each call is doing, its `doing`, a line per call, and no Cancel:
  the core words each call, and the shell lists them as it lists the calls beside, leaving out a
  call whose `doing` is empty, which runs unseen. At `finished` it
  closes each window, its sheet first, destroys the core, outside the callback, and answers the
  platform yes; where the event's `withdrawn` grew since it asked, it answers no. The buttons
  that quit, of the welcome, the blank slate and a start that failed, send `app.quit`. The Quit
  item's word is the platform's
  ([ADR 0098](adr/index.md#0098)).

## The folder picker and recording

- **The folder picker** fills the path field of `AddLocalRepositoryDialog` as an edit.
- **Recording** ([ADR 0080](adr/index.md#0080)).
  When `GITDESK_RECORD` names a file, the bridge makes it and calls `gd_record` before
  `gd_start`, with a function that appends each line the core hands it, and a newline, to the
  file, on the core thread; it closes the file after `gd_destroy`. A session that crashes
  leaves every line but that of the message it crashed in
  ([ADR 0160](adr/index.md#0160)).
  `zig build replay -- <log file>` replays the log on the app core and says where it ended
  ([section 5](architecture-testing.md)).
