# A world may hold a property of a step

## What a person sees

The person here writes an app on the library, and a world for its simulation: the outside of the
app in memory, and what must hold of the app against it. The other person reads the output of a
simulation that failed.

**What happens now.** A world's check is handed what the app shows after each event, and says
what is wrong with it. It sees one picture at a time. Some of what an app promises is about two
pictures: a read that fails leaves the history as it was, so the history shown now is the one
shown before, or one git gave since. A world can hold that only by copying, at each check, the
part of the picture it will compare at the next one, and by keeping that copy right at every
check, also where the check returns early. GitDesk's world does it for one property, the time a
view is worded by (`holdTime`), and holds the history of a branch and a comparison after a failed
read to "one of the answers git gave", not to the one shown before.

Other promises are about later pictures: "a call that began ends, or asks the person, within a few
messages"; "an error shown is gone once its cause is"; "a minute given is shown". A world has no
way to say "within", and the simulator holds what it holds of these in other ways, below.

**What a session holds over time already.**

- **Once the app is settled.** `sim.quiet()` is true while the runtime holds no call and every
  message sent was handled. A check that holds a fact only then holds "eventually, once nothing is
  in flight": the shelf's world holds that the shelf shows what the file holds, GitDesk's that the
  saved state names the repository open. A script's `settle` step goes on until nothing comes by
  itself, so a script reaches that place for sure.
- **The end of a session.** Once its budget is sent, a session quits, and the quit waits for every
  call; it ends at `finished`, and a runtime that holds a call there is a violation. On the
  simulator's scheduler, a session in which every task waits for another is a violation that says
  who waits for what. A call that asks for one effect after another without end is neither: the
  session goes on answering, and the test hangs, as
  [ADR 0234](0234-the-simulation-and-what-a-world-implements.md) says it does, with no clock.
- **What the probe and the recorder tell the session**, held at the next check: a call that ended
  in `Internal`, a request that changed while its call ran, a task that was to run once more and
  did not. Each is a fact of a step, read where the runtime knows it.
- **A refused message changes nothing shown**, held at the refusal against the last picture
  ([ADR 0276](0276-a-refused-message-is-held-to-what-is-shown.md)): a property of a step, the
  library's own.
- **A round that parts from its prefix's course is a violation** (commit 8e524960). It holds that
  an app core and a world draw from nothing but their seed, a fact of the course and not of what
  is shown.
- **The world hears every answer.** GitDesk's world hears how each read of a branch's first page
  and of a comparison ended, by the fake or failed (`heard`, from `execute` and `left`, commit
  b97f7503), and keeps the newest answer and every answer given.

**Which of the issues' examples are held.**

- **A minute given is shown:** held. Once every message is handled and the run the newest minute
  was posted for is on, the model's time is that minute, and each view is worded by the model's
  time (`holdTime` and `checkTimes` in `test/fake_git/`; issue 7d8f86a, closed).
- **The time shown is the one shown before, or the one last given:** held, by hand: `holdTime`
  keeps the time the check last saw, and lets go of those given before it.
- **A call that began ends, or asks, within a bound:** held without a bound. The quit waits for
  it, and a session that never finishes hangs.
- **An error shown is gone once its cause is:** not held. Whether GitDesk promises it is not
  decided.
- **The history shown is the one shown before, or one read since:** held in part, as "one git
  gave" and not "the one shown before" (issue 9ccd03e, `mayShow`).
- **A diff shown is the newest, or as it was where a read failed:** not held. The doc of GitDesk's
  simulation lists it among what the world leaves out.

**What other tools do.** GitHub Desktop and Tower are no libraries, and have no simulation.
Bombadil, which tests web and terminal apps by random actions, writes properties in a small
language of formulas over the states a test goes through (its manual, "Specification language"):
`always`, `next` and `eventually`, with `and`, `or`, `implies` and `not`, and a bound of time on
`eventually`, as `eventually(…).within(5, "seconds")`. A property of a step is written there as
`always` of a choice of `next`s, each closing over a value read now: a counter that stays,
goes up by one or goes down by one. Its resource leak property is a window of time over a measure.

