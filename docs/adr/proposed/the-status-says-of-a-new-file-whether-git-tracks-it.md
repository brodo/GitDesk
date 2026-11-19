# The status says of a new file whether git tracks it

A change of the status is a path and a `ChangeKind`: `new`, `modified` or `deleted`
(`src/types.zig`). The executor reads git's status, and gives a file git doesn't track (`?`)
and a file new in the index (`A`) the same kind, `new` (`src/exec/status.zig`). The same enum is
the kind of a file of a commit and of the stash, and of a row of the changes view, which a
shell draws.

Git goes on over an untracked file where it stops at, or takes, a file in the index: a rebase
continued at an `edit` stop leaves an untracked file alone and amends the commit with a new
file that was added
([ADR 0185](../0185-continuing-at-an-edit-stop-goes-on-over-an-untracked-file.md),
`test/exec_test.zig`). The app core can't tell the two apart, so ADR 0185 can't be built on
the status as it is.

- **A change of the status has a kind of its own,** `StatusKind`: `untracked`, `added`,
  `modified` or `deleted`, which is what git says of a path against the last commit and the
  index. `untracked` is a file git doesn't track; `added` is one the index has and the last
  commit has not.
- **`ChangeKind` stays the kind a person sees:** `new`, `modified` or `deleted`, of a row of
  the changes view and of a file of a commit or the stash. The app core makes a row's kind
  from the status's: `untracked` and `added` are both `new`. A file of a commit is never
  untracked, and its type can't say so.
- **What depends on git tracking a file reads the status's kind:** continuing at an `edit`
  stop, by ADR 0185. The filter of the changed files and the words of a row read the kind a
  person sees, as now.
- **The executor and the fake git report it:** git's `?` is `untracked`, a new file of the
  index `added`; the fake git says `added` of a file its index holds, as a file whose lines
  were picked and whose patch failed.

## Considered options

- **A flag `untracked` on a change,** beside its kind. A file that is modified and untracked
  could be said, and is nothing git has.
- **`ChangeKind` gains `untracked`.** A file of a commit and of the stash would have a kind
  that can't be theirs, and every shell a case to draw as it draws `new`.
- **One flag of the status,** that a tracked file has a change. The rule of one condition,
  worked out twice, in the executor and in the fake git, and nothing else could ask of a file.
- **Take a new file for untracked.** Continuing would be offered over a file added to the
  index, and git would amend the commit with it, which ADR 0185 refuses.

## Consequences

- To undo: `StatusKind` goes and the status's changes have `ChangeKind` again; the executor,
  the fake git and what reads the status's kind follow. Hard to undo: the status is recorded
  in a log, so a log recorded with one doesn't replay on the other, and every world of the
  simulator reports the kind. The C header does not change: a shell sees a row's kind.
- `src/types.zig`: `StatusKind`, and `Change.kind` is one; `src/exec/status.zig` reports it;
  `src/app/` makes the kind of a row from it where it builds the changes view, and the code
  that asks whether a file is new, as picking lines of a new file does
  (`src/app/lines.zig`), asks for either.
- `test/fake_git/` reports `untracked` and `added`; the test that compares it with git holds
  both, and a test against git holds what the executor reports for a file untracked, added,
  and added with intent only (`git add -N`).
- ADR 0185's consequences name the status, the executor and the fake git, and its "To undo"
  says that a log changes; `docs/architecture.md` describes the status's kinds.

Unproven, and tried first by a test against git: what git's status says of a file added with
intent only, which GitDesk leaves in the index where a patch of picked lines failed.
