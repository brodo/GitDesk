# The executors watch the working tree, and a task waits for a change

A change made outside the app, such as a commit in a terminal or a file saved in an editor,
showed only when the shell sent `app.activated` or after the next operation. The core is pure and
has no clock; the library's runtime starts calls from actions and tasks only; and a project that
the C ABI builds is handed no host, so nothing of the executors can post a message to the core
thread on its own.

- **The watcher is the executors'.** `src/exec/watcher.zig` watches with the Zig library
  [nightwatch](https://github.com/neurocyte/nightwatch), pinned to a commit in `build.zig.zon`.
  On macOS it runs FSEvents (`macos_fsevents`): one stream covers a whole tree, where its kqueue
  backends hold a descriptor per file, or miss a file written in place.
- **What is watched** is the working tree whose status was read last, its git folder, and the
  git folder the worktrees of the repository share, where those are outside the working tree. A
  read of the status of another working tree moves the watcher there. In a git folder, what git
  writes beside a change that matters is no change: `objects/`, `logs/` but the stash's log,
  every `*.lock`, `FETCH_HEAD`, and `GITDESK_PATCH` of `Git.Apply`.
- **A change a status read began after is in that status.** The watcher counts the status reads
  of its working tree, and an event remembers the count it was seen at. GitDesk's own commands
  are followed by the status read of their call, so their events are not reported; one that
  arrives after that read began is, and costs a read more. Nothing is dropped by time.
- **The executor settles a change.** `Folder.Watch` waits until an event came that no status
  read covers, then for 150 ms without one, or a second since the first, and ends with
  `Watched.seen = changed`. It ends with `moved` once the watcher moved to another working tree,
  and as cancelled when its call is. It looks every 50 ms. The core has no clock: the timing is
  the executor's.
- **A task waits.** `WatchChanges` runs `Op.WatchChanges`, a call that only reads its subject,
  while a working tree is open (`repositoryOpen`). Its steps: `Folder.Watch`; on `changed`, the
  status and what a refresh reads after it, the diff shown and the comparison; then `Folder.Watch`
  again. It ends on `moved`, and when its working tree is no longer the one open. A status it
  can't read is a notice, as a refresh's is. The core's timer starts the task every five seconds
  (`watch_every`); a call that waits holds it, so the timer matters only after a call ended.
- **It waits unseen.** While it waits, the call's `doing` is empty, and a shell draws no row for a
  call without words ([ADR 0139](0139-a-call-the-core-has-no-words-for-runs-unseen.md)); while it
  reads, it says "Reading the changes…".
- **The simulation's fake** answers `Folder.Watch` with `changed` once `disturb` changed the
  repository shown since it last answered, and else with `moved`, so that a round settles.
  `disturb` still reports a status with `notify`, as a driver may.

## Considered options

- **A message from the executors to the core**, `notify` or `start_task` posted by the watcher.
  The C ABI hands a project no host; the library would need to change for it.
- **A watcher in each shell**, which sends `app.activated`. Three watchers, and an action while a
  dialog is open is refused.
- **Polling the status on a timer.** A read of up to seven git commands every few seconds, and
  as late as its interval.
- **A call that waits for a change and then ends**, started again by the timer. Each change would
  wait for the next tick.
- **Debouncing by dropping the events of a while after GitDesk's own commands.** A change from
  outside in that while would be lost.
- **nightwatch's kqueue backend on macOS**, with no other dependency. A descriptor per file
  exhausts the limit of a GUI app (256) in a repository of some size; its `kqueuedir` variant
  misses a file written in place.
- **Reading `.gitignore` to leave out ignored files**: `git check-ignore` per event, or a matcher
  of GitDesk's own. An ignored file that changes costs a status read, which git answers quickly.

## Consequences

- `build.zig.zon` depends on nightwatch (MIT), a copy in the repository
  ([ADR 0155](0155-nightwatch-is-a-copy-in-the-repository-with-a-patch.md)), and through it,
  on macOS, on hexops'
  `xcode-frameworks`, which is fetched to build and not linked. The app's third-party notices
  are to name nightwatch.
- The machine has the effect `Folder.Watch` (result `Watched`), the operation `Op.WatchChanges`,
  the task `WatchChanges`, the state `app.repositoryOpen` and the condition `repositoryOpen`.
- A recorded session logs a `start_task` of `WatchChanges` every five seconds while a call
  waits; the runtime records a task that can't start, too.
- Each round of a call keeps what its steps keep in the call's arena until the call ends.
- An ignored file that changes, such as a build's output, costs a status read.
- `test/watch_test.zig` runs the executor on real folders; a test that nothing is reported waits
  1.5 s.
