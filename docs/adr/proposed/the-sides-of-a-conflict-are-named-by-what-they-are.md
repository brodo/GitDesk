# The sides of a conflict are named by what they are, never ours and theirs

A conflicted file of the status is a `t.Conflict` with `ours` and `theirs`, each a
`SideChange`, as the two letters of git's unmerged entry give them
([ADR 0167](../0167-the-status-says-what-each-side-did-to-a-conflicted-file.md)). The conflicts
dialog offers `conflict.useOurs` and `conflict.useTheirs`, worded by `ConflictedFile.useOurs`
and `useTheirs`; both lead to `Op.ResolveConflictedFile`, whose request carries a
`t.ConflictChoice`, `ours`, `theirs` or `undo`, and `Git.ResolveFile` runs
`git checkout --ours` or `--theirs` (`src/exec/conflicts.zig`). `texts.conflictsDialog`
names each side by a `SideName` of the operation: in a merge, ours is the current branch and
theirs "the merged branch"; in a rebase, ours is "the base" and theirs `s.branch`, the current
branch; a cherry-pick's theirs is "the picked commit", a revert's "the revert", a `git am`'s
"the patch", and the conflicts a command left "the incoming changes".

In a rebase git's ours is the branch rebased onto, and its theirs the commit of the user's
branch being applied: the names in the code say the opposite of what a user means by them.
And while a rebase waits HEAD is detached, so `s.branch` is `HEAD`: the dialog offers
"Use the modified file from HEAD" for the user's own commit.

What git keeps at each stop was tried by hand with git 2.54.0, a file changed on both sides:

- In every operation git's ours, stage 2, is what HEAD holds, and the conflict markers start
  with `<<<<<<< HEAD`; theirs, stage 3, is what is being brought in. The other marker names it:
  the merged branch (`>>>>>>> topic`), the commit applied by a rebase or a cherry-pick
  (`>>>>>>> 4e19fa2 (Change f on topic)`), the revert (`>>>>>>> parent of aa3eaad (…)`); a
  stash pop names the sides `Updated upstream` and `Stashed changes`.
- A merge keeps the merged commit in `MERGE_HEAD` and its own words in `MERGE_MSG`
  ("Merge branch 'topic'"); a squash merge keeps no name of the branch: `SQUASH_MSG` lists the
  commits.
- A rebase by the sequencer keeps the branch rebased in `rebase-merge/head-name`
  (`refs/heads/topic`), the base by its commit in `onto`, and the subject of the commit being
  applied as the first line of `message`; a rebase that applies patches keeps `head-name`,
  `onto` and `final-commit`.
- A cherry-pick keeps the commit in `CHERRY_PICK_HEAD`, a revert in `REVERT_HEAD`. A stash pop
  that stops keeps nothing: no file tells it from any other command that left conflicts.

## Decision

- **A side is named by where it stands, the same in every operation:** `t.ConflictSide`,
  `head`, what HEAD holds, git's ours, and `incoming`, what the operation brings in, git's
  theirs. The words "ours" and "theirs" go from the types, the actions, the models and the
  texts. git's sides are not turned round: `head` is stage 2 in a rebase too.
- **The actions are `conflict.useHead` and `conflict.useIncoming`;** `t.Conflict` has `head`
  and `incoming`, `ConflictedFile` has `useHead` and `useIncoming`, and `t.ConflictChoice` is
  `head`, `incoming` or `undo`. `Git.ResolveFile` takes the side so named and runs
  `git checkout --ours` for `head` and `--theirs` for `incoming`.
- **The dialog words each side by what it is in the operation that waits:**

  | Operation | `head` | `incoming` |
  | --- | --- | --- |
  | merge | the current branch, by name | "the merged branch" |
  | squash merge | the current branch, by name | "the merged branch" |
  | rebase | "the base" | the commit applied: “Change f on topic”, else "the commit applied" |
  | cherry-pick | the current branch, by name | the commit picked: “…”, else "the picked commit" |
  | revert | the current branch, by name | "the revert of “…”", else "the revert" |
  | `git am` | the current branch, by name | the patch: “…”, else "the patch" |
  | conflicts left | the current branch, by name | "the incoming changes" |

  A rebase's base is "the base", as
  [ADR 0181](../0181-a-rebase-that-applies-patches-skips-a-patch-not-applied-by-its-own-action.md)
  has it: `onto` is a commit, which no branch need name. The squash merge is the case of
  [the proposal that names it](a-squash-merge-that-waits-is-named-as-one.md).
