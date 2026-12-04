# Latest wins of one subject

## What a person sees

**What happens now.** Two repositories are open, each in its window. The person comes back to
GitDesk, and both windows read their repository again. The first window has read the status, and
waits for git's history of a branch that is not checked out, the one its sidebar shows. The second
window starts its own reading. The first window's history arrives and is never shown: the window
goes on listing the commits it listed before, as if nothing had changed, until it reads its
repository again the next time the person comes back. The same holds for a comparison and for the
diff of a file shown in the first window.

It happens because the library behind the app lets a newer call of an operation that loads, such
as "read the repository again", replace an older call of that operation, whichever window made it.
The app hears of the older call that it was replaced, and nothing more.

**What GitHub Desktop and Tower do.** Neither is a library. GitHub Desktop shows one repository in
one window, so one repository's reading never meets another's there.

**What is decided.** A newer call replaces an older call of the same operation only where both are
about the same thing: the same repository, in GitDesk. Each window reads its own repository to its
end, whatever another window reads meanwhile. Within one repository the newest reading still wins:
three files selected in a row read three diffs, and only the last is shown. The user decided this
on 2026-12-04.

**What it costs to undo.** Little in code, and nothing a shell, the C header or a saved file
holds: the rule is the runtime's. A log recorded on a build with one rule replays on a build with
the other up to the first message that started a call of an operation while one of another subject
was in flight, and differs there.

## Decision

1. **Latest wins of one subject.** A newer call of a concurrent operation replaces an older call
   of that operation that is of the same subject, and no other. The subject is the one the
   library has: what the app core's `subject` hook names for an operation with `subject = true`,
   compared by value, as the turns of a subject compare it
   ([ADR 0230](0230-the-ui-machine-and-its-format.md), [ADR 0228](0228-the-core-is-pure-and-executors-do-its-io.md)).
   The window a call was made in is no part of it.
2. **The calls of an operation without a subject are all of none,** so a newer one replaces each
   older one, as before. An operation either names a subject for every call or for none, so its
   calls are never of a subject and of none at once.
3. **Calls made by tasks are not replaced,** as before. A replaced call takes no further step, the
   app core hears `Superseded`, and one with an effect in flight is held until that effect ends;
   a writer holds the turn of its subject until then. None of that changes.
4. **The simulator holds it:** of the calls in flight that no task made, no two of one concurrent
   operation are of one subject, or both of none.

In GitDesk a call's subject is the working tree open in its window when it was made, and a
repository is open in one window at most
([ADR 0236](0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md)). So a refresh,
a diff, a comparison or a page of the history replaces the older one of its window, and of no
other window. A window that opens another repository while a reading of the one before is in
flight no longer replaces that reading: it runs to its end, and the app core drops what it brings,
as its subject is no longer the one open. A save of the settings is of git's global config in
every window, so the newest still replaces the older one.

## Consequences

- To undo: `replaceCalls` in `uim/src/runtime.zig` compares the operation alone again, and the
  simulator's check of it goes; the library's docs say "a newer call replaces an older one" again.
  No machine, hook, shell, C header, saved file, log format, digest or world changes either way.
  A log replays on a build of the other rule up to the first message that started a concurrent
  call while a call of its operation and of another subject was in flight, and differs there,
  as a log of another build may ([ADR 0281](0281-a-log-names-the-build-it-was-recorded-on.md)); a
  history the simulation kept is replayed the same way.
- An app on the library whose concurrent calls of one operation are of different subjects runs
  each to its end; one that wants the newest of them all to win names no subject for that
  operation, or one subject for all its calls.
- In GitDesk a reading of a repository a window has left runs to its end where it was replaced
  before. It reads, and its outcome is dropped by the app core, which checks each step's subject
  against the working tree open.
- The world of GitDesk's simulation keeps its allowance for a read of a replaced call
  (`World.replaced`): a call of the same window and repository is still replaced.

## Considered options

- **Latest wins by operation alone, as it was.** Refused: one window's reading ends another's,
  whose read reaches no model, and that window shows what it showed before until its next refresh.
- **GitDesk's app core reads again where it hears `Superseded` for another window's call.**
  Refused by the user: every app on the library would have to tell a call replaced by its own
  newer one from one replaced by another subject's, and read again what the library threw away;
  the second reading costs a git command and a window that shows the old history a while longer.
- **Latest wins of one window.** Refused: the window is no part of the library's subject, and a
  call made in no window, as an app's action makes one, has none. Two windows on one subject are
  two views of one thing, whose newest reading is the one to show; in GitDesk a repository is
  open in one window at most, so the subject gives each window its own.
- **An operation says by which it is replaced: its operation, its subject or its window.**
  Refused: a field of every operation for a rule with one answer the library can give, the
  subject it already compares.

## In the code

- **The library:** `replaceCalls` and `oneSubject` in `uim/src/runtime.zig`; the simulator's
  check `latestWins` in `uim/src/sim.zig`; the docs `uim/docs/architecture.md` (section 7.1,
  "Latest wins, of one subject", and section 5.1), `uim/docs/ui-machine-format.md` (section 5),
  `uim/docs/hooks.md` (`subject`, `applyError`) and `uim/README.md`. Tests:
  `uim/test/steps_test.zig`, "a newer call replaces an older one of its subject, and none of
  another" and "a newer writer of another subject leaves an older one's turn as it is".
- **GitDesk:** a journey with two windows, in which a refresh of one window leaves the refresh of
  the other to its end; `docs/architecture-operations.md` and `docs/architecture-simulation.md`.

## Relations

- Answers the issue c1cb207, "A window's refresh is not ended by another window's".
- Found by the issue 20bcf8d, the history of a branch not checked out, whose evidence is a refresh
  of one window replaced by one of another (seed 7, round 7256).
- Changes the rule "its latest call wins" of [ADR 0230](0230-the-ui-machine-and-its-format.md),
  section "Operations and calls", to "its latest call of a subject wins"; the rest of that ADR
  stands.
- Rests on [ADR 0228](0228-the-core-is-pure-and-executors-do-its-io.md) and
  [ADR 0236](0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md): requests name their
  subject, and a repository is open in one window at most.
- Impacts [ADR 0285](0285-a-world-may-hold-a-property-of-a-step.md): the allowance for a replaced
  call's read stays, for calls of one subject.
