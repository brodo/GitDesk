# The log of a session and its replay

A runtime with an app core is a deterministic function of the messages it receives, so the list
of them is what a bug report needs and what a simulated session is replayed from. This ADR
holds how that list is recorded, its format on disk, how a shell gets it through the C ABI, and
what a message has to carry, and must not carry, for a replay to take the course of the
session. GitDesk is the example: its macOS shell appends the log to a file, and a tool replays
it on the app core.

## Decision

### Recording and replaying

- **The runtime tells a recorder each message.** `Runtime(M).recorder` is optional. Each message
  function tells it of the message with its data before it handles it, a `Runtime(M).Input` with
  one case per function, and of what the message led to once it is handled, a `Runtime(M).Led`.
  A shell, a host, a test and the simulator reach the runtime through different doors, and only
  the runtime sees what it took, in the order it took it: a host would record what it queued,
  and the C ABI the C structs of one kind of driver.
- **Refused messages are recorded, and queries and what a driver dropped are not.** A refused
  edit still counts in its form, so it is part of the course. A query calls only the reading
  hooks and changes nothing, and what a driver dropped never reached the runtime.
- **A replay hands each message to the function that received it, on a fresh runtime, and runs
  no effect and no source.** The log holds how each effect ended and what each run of a source
  posted, under the window ids, call ids, steps and run ids the replay hands out again. Effects
  are IO, and their outcomes in the log are what the session saw.
- **A runtime without a recorder costs what it costs without a log.** A host sets none; nothing
  is always recorded.

### The format on disk

- **A log is lines of JSON, each ended by a newline.** `uim.MessageLog(M)` writes each line to
  the `std.Io.Writer` it is given as its message is done, and keeps nothing. A session that
  crashes leaves every line but the one it crashed in, a text cut off in a line reads up to the
  last whole one, and a log does not grow in memory with its session. One JSON document, or a
  text fetched on request from a log the core keeps, has none of the three.
- **The first line says what the session was recorded on: `M.digest` and the settings.** The
  digest is a hash, made when the machine is compiled, of its names, types and tables. An app
  core is made from its settings alone, so the two say how the core of the session was made. A
  replay refuses a log of another machine before any message, and makes its core from the
  log's settings. So a project's settings have a JSON both ways, and a setting that must not
  be in a report is the project's to leave out of it.
- **Each line after it is one message with a check of what it led to.** The message is in the
  encoding `std.json.Stringify` gives the machine's Zig types, read back on those types. The
  check is three hashes: of the event, of the effects asked for, and of the runs of sources
  turned on and off. A replay compares it after each message and stops at the first that
  differs, saying its place and which part differed. Events in full would put every view model
  a session showed in its log, and a check now and then would not say at which message.
- **A line with a member the reader doesn't know, or without one it needs, is refused.** A log
  of another format reads as none, and not as another session.
- **A float without a JSON number is the string `"NaN"`, `"Infinity"` or `"-Infinity"`.**

### Through the C ABI

- **`<p>_record(core, on_line, ctx)` turns recording on, before `<p>_start`, and is ignored
  after it.** A log replays a session from its start, so one begun in the middle replays to
  nothing. The shell decides whether to record: `<p>_create` takes the settings and nothing
  else, and the library can't add a field to a project's settings
  ([ADR 0232](0232-the-c-abi-and-the-header.md)).
- **`on_line` is handed each line on the core thread**, the first with the message of `start`
  and each one after before the event its message led to. The line is `len` bytes of JSON
  without its newline and a zero byte after them, the core's until `on_line` returns. So inside
  an event callback, where a shell handles `failed`, the line of that event's message has come.
- **Where the log goes is the shell's.** The core does no IO of its own and names no file
  ([ADR 0228](0228-the-core-is-pure-and-executors-do-its-io.md)).

### What a message carries

- **Each effect a call asks for has a number, its step, and every answer to it names the
  step** beside the id of the call: a result, a failure and a progress report, in Zig, in the C
  functions and in the log; the event that hands the effect out carries it, and an executor's
  job carries it for the executor. The runtime takes an answer for the step the call waits at,
  refuses one for a step the call has left as `stale`, and one for a step not reached as
  `unknown_request`. Without it a late answer is taken for the same effect asked for again. An
  id of its own per effect would have a result name one id and a cancel another; a cancel names
  the call, whatever step it is at.
- **A message carries no time.** The runtime has none, a hook is handed none and a line of the
  log has none. A time on every message is carried by every driver, hook, log and exploration,
  also for an app that words no time.
- **A source posts the time.** A source run by `uim.host.every` posts nothing or a
  `uim.Instant`, milliseconds since the Unix epoch, read from the clock of the host's `Io` as
  it posts, and `uim.Every.at_once` says whether a run posts when it is turned on. The app core
  keeps the time in its model, the log holds it as the data of what was posted, so a replay
  words what the session worded, and an exploration's world says it
  ([ADR 0234](0234-the-simulation-and-what-a-world-implements.md)). The time of one event,
  closer than the interval, is an effect's result. The time posted is a wall clock's and not
  monotonic.
- **The `start` step of a simulated session carries the seed of its world.** `Step.start` is a
  `u64`, handed to the world's optional `begin(seed)` before the runtime starts, and the world
  behaves at random by it and by nothing else. A replay, a shrunk session and a prefix of an
  exploration have steps and no generator, so the source of a world's chances is in the steps.
  What a world implements for it is in
  [ADR 0234](0234-the-simulation-and-what-a-world-implements.md).

## Consequences

- To undo: the format of a log, the functions a shell records with, or the step in an answer
  change in the header, each shell, each executor, each world of the simulator and the replay
  tool, and every log recorded before reads as nothing. Putting a time back on a message
  changes every hook, driver and log.
- A log recorded before a change to the machine does not replay after it: a tool that replays
  says which digest the log has and which the machine.
- Recording costs a hash of what each message led to.
- A text worded by the time is as old as the last time posted, at most the interval.
- A world shrinks best when it works out what an effect does from the seed and the effect's
  request, since what it draws in `execute` moves when a step before it is dropped.
