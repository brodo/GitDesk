# No commit is offered while files are conflicted

git commits no index that holds a conflicted file: `git commit` fails with "Committing is not
possible because you have unmerged files". A merge, a rebase, a cherry-pick, a revert and a
stash pop that stop at a conflict leave such files, which the status lists, and the changes
view shows the banner of the conflicts, "Resolve 1 conflicted file to continue the merge" or
"1 conflicted file left", with the conflicts dialog to resolve them.

- **`commit.submit` is offered only while no file is conflicted.** The condition `canCommit`
  reads `repo.conflictedFiles` beside what it read: there is something to commit, and no file
  is conflicted. Amending and an empty commit are not offered either. Once the last file is
  resolved, the commit is offered again, and it commits the merge.
- **The commit button keeps its title.** `ChangesModel.commitButton` says what a click commits,
  "Commit 2 files to main"; while a file is conflicted the shell draws it disabled, as it draws
  any action the event doesn't offer, and the banner above says what is left to do. The model
  holds no second account of why.
- **A commit that the model refuses fails before git is asked.** A call that starts once a file
  is conflicted fails at its first step with `Git.Failed`, "a file is conflicted: resolve it
  before committing": it was made from the confirmation of a commit that hides changes, which
  is not checked while it is open
  ([ADR 0093](0093-a-confirmation-closes-when-the-form-under-it-is-no-longer-valid.md)), or it
  waited for its turn behind a pull that stopped at a conflict. A call that learns of one
  between its commands, from a status read beside it, asks for no further command and fails
  with the same error once the status is read. The check is made when a step is asked for, not
  when the request is made, since the calls before it change the repository
  ([ADR 0079](0079-prepare-only-reads-and-a-call-changes-the-model-in-its-first-step.md)).

## Considered options

- **Offer the commit and let git fail it.** The user would be offered a button that always
  fails, with git's words in an error dialog, while the banner already says what to do.
- **Add the conflicted files to the commit,** as `git add` does, which marks them resolved. The
  commit would hold the markers of the conflict.
- **A title of the button that says why,** "Resolve conflicts to commit". The banner says it,
  and the title would no longer say what a click commits once the conflicts are resolved.
- **Refuse in `prepare` alone.** A call that waits for its turn is prepared before the command
  before it leaves the conflict.

## Consequences

- `canCommit` in `src/machine.zig` reads `repo.conflictedFiles`; `src/app/steps.zig` refuses
  `Op.Commit` and `Op.AmendCommit` while the model holds a conflicted file of the call's
  repository, at the first step and before each command after it.
- `test/journey_changes.zig` checks the offer and the banner, a conflict that arrives under the
  confirmation, and one that arrives between the commands of a commit.
- The simulation sends a commit over a conflicted file only where the conflict comes from
  outside after the step was asked for: git refuses it, as it would refuse a command typed in a
  terminal at that moment.
