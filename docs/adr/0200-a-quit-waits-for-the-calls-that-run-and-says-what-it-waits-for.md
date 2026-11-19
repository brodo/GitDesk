# A quit waits for the calls that run, and says what it waits for

[ADR 0174](0174-a-shell-quits-through-the-core-and-a-call-that-cant-be-cut-short-ends-first.md)
has a shell quit through the core, and a call that can't be cut short end first. A probe
against git, with a host and the executors, found what it relies on to be otherwise:

- `app.quit` is a global action, and a view that takes no global actions refuses it. Every
  dialog is one, so a quit is refused while a dialog is on top, a merge, a rebase, a
  cherry-pick or a clone started from its dialog among them.
- A quit ends the session at once. The runtime is finished at the message, the outcomes that
  come after it are dropped, and the last event is `finished`, which names no running call:
  nothing can say what the app waits for.
- The host tells every job to stop at the quit message. A clone, a fetch, a push and a pull
  watch for that and kill their git, a pull also in its merge or rebase; every other command
  runs on until `destroy`, which cancels its read and kills it. A rebase killed in a hook stays
  in progress with picks left, and a pull killed in its merge leaves the remote's files in the
  index with no merge to continue.
- The word of the Quit item is the platform's
  ([ADR 0098](0098-the-app-names-its-own-menus.md)).

This ADR takes the place of ADR 0174.

In the library:

- **An action that quits is taken on every view,** whatever is on top and whatever call blocks:
  a machine names it once, among its `app` actions, which every view of every window takes and
  the app takes with no window open; the global action that closes a window is taken the same
  way, and a close waits for its window's calls as a quit waits for all
  ([ADR 0216](0216-a-machine-has-windows-each-with-its-own-views-and-calls.md)). An app that
  asks before it quits gives the action a route to its question, not `quit`.
- **A quit waits for the calls that run.** With none in flight the session is finished at the
  message. With some, the runtime is quitting: it refuses every action, tells each job to stop,
  and takes the report of each call. A call ends with the effect it is at, whatever that
  reports, and asks for no further step. The session is finished when the last has ended.
- **What stopping means is the executor's.** The host tells every job to stop, as it does; an
  executor ends at once or goes on to the end of what it does.
- **A shown event says that the app is quitting,** `Shown.quitting`, and its `running` holds
  the calls waited for, with their words. One follows the quit message and one each call that
  ends while others run; `finished` follows the last. A shell draws it as it draws a blocking
  call, with nothing to cancel.
- **A second quit while quitting is refused** as any action is. What ends an app whose command
  never ends is the system's.

In GitDesk:

- **Every way to quit sends `app.quit`:** the Quit item, its key, closing the last window where
  that ends the app, and the system asking the app to end. The shell ends nothing by itself,
  and destroys the core at `finished`, outside the callback, then leaves. The item's word stays
  the platform's.
- **A git command that writes the repository ends by itself.** Told to stop, the executors
  kill a clone, a fetch, a push and the fetch of a pull, and no other command that writes: a
  merge, a rebase, a cherry-pick, a revert, a reset, a commit, a stash, a checkout, the
  rewrites of the history, and the merge or rebase of a pull are shielded from the cancel and
  run to their end. A command that only reads is killed.
- **A pull stops being cancelled where its merge or rebase starts.** The cancel of a pull, by
  its button or by a quit, kills the fetch, and between the fetch and the merge it leaves what
  a fetch leaves; once git merges or rebases, the pull runs to its end, and the call reports
  what it did.
- **The system's deadline holds.** Where the system ends an app that takes too long, it does.
- **A quit saves the windows open, and a close closes one window**
  ([ADR 0217](0217-each-repository-opens-in-a-window-of-its-own.md)). `app.quit` is an action
  of the app; it runs an operation that saves the windows open, then quits. Closing a window
  sends `window.close`, and on macOS the app stays running with no window open; on a platform
  whose apps end with their last window, closing it sends `app.quit`.

