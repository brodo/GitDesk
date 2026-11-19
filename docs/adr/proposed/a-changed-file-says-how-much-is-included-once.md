# A changed file says how much of it is included once

A row of the list of changes, `FileChange` (`src/types.zig`), has `inclusion`, `all`, `some` or
`none`, the file's checkbox, and `included`, a bool that is true where `inclusion` is not `none`
([ADR 0112](../0112-the-next-commit-includes-lines-of-a-file.md)). `changes` in
`src/app/view_models.zig` sets the one from `App.inclusionOf` and the other from
`!App.isExcluded`, which `inclusionOf` reads: the two can't differ. TODO.md ("Picked lines") says
`included` is there for a shell that reads no `inclusion`; the macOS shell reads `inclusion` alone
(`FileCell.show` in `ChangesScreen.swift` sets the checkbox from it), and nothing in `shells/` reads
`included`. Only tests do:
`test/journey_changes.zig`, `test/journey_remote.zig` and `test/host_git_test.zig`.

- **`FileChange.included` goes.** `inclusion` says how much of the file the next commit includes,
  and whether it includes any of it.
- **A shell reads `inclusion`,** as the macOS shell does: `all` checked, `some` mixed, `none` not.

## Considered options

- **Keep it** for a shell that wants a bool. A shell reads a field of three cases as easily, and
  two fields that say one thing are a rule for the core to keep and a test to hold them together.
- **Keep `included` and drop `inclusion`.** A bool can't say that a file is included in part.

## Consequences

- To undo: hard. `gd_FileChange` loses `included` in the C header; undone, it comes back there
  and in the core. No shell reads it.
- `src/types.zig` and `src/app/view_models.zig` lose the field; ADR 0112's sentence that
  `inclusion` is "beside `included`" is brought in line.
- The tests that read `included` read `inclusion != .none`, or the case they mean.
- TODO.md's line on `FileChange.included` under "Picked lines" goes.
