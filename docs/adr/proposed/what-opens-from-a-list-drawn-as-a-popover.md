# What opens from a list drawn as a popover

[ADR 0209](../0209-the-macos-shell-draws-the-lists-of-the-toolbar-as-popovers.md) draws the
lists of repositories and of worktrees as popovers, so that a row's menu opens with its row in
sight. It doesn't say what else opens from them, and one thing it decides is against a guideline
it doesn't name:

- "Don't show another view over a popover", and nothing displays on top of one "except for an
  alert"; "if you need to show a new popover, close the open one first"; a popover "generally
  closes when people … select an item in the popover"
  ([Popovers](https://developer.apple.com/design/human-interface-guidelines/popovers)). The
  page on context menus says nothing of popovers.
- The machine closes every foldout, popover and menu before a dialog opens, opens a menu over a
  foldout, and replaces a foldout by a second one (`uim/docs/ui-machine-format.md`, section 3).
  So a sheet never opens over one of the lists, and a row's menu and `AddRepositoryMenu` are
  what is left over a popover.
- A list comes back after an action of a row's menu that ends with `.back` (Copy, Show in
  Finder, Remove Alias, a worktree removed with its prompt off), and not after one that led to a
  dialog (Edit Alias…, Remove…, a worktree removed with its prompt on, New Worktree…).
- The worktrees' list has an item "New Worktree…" (`worktree.new.open`) that ADR 0209's popover
  of rows has no place for.
- `RepositoryContextMenu` has `worktreeList.open` with no condition: it is offered for a row
  that is not the repository open, where it lists the worktrees of the one that is, and with no
  repository open.
- `repository.openInNewWindow`, which ADR 0209's menu of a row names, is of
  [ADR 0217](../0217-each-repository-opens-in-a-window-of-its-own.md) and not in the machine.

## Decision

- **A menu opens over a popover; no other view does.** A row's menu and a pull-down are menus of
  a control in the popover, which close with their choice, as a pop-up button's in a popover of
  the system's does. `docs/ux/macos-conventions.md` says the rule and this reading of it.
- **Each list has its adding at the bottom of the popover:** the repositories' "Add" a pull-down
  that draws `AddRepositoryMenu`, the worktrees' "New Worktree…" a button.
- **A click on a row leaves the popover until its view leaves the event,** its rows withheld
  while the switch runs, as the machine has it. The shell closes nothing by itself.
- **A list that a dialog closed stays closed.** That a worktree removed with its prompt off
  leaves the list open, and one removed with it on doesn't, is as the machine has it.
- **The popovers are transient:** another app or window that comes forward closes them, which
  sends `dismiss`, as the popover of the diff settings does.
- **`worktreeList.open` of a repository's row is offered for the row of the repository open
  only.** Its condition reads the row's params and the repository open.
- **Open in New Window joins the row's menu with ADR 0217.**

## Considered options

- **The row's actions as buttons in the popover,** or a "⋯" button per row. Every row would
  carry controls for what a right click reaches in every other list of the app.
- **The popover closes before a row's menu opens.** What ADR 0209 was written against.
- **Three buttons to add a repository.** No menu over the popover, and three buttons where the
  machine has one menu.
- **The list opens again after a dialog.** A change of the machine for each dialog a row leads
  to.
- **`worktreeList.open` left out of the menu by the shell.** Logic in the shell.

## Consequences

- To undo: not hard. One condition in the machine, which changes its digest; the rest is the
  shell's.
- ADR 0209's bullets on the menus, the rows and what the core keeps say this; the conventions'
  section on sheets, popovers and alerts first.
- A journey: the row of another repository doesn't offer the list of worktrees.
