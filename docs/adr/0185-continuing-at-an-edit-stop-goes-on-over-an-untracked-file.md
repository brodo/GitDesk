# Continuing at an edit stop goes on over an untracked file

A rebase stopped at an `edit` step offers continuing once the working tree has no change
([ADR 0168](0168-patches-that-stop-are-named-as-such-and-a-rebase-stopped-to-edit-says-what-it-waits-for.md)):
the condition `canContinue` reads `repo.hasChanges`, and while it is set gives the reason
`changesAtEditStop`, "Commit or discard your changes to continue the rebase". ADR 0168 says why:
GitDesk leaves nothing in the index between its calls, so a change at that stop is one git would
refuse. That holds for a change of a file git tracks, not for an untracked file. `git rebase
--continue` at an `edit` stop
(`test/exec_test.zig`, "continuing at an edit stop goes on over an untracked file"):

- with only an untracked file, goes on, and leaves the file untracked;
- with a tracked file changed and not added, refuses, in words of a conflict, and waits;
- with a change added, a tracked file's or a new file's, goes on and amends the commit stopped
  at with it.

So GitDesk withholds continuing over an untracked file, which git would go on over and keep as
it is. The fake git already goes on over one, as git does.

- **Continuing is offered at an `edit` stop once no file git tracks is changed:** the condition
  reads a value of the live state of its own, `repo.hasTrackedChanges`, set where the status
  has a change whose kind is not `untracked`
  ([ADR 0186](0186-the-status-says-of-a-new-file-whether-git-tracks-it.md)), and gives
  `changesAtEditStop` for it. An untracked file stays untracked past the continue.
- **A change added stays one that withholds continuing,** as ADR 0168 has it: git would amend
  the commit with it, which is one of three things the user may mean.
- **The words name the files git tracks:** the reason says "Commit or discard your changes to
  tracked files to continue the rebase", and the banner "The rebase stopped so that you can
  change a commit. Commit or discard your changes to tracked files, then continue."

## Considered options

- **Keep withholding over every change.** It asks the user to commit or delete a file the
  continue would not touch, and that git goes on over.
- **Add the untracked files and continue.** git would amend the commit with them; whether they
  belong in it is the user's to say (ADR 0168).
- **Offer continuing over any change and word git's refusal.** ADR 0168 refused reading git's
  words, and a change added would be amended without being asked.
- **Keep the words as they are.** "Commit or discard your changes" with an untracked file in
  the list of changes reads as if that file were one of them.

## Consequences

- To undo: easy. A value of the live state and the condition's reads go back to
  `repo.hasChanges`, and the words to what they are; the C header and the settings don't
  change. The machine's digest changes, so a log recorded with one does not replay on the
  other. The kind of the status it reads is ADR 0186's, which is undone by itself.
- `src/types.zig`: `Repo` of the live state gains `hasTrackedChanges`; `src/app.zig` sets it
  from the status; `src/machine.zig`: `canContinue` reads it in place of `repo.hasChanges`.
- `src/app/texts.zig` words the reason and the banner anew; the journeys and
  `test/host_git_test.zig` check the words, and a journey continues at an `edit` stop with an
  untracked file.
- The fake git's check of the reason (`test/fake_git/world.zig`) reads changes of tracked files.
- ADR 0168's line on when continuing is offered, and its reason, are brought in line.
- The first sub-item of TODO.md's "A rebase stopped at an `edit` step" goes.
