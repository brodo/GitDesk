# The watcher and the tick are sources

A machine names its sources, and the host runs them
([ADR 0156](0156-the-machine-names-its-sources-and-the-host-runs-them.md)). The watcher of the
working tree ([ADR 0136](0136-the-executors-watch-the-working-tree-and-a-task-waits-for-a-change.md))
and the tick that keeps worded times fresh
([ADR 0152](0152-a-time-is-worded-by-how-long-ago-it-was.md)) are messages that come by
themselves.

- **The watcher is the source `Folder.Watch`.** It is on while a working tree is open
  (`repositoryOpen`), its request is the folder of that working tree, and it starts the task
  `ReadChanges`:

  ```zig
  .sources = &.{
      .{ .name = .@"Folder.Watch", .starts = &.{.ReadChanges}, .when = .repositoryOpen, .request = t.Folder },
      .{ .name = .@"Clock.Minute", .posts = &.{.minute}, .when = .repositoryOpen, .request = uim.Every },
  },
  ```

- **Opening another working tree is another request.** The run of the one left is turned off,
  and what it reports late is refused; a run for the one opened is turned on. The executor
  watches for a run what ADR 0136 says is watched, from on to off.
- **A run settles a change, and starts the task.** It waits until an event came that no status
  read covers, then for 150 ms without one, or a second since the first, and starts
  `ReadChanges`, once per change: not again until an event comes after that start. A start
  while a read runs, which may have begun before the change, makes the task run once more after
  it ([ADR 0198](0198-a-task-asked-for-while-it-runs-runs-once-more-where-it-says-so.md)). The
  timing is the executor's.
- **`ReadChanges` runs `Op.RefreshStatus`**: the status, the diff shown and the comparison, as
  the shell's `app.activated` asks for them. The task holds `repositoryOpen`. A status it can't
  read is a notice, as a refresh's is.
- **Nothing waits in a call.** Between changes no call runs, and none is unseen for waiting.
- **The tick is the source `Clock.Minute`**, on while a working tree is open, run by
  `uim.host.every` with a request of a minute, at once. It posts `minute`, which carries the
  time: the app core keeps it and words its times again
  ([ADR 0158](0158-a-source-posts-the-time-and-a-message-carries-none.md)).
- **The simulation's world** starts `ReadChanges` for a run of `Folder.Watch` once `disturb`
  changed the repository shown since that run last started it, and posts `minute` when the
  exploration says the interval is due. `disturb` still reports a status with `notify`.
- **`Folder.Watch` and `Fetch.Due` are each repository window's, `Clock.Minute` the app's**
  ([ADR 0217](0217-each-repository-opens-in-a-window-of-its-own.md)): the first two are on per
  window of a repository and start their tasks in it; the tick is on while a window of a
  repository is open, and its minute is every window's.

## Considered options

- **The watcher posts a notification `changed`**, and the app core reads. A notification
  changes the model and starts no call; the read would wait for something else to start it.
- **A task of its own operation for the read.** It would read what `Op.RefreshStatus` reads.
- **The run starts the task again each second while the change stays uncovered.** A read, and
  a line of the log, each second, refused starts among them. A start refused while the task
  runs, or a read that began before the change, would leave the change unread with a start once
  per change, unless the task runs once more, which ADR 0198 decides.
- **One run that follows the working tree**, without a request, moved by the status reads as
  the watcher was. What a watcher of the tree left reports late would be taken for the tree
  open.
- **A run for every repository of the list.** A stream per repository, for trees whose status
  nothing shows.
- **The tick on while the app runs.** Without a working tree no time is worded.
- **The tick aligned to the minute of the clock.** A worded time counts durations, so a tick
  up to a minute late words the same.
- **The interval of the tick as a setting.** Nothing asks for it; the request has room for one.

## Consequences

- The machine has the sources `Folder.Watch` and `Clock.Minute`, the task `ReadChanges` and the
  notification `minute`. The effect `Folder.Watch`, its result `Watched`, the operation
  `Op.WatchChanges` and the task `WatchChanges` are gone, and with them the interval
  `watch_every` of `src/core.zig`.
- `src/exec/watcher.zig` runs a source: it posts with the run it is handed and ends when the
  run is off. The count of status reads stays, and tells it when a change is covered.
- A recorded session logs a `post_task` of `ReadChanges` per settled change from outside, and a
  `minute` each minute (ADR 0198).
- A call keeps nothing over rounds of waiting.
- `test/watch_test.zig` runs a source's run on real folders.
- The simulation has the coverage points of the two sources, and its course for a seed changes.
