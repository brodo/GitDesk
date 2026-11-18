# A commit is marked as not pushed only where there is a remote

The history drew an arrow beside every commit whose `CommitInfo.pushed` is false. `pushed` says
that a branch of a remote holds the commit, which `git name-rev` reads; without a remote no
branch of one holds anything, so every commit of a repository without a remote had the arrow,
though there is nowhere to push it. `pushed` is read by more than the arrow: amending a pushed
commit asks to force push (the condition `commitPushed`), which a commit no remote holds needs not.

- **`pushed` stays what git says:** a branch of a remote holds the commit. Without a remote, or
  before the first fetch of one, none is pushed, and amending one asks nothing.
- **The mark is the app core's:** `CommitInfo.unpushed`, which the app core sets in what the
  history lists, as it sets `selected` and `byline`: the commit is not pushed, and the
  repository has a remote (`Status.remote`). A result leaves it false.
- **A branch without an upstream in a repository with a remote** marks the commits no branch of
  the remote holds: they go with its publish.
- A shell draws the arrow by `unpushed`, and reads `pushed` for nothing.

## Considered options

- **`pushed` true without a remote.** The arrow would go, but amending the last commit would ask
  to force push to a remote there isn't, and `pushed` would no longer say what git says.
- **`pushed` as an enum of three cases** (pushed, not pushed, nowhere to push). Every reader of
  `pushed`, the executors, the fake git, the machine's condition and a shell, would change for
  what one view draws.
- **The shell hides the arrow when the toolbar says there is no remote.** That is a rule, and a
  shell holds none.

## Consequences

- `src/types.zig` has `CommitInfo.unpushed`; `src/app/view_models.zig` sets it in `listed`, for
  the history and the tabs of a comparison.
- `shells/macos/Sources/GitDesk/HistoryScreen.swift` shows the arrow of a row by `unpushed`.
- The executors and the fake git are unchanged: without a remote, no commit is pushed.
- `test/journey_history.zig` checks the mark with a remote and without one.
