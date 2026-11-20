# An edit the core can't read counts in its own window

Once each repository opens in a window of its own
([ADR 0236](../0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md), decided, not
built), two windows can show a form at once, such as the commit message of two repositories.
The shell counts the edits it sends for a form and takes the core's values of the form only
once the core says it has them all. An edit the core can't read, such as a text that is not
UTF-8, is refused and still counted, so that the counts agree; it is counted in the window in
front, not in the window it was typed in.

## What a person sees

- **The window it was typed in stops taking the core's values.** Its count stays one short of
  what the shell sent, for the rest of the session: a field the core changes there, such as the
  message emptied after a commit, keeps showing what was typed.
- **The window in front takes the core's values too early.** Its count is one ahead: while you
  type in it, an event that has not yet seen your last keystroke is taken as one that has, and
  the field steps back a character.
- **Today nothing shows it:** GitDesk shows one window, which is always the one in front.

**GitHub Desktop** and **Tower** have no such count: their forms live in the process that draws
them, and no edit crosses into another part of the app that could fail to read it.

**Recommended: a refused edit counts in the window it was sent to, and the log says which.**
The window is what the shell names when it sends the edit; the core has it before it reads the
fields. An edit to a window that is not open counts nowhere, as a readable one does.

**Why:** a count that is wrong in one window and in another for the rest of a session can't be
mended by the shell, and the log must hold the window so that a replay counts as the session
did: a later view of the form shows the count, and the replay compares it.

**To undo:** hard. It changes the format of the log
([ADR 0233](../0233-the-log-of-a-session-and-its-replay.md)): the line of a refused message
gains the window, and a reader refuses a line with a member it doesn't know, so a log written
with it doesn't read on a runtime without it. A log written before it reads, with no window, and
counts in the window in front as it did. Put to the user by itself.

## Decision

- **`Runtime(M).refuse` takes the window the message was sent to, null for none,** beside the
  `Rejected`, and counts a refused edit in that window's `edits` of the form, where it is open;
  `Input.refuse` holds the window, and the log writes it. `Rejected`, the event, is unchanged:
  the shell that sent the message knows its window.
- **The C ABI's `edit` passes its `window` when it can't read the fields;** `send` passes its
  own, which counts nothing.
- **A line of a refused message with no window reads as one with null,** counted in the window
  in front.

## Considered options

- **Counting in the window in front, as now.** Wrong wherever the edit's window is not in front.
- **Counting in the window the edit names without recording it.** The replay of the log counts
  in the window in front, and differs from the session at the next view of the form.
- **Not counting a refused edit.** The shell then can't tell a refused edit from one still on
  its way, and waits for it for the rest of the session.
