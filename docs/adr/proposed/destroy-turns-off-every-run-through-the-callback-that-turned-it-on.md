# Destroy turns off every run through the callback that turned it on

A run of a source without a route is the shell's
([ADR 0156](../0156-the-machine-names-its-sources-and-the-host-runs-them.md)): the host hands it
to `onRun` as the runtime turns it on and off, and the C ABI to `on_run`, an `app_run` with `on`
1 or 0, on the core thread (`Host.switchRun` in `uim/src/host.zig`, `Abi.onRun` in
`uim/src/abi.zig`). The shell runs it from on to off.

While the core lives, a shell is told of every run turned off:

- **By a message.** After each message the runtime turns the runs on and off as the machine
  stands (`Runtime.after`, `updateSources` in `uim/src/runtime.zig`). The host passes each run
  turned off on before the event of the message (`Host.emit`: `takeSources`, then `onEvent`).
- **By a quit and a failure.** A run is on only while the session runs (`updateSources` reads
  `status == .running`), so the quit message turns every run off, whether the quit finishes at
  once or waits for its calls
  ([ADR 0200](../0200-a-quit-waits-for-the-calls-that-run-and-says-what-it-waits-for.md)), and
  so does the message the runtime fails at. The shell hears each off before the event that
  says `quitting`, `finished` or `failed`: `uim/test/typed_test.zig`, "a shell runs the sources
  without a route", reads `run Tick off 2` before `finished`.
- **A run that ends by itself** is the shell's own word (`end_run`), and nothing is turned off.

At `destroy`, nothing tells the shell. `Host.destroy` (`shutDown`) queues the host's stop after
the messages queued so far and waits for the core thread to handle them; it then cancels every
job, sets every run of a runner off and tells its runner (`RunWork.turnOff` over `host.runs`),
and waits for the threads. A run of the shell's that the runtime holds as on is not passed to
`onRun`: the runtime is destroyed with it on. And a message handled during `destroy` may turn a
run on: the shell hears `on` on the core thread while its own thread waits in `app_destroy`, and
never hears `off`.

So a session the shell ends without a quit leaves its runs to the shell: a machine with no
action that quits ends no other way, nor does a test, nor a shell that ends at once. The shell
keeps its own table of the runs it was told are on, takes into it the ones turned on while
`destroy` runs, and stops them all once `destroy` returns, beside the runner's runs, which the
host turns off. GitDesk's macOS shell runs no source (`Bridge.start` passes `nil` for `on_run`),
and the hosted session's `onRun` does nothing (`Session.onRun` in `uim/src/sim.zig`): no shell
of this repository is hit; every shell of a machine with a source of its own is.

## Decision

- **`destroy` turns off every run that is on, through the callback that turned it on.** The
  core thread, handling the host's stop, takes the runs the runtime holds as on
  (`Runtime.runsOn`) and passes each as turned off the way the runs a message switched go
  (`switchRun`): a runner's run is set off and its runner told, as now, and a shell's goes to
  `onRun`, in C to `on_run` with `on` 0. A run a message handled during `destroy` turned on is
  among them. `destroy` then waits for the runners and returns; no callback runs after it.
- **Every run a shell is told is on, it is told once is off,** before `app_destroy` returns:
  by a message, at a quit or a failure, or at `destroy`, unless it ended by itself. A shell
  stops a run when it is told and at no other time, and keeps no table of its runs for
  `destroy`.
- **An off at `destroy` answers no message and leads to no event.** It comes after the event
  of the last message handled. The log holds nothing of it, as it holds no run turned off: a
  replay runs no source. A message a shell sends from `on_run` during `destroy` is dropped with
  no event, as the host drops what is queued after its stop.
- **The runtime is not told.** It holds the runs as on until it is destroyed, right after;
  the host is what ends the session's threads, and the runs with them.
- **The C header says it.** No declaration changes. The comment of `app_destroy` reads:

  ```c
  /* Handles the messages queued so far, then turns off every run of the shell's that is on,
   * through on_run on the core thread, stops every thread and frees the core. No callback runs
   * after it returns. Not from inside a callback. The events, effects and windows the shell
   * holds stay valid. */
  void app_destroy(app_core *core);
  ```

  and that of `app_run_fn`:

  ```c
  /* Receives a run of a source of the shell's turned on or off, on the core thread. A run
   * turned on is turned off once, by the time app_destroy returns, unless the shell ended it
   * with app_end_run. One turned off in app_destroy comes after the last event; a message
   * sent for it then is dropped. */
  typedef void (*app_run_fn)(void *ctx, const app_run *run);
  ```

## Considered options

- **The header says that `destroy` ends every run, and the shell stops its own.** Each shell
  keeps a table of the runs on, which the runtime keeps already, and must take into it a run
  turned on on the core thread while its own thread waits in `app_destroy`. A runner's run
  would be turned off by the host and a shell's by the shell: two ways for a run to end.
- **A shell quits before it destroys,** and `destroy` of a session that runs is refused or
  asserted. A machine with no action that quits could not be ended, nor a test that drops a
  core, nor a shell the platform ends at once.
- **A finished quit turns the runs off.** The quit message does already, before its calls end;
  the case left is the session that no quit ended.
- **The runtime turns its runs off at a close,** a function that finishes the session without a
  message. The runtime's state follows its messages, which a log replays; a change that no
  message makes would be one no log holds, for a runtime freed right after.
- **An event at `destroy` that lists the runs turned off.** Two ways to tell a shell that a run
  is off, of which one is read by the code that draws.
- **The offs on the thread that calls `destroy`,** after the core thread ended, so that a shell
  stops each run where it waits. Every callback runs on the core thread (§6.3 of the library's
  architecture); one that runs elsewhere at one moment is a rule a shell would get wrong.

## Consequences

- To undo: the host stops passing the shell's runs to `onRun` at `destroy`, and the two
  comments of the header go back. No declaration of the header, no log, no setting a shell
  passes and nothing a world of the simulator implements changes, but a shell written to it
  stops its runs at their off alone, and would leak them and post to a freed core: hard to
  undo, as it changes what the C header promises every shell.
- `uim/src/host.zig`: handling the stop, the core thread passes each run the runtime holds as
  on to `switchRun` as off; `shutDown` turns off no run by itself; `destroy`, `Options.onRun`
  and the module's comment say so. `uim/src/abi.zig`: the comments of `destroy` and `RunFn`.
  `uim/src/header.zig`: the two comments above.
- `uim/test/host_test.zig`: `destroy` of a session that runs passes each run of the shell's to
  `onRun` as off before it returns, after the event of the last message, and a run turned on by
  a message queued before `destroy` is turned on and off; "destroy turns every run off and waits
  for its runner" holds as it is. `uim/test/typed_test.zig`: a shell that destroys without a
  quit hears `on_run` with `on` 0 for each run on, through the header.
- `uim/docs/architecture.md`, §6.4 ("Shell runs", "Shutting down") and §6.5 (the header's
  common part), say it. ADR 0156 says the host turns every run off, the shell's among them,
  before it is destroyed, and links here.
- GitDesk: nothing; the macOS shell runs no source. TODO.md's entry "A shell's runs at
  `destroy`" goes.
