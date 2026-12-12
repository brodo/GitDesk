# An operation or an action starts and stops tasks beside its target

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

The library gets a way to say this, for any app built on it: "where a person does this, also
start that piece of background work, which shows nothing and leads nowhere", and its other half,
"where a person does that, stop it". An eBook reader that opens a book reads its pages for the
view, and beside them builds the book's index for its search, which the page shown does not wait
for. Opening a second book stops the first book's index and builds the second's; closing the book
stops it. A Stop button that is offered only while something runs stays what it is now. GitDesk
has no work it stops so yet.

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
starts it, and one that stops it but for an action offered only while it runs: a source's run
starts one through the driver, `start_task` is the driver's, and so is `cancel`.

**Proposed: an action and an operation name the tasks they start, `starts`, and those they stop,
`stops`,** as a source names those its runs start.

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

// After: the index is a task the call starts beside it. Opening a second book stops the index of
// the first and starts its own, which begins once the first has ended.
.{
    .name = .@"Op.OpenBook",
    .then = .to(.BookView),
    .mode = .concurrent,
    .subject = true,
    .reads = true,
    .effects = &.{.@"Book.Read"},
    .stops = &.{.IndexBook},
    .starts = &.{.IndexBook},
},
.{
    .name = .@"Op.IndexBook",
    .then = .stay,
    .cancellable = true,
    .subject = true,
    .reads = true,
    .effects = &.{.@"Book.Index"},
},

.tasks = &.{
    .{
        .name = .IndexBook,
        .op = .@"Op.IndexBook",
        .when = .bookUnindexed,
        .while_running = .once_more,
        .window = .Reader,
    },
},

// An action whose target is a view starts one, and one that leaves the book stops it.
.{ .name = .@"book.info", .do = .to(.InfoPopover), .starts = &.{.ReadBookSize} },
.{ .name = .@"book.close", .do = .back, .stops = &.{.IndexBook} },

// A Stop offered only while the index is built stays a `.cancelOf`, as now.
.{ .name = .@"index.stop", .do = .cancelOf(.@"Op.IndexBook", .stay) },
```

### `starts`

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

### `stops`

- **What a stop is.** Each task an action or an operation names in `stops` has its call cancelled
  where the action is taken or the operation's call was made: the call of the task in that window,
  or the app's in none, that is in flight and not cancelling yet, as the driver's `cancel` and an
  action whose `do` is a `.cancelOf` cancel a call (section 10). It is marked as cancelling, and
  its executor is told after the message; one whose step waits for the turn of its effect ends at
  once. The call ends later, by `Cancelled`, which goes to `step` alone, since a task never
  navigates, or with its result where the stop came too late. Where no call of the task runs
  there, or it is cancelling already, the stop does nothing, and nothing says so.
- **The offer of the action.** `stops` never changes whether an action is offered: an action that
  stops a task is offered, or withheld, by its `when`, its form and the calls that keep it out,
  as one without. That is what it does not share with `.cancelOf`, whose action is offered only
  while a call of its operation is in flight and not cancelling (section 3.1).
- **`.cancelOf` is unchanged.** It names an operation, and cancels each call of it made where the
  action is taken that is in flight, cancellable, not cancelling and of no closing window, the one
  in the window's slot first and then those in the background in their order
  (`Runtime.callsToCancel`). A task's call is such a call: it is in the background, in the window
  of its task's kind, or in none for the app's. So a `.cancelOf` that names the operation a task
  runs cancels the task's call, and is offered while that call runs, as now; and its check counts
  the windows the task runs in among those a call of the operation is made in, as now
  (`places` in `src/check.zig` walks each task's operation in its kind). Nothing of it changes
  with `stops`.
- **The order in one message.** Where the target is resolved, the action's `stops` are done,
  then its `starts`; then, for each operation whose call the message made, in that order, its
  `stops` and then its `starts`. Stops come first, so "stop the old and start the new" is one way.
- **A task in both lists.** It is stopped, and then started while its call is cancelling. A start
  of a task whose call there is cancelling marks that call, whatever the task's `while_running`
  says, and the call starts its task again when it ends, however it ends, where the task's `when`
  holds then. So the new call begins in the message that ends the old, never beside it, and the
  task still runs once at most. This holds for every start, `start_task` and a source's
  `post_task` among them: a mark made before the cancel goes with the cancelled call, as now, and
  one made after it is a start the cancel did not cover. Today a start while the cancelling call
  runs is refused as `already_running` for a task of `.refused`, and its mark is dropped with the
  cancelled call for one of `.once_more`, which is the one change of present behaviour here.
- **`when` while the task runs,** as the library has it: the condition is read where the task
  starts, and where a marked call ends; a call that runs goes on to its end when the condition
  stops holding, and its `.once_more` mark goes at its end without a start. So a condition does
  not stop a task: a way that should stops it.
- **A stop and `.once_more`.** A call stopped and ending with `Cancelled` drops a mark made
  before the stop, as any cancelled call does: what was asked of the task before is given up
  with it.

### What is checked at compile time

- Each name in `starts` and in `stops` is a task, once in its list.
- A task of a kind of window is started or stopped only by an action of a view of that kind and
  by an operation every way to which runs in a window of that kind, as the checks follow the
  windows a target needs; the app's tasks are started and stopped from anywhere.
- A task in `stops` runs an operation that is `cancellable`: a stop of a call that can't be
  cancelled would be refused at run time as `not_cancellable`, as a `.cancelOf` of it is refused at
  compile time (`a call of Op.IndexBook can't be cancelled, so nothing stops it`).
