# A window with no view, the close that asks, and the steps of the windows

[ADR 0216](0216-a-machine-has-windows-each-with-its-own-views-and-calls.md) is built in six
steps; the first three are built. Its fourth, the format and the runtime with many windows, meets
four things it doesn't say:

1. **A window with no view and no blocking call.** The runtime fails with `no_view` where no view
   is open and no call blocks (`snapshot` and `.stay`, `.back`, `.home` in `uim/src/runtime.zig`).
   ADR 0216 says "the runtime fails with `no_view` no more" in its bullet on no window being a
   normal state. A kind's `start` may be an operation, so a window can be left with no view and
   nothing blocking: its start was concurrent, or failed and was routed to `.stay`. Whether that
   window is shown empty or the machine fails is not said.
2. **The close that asks, while the window blocks.** ADR 0216: the action that closes is "the one
   whose `do` leads to `.close`", taken "whatever is on top and whatever blocks in the window",
   and "an app that asks before a window closes gives that action a route to its question". So a
   close that asks would open its question over a window whose blocking call keeps out every
   action of the question. [ADR 0200](0200-a-quit-waits-for-the-calls-that-run-and-says-what-it-waits-for.md)
   has it the other way for the quit: the action that quits is the one whose `do` is `.quit`, and
   an app that asks has another action with a route, "no action that quits", which a blocking
   call keeps out. How far "leads to" follows is not said either.
3. **When the event changes.** Step 4 has "every machine with one kind behaving as today's", and
   the host and the C ABI are step 5. A machine of one kind runs its start in its window, so with
   the runtime's event of step 4 a start that waits is a shown event of one window with no view,
   where the host's and the header's event is `waiting` until step 5.
4. **The log between the steps.** Step 4 gives the runtime `send(window, …)`, and `Input` gains
   `window` in step 5: between them the log of a machine of several kinds doesn't say which
   window a message went to.

## Decision

- **A window with no view open and no blocking call of its own fails the machine with
  `no_view`,** as the one stack does now: it is a mistake of the machine's, which a start that
  goes nowhere makes. What is normal is no window at all, and a window with no view while a
  blocking call of its own runs: it is listed with an empty stack and its call in `running`,
  which is what the event `waiting` said. A window that is closing has no view either while it
  waits for its calls, and fails nothing: it closes when the last ends. `.stay`, `.back` and
  `.home` with no view fail as now.
- **The action that closes a window is the `global` action whose `do` is `.close`,** itself and
  through nothing, as the action that quits is the one whose `do` is `.quit` (ADR 0200). It is
  taken whatever is on top and whatever blocks. An app that asks before a window closes gives
  its shell another action for the close, with a route to its question: it is no action that
  closes, so a blocking call keeps it out, and its question's actions are never offered over a
  call that blocks them. The checker accepts one `global` action whose `do` is `.close` at most,
  and `.close` anywhere a target is.
- **Step 4 changes the runtime's event, and the host and the C ABI translate until step 5.** The
  runtime's event has the windows and no `waiting` from step 4. For a machine of one kind the
  host hands on what it does now: the one window's stack, error, form and actions as the shown
  event, and `waiting` where that window has no view and a blocking call. The header and
  GitDesk's journeys are as they are until step 5; a test that reads the runtime's event itself
  reads the windows.
- **The log holds the window from step 4.** `Input.send`, `edit` and `start_task` gain `window`
  with the runtime's API, in step 4, where the digest changes for the kinds too; step 5 is the
  host, the C ABI and the header.

## Considered options

- **A window with no view and nothing blocking is shown empty.** A shell would draw a window with
  nothing in it and no way on, for what is a mistake in the machine.
- **Such a window closes by itself.** A window would vanish at an error of its start, with
  nothing said.
- **The close that asks is taken while the window blocks, its question's actions let through.**
  Which actions get through a blocking call would depend on how they were reached.
- **"Leads to" followed through routes and operations.** One action would close at once in one
  state and ask in another, and whether a block keeps it out would be decided per message.
- **Steps 4 and 5 as one step.** The format, the checker, the runtime, the host, the C ABI, the
  header, the log and GitDesk's shell in one change.
- **The log's window in step 5, the recorder writing the first window until then.** A log that is
  wrong for a machine of several kinds, for one step.

## Consequences

- To undo: as ADR 0216. Nothing here changes a format beyond what it decided: the log gains the
  window one step sooner.
- ADR 0216's bullets on no window, on the action that closes and on its steps 4 and 5 say this.
- The spike of step 4 tries a window of a kind whose start is concurrent and one whose start
  fails to `.stay`, and a close while a window blocks.
