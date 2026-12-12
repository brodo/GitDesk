# The conventions of macOS the shell follows

What Apple's Human Interface Guidelines say of each component the macOS shell draws, and what
GitDesk does with it. A change to how the shell looks or is laid out is checked against the
section of its component before it is built, and a component this doc doesn't have yet gets its
section first, read from Apple's page. Where the guidelines and the system's own apps leave a
choice, the choice is a proposal in `docs/adr/proposed/`.

Each section links the page it was read from. A sentence in it is what the page says, in other
words; "GitDesk:" starts what the shell does.

## Toolbars

[Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars)

- **A toolbar has three places.** At the leading edge are the controls that go back and that
  show or hide a sidebar, then the title. In the center are the common controls; these are the
  ones a user can customize, and the ones that go to the overflow menu as the window gets
  narrower. At the trailing edge are the items that must stay: buttons that open an inspector,
  a search field, a More menu, and the one primary action. Items at the trailing edge stay
  visible at every window size.
- **The overflow menu is the system's.** The system adds it when items no longer fit. An app
  adds none of its own, says which items give way, and avoids a layout whose items overflow at
  the window's default size.
- **Groups are few, three at most,** by function and by how often they are used. Items with a
  text label are kept apart from items with a symbol, by a fixed space.
- **Every item of the toolbar is also a command of the menu bar,** since a toolbar can be hidden
  or customized. Not every menu command needs an item.
- **A window has a useful title, which is not the app's name,** and is short, under 15
  characters. A title that says nothing can be left empty.
- **Standard components are preferred,** and symbols over text where a symbol says it.
- **A toolbar's item in macOS has no bezel of its own,** and a symbol in it is the system's,
  without a border such as a circle around it: the section of the toolbar is its container.
- **A button of two lines of text is a flexible-height push button,** of a view
  ([Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons)): a button
  of the window's frame is a toolbar's item, of the standard height, with one line.
- **Next to the title, the toolbar can have a menu of what acts on the document as a whole.**
- The page says nothing of a toolbar's items in relation to the panes of a split view under it.

