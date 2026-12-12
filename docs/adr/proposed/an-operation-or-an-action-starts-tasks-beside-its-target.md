# An operation or an action starts tasks beside its target

## What a person sees

**Now.** Showing the area Issues, by its row in the sidebar, by a milestone or by an issue a
commit's message links to, reads the issues where the window has none, and then the files of the
repository as HEAD holds them, where the window has none of HEAD as it is now. The two reads run
one after the other: the files are read only once the issues have arrived. Until they are, the
list that opens after a backslash in an issue's description, its comment field and New Issue's
description holds the changed files alone, and a path of a file that is not changed is no
reference in an issue's text.

The files are read again from the start each time the area is shown again while they are being
read: a click on a second milestone, or on Issues once more, drops the read that runs and begins
another. In a large repository, where the read takes a second or more, a person who goes through
the milestones one after the other keeps the list after a backslash at the changed files.

**What GitHub Desktop and Tower do.** Neither has an area of issues kept in the repository, nor
completes a path in an issue's text: there is nothing to follow. What is asked is of the library
GitDesk's screens are described in, uim.

**What is recommended.** Showing the area starts the read of the files beside the read of the
issues: both begin at once, and the files may arrive first. A second click while the files are
read leaves that read running, and the area reads them once more after it only where HEAD moved
meanwhile. A read of the files that fails says nothing, as now. Nothing else in GitDesk changes
for a person: the list of issues, the detail of the issue selected and the commits it lists show
as they do.

The library gets one way to say this, for any app built on it: "where a person does this, also
start that piece of background work, which shows nothing and leads nowhere". An eBook reader that
opens a book reads its pages for the view, and beside them builds the book's index for its
search, which the page shown does not wait for and a second book opened does not restart.

**To undo:** a machine that names such work no longer compiles; each read goes back into the
steps of the call it ran beside, and GitDesk's files are read after the issues again. No line of a
recorded session, no function a shell calls and nothing a shell draws changes either way.

## The design in the library's terms

An action reaches one target, and an operation's `then` chains the next call after it. A call the
app wants beside that target, whose end routes nowhere, has no place: GitDesk's `Op.ShowIssues`
reads HEAD's files as a step after `Git.Issues`, so the read waits for the issues, a newer call of
the operation replaces it with the rest of the call (latest wins, of one subject), and every
journey that shows the area answers that step.

The library already has the call whose end routes nowhere: a **task** (section 5.1 of
`docs/ui-machine-format.md`). It runs its operation as a concurrent call, never navigates, hands
its errors to `step` alone, is started only while its `when` holds, never twice at once, and its
`while_running` says what a start while it runs does. What it lacks is a way of the machine that
starts it: a source's run starts one through the driver, and `start_task` is the driver's.

**Proposed: an action and an operation name the tasks they start, `starts`,** as a source names
those its runs start.

```zig
// Before: the index is a step of the call that opens the book, after its pages.
.{
    .name = .@"Op.OpenBook",
    .then = .to(.BookView),
    .mode = .concurrent,
    .subject = true,
    .reads = true,
    .effects = &.{ .@"Book.Read", .@"Book.Index" },
},

// After: the index is a task the call starts beside it.
.{
    .name = .@"Op.OpenBook",
    .then = .to(.BookView),
    .mode = .concurrent,
    .subject = true,
    .reads = true,
    .effects = &.{.@"Book.Read"},
    .starts = &.{.IndexBook},
},
.{ .name = .@"Op.IndexBook", .then = .stay, .subject = true, .reads = true, .effects = &.{.@"Book.Index"} },

.tasks = &.{
    .{
        .name = .IndexBook,
        .op = .@"Op.IndexBook",
        .when = .bookUnindexed,
        .while_running = .once_more,
        .window = .Reader,
    },
},

// An action whose target is a view starts one as well.
.{ .name = .@"book.info", .do = .to(.InfoPopover), .starts = &.{.ReadBookSize} },
```

