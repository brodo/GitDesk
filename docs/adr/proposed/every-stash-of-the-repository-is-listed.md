# Every stash of the repository is listed

## What a person sees

**What happens now.** Stashed Changes shows one stash: the one Stash All Changes made on the
branch checked out, or GitHub Desktop made there. A stash made with `git stash` in a terminal,
or by another app, is nowhere in the app. In a repository that holds two such stashes and none
of GitDesk's, View › Stashed Changes is dimmed and the sidebar has no row Stashed Changes; a
stash GitDesk made on another branch shows only once that branch is checked out. A person who
did not know the app was asked to get rid of a stash, and to bring a stash back and commit it,
and could do neither: nothing on the screen said there was a stash.

**What GitHub Desktop and Tower do.** GitHub Desktop shows the same one stash as GitDesk: it
lists git's stashes with `git log -g refs/stash` and keeps those whose message ends with its
marker `!!GitHub_Desktop<branch>` (`getStashes` and `getLastDesktopStashEntryForBranch` in
`app/src/lib/git/stash.ts` of `desktop/desktop`); the others it counts for its statistics
alone (`stashEntryCount`, read only by `updateStashEntryCountMetric` in
`app/src/lib/stores/app-store.ts`). Tower lists every stash: its help, *Stashes & Snapshots*
(Mac), opens the Stashes view from the sidebar's item Stashes (⌘3), shows the item selected
with "the date, message, and changes", applies one by the toolbar's Apply Stash, the stash's
menu or the Apply button of its details, with "Delete Stash After Applying Changes", and
restores a stash "independent of the current branch".

**What is recommended.** Stashed Changes lists every stash of the repository, as Tower does,
newest first, as `git stash list` has them. A row says what the stash holds in its message, the
branch it was made on and when. The stash of the branch checked out, the one Stash All Changes
made, is marked "This branch" and is selected when the area opens. Selecting a row shows that
stash beside the list, as selecting a commit shows the commit: its message, branch and date,
Restore and Discard, and under them its files and the diff of the file selected. Restore brings
the stash selected into the changes of the branch checked out, whichever branch it was made on,
and drops it; Discard asks first and drops it. Stash All Changes, "Overwrite Stash?" and the
stash a switch leaves behind stay as they are: GitDesk still makes one stash per branch, marked
as GitHub Desktop marks it, and overwrites only that one. The two tasks that failed are done
from the sidebar's row: select the stash, Restore or Discard.

A row's message is git's after its `On <branch>: ` or `WIP on <branch>: `: "Draft the menu for
the summer party" for `git stash push -m "Draft the menu for the summer party"`, "1234567 Add
the menu" for a plain `git stash`; a stash marked by GitDesk or GitHub Desktop reads "Stashed
Changes". Its branch is the one git's message names, the marker's for a marked stash, and
"Detached HEAD" for git's `(no branch)`. Its date is when it was made, as the history writes a
commit's.

**What changes for a person who has only GitDesk's stashes.** On a branch that has a stash
and no other branch with one, the list has one row, marked "This branch" and selected: the
stash is shown as before, with the list one row long beside it. A stash GitDesk left on another
branch, by a switch that left the changes there, is listed too, and can be restored here; on
its own branch it is the one marked. Stash All Changes, the switch and the rewrites that stash
ask and overwrite as they do now.

**The sidebar and the View menu.** The row Stashed Changes is there while the repository holds
a stash, any stash, with their number beside it as Changes has the number of the changed
files. View › Stashed Changes (⌘4) is enabled while it is. While HEAD is detached, or the
branch has no commit, the stashes are listed and none is marked; Restore applies there too, as
`git stash pop` does, and Stash All Changes stays withheld.

**What it costs to undo.** Nothing new is written into git: the marker and the one stash per
branch stay. What changes is what every world of the simulator implements: the status carries
the list of stashes, and a restore, a discard and the files of a stash name the stash they act
on. The view of the area and the C header change with it, and the macOS shell draws a list of
stashes and a detail of one. Undone, GitDesk shows the branch's stash alone again; a person
loses only the stashes it no longer shows, which stay in git.

## Decision

- **Stashed Changes lists git's whole stack of stashes,** newest first, each by its place, its
  commit, its message, the branch it was made on and its date, read by the command that reads
  the branch's stash now, `git log -g refs/stash`, with the commit's date `%ct` beside `%gD`,
  `%H` and `%gs`. git's stash is of the repository: every worktree lists the same stashes.
- **The current branch's stash is marked,** the newest entry with the marker of its name, as
  ADR 0247 finds it; none is marked off a branch.
- **The area is there while the repository holds a stash.** The sidebar's row has their number
  as its badge; View › Stashed Changes is enabled while the row is there. Opened, the area
  selects the marked stash, else the newest; the selection follows its stash by its commit as
  others come and go, and the newest is selected when it goes.
- **The selected stash is shown beside the list,** as a commit of the history is: its message,
  branch and date over Restore and Discard, its files and the diff of the file selected; Restore
  File restores a file of it, the stash kept.
