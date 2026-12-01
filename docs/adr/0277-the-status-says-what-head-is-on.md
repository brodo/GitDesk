# The status says what HEAD is on

## What a person sees

Someone opens a repository whose HEAD is on no branch (a commit or a tag was checked out), or one
that was just made and has no commit.

**What happens now.** The app treats both as a branch. On a commit that is checked out, the
toolbar says "Branch: HEAD", the commit button says "Commit to HEAD", the remote's button offers
"Publish branch", and the Branch menu offers Rename, Delete, Merge and Rebase; each of them ends
in an error dialog with git's words. In a repository with no commit, New Branch fails the same
way.

**What GitHub Desktop and Tower do.** GitHub Desktop knows three states of the tip: a branch with
a commit, a branch with none ("unborn"), and no branch ("detached"). On a detached HEAD its button
says "Commit" with no branch, Publish is disabled with "Cannot publish detached HEAD", and Rename,
Delete, Merge, Squash and Rebase are disabled; on an unborn branch it offers Fetch and disables
Push and New Branch (`push-pull-button.tsx`, `menu-update.ts`, `commit-message.tsx`). GitHub
Desktop answers it, so Tower was not looked up.

**What is recommended.** The status says which of the three it is, and the app follows GitHub
Desktop: the actions that can't work are dimmed with their reason, and no text names "HEAD" as a
branch.

**What it costs to undo.** The status crosses to every shell and is what every world of the
simulation and every recorded session holds: a field more there is a change to the header, to
the fake git and to each journey that writes a status by hand.

## Decision

- **`Status.tip` is an enum:** `branch` (a branch with a commit), `unborn` (a branch with none),
  `detached` (no branch). The executor of `Git.Status` sets it from what `git status` says of
  HEAD.
- **`Status.branch` is empty while the tip is detached.** The constant `detached_head` goes; a
  request that needs HEAD's commit names it in the executor.
- **The conditions read the tip:** publishing, pushing, pulling, creating, renaming and deleting
  a branch, merging, squashing and rebasing each need the tip they can work on, with a reason of
  their own where GitHub Desktop has one.
- **The texts read the tip:** "Commit" with no branch on a detached HEAD, and the toolbar names
  the commit's short sha there.

## Consequences

- To undo: the field leaves the status, the header and the fake git, and the sentinel comes back.
- The macOS shell draws what the models say and needs no change beyond the header it builds
  against.
- A session recorded before the change holds statuses without the field: it reads as `branch`,
  the default, which is wrong only for a recording of a detached HEAD or an unborn branch.
- Until this is built, the conditions tell the three apart by a helper that reads the sentinel
  and the count of commits, so the actions are already dimmed; the texts and the type wait.

## Considered options

- **The helper alone, with the sentinel kept.** Refused as the end state: each new reader of the
  branch has to know that "HEAD" is no branch, which is how the faults above came about.
- **`branch: ?[]const u8`, null for detached, and unborn by the count of commits.** Refused: two
  of three states are then still inferred, and an optional string crosses the C ABI as two
  fields where an enum is one.
- **Three fields of the window's state, made from the status.** Refused: the state is made from
  the status, and the worlds of the simulation check the status.
