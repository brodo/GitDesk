# The repository's button is at the toolbar's trailing edge

The toolbar has one section beside the sidebar's
([ADR 0219](0219-the-toolbar-has-one-section-beside-the-sidebars.md)): at its leading end the
buttons of the repository, the worktree and the branch, then a flexible space, the diff settings
and the remote's button. The branches are rows of the sidebar
([ADR 0215](0215-the-sidebar-lists-the-branches-as-a-tree-and-selecting-one-shows-its-history.md))
and the worktrees a group of it
([ADR 0225](0225-the-sidebar-lists-the-worktrees.md)), and each of the two ADRs takes its button
from the toolbar. The repository's button would be alone at the leading end.

What Apple's pages say: the center of a toolbar has the common controls, which give way as the
window narrows; the trailing edge has what must stay and the primary action; groups are few
([Toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars)).

## Decision

- **The toolbar has no group at its leading end.** After the toggle and
  `.sidebarTrackingSeparator` comes the flexible space, then one group at the trailing edge: the
  repository's button, the diff settings, the remote's button.
- **The remote's button is last,** as the primary action. The repository is first of the group.
- **The priorities stay:** as the window narrows the diff settings give way first, then the
  repository; the remote's button stays.
- Until the steps of ADR 0215 and ADR 0225 that take them away are built, the buttons of the
  worktree and of the branch are where they were, before the flexible space.

## Considered options

- **The repository's button alone at the leading end.** A group of one beside the sidebar, which
  names what the window's title and the sidebar's place already say.
- **No button of the repository,** the list reached by View › Show Repository List ⌘T alone. The
  window would show no control that opens another repository.

## Consequences

- To undo: not hard. The order of the items in `Toolbar.swift`; no model, action or text.
- ADR 0213's and ADR 0219's bullets on the toolbar's order say this one.
- `docs/ux/macos-conventions.md`, "Toolbars", and `docs/ux/ui-catalog.md` say it.
