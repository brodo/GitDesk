# The core is pure; IO goes through injected executors, one request per operation

The runtime and the app core do no IO. Each operation becomes exactly one effect request, which an
injected executor runs and resolves. That makes the whole core testable by resolving requests by
hand, with no git and no UI.

The idea comes from [Crux](https://github.com/redbadger/crux), but GitDesk splits the IO
differently. Crux runs all IO in the shells. In GitDesk, the git, file and network executors are
written in Zig, so the git logic exists only once. Only platform effects such as the clipboard,
opening URLs and file pickers run in the shells.

## Considered options

- **The core does its own IO.** This is simpler, but the core then can't be tested without real
  repositories.
- **All IO in the shells, as in Crux.** The git logic would then be written three times.
- **Several requests per operation, chained in the core.** This gives finer-grained steps, but
  more machine states and more test steps.

## Consequences

- Multi-step git work happens inside one executor call. That call returns one result, which
  includes a fresh status snapshot.
- The executors need their own tests against real repositories.