- In AppKit, the standard items `.toggleSidebar` and `.sidebarTrackingSeparator` put the
  sidebar's button over the sidebar and the items after them beside it, 8 points right of its
  divider, at every width. A further `NSTrackingSeparatorToolbarItem` on another divider holds
  only while the items before it fit the pane under them; where they don't, it is a plain
  separator after them, with a line, away from its divider
  ([ADR 0219](../adr/index.md#0219)).

GitDesk: the toolbar is an `NSToolbar` (`shells/macos/Sources/GitDesk/Toolbar.swift`) of two
sections. Over the sidebar, the button that shows and hides it, then the sidebar's tracking
separator. Beside it, over the list and the detail, one section: a flexible space, then at the
trailing edge the repository's button, the diff settings and the remote's button, the primary
action
([ADR 0213](../adr/index.md#0213),
[ADR 0219](../adr/index.md#0219),
[ADR 0226](../adr/index.md#0226)). The branches
and the worktrees are rows of the sidebar, not items of the toolbar. While the History is shown
and the core offers a comparison, the button that opens the list of the branches to compare with
stands in the toolbar's center, centered in the window where there is room, as the common control
of that view; it is no item of the trailing edge, which keeps what must stay. It is a pull-down
button as the repository's is: one line, the core's "Compare" while nothing is compared and
"Compare: topic" while the branch `topic` is, at most 220 points wide as the repository's button
is, a longer title cut in its middle as macOS cuts a name (see
[Outline views, lists and tables](#outline-views-lists-and-tables)), and a chevron. The menu
command's name, "Compare to Branch", is its accessibility label and its help, and the branch
compared its accessibility value; while the title is cut, the whole title is its help, as a cell
cut in a table shows it whole. Its list is built as
the list of repositories is (see
[A search field and a filter over a list](#a-search-field-and-a-filter-over-a-list)): the filter at
its top, then a row per branch with the core's counts against the current branch as the item's
badge ("2↓ 1↑"), as GitHub Desktop's rows have them, the branch compared checked, and End
Comparison after a separator while a comparison is shown. Branch › Compare to Branch ⇧⌘B, from any
area, shows the History and opens the list over it as a click on the button does, the focus in its
filter, as GitHub Desktop's command shows its list of branches with its filter focused. As the
window narrows the button goes to the system's overflow menu first, as a control of the center
does, then the diff settings, then the repository; the remote's button stays. An item in the
overflow menu is an entry there that does what its control does: the comparison's is Compare to
Branch with a submenu of the same branches, badges and End Comparison, without the filter; while
it is there, Branch › Compare to Branch shows the History alone. The window's title is not shown in the
toolbar, as
the repository's button names it. A main view of no repository shows none of the items. The
first and the last control of a glass keep 6 points from its ends: the repository's button
from its start, and the remote's button, whose last part is the button of its menu, the badge,
the time of the last fetch or its title, from its end. Each
button has the toolbar's height and one line: the repository's button is a pull-down button
(below) with the name of the repository open and a chevron, no symbol before it, and "Current
Repository" as its accessibility label. While the area Issues is shown, New Issue stands before
the repository's button: the symbol `square.and.pencil`, as Mail's and Notes' items that write
something new have it, with the core's "New Issue" as its label, help and accessibility label; it
is Repository › New Issue… ⌘I in the menu bar too (see [Keyboard shortcuts](#keyboard-shortcuts)).
After it, Sync Issues: the symbol of two arrows in a circle
(`arrow.triangle.2.circlepath`), the core's "Sync Issues" as its label and accessibility label and
its help, "Merge the issues of the remote, and push yours to it", or why it is withheld; while a
sync of the issues runs, a small spinner stands in place of its symbol, as the remote's button
shows a call of the remote, and the remote's button says what runs. Repository › Sync Issues ⌘R
does what it does. While the area Issues is shown, List | Board stands in the toolbar's center,
where the comparison's button stands over the History, and goes to the overflow menu first, as it
does ([A board of cards](#a-board-of-cards)).

## Sidebars and split views

[Sidebars](https://developer.apple.com/design/human-interface-guidelines/sidebars),
[Split views](https://developer.apple.com/design/human-interface-guidelines/split-views)

- **A sidebar is for moving between the areas of an app or its top-level collections,** such as
  folders or mailboxes. It shows two levels at most; what is deeper goes into a list between
  the sidebar and the detail.
- **The leading pane of a split view is where one navigates;** the next pane shows what the
  selection holds, and a third what that holds. Each pane that leads to the detail keeps its
  selection highlighted.
- **A sidebar's two levels are groups with a short label each,** succinct and descriptive, without
  needless words; a large hierarchy is grouped by disclosure controls, which keep the sidebar's
  height manageable. Its icons are familiar symbols, in the accent color unless a color says
  something.
- **A sidebar may float in the Liquid Glass layer,** with rich content extending beneath it.
- **A sidebar's icons are in the app's accent color by default,** and follow the accent color
  people choose in the system; a fixed color is for an icon whose color means something, used
  sparingly.
- **In macOS a sidebar's row height, text and symbols follow its size,** small, medium or large,
  which people choose in General settings as the sidebar icon size.
- **In macOS a sidebar may hide itself as its window gets narrower,** and show itself again as
  it widens, as Mail's does.
- **A sidebar can be hidden,** by a button or by Show Sidebar and Hide Sidebar in the View
  menu, whose title says which it does, and is not hidden to begin with. A pane that can be
  hidden has more than one way back: a toolbar button, a menu command, a shortcut.
- **Panes have a least and a greatest size** that keep the divider in sight, and the divider is
  the thin one.
- **Nothing critical is at the bottom of a sidebar:** a window is often moved so that its
  bottom is off the screen.
- The pages don't say whether a sidebar runs the full height of the window, nor how wide it is.
  In AppKit a sidebar item of an `NSSplitViewController` has the window's full height unless
  told otherwise (`allowsFullHeightLayout`).
- **A sidebar shown in a window too narrow for its panes widens the window** in AppKit: a
  sidebar item that expands prefers to shrink the panes beside it, and breaks that preference
  where they would go below their least widths
  ([NSSplitViewItem.CollapseBehavior](https://developer.apple.com/documentation/appkit/nssplitviewitem/collapsebehavior-swift.enum)).
  The pages have it collapse as the window narrows, as Mail's does, and float above content in
  the Liquid Glass layer, with the content extending beneath it; they don't have it laid over
  the panes beside it, and AppKit's split view has no item that is.
- **A group of a sidebar opens and closes by a disclosure control,** which keeps the sidebar's
  height manageable; it points to the trailing side while the group is closed and down while it
  is open, and a click switches the two
  ([Disclosure controls](https://developer.apple.com/design/human-interface-guidelines/disclosure-controls)).
  The pages don't say where a group's control sits nor when it shows. Finder's and Mail's sidebars
  show it at the trailing end of the group's header while the pointer is over the header: "move
  the pointer over the Smart Mailboxes section", Mail's help says, to find it
  ([Mail User Guide](https://support.apple.com/guide/mail/mlhlp1190/mac)). AppKit draws that
  control for a group row of a sidebar whose delegate shows the outline cell
  (`outlineView(_:shouldShowOutlineCellForItem:)`; its identifier is
  `NSOutlineView.showHideButtonIdentifier`), and without it the group can't be closed, by the
  keyboard either.
- **A button that acts on a view, such as one that adds or removes rows, is a square button**
  ([Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons)): it holds a
  symbol, not text, needs no label to introduce it, sits close to its view, within it or beneath
  it, so people know which view it affects, and is in a view, never in the window's frame or a
  toolbar. Its tooltip, shown on hover, is a brief phrase that says what it does.
- The pages don't say whether a group's header in a sidebar has a button, where in the header it
  sits, nor whether it shows always or only while the pointer is over the header. Mail's header
  of Favorites has one, Add Mailbox, "at the top of Favourites"
  ([Mail User Guide](https://support.apple.com/guide/mail/mlhle2e8ce37/mac)), a symbol without a
  border, which shows with the group's disclosure control while the pointer is over the header.
- **A sidebar's rows have familiar symbols,** SF Symbols where one fits; Finder and Mail give a
  folder the symbol `folder`. The pages don't say what marks a row at its trailing end; Mail has
  a mailbox's count there in secondary text, and Finder a volume's eject button.

GitDesk: the window of a repository is an `NSSplitViewController` of three panes
(`shells/macos/Sources/GitDesk/Window.swift`,
[ADR 0213](../adr/index.md#0213)): the
sidebar at the window's full height, the list and the detail. The sidebar lists the areas of the
repository, Changes, History, Issues, Stashed Changes while there is a stash, Reflog, where
HEAD was, as Tower lists its Reflog last among the views of the repository, and Files, the files
of the last commit, after it ([below](#a-file-beside-the-commits-of-its-lines)), each row with a
symbol in the accent color, its title, and its count beside it, of the changed files or of the
open issues, as Mail has a mailbox's; the row of the
area shown is selected, and selecting a row shows its area. Under the areas, the group
"Milestones" lists the open milestones of the repository's issues, each with a signpost, its
name and how many of its issues are done ("1/3") as its count; selecting one shows its issues
alone, its row selected in place of Issues
([ADR 0286](../adr/0286-issues-are-an-area-of-the-window.md)). Issues, the group Milestones and
Reflog are listed while View shows them ([The menu bar](#the-menu-bar)). Under it, the group "Pinned",
shown while the repository has a branch pinned, lists the branches the person pinned, flat, each
by its whole name, in the order of their names, as Finder's and Mail's Favorites are a group at
the top the person fills, kept to the sidebar's two levels; a pinned branch's row is as a row of
"Branches" is, and that group has no row of it
([ADR 0293](../adr/0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md)). Under it, the group
"Branches" lists the local branches as a tree, a name split at each `/` into folders, as
deep as the names go: a departure from the two levels, since a branch is a place the list shows
the commits of and its folders are the user's own hierarchy, which disclosure triangles group
([ADR 0215](../adr/index.md#0215)).
The group is shown while the repository has a branch. Selecting a
branch's row shows its history in the list; the row of the area shown or of the branch shown is
selected, never both. Under it, the group "Remote Branches" lists a row for each remote with a
branch known, titled by the remote's name with GitDesk's icon of a remote, which holds that remote's
branches as the same tree; the group is shown while a remote has a branch, and a
remote's row opens and closes as a folder does. Under the branches, the group "Worktrees" lists
the worktrees of the repository while it has more than the one it was opened in; a worktree's
row is a place the whole window changes to, so it is never selected, and a double click switches
to it ([ADR 0225](../adr/index.md#0225)). Under it, the group "Submodules" lists the
submodules of the working tree while it has any, as Tower's sidebar lists them; a submodule's
row is a repository of its own, not a place of this window, so it is never selected, and a
double click opens one initialized in a window of its own, as Tower's does; its header's button
adds one, as the header of Worktrees does ([decisions](../decisions.md)). Each group opens and
closes by AppKit's disclosure control at the trailing end of its header, shown while the pointer is over the header, as
Finder's and Mail's are; a group is open until the user closes it, and the group of a branch
selected opens, as a selection stays in sight. Which groups are closed is the shell's, as the
folders open are, kept for each repository across launches. The header of "Worktrees" has a "+"
just before that control, a borderless button with the symbol alone, in secondary color, whose
tooltip is the core's "New Worktree…": the square button, within the view it adds to, shown
with the control while the pointer is over the header, as Mail's Add Mailbox is, and there for
VoiceOver all the while; Repository › New Worktree… does the same. A branch's row and a
folder's have GitDesk's icon of a branch and the symbol `folder`, in the accent color as the
areas' are. The list is content: the changed files, the commits or the stash's files, with the
detail beside it, the diff, or the commit's details over its files and diff, a split view of
its own (`SplitView`). The sidebar is 180 to 280 points wide, 200 to begin with; the list 260
to 480 (240 in the history), 320 to begin with; the detail at least 360 (520 in the history).
Below the width of the three at their least, the sidebar collapses, and it comes back as the
window widens unless the user hid it. The toolbar's button, View › Show Sidebar / Hide Sidebar
and ⌃⌘S hide and show it; shown in a window narrower than the three panes, it widens the
window to their width, as AppKit's split view does, and lies over no pane. Whether the user hid
it and the widths of the sidebar and the list, the same for every area, are kept in the user
defaults as the user leaves them. A main view of no repository fills the window, with no
sidebar and no panes.

## Outline views, lists and tables

[Outline views](https://developer.apple.com/design/human-interface-guidelines/outline-views),
[Lists and tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables),
[Disclosure controls](https://developer.apple.com/design/human-interface-guidelines/disclosure-controls)

- **Data that has a hierarchy is an outline view; data that has none is a table.** The hierarchy
  is in the first column only.
- **A disclosure triangle points to the trailing side while what it holds is hidden, and down
  while it shows;** a click switches the two.
- **A click on a triangle opens that container alone; Option-click opens everything under it,**
  as in the Finder.
- **The containers people opened are kept,** and shown open again next time, so they don't have
  to find their way back.
- **A list that leads through a hierarchy keeps its selected row highlighted;** a list of options
  highlights a row only briefly and then marks it, with a checkmark for instance.
- **A single-column list without a column heading has a label or a header that says what it
  lists.** Column headings are nouns in title case without punctuation.
- **Alternating row colors are for tables and outlines of several columns,** wide ones above all.
- **Where editing makes sense, a single click on a cell edits it,** and a double click can do
  something else, such as opening the item; rows can be reordered, added and removed.
- **Text that doesn't fit can be cut in the middle,** keeping its start and end, rather than
  clipped. A long outline can have a search field in the toolbar.
- **A tooltip is brief, 60 to 75 characters at most, in sentence case,** says what the control
  it is on does, and seldom repeats the control's name
  ([Offering help](https://developer.apple.com/design/human-interface-guidelines/offering-help)).
  The pages don't say whether what a narrow row leaves out must stay reachable.
- **An outline view sits well at the leading side of a split view,** with what it leads to on
  the other side.
- AppKit: a table's or an outline's `clickedRow` is the row clicked, which its action and its
  double action read, and which says the row a contextual menu is for; where that row is one of
  those selected, the menu acts on all of them
  ([NSTableView.clickedRow](https://developer.apple.com/documentation/appkit/nstableview/clickedrow)).
- The pages don't say how tall a row is, how several rows are selected, which containers are
  open to begin with, what a list shows when it is empty, or what the keyboard does in an
  outline.

GitDesk: the changed files, the files of a commit and of a stash, and the commits are tables of
one column, without a heading, in the inset style (`ChangesScreen.swift`, `HistoryScreen.swift`,
`CommittedFiles.swift`). The changed files and the commits have a header over them. The rows of files are 28
points tall, one selected at most; the rows of commits 44 points, several selected at once. No
row alternates its color. A file's name is cut in the middle and its folder at its head. A
right click on a row asks the core for the row's menu. Space includes or leaves out the changed
file selected, as its checkbox does (see [Accessibility](#accessibility)). The sidebar is an outline view in the
sidebar style (`Sidebar.swift`; see [Sidebars and split views](#sidebars-and-split-views)): the
areas, then the groups Branches, Remote Branches, Worktrees and Submodules, whose headers have the sidebar's
disclosure control and whose remotes and folders have disclosure triangles; the group
Milestones has the same header. A remote or a folder
starts closed; one that holds the branch checked out or the
branch shown opens as that row shows. A click on its triangle or on its row opens or closes it,
and Option opens or closes everything under it; a remote or a folder is never selected and has
no menu. Those open are the shell's, kept by the row's id, for each repository, across
launches. A click on a branch, local or a remote's, shows its history, a double click checks it
out, and a right click asks the core for the menu of the row clicked, whatever is selected;
typing selects the row whose title starts with what is typed. Commits dragged from the history
and dropped on a local branch's row are cherry-picked onto it, the row highlighted as the drop
target and the pointer showing a copy; a remote's branch, a remote and a folder take no drop.
A branch's row has a symbol, or a checkmark in its place where the branch is checked out, as
GitHub Desktop marks the current branch ([decisions](../decisions.md)); its title, the last part
of its name, with the whole name as its help; and the marks of the core, "Default", "Not
published", "Fully merged", "Stale", "Behind parent" and the worktree that has it, as Tower marks a
branch at the
end of its sidebar row ([decisions](../decisions.md)), or on a remote's branch "Default" and
"Tracked by" the
local branch, in secondary text at its trailing end, as Mail has a mailbox's count. The title
comes first: a mark shows only
while the row has room for the whole title and it, and as the sidebar narrows the marks give way
one by one, the last first. Only once no mark is left is the title cut, in
the middle, as the page advises over clipping. A worktree's row is drawn so too: its
icon, or the checkmark on the one open, the folder's name, its path as its help, and the
marks of the core, what it has checked out, "Locked" and "Folder missing"; a click on it does
nothing, a double click switches to it, and a right click asks the core for its menu. A
submodule's row is drawn so too: its icon, its path, its folder as its help, and the marks of
the core, the short sha of the commit it has checked out, then "Not initialized", "New commits"
or "Conflicted" where it is not at the commit the repository records; a click on it does
nothing. The list of
repositories of the toolbar is a menu (see [Context menus](#context-menus)). The changed files'
header names the branch they are on at its trailing end, as the core words it ("Branch: main").
Where the diff has no rows, its pane shows a symbol and a sentence of the core that says why.

## The graph of a history

[Color](https://developer.apple.com/design/human-interface-guidelines/color),
[Charts](https://developer.apple.com/design/human-interface-guidelines/charts),
[Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility),
[The menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar)

The pages have no graph of a history; these are theirs on colour, charts and the View menu.

- **System colours, which adapt to light and dark and to Increase Contrast,** for marks that
  tell series apart; red and yellow are kept for what warns or is hard to see on white.
- **Colour is never the only carrier of a meaning:** what a mark tells is said in text too, and
  a chart that only decorates says nothing to VoiceOver beside what the row says.
- **Marks of one series keep one colour from row to row,** and a chart keeps its marks aligned,
  so the eye follows a line.
- **View holds the options of how a window's content is shown,** as Finder's Show View Options
  and its sorts: an attribute in effect is checked, and items of one choice are checked one at a
  time.
- The pages don't say how wide a lane is, how many are drawn, or how a line that changes lanes
  bends.

GitDesk: the history draws the graph of its commits at the leading side of each row, before the
initials (`GraphView` in `CommitCell.swift`), as Tower draws it beside its commits
([decisions](../decisions.md), "The graph of the history"): each lane 14 points wide, at most 12
drawn, the column as wide as the most lanes a row of the list reaches; the lines 2 points wide,
a line that changes lanes bent over half a row, the dot of a commit 9 points across, a merge's
hollow. The core lays it out, a row's lanes and lines, and numbers their colours; the shell draws
the numbers in eight system colours, blue, orange, green, purple, pink, teal, indigo and brown.
The rows of the list touch, so a line goes on from one row to the next. On a row selected in the
key window the row's part of the graph is drawn in the colour of text on the selection, as the
row's text is, which no lane's colour vanishes into. The graph says nothing
to VoiceOver: the row's summary and its mark of a merge say what it shows. View › Show Commit
Graph shows or hides it, checked while it shows, and Sort Commits by Date and Sort Commits by
Topology order the commits, the one in effect checked, in every window; they are enabled while
the history is shown. A search, a file's history and a comparison draw no graph: their commits
are not a whole history.

## A list that people add to

[Lists and tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables),
[Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons)

- **Add and Remove are buttons under the list,** small square buttons, with + and − and no
  words, joined to its lower edge, as the system's settings list accounts and login items: the
  page of buttons names a gradient button for an action of a view such as adding or removing
  its rows. Their help names what they do.
- **What is added is selected,** so that people can name it at once; Remove takes out the row
  selected and is dimmed while none is.
- **The details of the row selected are beside the list,** where they are few, rather than in a
  sheet each row opens; the list is short enough to see whole.
- The pages don't say what is selected after a row is removed, nor whether a new row starts
  with a name of its own.

GitDesk: the settings' pane Templates (`Settings.swift`, `NameList`) is a list of the
templates by name, + and − under it, beside the Name and the Message of the one selected, which
apply as each is left ([Settings](#settings)); under the Message, as a form's hint under its
field, the core's line on how a template is read: its first line is the summary, a line that
starts with # is left out, and text in angle brackets is a placeholder. The first template is
selected as the pane opens. A new installation has one, Conventional Commits. + adds "New
Template", or "New Template 2" and on where that name is taken, and selects it; − removes the
template selected and selects the next, else the one before; with none selected the fields are
empty and dimmed. The pane Repositories is drawn the same (`NameList`, of the kind `groups`): the
groups of the repositories by name, + and − under them, beside the Name of the one selected and,
under it, the repositories GitDesk keeps, each a row with its name, its folder as its help, and a
pop-up button of its group, None and the groups by name
([ADR 0296](../adr/0296-repositories-are-kept-in-groups-the-person-names.md)). A repository's row
dragged onto a group moves it there, as its pop-up's choice does: the list of the groups
highlights the row under the drag and takes no drop between two rows, as a destination shows a
cue only where the drop is valid ([A drop within a list](#a-drop-within-a-list)); the drag carries
the table's image of the row. The pop-up is the drag's second way, which the page of drag and
drop asks for, and shows each repository's group at a glance; its None alone takes a repository
out of every group, as the list of the groups has no row for none and a drag out of a list takes
nothing away on macOS. + adds "New Group", numbered as a template is; − removes
the group selected, its repositories in none then; a name that is empty or another group's,
whatever the case, shows its error and saves nothing. The sheet Custom Tools of the settings is
the same list (`NameList`, of the kind `customTools`), of the diff and merge tools the person
added, which starts empty: + adds "New Tool", with no command, and selects it, the hints under
the commands name the variables git sets for them, and the first tool is selected as the sheet
opens ([Settings](#settings)).

## A list renamed in place and reordered

[Lists and tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables),
[Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets),
[Drag and drop](https://developer.apple.com/design/human-interface-guidelines/drag-and-drop),
[Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons)

- **People can edit the text of a row where it stands,** where it is short and a name, rather
  than in a field beside the list; Finder renames a file in place, its name in a field over the
  row, the text selected, and Escape gives the name back.
- **Add and Remove are small square buttons joined under the list,** + and − with no words, as
  the system's settings have them ([A list that people add to](#a-list-that-people-add-to)).
- **People like to reorder a list,** and a drag within it moves the row; the table draws the line
  between two rows where it would land, and the row dropped stays selected
  ([A drop within a list](#a-drop-within-a-list)).
- **Every drag has a command that does the same,** a menu item and keys, for people who don't
  drag.
- **A sheet holds a short task** with Cancel and the button that finishes it, the default one.
- **Return presses the default button of a sheet,** and in a text field it ends what is typed
  there; Tab moves the focus to the next control, as the keyboard's navigation goes.
- The pages don't say how a row that is refused shows it, where the keys of a move are, nor which
  key starts to edit a row in place where Return is the sheet's: Finder's Return renames, but
  Finder has no default button.

GitDesk: the sheet Edit Columns (`ColumnsSheet`, `ColumnsSheet.swift`) edits the board's columns,
the workflow states the settings name ([A board of cards](#a-board-of-cards)), as a sheet of 480
points ([Sheets, popovers and alerts](#sheets-popovers-and-alerts)): its title, then the states in
a bordered table of one column without a header, 8 rows high, a row each, + and − joined under it;
under them in red the first row's refusal, as a form's field has its error under it; then the
core's note on the states removed that issues are in, in secondary text after a yellow warning
symbol, as the Switch Branch dialog warns; Cancel and Save, the default one, at the trailing end.
Save is dimmed while the list is as it opened or a row is refused. A row is its state's name,
which a click on the row selected or a double click edits in place, as Finder's names are, and
Tab from the list, the next control in the keyboard's order being the name of the row selected;
each keystroke is sent, so a refused name shows at once. In a name, Escape gives back the name it
had and Return ends the edit, each back to the list with the sheet open; Tab ends it and goes on
to the next control, Shift-Tab back to the list. A
refused row has a red exclamation mark at its trailing end, the refusal as its help. + adds a row
last, the core's "new-state", selected and its name being edited; − removes the row selected and
selects the next, else the one before, dimmed while none is selected or one row is left, as the
list names one state at least. A row dragged within the table moves where the table draws its
line, and stays selected. The drag's second way is the row's context menu, Move Up, Move Down and
the list's Remove, and ⌥⌘↑ and ⌥⌘↓ on the row selected, the keys of the board's Move Up and Move
Down. With no name edited, Escape cancels and Return saves.

## A list whose rows nest

[Outline views](https://developer.apple.com/design/human-interface-guidelines/outline-views),
[Lists and tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables),
[Disclosure controls](https://developer.apple.com/design/human-interface-guidelines/disclosure-controls),
[Layout](https://developer.apple.com/design/human-interface-guidelines/layout)

- **Rows that hold rows are an outline view,** a table with disclosure triangles that show the
  levels under a row; data with no hierarchy is a table. The hierarchy is in the first column.
- **A row under another is indented:** people take what is indented as belonging to the row
  before it, and what is aligned as related.
- **A container's triangle points to the trailing side while what it holds is hidden and down
  while it shows;** a click on it opens that container alone, Option-click everything under it.
- **The containers people opened are kept** and shown open next time, so they needn't find their
  way back.
- **A list that leads somewhere keeps its selected row highlighted,** to show the path taken.
- **A single column without a heading has a label or a header that says what it lists.**
- **Row text is short:** a long item shows its title in the list, its content in a detail view
  beside it. Text that doesn't fit is cut, best in the middle where its ends tell items apart.
- **An outline sits well at the leading side of a split view,** with what it leads to beside it.
- The pages don't say whether a container's own row can be selected, whether containers start
  open, nor what a row of two lines shows under its title. Finder's list view selects a folder's
  row and opens it by its triangle, and starts with every folder closed.

GitDesk: the issues of the area Issues are an `NSOutlineView` of one column, in the inset style,
as the commits are a table (`IssuesScreen.swift`): a row of 44 points, the issue's title on its
first line and under it, in secondary text, its short id, its ids on the forges ("gh#40") in the
short id's monospaced font, its labels as tinted capsules and
"Blocked" on an orange one, a word beside the color. A sub-issue is a row under its parent's,
indented by AppKit's step of the outline; a parent's row has the triangle and, at its trailing
end, how many of its sub-issues are done ("1/3") in secondary text with digits of one width, as
the sidebar has a count. Unlike a folder of branches, a parent is an issue: a click selects it
and shows it in the detail, and its triangle alone opens and closes it, with Option everything
under it, as Finder's folders do; the arrow keys open and close it too, as AppKit's outline
does. A parent starts closed, as a folder of branches does, and one that holds the issue
selected opens as that issue comes into the list, so a selection stays in sight. Those open
are the shell's, kept by the issue's id for each repository across launches, as the sidebar
keeps its folders (`issues.folders.<path>`), and not under a UI script. The header over the
list names what it lists, "Issues" or the milestone's name, and counts it ("3 open issues"), as
the history's header does; while it lists none, the core's sentence says why, in secondary text
under the header.

## A board of cards

[Collections](https://developer.apple.com/design/human-interface-guidelines/collections),
[Scroll views](https://developer.apple.com/design/human-interface-guidelines/scroll-views),
[Split views](https://developer.apple.com/design/human-interface-guidelines/split-views),
[Segmented controls](https://developer.apple.com/design/human-interface-guidelines/segmented-controls),
[Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars)

- **A collection shows an ordered set of items in a row or a grid,** the standard layouts people
  expect, not a custom one that draws attention to itself. Text is easier to read in a list,
  which is why a collection of text is laid out as few lines as it needs.
- **An item is easy to choose:** padding around it keeps its focus and its selection in sight,
  and nothing overlaps. Its layout doesn't change while people work in it, unless they asked.
- **A scroll view is not put in another of the same orientation;** a horizontal one in a vertical
  one, or the reverse, is fine. Content that goes on past the edge shows partly at the edge, so
  people see there is more.
- **A selection made out of sight is scrolled into view,** only as far as needed.
- **A split view keeps the selection highlighted in each pane that leads to the detail,** and its
  panes have least widths that keep the divider in sight, with the thin divider.
- **A segmented control in a toolbar may switch views,** where in the main area a tab view would:
  text or symbols, nouns in title case, a tooltip on each segment.
- **Every item of the toolbar is a command of the menu bar too.**
- The pages don't say how a board of columns is laid out, how wide a column is, how a column
  that takes no item is told apart, nor what the arrow keys do between columns. Reminders' column
  view lays sections side by side, each under its name, the board scrolling sideways, each column
  by itself; Finder's View menu has its layouts as items with a checkmark on the one shown.

GitDesk: the area Issues lays its issues out as the list or as a board
(`IssuesBoard.swift`), chosen by List | Board, a segmented control of one choice in the toolbar's
center while the area is shown (`IssuesLayout.text`, each segment's tooltip its item of View,
`IssuesLayout.item`), where the comparison's button stands over the History, as the common
control of the view; and by View › Show as List and Show as Board, checked as each is shown,
without keys, as ⌘1 to ⌘6 are the areas'. In the overflow menu it is an item with the two as its
submenu. The board takes the list's place and fills the window beside the sidebar while no card
is selected; a card selected shows the issue in the detail, as the list's row does, in a pane at
the trailing side of the board, 360 points wide at least, a thin divider between them, the board
keeping the rest. Over the board stand the list's search field, as wide as a column, Open and
Closed and the labels' pop-up button in one row, then the header with what is listed and its
count; under it the status lines, as under the list. The filter picks the cards as it picks the
rows. Each column is 260 points wide, 12 apart, under a header of its name and its count in
secondary text with digits of one width; it scrolls its cards by itself, and the board scrolls
sideways where the columns don't fit: two scroll views across each other, never two of one
orientation. A column is a rounded field of the quaternary fill, its cards on it. Done work has a
checkmark in a circle before its name; a workflow state only an issue names, which takes no card
of another column, has no fill and its name in italics, a shape beside the colour. A column with
no card says the core's words, "No issues", "Done work is hidden" or "Open work is hidden", in
secondary text in its middle. A card is a rounded rectangle of the control background with a
hairline edge: the title in medium weight, two lines at most, cut at the end of the second; under
it the short id and the forge ids in the list's monospaced secondary text, and how many of its
sub-issues are done at the trailing end; then the labels and "Blocked" as the list's row draws
them; then the people it is assigned to in secondary text. The card selected is drawn as a row
selected is: on the accent colour with white text while the board has the focus in the key
window, on the grey of an unemphasized selection otherwise. A click on a card selects it and
gives the board the focus; the arrow keys move the selection, up and down within a column and
left and right to the card at the same place in the next column that has cards, as a
collection view's selection moves, and the card selected is scrolled into view. VoiceOver reads
each column as a list named by its name, and each card as a group named by its title, with its
state as its value.

[Drag and drop](https://developer.apple.com/design/human-interface-guidelines/drag-and-drop), as
read for a card moved (see also [A drop within a list](#a-drop-within-a-list)):

- **A drag starts once the pointer moved about three points with the button held,** and shows a
  translucent copy of what it carries at once, so the destinations stay in sight under it.
  Selecting and dragging are one motion, without a pause between them.
- **A destination shows an insertion point only where the drop is valid,** one at a time, and
  nothing where it is not; the cue goes as the drag leaves.
- **A container with more than it shows scrolls while the drag is over its edge,** and stops as
  the drag leaves it.
- **A drop that can't be made sends the item back to its source,** while the source is in sight.
- **A move within one container is what people expect;** dropped content stays selected where it
  went.
- **Every drag has a menu command that does the same,** for people who can't drag, and the keys
  of Full Keyboard Access.
- The page doesn't say how a board shows where a card lands, nor what a key moves.

GitDesk: a card is dragged to a place in its column or in another, within the window. The drag
starts once the pointer moved three points from where it was pressed, which first selected the
card, so a click still selects it; it carries the card's image, drawn as a card not selected, at
the opacity the system gives a drag, and a type of the app's own with the issue's id, which no
other window and no other app takes. A column under the drag shows the place the card would land
as a table shows a drop between rows: a line across the cards' width, 2 points thick, square at
its ends, in `selectedContentBackgroundColor`, in the middle of the gap between two cards, over
the first or under the last, at the top of a column with none. It shows none, and the drop is
refused, where the card can't land, as the board's model says: at the card's own place, in a
column that takes no card of another (`takesCards`), in done work for a card that stays open
(`staysOpen`, an issue under it is open), and in a workflow state for a card that stays done
(`staysDone`, an issue above it is closed). A column scrolls its cards while the drag is within
24 points of its top or bottom edge, and the board scrolls sideways while it is within 24 points
of its leading or trailing edge. The drop sends the move, and the card shows at its place at once,
still selected; Escape, or a drop where none is taken, slides the image back to the card, as the
system does.

The drag's second way is a menu: a card's context menu, from a secondary click on it, and the
menu Issue of the menu bar, after Commit, for the card selected (see
[The menu bar](#the-menu-bar)), have Move to, a submenu of the board's columns in their order,
the column the card is in checked and dimmed, as a menu of choices of one value marks the value
taken, and those where it can't land dimmed; then Move Up and Move Down, which move it one place
within its column, above the card over it or under the card under it. A card moved to another
column lands last in it. In the context menu, which hides what doesn't apply, Move Up is absent on
the first card of its column and Move Down on the last; the menu Issue shows them always, dimmed
there and while no card is selected or the issues are laid out as the list. While the list is
shown, its Move to lists the columns for the issue the list has selected, as the detail's
workflow state does ([Picking the values of a field](#picking-the-values-of-a-field)); with no
issue selected it has no submenu. Move Up is ⌥⌘↑ and Move Down ⌥⌘↓, keys no item of the
system's text editing or of GitDesk takes, as Option with Command is for the rarer commands; the
context menu shows no keys.

## A search field and a filter over a list

[Search fields](https://developer.apple.com/design/human-interface-guidelines/search-fields),
[Segmented controls](https://developer.apple.com/design/human-interface-guidelines/segmented-controls),
[Pop-up buttons](https://developer.apple.com/design/human-interface-guidelines/pop-up-buttons)

- **A search field has a search icon, a clear button and a placeholder** that says what can be
  searched. Searching starts as people type, the results refined with each character.
- **In macOS a search field goes at the trailing side of the toolbar** where it searches across
  the panes of a split view, as Mail's and Notes' do, and **at the top of the list it filters**
  where it filters that list alone, apart from the detail beside it, as Settings' sidebar has it:
  over the list, so it reads as of that list.
- **A scope bar or tokens narrow a search** among clearly defined categories, starting from the
  broader scope.
- **A segmented control offers closely related choices that affect a view,** one choice or
  several; it either selects or acts, never both, and holds text or symbols, not both. Its
  labels are nouns in title case, its segments of about one width, five to seven at most; with
  text labels it needs no introductory text. In macOS a tab view, not a segmented control,
  switches views in the main area, and each segment has a tooltip where the app has tooltips.
- **A pop-up button is for a flat list of exclusive choices,** with a useful default, whose
  choices people can guess from a label or from the item it shows; it saves room where the
  choices needn't all show.
- The pages don't say how a filter and a search field stand together over a list, nor what a
  list says when its filter hides everything.

GitDesk: over the issues, a search field the width of the list (`NSSearchField`, the core's
placeholder "Search"), which sends `issues.search` at each keystroke, and empty from its clear
button and Escape, and shows the model's text while it isn't typed into, as the filter of the
changed files does; under it, Open and Closed, a segmented control of one choice
(`IssueState.text`) at the leading side, which filters the list and switches no view, and at
the trailing side a pop-up button of the labels, whose first item, "All Labels", is the default
and whose others are the labels the issues have, the one the list is filtered by shown; it has
the core's "Label" as its accessibility label and tooltip, and no introductory label, which the
list's narrow width has no room for and which "All Labels" makes needless. The filter and the
search are the core's: the shell filters nothing. While the filter shows no issue, the list
says the core's sentence why.

GitDesk: over the commits of the history, a search field the width of the list, alone at its
top, as the search of the issues is over its list: it searches that list
alone, apart from the commit's detail beside it, and the toolbar's trailing side, where Tower has
its search, is for a search across the panes. Its placeholder is the core's "Search by message
or SHA", which says what it searches, and it is also its accessibility label. It sends
`history.search` at each keystroke, is emptied by its clear button and Escape, and shows the
model's text while it isn't typed into, as the search of the issues does. The header under it
counts what the search found, "3 commits found", or says "No commits found". It is dimmed while
a comparison is shown, whose tabs are lists of their own, and while commits are moved. Edit ›
Find › Find… ⌘F gives it the focus, its text selected, where no text of a diff has the focus,
as ⌘F goes to the search field of Finder's and Mail's windows, which have no find bar: the
search field is what the history has to find with. It is dimmed while the field is.

GitDesk: a file's history narrows the list of the history to the commits that changed the file,
as a scope narrows a search. The pages name a scope bar or tokens in the field for that; a token
of an `NSSearchField` is no control AppKit has, and Tower narrows its list by the field's
category File. Under the search field and over the count, a bar of the height of a pane's header,
as the hint of a move of commits is, names the scope: the symbol of a document (`doc.text`), the
core's "History of src/app.zig" in the label's colour, its middle truncated so the file's name
stays, and at its trailing side the small button "Show All Commits", the core's words, which
ends it. The search field stays: its text searches the file's commits, and its clear button and
Escape list them all again. One commit selected shows the file's diff alone, without the list of
its files, as Tower's list of a file shows its changeset.

GitDesk: the commits of one person narrow the list of the history as a file's history does, a
scope of the search, and the pages' scope bar and tokens hold for it as for a file: a token of an
`NSSearchField` is no control AppKit has, and a scope bar, as Finder's search has under its field,
picks among scopes a list always offers, not one a person chose elsewhere. Tower narrows its list
by the field's category Author. Under the search field and over the bar of a file's history, as
the scope that is set first, a bar of the same kind names who: the symbol of a person (`person`),
the core's "Commits by Ada Lovelace" in the label's colour, wrapped to a second line in the bar's
height where the list is narrow, as the sentence of a branch behind its parent is, its end
truncated past two lines with the whole as its tooltip, and at its trailing side the small
button "Show Everyone's Commits", the core's words, which ends it. View has the same item after
the history's options, dimmed while the list holds everyone's commits. The search field and a
file's history stay with it: the header under them counts "2 commits by Ada Lovelace", or says
"No commits by Ada Lovelace", as it says "No commits found" of a search. A commit's menu ends
with "Show Commits by Ada Lovelace", which sets it to the commit's author, absent where the list
holds that person's commits already.

GitDesk: the history of the current branch while it is behind its parent has a bar of the same
kind under the search field, over the count: the symbol of a branch (`arrow.triangle.branch`), the
core's "feature/ui is 2 commits behind its parent feature/api." in the label's colour, wrapped to
a second line in the bar's height where the list is narrow, as a sentence is not cut in its middle,
its end truncated past two lines with the whole sentence as its tooltip, and at its trailing side
the small button Restack, which restacks it as the item of its menu does. It is the notice of a
state of the list, as the bar of a file's history is, and not an alert: nothing is asked until the
button is clicked
([ADR 0299](../adr/0299-a-branch-is-stacked-on-its-parent.md)).

GitDesk: the list of repositories, which is a menu (see [Buttons, text fields, pop-up buttons
and toggles](#buttons-text-fields-pop-up-buttons-and-toggles)), has a search field at its top, in
an item of its own as the Help menu has its search, inset as the menu's rows are, with the core's
placeholder "Filter".
It has the focus as the menu opens, its text selected, so that typing filters at once, as GitHub
Desktop's field over its list does; it sends `repositoryList.filter` at each keystroke, and the
menu's rows under it are drawn again from each event while it is open. While the filter matches
no repository, a dimmed item says the core's sentence, "Sorry, I can't find that repository".
Return picks the first repository shown while the field has a text; Escape closes the menu, as
it closes any menu. Where groups hold repositories, the menu's rows are in sections, each under
a section header (`NSMenuItem.sectionHeader`) with the group's name and after a separator, the
repositories of no group last under "Other", as the Menus page groups related items between
separators; the filter keeps in each section the repositories it matches, and a section with
none goes with its header. The menu ends with Edit Groups…, after a separator, which opens the
settings at the pane Repositories
([ADR 0296](../adr/0296-repositories-are-kept-in-groups-the-person-names.md)).

GitDesk: the list of the branches to compare with, the menu of the toolbar's button of the
comparison (see [Toolbars](#toolbars)), has the same filter at its top, which sends
`compareList.filter`. It keeps the branches whose name it matches, ranked as the list of
repositories ranks them; while it matches none, a dimmed item says the core's sentence, GitHub
Desktop's "Sorry, I can't find that branch". Return picks the first branch shown while the field
has a text, and Escape closes the menu. Each window keeps the filter's text while the menu is
closed.

## A status line under a list

[Windows](https://developer.apple.com/design/human-interface-guidelines/windows),
[Progress indicators](https://developer.apple.com/design/human-interface-guidelines/progress-indicators),
[Feedback](https://developer.apple.com/design/human-interface-guidelines/feedback)

- **A bottom bar holds a small amount of information about the window's content or its
  selection,** as Finder's status bar counts the items, those selected and the space left on the
  disk. Nothing critical goes there, nor an action, since a window moved off the screen's edge can
  hide it; more information wants an inspector.
- **Status goes near what it is of,** and only where it is needed.
- **A spinner says that something runs whose length isn't known,** where a bar would say how far
  it is; where it can be halted, people can halt it.
- The pages don't say how a status of one pane of a split view stands under it, nor how a line
  that asks for an action elsewhere is marked.

GitDesk: under the list of issues, after a separator across the list, the core's lines of what is
not in step with the remote, each in small secondary text, while the model has it: "3 issues not
pushed" after the symbol of an upload (`arrow.up.circle`), and under it "2 issues could not be
merged by themselves: resolve them with git issue" after a yellow warning symbol, as a sheet
warns, which wraps at the list's width. Neither is a button: the toolbar's Sync Issues acts, and
the second line says what to do outside the app. With neither, the line takes no room and the
list reaches the window's bottom. The line is of the list's pane alone, as Finder's status bar is
of its window, and holds no count the header has.

## A detail of labelled fields

[Labels](https://developer.apple.com/design/human-interface-guidelines/labels),
[Text views](https://developer.apple.com/design/human-interface-guidelines/text-views),
[Layout](https://developer.apple.com/design/human-interface-guidelines/layout),
[Boxes](https://developer.apple.com/design/human-interface-guidelines/boxes)

- **Text people don't edit is a label;** a large amount of text is a text view, which scrolls.
- **Label colors give the relative importance:** the primary for what matters most, the
  secondary and tertiary for what is less, as the system defines them.
- **Useful text is selectable,** so people can copy it: an error, an address, a serial number.
- **What matters most is at the top and the leading side;** elements are aligned so they scan,
  and related ones grouped by space, a container or a separator.
- **A box groups related content** and is small beside its view; padding and alignment, not
  boxes in boxes, group within it. A title, where it helps, is a short phrase over the box.
- The pages don't speak of a link that leads within the app, nor of how the label of a value
  stands beside it. A form of macOS, as Finder's Get Info and the settings, has each label at the
  trailing side of a column before its value.

GitDesk: the detail of the issue selected is a view that scrolls (`IssueDetailView`): its title,
large and semibold; under it a line of its short id, its ids on the forges, Open or Closed on a
tinted capsule, its
workflow state with the menu that moves it ([below](#picking-the-values-of-a-field)), its author
and its date, each a separate label in secondary text, as the
commit's details have theirs; then its fields in a grid, each label at the trailing side of a
column in secondary text, its value beside it: Labels as capsules, the milestone's name, and
Parent, Blocked by and Blocks, an issue each to a line, its short id and its title, the title a
link: a borderless button drawn in the system's link color, which sends `issue.select`, with a
mark of Open or Closed before it whose label and help are `IssueState.text`. A field that is
changed there shows while it is empty too, with its picker ([below](#picking-the-values-of-a-field));
Blocks, which is not, is left out where it names none. Commits, last, lists the commits related to
the issue, a commit to a line: its short sha in monospaced secondary text, "Fixed by" in semibold
before the one its Fixed-By names, its summary as such a link, which sends `issue.commit.select`
and shows it in the History, then its author and its date in secondary text; it is left out where
there are none. Under a separator the description, then
each comment under its author and date, after a separator, each a text view that is selected and
not edited, drawn as the editor draws it ([below](#a-text-read-as-it-was-written)). The title and
the description are edited in place
([below](#a-text-edited-in-place)), and the comment field closes the page
([below](#a-comment-field-under-a-text)). While no issue is selected, the pane shows a symbol and
the core's sentence in the middle, as the diff does where it has no rows: "No issues yet" or "No
issue selected", with New Issue… under the first.

## A link in text

[Color](https://developer.apple.com/design/human-interface-guidelines/color),
[Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility),
[Labels](https://developer.apple.com/design/human-interface-guidelines/labels)

- **A link is drawn in the system's link color,** the color macOS defines for links.
- **Information is conveyed with more than color,** so a link is told from the text around it by
  more than its color.
- **Useful text is selectable,** so people can copy it.
- The pages don't say how a link in text looks besides its color, nor what the pointer is over
  it. AppKit draws a link of a text view by its default attributes: in the link color,
  underlined, the pointer a pointing hand over it; Mail and Notes draw the links of a text so, and
  follow one at a click.

GitDesk: the summary and the description of the commit the history shows are text views that are
selected and not edited, the summary as tall as its text and the description in its box, each
with the links the core found drawn as AppKit draws a link, in the link color, underlined, the
pointing hand over it, and the link's help as its tooltip: the address it opens, or the title of
the issue it selects. A click on a link sends it (`commit.link.open`, `commit.link.issue`), and
a drag over the text selects it, the links' text too.

## A text edited in place

[Text fields](https://developer.apple.com/design/human-interface-guidelines/text-fields),
[Text views](https://developer.apple.com/design/human-interface-guidelines/text-views),
[Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons)

- **A short text is a text field, a long one a text view;** a field is about as wide as what it
  takes, and a text view of any height scrolls what it can't show.
- **Text people edit is checked when it makes sense:** a value that must be one thing before
  people move on is checked at once.
- **The primary button is the one most likely chosen, and answers Return;** in a temporary view,
  a sheet, an *editable view* or an alert, it ends that view as Return presses it. A destructive
  action is never primary.
- **A push button that opens another view ends with an ellipsis;** one that acts where it is has
  none.
- The pages don't say how an edit begins in a view that shows text, nor where its buttons go.
  Contacts shows a card read only, with Edit; editing turns its values into fields in place, and
  Done ends it. Reminders and Notes edit at a click, with no buttons.
- **A text view shows multiline, styled text,** which may be edited, and keeps it legible: several
  fonts are used with care for readability.
- **The Format menu adjusts the formatting of the text that has the focus,** its Font submenu
  with Bold and Italic among its standard items; an app that edits no formatted text leaves it
  out. **Bold is ⌘B and Italic ⌘I,** each setting the style of the selection or turning it on and
  off; ⌘U underlines, ⌘T shows the Fonts window
  ([Keyboards](https://developer.apple.com/design/human-interface-guidelines/keyboards)).
- **Every control of a toolbar is a command of the menu bar too,** as a toolbar can be hidden
  ([Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars)); a
  checkmark marks in a menu the attribute in effect.
- The pages don't say how a text that is stored as Markdown is styled, nor which styles a field
  of a detail offers. Notes offers what a note holds, no more: its Format menu has Title,
  Heading, Subheading, Body, Monostyled, the lists, Block Quote and Checklist, each checked where
  it is in effect, and Font › Bold, Italic, Underline and Strikethrough; ⌘K adds a link, as in
  Mail and Pages; Tab and ⇧Tab indent and outdent an item of a list, Return continues the list
  and Return on an empty item ends it, ⇧Return breaks a line within the item, and a click on the
  circle of a checklist's item checks it. Mail's message has a bar of format controls over the
  text, which its toolbar shows and hides. A text pasted from elsewhere keeps the styles the
  editor knows; Paste and Match Style takes none.

GitDesk: the title and the description of an issue are each edited apart, as the core holds an
edit of each. Beside the title, at its trailing end, and beside the heading "Description" over the
description, a small borderless Edit button begins the edit (`issue.text.edit`), offered as the
core offers it; an issue with no description shows the heading and Edit alone. While it is edited,
the title is a text field in the title's font, as wide as the page, and the description a text
view in a box drawn as a text field's, in the system font, at least five lines tall and growing
with its text to twenty, then scrolling, so a long one doesn't grow the page past sight. Under the
field, at its trailing end, Cancel then Save: Save is the primary button, Return presses it in the
title and ⌘Return in the description, where Return breaks a line; Escape presses Cancel in either.
The field takes the focus as the edit begins, its text selected for the title, the cursor at its
end for the description. The title's error, "Required" or "Write the title on one line", stands
under it in red, as a form's field has its error, and Save is dimmed while the form says so. Where
another changed the description since the edit began, the core's sentence stands over the field,
in secondary text after a yellow warning symbol, as a choice of a confirmation warns, and the
description shown under it is the text as it is now; the field keeps what the person typed.
Clicking elsewhere ends no edit: the edit stays until Save or Cancel, or until another issue is
selected, as the core holds it.

The description is edited as it looks, as Notes edits a note
([ADR 0303](../adr/0303-an-issues-text-is-a-document-read-from-markdown.md)), with what the
editor knows and nothing else: a heading larger by its level, the largest of them smaller than
the issue's title, and bold; bold, italic and struck-through text; code in the monospaced font
on a rounded fill of the system's quaternary fill; a link in the link color, underlined, its
address its help, which a click doesn't follow, as the text is being written: the click places
the caret; a list's items indented by their depth, each after its marker drawn in the indent,
a bullet, its number, or for a task a checkbox that a click checks and unchecks; a quote after a
bar in the separator's color, indented by its depth; a code block in the monospaced font on a
rounded fill as wide as the field; a line that divides as a hairline across it; a table as the
grid the text read draws, its cells edited in place
([A table in a text](#a-table-in-a-text)); and what the editor doesn't know,
an image, HTML, as its Markdown source in the monospaced font in secondary text, edited as plain
text. Blocks stand apart by a little more than a line's
leading, a list's items closer. Over the field, a bar of format controls, as Mail's message has
one, of small controls that take no focus, each with the core's label as its accessibility
label and help: a pop-up button of Body and Heading 1 to 3, titled by the style of the caret's
paragraph, a heading's or else Body, in a list's item, a quote, a code block and a table's cell
too, and by a dash, nothing checked, where the selection's paragraphs are of several, as a pane
of the system shows a value that is mixed; dimmed in a cell and in what the editor doesn't know,
it keeps its title, and its Body makes a heading body text and leaves a list, a quote and a code
block as they are; Bold, Italic, Strikethrough and
Code, each on while the selection or the typing has it; Add Link…; Bulleted List, Numbered
List and Checklist; Quote and Code Block, each on while the caret's paragraph is so and a click
turns it on or off. Add Link… opens a popover under the selection with a field of its address,
the link's where there is one, which Return applies to the selection and Escape closes; an
address emptied takes the link away. Each is a command of the Format menu too
([The menu bar](#the-menu-bar)), which acts on the editor with the focus. Return makes a new
paragraph, continues a list with an item of its kind, and ends the list on an empty item; ⇧Return
breaks a line within the paragraph; Tab and ⇧Tab indent and outdent an item, are text in a code
block, and elsewhere move the focus, as a form's field does
([A comment field under a text](#a-comment-field-under-a-text)); Delete at the start
of an item, a heading or a quote makes it a paragraph first. Return in a code block or in the
source of what the editor doesn't know breaks a line within it, and on an empty last line ends
it. Marks typed stay text, as Markdown typed is written as text: `**a**` and `- ` are not turned
into their styles. A text pasted keeps the styles the editor knows and loses the others, its
fonts, colors and images; a plain text is pasted plain. Typing, the selection, undo, the
spelling and input methods are the text view's own.

## A text read as it was written

[Text views](https://developer.apple.com/design/human-interface-guidelines/text-views),
[Typography](https://developer.apple.com/design/human-interface-guidelines/typography),
[Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)

- **A text view shows styled text, which may be edited or not;** text that is only read can be
  selected without being editable, so people can copy it.
- **Styles keep a text legible and its hierarchy clear:** a heading is told from the body by its
  size and weight, as the text that is edited shows it.
- **A link is drawn as a link** ([A link in text](#a-link-in-text)), and a control that does
  nothing at a click doesn't look as if it does.
- The pages don't say whether a text written with styles is read as it was written or as its
  source. Notes and Mail show a note and a message read as they were written, the same as while
  they are edited; a checklist's circle in Notes checks at a click, as the note is always
  edited there. GitHub's page of an issue shows its description and each comment rendered from
  their Markdown, and the source only in the Write tab.

GitDesk: the description that is read and each comment of the thread are drawn from the model's
document ([ADR 0303](../adr/0303-an-issues-text-is-a-document-read-from-markdown.md)) with the
editor's styles ([A text edited in place](#a-text-edited-in-place)): a heading larger by its
level and bold, bold, italic and struck-through text, code on its fill, a list's items with their
markers at their depths, a quote after its bar, a code block on its fill, a line that divides,
a table as a grid ([A table in a text](#a-table-in-a-text)), and an image or HTML as its
Markdown source in the monospaced font in secondary text.
Its text stands where the editor's does, three points and the line's padding in from the page's
edge, in the same fonts, so the text doesn't move sideways as Edit begins; the view is as tall as
its text at the page's width and doesn't scroll, the page does. The text is selected by a drag
and copied as any text, a task's checkbox is drawn, checked or not, and a click doesn't change
it, as a change of a task is an edit. A link is drawn as AppKit draws one, in the link color,
underlined, the pointing hand over it, its address as its help; a click sends it
(`issue.link.open`) with its place among the links of the text, and the core opens the address in
the browser where it is one of the web, `http:` or `https:`, as GitHub Desktop opens a link of the
Markdown it draws, and nothing for another. An issue, a person, a file or a commit the text
refers to is a chip that is clicked ([A reference in a text](#a-reference-in-a-text)), and the
keyboard reaches the links and the chips there. VoiceOver reads each text as a static text whose
value is its text, its links and chips as links within it. An issue with no description shows the
heading and Edit alone.

## A table in a text

[Text views](https://developer.apple.com/design/human-interface-guidelines/text-views),
[Scroll views](https://developer.apple.com/design/human-interface-guidelines/scroll-views),
[Lists and tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables),
[Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)

- **Useful text is selectable,** so people can copy it; text that is only read can be selectable
  without being editable.
- **A scroll view inside another doesn't scroll the same way:** one that scrolls sideways may stand
  in one that scrolls up and down, and a scroll mostly up or down over it moves the outer one.
- **A column's heading says what the column holds,** and the data of a table is easy to scan: its
  text legible, its columns wide enough for their content.
- **Every element is described to VoiceOver** as what it is: a table as a table, with its rows,
  its cells and its column headers, which VoiceOver navigates and reads by row and column.
- The pages say nothing of a table that stands within a text. Notes draws a table of a note as a
  grid of thin rules in the separator's color, each column as wide as its content allows, a
  table wider than the note scrolled sideways in place while the note scrolls up and down around
  it; a selection dragged through the note from the text before a table to the text after takes
  the table whole, drawn as an object selected, and within a cell a selection is the cell's text.
  Pages stresses a table's header row with a fill. GitHub's page of an issue draws a table's
  header row bold, each column aligned as its delimiter row says, the rows between thin rules.
- The pages don't say how a table in a text is edited. Notes edits a cell in place: Tab and
  ⇧Tab move to the next and the previous cell with its text selected, Tab in the last cell adds a
  row, the arrows move between the cells and out of the table at its edges, and Format › Table
  and the context menu of a cell add a row above or below and a column before or after, and
  delete them; Delete after a table selects it, and deletes it once it is selected. Numbers and
  Pages move down a row at Return, and break a line within a cell at ⌥Return. A cell holds one
  paragraph: Notes pastes text into it as one line.

GitDesk: a table of a text that is read
([ADR 0304](../adr/0304-a-table-of-an-issues-text-is-cells-of-the-document.md)) stands on a line
of its own where it is in the text, at the text's indent, as a grid: hairline rules in the
separator's color around and between its cells, its header row bold on the system's quaternary
fill, each column aligned left, centred or right as its delimiter row says, at the leading edge
where it says none, and each cell's
text with its bold, italic, struck-through text, code and links as the text around draws them, in
the same font, six points in from its rules. Each column is as wide as its widest cell on one
line; where the columns don't fit the text's width, the widest are made narrower, their cells
wrapping, down to their longest word, which is not broken unless it is wider than 220 points;
where even that is wider than the text, each column is as wide as its widest cell up to 240
points, no narrower than its longest word, and the table scrolls sideways in place, an
overlay scroller under it, while a scroll mostly up or down over it scrolls the page. A link in a
cell is drawn and followed as a link of the text ([A text read as it was
written](#a-text-read-as-it-was-written)). A drag from the text before a table to the text after
it selects the table whole, drawn as the text's selection behind it and an outline in the
selection's color around it, as Notes draws a table selected; Copy puts the text with each table
as its rows, a line each, its cells separated by tabs, as a spreadsheet copies cells. A drag or a
double click within a cell selects its text alone, which Copy copies. VoiceOver reads the table as
a table of rows and cells, its header row as the column headers, each cell's text as a text, and
says its number of rows and columns in its own words. The read view has no find bar, and a table
adds none.

Where the text is edited ([A text edited in place](#a-text-edited-in-place)), a table is the same
grid at the same widths and heights, so Edit moves nothing, and each cell is edited in place,
with the styles of a text, Bold, Italic, Strikethrough, Code and Add Link…, from the bar and the
Format menu, which follow the cell with the focus and offer no kind of a paragraph there; a word
is completed in a cell as in the text. Tab and ⇧Tab move to the next and the previous cell, its
text selected, and Tab in the last cell adds a row; Return moves down a row, and from the last
row to the paragraph after the table, made where there is none; ⇧Return and ⌃Return break a line
within the cell; the arrows move between the cells at their edges, and into and out of the table
from the line over it, under it and beside it; Delete at the start of a cell does nothing. Delete
at the start of the paragraph after a table, and forward Delete at the end of the one before it,
select the table, drawn as selected, and delete it at the second press. What is typed beside a
table, on its line, is a paragraph of its own. Format › Table holds Insert Table, which puts a
table of two columns, a header row and one row, on a line of its own at the caret, the focus in
its first cell; then Add Row Above and Below, Add Column Before and After, Delete Row, Delete
Column, and Align Column Left, Center and Right, each checked where the column is so and taking
the alignment away when chosen again; the context menu of a cell holds the same after the text's
own items. The header row is neither deleted nor has a row added above it, and a table keeps one
column. While a cell has the focus, no column of its table is made narrower than it was when the
focus came into the table, so the grid doesn't move under the caret as text is taken away, and a
column grows with what is typed; the table fits its columns to their content again once the focus
leaves it. Each command and each edit of a cell is a step of the window's undo, with the text's.
Text pasted into a cell is put on one line, its styles the editor knows kept; a table copied and
pasted into the text is a table of its own. A table nobody changed is saved as it was read, byte
for byte, and one whose cell, row or column changed is written anew by the core.

## A reference in a text

[Token fields](https://developer.apple.com/design/human-interface-guidelines/token-fields),
[Color](https://developer.apple.com/design/human-interface-guidelines/color),
[SF Symbols](https://developer.apple.com/design/human-interface-guidelines/sf-symbols),
[Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility),
[Keyboards](https://developer.apple.com/design/human-interface-guidelines/keyboards)

- **A token stands for something other than its words:** a word or a short phrase drawn on a
  rounded, tinted shape within text, which is selected and acted on as a whole; a token may say
  more of what it stands for at a click.
- **A link is drawn in the system's link color** ([A link in text](#a-link-in-text)), and
  information is conveyed with more than color: a shape or a symbol tells one kind from another.
- **A symbol beside text is drawn at the text's size and weight,** as SF Symbols align with the
  text they stand in; the same symbol means the same thing throughout an app.
- **Every element is described to VoiceOver,** a link as a link that says where it goes, and the
  keyboard alone reaches and uses what the pointer does.
- The pages say nothing of a token within text that is only read, nor of its pointer or its states.
  Mail draws an address of a message read as a token, a rounded shape of the accent color's tint
  around the name, selected and copied whole, as the name and its address; it takes the line's
  height and doesn't break. Notes draws a mention in a note in the accent color, one unit that
  is deleted whole. AppKit draws no hover state for a link of a text, the pointer a pointing hand
  over it.

GitDesk: a reference of an issue's text as read, to an issue, a person, a file or a commit the
core names (`Run.reference`), is a chip: its words as written, `#40`, `@grace`, a path, a short
sha, after the symbol of its kind, on a rounded rectangle of four points' radius, the shape of
the labels' tags, filled with the link color at a sixth of its strength, its words and symbol in
the link color, so it reads as a link and is told from the text around by its shape and its
symbol, not by its color alone. The kinds share the one tint and are told apart by their
symbols, those the window draws for each elsewhere: the issue symbol of the sidebar's Issues;
`person` and `doc`, the symbols of the list that completes a person and a file as they are typed
([A word completed as it is typed](#a-word-completed-as-it-is-typed)); and for a commit
`circle.and.line.horizontal`, a dot on a line as the history's graph draws a commit, as the
list's commit symbol, a dot in a circle, is not told from the issue symbol at a text's size, and
`number` marks an issue's short id in its detail. Its words are in the font of the text where it stands,
a heading's size and weight in a heading, a code span's monospaced font for a path written as
code, the symbol at four fifths of that size; it sits on the line's baseline and is as tall as
the font's ascender and descender, so a line with a chip is no taller than one without. A chip
is one character of the text, never broken across lines; one wider than 240 points is cut in its
middle with an ellipsis, as a path is cut in a list, and its tooltip says what it refers to
whole: the issue's id, the person's address, the path, the commit's sha. A drag selects it
whole, as Mail selects a token, the selection drawn behind it, and Copy puts its words as
written. The pointer is the pointing hand over it, as over a link; it draws no hover state, as a
link of a text has none, and its fill is darker while the mouse is down on it. A click sends its
kind's action: `issue.select`, `history.author`, `issue.path.show`, `issue.commit.select`. Where
the view withholds that action, the chip is drawn in secondary text on the quaternary fill, the
pointer an arrow over it, a click does nothing, and its tooltip is the view's reason. In Dark
Mode the system's colors give the chip its tint; with Increase Contrast it is outlined in its
tint as well. A reference the core doesn't know is text. The editor shows each reference as its
words, text as typed, and draws no chip.

A commit's message in the History's details draws the issues, people, files and commits the core
finds in it (`MessagePart.reference`) as the same chips, and an address as a link. A chip of the
summary has the summary's larger, semibold font and its symbol the semibold weight; one of the
description the description's font. Its tooltip is what the core says of it (`MessagePart.help`):
the issue's title, the person's address, the commit's summary, and for a file, of which it says
nothing, the path. A click sends `commit.link.issue`, `history.author`, `commit.link.path` or
`commit.link.commit`, each withheld as in an issue's text; the keyboard, the copy and VoiceOver
take the summary's and the description's chips and links as a text read does.

The links and the chips of a text read are reached alike by the keyboard: while the text has the
focus, Tab selects the next of them in the order of the text, a table's cells in theirs, and ⇧Tab
the previous one; past the last, or before the first, Tab and ⇧Tab move the focus on as they do
elsewhere. Return follows the link or the chip that is selected. VoiceOver reads each link and
each chip as a link within the text: a chip by its kind's word as its label and its words as its
value, "Issue, #40, link", the core's words for the kinds, a link by its words; a withheld chip
is a link that is dimmed, and its press does nothing, as its click.

## A placeholder in a text

[Token fields](https://developer.apple.com/design/human-interface-guidelines/token-fields),
[Text fields](https://developer.apple.com/design/human-interface-guidelines/text-fields),
[Color](https://developer.apple.com/design/human-interface-guidelines/color),
[Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)

- **A token field converts text into tokens that are easy to select and manipulate:** a token
  is drawn on a rounded shape within the text and acted on as a whole
  ([A reference in a text](#a-reference-in-a-text)).
- **Tabbing between fields flows as people expect,** in a logical sequence.
- **Information is conveyed with more than color,** and every element is described to
  VoiceOver.
- The pages say nothing of a placeholder within a text that is edited. Xcode has them, in its
  code snippets and completions (*Editing source files in Xcode*): one is written
  `<#placeholder name#>`, is drawn as a rounded token with its name alone, a click selects it
  whole, what is typed replaces it, and Tab and ⇧Tab move to the next and the previous, as
  Navigate › Jump to Next Placeholder and Jump to Previous Placeholder do.

GitDesk: a placeholder the core names in the commit form's summary and description and in the
settings' Message of a template
([ADR 0307](../adr/0307-a-placeholder-in-a-template-is-written-as-xcode-writes-one.md)) is a
pill: its name alone, in the font and color of the text where it stands, on a rounded rectangle of
four points' radius filled with the system's secondary fill, three points wider than its name at
each side, as tall as the font's ascender and descender with a point over and under. The gray
tells it from a reference's chip, which is tinted as a link is, as a placeholder leads nowhere;
GitDesk chose the gray where the pages leave the color, as Xcode draws its tokens gray. The text
keeps `<#name#>`, so the field reports the text as the core holds it, and the marks are drawn as
the pill's margins. A click on a pill, or a caret moved into it by an arrow, selects it whole:
selected in the field with the focus, the pill is filled with the accent color and its name drawn
in the selected text's white, as Xcode draws a placeholder selected. What is typed replaces the
pill selected, Delete removes it, and Delete after a pill, or forward Delete before it, removes it
whole; the field's undo brings it back. After a pick of a template, the field that holds its first
placeholder takes the focus with that placeholder selected. Tab selects the next pill after the
selection, from the summary on into the description, and ⇧Tab the previous one, from the
description back into the summary; where none is left, Tab and ⇧Tab do what they do in the field
without pills. VoiceOver reads a pill as its name, in the text and as the selection, where the
text holds its marks.

## Picking the values of a field

[Pull-down buttons](https://developer.apple.com/design/human-interface-guidelines/pull-down-buttons),
[Pop-up buttons](https://developer.apple.com/design/human-interface-guidelines/pop-up-buttons),
[Menus](https://developer.apple.com/design/human-interface-guidelines/menus),
[Token fields](https://developer.apple.com/design/human-interface-guidelines/token-fields)

- **A pop-up button is for a flat list of exclusive choices,** shows the one chosen, and has a
  useful default; one that lets people pick several, or offers commands, is a pull-down button.
- **A pull-down button's menu needs no title** where the button and its items say what it is
  for, and an image button can open one.
- **A checkmark marks in a menu what is in effect,** so people find it by scanning; a menu may
  offer an item that removes what is in effect at once.
- **A menu item that is unavailable is shown so,** often dimmed, not hidden; a menu whose items
  are all unavailable can still be opened
  ([Menus](https://developer.apple.com/design/human-interface-guidelines/menus)).
- **A token field turns what is typed into tokens,** at a comma by default and at Return where
  the app adds it, and may suggest what to type.
- The pages don't say whether a pick in a detail is written at once. GitHub's page of an issue
  writes each pick of its sidebar's menus of labels, milestone and assignees as it is made.

GitDesk: in the detail, Labels, Milestone, Parent and Blocked by each have, at the trailing end of
their value, a small borderless image button (`chevron.down`), whose accessibility label and help
are the field's title. Labels and Milestone open a menu of what the core lists, in its order:
Labels checks those in effect, and a pick adds or takes away that one; Milestone starts with None,
then its choices, the one in effect checked, and a pick sets it. Parent and Blocked by open the
popover that finds an issue by typing ([below](#an-issue-found-by-typing)). The workflow state in
the line under the title has the same button after its name, titled Move to: its menu lists the
board's columns, in the board's order, the one the issue is in checked, and a column it can't go
to dimmed, as a card's Move to has them ([A board of cards](#a-board-of-cards)); a pick moves it
last there, and Issue › Move to in the menu bar offers the same while the list is shown. Each pick
is written at once, as GitHub's page does, and the field shows what the core then holds; a pick
the core withholds is dimmed. In the sheet New Issue, the fields are a form's
([Buttons, text fields, pop-up buttons and toggles](#buttons-text-fields-pop-up-buttons-and-toggles)):
Labels a pull-down button over the labels the issues have, titled by those checked or None; New
Labels a token field, a token at a comma or Return, each a label of its own; Milestone a pop-up
button, None by default; Parent and Blocked by buttons drawn as a pop-up button, titled by the
issues picked or None, which open the popover that finds an issue. Each picker is as wide as the
form's text fields, so their edges stand in one line, and a title longer than it is cut at its
end. Each pick is an edit of the form, which the core checks as it checks a typed field, its
error under the field.

## An issue found by typing

[Search fields](https://developer.apple.com/design/human-interface-guidelines/search-fields),
[Popovers](https://developer.apple.com/design/human-interface-guidelines/popovers),
[Combo boxes](https://developer.apple.com/design/human-interface-guidelines/combo-boxes),
[Token fields](https://developer.apple.com/design/human-interface-guidelines/token-fields)

- **A search field's placeholder says what can be searched,** and the search runs as people type,
  the results refined with each character, the most relevant first so people scroll less.
- **A popover is a transient view over the content, opened by a control,** for a small amount of
  information or a few related tasks, with its arrow at the control. It closes on a click outside
  or on a pick of an item in it, and stays open while several items can be picked; closed by
  itself, it keeps what was done in it. One shows at a time, as small as its content.
- **A combo box is a text field and a list,** where people type a value of their own or pick one;
  its list offers the most likely choices, no wider than the field.
- **A token field turns what is typed into tokens,** and may suggest as people type, a suggestion
  picked becoming a token, as Mail's address fields do.
- The pages don't say how a value is picked of hundreds by typing some of it, nor whether a search
  field and a list stand in a popover. Finder's Tags button opens a popover with a field over the
  list of tags, which narrows as people type, those in effect checked, and stays open as tags are
  picked.

GitDesk: Parent and Blocked by are picked in a popover of one make in the sheet New Issue and in
the detail (`IssuePicker`, `IssuePicker.swift`), as Finder's Tags popover: neither a combo box,
which takes a value of its own typed and offers a list of words, nor a token field, whose
suggestions are words the field completes at once, where the core matches each keystroke and a
row shows an issue's state, short id and title. A click on the field's button (in the sheet a
button drawn as a pop-up button, as wide as the form's fields; in the detail the borderless
chevron) opens a transient popover below it, its arrow at the button, 380 points wide. In a
sheet, the last field's opens above its button, as below it would cover the sheet's buttons and
run past the window: in New Issue, Parent's opens below and Blocked by's above. In the detail it
stands below the field's last row, so a blocker a pick adds stays in sight, and moves down with
it. AppKit opens it on the other side where the screen has no room. At its top a search
field with the core's placeholder "Search by title or ID" and the field's title as its
accessibility label, which takes the focus with its text selected; under it a list without a
header, as tall as its rows up to eight, after which it scrolls, the popover growing and
shrinking with it as people type, of the core's matches, the closest first, each row a checkmark
where the field holds the issue, at the leading side as a menu marks it, the mark of Open or Closed, the short id in
monospaced secondary text and the title, cut at its end. Parent's list starts with None while
nothing is typed. Each keystroke is an edit of the form, and the list shows what the core then
matched, its first row selected, so Return picks the closest; ↓ and ↑ move the selection from
the field, and a click or Return picks a row. A pick of Parent sets it and closes the popover, as
a pop-up button's menu closes; a pick of Blocked by adds or takes away that issue and the popover
stays open, its checkmarks what the core then holds. While nothing matches, the list is one line,
the core's sentence in secondary text, "No issue matches". Escape and a click outside close it;
the text typed stays, the core's, and is selected when it opens again, so typing replaces it.
While the core withholds the field's pick, the button is dimmed and opens nothing.

## A word completed as it is typed

[Text fields](https://developer.apple.com/design/human-interface-guidelines/text-fields),
[Text views](https://developer.apple.com/design/human-interface-guidelines/text-views),
[Combo boxes](https://developer.apple.com/design/human-interface-guidelines/combo-boxes),
[Token fields](https://developer.apple.com/design/human-interface-guidelines/token-fields),
[Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons),
[Offering help](https://developer.apple.com/design/human-interface-guidelines/offering-help)

- **A placeholder says what a field is for and disappears as people type,** so what people need
  while they type is said in text of its own by the field, not in the placeholder.
- **A help button opens the app's help documentation,** in a corner of a view, and is not for
  other purposes; a tooltip is a brief note that shows on hover alone.
- **A field may suggest as people type,** as a token field and a combo box do, the most likely
  first, without taking the focus from the field: people keep typing, and the suggestions follow.
- **A suggestion is picked by the keyboard as well as by a click.**
- The pages don't say how a word in the middle of a text is completed. AppKit's text view
  completes the word at the caret with a list of plain words under it (`complete(_:)`, ⌥Esc),
  one line each, with no second column. Xcode's code completion opens a list under the caret as
  people type, its rows a symbol, the name and what it is, the first one selected, which ↑ and ↓
  move while the focus stays in the editor, Return and Tab insert, and Escape closes; Mail's
  address fields list matches under the field the same way. The pages don't say how a field tells
  of the prefixes it takes; GitHub Desktop says nothing of `#`, and Tower lists a field's prefixes
  after `/` typed in it, which a person has to know of first.

GitDesk: the commit form's summary and description complete an issue after `#`, a commit after
`c:` and a changed file after `\`, each at the start of the text, a line or after a space, as
GitHub Desktop and Tower take them (docs/decisions.md). An issue's text, New Issue's description,
the description edited in an issue's detail and its comment field, completes an issue, a commit
and any file of the repository the same way, of HEAD's tree or changed, the changed ones first of
those as close, the file as a code span, and a person after `@`. In the commit
form, a `#` and two letters or more of a closing word list the word first,
`Closes #`, `Fixes #` or `Resolves #`, before the issues; a word typed without the `#` lists
nothing, so a summary that starts "Fix the build" keeps Return and Tab. The core reports what to
list as people
type: AppKit's completion list can't show the second column a row needs, an issue's title or a
commit's summary, so the list is GitDesk's own, as Xcode's is: a borderless panel of the
system's menu material under the caret's line, its leading edge at the start of the word being
completed, a child window of the form's window that never becomes key, so the field keeps the
focus. It is 360 points wide, and as tall as its rows up to eight, after which it scrolls; it
moves above the line where the screen has no room below. A row shows the symbol of its kind
(`number` for an issue, `smallcircle.filled.circle` for a commit, `doc` for a file, `person` for
a person, `checkmark.circle` for a closing word, the mark of a closed issue in the detail and
the issue picker), what is inserted in monospaced text and, after it, the title or summary, what
a closing word does, or what a person's insert doesn't say of them, in secondary text, cut at its
end. The first row is selected, drawn in the accent colour as a list of the window with the focus
draws its selection, though the panel is never key, its corners rounded inside the panel's as a
menu's item under the pointer; ↓ and ↑ move the selection from the field, Return and Tab insert
the row selected, a click inserts the row clicked, and the text typed since the trigger, the
trigger with it, is replaced by what the row inserts and a space, none after a closing word's
`#`, so the issues list at once; a file's path is set in the rich text editor as code, as Format ›
Font › Code sets it, the space after it plain. Escape, a click elsewhere, the
field losing the focus and a caret moved without typing close the list; it closes by itself while
nothing matches. Return, Tab and Escape act on the field as ever while no list shows: Escape in
New Issue's description closes the list first, and the sheet once none shows, and in the
description edited cancels the edit once none shows. ⌘Return, which saves the description edited
and writes the comment, does so while the list shows too, as the list takes no key with ⌘.

Each field says the prefixes it takes in a line of help by it, always in sight, as a placeholder
would vanish as the prefix is typed and a help button is for the app's help: the core's legend,
each prefix with what it completes, `#` issue, `c:` commit and `\` file in the commit form, `#`
issue, `c:` commit, `\` file and `@` person by an issue's text, as many entries as the core gives. The pages show keys
only as the symbols of a menu's shortcut, and say nothing of a key drawn in a text; the line
draws each prefix as a key, as keys are shown in help text: the prefix in the small monospaced
system font, in a rounded box of the system's quaternary fill with a hairline border of the
separator's colour, at least as wide as it is tall, its word after it in small secondary text,
the entries ten points apart, which the boxes keep apart with no mark between them. Both colours
are the system's, so the keys follow light and dark. Where the room is short, entries are hidden
from the end, each whole, never a key cut. It stands in the row under the field, in the room its
controls leave: in the commit form after Templates, at the trailing end, under the summary and
the description it is of; by the description edited and the comment field at the leading end,
before their buttons; in New Issue under the description, as a form's field has its hint. The
core's sentence, "Type # to complete an issue, #cl, #fi or #re a closing word, c: a commit or \ a
changed file" in the commit form, which alone names the closing words as the legend has no room
for them, and "… \ a file or @ a person" by an issue's text, is the line's
tooltip, its label for VoiceOver, which reads the line as one element, and the help VoiceOver
reads of each field.

## A comment field under a text

[Text views](https://developer.apple.com/design/human-interface-guidelines/text-views),
[Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons),
[Text fields](https://developer.apple.com/design/human-interface-guidelines/text-fields)

- **A placeholder says what a field is for,** and disappears as people type; it is no label, as
  it is gone once people type, so the field has a label of its own for VoiceOver.
- **A long text is a text view;** a field's size says how much it takes.
- **The most likely action has the prominent style, one or two per view.**
- **Every control of a toolbar is a command of the menu bar too** (Toolbars); the pages don't
  say whether a bar of format controls over a small field shows while the field has no focus.
  Mail's compose window shows its format bar whether or not the text has the focus, once it is
  turned on, and GitHub's comment box its toolbar over the empty box; Notes' format button
  stands in its toolbar always.
- The pages don't say where a reply goes under what it answers. Mail and Messages put the field
  at the end of the conversation, the newest last, and GitHub's page of an issue its comment box
  under the last comment, with Comment and Close issue beside each other under it.

GitDesk: under the last comment, after a separator, the comment field: the rich text editor
([A text edited in place](#a-text-edited-in-place)) in a box drawn as a text field's, three lines
tall and growing with its text to ten, then scrolling, under its bar of format controls, which
shows always, as Mail's and GitHub's do: a bar that came with the focus would push the field down
under the click that gives it, and what it offers is in sight before people type. While the field
is empty and the paragraph to be typed is body text, the core's placeholder "Add a comment"
stands in it, in the placeholder's color where the text starts; a heading or a list chosen on
the empty field hides it, as their size and marker stand there. VoiceOver reads the core's label,
"Comment", as the field's label and the placeholder as its placeholder. Under it, at the trailing
end, Close Issue (or Reopen Issue on a closed issue), then Comment, the prominent one, which
⌘Return presses while the field has the focus. Comment is dimmed while the core says the comment
is blank, nothing but white space in body text, and Close Issue and Reopen Issue while the core
withholds them, its reason as their help, as every dimmed control of the window shows it. The
field shows the core's document where it changed and differs from the text, so it empties once
the comment is written, and keeps what is typed and its caret as the core echoes it. Return,
⇧Return, Tab in a list, the Format menu and ⌘B and ⌘I are the editor's; Tab and ⇧Tab in body
text, a heading or a quote move the focus to the next or the previous control, as a form's
field does, since an indent means nothing in a paragraph of Markdown, and in a code block they
are text; ⌃Tab and ⌃⇧Tab leave the field from anywhere in it, as from any text view.

In the sheet New Issue, the description is the same editor, under its bar, as wide as the
form's fields and 140 points tall, some seven lines of body text, past which it scrolls, as the
sheet keeps its height while people type. It stands second, after the title: Tab from the title
gives it the focus, and Tab in its body text the next field, Labels, or New Labels where full
keyboard access is off. ⌘Return presses Create Issue while it is enabled, as Return presses it
in the title; Escape closes the completion list first, then the sheet. ⌘I is Italic's while the
description has the focus, and New Issue…'s again once the sheet ends.

## Icons

[Icons](https://developer.apple.com/design/human-interface-guidelines/icons),
[SF Symbols](https://developer.apple.com/design/human-interface-guidelines/sf-symbols)

- **An interface icon says one thing, in a shape people know at once:** streamlined, with few
  details, a familiar metaphor that belongs to what it stands for. It has none of an app icon's
  shading, texture and highlights.
- **An icon is black and clear,** and the system gives the black its color: the accent color in
  a sidebar, the label colors elsewhere, the appearance's and the accessibility settings' own.
  In AppKit that is a template image
  ([NSImage.isTemplate](https://developer.apple.com/documentation/appkit/nsimage/istemplate)).
- **An app's icons are one set,** its own alone or its own beside the system's: the same size,
  level of detail, stroke weight and perspective in each, and a size adjusted where one looks
  heavier or lighter than the rest.
- **An icon's weight matches the text beside it,** and the outline variant suits a list, a
  toolbar and any place where an icon stands beside text.
- **An icon that looks off center is moved within its image,** by padding, so that centering
  the image centers it to the eye.
- **A standard component draws the selected state itself;** an icon has no selected version of
  its own.
- **An icon holds text only where the text is what it means,** and an icon that suggests a
  direction of reading has a flipped version.
- **An icon of an app's own is a vector,** PDF or SVG, which the system scales, or a custom
  symbol: the template of a similar symbol of SF Symbols, exported and redrawn, which takes
  the weights and scales of the text beside it as the system's do
  ([custom symbols](https://developer.apple.com/documentation/uikit/creating-custom-symbol-images-for-your-app)).
  A custom symbol is as simple, as heavy and as aligned as the system's, and has no enclosure
  or badge drawn into it.
- **An icon of an app's own has an accessibility description,** which VoiceOver reads.
- **No icon is a copy of Apple's hardware,** and a symbol of SF Symbols that shows a product or
  a feature of Apple's is not redrawn.
- The pages don't say when an app draws an icon of its own in place of a symbol that fits, nor
  what a branch, a tag, a remote or a worktree looks like. GitHub Desktop draws a branch as
  three nodes joined by a fork (`gitBranch` of its octicons), and a checkmark for the one
  checked out; Tower draws a branch as the same fork, a folder of branches and a remote as a
  folder, the remote's with a cloud on it, History as a clock with an arrow around it, Stashes
  as a clipboard, and a worktree as a folder's outline with a row of marks in it.

GitDesk: eleven icons of the sidebar are GitDesk's own (`SidebarIcon` of `SidebarCells.swift`),
each an SVG of `shells/macos/Icons`, on a grid of 16 with one stroke of 1.2 and round ends,
which the bundle holds among its resources and the shell draws by its name as a template image,
in the accent color, 14, 16 or 18 points square by the sidebar's size people chose in the
system's settings, small, medium or large, and drawn again where that changes (`IconCell`). A
branch is three nodes joined by a line and a curve, as GitHub Desktop's and Tower's is;
a remote a cloud with a node under it; a worktree a folder with a small branch on it; a
submodule a folder with a small box in it, a repository within, as GitHub's `file-submodule`
octicon draws one; Changes
a sheet with a plus and a minus; History three commits on a line beside a clock; Issues a
circle with a dot in it, as GitHub marks an open issue; a milestone a signpost, as GitHub's is;
Stashed Changes a sheet in a tray; Reflog an arrow that turns back round a commit; Files a folder
with two sheets on its branches. The placeholder of the detail of the issues shows the icon of
Issues, 44 points square, in tertiary color, that of the reflog the icon of Reflog, and that of
the files the icon of Files. A folder of branches has the symbol `folder` and the row checked
out or open `checkmark`, a row of the area Files the Finder's icon of its type, and every other
icon of the app is a symbol of SF Symbols,
loaded by its name (`symbol` of `Controls.swift`, `Toolbar.swift`). The signature of a commit,
under the line of its author, date, sha and tags in its details, is the one icon in a color of
the system that says how it stands, as Tower colors its mark: `checkmark.seal.fill` in green for
a good one, `xmark.seal.fill` in red for a bad one, `exclamationmark.triangle.fill` in orange for
one that is not trusted or can't be checked, each with git's verdict beside it in words, so the
color is never all it says, and the signer and the key in secondary text (docs/decisions.md).

## A file beside the commits of its lines

[Outline views](https://developer.apple.com/design/human-interface-guidelines/outline-views),
[Split views](https://developer.apple.com/design/human-interface-guidelines/split-views),
[Lists and tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables),
[Typography](https://developer.apple.com/design/human-interface-guidelines/typography)

- **A hierarchy of folders and files is an outline view** at the leading side of a split view,
  with what a row leads to beside it, as the Finder's column and list views and Xcode's project
  navigator show a folder's files.
- **A row shows the icon people know the item by:** the Finder's icon of the file's type, which
  the system gives (`NSWorkspace.icon(for:)`), a folder's for a folder.
- **The containers people opened are kept,** and shown open next time.
- **Code is set in a monospaced font,** and a long line scrolls sideways rather than wrapping, as
  Xcode's editor does with wrapping off.
- The pages have no component for a file's lines beside the commit that last changed each. Tower
  is the reference, as GitHub Desktop has none: its Blame shows a file's lines coloured by their
  language beside a gray column that names, for each run of lines of one commit, its author, when
  and the commit; a click in that column shows the commit
  ([Blame](https://www.git-tower.com/help/guides/commit-history/blame/mac)). Its file tree of a
  commit lists every file of the commit, not those it changed
  ([Historic File Trees](https://www.git-tower.com/help/guides/commit-history/historic-file-trees/mac)).
  Xcode's Authors view of the editor is the system's own: who last changed each run of lines, in
  a column beside them.

GitDesk: the area Files is the last row of the sidebar, Files ⌘6 in the View menu. Its list is
an `NSOutlineView` of one column in the inset style, under a header "Files" with the count of the
files ("128 files"): the tree of the last commit, each folder before its files and each level's
folders first, then its files, by name whatever the case of the letters, as the Finder sorts
them; a row the Finder's icon of the file's type, 16 points, and its name, cut in the middle. A
folder starts closed; a click on its row opens or closes it, as a folder of the sidebar's
branches does, and those open are kept by path for each repository across launches
(`files.folders.<path>`), as the issues' parents are, and not under a UI script; the folders that
hold the file selected open as it is selected. A click on a file shows it in the detail; a right
click opens its menu (["Context menus"](#context-menus)).

The detail is the file selected, its folder in secondary text and its name over its lines, and
the lines in one text view that scrolls both ways, beside a gutter that stays as it scrolls
sideways, as a side of a diff has its gutter: in the gutter the commits, 240 points, their fill the
page's background under the text's, and the line's number, in tertiary text with digits of one
width, at its trailing edge; then the lines, in the diff's monospaced font, 20 points a row,
coloured by their language as the diff is (["The colours of a diff's
text"](#the-colours-of-a-diffs-text)). The text selects characters as a text view does (see
[Selecting and copying a diff's text](#selecting-and-copying-a-diffs-text)), across lines too,
never the gutter; Edit › Copy copies the characters selected, Select All selects every line, and
Edit › Find finds in the platform's find bar over the lines (see
[Finding in a view of text](#finding-in-a-view-of-text)), all the text view's own, as the lines
are the file's text and nothing else. In the gutter, a run of lines of one commit says who wrote
it and when on its first line ("Ada Lovelace · 3 days ago"), its short sha and summary on its
second, nothing on the rest, in small secondary text, with a rule over the run where it starts, as
Tower's column has its runs and Xcode's Authors view its blocks; the help of each line of the run
is the commit's short sha and summary, and its author and date in full. A click anywhere in the
gutter of a run shows its commit selected in the history, as a click on Tower's column shows the
commit. While the commits are read the header says "Loading the blame…" at its trailing end, and
the lines show without them. A file that is not text, or larger than 1 MiB, or empty, shows the
core's sentence of why, in secondary text in the middle of the detail under the icon of Files, as
the reflog's placeholder does.

View Repository at Commit, in a commit's menu and the Commit menu, shows the area Files at that
commit, as Tower's Historic File Trees opens a commit's tree: its tree, and a file's lines with
the commits that last changed them as of that commit, with nothing checked out. Over the list's
header a bar says which commit, "Files of 3e05b23 Add the app" after a clock, with Show Current
Files at its trailing end, a small button that shows HEAD's files again, as the history's bar of
a file's history has Show All Commits. The file selected stays selected where the other tree holds
it. The area stays at the commit as other areas show, until Show Current Files.

## A diff side by side

[Color](https://developer.apple.com/design/human-interface-guidelines/color)

- **Color is never the only way to tell things apart or to convey what matters;** a label or a
  glyph goes with it, for people who see colors differently.
- **System colors adapt to the light and dark appearances and to Increase Contrast;** a color of
  one's own has a light and a dark variant. A dynamic system color is used for what it is meant
  for, not a separator's color as text, nor a label's as a background.
- **A color means one thing throughout the app.**
- The pages have no component for a comparison of two texts. The system's own apps are the
  examples: Xcode's comparison of a file's versions and FileMerge set the old text and the new
  side by side, in two panes of the same height, with a changed block of lines tinted on both
  sides and, where one side has lines the other hasn't, a gap on that other side so the lines
  after it stand level again; the characters that changed within a line are tinted more.
- The pages don't say how a removed line is paired with an added one, nor what a side shows
  beside lines it hasn't. GitHub Desktop's side-by-side diff is the reference
  (`app/src/ui/diff/side-by-side-diff.tsx`, `getModifiedRows`): in a run of changed lines between
  lines of context, the first removed line stands beside the first added one, and so on, and the
  rest of the longer side stands beside an empty one.

GitDesk: in the split layout each row of the diff is a pair the core makes (`DiffPair`): the old
side on the left, the new side on the right, each a text of its own in a scroll view of its own
with its gutter of a check column and its line number at its leading edge (`DiffSides.swift`,
`DiffGutter.swift`), as
Xcode and FileMerge set them. The two sides are as wide as each other and scroll up and down
together, a row of one level with the row of the other; each scrolls sideways on its own, its
gutter staying where it is. A line of context stands on both sides untinted; a removed line is
tinted red on the left, an added line green on the right, and a side with no line is left blank,
in the text's background, as Xcode and FileMerge leave a gap. The changed part of a line paired
in a run as long on both sides is tinted more, on both sides and in the unified layout too, as
GitHub Desktop marks it; the sign "+" or "-" before each changed line, which is no part of its
text, says its kind beside the tint. The header of a hunk is tinted across both sides, its text
on each. The tints are the system's green and red at a low opacity over the text background, so
they follow the appearance, and run to the trailing edge of the side however far it is scrolled.
A click in a side's gutter toggles that side's line, a drag goes over the rows between where it
starts and the side the pointer is on, and a right click opens the menu of that side's line.

## A diff by words

[Color](https://developer.apple.com/design/human-interface-guidelines/color),
[Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility),
[Typography](https://developer.apple.com/design/human-interface-guidelines/typography)

- **Color is never the only way to convey what matters;** a shape, a glyph or a style of the text
  goes with it, for people who see colors differently or not at all, and with Differentiate
  Without Color.
- **A system color is used for what it means throughout the app:** the green and the red of a
  diff mark what was added and what was removed in each of its layouts.
- **A style of text carries meaning only where it is the platform's own:** a strikethrough is the
  system's mark of text that is deleted or no longer holds, as the text system draws it
  (`NSAttributedString.Key.strikethroughStyle`), in the color of the text it crosses.
- The pages have no component for a comparison of two texts by word. Xcode and FileMerge tint the
  characters that changed within a line on both sides; `git diff --word-diff --color` prints a
  changed line once, the removed words in red and the added words in green, and in plain text
  between `[-…-]` and `{+…+}`. GitHub Desktop has no such layout.

GitDesk: in the layout Words a diff is one text, as the unified layout has it (`DiffLines.swift`):
a line of context, the header of a hunk, and a run that only adds or only removes lines are drawn
as there, with their signs and tints. A changed line is drawn once, as the new file has it, with
no sign and no tint of the line: its words that were removed stand in place, tinted with the red
of the part of a line that differs and struck through, and its words that were added tinted with
that green; the strike is the mark that is no color, and the added words are those not struck
through between the tinted ones. A removed line break is "⏎" among the removed words, over the
red and not struck through, since a strike across an arrow hides it; the glyph is the diff's
monospaced font's own, one character wide as every other, and its shape is the mark that is no
color. A marked
word is drawn in the label color over its tint, as the part of a line that differs is, and the
rest of the line in the colors of its language. Its gutter has both line numbers, the old one
where its first word is of an old line, in the secondary label color as a changed line's, and
is grey where the next commit leaves its change out. Its mark in the check column stands for its
whole change, the lines removed and added between two lines of context: a click on it includes
or leaves out all of them, the rows of the change are highlighted together under the pointer,
and a right click opens the menu of the change's lines. Selection, Copy, Select All and Find are
over the text as it is drawn, the removed words included.

## An image compared

[Image views](https://developer.apple.com/design/human-interface-guidelines/image-views),
[Sliders](https://developer.apple.com/design/human-interface-guidelines/sliders),
[Segmented controls](https://developer.apple.com/design/human-interface-guidelines/segmented-controls),
[Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)

- **An image view is for showing an image,** scaled to fit or pinned in place, and is not
  interactive; text laid over an image is hard to read, and stands apart from it where it must.
- **A slider runs from its minimum on the leading side to its maximum on the trailing side,**
  as a percentage from 0 to 100, and gives live feedback while it moves, as the Dock's Size
  slider scales the icons. A horizontal slider suits a value between a fixed start and end, such
  as an opacity.
- **A segmented control either selects or acts,** its labels short nouns of about the same width,
  five to seven segments at most; in a toolbar it may switch views, in the main area a tab view
  switches them.
- **An image that means something has a label,** what VoiceOver says of it, and a change of what
  is shown is told.
- The pages have no component for a comparison of two images. GitHub Desktop sets tabs 2-up,
  Swipe, Onion Skin and Difference over them, as a switch (`app/src/ui/diff/image-diffs/`).

GitDesk: the diff of an image draws, under the diff's header with the file's path, a segmented
control of the four ways to compare, in the core's words, which selects how the same two images
are arranged and switches no view, so it is a segmented control and not a tab view
(`DiffImages.swift`). 2-up sets two image views side by side, each scaled down to fit and never
up, the core's title over each and its caption, the width, the height and the size, under it in
secondary text, none over the image, and the change of the size under both, green where it grew
and red where it shrank, its sign the mark beside the color. Swipe, Onion Skin and Difference
draw the two in the same room, each fitted, from its top left: a slider over them, from 0 at the
leading end to 1 at the trailing end, moves live the split of Swipe, where the old image shows
left of it and a line marks it, and a click or a drag on the images moves it too; and the
opacity of the new image of Onion Skin. Difference has no slider. Each image is labelled by its
title, "Deleted" or "Added", and the images drawn together by the way they are compared, which
labels the slider too. An image added or deleted shows alone, with no control.

## The colours of a diff's text

[Color](https://developer.apple.com/design/human-interface-guidelines/color),
[Dark Mode](https://developer.apple.com/design/human-interface-guidelines/dark-mode),
[Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)

- **A custom color has a variant for the light and for the dark appearance,** and one for each
  with Increase Contrast; AppKit picks among them by the appearance a view is drawn in
  (`NSColor(name:dynamicProvider:)`, `NSAppearance.bestMatch(from:)` with the accessibility
  appearances).
- **Text stands out from what is behind it:** the guidelines ask for a contrast of at least
  4.5:1 for text of the size of body text, and for colors of one's own that are checked in both
  appearances and with Increase Contrast, against every background the text is drawn on. They
  set no figure for Increase Contrast; WCAG's enhanced level, 7:1, is the one GitDesk aims at
  there.
- **Color is never the only way to tell things apart;** it may add meaning that the content
  already carries, as the color of a word in code adds to the word.
- **A color means one thing throughout the app;** a color of text is not a color of a mark.
- The pages give no colors for code. Xcode colors code by a theme picked in its settings, one for
  each appearance. GitHub Desktop colors a diff with GitHub's colors and no choice
  ([ADR 0288](../adr/0288-the-diff-is-coloured-by-its-language.md)): the `--syntax-*` colors of
  `app/styles/_variables.scss` for its light theme and of `app/styles/themes/_dark.scss` for its
  dark, which `.cm-s-default` of `app/styles/ui/_diff.scss` gives each kind of token; and the part
  of a line that differs, `.cm-diff-add-inner` and `.cm-diff-delete-inner`, in the diff's text
  color over its stronger tint, before the colors of its tokens. It has no colors for increased
  contrast.

GitDesk: a diff's text is drawn in the label color, and each part of a line its language colors
in the color of its kind, in the unified and the split layout, in the changes, the history and
the stash (`DiffSyntax.swift`): GitHub Desktop's color of that kind of token for the light and
for the dark appearance, and with Increase Contrast the same hue darker in the light appearance
and lighter in the dark, until it stands 7:1 against the text's background and the tint of a
line added or removed. A color is a color of the text alone: the tint of a line added or removed
stays its background, and the part of a line that differs is the label color over its stronger
tint, as GitHub Desktop draws it, so the tint shows and the text on it stays readable. The
header of a hunk keeps the secondary label color. A selection is drawn as the text view draws
it, the selected text color over the selection color, and the find bar's marks over the text.

| Kind | Light | Dark | Light, Increase Contrast | Dark, Increase Contrast |
| --- | --- | --- | --- | --- |
| keyword | `#d73a49` | `#f97583` | `#902731` | `#fba4ad` |
| string | `#032f62` | `#ffab70` | `#032f62` | `#ffab70` |
| comment | `#6a737d` | `#959da5` | `#494f56` | `#b7bcc2` |
| type | `#d73a49` | `#f97583` | `#902731` | `#fba4ad` |
| function | `#6f42c1` | `#b392f0` | `#5d37a2` | `#c8b1f4` |
| constant | `#005cc5` | `#79b8ff` | `#004ba2` | `#88c0ff` |
| property | `#005cc5` | `#79b8ff` | `#004ba2` | `#88c0ff` |
| attribute | `#6f42c1` | `#b392f0` | `#5d37a2` | `#c8b1f4` |
| tag | `#22863a` | `#34d058` | `#175a27` | `#4ad56a` |
| link | `#032f62` | `#79b8ff` | `#032f62` | `#88c0ff` |
| heading | `#0000ff` | `#f97583` | `#0000ff` | `#fba4ad` |
| quote | `#1a7e31` | `#34d058` | `#135b23` | `#4ad56a` |

A function's name has GitHub Desktop's color of a variable, which CodeMirror gives the name of a
function it calls, and a property its color of an atom, which it gives a property of CSS. A
color that stands 7:1 already, such as a string's in the light appearance, is the same with
Increase Contrast. GitHub Desktop's own colors of a keyword, a type, a comment, a tag and a quote
stand under 4.5:1 on the tint of a line added or removed in the light appearance, down to 3.9:1;
on the stronger tint of the part that differs most of its colors do, down to 2.6:1, and all of
its dark ones on that of a part added: that part is drawn in the label color, which stands at
least 5.3:1 there.

## The controls of a diff's hunk header

[Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons),
[SF Symbols](https://developer.apple.com/design/human-interface-guidelines/sf-symbols),
[Offering help](https://developer.apple.com/design/human-interface-guidelines/offering-help)

- **An image button sits in a view, not in the window's frame,** shows an image, a symbol or an
  icon, and usually has no border of the system's; its edges, visible or not, are where a click
  counts, about 10 pixels around the image.
- **A button says what it does by its content;** a familiar action has a familiar symbol, best
  one of SF Symbols. On macOS a button shows a tooltip when the pointer rests on it, a brief
  phrase of what it does.
- **A tooltip begins with a verb, is brief and in sentence case,** and seldom repeats the name of
  its control.
- **A symbol's weight matches the text beside it,** and its scale sets its emphasis against that
  text; the outline variant suits lists and places where a symbol stands beside text. A
  symbol in a system color follows the appearance and the accessibility settings.
- **A button's hit region is 44 by 44 points as a rule.** The pages don't say how small a button
  inside a list's row may be, nor what symbols stand for showing hidden lines of a text.
- The system's own apps have no such control: Xcode's comparison of versions shows whole files.
  GitHub Desktop is the reference (`side-by-side-diff-row.tsx`, `renderHunkHeaderGutter`): the
  controls sit in the gutter, before the header's text, with the tooltips "Expand Up", "Expand
  Down" and "Expand All".

GitDesk: the header of a hunk has the controls of the lines hidden above it in its gutter, where
a line's numbers stand, and its text after the gutter, as GitHub Desktop has them; the row after
the last hunk is a header without text with the control of the lines below it (`DiffLines.swift`,
`DiffGutter.swift`).
Each control is a borderless image button, 22 points wide and as tall as the row, with a symbol
of SF Symbols in the secondary label color, semibold at 10 points: `arrow.up.to.line` grows a
hunk up, `arrow.down.to.line` grows the hunk above down, and
`arrow.up.and.line.horizontal.and.arrow.down` shows all the lines between two hunks. Two
controls stand side by side, the one that grows the hunk above down first, since a row of the
diff is as tall as a line; one stands in the middle of the gutter. Its help is the core's words,
GitHub Desktop's in sentence case: "Expand up", "Expand down", "Expand all". A control is enabled
while the core offers to expand.

## Selecting and copying a diff's text

[Labels](https://developer.apple.com/design/human-interface-guidelines/labels),
[Text views](https://developer.apple.com/design/human-interface-guidelines/text-views),
[The menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar),
[Context menus](https://developer.apple.com/design/human-interface-guidelines/context-menus)

- **Text people may want elsewhere is selectable,** so it can be copied and pasted; text that is
  only read can be selectable without being editable.
- **Edit › Copy ⌘C and Select All ⌘A act on the view that has the focus,** which a click into it
  gives; they are the platform's items, and are disabled where that view has nothing to copy or
  select. In a context menu Copy may show dimmed rather than hidden.
- **A selection is tinted with the system's selection colour,** the accent colour's, and with
  its unemphasized colour while the view or its window doesn't have the focus.
- **A text view selects characters:** a drag from one place to another, a click with Shift
  extending the selection from where it started, a double click a word and a triple click a
  line; with the keyboard, Shift and the arrow keys extend it. A drag past the edge of the view
  scrolls it.
- **The pointer is an I-beam over text that can be selected,** and the arrow elsewhere
  ([Pointers](https://developer.apple.com/design/human-interface-guidelines/pointing-devices)).
- **A text view has the platform's Find** (Edit › Find, ⌘F, ⌘G), in a find bar over its text
  (see [Finding in a view of text](#finding-in-a-view-of-text)).
- The pages have no component for a comparison of two texts. Xcode's comparison of a file's
  versions and FileMerge set each side in a text view of its own: a selection is of one side,
  Copy copies its characters without the line numbers, and Select All selects that side's text.
  The line numbers stand in a gutter at the leading edge of each side, which stays as the text
  scrolls sideways; the two sides scroll up and down together.
- The pages don't say what a selection over a gap of the other side or over the header of a
  hunk copies. GitHub Desktop is the reference (`app/src/ui/diff/side-by-side-diff.tsx`,
  `onCutOrCopy`, `selectingTextInRow`): the selection stays in the column it starts in, and a
  copy has the lines' text without the signs and the numbers, the headers of hunks among them,
  one line each.

GitDesk: each side of a diff is a text view, one in the unified layout and one per side in the
split layout (`DiffSides.swift`, `DiffLines.swift`), which selects characters as any text view
does: a drag from the
middle of one line to the middle of another selects just those characters, a double click a
word, a triple click a line, a click with Shift extends the selection, Shift and the arrow keys
too, and a drag past the top or the bottom of the pane scrolls it. A click gives the side the
focus and puts the insertion point where it is, which selects nothing. The pointer is an I-beam
over the text and the arrow over the gutter. In the split layout a selection is of the side it
starts in; a row where that side has no line is passed over, and the header of a hunk is of
both. The text view tints the selection itself, with the selection colour, and unemphasized while
the side or its window doesn't have the focus; it tints the characters selected and, on a line
the selection runs past, the rest of the line, never the gutter nor the sign before a line. Edit
› Copy and ⌘C copy the characters selected as the core words them, without the signs and the
numbers, enabled while characters are selected; Edit › Select All and ⌘A select every line of
the side that has the focus. A right click on the text opens its menu: Copy, dimmed while nothing
is selected, and Select All, the platform's words; then Expand Whole File, while a hunk can grow,
or Collapse Expanded Lines once the file shows whole, which View has too. The row after the last
hunk is no text: a click on it selects nothing, and a right click opens no menu. A selected
header keeps its controls in its gutter. Edit › Find finds in the side that has the focus (see
[Finding in a view of text](#finding-in-a-view-of-text)).

## Finding in a view of text

[Searching](https://developer.apple.com/design/human-interface-guidelines/searching),
[Search fields](https://developer.apple.com/design/human-interface-guidelines/search-fields),
[The menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar),
[Keyboards](https://developer.apple.com/design/human-interface-guidelines/keyboards)

- **Edit › Find is a submenu of the search of the document or the text container shown:** Find…,
  Find and Replace…, Find Next, Find Previous, Use Selection for Find and Jump to Selection. It
  goes in File instead where what is found is files or objects.
- **The standard keys:** ⌘F opens the find interface, ⌘G finds the next occurrence and ⇧⌘G the
  previous, ⌘E uses the selection for a find; ⌥⌘F goes to the search field.
- **A menu always shows the same items;** an item that can't act is disabled, not hidden.
- **The scope of a search is plain:** its placement, its placeholder or a title says what is
  searched. A search that applies to one view sits next to that view, not with a search of the
  whole app.
- **A search starts as a person types,** and refines its results as the text grows.
- AppKit: the find bar is `NSTextFinder`'s, which a text view uses with `usesFindBar`; the
  items of Find all send `performTextFinderAction(_:)`, each with the tag of its action, down
  the responder chain, so they act on the view that has the focus, and are disabled where no
  responder takes them. The bar sits in its container, usually the scroll view of the text,
  above its content (`NSScrollView.findBarPosition`, `.aboveContent`); with
  `isIncrementalSearchingEnabled` it finds as a person types and shows every match in sight.
  Replace is offered only where the text is editable. While the bar is open its matches are
  marked by the find indicator, and the one marked is selected in the text as the bar closes,
  by Done or Escape. The bar's words, its field's and its buttons', are AppKit's.
- The pages have no component for a comparison of two texts, and don't say whether a search
  of two texts side by side searches one of them or both. FileMerge has Find, Find Next, Find
  Previous and Use Selection for Find in its Edit menu, with a find panel of its own. GitHub
  Desktop's search of a diff (`showSearch`, `calcSearchTokens` in
  `app/src/ui/diff/side-by-side-diff.tsx`) is a field over the diff that searches the lines
  shown of both sides, row by row, ignoring case and the headers of hunks, and goes round from
  the last match to the first.

GitDesk: each text view of a diff has the platform's find bar, with incremental searching
(`DiffSides.swift`). Edit › Find › Find… ⌘F opens it over the text of the side that has the focus,
in the diff's pane under the file's path, not over the window; typing dims the text, shows the
matches in sight and marks the first after the insertion point; Return, Find Next ⌘G and Find
Previous ⇧⌘G mark the next or the one before, and round; Done or Escape closes the bar, selects
the match marked and gives the focus back to the text. Use Selection for Find ⌘E takes the
characters selected, and Jump to Selection ⌘J scrolls to them. The items are enabled while a
side of a diff has the focus; elsewhere in the history Find… goes to the history's search field
(see [A search field and a filter over a list](#a-search-field-and-a-filter-over-a-list)). The
match the bar selects is selected as a selection by the mouse is: the core holds it, so Copy
copies it. The text is not editable: the bar offers no Replace.
In the split layout the bar searches the side that has the focus and stands over that side
alone, so it shows which side is searched, as every other item of Edit acts on the view that
has the focus; the other side starts as far down, so its rows stay level with the side
searched. A click into the other side and ⌘F searches that side. The bar's words are AppKit's.
It finds the lines shown, not those a hunk hides, as GitHub Desktop's search does.

## A drop within a list

[Drag and drop](https://developer.apple.com/design/human-interface-guidelines/drag-and-drop),
[Lists and tables](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables),
[Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)

- **A drag within one container moves; a drag to another copies.** A move leaves the items only
  where they are dropped. People like to reorder a list, even one they can't add to.
- **A drag shows an image of what it carries as soon as it starts, translucent,** so what is
  under it stays in sight, and keeps it until the drop. Several items are grouped in it, so
  none is missed; in macOS a badge may count them.
- **A destination shows an insertion point or a highlight only where the drop is valid,** one
  destination at a time, and nothing, or the pointer's "not allowed", where it is not. The cue
  goes as the drag leaves.
- **A scrolling container scrolls while a drag is over its edge,** and stops as the drag leaves.
- **After the drop, what was dropped stays selected where it went.** A drop that can't be undone
  asks first; one that can is undone.
- **Drag and drop has an alternative for people who don't drag:** a menu command that moves or
  copies, and the app works with Full Keyboard Access, without overriding the system's
  shortcuts.
- AppKit: a table draws the drop line between rows, and the highlight of a row dropped on, only
  while a drag is over it (`NSTableView.draggingDestinationFeedbackStyle`, `.regular`). In the
  inset style the line runs across the rows' inset, 10 points from each side, 2 points thick with
  the gap in its middle, square at its ends with no ring, in `selectedContentBackgroundColor`,
  which follows the accent color; over the first row and under the last it is the same. The image
  of a drag of rows is the table's: for each row the dragging image of its cell
  (`NSTableCellView.draggingImageComponents`, the whole cell drawn as a row not selected, where it
  has no text field and no image view), the rows where they are to each other in the list, and
  for several the system's red badge with their count; the system draws it at about 95% opacity.
  Found by a table held under a drag and by a drag of rows, read from their pixels, in light and
  dark and in two accent colors.
- The pages don't say how a move by the keyboard shows where the items would go, nor what it
  carries while it goes on.

GitDesk: commits dragged within the history move, between two rows, over the first or under
the last, and squash, dropped on a row (see [Outline views, lists and tables](#outline-views-lists-and-tables)):
the table draws the line and the image. A commit's menu offers the move without a drag, and
the keyboard then takes it: the arrows move the place up and down, Return drops there, Escape
ends the move, and a bar over the list holds the hint, Cancel and Move Here, as nothing else
says a move goes on without a pointer. The keyboard's move looks like a drag of the same rows,
as decided with the user for issue 07f8079: the place is the line the table draws for a drop
there, a copy of it the shell draws, as the table draws its own only during a drag, the same in
inset, thickness, ends and color, light and dark, in the accent color; and the moved rows carried
at the line. These depart from a drag's image, as decided by the user for issue 07f8079: a drag's
image is the rows' cells on nothing, which reads while it moves with the pointer, and its text
can't be read standing still over the rows' own. So the moved rows are lifted rows: the dragging
image of each row's cell, drawn as a row not selected, at full opacity, one row under another,
on a backing of the list's color (`controlBackgroundColor`, which follows light, dark and
increased contrast) with the inset, height and 7-point corners of a row's selection, a separator
at its edge and a soft shadow cast down, and with several rows the system's red badge with their
count, on the corner of the first row's initials. They hang just under the line, 3 points clear
of it, and nothing of them, the shadow neither, is drawn over their top edge, so the line stays
as the table draws it and the place reads as the gap above the rows carried; they cover the row
under the place, not the row above it that names it. The list scrolls to keep the line and the
first row carried in sight, at the newest end and under the last row too; a list that scrolls
gets the room of a row and its shadow under its last row while a move goes on. The smoke test
captures the table's own line under a drag held over the same gaps beside the copy
(`docs/manual-checks.md`).

## Context menus

[Context menus](https://developer.apple.com/design/human-interface-guidelines/context-menus)

- **A context menu holds the commands most likely needed for what it is on,** not advanced or
  rare ones, and few of them.
- **Context menus are everywhere or nowhere:** an item that has one where its like has none
  looks broken.
- **Every item of a context menu is in the main interface too;** in macOS the menu bar lists
  every command of the app, those of the context menus with them.
- **An item that doesn't apply is hidden, not dimmed,** but for Cut, Copy and Paste, which may
  show dimmed.
- **Groups are parted by separators, about three at most.** A submenu goes one level deep.
- **The most used items are nearest to where the menu opens.**
- **A context menu shows no keyboard shortcuts;** the menus of the menu bar show them.
- **In macOS a context menu opens on a secondary click,** or a click with Control; it is also
  called a contextual menu.

GitDesk: the menus of a changed file, a file of a commit, a file of the stash, a commit, a
worktree, a branch and the gutter and the text of a diff are `NSMenu`s the shell fills from the
core's view (`Menus.swift`);
an item is there while the event offers its action, and absent otherwise, but for Copy in the
menu of a diff's text, which is dimmed while nothing is selected. The menu shows no keys. A
commit's menu has three groups: what writes a branch with the commit, Cherry-pick Commit… among
them; making a branch or a tag of it; and what takes it out of GitDesk, Export as ZIP…, Save as
Patch…, absent on a merge, an Export … as ZIP… per tag, and copying; after them, in a group of its
own, Show Commits by {author}, which lists the author's commits alone in the history, as Show File
History ends a file's menu, absent where the history lists them already. A changed file's menu has
three groups: what changes the changes, from Discard Changes… to Ignore All *.txt Files, then
Track with Git LFS and Track All *.psd Files with Git LFS, each "Untrack …" where
`.gitattributes` tracks it so, beside the items that ignore it, as both write a file of git's
rules for paths, where Tower's menu of a file of the working copy has them in a submenu LFS, one
step deeper; copying its path; and what opens the file. The menus of a changed file
and of a file of a commit end with the group that opens the file, Reveal in Finder, Open in
Editor, Open with Default Program and Show File History, which shows its history in the history,
as Tower's menu of a file of the working copy does. Export as ZIP… and Save as
Patch… open the platform's save panel, a sheet of the window, titled by the item and with the
name the core proposes. The items of the menu of a diff's text are in
Edit and View, and a branch's Check Out, Rename…, Copy Branch Name and Delete… in Branch, where
Check Out acts on the branch shown and the others on the current branch. The menus of a changed
file and a file of a commit end their group that opens the file with Open in Diff Tool, absent
while the settings name no diff tool; File has it as Open File in Diff Tool, dimmed then. The
items of the menus
of a changed file and a file of a commit are in File and Branch, a file of the stash's Restore
File in Branch, and a commit's in Commit, where
they act on what is selected (see [The menu bar](#the-menu-bar)); a worktree's and the gutter's,
and a branch's Check Out in New Worktree…, Pin, Unpin and Export as ZIP…, are in no menu of the
menu bar, as their rows and lines have no selection, nor is a commit's Export … as ZIP… of a tag
([ADR 0259](../adr/0259-the-menu-bar-acts-on-what-is-selected.md)). A branch's menu, from
its row in the sidebar, has three groups: Check Out and Checkout in
New Worktree…; Rename…, Copy Branch Name, Pin, or Unpin for a branch pinned, the submenu Parent
Branch, Restack, where a branch of its stack is not on its parent's tip, and Export as ZIP…;
Delete…, absent
for the default branch. Check Out
is absent for the branch checked out. Parent Branch, a submenu one level deep as the guidelines
allow, lists None, then the local branches the branch can be stacked on, the parent it is on
checked, as a menu of choices of one value marks the value taken; Branch has it too, for the branch
checked out, with no submenu and dimmed on no branch
([ADR 0299](../adr/0299-a-branch-is-stacked-on-its-parent.md)). A remote's branch's menu, from its row, has two groups:
Check Out, which checks out the local branch that tracks it or makes one, and Copy Branch Name,
which copies the remote's name before the branch's; it has no Delete…. A remote's menu, from its
row, has three groups: Fetch {remote}, "Fetch upstream", absent while a fetch can't be made, which
acts at once and so has no ellipsis; Rename… and Edit URL…; Remove…. Its Fetch is in no menu of
the menu bar, as the remote's row has no selection: Repository › Fetch All Remotes fetches it with
the others, and Fetch fetches the remote of the current branch; its other items are in none either.
A worktree's menu, from
its row in the sidebar, has two
groups: Switch to Worktree, absent on the worktree open; Remove…, absent on the main worktree and
the one open, and Show in Finder. An entry of the reflog has a menu of one group, from its row:
Create Branch from Entry… and Reset to Entry…, absent while something waits; the Commit menu has
both, in a group of their own after the items of a commit of the history, for the entry the
reflog has selected, as an entry is a commit HEAD was at and its items make a branch at it and
reset to it as Create Branch from Commit… and Reset to Commit… do. A file of the area Files has
the menu of a file of a commit, from its row: Copy
File Path and Copy Relative File Path, then Reveal in Finder, Open in Editor, Open with Default Program and
Show File History, each as the File menu has it. The list of repositories of the toolbar is a menu too, whose
rows have no menu
([ADR 0223](../adr/index.md#0223)).

## The menu bar

[The menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar),
[Menus](https://developer.apple.com/design/human-interface-guidelines/menus)

- **The standard menus, in their order:** the App menu, File, Edit, Format, View, the app's own
  menus, Window, Help. Format is left out by an app that edits no formatted text.
- **The App menu:** About *App* alone in its first group; Settings…, then the app's own items of
  the whole app; Services; Hide *App*, Hide Others, Show All; Quit *App*.
- **File:** New *Item* (a document, a file or a window), Open, Open Recent, Close (Close Tab in a
  window of tabs), Save and the others of a document, Page Setup…, Print…. An app that handles no
  files may rename the menu or leave it out.
- **Edit:** Undo and Redo, which say what they undo; Cut, Copy, Paste, Paste and Match Style,
  Delete, Select All; the submenus Find, Spelling and Grammar, Substitutions, Transformations
  and Speech. Find may go in File where what is found is files or objects.
- **View** changes how every window looks, and has no items that move between windows: Show/Hide
  Tab Bar, Show All Tabs, Show/Hide Toolbar, Customize Toolbar, Show/Hide Sidebar, Enter/Exit
  Full Screen. An app has a View menu even where it has only some of these.
- **The app's own menus** go between View and Window, from the most general or used to the
  least, and list every command the app has, the rare ones too.
- **Window:** Minimize and Zoom, which every app has, for Full Keyboard Access; with tabs, Show
  Previous Tab, Show Next Tab, Move Tab to New Window and Merge All Windows; Bring All to Front;
  then the open windows by name, in alphabetical order, without panels or modal views.
- **Help:** *App* Help, which opens the help book, to which the system adds a search field; few
  other items, after a separator.
- **A menu always shows the same items.** An item that can't act is disabled, not hidden, so
  people learn what the app can do; a menu whose items are all disabled still opens. An item
  that is unavailable is dimmed and doesn't respond. The pages say nothing of a tooltip on a
  menu item; AppKit gives one (`NSMenuItem.toolTip`), and a tooltip may differ by the state of
  what it is on ([Offering help](https://developer.apple.com/design/human-interface-guidelines/offering-help):
  "Consider offering context-sensitive tooltips").
- **An item that shows or hides something says which it does now:** Show Toolbar while the
  toolbar is hidden, Hide Toolbar while it shows. A checkmark marks an attribute in effect.
- **An item that needs more input before it acts ends with an ellipsis.** Labels are verbs or
  verb phrases in title case, without articles.
- **Standard items keep their standard keys;** the app adds keys of its own only where needed.
  An item with Option as an alternate is never the only way to do something.

GitDesk: the menu bar (`MainMenu` in `Menus.swift`) has the App menu (About GitDesk, Settings…
⌘,, Install Command Line Tool…,
Services, Hide GitDesk ⌘H, Hide Others ⌥⌘H, Show All and Quit GitDesk ⌘Q), File (New
Window ⌥⌘N, New Repository…, Add Local Repository…, Clone Repository…, Close ⌘W; Open File in
Editor, Open File with Default Program, Reveal File in Finder, Show File History; Copy File
Path, Copy Relative File Path), Edit (Undo,
Redo, Cut, Copy, Paste, Delete, Select All, and Find with Find… ⌘F, Find Next ⌘G, Find Previous
⇧⌘G, Use Selection for Find ⌘E and Jump to Selection ⌘J, and after a separator Search Issues
⌥⌘F), Format (Body, Heading 1, Heading 2, Heading 3; Bulleted List, Numbered List, Checklist;
Quote, Code Block; Font with Bold ⌘B, Italic ⌘I, Strikethrough and Code; Add Link… ⌘K, as Mail,
Notes and Pages key it; Table with Insert Table and the commands of a table's rows and columns,
as Notes has it, [A table in a text](#a-table-in-a-text)), whose items act on the issue's text
edited as rich text while it has the focus, are checked where in effect and are disabled elsewhere
([A text edited in place](#a-text-edited-in-place)), View (Show Toolbar or Hide Toolbar
⌥⌘T and Show Sidebar or Hide Sidebar ⌃⌘S, as each is; Changes ⌘1, History ⌘2, Issues ⌘3,
Stashed Changes ⌘4, Reflog ⌘5, Files ⌘6, in the order of the sidebar's rows, each its place as
its key, as Tower gives its Reflog ⌘5; Show Issues in Sidebar, Show Milestones in Sidebar and
Show Reflog in Sidebar, without keys; Show
Repository List ⌘T, Diff Settings…, Expand Whole File, Collapse Expanded Lines; Show Commit
Graph, Sort Commits by Date, Sort Commits by Topology, Show Everyone's Commits; Show as List, Show
as Board, checked as
the issues are laid out; View Conflicts…), Repository, Branch,
Commit (Amend Commit…, Reset to Commit…, Check Out Commit, Reorder Commit, Edit Commit Message…,
Revert Changes in Commit, Cherry-pick Commit…; Create Branch from Commit…, Create
Tag…, Delete Tag; Copy SHA, Copy Tag; Create Branch from Entry…, Reset to Entry…), Issue (Move
to, with the board's columns, Move Up ⌥⌘↑ and Move Down ⌥⌘↓, for the card the board has
selected; see [A board of cards](#a-board-of-cards)), Window
(Minimize, Zoom, Bring All to Front, and the windows AppKit lists) and Help (GitDesk Help; Show
Keyboard Shortcuts, Report Issue…), which AppKit gives its search. AppKit adds AutoFill, Start
Dictation… and Emoji & Symbols to Edit, and Show Tab
Bar, Show All Tabs and Enter Full Screen to View. The items of the App menu that the system
gives, Edit's, Find's, Close and the toolbar's are AppKit's, enabled by the responder that
takes their action: Copy and Select All act on the diff while it has the focus (see
[Selecting and copying a diff's text](#selecting-and-copying-a-diffs-text)), and Find on the
find bar of the side of the diff that has the focus (see
[Finding in a view of text](#finding-in-a-view-of-text)), and Find… elsewhere in the history on
its search field, as the window takes it last. Search Issues is GitDesk's: it gives the
focus to the search field over the issues, its text selected, as Mail's Mailbox Search in the same
submenu goes to Mail's, and is enabled while the area Issues is shown. Repository begins with
Push ⌘P, Pull ⇧⌘P and Fetch ⇧⌘T, which fetches the remote of the current branch, and Fetch All
Remotes after it, without a key, which fetches every remote, the one of a remote's menu among
them, and is dimmed while Fetch is. Its submenu Remotes, after Add Remote…, has an item for each
remote, whose submenu has Rename…, Edit URL… and, after a separator,
Remove…, the items of a remote's menu that act on it but its Fetch, without keys; it is dimmed
while the repository has no remote. Branch begins
with Check Out ⇧⌘K, which names the branch shown ("Check Out feature/login", "Check Out
Branch" while none is), as the main views' models word it, and "Check Out" while no main view
does; Update from {default} ⇧⌘U names the default branch as they word it, and is "Update from
Default Branch" while none does, as GitHub Desktop words it with no repository; Copy Branch
Name, after Rename…, copies the current branch's name, as a branch's menu copies its own; the
submenu Parent Branch, after Review Branches…, and Restack after it, dimmed where a branch's menu
leaves it out, are a branch's menu's for the current branch. The submenu Git-Flow, after Restack,
always lists Set Up Git-Flow…, Edit Git-Flow… and, after a separator, Start Feature…, Start
Bugfix…, Start Release… and Start Hotfix…, and after another, the Finish of the branch checked
out, without keys: Set Up is dimmed once the repository is set up for git-flow, the others until
it is, as a menu always shows the same items. The Finish names the branch as the core words it,
Finish Feature “login”…, and is Finish Branch…, dimmed, on a branch of no kind; a branch's menu
has the same item after Restack for a branch of a kind, and leaves it out for another. The
Finish's sheet of a release or a hotfix has Tag Name, a text field, and Tag Message, a text view
of a few lines, over the box Delete the branch; a feature's leaves them out, as a sheet hides a
field that does not apply ([ADR 0300](../adr/0300-branches-follow-a-workflow.md)). Stash
Checked Files, after Stash All Changes, stashes the files whose boxes are checked, and is disabled
while none is or every one is; a changed file's menu has it after Stash File while it is offered.
Create Patch… and Apply Patch…, after Stash Checked Files and Restore File, write the changes
included to a patch and apply one to the working tree, with no key (see [Save panels](#save-panels)
and [Open panels](#open-panels)).
File's items after Close, Branch's Restore File, Discard Changes…, Stash File, Ignore File (Add
to .gitignore), Ignore All *.txt Files (Add to .gitignore), Track with Git LFS and Track All *.psd
Files with Git LFS, and Commit's act on what the key
window has selected: a file of the stash, a changed file in the changes, a file of a commit or a
commit in the history, or an entry of the reflog, as the item of its
context menu acts on its own. Each is disabled, not hidden, while nothing it acts on is
selected, Commit's but Reorder while several commits are, and every one of Commit's while commits
are moved by the keyboard; Reset to Entry… while something waits, as the entry's menu leaves it
out; the one that ignores the extension says "Ignore All Files of Its
Extension (Add to .gitignore)" while no file with one is selected, and the one that tracks it with
Git LFS "Track All Files of Its Extension with Git LFS"; the two of Git LFS say "Untrack …" where
`.gitattributes` tracks the file selected so, as its context menu words them; Reorder counts the commits
it moves. File's name the file, apart from Repository › Open in Editor and Show in Finder, which
open the repository's folder; Commit has one Delete Tag, which names the tags of the commit
selected and deletes them all, where the context menu has an item per tag. None of them has a
key: Copy SHA's ⌘C would be Edit › Copy's, live at the same time
([ADR 0259](../adr/0259-the-menu-bar-acts-on-what-is-selected.md)). Each group of items a
context menu and the menu bar both have is one table, `SharedItems`, which both read. An
item that
sends an action sends it to the key window, and is disabled while that window's event doesn't
offer it; with no window open, the app's items send to the app and the others are disabled.
Every item shows so. An item of an area is enabled while the sidebar lists the area, and
stays enabled on the area shown. The items that show or hide a part of the sidebar, the Issues
with their count, the group Milestones and the Reflog, keep one title, "Show Issues in Sidebar",
and are checked while the part is shown, as the guidelines mark an attribute in effect and as
Safari's Always Show Toolbar in Full Screen is: a title that turned to "Hide Issues" would stand
beside the area's item Issues and read as a command of the area. Each acts on every window of a
repository at once, as the core keeps it with its settings, and is enabled while a repository is
open; Show Milestones in Sidebar is dimmed while the Issues are hidden, as the sidebar lists no
milestone then. A part hidden takes its area's item out of reach, dimmed as the sidebar lists it
no more, and a window that showed it shows the Changes, or the History for the Reflog. Show
Sidebar is disabled while no repository is
open; Show Toolbar while the key window has none, as the settings and About have none. Branch ›
New Branch… ⇧⌘N and Merge into Current Branch… ⇧⌘M have no button in the window: the sidebar
has none for them
([ADR 0215](../adr/index.md#0215)).

## Windows

[Windows](https://developer.apple.com/design/human-interface-guidelines/windows)

- **A primary window holds the app's main navigation and content;** an auxiliary window is for
  one task or area, leads nowhere else, and usually has a button that closes it.
- **A new window opens where it helps,** as Mail's for a new message, but not by default unless
  it makes sense for the app; opening content in a new window can be offered by a command of a
  context menu or of the File menu.
- **A window is main, key or inactive.** The main window is the front one, one per app; the key
  window takes input, one on the screen, usually the main window but sometimes a panel over it;
  the others are inactive. The system draws each state differently, as long as the window uses
  its components.
- **Windows are the system's,** with no frames or controls of the app's own, and are called
  windows in what the app says.
- **Nothing critical goes in a bottom bar,** since a window is often moved with its bottom off
  the screen.
- The page doesn't speak of a window's title (the [toolbar's page](#toolbars) does), of tabs (the
  [menu bar's](#the-menu-bar) lists their items), of a window's size or place, of closing it, or
  of restoring windows when the app starts again.

GitDesk: a window per window of the core's event
([ADR 0236](../adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md)). A window
of a repository is a primary window, 1100 by 700 points, at least 800 by 560, each a little below
and right of the one opened before it, as AppKit cascades the windows of a document
(`Shell.swift`), titled by the repository open, as the main view's model names it, and by the
core's "No Repository" while none is; the toolbar doesn't show the title. A repository picked
from the list opens in the window, in place of the one it shows, as the guidelines advise
against new windows by default; with Option held, its row's alternate opens it in a window of its
own, and one open in another window brings that one forward. File › New Window (⌥⌘N, since ⌘N is
New Repository… as in GitHub Desktop) opens the window of no repository. The settings and About
are auxiliary windows (`Windows.swift`), the settings titled by the pane shown and About "About
GitDesk", with their close button alone. Closing a window, by its button or File › Close ⌘W, asks
the core to close it, which it does once its calls end; the app stays with no window open, as an
app of documents does. The core opens the windows a quit saved: the shell restores none, and sets
nothing of tabs. A window comes to the front for what the person did in GitDesk, or asked of it
from outside, by the Dock, `open` or the command line tool, which make the app active; what runs
by itself, the fetch in the background, the changes read again and the minute, brings none
forward, and a window the core brings forward while another app is active stays behind that
app's window: an app that is not active takes no window from the one that is.

## Settings

[Settings](https://developer.apple.com/design/human-interface-guidelines/settings)

- **Settings are a window,** opened by the Settings… item of the App menu and by ⌘,, which opens
  it again quickly, so it needn't stay in the Dock; no button of a window's toolbar opens them.
- **The window has a toolbar of buttons that switch between panes,** each pane a group of
  related settings. The toolbar can't be customized, always shows, and always marks the button of
  the pane shown.
- **The window is titled by the pane shown,** or *App* Settings where there is one pane.
- **It opens at the pane viewed last,** as people often change related settings more than once.
- **Its minimize and zoom buttons are dimmed:** the window takes the size of the pane shown, so
  there is nothing to enlarge.
- **Settings of a document are reached from the File menu,** not, or not only, from the App menu.
- **Settings are few, with defaults that suit most people,** general ones that change rarely;
  what belongs to a task is in the view it changes, and none repeats the system's.
- The page doesn't say whether a change applies at once or waits for a button, nor where a
  failure to save one is shown, nor anything of the text fields in a pane. The
  [toolbar's page](#toolbars) says nothing of a toolbar of panes either.

GitDesk: App › Settings… ⌘, opens the settings in a window of their own, which comes forward
where it is open, with its close button alone, minimize and zoom dimmed
([ADR 0260](../adr/0260-the-settings-apply-a-change-at-once-in-a-pane-per-region.md)). Its toolbar,
in the system's style of a settings window, has a button per pane, Integrations, Git, Prompts,
Templates and Repositories, each with its symbol and its name, the one of the pane shown
selected; it can't be customized or hidden. Integrations holds pop-up buttons of the External
editor and the Terminal, each "Default" first, and of the Diff tool and the Merge tool, each
"None" first, then the tools found installed, then those the person added. Under them the button
Custom Tools… opens a sheet over the window, titled Custom Tools, of the tools the person adds:
their list by name with + and − under it, beside the Name, the Diff command and the Merge
command, in a monospaced font, and the box "The exit code says whether the merge succeeded" of the
one selected ([A list that people add to](#a-list-that-people-add-to);
[ADR 0297](../adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md)). Its fields apply
as a pane's do, so it has no Cancel, which would have nothing to throw away: Done, its default
button, closes it, after the field being edited is applied, and so does Escape. It is 640 points
wide, as Templates. Git holds the Name, the Email and the default branch of git's global config,
then the boxes Sign commits and Sign tags and the pop-up button Signing key, "None" first, then
each key found by its name with its kind and what tells it apart as the item's subtitle ("GPG ·
4AEE18F83AFDEB23", "SSH · ~/.ssh/id_ed25519.pub"), as the tools' pop-ups mark theirs, and the
field Allowed signers file, a path with Choose…, an open panel of files alone with Choose, a sheet
of the window, whose pick applies at once as a field left does, and which an emptied field unsets;
the repository's settings have the same four under Name and Email, dimmed, Choose… too, as they
are while the global config is picked (docs/decisions.md). What the sidebar shows is no setting of a pane:
View's checked items show and hide its parts ([The menu bar](#the-menu-bar)). Templates is a
list of the commit templates beside the Name and the Message of the one selected, and
Repositories a list of the groups of the
repositories beside the Name of the one selected and the repositories, each with its group
([A list that people add to](#a-list-that-people-add-to)), each 640 points wide where the other
panes are 480, so that the fields keep a form's width beside the list. The window is titled by
the pane shown, takes the size of that pane, and opens at the pane
viewed last, which the core keeps with the settings. A pane is a column of its settings, a label
over each field and a hint under it, with no button that saves and none that cancels: a change
applies at once. A checkbox, a pop-up button and a radio button apply as they change; a text field
when it is left or Return is pressed, and only a value that is valid, where an invalid one shows
its error and saves nothing; a field left shows its value as it is saved, a branch's name as git
takes it. A change that fails to save is the window's notice, in the red box with a symbol of
warning a main view shows it in, at the foot of the pane ([Notices](#notices)), in the core's
words, which name the file that couldn't be written; the field goes back to what was saved last.
The close button, ⌘W and Escape close the window. The repository's settings are a sheet of its
window, from Repository › Repository Settings….

## About

[The menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar),
the standard About panel of AppKit (`orderFrontStandardAboutPanel(options:)`)

- **About *App* is the first item of the App menu,** alone in its group, and opens the About
  window.
- **The About window says what the app is:** the system's panel shows, centered, the app's icon,
  its name, its version, an area of credits and its copyright. The credits are rich text the
  bundle carries (`Credits.rtf`, `.rtfd` or `.html`), drawn in a view that scrolls and adapts to
  dark mode.
- **It is a panel with a close button alone:** no button closes it, and it is neither minimized
  nor zoomed.
- The guidelines say nothing of where acknowledgements of third-party software go; apps put them
  in the credits, or in a window or sheet of their own opened from About or the Help menu.

GitDesk: App › About GitDesk opens About in a window of its own, titled "About GitDesk", with
its close button alone, which comes forward where it is open. It shows, centered as the system's
panel does, the app's icon, "GitDesk" in bold, its version, and two buttons, Release Notes… and
Third-Party Notices…, the texts the app ships (`RELEASE_NOTES.md`, `THIRD_PARTY_NOTICES.md`).
Each opens a sheet over the window, titled as its button without the ellipsis, with the text,
Markdown shown as plain text in the system's monospaced font in a sheet wide enough for a line
of 100 characters, where a longer line wraps, in a view that scrolls and can be selected, and Close, the default button;
Return and Escape close it with the focus in the text too. Two texts long enough to be read apart
don't share the one area of credits of the system's panel, and GitHub Desktop opens its notices
in a dialog of their own from About too. The close button, ⌘W and
Escape close the window. It has no copyright line, as GitDesk states none.

## Sheets, popovers and alerts

[Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets),
[Popovers](https://developer.apple.com/design/human-interface-guidelines/popovers),
[Alerts](https://developer.apple.com/design/human-interface-guidelines/alerts)

- **A sheet asks for what a task needs, or holds a short task,** before people go back to the
  window; a long flow wants something else. In macOS the window under it is dimmed, and the
  app's other windows can still be used. A sheet opens at a size that suits it; one people may
  want larger can be resized.
- **One sheet at a time.** A sheet that leads to another closes before the other opens.
- **A sheet's buttons:** Cancel (or Close) leaves without saving; Done finishes, and goes with a
  Cancel or a Back. The page doesn't say where the buttons go or which is the default.
- **A popover holds a little information or a few related tasks,** with its arrow at what opened
  it. It closes on a click outside or on a choice, and stays open while several choices can be
  made. Closed by a click outside, it keeps what was done in it; only Cancel throws it away.
- **One popover at a time,** none opened from another, and nothing over a popover but an alert.
  A popover warns of nothing: that is an alert's.
- **An alert is rare,** for what needs acting on, not for information alone, nor for a common
  action that can be undone. Its title says what happened, never just "Error".
- **An alert shows a title, an optional informative text, and its buttons;** in macOS it can
  hold a text field, where people's input is what resolves the situation. The title is short
  and wraps over two lines at most; a fragment is in title case with no ending punctuation. The
  informative text is there only where it adds value, in short complete sentences.
- **An alert has up to three buttons,** titled by what they do, with OK only where the alert
  just informs. The default button is on the trailing side, Cancel on the leading side. Cancel
  is never the default; to make people read, no button is.
- **The destructive style marks an action people didn't choose.** One they chose, as Empty
  Trash, is not styled destructive, and Return confirms it. The
  [Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons) page adds that
  a destructive button is not given the default role.
- **Escape and ⌘. cancel an alert.** A macOS alert may have a box that stops it coming back.

GitDesk: every dialog is a sheet of the window (`Sheets.swift`), 480 points wide or 640 with a
list of files, as tall as what it holds, not resizable; a new dialog closes the one before.
Escape sends Cancel. Its buttons are at the trailing end, Cancel then the primary one, any other
at the leading end. The primary button is the default; where the action destroys what can't be
got back, no button is, so Return confirms nothing, and Cancel never is. A confirmation asks
before what people chose, so its button has no destructive style. A confirmation is such a
sheet, with "Do not show this message again" where a setting turns it off; an error is one
titled by what failed, "Couldn't Push", with git's words and Close, as GitHub Desktop's
([decisions](../decisions.md)). The app's error, which no window shows, as a page of the help
that doesn't open, is an alert titled by what failed, "Couldn't Open the Page", with the cause as
its informative text and OK, a sheet of the window in front, else a window of its own. A dialog
with a form shows its message, where it has one,
between its title and its fields, as an alert its informative text over its text field, and its
explanation under the fields. A field the core puts a prefix before, the name of a branch git-flow's
Start makes, has the prefix as text at its leading side, "feature/", in the line of the field, as
a fixed part of the value is shown beside a text field rather than in it; the setup of git-flow
groups the two branches and the prefixes, each group a column of labelled fields. A choice of a
confirmation that would overwrite something says so
under the choices while it is chosen, in secondary text after a yellow warning symbol, as
GitHub Desktop's Switch Branch dialog does over a stash. A row of the conflicts dialog has the
file's name after an orange warning symbol, and at the trailing end of that line, in secondary
text, the core's count of the conflicts its markers mark, "2 conflicts", as Mail has a
mailbox's count, where GitHub Desktop has it under the path; under them, in secondary text, what
each side did, then the choices, and under them the apps the file opens in: Open in Merge Tool…
first, where the settings name a merge tool and both sides have the file, then the editor, the
default program and Finder; while the merge tool is open the window waits under its overlay,
"Waiting for the merge tool to close…", with Cancel. A resolved row, under the conflicted ones, has the file's name
after a green checkmark, what it is under it in secondary text, and Undo where the core offers
it: a file whose markers were edited out has none, as GitHub Desktop's. The status line of the
merge and the rebase dialog, under the list of branches, and that of a comparison, above its
merge button, have before them the symbol of what the core foresees of the merge, as GitHub
Desktop's: a small spinner while it reads, a green checkmark where it is clean, an orange warning
symbol where files would conflict and a red cross where it can't merge; the symbol is not told
to VoiceOver, which reads the line. The review of the branches, Branch › Review Branches…, is
such a sheet, 480 points wide: its message, then the branches in a rounded box as the conflicts
dialog's files are, which scrolls past 300 points, a row each with a checkbox titled by the
branch, its marks "Fully merged" and "Stale" in secondary text at the trailing end of that line,
as a sidebar's row has them, and under it, in secondary text, when it was last committed to; a
checkbox is a choice of many, the platform's control for an option that is on or off
([Toggles](https://developer.apple.com/design/human-interface-guidelines/toggles)).
Its button names how many it deletes, "Delete 2 Branches", dimmed while none is picked; while a
branch not fully merged is picked, the core's warning stands under the box after a yellow
warning symbol, as the Switch Branch dialog's does, and the button is no default one, as a
deletion that can't be undone has it. A review that lists none says so in secondary text in the
box's place. The diff settings and the options of
the filter of the files are transient popovers under their control (`Shell.swift`); a click
outside closes them and does what was clicked, in one click, as the platform lets the click
through, and a click on their own control closes them; each change in them is sent as it is
made, and the window under them shows what it offers now. A sheet stays open under a menu or a
popover the core opens over it.

## Notices

[Feedback](https://developer.apple.com/design/human-interface-guidelines/feedback),
[Alerts](https://developer.apple.com/design/human-interface-guidelines/alerts),
[Popovers](https://developer.apple.com/design/human-interface-guidelines/popovers),
[Menus](https://developer.apple.com/design/human-interface-guidelines/menus)

- **Status goes in the interface, near what it is of,** so people get it without acting on it or
  leaving what they do; feedback is accurate, and none is given that isn't needed.
- **An alert is for what is critical and can be acted on,** not for information alone.
- **A popover warns of nothing,** and a menu holds commands, which close it as they act.
- The guidelines name no component for a failure that happened beside what people do.

GitDesk: a call that runs beside the user and fails, an automatic fetch or a diff that can't be
read, opens no dialog: the window's notice says it, in the core's words, in red, until it is
over ([architecture-state.md](../architecture-state.md)). A main view shows it in a box of its
own tinted red, as the banner of an operation that waits is tinted orange, with a symbol of
warning before its words, which wrap; it covers nothing, and pushes down what is under it, as
the find bar takes its own room over a diff's text: in the changes between the file's path and
the diff, over the find bar where it is open, in the history over the commit's details, in the
stash under the list's header. A dialog shows it under its message in secondary text, the error
dialog too, but where its error is the failure the notice says, or one git gives the same
cause, which would read as the same thing said twice. A popover and a menu show none: they stay open as it
comes, and the main view under them, which they leave in sight, shows it. A pane of the settings
shows the notice of a change of it that failed to save as a main view does, in its red box at
the foot of the pane, under the field it is of, until a change saves
([Settings](#settings)). The welcome, the blank slate, the start that failed, a repository that
is missing, About and Keyboard Shortcuts never hold one, as all a notice says there is of a
repository open, and show none.

## Open panels

[File management](https://developer.apple.com/design/human-interface-guidelines/file-management)

- **The platform's file browser is used to open,** unless there is a strong reason for one of the
  app's own; people know it, with its sidebar, its search and its views.
- **It starts in a place that suits the task,** such as Documents or the folder used last, and
  people can browse the rest of the file system from there.
- **Its button is titled by the task,** as Insert, in place of Open where Open says less.
- **It shows the items the task can use,** as only PDFs for a reader of PDFs.
- The page doesn't say whether an open panel is a sheet or a window of its own. Finder's Open With
  › Other… opens one titled Choose Application, on the Applications folder, where only
  applications can be chosen, with Open.

GitDesk: a folder's field has Choose…, an open panel of folders alone with Choose, a sheet of the
dialog, and the field of a file the settings name, the allowed signers', one of files alone (see
[Buttons, text fields, pop-up buttons and toggles](#buttons-text-fields-pop-up-buttons-and-toggles)).
Repository › Open With… ⌥⇧⌘A opens the chooser of a program (`ProgramChooser` in
`Effects.swift`) as Finder's Open With › Other… does: titled Choose Application, on the
Applications folder, applications alone, one at a time, with Open; a sheet of the repository's
window, or a window of its own where that window has a sheet. Open opens the repository's folder
with the application chosen; Cancel opens nothing, and nothing says so. Branch › Apply Patch…
opens the platform's open panel of a file the core reads (`FilePicker` in `Effects.swift`), titled
Apply Patch, with Apply, where one file of the extension patch, diff or mbox can be picked; a sheet
of the repository's window, or a window of its own where that window has a sheet. Apply applies
the patch; Cancel applies nothing, and nothing says so.

## Save panels

[File management](https://developer.apple.com/design/human-interface-guidelines/file-management)

- **The platform's save panel is used to save,** with its folders, its tags and its field of
  the name, as people know it.
- **It proposes a useful name,** which people may type over, and keeps the extension of the
  file's type.
- **A save panel that exports is titled by the task,** and its button says what it does, as
  Export.

GitDesk: Export as ZIP… and Save as Patch… of a commit's and a branch's menus open the platform's
save panel (`SavePanel` in `Effects.swift`), titled Export as ZIP or Save as Patch, with Export or
Save, of the type ZIP or patch, with the name the core proposes, the repository's folder's and the
short SHA or the ref, such as `gitdesk-1a2b3c4.zip`; a sheet of the repository's window, or a
window of its own where that window has a sheet. Its button writes the file; Cancel writes
nothing, and nothing says so. Branch › Create Patch… opens it titled Create Patch, with Save, of
the type patch, proposing the repository's folder's name and `changes`, `gitdesk-changes.patch`.

## Buttons, text fields, pop-up buttons and toggles

[Buttons](https://developer.apple.com/design/human-interface-guidelines/buttons),
[Text fields](https://developer.apple.com/design/human-interface-guidelines/text-fields),
[Pop-up buttons](https://developer.apple.com/design/human-interface-guidelines/pop-up-buttons),
[Toggles](https://developer.apple.com/design/human-interface-guidelines/toggles)

- **A push button that opens another window, view or app ends with an ellipsis.** Its title is
  a few words in title case, best begun by a verb.
- **The most likely action has the prominent style,** one or two per view; style, not size,
  sets it apart.
- **A text field's placeholder disappears as people type,** so a separate label can say what the
  field is for. A field is about as wide as what it takes. When a value is checked depends on
  it: an email when people leave the field, a user name before they do.
- **A pop-up button is for a flat list of exclusive choices,** with a useful default and a label
  that lets people guess its choices.
- **A pull-down button opens a menu of commands or items of what the button is for,** such as an
  Add button that asks what to add; exclusive choices that are no commands are a pop-up
  button's. A view's primary actions are not hidden in one. Its menu has three items or more,
  and not so many that one is hard to find; it needs no title. The page has nothing more for
  macOS ([Pull-down buttons](https://developer.apple.com/design/human-interface-guidelines/pull-down-buttons)).
- **A menu groups related items between separators,** ends an item that asks for more with an
  ellipsis, marks with a checkmark what is in effect, and may be long where it lists what people
  added. A submenu is used sparingly, one level deep, of about five items at most, and is
  for a term that more than two items of a group repeat
  ([Menus](https://developer.apple.com/design/human-interface-guidelines/menus)).
- **Checkboxes, switches and radio buttons are in the window's body,** never in its toolbar. A
  checkbox is for one setting on or off; radio buttons for two to about five exclusive choices,
  a pop-up button for more. A switch is for a setting to stress, and doesn't replace a checkbox.
- The pages don't say whether a choice in a form applies at once.

GitDesk: a form's field has its label over it and its error and hint under it (`Forms.swift`),
and the list of a dialog that picks a branch has the error of the branch picked under it, in red
as a field's, apart from what a submit does with it, in secondary text (`Sheets.swift`). A form
has large controls, a text field at least 300 points wide; a field of a folder or a file has
Choose…. A text of
several lines is a text view in a box drawn as a text field's, on the text's background in a thin
border, monospaced for patterns of files and in the system font for prose, such as the squash's
description; the commit's description beside the diff, which has no field over it, is a filled
box. A flag is a
checkbox, an enum a pop-up button or radio buttons. The core checks a field at each edit and
says when its error shows. The commit's summary and description show their names as
placeholders only (`ChangesScreen.swift`). The toolbar's repository button is a pull-down
button: its menu has the field that filters it at its top (see [A search field and a filter over
a list](#a-search-field-and-a-filter-over-a-list)), lists the repositories, the open one checked,
and after a separator Clone
Repository…, New Repository… and Add Local Repository…, a group of its own rather than a
submenu, which would hide them behind one more step (`Menus.swift`). Templates, under the
commit's description, is a pull-down button: its menu lists Git's Template while git names one,
GitDesk's templates by name, and after a separator Edit Templates…; a pick is an edit of the
message, which ⌘Z takes back ([ADR 0292](../adr/0292-gitdesk-keeps-commit-templates-of-its-own.md)).

## Disclosure buttons

[Disclosure controls](https://developer.apple.com/design/human-interface-guidelines/disclosure-controls)

- **A disclosure control hides details until they are relevant,** and keeps what people use most
  in sight.
- **A disclosure triangle shows and hides what belongs to a view or a list,** as the Finder's
  folders in a list; it points to the content hidden from the leading edge, and down while it
  shows it, and has a label that says what it shows.
- **A disclosure button shows and hides what belongs to a control,** as the Save sheet's button
  beside its name field; it points down while its content is hidden and up while it shows, and
  the view grows or shrinks with it. It sits near what it shows and hides, and a view has one at
  most. The page adds nothing for macOS, and says nothing of text that is cut, nor whether the
  control shows where there is nothing more to show.

GitDesk: the description of the commit the history shows is in a box of eight lines that
scrolls; where it is longer, a disclosure button (`NSButton.BezelStyle.pushDisclosure`) beside
its top shows it whole, pointing up then, and collapses it again, from its first line. Its help
and its label are the core's words, GitHub Desktop's: "Expand" and "Collapse", "Expand commit
description" and "Collapse commit description" ([decisions](../decisions.md)). The button keeps
its room while it is hidden, so the description is as wide with it as without. Expanded, the
description gives way to the files and the diff under it, which keep 160 points, and scrolls in
the rest (`CommitDetails.swift`).

## Combo boxes

[Combo boxes](https://developer.apple.com/design/human-interface-guidelines/combo-boxes)

- **A combo box is a text field with a list of choices under it,** on macOS only: people type a
  value of their own or pick one of the list.
- **Its field starts with a meaningful default from the list,** though it may start empty; the
  default need not be the list's first item.
- **An introductory label says what the list holds,** in title case, ending with a colon.
- **The list offers the most likely choices.**
- **An item of the list is no wider than the field,** which would cut it and make it hard to read.
- The pages don't say what a row of the list may show beside its value.

GitDesk: the field of the branch of a worktree added, in the sheet Add Worktree, is a combo box
(`FormCombo`, `Forms.swift`) under its form's label, whose list offers the branches no worktree
has checked out: a name typed and one picked are edits of the form alike. The branch to compare
with is picked from a list a button opens, not a combo box, which Compare to Branch opens with
the focus in its filter (see [Toolbars](#toolbars)).

## Dialogs that ask for a password

[Text fields](https://developer.apple.com/design/human-interface-guidelines/text-fields),
[Entering data](https://developer.apple.com/design/human-interface-guidelines/entering-data),
[Sheets](https://developer.apple.com/design/human-interface-guidelines/sheets),
[Alerts](https://developer.apple.com/design/human-interface-guidelines/alerts),
[Managing accounts](https://developer.apple.com/design/human-interface-guidelines/managing-accounts),
[NSSecureTextField](https://developer.apple.com/documentation/appkit/nssecuretextfield),
[Password AutoFill](https://developer.apple.com/documentation/security/password-autofill)

- **A password is typed into a secure text field,** always, for any data that is private: it
  shows a small filled circle for each character. AppKit's is `NSSecureTextField`, for a
  password or any text that must be kept secret.
- **A password field is never filled in beforehand;** people type it, or the keychain or
  biometrics fill it.
- **A label says what a field is for,** as a placeholder disappears once people type. Fields
  that belong together are stacked, evenly spaced, of one width, and Tab moves between them in
  order, as the system does by itself.
- **A password is checked before people leave its field,** and a button that goes on is
  available only once what it needs is there.
- **An alert may hold a secure text field** where a password is what resolves the situation. A
  button says what it does; Cancel is titled Cancel, is never the default, and the default
  button is on the trailing side. Escape cancels.
- **A sheet is modal to its window** and holds a short task, one at a time; the app's other
  windows can still be used.
- **Sign-in names its method,** and asks only when what people do needs it. A text field tells
  password AutoFill what it holds by its content type, `username` or `password`; AutoFill offers
  the person's saved passwords there, and suggests and saves a new password for a `newPassword`
  field of an app with an associated domain.
- The pages ask for no button that shows the password, and say nothing of pasting into a
  secure field, nor of where the focus starts in a sheet.

GitDesk: git's questions are sheets of the window, drawn as the other dialogs with a form
([ADR 0252](../adr/0252-git-asks-for-credentials-in-a-dialog.md)): "Sign in to example.com" with
Username and Password, "SSH Key Passphrase" with Passphrase, and any other question of git or
ssh, "Git Asks", with Answer, each with Cancel and its button, Sign In, Unlock or OK, the
default, which the core withholds while a field it needs is empty. What each says is its
message, over its fields, as an alert's informative text over its text field: the words on a
personal access token, the key's path, git's question. Nothing but the buttons is under the
last field, where the system draws its Passwords… under the focused field. A title names no
path, so it stays on one line. A new host
is a confirmation, "Trust example.com?", with the key's type and fingerprint and Trust. The
password, the passphrase and the answer are `NSSecureTextField`s, which show dots, take a paste
and give no copy; each starts empty and nothing shows the text typed. Username, which the
dialog leaves out where the URL names it, and Password tell AutoFill they are a username and a
password, so the person's saved passwords can fill them, which the system offers with its
Passwords… under the focused field; a passphrase or an answer is no
account's and has no content type. The fields are no `newPassword` and the app has no
associated domain, so nothing offers to save what was typed: GitDesk stores no password
([limits](../limits.md)), and the person's credential helper is told the one that worked, by
git. The focus starts in the first empty field the dialog shows, Username or Password; Return
answers while the button is available, and Escape cancels, as Cancel does, which gives git up.
No overlay of the call that asks covers its sheet; the call's progress shows again once it is
answered.

## Segmented controls

[Segmented controls](https://developer.apple.com/design/human-interface-guidelines/segmented-controls)

- **A segmented control in a toolbar may switch views;** in the main area of a window a tab view
  does.
- **One control either selects or acts,** not both, and holds text or images, not a mix. Its
  labels are nouns in title case, of about the same width, five to seven at most.
- **Each segment has a tooltip** where the app has tooltips.

GitDesk: the sidebar's rows move between the areas of a repository, not a segmented control
([ADR 0213](../adr/index.md#0213)). Open and Closed over the issues
selects which issues the list shows and switches no view (see
[A search field and a filter over a list](#a-search-field-and-a-filter-over-a-list)); the core
words each segment's tooltip (`IssueState.help`). List | Board, in the toolbar, switches how the
area Issues lays its issues out, as the page allows a control of a toolbar to switch views (see
[A board of cards](#a-board-of-cards)).

## Accessibility

[Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility),
[VoiceOver](https://developer.apple.com/design/human-interface-guidelines/voiceover),
[Keyboards](https://developer.apple.com/design/human-interface-guidelines/keyboards)

- **Every key element of the interface has a label,** which VoiceOver says and which isn't shown.
  The system's controls have generic labels; an app gives them labels that say what they are
  for, and gives one to each element of its own. The labels change as the interface does.
- **An image that means something is described,** with only what the image itself says, as
  VoiceOver says the captions beside it too; one that is decoration alone is left out, which
  spares people's time.
- **Information is conveyed with more than color,** by distinct shapes or symbols beside the
  colors, as people who are color blind may not tell red from green or blue from orange apart.
- **Elements are grouped as they belong together,** so VoiceOver says an image with its caption,
  and a change of what is shown is told to VoiceOver.
- **The keyboard alone can navigate and use the app,** with Full Keyboard Access; the system's
  keyboard shortcuts, its accessibility shortcuts among them, are not overridden.
- The pages don't say in which case a label is written, nor which key acts on the row of a list
  that has the focus.

GitDesk: a control that shows a symbol alone has the core's words as its label, as the toolbar's
diff settings ("Diff Settings") and the button of the remote's menu ("Push, pull, fetch
options"), and the button of a comparison's strategies ("Merge options"), in GitHub Desktop's
words ([decisions](../decisions.md)); one whose label is a title, as the repository button's
"Current Repository", is in title case, and one in GitHub Desktop's words is in its case. A mark
that means something has the core's words as its label and its help: the kind of a changed file,
"New", "Modified", "Deleted", "Conflicted" or "Resolved", beside its color and its symbol, a
square with a plus, a dot, a minus or a checkmark, or for a conflicted file a triangle with an
exclamation mark, as SF Symbols mark a warning; the arrow of a commit not pushed; the mark of a
merge commit; the checkmark of the branch checked out ("Current branch")
and of the worktree open ("Current worktree"). A row's symbol that only decorates it is left out
of what VoiceOver says. A field of a form is named by its label over it, and a field that shows its
name as a placeholder alone, the commit's summary and description and the filter of the changed
files, by that name. The checkbox of a changed file is named by the file's name, and has the
words of what it includes as its help ("Left out of the next commit: click to include it"); the
box that includes every file is named by the count beside it, as GitHub Desktop's is. Space
includes or leaves out the changed file selected while the list has the focus, as a click on its
checkbox does, and as GitHub Desktop's Space does; Return is left to the list, as a list of macOS
opens or edits its row with it, as the Finder renames one ([decisions](../decisions.md)).

## Progress

[Progress indicators](https://developer.apple.com/design/human-interface-guidelines/progress-indicators)

- **People can halt a process where that is feasible,** with a Cancel button where halting it has
  no bad effect, and are told where halting has one, with a chance to go on.
- The page doesn't say what Cancel shows while a process stops.

GitDesk: a call that can be cancelled has Cancel, on the overlay of a call that blocks and on its
row of the pill of the calls beside the user; the overlay of a quit has none. Once Cancel is
clicked, the call is being cancelled until it ends, and Cancel shows disabled meanwhile, so it
says that the click was taken.

## Keyboard shortcuts

[Keyboards](https://developer.apple.com/design/human-interface-guidelines/keyboards)

- **People expect each standard shortcut to do what Apple's table says,** across the system and
  most apps. A standard shortcut is not given to another action, unless its own makes no sense
  in the app, as ⌘I may be Get Info in an app that styles no text.
- **An action of the app's own that people use often gets a key of its own,** rather than one
  taken from a standard command; only the most used commands get keys.
- **Control is avoided as a modifier:** the system uses it in many features of its own.
- **Command is the main modifier of a key of the app's own, and Shift the second,** one that
  goes with a related key. Option is for rarer commands. Modifiers are listed in the order
  Control, Option, Shift, Command. A modifier added to a standard key doesn't make a key for an
  unrelated command: ⇧⌘Z is Redo's because ⌘Z is Undo's.
- The page doesn't mark which keys the system takes before the app, nor which edit text. In the
  table below, "system" is a key whose row is a feature of the system, "text" one whose row acts
  on selected text or characters, and "app" a command of the app's menus.

| Key | The table's command | Kind | In GitDesk's menus |
|---|---|---|---|
| ⌘Space | Spotlight | system | — |
| ⌘Tab | Next app | system | — |
| ⌘\` | Next window of the app | system | — |
| ⌘N | New document | app | File › New Repository… |
| ⌘O | Open a document | app | File › Add Local Repository… |
| ⌘W | Close the window | app | File › Close |
| ⇧⌘W | Close a file and its windows | app | — |
| ⌥⌘W | Close all windows | app | — |
| ⌘T | Fonts window | app | View › Show Repository List |
| ⌘, | Settings | app | GitDesk › Settings… |
| ⌘Q | Quit | app | GitDesk › Quit GitDesk |
| ⌘H, ⌥⌘H | Hide the app, hide the others | app | GitDesk › Hide GitDesk, Hide Others |
| ⌥⌘T | Show or hide a toolbar | app | View › Show Toolbar or Hide Toolbar |
| ⌘M | Minimize | app | Window › Minimize |
| ⌃⌘F | Full screen | app | — |
| ⌘P | Print | app | Repository › Push |
| ⇧⌘P | Page Setup | app | Repository › Pull |
| ⌘S | Save | app | — |
| ⇧⌘S | Duplicate or Save As | app | Branch › Stash All Changes |
| ⌘A | Select all | text | Edit › Select All |
| ⇧⌘A | Deselect all | app | Repository › Open in Editor |
| ⌘Z, ⇧⌘Z | Undo, Redo | text | Edit › Undo, Redo |
| ⌘X, ⌘C, ⌘V | Cut, Copy, Paste | text | Edit › Cut, Copy, Paste |
| ⌘F | Find window | app | Edit › Find › Find… |
| ⌥⌘F | Jump to the search field | app | Edit › Find › Search Issues |
| ⌘B | Bold | text | Format › Font › Bold |
| ⌘I | Italic, or an Info window | text, app | Format › Font › Italic; Repository › New Issue… |
| ⌘G, ⇧⌘G | Find the next, the previous | app | Edit › Find › Find Next, Find Previous |
| ⌘E | Use the selection to find | app | Edit › Find › Use Selection for Find |
| ⌘J | Scroll to the selection | app | Edit › Find › Jump to Selection |
| ⌘? | Help menu | app | — |
| ⌘. and Esc | Cancel | app | a sheet's Cancel |

Keys GitDesk's menus use or the decided ADRs name that the table doesn't list: ⌘1, ⌘2, ⌘3, ⌘4, ⌘5, ⌘R,
⌘⌫, ⇧⌘⌫, ⇧⌘B, ⇧⌘D, ⇧⌘E, ⇧⌘F, ⇧⌘H, ⇧⌘K, ⇧⌘M, ⇧⌘N,
⇧⌘O, ⇧⌘R, ⇧⌘T, ⇧⌘U, ⌥⌘N, ⌥⌘↑, ⌥⌘↓, ⌥⇧⌘A, ⌃⌘S and ⌘K.
The table has no key with K or R.

- **GitHub Desktop and Tower,** looked up for the keys of a list of issues or requests: GitHub
  Desktop has no view of issues, and gives its Create Issue on GitHub ⌘I
  (`create-issue-in-repository-on-github` in `app/src/main-process/menu/build-default-menu.ts`);
  its ⌘R creates a pull request, which GitDesk has no command for. Tower's help, *Keyboard
  Shortcuts*, gives the view of its pull requests ⌘4 and "Refresh / reload data" ⌘R, and no key
  to create, search, filter, close, reopen, edit or comment on a pull request.

GitDesk: a key of GitDesk's doesn't clash with a key that is live at the same time. The keys
the system takes everywhere, such as ⌘Space, ⌘Tab and ⌘\`, are never GitDesk's, and the keys
that edit text are the text's while a text has the focus: an item whose key edits text, such
as Remove… ⌘⌫, is disabled while a text is edited, so the key reaches the text. A key of
Apple's table whose command GitDesk doesn't have is free, as the guidelines allow where the
command makes no sense in the app: ⌘P (Print) pushes and ⇧⌘P (Page Setup) pulls, as GitDesk
prints nothing; ⌘T (the Fonts window) shows the list of repositories, ⇧⌘A (Deselect All)
opens the editor, and ⇧⌘S (Save As) stashes all changes. ⌃⌘S shows and hides the sidebar, the
key of the Finder and Mail; no other key of GitDesk's takes Control, and Open in Terminal has
none, as \` with Command is the system's. Space with no modifier, which the guidelines' table of keys
gives no command, includes or leaves out the changed file selected
while the list of the changes has the focus; it is no item of a menu.

The area Issues has keys for what is done in it most, each enabled while the area is shown:
Repository › New Issue… is ⌘I, GitHub Desktop's key of its issue, which Apple's table gives
Italic and an Info window; ⌘N, ⇧⌘N and ⌥⌘N are taken. Italic is GitDesk's only in an issue's
text edited as rich text, where Format › Font › Italic takes ⌘I, as a key that edits text is
the text's: while that text has the focus Italic shows ⌘I and New Issue… none, and elsewhere New
Issue… has it, as AppKit gives a key two items of the menu bar have to its Format menu's
Italic.
Format's Add Link… is ⌘K, the key of Mail, Notes and Pages, which the table doesn't list.
Issue › Move Up and Move Down are ⌥⌘↑ and ⌥⌘↓, which no command of Apple's table and no binding
of the system's text editing has (⌘↑ and ⌥↑ move the caret, ⌃↑ is Mission Control's).
Repository › Sync Issues is ⌘R, Tower's key that brings in what the remote has; the
table has no key with R, and GitDesk no pull request that GitHub Desktop's ⌘R would create. Edit ›
Find › Search Issues is ⌥⌘F, the table's key that goes to the search field. The others have none,
as neither GitHub Desktop nor Tower gives one to the like of them, and each is a control in sight
of what it acts on: Close Issue and Reopen Issue, done once to an issue and under its comments
beside Comment, which ⌘Return presses; Edit of the title and of the description, beside each,
whose field Return or ⌘Return saves; and Open and Closed over the list, a choice of two in one
click. The area itself is ⌘3, as the View menu has it.

## The list of keyboard shortcuts

[Keyboards](https://developer.apple.com/design/human-interface-guidelines/keyboards),
[The menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar),
[Windows](https://developer.apple.com/design/human-interface-guidelines/windows)

- **The guidelines' list of an app's keys is the system's shortcut interface** of visionOS, shown
  while Command is held: it is ordered as the menus are, by the system's categories such as File,
  Edit and View, shows every category in one view, and lists in each only the commands that have
  a key. macOS has no such interface: the menus show each item's key beside it.
- **The list is flat,** without the titles of submenus, so an item's title says what it does
  without its submenu.
- **Modifiers are written in the order Control, Option, Shift, Command,** before the key, and the
  upper character of a key is written as it is, not with Shift: ⌘? rather than ⇧⌘/.
- **Help has few items:** the app's help first, then, after a separator, a few others.
- **An auxiliary window is for one task or area,** and leads nowhere else.
- The pages say nothing of a window that lists an app's keys on macOS, nor whether a list shows
  the commands that can't act now.

GitDesk: Help › Show Keyboard Shortcuts, after GitDesk Help and its separator and before Report
Issue…, opens the list in a window of its own, titled "Keyboard Shortcuts", which comes forward
where it is open, with its close button alone, as About has; the item acts whatever window is in
front and with none, and has no key, as GitHub Desktop's has none and ⇧⌘/ is the system's search
of the Help menu. The window shows one list in a view that scrolls: the menus of the menu bar in
their order, each the title of its group, and under it the items of that menu that have a key,
in the menu's order, a submenu's among them (Edit's Find… and Find Next), each with its title on
the left and its key on the right, as the menu writes it (⇧⌘K). It lists every item that has a
key, whether it can act now or not, as a menu shows them all, and leaves out a menu with none,
such as Commit and Help. The titles and keys are those the menu bar is made with, so the list
says what the menus do: "Check Out" and "Update from Default Branch", which the menus word by the
branch, and "Hide Toolbar" and "Hide Sidebar" for the items that say which they do now. The items
AppKit adds to the menus, such as Enter Full Screen, are the system's, and not listed. Nothing in
it is selected, and the close button, ⌘W and Escape close it.
