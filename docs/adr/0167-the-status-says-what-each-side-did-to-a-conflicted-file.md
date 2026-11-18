# The status says what each side did to a conflicted file

A status names the conflicted files by their paths, and the conflicts dialog offers each side
of every file in the same words, "Use the modified file from main". A file one side deleted has
no version on that side: taking it removes the file, and the dialog still calls it the modified
file. Git's status says for each unmerged file what each side did, and the executor drops it.

- **A conflicted file of the status has what each side did:** `Status.conflicts` holds, for
  each, the path and `ours` and `theirs`, each `modified`, `added` or `deleted`, as the two
  letters of an unmerged entry of `git status --porcelain=v2` say. Where one side added the
  file and git marks the other unmerged, as after a rename on both sides, that other side has
  no version of it: it is `deleted`, and taking it removes the file.
- **The dialog words a side by what it did:** a row of `ConflictsModel` carries the label of
  each choice. A side that changed or added the file is "Use the modified file from …" or
  "Use the added file from …"; a side that deleted it is "Delete the file, as … did". The
  words that name a side are the operation's: the branch, the merged branch, the base, the
  picked commit, the revert, the patch, the incoming changes.
- **A row says what the conflict is:** "Modified on main, deleted on feature", so that the
  two choices are read against it.
- **Both sides deleted it** is a conflict git lists where a rename is involved. Either choice
  removes the file, and the row offers one, "Delete the file".
- **Taking a side that deleted the file removes it,** as the executor of `Git.ResolveFile`
  does.

## Considered options

- **Ask git for the sides when the dialog opens,** an effect of its own. The status already
  reads the entry, and a banner and a count go by the same files.
- **The stages of the index in the status,** which of 1, 2 and 3 are there. The dialog needs
  what a side did, and a shell or a test would work it out again.
- **Leave the words and say it in a notice of the dialog.** The button would still say
  "modified" on a file that goes.
- **Hide the choice of a side that deleted the file.** Deleting it is how such a conflict is
  often resolved.
- **Which side is "ours" in a rebase.** Git calls the branch rebased onto ours; whether
  GitDesk turns the words round is another decision, and this one words whichever side git
  names.

## Consequences

- `t.Status.conflicts` is a list of a struct, and what reads the paths reads `path`:
  the banner, the changes, continuing, the invariants of the simulation.
- `ConflictedFile` gains what the conflict is and the two labels; `src/app/texts.zig` words
  them, for each operation and each of what a side did.
- The fake git holds what each side did to a file it conflicts, and its random test compares
  it with git's.
- A test against git makes each kind: modified by both, added by both, deleted by us, deleted
  by them, both deleted after a rename.
- The macOS shell draws a row's two labels, where it draws the dialog's.
- The entry "Ours and theirs" of TODO.md keeps what is open: which side a rebase calls ours.
