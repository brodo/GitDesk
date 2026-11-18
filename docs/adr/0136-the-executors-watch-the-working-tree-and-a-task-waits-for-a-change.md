# The executors watch the working tree, and a task waits for a change

A change made outside the app, such as a commit in a terminal or a file saved in an editor,
showed only when the shell sent `app.activated` or after the next operation. The core is pure and
has no clock, and the library's runtime starts calls from actions and tasks only. How the
watcher reaches the core is in
[ADR 0157](0157-the-watcher-and-the-tick-are-sources.md).

- **The watcher is the executors'.** `src/exec/watcher.zig` watches with the Zig library
  [nightwatch](https://github.com/neurocyte/nightwatch), pinned to a commit in `build.zig.zon`.
  On macOS it runs FSEvents (`macos_fsevents`): one stream covers a whole tree, where its kqueue
  backends hold a descriptor per file, or miss a file written in place.
- **What is watched** is the working tree open, its git folder, and the git folder the worktrees
  of the repository share, where those are outside the working tree. Another working tree opened
  is watched in its place (ADR 0157). In a git folder, what git
  writes beside a change that matters is no change: `objects/`, `logs/` but the stash's log,
  every `*.lock`, the `FETCH_HEAD` of another working tree
  ([ADR 0182](0182-a-write-of-fetch-head-is-a-change-of-the-working-tree-open.md)), and
  `GITDESK_PATCH` of `Git.Apply`.
- **A change a status read began after is in that status.** The watcher counts the status reads
  of its working tree, and an event remembers the count it was seen at. GitDesk's own commands
  are followed by the status read of their call, so their events are not reported; one that
  arrives after that read began is, and costs a read more. Nothing is dropped by time.
- **The executor settles a change**: it waits until an event came that no status read covers,
  then for 150 ms without one, or a second since the first. It looks every 50 ms. The core has
  no clock: the timing is the executor's. What it does with a settled change, and what reads
  the changes, is in ADR 0157.

## Considered options

- **A watcher in each shell**, which sends `app.activated`. Three watchers, and an action while a
  dialog is open is refused.
- **Polling the status on a timer.** A read of up to seven git commands every few seconds, and
  as late as its interval.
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
- The machine has the state `app.repositoryOpen` and the condition `repositoryOpen`.
- An ignored file that changes, such as a build's output, costs a status read.
- `test/watch_test.zig` runs the watcher on real folders; a test that nothing is reported waits
  1.5 s.
