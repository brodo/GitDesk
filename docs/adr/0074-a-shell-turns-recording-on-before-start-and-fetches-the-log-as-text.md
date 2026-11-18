# A shell turns recording on before start, and fetches the log as text

The shell is handed the log a line at a time, as each message is done, through a function it
names with `<p>_record`
([ADR 0160](0160-a-log-is-handed-out-line-by-line-and-says-what-it-was-recorded-on.md)). The
rest stands.

A bug report from an app a shell drives needs the log of its session
([ADR 0072](0072-the-runtime-tells-a-recorder-each-message-and-a-log-replays-them.md)). The C ABI
makes the runtime inside `<p>_create`, so only the C ABI can set its recorder, and the shell
has to say whether to record and get the text out. The runtime tells its recorder on the core
thread, and the moment a shell most wants the log is when the core crashed, or when it handles
a `failed` event, inside the event callback.

- **`<p>_record(core, on_line, ctx)` turns recording on, before `<p>_start`.** It is called
  from the thread that calls `<p>_start`. The core then writes a `uim.MessageLog(M)` of every
  message its runtime receives from there on. After `<p>_start`, and a second time, it is
  ignored: a log replays a session from its start. A core the shell doesn't ask has no
  recorder, and its messages cost what they cost without one.
- **The C ABI sets the runtime's recorder in `<p>_record`.** No message reaches the runtime
  before `<p>_start`: a message function returns at once before it, and `<p>_start` queues the
  first message, through the core thread's mailbox, after the recorder is set. So the core
  thread sees the recorder it set.
- **`on_line` hands the shell each line, on the core thread.** The first line, which names the
  machine and holds the settings, comes with the message of `start`, and each one after as its
  message is done, before the event it led to: inside an event callback, the line of that
  event's message has come. A line is `len` bytes of JSON without its newline, and a zero byte
  after them.
- **The line is the core's, for the call.** It lasts until `on_line` returns, and the shell
  copies what it keeps. Where it goes, a file, a report or the clipboard, is the shell's
  choice.

## Considered options

- **A field of the project's settings, read by a hook of the project.** Every project would
  declare one, and the library can't add a field to a project's settings type.
- **A second argument of `<p>_create`, or a second create function.** `<p>_create` takes the
  settings and nothing else
  ([ADR 0056](0056-a-core-has-no-environment-and-its-settings-name-what-it-uses.md)), and every
  shell would change for a choice most of them leave off; each further option would double the
  create functions.
- **Read the log through a message on the core thread, as `<p>_slice` reads a window.** It
  waits for every message queued before it, and from inside a callback it would wait for
  itself, so a shell couldn't fetch the log where it handles `failed`.
- **Set the recorder on the core thread through a message of the host.** The host would carry
  a message that only the C ABI uses.
- **Always record.** A shell that keeps no log would be called for each message.
- **Turn recording on in the middle of a session.** The log would lack `start` and the messages
  that made the state, and a replay could not reach it.
- **Write the log to a file the core names.** The core reads nothing of the process and does
  no IO of its own; where a report goes is the shell's.

## Consequences

- `uim/src/abi.zig`: `LineFn` and `record`, in `function_names`; the `Core` keeps a copy of the
  settings for the first line, and the recording: the shell's function, its context and the
  memory the log writes a line into before it is handed out.
- `uim/src/header.zig`: `<p>_line_fn` and `<p>_record`.
- The C ABI's layer imports the message log's (`uim/test/layers_test.zig`).
- `uim/test/host_test.zig` records a session through the C functions, with an executor's
  effect, shell effects, a notification and a refused message, keeps the lines as a shell
  appends them, reads them with `MessageLog(M).Reader`, replays them on a fresh runtime, which
  writes the same text, and compares what the app core was handed and the revision.
  `<p>_record` after `<p>_start` records nothing. The shells in C and C++ of
  `uim/test/header/` call it with a function of their own.
- A project exports the function with the others and needs no setting: the shell decides
  whether to record, for example from a debug option of its own.
