# The toolbar is worded by the model of each main view

The toolbar stands over every main view: the current branch and the remote's button; the
sidebar of the areas stands beside it, and the models carry its rows as they carry the toolbar
([ADR 0213](0213-the-main-window-has-a-sidebar-that-navigates-and-three-panes.md)).
A shell only draws views and reports what the user does, so the words of the remote's button,
which name the remote and the commits it lacks or has, and what a click does, come from the
core. A shell can't work them out: the event carries no live state, and the button's title has
values in it ([ADR 0058](0058-the-apps-wording-lives-in-the-core-and-the-core-formats-it.md)).

- **The model of each main view carries the toolbar:** `ChangesModel`, `HistoryModel` and
  `StashModel` each have the `repository` open, by the name the list of repositories gives it
  ([ADR 0164](0164-the-toolbar-names-the-repository-and-opens-the-list-of-repositories.md)),
  the `worktree` open while the repository has a linked one
  ([ADR 0117](0117-the-worktree-list-is-worded-by-its-model-and-offers-what-git-does.md)), the
  current `branch` and the remote's button, `remote`, a `RemoteButton`. The toolbar shows no
  branch: the sidebar marks the current one's row
  ([ADR 0215](0215-the-sidebar-lists-the-branches-as-a-tree-and-selecting-one-shows-its-history.md)).
  A main view that shows
  no repository, the onboarding, the blank slate and a start that failed, has no toolbar to
  word. Under a dialog, a menu or a popover the toolbar is worded by the main view's entry of
  the event, which carries its model as it is now
  ([ADR 0169](0169-a-shown-event-carries-the-model-of-every-open-view.md)).
- **The button says what a click does:** `action`, a `RemoteAction` (`addRemote`, `publish`,
  `push`, `pull`, `fetch`), the way `RemoteAction.Route` takes by the status of the remote, as
  `App.remoteAction` works it out from the same status. A shell picks its symbol by it. The
  `title` and `subtitle` word it with the remote the status names ("Fetch origin", "Publish
  this branch to origin"); `ahead` and `behind` count the commits, and `badge` says both
  ("2↑ 1↓"), so the shell writes no number into a text.
- **While a call of the remote runs, the button says which:** `busy`, and a title worded from
  the operation in the event's `running` ("Pushing to origin"), with "Hang on…". `action`
  stays what a click does once it is over; `remote.primary` is not offered meanwhile.
- **The remote is named by the status:** `Status.remoteName`, the remote the branch's config
  names, else `origin`
  ([ADR 0148](0148-the-remote-of-a-branch-is-the-one-its-config-names.md)), which the executor
  of `Git.Status` reads. Without one the words say
  the verb alone ("Fetch").
- **The menu under the button has a model of its own,** `RemoteMenuModel`, with a `MenuItem`
  each for fetching and force pushing, a title and a description that name the remote. An item
  is there while the event offers its action.

## Considered options

- **A view of its own for the toolbar,** shown beside the main view. The machine shows one
  stack of views, and an event one of them: a second view on screen at once is not in the
  format.
- **The words in every view model,** dialogs and menus too, so a shell reads them whatever is
  on top. ADR 0058 refuses a type every view model begins with: the toolbar is drawn from the
  main view, and a dialog over it changes nothing of it.
- **Texts of the machine per mode,** `GD_TEXT_fetch` with the remote's name beside it. The
  title has the remote in it, and the counts are numbers in words: the shell would substitute.
- **`RemoteStatus` in the model, and the shell maps it to words and to a route.** That is the
  switch ADR 0058 refuses, and the shell would repeat `RemoteAction.Route`.
- **The time of the last fetch as the subtitle,** as GitHub Desktop says "Last fetched 3
  minutes ago". The core has no clock and keeps no time of a fetch; a relative time would also
  need the event to be built again as time passes.

## Consequences

- `ChangesModel`, `HistoryModel` and `StashModel` have `remote`, and `HistoryModel` has
  `branch`; `RemoteActionMenu` has `RemoteMenuModel`.
- `viewModel` reads the `running` it is handed, for the busy button.
- `Status` has `remoteName`, which the executor of `Git.Status` fills; until it does, the
  button says the verb alone.
- A journey checks, for each status of the remote, that the button's `action` is where
  `remote.primary` goes.
