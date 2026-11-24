# Decisions taken from a reference app

What GitDesk does because GitHub Desktop does it, or Tower where GitHub Desktop has no such
feature. A choice that is hard to undo is an ADR in [adr/](adr/).

| What GitDesk does | As | Seen in |
| --- | --- | --- |
| A repository picked from the list with Option held opens in a new window; picked without, in the window | Tower | Help, *Opening Repositories*: "To open a repository in a new window, simply hold down the ⌥ key while opening it" |
| A window whose repository can't be found says "Can't find …", "It was last seen at …", with Check Again and Remove | GitHub Desktop | `app/src/ui/missing-repository.tsx` of `desktop/desktop` (it adds Locate… and Clone Again, which GitDesk lacks: `docs/gaps.md`) |
| New Repository is ⌘N; New Window, which GitHub Desktop lacks and Tower gives ⌘N, is ⌥⌘N, since the two can't share a key | GitHub Desktop, Tower | Tower's help, *Keyboard Shortcuts*: "Open new window ⌘ + N"; `new-repository`, `CmdOrCtrl+N`, in `app/src/main-process/menu/build-default-menu.ts` of `desktop/desktop` |
| What a clone, a new repository or an addition made opens in the window it was made in, the window of no repository among them, as a repository picked from the list does | GitHub Desktop | `clone` and `addRepositories` of `app/src/ui/dispatcher/dispatcher.ts` in `desktop/desktop` call `selectRepository` with what they made ([ADR 0239](adr/0239-a-window-takes-the-params-a-call-found.md)) |
| New Repository in the dialog that adds a local repository closes that dialog and opens the one that creates one in its place | GitHub Desktop | `onCreateRepositoryClicked` of `app/src/ui/add-repository/add-existing-repository.tsx` in `desktop/desktop` calls `onDismissed` before it shows the popup that creates one (it passes the path on, which GitDesk lacks: `TODO.md`) |
| A clone, a new repository or an addition of a repository GitDesk knows opens it as it is, with the worktree it keeps open: its window comes forward, or the window it was made in opens it; nothing is recorded again | GitHub Desktop | `_addRepositories` in `app/src/lib/stores/app-store.ts` of `desktop/desktop` returns the repository that matches an existing one, which is then selected |
| Any commit of the history is dragged, a merge too and one a reorder can't write again: a drop on a branch picks it, and only a drop in the list itself asks that each can be written again | GitHub Desktop | `isDraggable` of each `CommitListItem` in `app/src/ui/history/commit-list.tsx` of `desktop/desktop` reads only whether an operation of several commits runs, and `canReorder` and `canSquash` decide the drops in the list |
