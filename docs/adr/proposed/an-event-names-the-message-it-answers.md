# An event names the message it answers, and a message function returns its number

The host (`uim/src/host.zig`) queues each message in its mailbox, `Mailbox(Message).push`, and
its core thread hands them to the runtime in that order
([architecture](../../../uim/docs/architecture.md), section 6.2). The messages come from the shell,
on its UI thread and from its runs; from executors, as a job's outcome (`done`) and progress
(`job_progress`); and from the runners of sources, as `Run.post`, `Run.start` and a runner that
returned (`run_done`). Each message ends in at most one event (`emit`): some in none, such as a
result for a call that ended (`gone`), a refusal the host drops (`dropped`), and a message handled
while the machine waits with no view open (`waiting`).

Nothing ties an event to the message that led to it:

- The message functions return nothing: `Host(M).send` and the others are `void`, and so are
  `app_send`, `app_edit`, `app_resolve` and every other message function of the C ABI, and the
  typed `static inline` ones of a machine's header.
- `app_event` says nothing of a message. Only `app_rejected` says which function sent the message
  it refuses (`message`, an `APP_MESSAGE_` constant) and what it was about (`has_id`, `id`).
- `revision` counts the changes of the view stack (`rt.revision += 1` as a view opens or closes).
  A shell passes it back so that a message for an older stack is refused as `stale`: it says which
  stack a message was sent for, not which message an event answers, and an event that changes
  only data keeps it.
- A log numbers nothing: a line is a message in the order the runtime received it, and a replay
  returns its place in the log
  ([ADR 0160](../0160-a-log-is-handed-out-line-by-line-and-says-what-it-was-recorded-on.md)).
  What the host drops before the runtime is not in it.

In GitDesk, the run of `Clock.Minute` posts the time at once as a working tree opens
([ADR 0158](../0158-a-source-posts-the-time-and-a-message-carries-none.md)), on its runner's
thread. `test/abi_test.zig` and `test/replay_test.zig` drive the C functions and read the views
shown with nothing in flight one after another, so the minute's event can come between two of
theirs. They record the session, wait until the log holds `"minute"` and send a query
(`sandbox.awaitMinute`, `Shell.afterMinute`) before they read on: a minute later in a session that
lasts a minute would come between two of their events again.

## Decision

In the library:

- **The host numbers each message as it queues it.** `Mailbox.push` gives it the next number
  under the mailbox's lock: 1 for the first, one more for each after it. The numbers are in the
  order the core thread handles the messages, whichever thread sent each. A message of an
  executor, of a runner and of the host itself is numbered as the shell's are. A query (`slice`)
  and the host's stop are not messages, and take none.
- **Each function that queues a message returns its number:** `Host(M).start`, `send`,
  `sendAny`, `edit`, `resolve`, `progress`, `cancel`, `notify`, `startTask`, `post`, `postTask`
  and `endRun`, and `Run.post` and `Run.start`, as a `u64`. In C, every message function,
  `app_start` among them, and the typed `static inline` ones return a `uint64_t`. A message the
  C ABI drops before `app_start` returns 0, a number no message gets. A message the C ABI can't
  read is queued as refused, with a number of its own.
