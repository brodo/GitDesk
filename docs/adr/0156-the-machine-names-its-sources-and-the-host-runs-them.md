# The machine names its sources, and the host runs them

Some messages come from outside without being asked for: a file changed, a minute passed. A
machine has `notify` for them, and nothing that says where a notification comes from, or when
one can come. So a project's executor that watches something has no way to speak, and waits
as a task in a blocking effect a timer starts again
([ADR 0136](0136-the-executors-watch-the-working-tree-and-a-task-waits-for-a-change.md)); and
an exploration posts a notification at any time, also one no source could send then.

- **A machine declares its sources.** A source has a name, the kinds of notification it posts,
  an optional condition `when`, and an optional type of request:

  ```zig
  .sources = &.{
      .{ .name = .@"Folder.Watch", .posts = &.{.changed}, .when = .repositoryOpen, .request = t.Folder },
  },
  ```

- **The runtime says which sources are on.** After each message it reads each source's
  condition, and its request from the hook `source(app, name)`. A source whose condition
  holds is on, with that request; one whose condition stops holding is turned off; one whose
  request changed is turned off and on again. The runtime tells its driver of each, with an
  id, as it tells it of an effect asked for.
- **The host runs a source as it runs an effect**: by a route of the project, on a thread of
  its own, from on to off. What runs it posts with what it is handed, `run.post(kind, data)`,
  and reads `run.isOff()`. The host turns every source off and waits for it before it is
  destroyed.
- **A source without a route is the shell's.** The C ABI tells the shell of a source turned on
  and off, as it hands it an effect, and the shell posts with the source's id.
- **A notification names the source it is from.** The runtime refuses one of a source that is
  off, or was turned on again since, and one of a kind the source doesn't post. `notify`
  without a source stays for a kind no source posts.
- **A source that ends by itself is off**, with the error it ended with, which the hook
  `onSourceEnded` is handed. It is turned on again when its request changes, or its condition
  holds anew.
- **The log holds what was posted**, with its source. Turning on and off follows from the
  messages, so a replay runs no source.
- **An exploration posts for the sources that are on.** Its world is asked what a source that
  is on posts, and posts nothing for one that is off. A source turned on, turned off, and each
  kind it posts are points of the coverage.
- **Timers stay**, for a task that is due every so often.

## Considered options

- **A project is handed a way to post**, `attach(p, post)` with `notify` and `startTask`, and
  `detach(p)` before the host goes. The project owns the lifetime of what posts, the core
  doesn't know what is running, and an exploration can't tell when a notification can come.
- **The project is handed the host.** It could send actions, resolve effects and destroy it.
- **A task that waits in a blocking effect**, started again by a timer. The call shows as
  running, the log has the timer's `start_task` whether or not the task could start, and a
  change waits for the effect to be asked again.
- **An effect whose progress carries the events.** Progress is of a call, which ends; what a
  source posts belongs to no call.
- **The sources computed by a hook alone**, a list the app core returns after each message.
  Nothing of it would be in the machine: no check of the kinds posted, no point of coverage,
  no id in the header.
- **Every source is the shell's.** Each shell would watch files and tick, and a core with
  executors of its own would need its shell for them.
- **A notification of a source that is off is taken.** A watcher that reports late would
  change a model that has moved on; the app core would guard each kind itself.

## Consequences

- `uim/docs/ui-machine-format.md` gets a section on sources, and `uim/docs/architecture.md`
  names them in the message cycle, the host, the C ABI, the simulator and the log. The header
  has the ids of the sources and the functions that post for one.
- `uim/src/check.zig` refuses a source that posts a kind the machine doesn't declare, a kind
  two sources post, and a source with a request and no hook that makes it.
- A machine without sources compiles and runs as before.
- GitDesk's watcher can be a source in place of `Op.WatchChanges`, the effect `Folder.Watch`
  and the timer of `src/core.zig`, and the tick of
  [ADR 0152](0152-a-time-is-worded-by-how-long-ago-it-was.md) a source too. Each is GitDesk's
  to decide in an ADR of its own.
- The runtime still records a `start_task` it refuses. A project whose sources post has no
  timer that sends one every few seconds.
