# The machine names its sources, and the host runs them

Some messages come from outside without being asked for: a file changed, a minute passed, a
task is due. A machine has `notify` and `start_task` for them, and nothing that says where one
comes from, or when one can come. So a project's executor that watches something has no way to
speak, and waits as a task in a blocking effect a timer starts again
([ADR 0136](0136-the-executors-watch-the-working-tree-and-a-task-waits-for-a-change.md)); an
exploration posts a notification at any time, also one no source could send then; and a timer
is a list beside the machine, with an interval the app core can't set.

- **A machine declares its sources.** A source has a name, the kinds of notification it posts,
  the tasks it starts, an optional condition `when`, and an optional type of request:

  ```zig
  .sources = &.{
      .{ .name = .@"Folder.Watch", .posts = &.{.changed}, .when = .repositoryOpen, .request = t.Folder },
      .{ .name = .@"Fetch.Due", .starts = &.{.AutoFetch}, .when = .repositoryOpen, .request = uim.Every },
  },
  ```

- **A source is on once per request.** After each message the runtime reads each source's
  condition, and its requests from the hook `sources(app, name)`, which gives one request or
  none for a source of one run, and a list for a source of many (`runs`,
  [ADR 0204](0204-a-source-says-how-many-runs-it-has-and-an-effect-whether-it-ends-its-call.md)).
  A source without a type of request is on once while its condition holds. Each request is a
  run of the source, with an id: a request that is new is turned on, one that is gone is turned off, one
  that is given again runs on, and all are turned off when the condition stops holding. The
  runtime tells its driver of each, as it tells it of an effect asked for. A source is the app's
  or a kind of window's: one of a kind is on per window of that kind, its condition and its
  requests read in that window, and its runs turned off when the window closes; one of the app
  is on with no window open
  ([ADR 0216](0216-a-machine-has-windows-each-with-its-own-views-and-calls.md)).
- **The host runs a source as it runs an effect**: by a route of the project, each run on a
  thread of its own, from on to off. What runs it posts with what it is handed,
  `run.post(kind, data)` and `run.start(task)`, and reads `run.isOff()`. The host turns every
  run off before it is destroyed, the shell's among them, and waits for the runners
  ([ADR 0206](0206-destroy-turns-off-every-run-through-the-callback-that-turned-it-on.md)).
- **An interval is a source.** The library has one way to run a source of its own,
  `uim.host.every`: its request is an interval, `uim.Every`, and it posts each time the interval
  has passed, the one kind its source posts, without data, or the one task its source starts.
  The host has no timers beside it.
- **A source without a route is the shell's.** The C ABI tells the shell of a run turned on and
  off, as it hands it an effect, and the shell posts with the run's id.
- **A message of a source names its run.** The runtime refuses one of a run that is off, and
  one of a kind or a task its source doesn't name. `notify` without a source stays for a kind
  no source posts, and `start_task` for a task no source starts.
- **A run that ends by itself is off**, with the error it ended with, which the hook
  `onSourceEnded` is handed. It is turned on again when its request is given anew after a
  message without it, or its condition holds anew.
- **The log holds what was posted**, with its run. Turning on and off follows from the
  messages, so a replay runs no source.
- **An exploration posts for the runs that are on.** Its world is asked what a run that is on
  posts, and posts nothing for one that is off; an interval is due when the exploration says
  so. A source turned on, turned off, a source of many runs on twice at once, and each kind it
  posts and task it starts are points of the coverage.

## Considered options

- **A project is handed a way to post**, `attach(p, post)` with `notify` and `startTask`, and
  `detach(p)` before the host goes. The project owns the lifetime of what posts, the core
  doesn't know what is running, and an exploration can't tell when a notification can come.
- **The project is handed the host.** It could send actions, resolve effects and destroy it.
- **A stream the app core opens and aborts by a handle**, as an effect answered many times. The
  app core would keep the handle and remember to abort; a stream it forgot runs on, and what is
  running is in no declaration.
- **A task that waits in a blocking effect**, started again by a timer. The call shows as
  running, the log has the timer's `start_task` whether or not the task could start, and a
  change waits for the effect to be asked again.
- **An effect whose progress carries the events.** Progress is of a call, which ends; what a
  source posts belongs to no call.
- **The sources computed by a hook alone**, a list the app core returns after each message.
  Nothing of it would be in the machine: no check of the kinds posted, no point of coverage,
  no id in the header.
- **A source that is on at most once**, with one request. Watching two folders at once would
  take two sources, and as many as there are folders can't be declared.
- **Timers beside the sources**, a list of the host with a task and an interval each. Two ways
  for a message to come by itself, of which one has no condition, runs while its task can't
  start, and has an interval that no setting of the app core reaches.
- **Every source is the shell's.** Each shell would watch files and tick, and a core with
  executors of its own would need its shell for them.
- **A message of a run that is off is taken.** A watcher that reports late would change a model
  that has moved on; the app core would guard each kind itself.

## Consequences

- `uim/docs/ui-machine-format.md` gets a section on sources, and `uim/docs/architecture.md`
  names them in the message cycle, the host, the C ABI, the simulator and the log, in place of
  the timers. The header has the ids of the sources and the functions that post for a run.
- `Host.Timer`, the host's option `timers` and a project's `timers` are gone. A task that was
  started by a timer is started by a source with `uim.host.every` as its route.
- `uim/src/check.zig` refuses a source that posts a kind or starts a task the machine doesn't
  declare, a kind two sources post, a task two sources start, a source with a type of request
  and no hook that gives its requests, and a source routed to `uim.host.every` that names more
  or less than one kind or task, or has another type of request.
- A machine without sources compiles and runs as before. A task of a source is started in an
  exploration only while the source is on, so the course of a seed changes for a machine whose
  tasks get one.
- GitDesk's two timers of `src/core.zig` become sources with an interval when this is built,
  with the conditions of their tasks. Whether the watcher is a source in place of
  `Op.WatchChanges` and the effect `Folder.Watch`, and whether the tick of
  [ADR 0152](0152-a-time-is-worded-by-how-long-ago-it-was.md) is one, is GitDesk's to decide
  in ADRs of its own.
- The runtime still records a `start_task` it refuses. A source with a condition is off while
  its task has no use, and a watcher that is a source starts none.