- **Every event says which message it answers:** its number, which function sent it, who sent
  it, and what it was about. In C:

  ```c
  typedef enum app_sender { APP_SENDER_SHELL = 0, APP_SENDER_EXECUTOR = 1, APP_SENDER_RUNNER = 2 } app_sender;

  // The message an event answers: `number` as the function that sent it returned it,
  // `message` an APP_MESSAGE_ constant, and `id` what it was about, as for a refusal.
  typedef struct app_answers {
      uint64_t number;
      app_message message;
      app_sender sender;
      uint8_t has_id;
      uint64_t id;
  } app_answers;

  typedef struct app_event {
      app_event_type type;
      app_answers answers;
      const app_shown *shown;
      const app_rejected *rejected;
      const app_failed *failed;
  } app_event;

  typedef struct app_rejected { app_rejected_reason reason; const char *detail; } app_rejected;
  ```

  `id` is the action of a `send`, the form of an `edit`, the kind of a `notify`, the task of a
  `start_task`, the call of a `progress`, a `resolve` and a `cancel` (an executor's among them),
  and the run of a `post`, a `post_task` and an `end_run`. `app_rejected` keeps the reason and its words; what it
  said of the message is in `answers`, for every event. In Zig, `Host.Options.onEvent` is handed
  `Answers` beside the event.
- **A message leads to one event or none, as now.** One that leads to none is a race the host
  drops, a start of a task that can't start now, or a message handled while the machine waits
  with no view open. An event that answers a later number tells a shell that a message before it
  was handled with none. An action, an edit and a notification lead to one while a view is open,
  and so does a message the C ABI can't read.
- **What follows from a message is followed by its ids:** the event of an action that begins a
  call holds the call in `running`, and the event that answers the `resolve` of that call, from
  an executor or the shell, says when it ended.
- **A shell that draws may ignore it all.** It draws each `shown` as a whole, and `revision` still
  guards what the user acted on. A shell that waits for what its message led to, as a test does,
  waits for the event that answers the number it was returned, and tells its own messages from a
  runner's or an executor's by `sender`.
- **The runtime numbers nothing.** Its functions return their event to the one who called them,
  so a journey, a replay and the simulator, which drive a runtime, have the event of each message
  already. The log stays as it is: the number is the host's, and the host drops some messages
  before the runtime, so a line's place in a log is not the number its message had.

In GitDesk:

- **The test shells of `test/abi_test.zig` and `test/replay_test.zig`** keep the views shown with
  nothing in flight, with what each answers, and pass over an event that answers a runner's
  message: the minute's post, whenever it comes. `Shell.afterMinute` and `sandbox.awaitMinute`
  go, and `test/abi_test.zig` records no session to wait on. Where a test checks what one of its
  messages led to, such as a refusal, it reads the event that answers the number it was returned.
- **The macOS shell** logs a refused message by `event.answers.message` in place of
  `rejected.message`. It has no use for the numbers now and leaves them: Swift takes the result of
  a C function as one that may be discarded.

## Considered options

- **A number given as the core thread takes the message,** carried by its event alone. The
  sender doesn't know which number its message got, and can't tell which of two of its messages
  in flight an event answers.
- **A tag of the shell's,** passed to each message function and handed back in the event. A
  message of an executor or a runner carries none, tags sent from several threads have no order,
  and an event that answers a later message says nothing of an earlier one.
- **The runtime numbers the messages it receives.** The host drops some before the runtime, such
  as a result for a call that ended and a shell's message for a runner's run, so the number a
  shell was returned and the runtime's would differ; and a driver of a runtime has its event as
  the return value of the message.
- **An event for every message,** one that led to nothing too. A shell would hear of races it
  can't avoid, as ADR 0161 refused for a report of a step that was left, and a test that must know
  a message was handled without one sends a query, which is answered after it.
- **Who sent the message, with no number.** A test could pass over a runner's events, but not
  tell which of two of its own messages an event answers.
- **The revision counts every message.** A message for an older revision is refused, so a click
  would be refused after every progress report and every post of a run.
- **A message function that waits for its event and returns it.** A UI thread would wait for the
  core thread, and a callback that sends would wait for itself (section 6.3).
- **`app_rejected` keeps `message` and `id`** beside `answers`. Two places would say the same.

## Consequences

- To undo: hard. The C header changes: every message function returns a number, `app_event`
  holds `answers`, `app_rejected` holds no message, and `app_sender` and `app_answers` are new.
  Every shell and every test that drives the C functions changes with it. The format of a log,
  the settings a shell passes and what a world of the simulator implements don't change.
- `uim/src/host.zig`: the mailbox numbers what it queues; the message functions and those of
  `Run` return the number; `onEvent` is handed `Answers`, from `emit` and `notTheShells` alike.
- `uim/src/abi.zig` and `uim/src/header.zig`: `Event.answers`, `Rejected` without its message,
  the return of each message function and of the typed ones the header writes.
- `uim/src/runtime.zig`, `uim/src/sim.zig` and `uim/src/message_log.zig`: nothing.
- `uim/test/host_test.zig`: messages sent from several threads get numbers in the order their
  events answer them; an event of each sender and of each kind of message names it with its id; a
  message the C ABI can't read is refused under its number; a dropped message's number is passed
  over by the next event. `uim/test/typed_test.zig` reads `answers` through the C header.
- `uim/docs/architecture.md`, sections 6.2 to 6.5, say it, with the header's common part.
- In GitDesk, the test shells and `test/sandbox.zig` as above, and `shells/macos/` reads the
  message of a refusal from `answers`.
- TODO.md's entry "A shell can't tell what led to a `shown` event" goes.

Open for the user:

- `sender` in each event. A shell could tell its own messages by the numbers it was returned, and
  a runner's from an executor's by the kind of message for the most part, but not a shell's run's
  `post` from a runner's, nor a shell's `resolve` from an executor's. I recommend `sender`.
- The log stays as it is. A line could hold the number its message had, so a shell's own trace
  and a report name the same messages: the runtime would be handed the number with each message,
  and the format of a log would change. I recommend not, until a report needs it.
- `Run.post` and `Run.start` return the number too, so a runner can wait on what it posted as a
  shell can. I recommend it: it costs the return value.
- The names: `answers`, `app_answers`, `app_sender` and its three cases.
- 0 for a message dropped before `app_start`, in place of a number.

Unproven, and tried first: a scratch Swift file that calls a C function returning a `uint64_t`, and
a `static inline` one, as statements type-checks with no warning (`swiftc -typecheck`), so the
macOS shell compiles with the results left. The build is to show that the numbers come in the order
of the events across threads; that an action, an edit and a notification each lead to an event
that answers them while a view is open; and that GitDesk's `test/abi_test.zig` passes with the
minute routed to a runner of the test's own that posts it between each pair of the test's messages.
