# The fake git's linked worktree is a repository its main one lists

The app core opens a worktree in place of its repository's folder
([ADR 0115](0115-a-worktree-is-the-working-tree-a-repository-has-open.md)) and the status lists
the worktrees ([ADR 0117](0117-the-worktree-list-is-worded-by-its-model-and-offers-what-git-does.md)),
so the fake git of the simulation (`test/fake_git/`) reads the status of a worktree and
runs every effect there.

- **A linked worktree is a repository of the world** whose `main` is the repository it belongs
  to, which lists its path. It has a working tree, an index, a HEAD and what waits, of its own,
  as git keeps them, and every effect runs on it as on any repository of the call's subject.
- **It shares the main one's commits, branches, tags, stashes and remotes**, as git keeps them
  in one folder ([ADR 0159](0159-the-fake-git-is-held-against-git-and-fails-as-git-does.md)):
  a commit made in one is on its branch in each, and a stash made in one is popped in another.
  A branch another worktree has checked out is not switched to and not deleted, and one renamed
  is renamed in the worktree that has it.
- **Adding and removing go as in git where a session can tell.** A worktree is added from any
  worktree of the repository, with a branch the repository has or only a remote has, which is
  made, and that no worktree has checked out; a folder that holds a repository or a worktree is
  refused. Neither the worktree the call is in nor the main one is removed.
- **The ordinary state has two linked worktrees** at the newest commit without a branch, which
  the seed may remove, and the saved state may name one of them or one whose folder is gone as
  open in the first repository. A change from outside adds a worktree or removes the newest, but
  not the one the app has open, nor one a switch in flight opens.

## Considered options

- **A copy of the main one's branches and commits for each worktree, kept apart.** A commit, a
  branch and a stash of one worktree would not be seen in the others, and a switch to a branch
  another has checked out would not be refused.
- **The status of a worktree read from its main one,** with its branch alone changed. A session
  that opens a worktree would see the main one's changes and conflicts.
- **A change from outside that removes the worktree the app has open.** git refuses to remove the
  one it runs in, and a terminal in another worktree can; the app would then show a working tree
  whose folder is gone, which the invariants of the world refuse, and which a start or a switch
  of repositories handles by opening the repository's own folder.

## Consequences

- `Repo.main` names the main worktree of a linked one, and `Repo.git` what they share;
  `World.addWorktree`, `World.dropWorktree` and `World.worktreesOf` keep and list them.
- `test/fake_git_test.zig` adds a worktree with a branch on both, reads the worktrees the status
  lists, commits and stashes in it and reads both from the main one, and removes it.
