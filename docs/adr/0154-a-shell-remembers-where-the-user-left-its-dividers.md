# A shell remembers where the user left its dividers

The panes of a main view are split by dividers the user drags. How wide a pane is drawn is the
shell's: the core says what a view holds, not where on the screen it is.

- **A shell keeps the dividers of each split view**, where its platform keeps what belongs to
  an app's windows. The macOS shell keeps them in the user defaults, under a name per split
  view, when a drag of a divider ends. The main window's three panes, the sidebar, the list and
  the detail, and whether the user hid the sidebar, are kept the same way
  ([ADR 0213](0213-the-main-window-has-a-sidebar-that-navigates-and-three-panes.md)).
- **A split view starts where the user left it**, and at its fixed widths until they drag. The
  minimum width of a pane holds over what was kept.
- **While a UI script drives the app, nothing is kept or read.** A session starts at the same
  widths every time.
- **Each repository's window keeps its place and size** in the user defaults under its
  repository's path; the dividers and the hidden sidebar stay one per user
  ([ADR 0217](0217-each-repository-opens-in-a-window-of-its-own.md)).

## Considered options

- **The core's saved state holds the widths.** They would move with the state from one shell to
  another, whose panes and points differ, and the core would hold numbers it has no rule for.
- **`NSSplitView`'s autosave name.** It keeps the frames whenever they change, the changes a
  resized window and a hidden pane make included, and the split view already places its
  dividers itself after its first layout.
- **Keeping the widths on every resize.** A window made narrow would shrink what is kept; a
  drag is the one thing that says what the user wants.

## Consequences

- The dividers are per user, not per repository or window.
- A pane hidden while a drag ends keeps nothing: the dividers kept are of all panes.
