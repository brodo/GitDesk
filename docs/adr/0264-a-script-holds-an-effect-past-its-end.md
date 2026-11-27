# A script holds an effect past its end

Someone writes a script of a session for an exploration (`Simulation(M).Script`,
[uim/docs/architecture.md](../../uim/docs/architecture.md), section 5.1) to bring it to a
call that waits at a later step, so that a report late for the step the call left comes and the
runtime must refuse it as stale. A step of a script sends a message or ends an effect, and
none leaves an effect of the shell's in flight: the call of the last step runs to its end, and a
late report comes behind the script only where a round's coins make two effects in a row the
shell's. GitDesk's `stale` of `Git.Apply`, under a commit of picked lines, is reached so, by
chance. Beside it, a round that goes on from the end of a script aims its late report at the
effects a call asked for after the place in the round that kept the prefix, and the script's
own round sends nothing after its end: it has none to aim at, and aims at any.

## Decision

- **A step holds an effect** (`Step.hold`, with the effect's name): the effect, which a call
  asked for, stays in flight past the step and past the script. The session plays the shell for
  it from its start, as for an effect a step ends, keeps it when the call asks for it while the
  hold is the next step, and from the script's end treats it as any effect of the shell's it
  holds: it ends it, fails it, reports its progress or a report late for a step its call left,
  as it chooses. A hold of an effect no call asked for, with no executor's outcome to come,
  fails the script, naming the step ("hold Bolt: no call asked for Bolt"). A hold sends no
  message, and counts in none of the script's messages.
- **A script parks a call by ending a step and holding the next:** `effect` ends the step as
  the shell, so it is one a report can be late for, and `hold` keeps the call at the next. A round
  from the script's end prefers the report late for an effect none was late for, as any round
  does, and so reaches `stale` of it behind the script.
- **The end of a script learns what is asked after it from the rounds that go on from it**
  (`Explorer.learnAfter`): each such round adds the effects a call of its session first asked
  for after the place to the end's, which a later round from there aims a late report at three
  times in four, as it aims at those a prefix's own round asked for after its place. A prefix
  that is no script's end keeps those of the round that kept it.
- **GitDesk** has two scripts that park a call (`test/scripts.zig`): the line of `app.js` picked
  to commit, the commit sent, `Git.Apply` ended as the shell and `Git.Commit` held; and the
  repository settings giving the repository its first remote with a name and email of its own
  config, `Git.SetLocalConfig` ended as the shell and the `Git.Push` that publishes held. The
  second holds `stale` of `Git.SetLocalConfig`, which rounds reach as rarely as that of
  `Git.Apply`, and which an exploration whose courses moved missed on every seed.

The library's suite holds it on the vault of `uim/test/scripts_test.zig`, whose `bolt` counts
and then bolts the door in one call: behind the script that only opens the vault, 24 rounds of
seed 1 send no report late for the count, and behind the one that holds the bolt after its count
they do, with a prefix that names the script.

## Considered options

- **A script that ends with the effect in flight, whatever its last step is.** Every effect of
  the shell's at a script's end would stay, and a script that ends where a call happens to wait
  changes what rounds from it do by an accident of its last steps; a hold says which.
- **Holding the effect by the session's coins after the script** (`Options.hold_chance`) as it
  holds any: the session answers an effect of the shell's at once as likely as not, so a script
  could not count on the call being parked as the round begins.
- **The end of a script aiming at the effects its held calls wait at.** Those were asked for
  before the place, and are the shell's already: a report is late for a step a call left, not for
  the one it waits at, so the aim would add nothing.
- **Learning what is asked after a place from every round that goes on from any prefix.** It
  changes how every exploration aims, where the issue is the end of a script alone, whose own
  round asks nothing after it.

## Consequences

- To undo: the `hold` case of `Step` goes, with `scriptHold` and its part in `stepEnds` and in
  the shells a script's session plays, `learnAfter` goes, and GitDesk's script that holds the
  commit goes; `stale` of `Git.Apply` comes by chance again. No world implements anything for it,
  no format of a log or of a history changes, and no header or shell sees it.
- A world needs nothing more: the hold is the session's, and the world's `execute` runs the
  effect when the session ends it, as for any effect of the shell's.
