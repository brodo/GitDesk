# The menu bar acts on what is selected

## What a person sees now

Right-click a changed file, a file of a commit, a commit, a worktree's row or the diff's gutter,
and the menu that opens offers items no menu of the menu bar has:

- a changed file's Discard Changes…, Ignore File and Ignore All .x Files;
- a file's Copy File Path, Copy Relative File Path, Reveal in Finder, Open in Editor and Open with
  Default Program;
- a commit's Amend…, Reset…, Checkout Commit, Reorder, Revert Changes in Commit, Cherry-pick
  Commit…, Create Branch from Commit…, Create Tag…, Delete Tag and Copy SHA and Copy Tag;
- a worktree's Switch to Worktree, Remove… and Show in Finder;
- the gutter's Discard Lines and Discard Hunk…;
- a branch's Checkout in New Worktree….

A person who works from the keyboard or looks for a command in the menu bar finds none of them.
Apple's guidelines ask that every item of a context menu is in the menu bar too
([the conventions](../../ux/macos-conventions.md#context-menus)).

## What GitHub Desktop and Tower do

GitHub Desktop's menu bar has none of these items: they are in its context menus alone. Tower's
help describes them as items of its context menus and does not say where its menu bar has them.
Neither answers the question, and GitDesk would do otherwise than GitHub Desktop.

## What is recommended

The menu bar gets these items, and each acts on what is selected in the window in front:

- **A selected file.** File gets Copy File Path, Copy Relative File Path, Reveal in Finder, Open
  in Editor and Open with Default Program, as Finder and Xcode have such items in File. Branch
  gets Discard Changes… and the two ignore items, beside Discard All Changes….
- **A selected commit.** A new menu, Commit, after Branch, holds the commit's items in the three
  groups its context menu has. An item for one commit is dimmed while several are selected.
- **A worktree and the diff's gutter** have no selection today, and stay in their context menus
  until each is decided by itself: a worktree's row would become selectable, and the gutter's
  items would act on the lines the selection of the diff's text covers.

Why: it is what the platform asks, it makes every command reachable from the keyboard, and the
Keyboard Shortcuts view then lists them.

## What it costs to undo

The machine's views and conditions change, and with them the journeys and what the simulation
explores; the new menu's title becomes a text of the machine. Taking it back means removing the
actions from the main views again. It changes no format on disk and nothing a shell passes.

## In the code

The core offers these actions only while their menu is open: their conditions read the menu's
params (`hasPath` reads `param(.path)`, a commit's conditions read projections of `param(.sha)`).
An item of the menu bar would be dimmed always. As
[ADR 0215](../index.md#0215) did for a branch, each action is offered on the main view too, for
"what the menu names, else what is selected": window variables for the selection, conditions that
read them, and operations and dialogs that take the selected one where no menu names it.

## Considered options

- **The shell passes the selected sha or path with the action.** It changes what a shell passes,
  and puts a rule of what can be acted on in the shell.
- **The library's projections read the selection.** It changes `uim/` to make GitDesk's machine
  easier, which the library is not changed for.
- **The items stay in the context menus alone,** as GitHub Desktop has them. It leaves the
  commands out of reach of the keyboard, against the platform's guidelines.
