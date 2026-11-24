# The main worktree is named as the list names its repository

A repository in the list whose path goes through a link, such as `/tmp/project`, which macOS
keeps in `/private/tmp`, or a folder under a linked folder of the home, opens as it should. Once
another of its worktrees is open, its row "Main Worktree" in the sidebar's worktrees names the
folder by its real path, and a double click on it, or Switch to Worktree in its menu, opens
that folder as a worktree of the repository, beside it: the window's title, the list's check
mark and the worktree the repository reopens with all name a worktree that is the repository
itself. Picked while the repository itself is open, the row is the one open, and nothing is
wrong.

What git does was tried with git 2.54.0, a repository `real/repo` with a worktree `real/wt2`,
and a link `link` to `real`: `git worktree list` run in `link/repo` or in `link/wt2` names both
by their real paths, and `git rev-parse --show-toplevel` in `link/wt2` names `real/wt2`. Nothing
git prints names the link.

GitHub Desktop and Tower were not looked up for this: the case is how GitDesk names a folder git
names otherwise, not a feature of theirs.

## Decision

- **The status read names the main worktree by the list's path of the repository** where both
  are the same folder, as it already names the worktree it is read in by the path it was asked
  for (`top` and `named` in `parseWorktrees`). The executor resolves the list's path to its
  real path and compares it with git's path of the main worktree.
- **For that, the request of `Git.Status` carries the list's path of the repository** beside
  the folder it reads in: `t.StatusRead { worktree: []const u8, repository: []const u8 }`, in
  place of `t.Repository`. Where the repository itself is open, both are the same.
- **A double click on the row then opens the repository itself,** as `Op.SwitchWorktree`
  already does for the path of the repository (`src/app/requests.zig`): nothing changes in the
  app core.

## Considered options

- **The app core takes the row marked "Main Worktree" for the repository itself.** A repository
  added in the list as one of its linked worktrees has a main worktree that is another folder,
  which would then open in its place.
- **The list holds git's name of each folder:** a repository added, made or cloned is listed by
  the real path git gives it. The list and the window's title would show `/private/tmp/project`
  where the user picked `/tmp/project`, and the repositories saved before keep their paths.
- **The core resolves the paths itself.** It reads nothing from its process
  (docs/architecture.md); resolving a path is IO, an executor's.

## Consequences

- To undo: hard. The request of `Git.Status` is recorded in the message log, so the machine's
  digest changes and a log recorded before replays no more; the fake git and every world of
  the simulator take the new request. Put to the user by itself.
- `src/types.zig`: `StatusRead`, with a doc comment that links here. `src/machine.zig`: the
  effect's request. `src/app/steps.zig`: every read of the status names the repository of the
  list beside the folder.
- `src/exec/repositories.zig` and `src/exec/status.zig`: `readStatus` resolves the list's path
  (`Io.Dir.realPathFileAbsolute`, as `src/exec/watcher.zig` does) and `parseWorktrees` takes the
  main worktree's name; its tests cover a main worktree reached through a link.
- `test/exec_test.zig`: a repository listed through a link, with a linked worktree open, lists
  its main worktree by the list's path. A journey: the row's double click opens the repository.
- `test/fake_git/`: `Git.Status` reads `worktree` where it reads `repository` now.
