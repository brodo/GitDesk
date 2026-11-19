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
- The page says nothing of a toolbar's items in relation to the panes of a split view under it.

GitDesk: the toolbar is an `NSToolbar` (`shells/macos/Sources/GitDesk/Toolbar.swift`) with the
switcher of the main views, then the buttons of the repository, the worktree, the branch and
the remote, and the diff settings.

## Sidebars and split views

[Sidebars](https://developer.apple.com/design/human-interface-guidelines/sidebars),
[Split views](https://developer.apple.com/design/human-interface-guidelines/split-views)

- **A sidebar is for moving between the areas of an app or its top-level collections,** such as
  folders or mailboxes. It shows two levels at most; what is deeper goes into a list between
  the sidebar and the detail.
- **The leading pane of a split view is where one navigates;** the next pane shows what the
  selection holds, and a third what that holds. Each pane that leads to the detail keeps its
  selection highlighted.
- **A sidebar can be hidden,** by a button or by Show Sidebar and Hide Sidebar in the View
  menu, and is not hidden to begin with. A pane that can be hidden has more than one way back:
  a toolbar button, a menu command, a shortcut.
- **Panes have a least and a greatest size** that keep the divider in sight, and the divider is
  the thin one.
- **Nothing critical is at the bottom of a sidebar:** a window is often moved so that its
  bottom is off the screen.
- The pages don't say whether a sidebar runs the full height of the window, nor how wide it is.

GitDesk: the main views are split views of two panes (`SplitView`), a list on the leading side,
of the changed files, the commits or the stashes, and what the selection holds beside it. The
list is content, not navigation between areas: the switcher in the toolbar does that.

## Segmented controls

[Segmented controls](https://developer.apple.com/design/human-interface-guidelines/segmented-controls)

- **A segmented control in a toolbar may switch views;** in the main area of a window a tab view
  does.
- **One control either selects or acts,** not both, and holds text or images, not a mix. Its
  labels are nouns in title case, of about the same width, five to seven at most.
- **Each segment has a tooltip** where the app has tooltips.

GitDesk: the switcher of the main views, *Changes* and *History*, is a segmented control in the
toolbar.

## Keyboard shortcuts

GitDesk: the shell takes no key that macOS uses. A key the system gives to text editing, such
as ⌘⌫, is the text's while a text is edited.
