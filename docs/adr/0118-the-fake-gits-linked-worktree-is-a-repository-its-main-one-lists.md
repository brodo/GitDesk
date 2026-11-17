# The fake git's linked worktree is a repository its main one lists

The fake git of the simulation (`test/gitdesk_world.zig`) kept the linked worktrees of a
repository as paths: adding one appended its path, removing one took it out, and nothing could
be opened there. Now the app core opens a worktree in place of its repository's folder
([ADR 0115](0115-a-worktree-is-the-working-tree-a-repository-has-open.md)) and the status lists
the worktrees ([ADR 0117](0117-the-worktree-list-is-worded-by-its-model-and-offers-what-git-does.md)),
so the fake must read the status of a worktree and run every effect there.

- **A linked worktree is a repository of the world** whose `main` is the repository it belongs
  to, which lists its path. It has a working tree, an index, a HEAD and what waits, of its own,
  as git keeps them, and every effect runs on it as on any repository of the call's subject.
- **It starts with copies of the main one's branches and commits, and keeps them apart from
  then on.** A commit made in one worktree is not in the other's history, and a branch made in
  one is not in the other's list. The stash is not shared.
- **Adding and removing go as in git where a session can tell.** A worktree is added from any
  worktree of the repository, with a branch the main one has and no worktree has checked out; a
  folder that holds a repository or a worktree is refused. Neither the worktree the call is in
  nor the main one is removed.
- **The ordinary state has two linked worktrees** at the newest commit without a branch, which
  the seed may remove, and the saved state may name one of them or one whose folder is gone as
  open in the first repository. A change from outside adds a worktree or removes the newest, but
  not the one the app has open.

## Considered options

- **One history, one list of branches and one stash for all the worktrees of a repository,**
  with only the working tree, the index and HEAD apart. Every effect would split what it changes
  between the two, a second model of git's refs as
  [ADR 0106](0106-the-fake-git-keeps-one-history-and-other-branches-leave-it-by-the-seed.md)
  refuses one for branches.
- **The status of a worktree read from its main one,** with its branch alone changed. A session
  that opens a worktree would see the main one's changes and conflicts.
- **A change from outside that removes the worktree the app has open.** git refuses to remove the
  one it runs in, and a terminal in another worktree can; the app would then show a working tree
  whose folder is gone, which the invariants of the world refuse, and which a start or a switch
  of repositories handles by opening the repository's own folder.

## Consequences

- `Repo.main` names the main worktree of a linked one; `World.addWorktree`,
  `World.dropWorktree` and `World.worktreesOf` keep and list them.
- The fake and git differ: a commit, a branch and the stash of one worktree are not seen in the
  others, and a switch to a branch checked out in another worktree is not refused.
- `test/fake_git_test.zig` adds a worktree with a branch on both, reads the worktrees the status
  lists, and removes it.
