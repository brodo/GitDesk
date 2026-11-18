# A replay says how each message ended

A replay is a reader's, refuses a log of another machine and stops at the first message whose
check differs, which `Replayed` names
([ADR 0160](0160-a-log-is-handed-out-line-by-line-and-says-what-it-was-recorded-on.md)). The
rest stands.

A replay of a whole log returns the end of its last message
([ADR 0072](0072-the-runtime-tells-a-recorder-each-message-and-a-log-replays-them.md)).
A report most often points to another message: the first one refused, or the one that broke
the machine. A tool that wanted it replayed a log of one message at a time, copying each into a
log of its own, and named what a `failed` event holds by the field of the event, since the
runtime gave it no name.

- **`reader.replaying(rt)` is a replay a message at a time.** It returns a
  `MessageLog(M).Replay`, whose `next()` hands the next message to the runtime, through the
  function that received it, takes the effects it asked for and runs none, and returns a
  `Replayed`: the message's `index` in the log, the `input` as the log holds it, its line, the
  `event` it led to and the part of its check that differs, if one does; null after the last.
  The event is valid as the runtime's events are, until the next message, so the caller copies
  what it keeps. Between two messages the caller may read the runtime.

  ```zig
  var replay = try reader.replaying(rt);
  while (try replay.next()) |replayed| switch (replayed.event) {
      .rejected => |rejected| std.debug.print("{d}: {t}\n", .{ replayed.index, rejected.reason }),
      else => {},
  };
  ```

- **`reader.replay(rt)` stays**, a replay of the whole log on `replaying`, which returns the
  last message it replayed, or null for a log without messages.
- **The types a caller needs have names.** `Runtime(M).Failed` is what a `failed` event holds,
  `uim.runtime.Failed`, beside `Runtime(M).Rejected`; `MessageLog(M)` names `Event`,
  `Rejected`, `Failed`, `Replay` and `Replayed`.

## Considered options

- **A callback for each message**, `replayEach(rt, ctx, onMessage)`. Zig has no closures: what
  the caller keeps goes through a context pointer to a function apart from the code that reads
  it, an error of the caller doesn't reach it with `try`, and stopping early needs a flag. An
  iterator is a loop in the caller's own function.
- **A result for each message**, a list `replay` returns. An event points into the runtime and
  lives until the next message: the list would copy every event, view models and all, which is
  what the tool did, or keep its kind only and lose why a message was refused. The caller knows
  what it keeps.
- **`replay` returns the counts a report gives** (messages, refused, the first refused). It
  decides for every caller what a report says, and changes what `replay` returns for the
  callers that want the last message.
- **Record the events in the log** in full was refused in ADR 0072: a check of a hash of them
  says as much.

## Consequences

- `uim/src/message_log.zig`: `replaying`, `Replay`, `Replayed` and the names; `replay` on
  `replaying`.
- `uim/src/runtime.zig`: `Runtime(M).Failed`.
- `uim/test/message_log_test.zig` replays a log a message at a time, with each message's place,
  its input and the three refused, and checks the names.
- `tools/replay.zig` replays a log once through with `replaying`, copies the first refused
  message and the failure only, and names them with `Log.Rejected` and `Log.Failed`
  ([ADR 0080](0080-the-macos-shell-records-to-a-file-and-a-tool-replays-a-log-on-the-app-core.md)).
