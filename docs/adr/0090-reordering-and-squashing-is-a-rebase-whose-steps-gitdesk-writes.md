# Reordering and squashing commits is a rebase whose steps GitDesk writes

`Git.Reorder` moves commits of the current branch to another place in its history, and
`Git.Squash` squashes commits into another. Both write commits again, and either can stop at a
conflict. Their executors (`src/exec/rewrite.zig`) run `git rebase --interactive` and write its
list of steps themselves.

- **The steps are a rebase's.** The executor reads the history from the parent of the oldest
  commit the request names to HEAD (`git merge-base --octopus`, `git rev-list --reverse
  --parents`), writes the list of steps the change needs, `pick` for each commit in its new
  order and `squash` for each commit squashed after the one it goes into, and runs
  `git rebase --interactive --no-autostash` from that parent, or with `--root` from the first
  commit of the repository. A reorder whose commits go just after the oldest commit named starts
  after that commit, so it and those before it keep their shas.
- **git asks the sequence editor for the steps, and the editor writes them from the
  environment.** The command runs with `GIT_SEQUENCE_EDITOR` set to a shell function,
  `f() { printf '%s' "$GITDESK_REBASE_STEPS" > "$1"; }; f`, and with the steps in
  `GITDESK_REBASE_STEPS`. git runs an editor with its own shell and appends the file of the
  steps, so the function writes them over it. No file of GitDesk's is written for it, and
  nothing outside the command's environment says what it does.
- **The message of a squash is git's.** `GIT_EDITOR=true` keeps the message git makes for the
  squash: that of the commit squashed into, then those of the others in the order of the history,
  with git's comments stripped.
- **A conflict leaves a rebase waiting**, as `Git.Rebase` does. The status names it `rebase`,
  and `Git.Continue` and `Git.Abort` continue or give it up; aborted, the branch is as it was.
- **What git would do differently is refused.** Changes of the working tree make git refuse, as
  a rebase does: `--no-autostash` keeps a `rebase.autoStash` of the user's from taking them
  along. A merge among the commits to write again fails the effect before git runs, since the
  rebase would leave it out. A commit that is not in the history of the current branch fails it
  too. The app core sends no request with a merge it has loaded among them, nor one with
  commits moved next to or squashed into themselves
  ([ADR 0108](0108-the-core-sends-no-reorder-or-squash-git-refuses.md)).

## Considered options

- **Plumbing: `git merge-tree --write-tree` and `git commit-tree`, then `git update-ref`.** It
  touches no working tree until the end and needs no editor. But a conflict has nowhere to
  wait: there is no operation for the status to name, for the user to resolve in the working
  tree and for `Git.Continue` to carry on, and the steps after it would be GitDesk's to resume.
  It needs git 2.38 or later as well.
- **A reset to the base and `git cherry-pick` of the commits in their new order.** A conflict
  waits as a cherry-pick, but aborting it leaves the branch at the base, with the commits after
  the conflict lost from it.
- **A script file as the sequence editor**, written to the folder of the app's state or into
  `.git`. It is a file that must be written, kept and cleaned up, a path that must be quoted for
  the shell, and on Windows a script for git's shell beside one for the platform's.
- **`git rebase --interactive --autosquash` with `fixup!` and `squash!` commits made first.**
  It reorders only by the messages, which can be the same for two commits.
- **`--rebase-merges`** to keep merges among the commits. Its steps name labels and merges, and
  where a moved commit goes among them is no longer one place in a list.

## Consequences

- Reordering and squashing need git's shell for the editor, which git has wherever it runs
  editors.
- The commits that come after the oldest one written again get new shas, and a pushed one makes
  the branch diverge from its remote, as any rebase does.
- A request names its commits by their shas; a reorder keeps their order in the history, not
  the order of the request.
