# The macOS shell records to a file, and a tool replays a log on the app core

The tool replays a log once through, with `MessageLog(M).replaying`, which says how each
message ended ([ADR 0135](0135-a-replay-says-how-each-message-ended.md)). The rest stands.

A shell turns recording on with `gd_record` and fetches the log with `gd_recorded`
([ADR 0074](0074-a-shell-turns-recording-on-before-start-and-fetches-the-log-as-text.md)); where
the log goes is the shell's choice. A log holds every message the runtime received, the outcome
of each effect among them, and replays on a fresh runtime without running an effect
([ADR 0072](0072-the-runtime-tells-a-recorder-each-message-and-a-log-replays-them.md)). A report
needs both ends: a shell that writes the log, and a tool that replays it.

- **`GITDESK_RECORD` names the file.** When it is set and not empty, the bridge calls
  `gd_record` right after `gd_create`, before `gd_start`, and when the app quits it fetches the
  log with `gd_recorded`, writes its text to the file, gives it back with `gd_release_log` and
  then destroys the core. The core is told nothing of the file. A file that can't be written is
  reported on the standard error, and the app quits all the same. It is a variable of the
  environment, as `GITDESK_STATE_DIR` and `GITDESK_UI_SCRIPT` are: an option for a test or a run
  during development, which `shells/macos/smoke.sh` sets for its first session.
- **`zig build replay -- <log file>` replays a log on the app core alone.** The tool
  (`tools/replay.zig`) reads the log with `MessageLog(M).read` and hands each message, one at a
  time, to a fresh `uim.Runtime(M)` on a fresh `App`, with `MessageLog(M).replay`. It runs no
  effect, so it needs no git, no repository and no folder of the app's state, and passes no
  settings: the core's settings name only what the executors use, and the app core is made from
  none. It prints how many messages it replayed and how many were refused, the first refused one
  with its reason and its text in the log, the event the last message led to, why the machine
  broke if it did, the views that are open, the revision and the call the machine waits for. A
  file that can't be read or holds no log of GitDesk's machine ends it with exit code 1.

## Considered options

- **Replaying against the real executors in a folder the user names.** The log holds how each
  effect ended; running the effects again against another repository gives other outcomes, and
  the replay would follow another course than the session it reproduces.
- **Replaying against the fake git of the simulation's world** (`test/gitdesk_world.zig`). The
  world answers effects from a repository of its own, not from what the session saw, and a
  replay hands no effect to anything: the log already answers each.
- **A menu item or a key that saves the log.** It is a control the user sees, with words of its
  own, for what is a developer's option; a shell that offers one can still add it, fetching the
  log with `gd_recorded` at any time.
- **Writing the log after every message.** The shell would copy a log that grows with the
  session on every event; it is written once, when the app quits.
- **Replaying the whole log with one call of `replay`.** It returns the event of the last
  message only, and the first refused message is what a report most often points to.

## Consequences

- `shells/macos/Sources/GitDesk/Bridge.swift` reads `GITDESK_RECORD`, records and writes the log
  in `destroy`. A session that ends without quitting, such as a UI script that fails, or a crash,
  writes no log.
- `shells/macos/smoke.sh` records its first session and checks that the log is there and begins
  with `start`.
- `build.zig` has the step `replay` and the module of the tool; `test/replay_test.zig` records a
  session through the C functions against a real repository, with a refused message, and
  replays it to the same view at the same revision, with the diff the session showed.
- A replay differs from its session where the log says too little: the settings, the model
  before `start`, a core made otherwise. The replay does not detect it.