- **When they start.** In the message that reaches them, once that message has resolved its
  target: the action's when it was taken, then those of each operation whose call the message
  made, in the order the calls were made, each task once per message. So a task's `when` reads
  the view now on top, and its operation's `prepare` reads the model as the target's first step
  and the views' `onOpen` left it. An operation's tasks start where its call is made, by an
  action, a route, a `then` or an error route, in every mode, and not where `prepare` failed or
  the call failed with `Busy`. A task whose `when` doesn't hold is not started, and nothing says
  so; one started while it runs does what its `while_running` says. Its first effect is handed
  out with that message's.
- **What a task so started is.** A task as every other: a concurrent call in the window of its
  kind, or in none for the app's, with the window's params as its context. Its operation's `then`
  and error routes are not followed: its outcome, and its errors, go to `step` alone. It is not
  replaced by latest wins, and a newer call of the operation that started it does not touch it.
  Its operation's `subject` and `reads` order it among the writers of its subject as any call's
  do.
- **What is checked at compile time.** Each name in `starts` is a task, once; a task of a kind of
  window is started only by an action of a view of that kind and by an operation every way to
  which runs in a window of that kind, as the checks follow the windows a target needs; the app's
  tasks are started from anywhere. The operation a task runs, and `at_quit`, name no `starts`, so
  a task starts no task. A task a way starts is the machine's: `start_task` refuses it, as it
  refuses one a source names.
- **The simulation.** No world implements anything new: a world executes the effects of the
  task's call as any effect, and the exploration interleaves its outcomes as those of any
  concurrent call. The listing of the stacks is unchanged, since a task never navigates.
- **Journeys.** The journey answers the task's call by its operation, as it answers a task a
  source starts; one that checks only the target leaves it in flight, and `unresolved()` counts
  it.
- **The log, the replay, the C ABI and the header:** unchanged. A task's call is listed in
  `running` as a task's is; a replay starts it again as the message that started it is taken.

Why: the work beside a target is a call that never navigates, whose errors are the app core's,
that runs once at most and is started under a condition, and the library has that call. `starts`
adds who starts it and nothing else: no new kind of call, no rule of an operation that holds or
not by where it is reached, and no target with two parts that both lead somewhere.

### The library, uim

- **The format** (`src/def.zig`): `Action.starts` and `Operation.starts`, `[]const Name`, empty by
  default. `docs/ui-machine-format.md` says when they start (sections 3.1, 5 and 5.1) and what is
  checked (section 9).
- **The compiled machine** (`src/machine.zig`): the task indices of each action and operation.
- **The checks** (`src/check.zig`): those above.
- **The runtime** (`src/runtime.zig`): it collects the tasks a message reaches while it resolves
  the target, and starts them once the target is resolved, through the path a source's run takes,
  with the window the action or the call is in.
- **The simulation** (`src/sim.zig`): a task a way starts is not among those the exploration
  starts with `start_task`.

### GitDesk

- `Op.ShowIssues` loses `Git.Files` and the step of it (`issuesTree` in `src/app/steps.zig`),
  and names `.starts = &.{.ReadHeadFiles}`.
- A task `ReadHeadFiles` of the window of a repository, `.when = .headTreeWanted`, `.while_running
  = .once_more`, runs `Op.ReadHeadFiles`: concurrent, of the repository, `reads`, with the one
  effect `Git.Files`; a failure of it says nothing, as now.
- `Window.headTreeWanted` becomes the condition `headTreeWanted`.
- Journeys: `Journey.readHeadFiles` answers `Op.ReadHeadFiles`; `test/journey_issues.zig`,
  `test/journey_completion.zig` and `test/journey_references.zig` expect its call beside that of
  the issues, and one journey has a second milestone picked while the files are read, the read
  going on.

## Consequences

- To undo: a machine that names `starts` no longer compiles: each task so started goes back into
  a step of the operation that started it, or into an operation reached after it, and its journeys
  answer it there. No line of a recorded session, no function a shell calls and nothing the shells
  draw changes either way; the fingerprint of a machine that names `starts` does.
- A task so started takes the window's params alone, not the action's: where it needs what the
  action chose, its `prepare` reads it from the model, which the target's first step has written
  by then.