**What is recommended.** No language. A world may declare one more hook, `checkStep`, which the
simulator hands the picture its check saw before and the one it sees now, wherever it checks.
A world that leaves it out is as it is. And a session that has sent its budget ends within a bound
of messages, or ends as a violation that names the calls it still holds: a call that never ends is
then found and named, where today the test hangs.

Why: "always" is the check, and "next" is `checkStep`. An "eventually" bounded by messages is false by
the simulator's own choices, as the session holds an effect in flight for as long as it likes, and
fails a read again and again; what is true of an app is "once it is settled", which a check holds
at `sim.quiet()`, and "once the person stops, it ends", which the session's end holds. What is
left of "eventually" is that bound on the end, which is the library's and no world's.

**What it costs to undo.** Little. No world has to change, now or to undo it: `checkStep` is a hook a
world may leave out, as `disturb` and `post` are. Undone, the worlds that declared it hold their
step by hand again, as GitDesk's `holdTime` does. The bound on a session's end is an option of the
simulator with a default; undone, a call that never ends hangs the test again. A history kept in
a file names it: the file's first line, its head, holds the options of the session, every one of
them, so a file written with the bound names `ending`, and a file written without it reads with the
default. Undone, a file that names it is refused as it is read (`readKept`), as the head's reader
(`message_log.valueOf`) refuses a field its type lacks with `error.UnknownField`; such a file is
replayed only on a build that has the option. No log, no function of the C ABI and no shell
changes either way.

## Decision

1. **A world may declare `checkStep(sim, before, after, problems) !void`.** Not `step`, which is
   a hook of an app core's, as one type may be an app core and a world. `before` is the picture the
   check before saw, `after` the one this check sees, each a `Shown` with every window and the
   view model of every open view. It runs after the world's `check`, wherever that runs on a
   picture newer than the one before: after every event that shows one, at the session's end, and
   in a replay of a history and its shrinking, where the history's checks are. It is not run at
   the first check, which has nothing before it. Its problems are a violation as a check's are.
   Several messages may come between two checks, each a step of the app's; `before` and `after`
   span them all, and a property says what may change over any number of them, nothing among it.
2. **A session that has sent its budget finishes within `Options.ending` messages more,** or ends as
   the violation "the session did not finish within N messages after its budget: it holds …", with
   each call the runtime holds, its operation, its step and what it waits for. The default is set
   in the step that builds it from the longest end the library's and GitDesk's sessions take now,
   with room to spare.
3. **No language of properties, and no "eventually" a world declares.** What holds once nothing
   is in flight is held at `sim.quiet()`.
