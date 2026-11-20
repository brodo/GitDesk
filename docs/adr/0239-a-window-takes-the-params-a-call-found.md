# A window takes the params a call found

## What a person sees

You clone a repository, create one or add one from your disk. GitDesk opens it in a new window,
and the window you did it in stays as it was: the window of no repository, the welcome or the
blank slate, stays open behind it, and a window that showed another repository goes on showing
that one. You close the window left over by hand. Picking a repository from the list, by
contrast, opens it in the window you picked it in.

**GitHub Desktop** has one window: a clone selects the repository cloned in it once git ends, and
so does an addition (`clone` and `addRepositories` of `app/src/ui/dispatcher/dispatcher.ts` in
`desktop/desktop` call `selectRepository` with what they made). **Tower**'s help says how to open a
repository, in the window or, with Option held, in a new one (*Opening Repositories*), and says
nothing of where a clone opens (*Cloning a Remote Repository*).

**Recommended: what a clone, a create or an add made opens in the window it was made in,** as
picking one from the list does and as GitHub Desktop does, and in a new window only when one is
asked for. [ADR 0236](0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md) says
opening a repository replaces the one in the window unless a new window is asked for; the window
of no repository is where most clones start, and a second window beside it is one more to close.

A window takes new params only by `.reopen(.Kind)`, from the action's context: what the user
sent, the params of the views and constants
([uim/docs/ui-machine-format.md](../../uim/docs/ui-machine-format.md), section 3.5). What a
call found, such as the path of the repository a clone made, is in no context, so no target can
make the window the clone's.

## Decision

- **`.reopenWith(.Kind)`, reached from an operation's `then` alone, gives the window the params
  the app core's hook `reopens(op, call)` returns,** of the kind's params type, read from the
  call's request and what it kept; it then does what `.reopen` does, a window of those params
  elsewhere coming to the front. A machine where a call of no window reaches it doesn't
  compile, as one where a `.reopen` is reached there doesn't.
- **The log records the params with the message that ended the call,** so a replay needs no
  hook to agree.
- **GitDesk's clone, create and add open what they made in the window they were made in.**

## Considered options

- **Open what was made in a window of its own** (through `.openEach` and `opens`): a window
  left over for the user to close.
- **Let the window's model show the repository while its params name the one before:** the
  rule that a repository is open in one window at most then rests on params that lie, and a new
  window of no repository brings forward the one that shows what was made.
- **A payload the shell fills with the path the form holds:** the path is the core's to work out
  (`forms.inFolder`), and a shell would hold a rule.

## Consequences

- To undo: the library's targets lose `.reopenWith`, and with it the checks, the runtime and the
  simulator change back, as does every app core's `reopens`; the log's format changes, since
  the message that ends a call holds the params its window takes, so a log written with it does
  not read without it; GitDesk's operations that make a repository change their `then` back.
- What it relies on is tried first, on a spike in `uim/test/`: a machine of two windows, where
  a call of one ends at `.reopenWith` with params of its own, with params a window elsewhere
  has, and in no window, and a log of each replays to the same events
  ([uim/test/reopen_with_spike_test.zig](../../uim/test/reopen_with_spike_test.zig); in no
  window, [uim/test/refused/reopen_with_in_no_window.zig](../../uim/test/refused/reopen_with_in_no_window.zig)).
