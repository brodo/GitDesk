# The library checks routes in one pass, and raises the branch limit its own work needs

Zig's compiler gives up on compile-time code after 1000 backward branches, unless the code
raises the limit with `@setEvalBranchQuota`. `Host.routesOf` refuses an effect listed twice; it
compared each effect with every one before it, so a list of about 45 effects passed the limit,
in the caller's function, and GitDesk's `Executors.create` raised it to the square of its 62.
A project should not meet the compiler's limit inside the library, nor have to know how far
to raise it.

- **`routesOf` marks the effects it has seen** in an array of flags indexed by the effect's
  number: one pass over the list, which refuses the second mention of an effect with
  `<Effect> is listed twice`.
- **A function of the library whose compile-time work grows with the machine raises the
  limit itself**, to what that work needs: `routesOf` and `compile.tagNames` by the length of
  the list they go through, and the reading of a log (`message_log.valueOf`), which unrolls a
  case per view, effect or action, as the runtime's `step` does. The tables, the checks, the
  header and the simulator already raise it where they are built. A project raises it for its
  own code only.
- **A large machine is a test of the library.** `uim/test/large_machine.zig` has 200 effects,
  64 operations, one of which lists every effect, 60 views and 124 actions. `test/large_test.zig`
  compiles it, routes every effect, runs a call through the runtime, writes, reads and replays
  its log, writes its header and lists its simulation's points, with the default limit in the
  test's own code.

Work that grows faster than the machine and stays, since it runs under the library's own limit
and costs compile time only: in `compile.zig`, the place of each action, error, list and field
of the context found by its name in a list of names (`indexOf`), and so lists without doubles
built by a search per item; the target of each action, route and error route found in the
names of every view, route and operation, which are listed again for each; in `check.zig`,
names compared in pairs (`parts`, `unique`, `effects`), the operations reached followed from
each action through the whole graph (`reaching`), and work lists grown by a copy per item.
`compile.actionConstants` goes through every view and its actions without raising the limit,
which a machine of about a thousand actions passes.

## Considered options

- **Raise the limit in `routesOf` to the square of the list, and keep the pairs.** The check
  needs one pass; the square costs compile time that grows with every effect, for nothing.
- **Leave the limit to the caller, and say in the doc comment how far to raise it.** Every
  project with many effects meets the compiler's error in the library's code, and works out a
  number from the library's inside, as GitDesk did.
- **Drop the check for an effect listed twice.** It narrows what the library refuses, and a
  doubled effect is a slip in the list a reader goes by to see what an implementation serves,
  such as one effect written where another was meant.
- **One large limit for every function of the library, as the tables use.** A limit sized to
  the work says what the work is, and a loop that goes wrong still stops early.
- **Turn every search by name in the tables into a lookup by index.** The names are strings
  until the enums are built from them, so it needs a map at compile time. The searches that
  cost most use one
  ([ADR 0214](0214-a-name-among-many-is-found-at-compile-time-by-a-hash-of-its-bytes.md)); the
  rest stay searches.

## Consequences

- `uim/src/host.zig`: `routesOf` checks in one pass and raises the limit; a refused build,
  `uim/test/refused/effect_routed_twice.zig`, keeps the error.
- `uim/src/compile.zig`: `tagNames` builds its list in one array and raises the limit.
- `uim/src/message_log.zig`: reading a value of the machine's types raises the limit.
- `uim/test/large_machine.zig` and `uim/test/large_test.zig`, one more test of `uim/build.zig`.
- GitDesk's `Executors.create` raises no limit.
