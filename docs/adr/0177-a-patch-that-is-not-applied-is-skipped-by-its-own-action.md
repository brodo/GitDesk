# A patch that is not applied is skipped by its own action

GitDesk starts no `git am`, but finds one stopped in a repository worked on in a terminal
([ADR 0168](0168-patches-that-stop-are-named-as-such-and-a-rebase-stopped-to-edit-says-what-it-waits-for.md)).
A `git am` without `--3way` stops at a patch that doesn't apply and changes nothing: no file is
conflicted, the index holds what HEAD has, and the status names `am` with no conflict. With
`--3way`, a patch whose conflicts were all resolved to the branch's side leaves the same. The
banner says "All conflicts are resolved: continue applying patches", the dialog offers
"Continue Applying Patches", and `Git.Continue` finds nothing to commit and runs
`git am --skip` ([ADR 0092](0092-continuing-with-nothing-to-commit-skips-the-commit.md)): the
patch is dropped, and nothing told the user that continuing meant that.

- **The status says that the patch is not applied:** `Status.patchNotApplied`, set while a
  `git am` waits, no file is conflicted, and the index holds what HEAD has
  (`git diff-index --cached --quiet HEAD`), the question ADR 0092 asks. It is found by what is
  there, not by git's words
  ([ADR 0165](0165-a-failure-whose-cause-lasts-is-an-error-of-its-own.md)).
- **It covers both ways there,** a patch that didn't apply and one whose conflicts were all
  resolved to the branch's side. Nothing tells them apart reliably. At a single patch's
  stop `rebase-apply/patch-merge-index` and `threeway` differ, but git leaves
  `patch-merge-index` from an earlier patch of the series and sets `threeway` for a patch that
  could not fall back to a merge; `git am --continue` refuses both alike. Git's resolve-undo
  can't tell them either: it outlives a continue, so the conflicts of an earlier patch are
  still listed at the next one
  ([ADR 0173](0173-the-conflicts-dialog-lists-the-files-resolved-and-undoing-is-theirs.md)).
  In both, none of the patch's changes is in the index, and that is what the words say.
- **The status names the patch:** `Status.patch`, the subject of the patch a `git am` stopped
  at, the first line of `rebase-apply/final-commit`; null where it can't be read. It is the
  subject git would commit with: `git am` strips a prefix in brackets, so it can differ from
  the subject of the commit the patch was made from.
- **The banner says what is the case and what to do:** "The patch “Change a on topic” is not
  applied: skip it, or abort applying patches", and without a subject "The current patch is
  not applied: skip it, or abort applying patches".
- **The conflicts dialog says it too:** its title "Patch not applied", and its summary "None of
  the changes of “Change a on topic” are in main: they don't apply to its files, or each
  conflict was resolved to main's side." It has no rows, and its buttons are skipping and
  giving up.
- **Skipping is an action of its own:** `operation.skip`, in `ConflictsDialog`, offered while
  `patchNotApplied` holds, the condition of that name. It leads to `Op.SkipPatch`, whose effect
  `Git.Skip` runs `git am --skip`: the patch is left out, and the next one is applied, or the
  `git am` is over. Its button is "Skip Patch", `ConflictsModel.skipButton`, null otherwise.
  The executor asks first whether the patch is still not applied, and fails if it is applied
  now, as `Git.Continue` asks before it runs.
- **A skip keeps what is not in the index.** `git am --skip` sets the index and the files it
  holds back to the last commit: an untracked file and an edit that was not added stay, an
  added change is dropped and an added new file is deleted. The executor's question, whether
  the index holds what the last commit has, is asked right before the skip, so a skip runs
  only where the index has nothing to lose.
- **Continuing is not offered while the patch is not applied:** `canContinue` doesn't hold
  then, and `ConflictsModel.continueButton` is null. `Git.Continue` skips no
  `git am`: where it finds the patch not applied, it fails and runs nothing.
- **Giving up is offered as it is,** `git am --abort`, with its confirmation.
- **A patch skipped next stops as any.** The next patch may conflict, or not apply either; the
  status read after the skip says which, and the dialog shows it, as after continuing. The skip
  has then done what it was asked
  ([ADR 0187](0187-a-skip-or-a-continue-that-stops-at-the-next-step-has-succeeded.md)).

## Considered options

- **Keep skipping on continue.** A patch is dropped by a button that says "Continue", and the
  history says nothing of it.
- **Retry with `--3way` by itself,** `git am --retry --3way`. It changes what the user asked
  git to do; it fails the same way where the patch names blobs the repository lacks, and
  where it applies, it makes conflicts the user didn't ask for.
- **Show the patch in GitDesk,** for the user to apply by hand there. A view of a diff that is
  no change of the working tree, and an editor of a patch; the files are the user's to edit
  in an editor, and a patch applied by hand is added and continued in a terminal.
- **Tell the two causes apart,** by what GitDesk itself resolved. A conflict resolved in a
  terminal, or before a restart, would be called a patch that didn't apply.
- **One button that changes its words,** "Continue" or "Skip Patch". One action whose meaning
  goes by the state: a journey, a log and a test of the core would see one action for two
  things.
- **Ask before skipping.** The mailbox the user ran `git am` with still holds the patch, and
  the button says what it does.

## Consequences

- `t.Status` gains `patchNotApplied` and `patch`, the live state's `repo` gains
  `patchNotApplied`, and `ConflictsModel` gains `skipButton`; the header has them.
- `src/exec/status.zig` sets both while a `git am` waits, with one more command and one read
  of a file then. `src/exec/conflicts.zig` gains the executor of `Git.Skip`, and
  `continueWaiting` fails for a `git am` with nothing to commit.
- `src/machine.zig` gains `operation.skip`, `Op.SkipPatch` with the effects and errors of
  `Op.ContinueOperation`, `Git.Skip` and `patchNotApplied`, and `canContinue` reads it.
  `src/app/texts.zig` words the banner, the title, the summary and the button.
- `test/exec_test.zig` holds git to it: a `git am` without `--3way` that stops is not applied,
  continuing fails and changes nothing, and skipping applies the next patch; with `--3way`, a
  conflict resolved to ours is not applied either. `test/host_git_test.zig` checks the words.
- The fake git has a `git am` stopped at a patch that is not applied among the states a session
  starts in, and skips it as git does.
- The macOS shell draws the button of the skip where it draws the dialog's buttons.
- ADR 0092 and [ADR 0071](0071-the-status-names-why-files-are-conflicted.md) say that a
  `git am` is not skipped by continuing, and link here; `docs/architecture.md` says so where it
  lists what continuing runs.
- A rebase that applies patches, `rebase-apply` without `applying`, stops at a patch it didn't
  apply as a `git am` does, and is not skipped by continuing either: its commit is skipped by the
  same action
  ([ADR 0181](0181-a-rebase-that-applies-patches-skips-a-patch-not-applied-by-its-own-action.md)).
- `test/patch_not_applied_test.zig` holds git to what this relies on, as git 2.54 does it:
  what each way of stopping leaves in `rebase-apply`, the index and the resolve-undo, what
  `final-commit` holds, and what continuing, skipping and giving up do to changes made after
  the stop.