- **Restore pops the stash selected,** found by its commit and popped by its place, onto the
  branch checked out, with the conflicts and the notices ADR 0248 gives a restore now. **Discard
  drops it,** after "Discard Stash?", which names the stash by its message where it is not the
  branch's, and by the branch where it is (as now).
- **GitDesk makes stashes as ADR 0247 says:** one per branch, with GitHub Desktop's marker,
  "Overwrite Stash?" before a new one replaces it, the rename that takes it along. A stash
  without the marker is listed, restored and discarded, and never overwritten, counted as the
  branch's or moved.

This supersedes ADR 0247's "an entry without the marker … is not counted, shown, restored or
dropped", and its "a branch has one stash … which Stashed Changes shows"; the rest of 0247
stands.

## The machine and the types

- `Status` gets `stashes: []const StashEntry` (`src/types/status.zig`): `sha`, `place`,
  `message` (git's after its branch, or none for a marked one), `branch` (null for a detached
  HEAD), `date`, `ofBranch: bool`. `Status.stash` and `stashFiles` give way to it and to the
  files of the stash selected; `repo.hasStash` becomes "the repository holds a stash", and the
  condition `stashOnBranch` reads `ofBranch` of an entry. `docs/limits.md`'s count of the
  status's commands gains nothing: the list is read where `# stash` counts one, as now.
- `StashView` gets a list (`stash.entry.select`, payload the entry's commit), as
  `HistoryView`'s commits; its `.requires` holds while the repository has a stash. `StashModel`
  gets `rows: []const StashRow` (message, branch, date in words, `ofBranch`, selected) with a
  `rowsKey`, and the selected stash's details. `Sidebar` gets a badge for `.stash`
  (`src/app/view_models.zig`, `texts.areaBadge`).
- The effects take the stash they act on: `Git.StashPop`, `Git.StashDrop` and
  `Git.StashRestoreFile` a request with its commit (`t.Commit`, `t.StashFile`), which the
  executor finds on the stack by `stash_entries.bySha` and pops or drops by place; where it is
  gone, they fail and run nothing. A new effect `Git.StashEntryFiles` reads the files of a
  stash by its commit, with `stash_files_args` of `src/exec/status.zig`, as `Git.Diff` reads
  the diff of one of them. `Op.RestoreStash`, `Op.DiscardStash`, `Op.RestoreStashFile` and
  `Prompt.DiscardStash` pass the stash selected.
- `src/exec/stash_entries.zig`: `parseEntries` keeps every entry, its message and its branch
  read from git's `On <branch>: ` / `WIP on <branch>: ` or from the marker, and `ofBranch`
  keeps to marked entries; `list_args` reads `%ct`.
- The fake git (`test/fake_git/`): a `Stash` gets its message and its date beside its branch;
  the status lists every stash; a pop, a drop and the restore of a file take a stash by its
  commit, and refuse one that is gone; `outside.zig` makes stashes with and without a message,
  on a branch and on a detached HEAD, and drops one below the newest, as now. The world checks
  that `StashView` lists every stash of the fake in its order, marks the branch's alone, and
  shows the files of the one selected.
- The macOS shell: the list column of the area lists the stashes, and the detail is the stash's
  details over its files and diff, as the history's commit details are
  (`docs/ux/macos-conventions.md`, "Sidebars and split views", which names the list of the area
  "the stash's files" now). The smoke test's part of the stash gets a stash made in a terminal.

## Considered options

- **The present way, with the other stashes counted and named:** a line in Stashed Changes or
  in the empty changes, "2 more stashes, made outside GitDesk", and the area shown while any
  exists. The person sees that there is a stash and still can't restore or discard it: both
  tasks fail one step later.
- **The present way, kept as a limit** in `docs/limits.md`: GitHub Desktop's way to the letter,
  and the stashes a person made in a terminal, or before GitDesk, stay out of reach of the app.
- **Every stash listed, the branch's shown first:** out of git's order, so the list and
  `git stash list` disagree, and the order changes with each switch of branches. Marking it, in
  git's order, keeps both.
- **Only the stashes made on the current branch listed:** a stash made on a detached HEAD, or
  on a branch since deleted, would be reachable from no branch; Tower restores a stash
  "independent of the current branch".
- **Apply and Pop as two buttons,** as Tower's Apply with "Delete Stash After Applying
  Changes": GitDesk's Restore, GitHub Desktop's, pops; one button keeps the area as it is, and
  Restore File already brings a file back with the stash kept.
- **A stash without the marker taken as the branch's** when its message names the branch:
  Stash All Changes would ask to overwrite, and drop, a stash a person made by hand (ADR 0247,
  "Find the stash by `%gs` alone").

## Consequences

- To undo: the list leaves the area, and the effects take the branch's stash again. No format
  on disk changes, and the settings a shell passes stay; what every world implements changes
  twice, the effects' requests and the status, and the C header's `StashModel`, `Status` and
  `Sidebar` with them, which the macOS shell draws.
- ADR 0247 gets "Superseded by" this ADR's number for the two points above, and its row of
  `docs/decisions.md` and those of the stash view say every stash is listed, with Tower's help
  as the source; `docs/architecture-state.md` names `Status.stashes`.
- README.md says Stashed Changes lists every stash of the repository.
