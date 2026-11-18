# A log is handed out line by line, and says what it was recorded on

A log holds the messages a runtime received, and a replay hands them to a fresh one
([ADR 0072](0072-the-runtime-tells-a-recorder-each-message-and-a-log-replays-them.md)). The
core keeps it in memory until a shell fetches the text
([ADR 0074](0074-a-shell-turns-recording-on-before-start-and-fetches-the-log-as-text.md)), so a
session that crashes leaves none. It holds neither the settings nor which machine it is of, so
a replay on a core made otherwise takes another course, and nothing says so, nor where.

- **A log is lines.** Each is one JSON object, ended by a newline: the first says what the
  session was recorded on, each one after it is a message. A text cut off in a line reads up to
  the last whole one.
- **The first line names the machine and holds the settings.** `M.digest` is a hash of the
  compiled machine, of its names, types and tables, made when it is compiled. The settings are
  the project's, as JSON. An app core is made from its settings alone, so the two say how the
  core of the session was made.
- **A message's line holds a check of what it led to**: a hash of the events the runtime gave
  for it, and of the effects and the runs of sources it asked for.
- **The recorder hands out each line as its message is done.** `MessageLog(M)` writes to an
  `Io.Writer` it is given, a line at a time, and keeps nothing; a driver that wants the
  messages in memory gives it a writer into memory.
- **The C ABI hands the shell each line.** `<p>_record(core, on_line, ctx)`, before
  `<p>_start`, names a function that is called with each line, on the core thread, the first
  line from `<p>_start`. The text is the core's and lasts for the call. Where it goes is the
  shell's: a file it appends to has every message but the one that crashed.
- **A replay refuses a log of another machine**, by the digest, before a message, and is
  handed the settings to make its core with. After each message it compares the check, and
  stops at the first that differs, with its place and which of the three differed.
- **A float without a JSON is a string**: `"NaN"`, `"Infinity"` and `"-Infinity"`, written and
  read back.

## Considered options

- **The text fetched when the shell asks**, from a log the core keeps. A crash takes it, and a
  log kept for a whole session grows with it.
- **The core writes the file.** The core does no IO of its own, and where a report goes is the
  shell's.
- **Always record.** A shell that keeps no log would be called for each message.
- **The events in the log**, in full. A log of a session would hold every view model it
  showed; a hash says as much to a replay.
- **A check now and then**, every hundred messages. A replay would say that it differs, and
  not at which message.
- **The app core's model in the first line.** An app core is made from its settings; one that
  is not has no log that replays, whatever the line holds.
- **One JSON document**, an array of messages. One cut off is no JSON, and a reader has to
  hold all of it.
- **A replay that goes on after a difference**, and lists them all. Every message after the
  first is another course.

## Consequences

- To undo: hard. The format of a log and the functions a shell records with change again, in
  the header, each shell and the replay tool, and every log recorded since reads as nothing.
- `<p>_recorded`, `<p>_release_log` and `<p>_log` are gone, and the core's log, its mutex and
  its flag with them. A shell that wants the text while it runs keeps the lines it was handed.
- `uim/docs/architecture.md` says the form of a log and how a replay compares, and ADR 0072
  and ADR 0074 are brought in line by the change that builds this.
- A project's settings have a JSON, both ways. A setting that must not be in a report is the
  project's to leave out of its JSON.
- Recording costs a hash of the events of each message, and a session that does not record
  costs what it did.
- A log recorded before a change to the machine does not replay after it. A tool that replays
  says which digest the log has and which the machine.
- In GitDesk the macOS shell appends each line to its file as it is handed it
  ([ADR 0080](0080-the-macos-shell-records-to-a-file-and-a-tool-replays-a-log-on-the-app-core.md)),
  and the tool that replays makes the core from the log's settings.
