# A name among many is found at compile time by a hash of its bytes

The library finds a view, an action, a payload type or a C name by its name while it compiles
a machine. Each search went through every name before it, so the work grew with the square of
the names
([ADR 0134](0134-the-library-checks-routes-in-one-pass-and-raises-the-branch-limit-its-own-work-needs.md)
lists where). Measured on `uim/test/many_actions_machine.zig`, 1100 actions in a view and 1100
cases in a route, each piece analysed alone: the action names 7 s, the tables with their checks
21 s, the header 54 s, of which 30 s were the C names compared in pairs (`Declared.add` in
`uim/src/header.zig`). On GitDesk's machine the header took 10 s, 4 s of them there.

## Decision

- **A table of names hashed on their bytes, `check.NameTable(V)`** (`uim/src/check.zig`): the
  bytes of a name hashed (FNV-1a) into buckets, each in the order its names were put. `get`
  gives the value of the first put of a name, which is what a search of the names in their
  order gives, so every result, and every error with its words and its place, is the same.
- **The lookups that were the cost use it:** the action names without doubles and the place of
  an action (`action_names`, `action_index` in `uim/src/compile.zig`); the view, route or
  operation a target names (`node_index`, views before routes before operations); an action
  defined twice in a list and the one payload type of an action, in the checks; and the C
  names a header declares.
- **A lookup that costs little stays a search:** the error routes, the names of views, routes
  and operations compared in pairs, the effects, and the condition a `when` names.

## Considered options

- **As it was.** The many-actions test compiled for a minute, and a header of GitDesk's
  machine cost twice what it costs with the table.
- **Indexes in place of names in the tables.** The names are strings until the enums are built
  from them; an index needs the same table first.
- **A sorted list and a binary search.** Sorting at compile time costs more than hashing, and
  the first put of a name is no longer the first found.
- **Every search of the library through the table.** The short lists cost nothing measurable,
  and a search reads plainer.

## Consequences

- To undo: the lookups go back to searches, and the table leaves `check.zig`. Not hard: no
  header, log, setting or world changes; `gitdesk.h` is the same byte for byte.
- `uim/src/check.zig`, `uim/src/compile.zig`, `uim/src/header.zig` as above; every test passes
  unchanged, the refused builds with their errors among them.
- The many-actions test compiles in 12 s where it took a minute; GitDesk's header generator
  in 8 s where it took 17.
- `uim/docs/architecture.md`, section 7.3, says where names are found by a hash. TODO.md lists
  what is left: the walk of the graph once per action (`follow`, `reaching`), the trial of the
  routes' ways, and the smaller searches.