- The operation a task runs, and `at_quit`, name no `starts` and no `stops`, so no task starts or
  stops a task, and the quit stops every call as it does.
- A task a way starts is the machine's: `start_task` refuses it, as it refuses one a source names.

### What the rest sees

- **The simulation.** No world implements anything new: a world executes the effects of the
  task's call as any effect, and is told that the executor of one stopped was told to stop, as
  for a `.cancelOf`; it answers it with `Cancelled` or, late, with its result, both of which the
  exploration takes. It interleaves the task's outcomes as those of any concurrent call. The
  listing of the stacks is unchanged, since a task never navigates.
- **Journeys.** A journey answers the task's call by its operation, as it answers a task a source
  starts; one that checks only the target leaves it in flight, and `unresolved()` counts it. After
  a stop the journey sees the call in `running` as `cancelling`, ends its step with `Cancelled` or
  a result, and where the task was started again in the same message, sees its new call begin
  with the message that ended the old.
- **The log, the replay, the C ABI and the header:** unchanged. A stop and a start are part of the
  message of the action, which a log holds as a `send`; a replay takes the action again and stops
  and starts the same calls, and the end of a stopped call is the `resolve` it holds. A task's
  call is listed in `running` as a task's is, with `cancelling` after a stop.

Why: the work beside a target is a call that never navigates, whose errors are the app core's,
that runs once at most and is started under a condition, and the library has that call. `starts`
and `stops` add who starts and who stops it and nothing else: no new kind of call, no rule of an
operation that holds or not by where it is reached, no target with two parts that both lead
somewhere, and no change to the action that is offered while there is a call to cancel.

### The library, uim

- **The format** (`src/def.zig`): `Action.starts`, `Action.stops`, `Operation.starts` and
  `Operation.stops`, `[]const Name`, empty by default. `docs/ui-machine-format.md` says when they
  start and stop (sections 3.1, 5 and 5.1), what a start of a task whose call is cancelling does
  (section 5.1) and what is checked (section 9).
- **The compiled machine** (`src/machine.zig`): the task indices of each list of each action and
  operation.
- **The checks** (`src/check.zig`): those above.
- **The runtime** (`src/runtime.zig`): it collects the tasks a message reaches while it resolves
  the target, and once the target is resolved stops them with `cancelBox`, as `cancelCalls` does,
  and starts them through the path a source's run takes, with the window the action or the call is
  in. `startTaskInner` marks a cancelling call of the task whatever its `while_running`, and
  `endedTask` keeps a mark made after the cancel.
- **The simulation** (`src/sim.zig`): a task a way starts is not among those the exploration
  starts with `start_task`.

### GitDesk

- `Op.ShowIssues` loses `Git.Files` and the step of it (`issuesTree` in `src/app/steps.zig`),
  and names `.starts = &.{.ReadHeadFiles}`.
- A task `ReadHeadFiles` of the window of a repository, `.when = .headTreeWanted`, `.while_running
  = .once_more`, runs `Op.ReadHeadFiles`: concurrent, of the repository, `reads`, with the one
  effect `Git.Files`; a failure of it says nothing, as now.
- `Window.headTreeWanted` becomes the condition `headTreeWanted`.
- No `stops`: the files of HEAD are wanted once read, whatever area shows then, and GitDesk has
  no other work beside a target that a way should stop. Its tasks of today stop at the close of
  the window, as every call of it does.
