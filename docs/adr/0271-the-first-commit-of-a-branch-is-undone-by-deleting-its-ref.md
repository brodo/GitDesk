# The first commit of a branch is undone by deleting its ref

## What a person sees

Someone makes the first commit of a new repository, or of a branch made with no history, and
sees a mistake in it straight away: a file that should not be there, a summary with a typo.

**What happens now.** Under the commit form, GitDesk shows "Committed: …" with an Undo button for
the most recent commit no remote has. For the first commit of a branch it shows neither: that
commit has no commit before it for Undo to go back to, and the person is left to amend it or to
fix it in a terminal.

**What GitHub Desktop does.** It offers Undo for the first commit as for any other local commit
(`undoCommit` of `app/src/lib/stores/git-store.ts` in `desktop/desktop`). For a commit without a
parent it runs `undoFirstCommit`: it puts back the files of the commit that the working tree
lacks (`git checkout HEAD -- <the deleted files>`), deletes `HEAD`'s ref
(`git update-ref -d HEAD -m "Reverting first commit"`), which leaves the branch without a commit,
and then empties the index (`git rm --cached -r -f .`), so every file is one git doesn't track.
The summary and the description go back into the commit form, as after any undo. Tower's help
says how its Undo (⌘Z) takes back a commit, and says nothing of a first one.

**What is recommended.** Undo is offered for the first commit too, and does what Desktop does:
the history is empty, the branch keeps its name, every file of the commit, and each change made
beside it, is in the list of changes again, a file the commit had and the working tree lost among
them, and the message is back in the form, ready to commit again. Undo stays hidden where it is
hidden for any commit (a tag on it, a remote that holds it, an amend or a rebase that waits), and
also while a merge, a cherry-pick or a revert waits or a conflicted file is left: deleting the
branch then would leave git in the middle of that operation on a branch without a commit.

**Where GitDesk's two undos differ.** For a commit with a parent GitDesk resets softly, keeping
the index (`git reset --soft HEAD~1`), where Desktop resets to the parent with the index set back
(`--mixed`). For the first commit GitDesk does as Desktop does and empties the index. The next commit is the
same either way, since GitDesk's commit sets the index anew from what is included; one file
behaves differently: a file `.gitignore` leaves out that the commit held, added
by force, is ignored again once the index is empty, as in Desktop, and no longer listed.

**What it costs to undo:** the new command of git goes from the machine, from its executor, and
from every world of the simulator and the fake git, which implement it; the button hides again for
a first commit.

## Decision

- **A new effect, `Git.UndoFirstCommit`, with the commit it undoes (`t.Commit`),** beside
  `Git.ResetSoft`. Its executor (`changes.undoFirstCommit`) refuses, in GitDesk's words and
  before git writes anything, while something waits or a file is conflicted, on a detached HEAD,
  and where HEAD is not the commit named or has a parent. Then it runs Desktop's three commands:
  the files of the commit that are not on disk are checked out from HEAD (found with
  `git diff-index --name-only --diff-filter=D HEAD`, the plumbing command, which writes no index,
  and looked for on disk, so a file the index lost and the disk still has keeps what the disk
  holds); `git update-ref -d <the branch's ref> <the commit>`; and
  `git rm -r --cached --force --quiet --ignore-unmatch -- .`.
- **The branch's ref is named, not `HEAD`.** `git update-ref -d HEAD` on a detached HEAD deletes
  the file `HEAD` itself, after which git sees no repository at all. The ref is read with
  `git symbolic-ref --quiet HEAD`, and deleted only where it still names the commit undone, which
  git checks: a commit made in a terminal meanwhile keeps the branch.
- **`Op.UndoCommit` chooses by whether HEAD has a parent.** Its request names the commit in
  `first` where the status counts one commit (`totalCommits == 1`, the commits HEAD reaches: one
  exactly where HEAD has none), and its step is `Git.UndoFirstCommit` then, else
  `Git.ResetSoft`. The message goes back into the form as before.
- **`Window.canUndoCommit` offers it** where the status holds a commit, with the conditions of
  any undo, and for the first commit while no operation waits and no conflict is left.
- **The fake git implements it** as git does, held to git by `test/fake_git_test.zig` and drawn
  by `test/fake_git_random_test.zig`: another git's lock of the index fails the restore, which
  then changes nothing, and the emptying of the index, which leaves the ref deleted and the index
  holding the commit's files, each then added.

## Considered options

- **Desktop's `git update-ref -d HEAD`.** On a detached HEAD it deletes `HEAD`, and the repository
  is gone for git; GitDesk offers no Undo there, but an executor reads what to do from its request
  alone and runs whatever state the repository is in.
- **Keeping the index, as GitDesk's other undo does.** Every file would be added rather than
  untracked, and a file `.gitignore` leaves out would stay listed. Desktop empties it, and the
  next commit is the same.
- **Two effects, one that deletes the ref and one that empties the index.** Every world would
  implement two, and an operation would stop between them in a state git's own command never
  leaves but for a lock.
- **Offering it while a merge, a cherry-pick or a revert waits, as Desktop does.** git is then in
  the middle of the operation on a branch without a commit, with `MERGE_HEAD` or
  `CHERRY_PICK_HEAD` naming a commit to bring in.
- **A field of the commit that says it has no parent.** The status already counts the commits
  HEAD reaches; a new field would be read by every executor of the history for this one use.
- **No Undo for the first commit, as now.** Desktop offers it, and amending is no undo: it keeps
  the commit.

## Consequences

- To undo: `Git.UndoFirstCommit` goes from the machine, the executors, the fake git and every
  world of the simulator; `UndoCommitRequest.first` goes, `Op.UndoCommit` resets softly alone,
  and `canUndoCommit` asks for two commits again.
- The trial against git ([test/undo_first_commit_test.zig](../../test/undo_first_commit_test.zig))
  holds what this relies on: deleting the ref of a branch of one commit leaves HEAD on the branch,
  without a commit, the index as it was, and GitDesk's status names the branch, no commits and
  the files added; the index emptied makes them untracked, a file `.gitignore` leaves out ignored,
  and an empty commit's empty index needs `--ignore-unmatch`; a tag or another branch at the
  commit keeps it; a branch a remote holds keeps its upstream and the remote its branch; in a
  linked worktree the ref of its own branch goes and the main worktree's stays; `update-ref -d
  HEAD` on a detached HEAD deletes `HEAD`; and `update-ref -d` with the old commit refuses once
  the branch moved.
- A branch without a commit that has an upstream, as after an undo of a commit a remote holds,
  which Undo doesn't offer, is one GitDesk reads as it reads any branch without a commit.
