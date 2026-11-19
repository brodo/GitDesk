# A task asked for while it runs runs once more after it ends, where it says so

A run of a source starts a task with `Run.start(task)` (`uim/src/host.zig`,
[ADR 0156](0156-the-machine-names-its-sources-and-the-host-runs-them.md)). It returns
nothing: it queues a `post_task` of the run, which the core thread hands to
`Runtime.postTask`. There, `startTaskInner` refuses a task a call of which runs as
`already_running`, one whose `when` doesn't hold as `not_available`, and one with no view open
(a task of a window kind runs in a window, one of the app with none:
[ADR 0216](0216-a-machine-has-windows-each-with-its-own-views-and-calls.md))
as `busy`; the host drops those refusals (`dropped`), as no business of the shell's. The run
hears of none of them, nor whether its start was taken. A shell's run, through `post_task` of
the C ABI, hears as little.

GitDesk's watcher of the working tree (`src/exec/watcher.zig`,
[ADR 0157](0157-the-watcher-and-the-tick-are-sources.md)) needs a read of the status that
began after a change. A start while `ReadChanges` runs is refused, and one that is taken may
have begun its read before the change; the run can't tell which. So it counts the status reads
of its working tree, and while a change stays uncovered it starts the task again, once a second
(`again_after`).

The runtime tells its recorder of every message it receives, those it refuses too
([ADR 0160](0160-a-log-is-handed-out-line-by-line-and-says-what-it-was-recorded-on.md)). A
recorded session holds a `post_task` of `ReadChanges` per change from outside, and one each
second while the change stays uncovered, those refused while `ReadChanges` runs among them,
beside a `minute` each minute.

What the watcher needs is that a start while the task runs is not lost: the call that runs may
have read before the change, and a call that begins after it ends reads after it. The runtime
is where it is known when that call ends.

In the library:

- **A task says what a start while it runs does:** `def.Task.while_running`, an enum,
  `.refused` by default, as now, or `.once_more`:

  ```zig
  .{ .name = .ReadChanges, .op = .@"Op.RefreshStatus", .when = .repositoryOpen, .while_running = .once_more },
  ```

- **A start of a task that runs once more is taken while it runs,** by a run's `post_task` or
  by `start_task`: the runtime marks the call of the task that runs, and the event is a fresh
  `shown`, as for a start that begins a call. A call is marked once: a third start while it runs
  is taken and changes nothing.
- **A marked call that ends starts its task,** in the message that ended it, as a start would
  then: where the task's `when` holds, a call of it begins, and its first effect is handed out
  with that message's; where it doesn't, the mark goes without an event, as a refused start of a
  run is dropped. A call that ends cancelled drops its mark, and so does every call the end of the
  session takes.
- **A run hears nothing of what became of a start.** `Run.start`, the C ABI's `post_task` and the
  host's `startTask` return at most the number of the message they queue
  ([ADR 0199](0199-an-event-names-the-message-it-answers.md)), and no answer: taken, run once
  more or refused. The host drops a refusal as it does. A runner
  reports a fact from outside, and what the core does with it is the machine's: the task's
  condition, and what a start while it runs does. A start still refused is one whose condition
  says it has no use now, or one of a run turned off as it posted.
- **The log records a start as every message,** refused ones too. One that marks a call is
  taken, and the message that ends the call holds the call it began in its check of the
  effects. A replay hands the same messages to a fresh runtime, which marks and begins the same
  calls under the same ids: it needs nothing more in a line.
- **The simulator holds it:** a start of a task that runs once more is never refused as
  `already_running`, and after a message that ended a marked call, a call of the task runs
  where its `when` holds. A task started while it runs and a task run once more are points of
  the coverage, for each task that runs once more. A world implements what it does now: its
  `post` says what a run posts, and the simulator posts it whatever runs.

In GitDesk:

- **`ReadChanges` runs once more;** `AutoFetch` stays refused while it runs: a fetch due while
  another runs is covered by it.
- **The watcher starts the task once per change:** once a change settled, as now, and not
  again until an event comes after that start. A start while a read runs makes the task run once
  more, and that read begins after the change. `again_after` and the looks counted since a
  start go; the count of status reads stays, and keeps the events of GitDesk's own commands from
  starting a read.
