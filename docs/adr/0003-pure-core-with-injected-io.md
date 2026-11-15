# The core is pure; IO goes through injected executors, one effect at a time

The runtime and the app core do no IO. An operation is steps the app core orders, and each step
is one effect request, which an injected executor runs and resolves
([ADR 0060](0060-an-operation-is-steps-the-app-core-orders-and-an-executor-runs-one-effect.md)).
That makes the whole core testable by resolving requests by hand, with no git and no UI.

The idea comes from [Crux](https://github.com/redbadger/crux), but GitDesk splits the IO
differently. Crux runs its IO in the shells unless a middleware takes an effect. In GitDesk,
the git, file and network executors are written in Zig, so the git logic exists only once. Only
platform effects such as the clipboard, opening URLs and file pickers run in the shells.

## Considered options

- **The core does its own IO.** This is simpler, but the core then can't be tested without real
  repositories.
- **All IO in the shells, as in Crux.** The git logic would then be written three times.
- **One request per operation, the steps in the executor.** Fewer test steps, but the order of
  the steps is then logic outside the core, which ADR 0060 refuses.

## Consequences

- Multi-step git work is several effects of one call, in the order the app core says.
- The executors need their own tests against real repositories.
