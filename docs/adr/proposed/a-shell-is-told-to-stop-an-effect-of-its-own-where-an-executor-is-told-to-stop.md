# A shell is told to stop an effect of its own where an executor is told to stop

An effect without a route is the shell's. The host hands it to `onEffect` as the message that
asked for it is handled, before that message's event (`Host.dispatch`, called from `Host.emit`
in `uim/src/host.zig`); the C ABI copies it into an `app_effect` of its own, `request_id`,
`step`, `effect_id`, `payload` and `subject`, and passes it to `on_effect` on the core thread
(`Abi.onEffect`, `writeEffect` in `uim/src/abi.zig`). The `app_effect` is the shell's until
`app_release_effect`, from any thread and also after `app_destroy`: it holds nothing of the
core (`releaseEffect`, and the module's comment on memory). The shell reports progress with
`app_progress` and the outcome with `app_resolve` or `app_fail`, under the call's id and the
step (`Abi.progress`, `Abi.resolve`, `Abi.fail`); until then the call waits at that step.

The host tells an executor's job to stop at five moments, through `Work.cancel` and the
executor's `cancel`, and the executor ends at once or runs to its end
([ADR 0200](../0200-a-quit-waits-for-the-calls-that-run-and-says-what-it-waits-for.md)):

- **Its call is cancelled.** `Host.handle`, on `.cancel`, cancels the job where `Runtime.cancel`
  marked the call as cancelling (`uim/src/runtime.zig`).
- **It is asked for in a call marked as cancelling.** `Host.dispatch` starts the job cancelled
  (`Runtime.isCancelling`).
- **Its call is no longer in flight:** a newer call of a concurrent operation replaced it
  (`Runtime.replaceCalls`, which keeps it draining until its outcome), or the session failed.
  After each message, `Host.handle` cancels every job whose call `Runtime.isInFlight` denies.
- **A quit waits.** After each message while the runtime is quitting, the same loop cancels
  every job.
- **`destroy` runs.** `Host.shutDown` cancels every job once the core thread has ended.

A shell is told of none of them. `Host.handle` cancels only what is in `host.jobs`, which holds
the executors' work; `dispatch` hands a shell's effect to `onEffect` and keeps nothing of it.
The shell can read a cancel and a quit from what it draws, `cancelling` of the call's entry in
`running` and `quitting` of a `shown`, but nothing tells it of an effect of a replaced call,
whose entry is gone, nor of one at `destroy`, which has no event. So:

- **A cancel** of a cancellable call that waits for the shell waits until the shell's effect ends
  by itself. `uim/test/host_test.zig` cancels a shell effect only of a call that can't be
  cancelled ("an event names the message it answers": `not_cancellable`).
- **A quit** waits for the shell's effect, as for any call; a picker left open holds it open.
- **What the shell sends after a cancel** is taken as the effect's outcome, as an executor's
  is: a `Cancelled` ends the step as cancelled, a result says it was too late. After a
  replacement it is passed on, as it ends the replaced call's hold on its subject. After the
  call ended, or after a failure, it is dropped as late (`Runtime.isLate`).
- **At `destroy`** the shell hears nothing of the effects it was handed and has not resolved,
  and an effect asked for by a message queued before `destroy` is handed to `on_effect` on the
  core thread while the shell's own thread waits in `app_destroy`. A resolve queued during
  `destroy` is freed unhandled with what is queued after the host's stop (`Host.shutDown`). One
  sent after `app_destroy` returned reaches a freed core: `Abi.destroy` frees the `Core` the
  message functions read. The header does not say that no function but the release ones may be
  called then; it says only that those may.

The header says of an effect only that the shell resolves it: the comments of `app_effect_fn`,
`app_resolve`, `app_fail` and `app_destroy` in `uim/src/header.zig` name no stop.
`uim/test/typed_test.zig` resolves every effect it is handed (`Log.onEffect`), and no test
destroys a core with a shell effect out.

## Decision

- **The host tells the shell to stop an effect of its own where it tells an executor's job to
  stop:** its call is cancelled; it is asked for in a call marked as cancelling, when it is
  handed and then told to stop at once; its call is no longer in flight, replaced or ended by
  a failure; a quit waits; or `destroy` runs. It comes through a callback of its own,
  `Options.onEffectStop` in Zig and `on_effect_stop` in C, on the core thread, with the id of
  the call and the step: what `app_resolve` takes.
- **Each effect handed to the shell is told to stop at most once,** and by the time
  `app_destroy` returns, every one whose outcome the core has not handled has been told. The
  host keeps the shell's effects that are out, by call and step, beside its jobs; one leaves it
  when its outcome is handled, or once it was told to stop and the runtime no longer waits for
  it (`Runtime.awaits`).
- **A stop comes before the event of the message that led to it,** as a run turned off does
  ([ADR 0206](../0206-destroy-turns-off-every-run-through-the-callback-that-turned-it-on.md)).
  One at `destroy` comes after the event of the last message handled, while the core thread
  handles the host's stop: first each shell effect not told yet, then each run on. It answers
  no message, leads to no event, and the log holds nothing of it: a replay has no shell.
- **What stopping means is the shell's,** as it is an executor's: it ends the effect now, such
  as closing a picker or aborting a transfer, or lets it run to its end.
- **While the core lives, the shell still resolves an effect it was told to stop:** with
  `Cancelled` where it stopped it, with its outcome where it was done or could not be stopped.
  The host and the runtime take that outcome as they take it now. A stop may cross an outcome
  already sent; the shell passes over a stop of an effect it has resolved.
- **During `destroy`, what the shell sends is dropped,** from `on_effect_stop` or from any
  thread, with no event: it is queued after the host's stop. **After `app_destroy` returns, the
  shell calls no function with the core but the release ones.** An effect still running then
  is the shell's to end without telling the core; the `app_effect` stays valid until released.
- **A shell that passes no callback is told of no stop,** and runs each effect to its end, as
  every shell does now.
- **The C header says it.** A type is new:

  ```c
  /* Tells the shell to stop the shell effect at `step` of the call `request_id`, on the core
   * thread: its call was cancelled, or was replaced, or the session failed; a quit waits for
   * it; or app_destroy runs. Once for an effect, unless its outcome reached the core first; a
   * stop of an effect the shell has resolved is passed over. What stopping means is the
   * shell's: it ends the effect now or lets it run to its end. While the core lives the shell
   * still resolves it: with Cancelled where it stopped it, else with its outcome. One in
   * app_destroy comes after the last event, and what the shell sends then is dropped. */
  typedef void (*app_effect_stop_fn)(void *ctx, uint64_t request_id, uint32_t step);
  ```

  `app_start` takes it after `on_effect`:

  ```c
  /* Passes the callbacks and their context, and begins the session: the
   * number of its message, as for the messages below. `on_effect` may be
   * NULL: a shell effect then fails as Internal; `on_effect_stop`: the shell
   * then hears of no stop, and runs each effect to its end; and `on_run`: a
   * run of a source of the shell's then posts nothing. A second app_start
   * keeps the callbacks of the first. */
  uint64_t app_start(app_core *core, app_event_fn on_event, app_effect_fn on_effect,
      app_effect_stop_fn on_effect_stop, app_run_fn on_run, void *ctx);
  ```

  The comment of `app_effect_fn` gains "The core tells the shell through on_effect_stop when
  the effect is to stop.", and that of `app_destroy` reads:

  ```c
  /* Handles the messages queued so far, then tells the shell to stop each effect of its own
   * whose outcome it has not handled, through on_effect_stop, and turns off every run of the
   * shell's that is on, through on_run, both on the core thread; stops every thread and frees
   * the core. No callback runs after it returns, and no function but the release ones may be
   * called with the core then. Not from inside a callback. The events, effects and windows the
   * shell holds stay valid. */
  void app_destroy(app_core *core);
  ```

  The intro's "three callbacks" become four: of events, of shell effects, of their stops and of
  runs of the shell's sources.

## Considered options

- **A stop at `destroy` alone,** the gap the session's end leaves. A shell's effect that can be
  stopped, a picker or a transfer, would hold a cancel and a quit until it ended by itself,
  where an executor's is told; and the shell would hear a stop at `destroy` and none at the
  quit that waits for the same effect.
- **The effect callback with a flag,** as a run's on and off share `on_run`. A shell written to
  the header now reads every `app_effect` as one to run, and would run an effect a second time
  at its stop. A run's off is the end of the run; an effect's stop asks, and the shell still
  resolves while the core lives. And each stop would be an allocation of payload and subject
  the shell must release, where the id and the step are what it looks the effect up by.
- **The shell reads its stops from the events:** `cancelling` of an entry of `running`, and
  `quitting`. An effect of a replaced call says so only by its entry's absence, `destroy` has
  no event, and a shell would compare every `shown` with the effects it holds: two ways to say
  that an effect is to stop, one of them read by the code that draws.
- **The header says that `destroy` ends every effect, and the shell stops its own,** keeping a
  table of the effects it was handed and taking into it one handed on the core thread while
  its own thread waits in `app_destroy`. Refused for runs in ADR 0206, for the same reasons.
- **A stop that says why:** a cancel, a replacement, a failure, a quit or `destroy`. An
  executor is not told why (`Job.isCancelled`), and what stopping means does not depend on it.
  What differs at `destroy`, that nothing after it reaches the core, the shell knows: it called
  `app_destroy`.
- **A second stop at `destroy` for an effect told to stop before.** Each effect is told once; a
  shell that let a stopped effect run on knows that it destroys the core.
- **The host fails a stopped shell effect as `Cancelled` itself.** The effect may have done its
  work, a folder moved to the trash, and the call must hear what was done, as it hears an
  executor's result when the cancel came too late.
- **The stops at `destroy` on the thread that calls it,** after the core thread ended. Every
  callback runs on the core thread (§6.3 of the library's architecture).
- **Hand no effect asked for in a call marked as cancelling,** and fail it as `Cancelled`. An
  executor is run with its job cancelled and decides; a shell is handed its effect and told to
  stop, and decides the same way.
- **The callbacks in a struct passed to `app_start`,** so that a callback added later changes no
  signature. A change of every shell's start on its own account, which no callback here needs.

## Consequences

- To undo: the host stops telling the shell, `app_effect_stop_fn` leaves the header and
  `app_start` loses its parameter, and the comments of `app_effect_fn` and `app_destroy` go
  back. Hard to undo: it changes the C header, a declaration and what it promises, and every
  shell's call of `app_start` with it. No log, no setting a shell passes and nothing a world
  of the simulator implements changes: the hosted session of `uim/src/sim.zig` routes every
  effect to an executor of its own.
- `uim/src/host.zig`: `Options.onEffectStop`, called with the id and the step; a table of the
  shell's effects that are out, which `dispatch` adds to and which leave it as above; the stops
  where `handle` cancels jobs, before the event of the message, and at the host's stop, beside
  `turnOffAll`; the module's comment, `Options.onEffect` and `destroy` say so.
  `uim/src/abi.zig`: `EffectStopFn`, `Abi.start` and `Callbacks` with `on_effect_stop`, the
  host's `onEffectStop`, and the comments of `EffectFn`, `start` and `destroy`.
  `uim/src/header.zig`: the type, `app_start`, and the comments above.
- `uim/test/host_test.zig`: a shell effect of a cancellable call is told to stop once at its
  cancel, before the event that says it is cancelling, and a `Cancelled` from the shell then
  ends the step as cancelled; one asked for in a call marked as cancelling is handed and told
  to stop; one of a replaced call is told, and its outcome passed on; at a quit that waits it
  is told, and the session finishes at its resolve; at a failure it is told before `failed`;
  at `destroy` each one not resolved is told after the last event, one handed during
  `destroy` among them, none twice and none resolved before, and a resolve sent from the stop
  is dropped. `uim/test/typed_test.zig`: through the header, `on_effect_stop` at a cancel and
  at `destroy`. Every call of `start` in `uim/test/` gains the parameter.
- `uim/docs/architecture.md`: §6.4 ("Shell effects", "Quitting", "Shutting down") and §6.5,
  the header's common part, say it.
- GitDesk: `test/abi_test.zig`, `test/replay_test.zig` and `test/gitdesk_machine_test.zig` pass
  NULL in their calls of `gd_start`. The macOS shell runs three effects
  (`shells/macos/Sources/GitDesk/Effects.swift`): `Clipboard.Copy` and `External.Open` of a
  file manager or a default program end within `Effects.run`; `External.Open` of an editor,
  git's config or a terminal ends in the completion of `NSWorkspace.open`, and `Folder.Trash`
  on a global queue, each then resolved on the main thread. None of their operations
  (`Op.OpenExternal`, `Op.OpenConflictExternally`, `Op.CopyToClipboard`,
  `Op.RemoveRepository` in `src/machine.zig`) can be cancelled or replaced, and none of the
  platform's calls can be stopped, so the shell runs each to its end and passes NULL to
  `gd_start` (`Core.start` in `Bridge.swift`). It destroys the core at `finished`, when a quit
  has waited for every call, and at `failed` and in `applicationWillTerminate`, when an effect
  may still be waiting for the main thread in `Core.waiting` or running in a completion.
  For the header's "no function but the release ones" after `app_destroy`, `Core.deliver`
  drops an effect once the core is destroyed, and `Core.finish` and `Core.fail` send nothing
  then; all three run on the main thread, as `Core.destroy` does.
- TODO.md's entry "A shell's effects at `destroy`" goes.
