# What a busy window takes, and what a message to no window is

[ADR 0216](../0216-a-machine-has-windows-each-with-its-own-views-and-calls.md) with
[ADR 0220](../0220-a-window-with-no-view-the-close-that-asks-and-the-steps-of-the-windows.md)
says what a runtime with many windows does. Its fourth step meets nine cases they don't say:

1. `.openAt(.Kind, target)` "goes on in that window at `target`, whether it opened or was open".
   Where the window's slot holds a blocking call, of its kind's `start` or of an action, `target`
   would open a view under a call whose `then` acts on the top view, or start a call in a taken
   slot. ADR 0216 says it for `.reopen` only: not offered while the slot is taken, `Busy` where
   reached otherwise.
2. That `Busy` of a `.reopen` is routed by an operation's error routes. A `.reopen` reached with
   no operation on the way, from a kind's `start` or as the target of an `.openAt`, has none.
3. An `app` action has no stack to be stale against; sent to a window, it comes with that
   window's revision.
4. A message may name a window the runtime doesn't hold.
5. A window with no view, while its own blocking start runs, has no view to take the close.
6. A call a newer one replaced, whose effect is still in flight, ends at once at a quit. At a
   close the other windows go on.
7. A kind's `start` begins with a context. Under `.open` the params are of the action's context,
   under `.openEach` of the `opens` hook.
8. ADR 0216 says the action that quits "is one of `app`"; a machine may have it among `global`.
9. `start_task(window, task)` may name a window for a task of the app, or none for a task of a
   kind.

## Decision

- **`.openAt` goes on at its target where the window's slot is free.** Where a blocking call
  holds it, the window comes to the front and the target is not followed: the window shows what
  it waits for. The checker refuses `.openAt` of a kind whose `start` can lead to a blocking
  operation before a view, so a window that has just opened always takes its target.
- **A `.reopen` is reached from an action or from an operation, and nowhere else.** The checker
  refuses it in a kind's `start`, in the machine's `start` and as the target of an `.openAt`. It
  counts as a start that needs the slot: an action that leads to it is not offered while the
  slot is taken, and reached from an operation's `then` it fails that operation with `Busy`.
- **An `app` action is checked against no revision,** whether it is sent to no window or to one.
  An action of a window is checked against its window's.
- **A message that names a window that closed is refused as `stale`,** and one that names an id
  never handed out as `unknown_request`: no new reason.
- **A window with no view offers the action that closes and the app's actions,** and nothing
  else, so a window whose start hangs can be closed.
- **A close waits for every call of its window, a replaced one whose effect is in flight among
  them,** so no writer of the same subject in another window begins before that effect has
  ended.
- **A kind's `start` begins with the window's params and nothing else,** however the window
  opened. The target of an `.openAt` goes on with the action's context over the window's params.
- **A machine with windows may have the action that quits among `global` or among `app`.** Among
  `global` it is offered in a window only.
- **`start_task` with a window for a task of the app, or with none for a task of a kind, is
  refused as `not_available`.**

## Considered options

- **`.openAt`'s target followed once the blocking call has ended,** after its `then`. A target
  would wait in the window for as long as the call takes, and act on whatever the `then` left.
- **`.openAt` as `.reopen`: not offered while that window's slot is taken.** Whether an action is
  offered would depend on a window other than its own, and on which window its params name.
- **`.openAt`'s target followed at once.** A view under a blocking call, which the call's `then`
  would close in place of its own.
- **A `.reopen` with no operation on the way fails the machine.** A mistake the checker can find.
- **A new reason for a window that is not there.** `RejectedReason` crosses the header, for a
  case that is a message come too late.
- **A close ends a replaced call at once, as a quit does.** At a quit nothing goes on after it.
- **The action's context under a kind's `start`.** The same kind would start with other fields
  by `.open` than by `.openEach`, which has no action's context for each window.

## Consequences

- To undo: as ADR 0216. No format of a log, no setting and no world's hook changes beyond it.
- ADR 0216's bullets on the targets, on the `app` actions, on a close and on the runtime's API
  say this.
- The spike of step 4 tries each: an `.openAt` to a window that blocks, a close of a window with
  no view, a close with a replaced call in flight and a writer waiting in another window, a
  message to a closed window.
