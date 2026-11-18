# The macOS shell records to a file, and a tool replays a log on the app core

The tool replays a log once through, with `MessageLog(M).Reader.replaying`, which says how each
message ended ([ADR 0135](0135-a-replay-says-how-each-message-ended.md)). The shell appends
each line of the log to its file as the core hands it over, and the tool makes the app core
from the settings the log holds, refuses a log of another machine and says where a replay
takes another course
([ADR 0160](0160-a-log-is-handed-out-line-by-line-and-says-what-it-was-recorded-on.md)). The
rest stands.

A shell turns recording on with `gd_record`, which hands it each line of the log
([ADR 0074](0074-a-shell-turns-recording-on-before-start-and-fetches-the-log-as-text.md)); where
the log goes is the shell's choice. A log holds every message the runtime received, the outcome
of each effect among them, and replays on a fresh runtime without running an effect
([ADR 0072](0072-the-runtime-tells-a-recorder-each-message-and-a-log-replays-them.md)). A report
needs both ends: a shell that writes the log, and a tool that replays it.

- **`GITDESK_RECORD` names the file.** When it is set and not empty, the bridge makes the file
  and calls `gd_record` right after `gd_create`, before `gd_start`, with a function that
  appends each line it is handed, and a newline, to the file, on the core thread. When the app
  quits it destroys the core, then closes the file. The core is told nothing of the file. A
  file that can't be made or written is reported on the standard error, and the app runs on
  without it. It is a variable of the environment, as `GITDESK_STATE_DIR` and
  `GITDESK_UI_SCRIPT` are: an option for a test or a run during development, which
  `shells/macos/smoke.sh` sets for its first session.
- **`zig build replay -- <log file>` replays a log on the app core alone.** The tool
  (`tools/replay.zig`) reads the log with `MessageLog(M).Reader` and hands each message, one at
  a time, to a fresh `uim.Runtime(M)` on a fresh `App` made from the log's settings, with
  `replaying`. It runs no effect, so it needs no git, no repository and no folder of the app's
  state: the core's settings name only what the executors use, and the app core takes none of
  them. It prints the settings of the session, how many messages it replayed and how many were
  refused, the first refused one with its reason and its line in the log, the message whose
  check differed and in which part, a line that was cut off, the event the last message led
  to, why the machine broke if it did, the views that are open, the revision and the call the
  machine waits for. A file that can't be read, holds no log, or holds a log of another
  machine, whose digest it prints beside this machine's, ends it with exit code 1.

## Considered options

- **Replaying against the real executors in a folder the user names.** The log holds how each
  effect ended; running the effects again against another repository gives other outcomes, and
  the replay would follow another course than the session it reproduces.
- **Replaying against the fake git of the simulation's world** (`test/gitdesk_world.zig`). The
  world answers effects from a repository of its own, not from what the session saw, and a
  replay hands no effect to anything: the log already answers each.
- **A menu item or a key that saves the log.** It is a control the user sees, with words of its
  own, for what is a developer's option; a shell that offers one can still add it, from the
  lines it kept.
- **Writing the log when the app quits.** A session that crashes, or ends without quitting,
  would leave none.
- **Replaying the whole log with one call of `replay`.** It returns the last message only, and
  the first refused message is what a report most often points to.

## Consequences

- `shells/macos/Sources/GitDesk/Bridge.swift` reads `GITDESK_RECORD`, records, and appends each
  line to the file in `LogFile`. A session that ends without quitting, such as a UI script that
  fails, or a crash, leaves every line but that of the message it ended in.
- `shells/macos/smoke.sh` records its first session and checks that the log is there, that its
  first line names the machine and that the line after it is `start`.
- `build.zig` has the step `replay` and the module of the tool; `test/replay_test.zig` records a
  session through the C functions against a real repository, with a refused message, and
  replays it to the same view at the same revision, with the diff the session showed, every
  check holding, its settings read back; and it replays a log cut off, a log of another
  machine and one whose check differs.
- A replay differs from its session where the app core differs from the recorded one; the
  check of the message where it first does says so.
