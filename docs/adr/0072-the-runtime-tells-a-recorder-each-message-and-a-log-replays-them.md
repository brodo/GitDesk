# The runtime tells a recorder each message, and a log replays them

A log also replays a message at a time and says how each ended
([ADR 0135](0135-a-replay-says-how-each-message-ended.md)). It is lines, handed out as each
message is done, after a first line that names the machine and holds the settings, and each
message has a check of what it led to
([ADR 0160](0160-a-log-is-handed-out-line-by-line-and-says-what-it-was-recorded-on.md)). The
rest stands.

The runtime plus an app core is a deterministic function of the messages it receives. A bug
report needs that list: what the user did, how each effect ended, what came from outside, in
the order the core took them. A shell, a host and a simulator each drive the runtime, and the
messages reach it through different doors: the C ABI copies a C struct into a message, the host
queues it and drops an outcome nobody waits for, the simulator calls the runtime itself.

- **The runtime tells a recorder.** `Runtime(M).recorder` is optional, as `probe` is, and a
  host and the simulator leave it unset; the C ABI sets it when the shell asks it to record
  ([ADR 0074](0074-a-shell-turns-recording-on-before-start-and-fetches-the-log-as-text.md)).
  Each message function tells it of the
  message with its data before it handles it: `Runtime(M).Input`, one case per function
  (`start`, `send`, `edit`, `resolve`, `progress`, `cancel`, `notify`, `start_task`,
  `refresh`, `refuse`), and of what the message led to once it is handled. What a driver
  dropped never reached the runtime, and is not recorded;
  what the runtime refused is, since a refused edit still counts in its form's `edits`.
- **Queries are not messages.** `slice`, `state`, `availableActions` and the others call only
  the reading hooks, which change nothing, so a log leaves them out.
- **A log writes what it is told.** `uim.MessageLog(M)` is a recorder: it writes each input to
  the writer it is given while the runtime's data, which is the driver's and lives only through
  the message, is valid, and keeps nothing.
- **A message is JSON.** Each message an object of one field named for its case, a name of the
  machine a string, an absent value `null`: the encoding `std.json.Stringify` gives the
  machine's Zig types. The reader reads it back on the machine's types; a type of which there
  is no value, such as the tasks of a machine without tasks, reads as no value, which
  `std.json`'s own parser does not compile for.
- **A replay hands each message to the function that received it.** It calls them in
  order on a fresh runtime, on an app core made as the recorded one was, and takes the effects
  each asked for, as a driver does. It runs no effect: the log holds how each ended, under the
  call ids the replay hands out again.

## Considered options

- **Record in the host.** A session driven by the simulator, a test or another driver would go
  unrecorded, and the host would record what it queued, not what the runtime took.
- **Record in the C ABI, as the C structs a shell passed.** The same messages come from Zig
  drivers, and a replay would need the C ABI to read them.
- **Record the events in full, and compare them on replay.** A log would hold every view model
  the session showed; a hash of them says as much to a replay (ADR 0160).
- **Run the effects again on replay.** The effects are IO; their outcomes in the log are what
  the session saw, which is what a report needs.
- **`std.json.parseFromSlice` on the input type.** It does not compile for a machine without
  effects, tasks or notifications, whose unions and enums have no cases.

## Consequences

- `uim/src/runtime.zig`: `Input`, `Recorder` and the field `recorder`, told at the top of each
  message function and after it.
- `uim/src/message_log.zig`: `MessageLog(M)` with `recorder`, and its `Reader`, which reads a
  log and replays it; `uim.MessageLog` in `root.zig`, and a layer of its own in
  `test/layers_test.zig`.
- `uim/test/message_log_test.zig` records sessions the simulator drives, with every kind of
  message, one a test drives by hand with refused messages and error data, and one a host
  drives on its core thread; it reads each log back, replays it on a fresh core, which
  records the same log again, and compares the state, the edits, what the app core's
  hooks were handed and the view shown.
- The log holds no state of the app core before `start`: a replay makes its core from the
  settings the first line of the log holds (ADR 0160).
- A shell that drives its core through the C ABI turns recording on with `<p>_record`, which
  hands it each line of the log
  ([ADR 0074](0074-a-shell-turns-recording-on-before-start-and-fetches-the-log-as-text.md)).
