# A simulated run of a source ends by itself now and then

A run of a source ends by itself when its runner returns before it is turned off: with the
error `Run.fail` gave it, `Internal` for any other error of the runner, or none
([ADR 0156](../0156-the-machine-names-its-sources-and-the-host-runs-them.md);
`Host.sourceRoute` and `Run.failed` in `uim/src/host.zig`). The host then sends
`Runtime.endRun(run, error)`, and the shell's `end_run` does the same for a run of its own
(`Host.endRun`). The runtime takes the run off without a word to the driver, hands the app core's
`onSourceEnded` the error, keeps the request off while it is given, and turns it on again once it
is given after a message without it, or the condition holds anew (`endRun` and `turn` in
`uim/src/runtime.zig`; `uim/test/sources_test.zig`, "a run that ends by itself is off, …").

The simulator sends no `end_run`. Its steps are those of `Simulation(M).Step`, and the only one of
a run is `post`, which posts what the world's `post` says, or what an interval posts
(`Simulator.post` in `uim/src/sim.zig`). A session through the host sends what `simulate` sends,
for runs that are all the shell's
([ADR 0201](../0201-a-random-session-runs-through-the-host-with-the-world-on-its-threads.md)). So
`onSourceEnded` is reached by tests that call `endRun` alone, no `Point` says that a run ended,
the path by which an ended request stays off and comes on again is never explored, and a log of a
simulated session holds no `end_run`.

How an effect fails is the model: the world's `execute` may fail it as an executor does, and the
simulator fails a held effect now and then with any error an effect can end with, `Internal` and
`Cancelled` aside, asking the world's `fail` for the data of an error that carries data
(`pickFail`, `World.of`). An executor fails for reasons no world models, and a runner ends for
such reasons too: a folder that can't be watched, a stream that closed.

## Decision

- **The simulator ends a run that is on, now and then, as it fails an effect.** A new step,
  `end`, names the run as `post` does, by its source and its place `k` among the runs of that
  source that are on, and the error it ends with or none. It sends `endRun(run.id, error)`, the
  error with the cause "simulated". The error is one of those `pickFail` draws from, the errors
  `M.reportable` takes but `Cancelled` and `Internal`, or `Internal`, which the host makes of any
  error a runner returns and which ends no operation here; or none. Each, and none, is as likely.
- **A source that `uim.host.every` can run never ends.** The simulator takes such a source for an
  interval, and posts for it without asking the world (`intervalOf`); `every` ends a run only for
  an interval of 0 (`EveryOf` in `uim/src/host.zig`). Which sources end is known at compile time,
  from `checks.everySource`, as `intervalOf` knows it.
- **The world gives the data of an error that carries data, and decides nothing else.** A new
  hook, `ended(arena, comptime source, request: M.SourceRequestOf(source), comptime err:
  M.DataError) !?M.DataOf(err)`, gives the data of `err` a runner of the run would end it with,
  or null where it couldn't end with it now (the run is then not ended). It reads the world and
  changes nothing, and answers the same when its step is replayed, as `fail` does. It is asked
  only for an error of `executor_data_errors`, and is required where the machine has a source
  that ends and such an error, as `fail` is: a world without it there doesn't compile, with an
  error that names one such error. An error without data needs nothing.
- **What the simulator holds of an end.** An end of a run that is on is never rejected; after it
  the run is off, the driver hears no `off` of it, and the world's `post` is not asked for it.
  The runtime's rules for turning it on again are the runtime's, and the simulator checks the
  invariants after the end as after any step.
- **A point, `source_ended: M.Source`**: a run of the source ended by itself. A source that
  `every` can run has none, as a source without a type of request has no `source_twice`. The
  simulator reaches it as it sees the end taken; the runtime's `Way` and probe don't change.
- **How often.** `end` weighs 1 while a run of a source that ends is on. In an exploration it
  weighs 20 more while such a run is on of a source whose point no round reached, as a held effect
  never failed weighs more (`weights`); and the end of a run takes first an error, or none, that
  no run of its source ended with yet, as `pickFail` takes first an error the effect never ended
  with.
- **Replaying.** The step holds its source, `k` and the error, and replays as `post` does: the run
  at `k` among those of its source that are on, and `ended` asked again for the data. The log
  holds the `end_run` as any message; its format has the case already.
- **A session through the host** chooses `end` as `simulate` does, on the core thread, and sends
  it with `Host.endRun`, the way of a shell's run, since every run of a hosted session is the
  shell's. Its answer is `shown` whether the run is still on when the host handles it or a message
  queued before turned it off, which the runtime takes as a race and ignores: the session holds
  that it is never rejected. `ended` runs under the world's lock. The history needs no entry of
  its own: `ended` changes nothing, and the `end_run` message holds the error and its data, which
  `replayHosted` hands to `endRun` as it hands every message (`apply`).

