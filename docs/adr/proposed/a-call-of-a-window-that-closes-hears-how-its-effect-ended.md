# A call of a window that closes hears how its effect ended

Once each repository opens in a window of its own
([ADR 0236](../0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md), decided, not
built), a window can be closed while something runs in it. The close waits for what runs, as
the decision has it, but what each command did is then thrown away: GitDesk never learns it,
and shows what it knew before.

## What a person sees

- **A clone whose window is closed.** You clone a repository and close its window while
  "Cloning…" shows. Where git had just finished, the folder holds the repository, but no list
  of GitDesk's names it, now or after a restart. Where GitDesk was saving it to its list, the
  list of the other windows lacks it until GitDesk is started again.
- **A repository removed.** You remove a repository and close the window at once: the list of
  every other window still shows it until GitDesk is started again, though GitDesk has
  forgotten it.
- **A setting saved.** You change a setting, press Save and close the Settings window at once:
  the setting is saved, but GitDesk goes on with the one before until it is started again.
- **A command that waited.** A command that had done its first part and waited for another
  window to finish saving is dropped at the close, and GitDesk records nothing of what it did.
- **A command that failed.** Its error is shown nowhere, and GitDesk does not hear of it
  either.

**GitHub Desktop** has one window. Closing it on macOS hides it, and what runs goes on to its
end; its outcome is there when the window is shown again (`app/src/main-process/app-window.ts`
of `desktop/desktop`: "on macOS, when the user closes the window we really just hide it").
**Tower** opens a window per repository; its help says nothing of a window closed while
something runs, and lists what runs in the Activity window, where it can be aborted
([Reviewing Remote Activity](https://www.git-tower.com/help/mac/remote-repositories/remote-activity)).

**Recommended: closing a window stops what runs in it the way a cancel does, and GitDesk hears
how each command ended and finishes what it must.** A transfer or a read stops at once; a
command that writes runs to its end, as at a quit. GitDesk then folds what it did into what it
shows, and records what has to be recorded, such as a finished clone in the list of
repositories, before the window goes. A window whose commands are all reads or transfers closes
at once, as it does now; one that writes closes when the write is done. A failure is heard and
shown nowhere, since its window is gone.

**Why:** GitDesk's model outlives the window, and the rule everywhere else is that a command's
end, a cancelled one too, reaches the model and the model says what is left to do
([ADR 0228](../0228-the-core-is-pure-and-executors-do-its-io.md)). A close is the one place
that breaks it. GitHub Desktop never loses an outcome, by never really closing; GitDesk keeps
the close and loses nothing either.

**To undo:** hard. It changes what every app core's `step` is handed and must answer at a close
and at a quit, what ADR 0236 decided of both, and when a shell is told to stop an effect of its
own. Put to the user by itself.

## Decision

- **A call of a closing window takes its steps, and every effect it asks for is told to stop
  as it is handed out.** `step` is handed the outcome of the effect in flight, as at any step,
  with `call.stopping` set; what it asks for next is handed out with its job already told to
  stop (`work.cancel()` in the host, the stop callback of a shell's own effect at once). What
  stopping means stays the executor's: GitDesk's executors kill a transfer or a read, which ends
  as `Cancelled`, and run a command that writes, a `State.*` among them, to its end.
- **The call ends where `step` says so,** with `done` or an error, and no target, `then` or
  error route of it is followed: its window is closing. Its error reaches the model through
  `step` as every error of a step does. The window closes when the last of its calls ended.
- **A call of a closing window that waits for its turn, of its subject or of an effect, is
  handed `Cancelled` at its step,** as a cancel of it is
  ([uim/docs/ui-machine-format.md](../../../uim/docs/ui-machine-format.md), section 5): no
  effect of it was asked of an executor. One that waits for its subject before its first step is
  handed it as the outcome of no effect, through `applyError`, as a call a newer one replaced is.
- **A quit does the same,** for every call: one rule for the end of a call, and the model a quit
  saves from (the windows open at the quit, ADR 0235) is the one the commands left.
- **A replaced call whose effect is in flight** is waited for at a quit as it is at a close, and
  its outcome goes where it goes now: to nobody, since `applyError` heard `Superseded`.
- **`StepCall(op).stopping`** is new: true from the step that hears the close or the quit. An
  app core that does nothing with it ends its call at the first `Cancelled`, as it does now, and
  goes on after a command that wrote as if nothing closed.
- **GitDesk's steps, once stopping,** ask for no read (`Git.Status`, `Git.Diff`, `Git.Log`) and
  for what records what was done: a clone or an open whose git finished asks `State.Open`, a
  removal `State.Forget`, then end. The model takes what each brought. The status of a working
  tree no window shows is read when one shows it.

## Considered options

- **Keep ADR 0236's close:** the report is taken and dropped. Costs what a person sees above.
- **Hand the report to `step`, and end the call there.** The model hears what the last effect
  did, but a clone whose git finished can't record itself in the list: the step that would has
  no effect to ask. The smallest change to the runtime; it leaves what is left to do unsaid,
  which ADR 0228 gives the app core.
- **A hook of its own, `onStopped(call, last)`.** A second reducer beside `step`, with every
  rule of what is left to do written twice.
- **Let the close wait for each call to end, telling nothing to stop.** A clone of a large
  repository holds its closing window for minutes, a fetch over a slow link too.
- **Move the call to the app when its window closes.** The call runs on in no window, but every
  hook was handed the window, and the app core dropped what was the window's at
  `onCloseWindow`.

## Consequences

- To undo: as above. `StepCall(op).stopping` is part of every app core's `step`; a shell's stop
  callback comes as an effect is handed out, which `uim/docs/architecture.md` section 6 and the
  header's comments promise; a log of a session with a close or a quit that waited replays to
  another course from that message, and its check stops there.
- `uim/src/runtime.zig`: `close` and `quit` hand each call that waits for a turn `Cancelled`
  where it waits at a step, and `applyError` where it waits before its first; `endClosing` and
  `endQuitting` give way to `stepEnded`, which follows no target for a call of a closing window
  or of a quit; `advance` marks the request of an effect a stopping call asks for, which
  `takeStarted` hands out; `hasCalls` counts a replaced call whose effect is in flight.
- `uim/src/host.zig` and `uim/src/abi.zig`: a marked request's job is cancelled as it starts,
  and a shell's own effect is stopped as it is handed out. `uim/src/sim.zig`: a world answers a
  marked effect as a job told to stop; a generic invariant holds that a closing window closes,
  and a quit finishes, within a bound of steps once every effect is answered.
- ADR 0236's "Closing and quitting" says that the report is handed to `step` and the call ends
  where it says; ADR 0231 names `stopping` among what a call carries;
  `uim/docs/ui-machine-format.md` sections 3, 5 and 10 and `uim/docs/architecture.md` follow.
- `src/app/steps.zig`: the steps of a stopping call, above, for the operations that record what
  they did: `Op.CloneRepository`, `Op.AddLocalRepository`, `Op.CreateRepository`,
  `Op.RemoveRepository`, `Op.SwitchRepository`, the renames and the settings. The fake git
  answers a marked effect as the executors do.
- `uim/test/quit_test.zig` and `uim/test/windows_spike_test.zig` expect the reports handed to
  `step`; `uim/test/quit_test.zig`'s "a quit ends a call that waits for its turn and one a newer
  one replaced" expects the quit to wait for the replaced call's effect.

Unproven, and tried first: a spike in `uim/test/` on a machine of two windows, where a call that
writes and one that reads run in the window that closes and a third waits for the turn of an
effect behind them; it holds that each `step` hears its outcome with `stopping`, that the effect
asked after is handed out told to stop, that the window closes when the last ends, and that a
seed of the simulator reaches every one of those points.

Open for the user:

- Whether a quit takes the same rule, or keeps ADR 0236's, where no model outlives it.
  Recommended: the same, so that what a quit saves is what the commands left.