- **A recorded session holds a `post_task` per settled change from outside,** and a `minute`
  each minute, which carries the time a replay words with
  ([ADR 0158](0158-a-source-posts-the-time-and-a-message-carries-none.md)); a longer interval
  is GitDesk's to choose. A refused start of `ReadChanges` is a race: a run turned off, or a
  working tree closed, as it posted.

## Considered options

- **`Run.start` answers,** waiting for the core thread: taken, run once more, or refused with
  its reason. The one refusal a runner can act on is `already_running`, and it would act on it
  by a timer, where the runtime knows when the call ends. Each start would hold the run's thread
  until the core thread took it, and a shell's run through the C ABI could not wait on the
  thread it draws on.
- **The run hears when the call it started ends,** by a callback or an event it waits on, and
  starts again. Every runner would keep the queue the runtime can keep, and how a call ended is
  the app core's.
- **The runner starts again on a timer,** as the watcher does. A read, and a line of the log,
  each second while a change is uncovered, refused starts among them.
- **Every task runs once more after a start while it runs,** with nothing declared. An interval
  due while a slow fetch runs would fetch again at once, where the first fetch covers it.
- **Each start while it runs is counted, and the task run as often.** A burst of changes would
  be read as many times, where one read that begins after them covers them all.
- **A start is held until the task can start,** its condition too. A read of a working tree
  asked for as it closed would run when another opens; a condition that doesn't hold says the
  task has no use now.
- **`while_running` a `bool`.** An enum leaves room for a third way, and names the default.
- **A call that ends cancelled runs its task once more,** for a start taken while it ran. What
  cancels a call says its work is not wanted now, and a start that comes after can start it.
- **Once more by the start, not by the task:** `run.startOnceMore(task)`. Whether the call that
  runs covers a start depends on what the task does, the same for whatever starts it, and a
  `start_task` and a shell's `post_task` would need the same word.
- **The call that runs is cancelled, and the task started anew.** A read cut short is work
  thrown away, and a working tree that changes often would never be read to the end.
- **The recorder leaves out a start that is refused,** or the host drops it before the runtime.
  A log is what the core was sent, and with a task that runs once more a refused start is a
  race, and rare.

## Consequences

- To undo: hard. What a log records changes: a start of a task that runs once more, while it
  runs, is taken and leads to a call when the first ends, where an older runtime refuses it and
  begins none. A log recorded with it does not replay without it, and the digest of every
  machine with a task changes, its tables holding what a start of each task does while it runs.
  The simulator's invariants and points change with it. The header, the settings a shell passes
  and what a world implements don't.
- `uim/src/def.zig`: `Task.while_running`. `uim/src/compile.zig` puts it in the tables, and
  `uim/src/digest.zig` hashes it.
- `uim/src/runtime.zig`: `startTaskInner` marks the call of a task that runs once more; where a
  call is taken out of the table (`unlist`), a marked one starts its task, unless it ended
  cancelled; the probe tells of both.
- `uim/src/sim.zig`: the invariant and the points; the simulator's post of a task accepts no
  `already_running` for a task that runs once more.
- `uim/test/`: a machine with a task that runs once more, and tests that it is marked once,
  begins anew in the message that ends its call, is not begun where its `when` stopped holding
  or its call was cancelled, that a log of such a session replays with every check holding, and
  that an exploration reaches both points.
- `uim/docs/ui-machine-format.md` says it in section 5.1 and among the reasons of a rejection;
  `uim/docs/architecture.md` in the sections on sources, the host's runs and the simulator.
- In GitDesk, `src/machine.zig` declares it for `ReadChanges`; `src/exec/watcher.zig` starts
  the task once per change; `test/watch_test.zig` counts one start per change, and
  `test/journey_outside.zig` starts `ReadChanges` while it runs and sees it begin again as it
  ends. ADR 0157 is brought in line: its run starts the task once per change, and the option it
  refused, "The run starts the task once per change", is what this makes safe.
- TODO.md's entries "A run of a source hears nothing of the task it starts" and "The runtime
  records a `post_task` that can't start" go.

Unproven, and tried first:

- On a small machine in `uim/test/`: a task that runs once more, started while it runs, begins
  anew in the message that ends its call, and a log of that session replays with every check
  holding.
- Against real folders, in `test/watch_test.zig`: a file written while `ReadChanges` reads is
  read by the call that runs once more, with the watcher starting the task once per change, and
  no change goes unread that the start each second reads now.
