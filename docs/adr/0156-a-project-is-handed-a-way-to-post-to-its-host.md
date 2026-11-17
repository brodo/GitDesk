# A project is handed a way to post to its host

A project behind the C ABI makes its executors, and the library makes the host
(`uim/src/abi.zig`). An executor speaks to the core only while it runs a job: it has no host to
call `notify` or `startTask` on. So a source of its own, such as a watcher of files or a clock
that ticks, has to be a task that waits in a blocking effect, started again by a timer
([ADR 0136](0136-the-executors-watch-the-working-tree-and-a-task-waits-for-a-change.md)).

- **A host hands out a `Post`.** `host.post()` returns a small value with two functions,
  `notify(notification)` and `startTask(task)`, which do what the host's functions of those
  names do. They may be called from any thread, as the host's may.
- **A project may declare `attach(p, post)`.** The ABI calls it once, after it made the host
  and before `start` hands over the first message. A project keeps the `Post` and gives it to
  what posts: a thread of an executor, a callback of a library it uses.
- **A project that declares `attach` declares `detach(p)`.** The ABI calls it before it
  destroys the host. When it returns, nothing of the project posts any more: the project has
  stopped its sources and waited for them. A `Post` used after that is a bug of the project's.
- **What is posted is a message like any other.** It waits in the host's queue, arrives at the
  time of the host's clock ([ADR 0151](0151-a-message-carries-the-time-it-arrived.md)), is
  recorded and replays, and the runtime may refuse it. A replay needs no source: the log has
  what the source posted.
- **A project written in Zig without the ABI** calls `host.post()` itself, or the host's own
  functions.
- **Timers stay.** A task that is due every so often is still a timer's.

## Considered options

- **The project is handed the host.** It could send actions, resolve effects and destroy the
  host; the two things a source needs are a notification and a task.
- **A job may outlive its effect and post through it.** That is the task that waits in a
  blocking effect: the call shows as running, is started again by a timer, and the log has the
  timer's `start_task` whether or not the task could start.
- **A callback in the project's settings**, set by the shell. The shell would carry what the
  core's two halves say to each other.
- **The executors are made by the library**, which hands them the host. A project builds its
  executors from its settings, and the library knows neither.
- **`attach` without `detach`.** A thread that posts while the host is destroyed posts into
  freed memory; only the project can stop its threads.
- **A `Post` that refuses once the host is gone.** It would need a lock or a count on every
  post, for a case a project can rule out by the order it stops in.

## Consequences

- `uim/docs/architecture.md` (the host, the C ABI) and `uim/docs/ui-machine-format.md` name
  `Post`, `attach` and `detach`.
- No C function changes: a shell sees nothing of it.
- An exploration has no project: its world posts with `notify`, as a driver may.
- GitDesk's watcher can post a notification that the working tree changed, in place of
  `Op.WatchChanges`, `Folder.Watch` and the timer of `src/core.zig`, and the tick of
  [ADR 0152](0152-a-time-is-worded-by-how-long-ago-it-was.md) can be a thread that posts one.
  Each is GitDesk's to decide in an ADR of its own.
- The runtime still records a `start_task` it refuses. A project whose sources post has no
  timer that sends one every few seconds.