- **The status says what the incoming commit is,** where git keeps it:
  `Status.patch` becomes `Status.incoming`, the subject of the commit or patch being applied:
  the first line of `rebase-merge/message` for a rebase by the sequencer, of
  `rebase-apply/final-commit` for a rebase that applies patches and a `git am`, and the subject
  of `CHERRY_PICK_HEAD` and `REVERT_HEAD`, read with one `git log -1 --format=%s`. Null where
  none can be read; the words then fall back as the table says.
- **No side is named `HEAD`.** While a rebase waits `s.branch` is `HEAD`, and neither of a
  rebase's sides is the current branch: the base is one, the commit applied the other.
- **The conflicts a command left name no command.** A stash pop that stops leaves nothing that
  tells it from another; its incoming side is "the incoming changes".

## Considered options

- **Turn git's sides round in a rebase,** so that ours is always the user's branch. A rebase's
  ours and theirs would mean the opposite of git's, of the markers in the file, and of every
  tool the user opens the file in.
- **Keep `ours` and `theirs` in the code and name them only in the words.** The words are right
  now for all but the rebase's theirs; the names of the actions, the fields and the request
  are what the C header, the logs and a shell's code read, and there "ours" means what git
  means, which is what this decision drops.
- **A pair of names for each operation,** `useBase` and `useCommit` for a rebase, and so on. An
  action for each pair, all leading to the same call, and a shell that draws a row for each.
- **`current` and `incoming`.** In a rebase the current branch is the one rebased, whose commit
  is the incoming side.
- **Name the merged branch by `MERGE_MSG`.** It holds git's words, which a merge of a commit or
  a merge message of another language words otherwise
  ([ADR 0165](../0165-a-failure-whose-cause-lasts-is-an-error-of-its-own.md) reads no cause from
  git's words).
- **Name the base by the branch the rebase was started with.** git keeps only its commit;
  GitDesk would have to remember it across a restart, and a rebase started in a terminal would
  have none.

## Consequences

- To undo: hard. The C header changes: the two actions, the fields of `ConflictedFile`,
  `t.ConflictChoice`, and `t.Status`, whose `patch` becomes `incoming`; a log recorded before
  names `conflict.useOurs` and replays no more. Put to the user by itself.
- [ADR 0177](../0177-a-patch-that-is-not-applied-is-skipped-by-its-own-action.md) and ADR 0181
  name `Status.incoming` where they name `Status.patch`.
- `src/types.zig`: `ConflictSide`, `Conflict.head` and `incoming`, `ConflictChoice`,
  `ConflictedFile.useHead` and `useIncoming`, and `Status.incoming` in place of `patch`.
- `src/machine.zig`: the two actions of `ConflictsDialog`. `src/app/requests.zig` maps them to
  the choice. `src/app/texts.zig`: `conflictsDialog`, `conflictOf` and `useSide` take the table
  above; the banner and the dialog of a patch not applied read `incoming`.
- `src/exec/status.zig` reads `incoming`, with one more command while a
  cherry-pick or a revert waits; the two letters of an unmerged entry fill `head` and
  `incoming`. `src/exec/conflicts.zig` maps the choice to `--ours` and `--theirs`, and to
  stages 2 and 3.
- The fake git (`test/fake_git/`) names its sides so, and keeps the subject of the commit it
  applies while it waits.
- The macOS shell: `Sheets.swift` sends `gd_send_conflict_useHead` and
  `gd_send_conflict_useIncoming` and draws `useHead` and `useIncoming`; `shells/macos/smoke.sh`
  clicks the buttons by their new identifiers.
- ADR 0167's considered option on a rebase's ours is settled here and links this decision;
  `docs/architecture.md` names the sides where it describes the dialog; the entry "Ours and
  theirs" leaves TODO.md, and the line of `ConflictsDialog` under what the dialogs' models
  leave out keeps the merged branch's name.

Unproven, and tried first: a test in `test/exec_test.zig` that stops a merge, a rebase by the
sequencer and one that applies patches, a cherry-pick, a revert and a stash pop on one file, and
holds that stage 2 is HEAD's in each, that `rebase-merge/message` and `final-commit` hold the
subject applied, and that `useHead` in a rebase leaves the base's file.

Open for the user:

- Whether the merged branch is named where one local branch's tip is `MERGE_HEAD`
  (`git for-each-ref --points-at MERGE_HEAD refs/heads/`), one more command while a merge
  waits. Recommended: yes, later, as a decision of its own; "the merged branch" until then.
- Whether a cherry-pick's and a revert's commit is worth the command that reads its subject.
  Recommended: yes, as above.
- Whether `head` and `incoming` are the names, against `current`, `onto` or another pair.
