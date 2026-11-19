# The toolbar has one section beside the sidebar's

[ADR 0213](0213-the-main-window-has-a-sidebar-that-navigates-and-three-panes.md) puts the
toolbar's items over the panes by two tracking separators: `.sidebarTrackingSeparator` after the
toggle, and an `NSTrackingSeparatorToolbarItem` on the divider of the list and the detail, with
the repository and the worktree over the list, and the diff settings and the remote over the
detail. It asks that what this relies on of AppKit is tried first.

Tried, in a window built as the shell's (`.fullSizeContentView`, a unified toolbar, an
`NSSplitViewController` of a sidebar, a content list and a detail; macOS 27.0), laid out and
drawn off screen, every frame printed:

- The sidebar is of the window's full height, and `.sidebarTrackingSeparator` keeps the items
  after it 8 points right of the sidebar's divider, at every width of the window and of the
  sidebar. It draws no line.
- The second separator sits on its divider only while the items before it fit the list's width.
  With three short items (81, 36 and 74 points) it was on the divider at every width measured.
  With items as wide as the shell's buttons are (164, 151 and 175 points) it is laid out as a
  plain separator after the last item: at x 724 with the divider at 500, at 544 with the divider
  at 440. It draws a line 28 points high there, over the detail.
- The repository and the worktree alone, about 316 points and their spacing, don't fit a list of
  260 points, its least width.
- With the sidebar hidden, the list starts at the window's edge, and the traffic lights and the
  toggle take its first 140 points: of a list of 260 points, 120 are left for items. The three
  short items didn't fit either: the separator was at 356, the divider at 260.

So the second separator holds only for items far narrower than a button that names a repository,
and not at all with the sidebar hidden. Where it doesn't hold, it is the stray line the toolbar
had before.

What Apple's pages say: the toolbar's leading edge has the control that shows or hides the
sidebar, the center the common controls, which go to the overflow menu as the window shrinks, and
the trailing edge what must stay
([Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars)). They don't
ask that an item is over the pane it acts on. From memory: Finder's toolbar has one section
beside its sidebar's; Mail's has one over its list of messages, with one or two buttons of a
symbol each.

## Decision

- **The toolbar has no second tracking separator.** After the toggle and
  `.sidebarTrackingSeparator`, its items are one section over the list and the detail: the
  repository, the worktree, a flexible space, the diff settings, the remote. The repository and
  the worktree act on the whole window, not on the list, so nothing ties them to its width.
- The priorities are as ADR 0213 has them: the worktree gives way first, then the repository;
  the remote stays. The diff settings, with the standard priority, left before the repository
  where it was tried.
- The order of the section's items is
  [ADR 0226](0226-the-repositorys-button-is-at-the-toolbars-trailing-edge.md)'s: the repository
  is at the trailing edge, before the diff settings.

## Considered options

- **The second separator, with items that fit:** the repository's title cut to about 100 points
  and the worktree as a symbol alone. It holds while the sidebar shows, and with it hidden the
  items run past the divider again; and a repository's name is cut where the window has room.
- **The second separator, the repository and the worktree over the detail,** nothing over the
  list. The separator would hold, since nothing is before it; the list's part of the toolbar
  would be empty, and the two buttons would be far from the window's leading edge.
- **The second separator kept, the stray line accepted.** It is what was refused before.

## Consequences

- To undo: not hard. One item of the toolbar, in `Toolbar.swift`; no model, action or text.
- ADR 0213's bullet on the toolbar says one section; its bullet on the widths stays.
- `docs/ux/macos-conventions.md`, "Toolbars", says it.