4. **GitDesk holds three properties first:**
   - the history of a branch not checked out lists what it listed before, or the first page git
     gave since; and the comparison shows both sides as before, or as git gave them since: where
     the newest read failed, "one git gave" becomes "the one shown before" (`checkStep`);
   - the diff shown is the one shown before, or one git gave since (`checkStep`);
   - a call that began ends, or asks, once the person stops: a fetch, a push or a read that asks
     for git again and again without end is a violation that names it (the bound on the end, with
     nothing of GitDesk's).

   The time is held already: `holdTime` holds the model's time step by step, and `checkTimes` each
   view to the model's time, which no picture has.

A failure prints as any violation of a check, with the history up to the check where it failed:

```text
seed 12, through a host: in the window Repository #2: the history of refs/heads/topic lists 14
commits, and listed 12 before; git gave no page of it since
  the history, 83 entries:
  …
  failure of #41 at step 1: Git.Failed
    check
```

## Consequences

- To undo: `checkStep` leaves the world's hooks, and a world that declared it holds its property in
  `check`, keeping what it compares itself; `Options.ending` leaves the simulator, and a call that
  never ends hangs a session again. A history kept in a file holds the options in its head, so a
  file written with the bound names `ending`, and one written without it reads with the default;
  once the option is gone, `readKept` refuses a file that names it (`error.UnknownField`), which is
  replayed only on a build that has it. No world has to change, and no log or shell.
- The session keeps two pictures in place of one: the last one shown and the one its check saw
  before. A picture is copied once per event, as now; the copy before is let go of one check later.
- No course changes: `checkStep` reads and chooses nothing, and the bound changes only a session that
  would not have ended.
- An exploration counts nothing new: a property of a step is held where a check is.
- GitDesk's world holds the two properties of a step above; the doc of its simulation
  (`docs/architecture-simulation.md`) no longer lists them as left out.
- A reader of books on the same library, whose page turned is the one before, or one more, or one
  less, writes that as a `checkStep`, as Bombadil writes its counter.

## Considered options

- **Leave it to each world, as `holdTime` does it.** Refused: the session holds the picture before
  in any case, a copy it made itself, and a world that copies the parts it compares has to update
  them at every check, also where its check returns early, as GitDesk's returns while something is
  in flight. It is the way each world does it where it leaves `checkStep` out.
- **`check` is handed the picture before too.** Refused: every world's `check` changes, in GitDesk
  and the library's examples and tests; ADR 0234 makes that hard to undo, for what an optional hook
  does as well.
- **An "eventually within N messages" for worlds, kept by the library as a counter.** Refused: a
  session decides when an effect ends, so a bound of messages fails an app for the simulator's
  choices. A world that wants a count of its own keeps one in its `check` already.
- **A language of properties, as Bombadil's.** Refused: Zig code already says "always" in `check`
  and "next" in `checkStep`, and the part that is new, an "eventually", is false by the session's own
  choices but where it waits for the app to settle, which `sim.quiet()` gives. A language costs a
  type of formulas, a way to say a value read now inside one read later, and a verdict for a
  formula still waiting at a session's end, for no property of GitDesk.
- **A bound of time on the end of a session.** Refused: ADR 0234 refuses a clock, as a limit of
  time fails on a machine under load; a bound of messages does not.

## A cost that grows over a session

The issue 16f9ab7 asks a session to fail where the memory the core holds, or the work of one event,
grows over a window of messages while what is shown stays as large. It is a thing of its own. A
measure is no part of a picture, so neither `check` nor `checkStep` is handed it: the session would
read it after each event, from an allocator of the maker's that counts what the core holds and
from the runtime's count of the view models it built, and keep a window over it, as Bombadil's
leak property keeps one of time. It shares with `checkStep` only the place it is held, after each
event; it is a proposal of its own.

## In the code

- **The simulator** (`uim/src/sim.zig`): `World.of` takes `checkStep` where the world declares it, as it
  takes `check`, with a default that holds nothing. A session keeps the picture its check saw
  before beside `last`, in a second arena the two take turns with, and a replay (`Replay`) does the
  same. `Options.ending` bounds the messages a session sends after its budget (`budgetSent`,
  `idle`), and the violation names the calls the runtime holds.
- **The docs:** `uim/docs/simulation.md`, section 2, the hook, and section 1, how a session ends;
  `uim/docs/architecture.md`, section 5.1.
- **GitDesk:** `test/gitdesk_world.zig` declares `checkStep`; `test/fake_git/world.zig` holds the two
  properties of a step, and `mayShow` hands "the one shown before" where the newest read failed.

## Tried

Nothing was compiled for this proposal. A hook a world may leave out is what `World.of` does now
for `check`, `disturb`, `post` and the rest (`@hasDecl` in `uim/src/sim.zig`); the session copies
each picture shown into `last_arena` as it reacts to an event, and checks with that copy, so the
copy before is the one it lets go of today.

## Relations

- Answers the issues 20417c5, "A simulation holds a property of a step", and 5024950, "A simulation
  holds a property over the states that follow, within a bound": the second by the session's end
  and `sim.quiet()`, with no hook of its own.
- Rests on [ADR 0234](0234-the-simulation-and-what-a-world-implements.md): a hook a world may
  leave out; a session needs no clock.
- Impacts 9ccd03e, "The history of a branch not checked out, and a comparison": its "as it was".
- Impacts 7d8f86a, "The simulation does not catch an app core that ignores a minute it got": held
  already, with no property of a step.
- Near 16f9ab7, "A simulation fails where memory or the cost of an event grows over a session":
  a proposal of its own.
- Taken from Bombadil's specification language, its idea and not its names.