## Considered options

- **The world says when a run ends**, by a third case of `Posted` that `post` returns. Only a
  world that models its runner's failures would end runs, and a point `source_ended` that the
  simulator can't reach by itself would sit in the list of points not reached of every project
  whose world doesn't. An effect is failed by the simulator whether or not the world fails it,
  and a run is the same: the app core must take any end.
- **A hook of the world that decides each end**, asked before every step. A second way of a world
  to say what happens by itself beside `post` and `disturb`, and the same gap where it is left
  out.
- **The machine declares the errors each source ends with.** A field of the format that effects
  don't have: the simulator fails any effect with any error an effect can end with, and the
  machine says nothing of which effect ends with which. A runner's errors are those of the
  executors' code beside it.
- **Ending only with errors without data,** and no hook. A world needs nothing, and an app core
  that reads the data of an error a run ended with is never explored.
- **`fail` gives the data for a run too,** handed a union of an effect's request and a run. One
  hook for one question, but its signature changes for every world that has it, and the request
  of an effect and that of a run share nothing.
- **`ended` optional,** the simulator leaving out the errors with data where a world has none.
  No world is bound, but a gap no compile error shows; `fail` is required for the same reason.
- **Ending an interval too.** `every` never ends one the app core gave a length, and the
  simulator would explore what no runner of the library does. A source that `every` can run and
  a project routes to a runner of its own is posted for as an interval already.
- **A point per source and error.** As many points as sources times errors, most of which an app
  core treats alike; the exploration seeks each error as it seeks each error of an effect,
  without a point.
- **A point for a run on again after it ended.** It is `turn`'s turning on of a request it holds
  no run of, which `source_on` counts, and the runtime forgets an ended request once it is not
  given.

## Consequences

- To undo: `end`, `ended`, the point `source_ended` and their weights go from
  `uim/src/sim.zig`, and a project's list of points that names `source_ended` stops compiling.
  `ended` is required of every world whose machine has a source that ends and an error with data
  an executor fails with: hard to undo, and so put to the user by itself. No header, log format
  or setting a shell passes changes.
- `uim/src/sim.zig`: the step `end`, the choice `end` and its weight, the hook `ended` and its
  compile error, the point `source_ended` in `Point`, `points` and the layout, the record of the
  errors each source ended with in an exploration, and the hosted session's choosing of it.
  `uim/docs/architecture.md`, section 5.1, says it under **Sources**, **The hooks of a world**,
  **Points** and the session through a host.
- `uim/test/`: a test explores a machine with a source that ends, and holds that `onSourceEnded`
  heard each error and none, that the point is reached, and that the request stays off while
  given and is on again after; a hosted session of it ends runs and replays its history. The
  world of `uim/test/sim_test.zig` implements `ended`: the machine `busy` of
  `uim/test/sim_machines.zig` has the source `Lines`, which `every` can't run, and `E.Slow`, an
  error with data an executor fails with. The machine of `uim/test/once_more_test.zig` has
  `Watch`, which ends now, and that of `uim/test/hosted_test.zig` only `Pulse`, an interval.
- The course of a seed changes for every machine with a source that ends.
- TODO.md's entry "No run of an exploration ends by itself" goes.
- GitDesk has three sources (`src/machine.zig`): `Fetch.Due` and `Clock.Minute` are run by
  `uim.host.every` with intervals of five minutes and one (`src/app.zig`, `src/core.zig`), and
  don't end. `Folder.Watch` is run by `src/exec/watcher.zig`, whose `Watcher.run` ends a run with
  `Git.Failed` where it can't watch the folder and returns once the run is off otherwise; the
  simulator ends it with that error and with every other it draws, or none. GitDesk's world
  implements nothing: its one error with data, `Git.TooOld`, is a core error. The app core has no
  `onSourceEnded`, so an end changes no model: the watcher stays off while the same working tree
  is open, and `test/simulation_test.zig` and `test/hosted_simulation_test.zig` find whether an
  invariant of GitDesk's holds while it is. The point `.{ .source_ended = .@"Folder.Watch" }` is
  one the exploration reaches by itself; the lists `never` and `unreached` don't change. What
  GitDesk's app core does when its watcher ends, and whether the fake's `post` should post, for a
  run turned on again, a change made while no run watched (`changed_outside` in
  `test/fake_git/outside.zig`), which the real watcher, armed after it, doesn't see, are
  GitDesk's to decide in ADRs of their own.