## Considered options

- **Each dialog lists `app.quit`.** Some fifty views each say what every one of them means,
  and a new dialog that forgets it can't be quit from.
- **The shell sends the quit again after it closes the dialog.** A rule in every shell, and a
  dialog whose call blocks can't be closed.
- **`finished` carries the running calls.** One event for a wait of seconds: a shell could say
  what it waits for at the start and not that a call of two has ended, and the reports would
  still be dropped, so a log would not say how a rebase ended.
- **The shell keeps its last drawing up while `destroy` runs.** A blocking call would show, by
  luck of what was drawn last; a detached pull in its merge would show nothing, and `destroy`
  would block the thread the window is drawn on.
- **The library waits only for the calls a machine says can't be cancelled.** A pull can be
  cancelled and still has a part that can't; whether stopping is safe is known where the
  command runs.
- **A call goes on to its next steps while quitting,** as the status read after a rebase. The
  wait would grow by reads nobody sees, and the next start reads the repository anyway.
- **A second quit ends at once.** It would kill what the first one waits for, which is what
  the wait is there to prevent.
- **Ask before quitting while a call runs,** **refuse to quit while one runs,** **let git run
  on after the app is gone:** refused in ADR 0174, for the reasons it gives.
- **Split the pull into two effects,** a fetch and a merge or rebase. The machine would have
  a step more for every pull, where the executor knows which of its two commands runs.

## Consequences

- To undo: `Shown.quitting` leaves the header and every shell's drawing of it goes; the
  runtime finishes at the quit message again; the views take a quit by their own lists; the
  executors watch as they did. A log recorded with a quit that waited doesn't replay on the
  older runtime. Hard to undo: it changes the header, the events a shell is sent and the
  format of a log.
- `uim/src/runtime.zig` gains the quitting state and takes `quit` on every view;
  `uim/src/host.zig` keeps running until the last report; `Shown` and the header gain
  `quitting`; `uim/docs/architecture.md` and `uim/docs/ui-machine-format.md` say so. The
  simulator sends a quit while calls run, and holds that every call ends and that nothing but
  reports are taken after it.
- `src/exec/` shields the commands that write, and the pull's executor stops watching where
  its fetch ends. A test against git quits during a rebase and during the merge of a pull, each
  in a hook, and reads a repository that is whole and a log that says how each ended; one
  quits during a fetch and finds it killed.
- The macOS shell's Quit item, `applicationShouldTerminate` and the window's close send
  `app.quit`; it draws `quitting` as the overlay of a blocking call without its Cancel, and
  ends the app at `finished`. The smoke test quits through the menu while a dialog is open.
- A hook that never ends holds the app open until the system ends it. Where the system ends
  the app, a command that writes is killed with the lock it holds, which stays.
- A command that is killed is sent a signal git ends on, removing its locks; a hook it runs is
  not sent it, so a push killed in its `pre-push` hook leaves the hook running after the app
  is gone.
- ADR 0174 links here for what it decided otherwise; TODO.md's entries on what a probe found
  and on the event after `quit` go.

What it relies on is held by [`test/stop_git_test.zig`](../../test/stop_git_test.zig), with
git 2.54: an executor shielded with `Io.swapCancelProtection` runs its commit or its rebase to
the end while `destroy` waits, and one that is not is killed, the rebase left in progress; a
read of the status takes no lock, as every command runs with `GIT_OPTIONAL_LOCKS=0`, and git
killed while it holds `index.lock` removes it; a pull killed in its fetch has fetched nothing,
one killed between the fetch and the merge is as after a fetch, one killed in its merge leaves
the remote's files in the index with no merge to continue, and one killed in its rebase leaves
the rebase in progress. Not tried: a kill in the middle of a read of the status, a push or a
clone killed in a hook, and whether a task a shielded executor starts is shielded with it.
