# nightwatch is a copy in the repository, with a patch

The executors watch the working tree with nightwatch
([ADR 0136](0136-the-executors-watch-the-working-tree-and-a-task-waits-for-a-change.md)). Its
FSEvents backend frees what its callback reads when a watch ends, without waiting for a
callback that still runs on its dispatch queue: a watcher ended while a change is reported
crashes, and the executor ends one whenever another working tree opens.

- **`third_party/nightwatch/` holds nightwatch** as of its commit
  `421667358e907be504918f339f3d09a42fc1c90a`, with its license, and `build.zig.zon` names it by
  its path.
- **One patch**, in `src/backend/FSEvents.zig`: `stop_stream` runs an empty block on the queue
  and waits for it before it releases the queue and frees the context. The queue is serial, so
  every callback before the block has returned by then.
- **A change to the copy is a patch too**, and is listed here.

## Considered options

- **A fork on a host, named by its URL.** The patch would live in another repository, to be
  kept and fetched for one function.
- **Waiting for a release that has the fix.** The app crashes until then.
- **Keeping one watcher for the life of the process**, and never ending it. The tests end
  theirs, and a watch of a working tree that is closed would stay.
- **The kqueue backend**, which has no queue. It opens a descriptor per file
  ([ADR 0136](0136-the-executors-watch-the-working-tree-and-a-task-waits-for-a-change.md)).

## Consequences

- An update of nightwatch is a new copy, on which the patch is made again unless it has it.
- `stop_stream` must not be called from a callback: it would wait for itself. The executor
  ends a watcher from its own thread.
- The app's third-party notices, `THIRD_PARTY_NOTICES.md`, name nightwatch from the copy's
  `LICENSE`, and the macOS app carries them among its resources.
