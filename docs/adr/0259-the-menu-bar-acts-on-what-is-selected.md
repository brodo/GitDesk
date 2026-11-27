# The menu bar acts on what is selected

Someone selects a changed file, a file of a commit or a commit, and opens the menu bar. File has
Copy File Path, Copy Relative File Path, Reveal in Finder, Open in Editor and Open with Default
Program for the selected file; Branch has Discard Changes… and the two ignore items for it,
beside Discard All Changes…; and a menu Commit, after Branch, has the commit's items, Amend… to
Copy Tag, in the three groups its context menu has. An item is dimmed while nothing it acts on is
selected, and an item for one commit while several are selected. The context menus hold the same
items as before.

Apple's guidelines ask that every item of a context menu is in the menu bar too, and that the
app's own menus list every command the app has
([the conventions](../ux/macos-conventions.md#context-menus)). GitHub Desktop's menu bar has none
of these items: they are in its context menus alone. Tower's help describes them as items of its
context menus and does not say where its menu bar has them.

## Decision

Accepted by the user on 2026-11-27, with its cost. The menu bar gets the items of the menus of a
changed file, a file of a commit and a commit, and each acts on what is selected in the window in
front.

The core offers each of these actions on the main view too, for what the menu names, else what
is selected, as [ADR 0215](index.md#0215) did for a branch: window variables hold the selection,
conditions read them, and the operations and dialogs take the selected one where no menu names
it. Until then the conditions read the menu's params alone (`hasPath` reads `param(.path)`, a
commit's conditions read projections of `param(.sha)`), so an item of the menu bar could never
act.

A worktree's row and the diff's gutter have no selection. Their items, and a branch's Checkout
in New Worktree…, stay in their context menus until each is decided by itself: a worktree's row
would become selectable, and the gutter's items would act on the lines the selection of the
diff's text covers.

## Considered options

- **The shell passes the selected sha or path with the action.** It changes what a shell passes,
  and puts a rule of what can be acted on in the shell.
- **The library's projections read the selection.** It changes `uim/` to make GitDesk's machine
  easier, which the library is not changed for.
- **The items stay in the context menus alone,** as GitHub Desktop has them. It leaves the
  commands out of reach of the keyboard and of the menu bar, against the platform's guidelines.

## Consequences

- **To undo:** take the actions off the main views again, with their window variables and
  conditions, and the items out of the menu bar; the journeys and what the simulation explores
  change back with them. No format on disk and nothing a shell passes changes either way.
- The machine's main views offer more actions, and the menu Commit's title is a text of the
  machine.
- The Keyboard Shortcuts view lists these commands, where they have keys.
- The guideline is not met for a worktree's and the gutter's items.