- Journeys: `Journey.readHeadFiles` answers `Op.ReadHeadFiles`; `test/journey_issues.zig`,
  `test/journey_completion.zig` and `test/journey_references.zig` expect its call beside that of
  the issues, and one journey has a second milestone picked while the files are read, the read
  going on.

## Consequences

- To undo: a machine that names `starts` or `stops` no longer compiles: each task so started goes
  back into a step of the operation that started it, or into an operation reached after it, and
  its journeys answer it there; each stop goes, or becomes a `.cancelOf` where its action may be
  offered only while the call runs. A start of a task whose call is cancelling is refused again,
  or its mark dropped. No line of a recorded session, no function a shell calls and nothing the
  shells draw changes either way; the fingerprint of a machine that names either does.
- A task so started takes the window's params alone, not the action's: where it needs what the
  action chose, its `prepare` reads it from the model, which the target's first step has written
  by then.
- The work beside a target is a task, so it is not replaced by latest wins: a read that must
  follow the newest choice says so with `.once_more`, which reads once more after the call that
  runs, or with `stops` and `starts`, which give up the call that runs first.
- A start while a call of the task is cancelling is taken in every app, by every way that starts
  a task: a change a watcher reports while its read is being cancelled is read after it, where
  today it is lost.
- Nothing of the compiler is unproven: `starts` and `stops` are lists of names checked to be
  tasks, as `Source.starts` is, and the walk of the ways is the one the checks make for the windows
  a target needs and for a `.cancelOf`. What rests on the runtime is tried by a spike before the
  decision: a small eBook reader in uim's `test/` whose `Op.OpenBook` stops and starts `IndexBook`
  and whose `book.close` stops it, with
  - the task started after the target in the same message, its `when` read with the view on top,
    `.once_more` on a second book, and no start where `prepare` failed;
  - a stop that marks the call as cancelling, one that ends a call waiting for its turn at once,
    one with no call to stop that does nothing, and the stopping action offered whether a call
    runs or not;
  - a book opened while its index runs: the old call cancelling, the new one beginning in the
    message that ends the old, whether it ends with `Cancelled` or with a late result, and not
    beginning where `when` no longer holds then;
  - a `start_task` and a source's start while the call is cancelling, for a task of `.refused` and
    one of `.once_more`;
  - a `.cancelOf` of `Op.IndexBook` that cancels the task's call and is offered only while it runs,
    as now;
  - the checks refusing a name that is no task, a task of another kind, a stop of a task whose
    operation is not `cancellable`, and either list on a task's operation and on `at_quit`;
  - a simulation with no violation, and a log that replays to the same events.

## Considered options

- **(a) An action and an operation start and stop tasks, `starts` and `stops`.** Recommended,
  above.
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
- **(g) `.cancelOf` names a task as well as an operation,** `.cancelOf(.IndexBook, .back)`.
  Refused: the user leaves `.cancelOf` as it is. It would also stay a target, the `do` of an
  action alone, so an operation could not stop a task and an action could stop one task at most,
  and its action would be offered only while the task runs, which is not what a way that leaves a
  book wants. To undo: the case of a task leaves `.cancelOf`.
- **(h) `stops` in place of `.cancelOf`.** Refused: `.cancelOf` gates the offer of its action, a
  Stop that is offered only while a call runs, and `stops` does not; an app that wants that Stop
  would have to write a condition that reads `running` for each operation it stops, which the
  runtime knows already. `.cancelOf` also reaches calls of an operation that no task makes, in
  the window's slot. To undo: `.cancelOf` comes back in each machine that used it.
- **(i) A start of a task whose call is cancelling is refused or lost, as today,** with a task in
  both lists of one way refused at compile time, or a mark kept only where the same message
  stopped the call. Refused: "stop the old and start the new" would not be one way, or would hold
  for a way and not for a source's start of the same task a moment later; a start after a cancel
  is a request the cancel did not cover, wherever it comes from. To undo: as (a).

## Relations

- Answers issue 7bb7890; rests on the tasks of the format (section 5.1 of uim's
  `docs/ui-machine-format.md`) and leaves its `.cancelOf` (section 2) as it is.
- Changes the read of HEAD's files that issue 3636a54 chained to `Op.ShowIssues`.
- Apart from ADR 0306, which is about the view stack within one message: a target that shows a
  view and opens one over it.