- The work beside a target is a task, so it is not replaced by latest wins: a read that must
  follow the newest choice says so with `.once_more`, which reads once more after the call that
  runs.
- Nothing of the compiler is unproven: `starts` is a list of names checked to be tasks, as
  `Source.starts` is, and the walk of the ways is the one the checks make for the windows a target
  needs. What rests on the runtime is tried by a spike before the decision: a small eBook reader in
  uim's `test/` whose `Op.OpenBook` starts `IndexBook`, with the task started after the target in
  the same message, its `when` read with the view on top, `.once_more` on a second book, no start
  where `prepare` failed, the checks refusing a name that is no task and a task of another kind,
  a simulation with no violation, and a log that replays to the same events.

## Considered options

- **(a) An action and an operation start tasks, `starts`.** Recommended, above.
- **(b) A list of operations an action or an operation calls beside its target, `also`:**
  ```zig
  .{ .name = .@"Op.OpenBook", .then = .to(.BookView), .also = &.{.@"Op.IndexBook"}, … },
  ```
  The call beside takes the action's context, its params and payload, which a task does not.
  Refused: an operation so named has a `then`, error routes, a mode and latest wins, and here
  none of them would hold, though they hold where the same operation is reached as a target; the
  checks would refuse a `then` that is not `.stay` and any error route, which is a task written
  as an operation. Latest wins is the issue itself: a newer call of the operation beside replaces
  the older one, so a second click restarts the read, as now. Errors would go to `step` alone, as
  a task's do, by a rule of their own. The simulation and the journeys are as under (a). To undo:
  as (a).
- **(c) A target that is a set of calls,** `.all(&.{ .to(.@"Op.ReadIssues"), .to(.@"Op.ReadFiles") })`.
  Refused: it stands wherever a target stands, an error route, a route's case, a blocking
  operation's `then`, the second part of an `.over` and of an `.openAt`, and two of its parts may
  both lead somewhere: the checks would have to allow one part that navigates and refuse the
  rest, through every route and `then` each reaches. ADR 0306 refused a sequence of targets for the
  same reason. Each part's error routes would follow in the same message as the others' views,
  and latest wins holds for each part as it does now. The listing of the stacks would follow each
  part. To undo: as (a), and every place the target stands.
- **(d) A `then` that fans out,** `then: []const Target`, the first leading on and the others
  started beside it. Refused: a blocking operation's `then` is followed when its call ends, so the
  call beside would start after it, not beside it; an action's `then` replaces the operation's,
  so each would need the list again; and the parts after the first are (c) under another name,
  with its checks. To undo: as (c).
- **(e) A view starts a read when it is shown,** a field of the view naming its tasks, or a
  condition that starts one while it holds:
  ```zig
  .{ .name = .BookView, .kind = .main, .starts = &.{.IndexBook}, … },
  ```
  Refused: a view opens by ways the app does not choose for its IO, by an error route, by a
  window's `start`, by a `requires` that leaves another, and is shown again after every message;
  whether a read starts would depend on which of those counts as shown. A start while a condition
  holds starts again after a read that failed, which left the condition holding, until the model
  keeps a fact that it was tried: what to read is then the app core's and the model's, which the
  table of views is meant to keep out of it, as ADR 0306 refused a view the model opens. The
  nearest of today, a source whose condition is "the area shows and HEAD's files are wanted",
  starts its task through the driver, a message later, and asks every shell's host and every
  world of the simulation (`World.post`) to start it. To undo: the field leaves the views.
- **(f) Leave it as a step.** The read stays after the issues, restarted by a second click, and
  the journeys answer it. Refused: the read waits for what it does not need, and a person who
  goes through the milestones in a large repository may never have the files of the repository
  after a backslash. To undo: nothing.

## Relations

- Answers issue 7bb7890; rests on the tasks of the format (section 5.1 of uim's
  `docs/ui-machine-format.md`).
- Changes the read of HEAD's files that issue 3636a54 chained to `Op.ShowIssues`.
- Apart from ADR 0306, which is about the view stack within one message: a target that shows a
  view and opens one over it.
