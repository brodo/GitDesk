# A shell turns recording on before start, and fetches the log as text

A bug report from an app a shell drives needs the log of its session
([ADR 0072](0072-the-runtime-tells-a-recorder-each-message-and-a-log-replays-them.md)). The C ABI
makes the runtime inside `<p>_create`, so only the C ABI can set its recorder, and the shell
has to say whether to record and get the text out. The runtime tells its recorder on the core
thread, while a shell asks from its UI thread, and the moment it most wants the log is when it
handles a `failed` event, inside the event callback.

- **`<p>_record(core)` turns recording on, before `<p>_start`.** The core then keeps a
  `uim.MessageLog(M)` of every message its runtime receives from there on. After `<p>_start` it
  is ignored: a log replays a session from its start. A core the shell doesn't ask keeps none,
  and its messages cost one atomic load each.
- **The C ABI is the runtime's recorder from `<p>_create` on.** It sets the recorder before the
  host's core thread starts, so no thread ever sees the field change; the recorder adds to the
  log only once `<p>_record` set an atomic flag. A message a timer starts before `<p>_start` is
  recorded or not as it comes before or after `<p>_record`; the runtime refuses it either way,
  and a replay refuses it too.
- **`<p>_recorded(core)` hands the shell the text.** It returns a `<p>_log`, `{text, text_len}`,
  the JSON of `MessageLog(M).format`, which `MessageLog(M).read` reads, zero-terminated, or
  `NULL` without `<p>_record`. It holds the messages the runtime received so far: inside an
  event callback, the one of that event too; a message still queued is not in it.
- **A mutex guards the log, not the core thread.** The recorder adds to the log under it on the
  core thread, and `<p>_recorded` writes the text under it on the caller's thread. So it may be
  called from any thread, also from inside a callback, and waits at most for one message to be
  added or one text to be written.
- **The shell owns the text,** as it owns an event: one allocation, given back with
  `<p>_release_log` from any thread, also after `<p>_destroy`. Where it goes, a file, a report
  or the clipboard, is the shell's choice.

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
  a message that only the C ABI uses, and still need a lock for the reading.
- **Always record.** The log grows for as long as the app runs, in every app that never files a
  report.
- **Turn recording on in the middle of a session.** The log would lack `start` and the messages
  that made the state, and a replay could not reach it.
- **Write the log to a file the core names.** The core reads nothing of the process and does
  no IO of its own; where a report goes is the shell's.

## Consequences

- `uim/src/abi.zig`: `Log`, `record`, `recorded` and `release_log`, in `function_names`; the
  `Core` holds the log, its mutex and the flag, and frees the log in `destroy`.
- `uim/src/header.zig`: `<p>_log`, `<p>_record`, `<p>_recorded` and `<p>_release_log`.
- The C ABI's layer imports the message log's (`uim/test/layers_test.zig`).
- `uim/test/host_test.zig` records a session through the C functions, with an executor's
  effect, shell effects, a notification and a refused message, fetches the log while it runs
  and from inside the callback of `finished`, reads it with `MessageLog(M).read`, replays it on
  a fresh runtime, which records the same text, and compares what the app core was handed and
  the revision. `<p>_record` after `<p>_start` records nothing. The shells in C and C++ of
  `uim/test/header/` call the three functions.
- A project exports the functions with the others and needs no setting: the shell decides
  whether to record, for example from a debug option of its own.
