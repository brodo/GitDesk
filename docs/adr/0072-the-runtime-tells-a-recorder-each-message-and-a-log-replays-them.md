# The runtime tells a recorder each message, and a log replays them

A log also replays a message at a time and says how each ended
([ADR 0135](0135-a-replay-says-how-each-message-ended.md)). The rest stands.

The runtime plus an app core is a deterministic function of the messages it receives. A bug
report needs that list: what the user did, how each effect ended, what came from outside, in
the order the core took them. A shell, a host and a simulator each drive the runtime, and the
messages reach it through different doors: the C ABI copies a C struct into a message, the host
queues it and drops an outcome nobody waits for, the simulator calls the runtime itself.

- **The runtime tells a recorder.** `Runtime(M).recorder` is optional, as `probe` is, and a
  host and the simulator leave it unset; the C ABI sets it and records when the shell asks
  ([ADR 0074](0074-a-shell-turns-recording-on-before-start-and-fetches-the-log-as-text.md)).
  Each message function tells it of the
  message with its data before it handles it: `Runtime(M).Input`, one case per function
  (`start`, `send`, `edit`, `resolve`, `progress`, `cancel`, `notify`, `start_task`,
  `refresh`, `refuse`). What a driver dropped never reached the runtime, and is not recorded;
  what the runtime refused is, since a refused edit still counts in its form's `edits`.
- **Queries are not messages.** `slice`, `state`, `availableActions` and the others call only
  the reading hooks, which change nothing, so a log leaves them out.
- **A log keeps copies.** `uim.MessageLog(M)` is a recorder: it copies each input into its
  arena, as the runtime's data is the driver's and lives only through the message.
- **The log is JSON, one message per line.** `{"inputs":[…]}`, each message an object of one
  field named for its case, a name of the machine a string, an absent value `null`: the
  encoding `std.json.Stringify` gives the machine's Zig types. `read` reads it back on the
  machine's types; a type of which there is no value, such as the tasks of a machine without
  tasks, reads as no value, which `std.json`'s own parser does not compile for.
- **A replay hands each message to the function that received it.** `replay` calls them in
  order on a fresh runtime, on an app core made as the recorded one was, and takes the effects
  each asked for, as a driver does. It runs no effect: the log holds how each ended, under the
  call ids the replay hands out again.

## Considered options

- **Record in the host.** A session driven by the simulator, a test or another driver would go
  unrecorded, and the host would record what it queued, not what the runtime took.
- **Record in the C ABI, as the C structs a shell passed.** The same messages come from Zig
  drivers, and a replay would need the C ABI to read them.
- **Record the events too, and check them on replay.** The events are a function of the
  messages; a test compares the views and the state it cares about, after the replay.
- **Run the effects again on replay.** The effects are IO; their outcomes in the log are what
  the session saw, which is what a report needs.
- **`std.json.parseFromSlice` on the input type.** It does not compile for a machine without
  effects, tasks or notifications, whose unions and enums have no cases.

## Consequences

- `uim/src/runtime.zig`: `Input`, `Recorder` and the field `recorder`, told at the top of each
  message function.
- `uim/src/message_log.zig`: `MessageLog(M)` with `recorder`, `add`, `format`, `read` and
  `replay`; `uim.MessageLog` in `root.zig`, and a layer of its own in `test/layers_test.zig`.
- `uim/test/message_log_test.zig` records sessions the simulator drives, with every kind of
  message, one a test drives by hand with refused messages and error data, and one a host
  drives on its core thread; it writes each log, reads it back, replays it on a fresh core,
  which records the same log again, and compares the state, the edits, what the app core's
  hooks were handed and the view shown.
- The log holds no settings and no state of the app core before `start`: a replay makes its
  core as the recorded one was made.
- A shell that drives its core through the C ABI turns recording on with `<p>_record` and
  fetches the text with `<p>_recorded`
  ([ADR 0074](0074-a-shell-turns-recording-on-before-start-and-fetches-the-log-as-text.md)).
