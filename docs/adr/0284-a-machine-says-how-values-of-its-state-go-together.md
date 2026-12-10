# A machine says how values of its state go together

## What a person sees

The person here writes an app on the library and runs its simulation: an exploration of many
seeds, which says what of the app no seed reached.

**What happens now.** Every way an action can be withheld, in every view that offers it, is a place
the simulation must reach: "Push is withheld: HEAD is detached", in the main view and in Stashed
Changes alike. Some of them no session can reach, for what the app knows of its own data: Stashed
Changes is shown only while there is a stash, and git has a stash only on a branch with a commit,
so Push is never withheld there for a detached HEAD. The library sees none of it. The exploration
reports those places as missed, and the person lists each one by hand, place by place, in the
simulation's list of what no session reaches, with a comment that says why. GitDesk keeps 22 such
places for Stashed Changes alone, and one for the menu of a changed file. The list is believed:
nothing checks that the reason in the comment is true. Had git, or the fake git of the
simulation, ever reported a stash beside a detached HEAD, nothing would have said so.

**What GitHub Desktop and Tower do.** Nothing of the kind: they are no libraries and have no
simulation.

**What is recommended.** The person states the fact once, beside the machine, as a condition the
machine says always holds:

```zig
.conditions = &.{
    .{ .name = .stashOnBranch, .reads = &.{ .window(.@"repo.hasStash"), .window(.@"repo.tip") } },
},
.relations = &.{.{ .always = .stashOnBranch }},

pub fn stashOnBranch(hasStash: bool, tip: Tip) bool {
    return !hasStash or tip == .branch;
}
```

Then the simulation knows it. In a view that requires a stash, a reason that needs HEAD off a
branch is no place to reach, and the person lists nothing. Where the person still lists one, the
build says why it is no place:

```text
Maker.never: .{ .reason = .{ .view = .StashView, .reason = .{ .canPush = .detached } } } is not a
point of the machine: the relation stashOnBranch, with the requires of StashView rules it out
```

And the fact is checked, not believed: the simulation holds it of every view it shows, after every
message, so a session in which it breaks fails there, as any other fault does:

```text
seed 14971601782005023387, through a host: the relation stashOnBranch doesn't hold in Home
  round 4 of the exploration of seed 1; its session runs again by: courseTurns(…)
  the history, 127 entries: …
```

Why: a fact of the app's data is what makes these places unreachable, and the person knows it as
one sentence; the list of places is that sentence multiplied by every view and every reason, kept
by hand and checked by nothing. Stated once, it is read by the trial the library already runs over
each condition, and held by the check the simulation already runs after each message.

**What it costs to undo.** The relations go from the machine, and the places they ruled out come
back as places to reach, which the person lists by hand again, as today. Nothing in the header, the
C ABI, a log or a file on disk holds a relation.

## Decision

1. **A machine names its relations,** `relations`, a list beside its conditions. A relation is a
   condition the machine declares, without reasons, that always holds: `.{ .always = .name }`. It
   reads what a `requires` reads: the live state, a window's, the view, a param of the view and a
   projection of one. It stands in every open view that holds each param it reads.
2. **The trial of an action's condition in a view tries only the values the facts of the view
   leave:** the view's `requires`, and each relation that stands there, where it reads a variable
   the condition reads, or one another such fact reads. Each combination of their values in which
   a fact doesn't hold is left out. A reason no combination left gives is no reason of the
   condition in the view, so no point of the simulation; where no combination left holds, the
   action is not available there, as for any condition that can't hold in a view. The facts that
   read a variable in common are tried as a group, apart from the condition, and leave the
   combinations of the condition's variables they read in which they can all hold; the condition
   is tried with those alone, so what the facts rule out is never counted, and a condition of more
   than `tried_values` combinations is tried where the facts leave at most that many. A group of
   facts with a variable of many values, or more than `tried_values` combinations, is left out of
   the trial; a condition with a variable of many values, or more than `tried_values`
   combinations left, is tried without the facts.
3. **The simulator holds each relation of every open view,** at each event, beside the generic
   invariants: a relation that doesn't hold is a violation that names it and the view.
4. **What rules a point out is named:** `M.conditions.ruledOut(view, owner, place, reason)` and
   `Simulation(M).whyNoPoint(point)` name the facts, and a maker's `never` that lists such a point
   doesn't compile, with them named.

## Consequences

- To undo: the machine's `relations` go, with the library's field, its trial under facts and its
  check; the places they ruled out are points again, which a project's `never` lists by hand. No
  hook, no header, no log and no file of the app changes, now or then. A relation that is false
  makes an action absent where its condition would hold; the simulation fails on it first.
- A relation is believed by the trial and checked by the simulation alone. The app as it ships
  reads it nowhere but in what the compiled machine says can hold.
- The trial grows: a condition is tried over the variables of the facts that bear on it too, at
  compile time, in each view. GitDesk's largest, Pull in Stashed Changes, goes from 294 to 588
  combinations, within `tried_values`.
- A condition that reads a param of many values, as a commit's sha, is tried by nothing, under
  facts or not: every reason of it stays a point in the view, and no relation removes one.

## Considered options

- **An implication of values,** `.{ .implies = .{ .read = .window(.@"repo.hasStash"), .is =
  &.{.true}, .then = .window(.@"repo.tip"), .in = &.{.branch} } }`. It needs no function, and the
  library can print it whole. Refused: it says one shape, "where this is one of these, that is one
  of those", of two variables and their values by name; a fact of three variables, or of the view
  and a param, is several, or can't be said. The values are named as enum literals, which the
  compiler checks only as the trial reads them. A condition says every such shape, reads what a
  condition reads, and is the one way the machine already states a fact of its state.
- **A predicate the app core answers,** by a hook, as it answers a projection. It could read the
  model whole. Refused: the library learns its answer only at run time, so the trial at compile
  time can leave out nothing; it is an assertion of the app core's, which `uim.Always` already is.
- **A narrower `requires`,** Stashed Changes requiring a stash on a branch, read by the trial with
  no new field. Refused: the view would then close on HEAD leaving the branch by itself, where the
  app means that never to happen alone; a broken fact would close a view quietly in place of
  failing a session; and a fact of the data, as a file's row listing a change only while the
  repository has changes, is no ground of a view.
- **The runtime asserting each relation with `uim.Always`,** in a test build. It holds the
  relation in a journey too, where no simulator runs. Not chosen for the simulation: the process
  ends at the assertion, so the session is named but not made shorter, and the simulator holds
  every other invariant the machine gives as a violation. Left open for journeys, below.

## Left open for the build

- **Where the requires counts without relations.** The trial reads a view's `requires` only in a
  machine that names relations. It is as true in every machine: a view whose `requires` rules a
  reason out never gives it. Read always, it removes points from machines that name no relation,
  and a `never` that lists one stops compiling, as above.
- **Journeys.** A journey drives the runtime without the simulator; whether the runtime asserts the
  relations of each state it shows in a test build, and how that keeps out of the simulator's way.
- **The digest.** A relation changes which actions can be available, so the machine's digest takes
  it in.
- **The checks of the machine:** a relation names a condition the machine declares, without
  reasons, that reads nothing only a place has (the payload, the context, an error); in the spike
  the compiler refuses these where the trial reads them.
- **A window's values.** The spike's relations read the live state and a projection; one that
  reads a window's state is read as a `requires` reads it, and is tried in the build.

## In the code

- **The library:** `uim/src/def.zig`, `Machine.relations`; `uim/src/compile.zig`, the trial under
  facts, `conditions.relations`, `brokenRelation` and `ruledOut`; `uim/src/sim.zig`, the check of each
  open view and `whyNoPoint` in the message of `never`; `uim/src/check.zig`, the checks above.
- **The docs:** `uim/docs/ui-machine-format.md`, section 6, a section on relations, and section 3.3,
  what a `requires` rules out; `uim/docs/architecture.md`, section 5.1, and
  `uim/docs/simulation.md`, section 5, what has no point.
- **GitDesk:** `src/machine.zig`, two relations; `test/gitdesk_world.zig`, 23 entries of the
  maker's `never` and their comments go.

## Tried

The spike, the commit b42c8a44, tries both forms on a small machine: HEAD on a branch, on one
without a commit or detached, a rebase that may wait, and Stashed Changes requiring a stash.
Without a relation, each reason of Push is a point in Stashed Changes, and an exploration misses
the two off a branch. With the relation, as a condition or as an implication, they are no points,
an exploration of a core that keeps it reaches every point, and a core that keeps its stash as
HEAD leaves the branch fails a session with the relation named. A menu of a changed file shows
the relation of a projection and the state, which only the condition says.
`uim/test/relations_test.zig` holds the same of the condition, of the state, of a window's state
and of a projection.

## For GitDesk

Of the 41 points the maker's `never` lists (`test/gitdesk_world.zig`):

- **22, Stashed Changes off a branch** (`stash_off_branch`): the reasons of HEAD detached, waiting
  in a rebase and on a branch without a commit, of the remote's actions, the current branch's and
  the stash's. One relation, a stash only on a branch with a commit
  ([ADR 0247](0247-a-stash-is-of-the-branch-it-was-made-on-as-github-desktop-marks-it.md)),
  removes all 22, in either form; the reason of a new branch while a rebase waits stays, as it
  should. The issue says 20; the list holds 22.
- **1, no change in the menu of a changed file:** a file the status lists as changed is a change
  of the repository. A relation of the projection and the state, which the condition says and the
  implication doesn't.
- **13, the menu of a commit** (no commit selected, a move under way): not by either. Each condition
  reads the commit's sha, a string, so it is tried by nothing, and its reasons all stay points.
- **5, of operations and windows** (a form invalid at a merge and a cherry-pick, a late report of
  the identity, closing About and Keyboard Shortcuts): of what the app core does, not of the state.

The condition removes 23 of 41, the implication 22.

## Relations

- Answers the issue 5dbcb3c, "A machine can say how values of its state go together, and the
  library leaves out points that can't be reached so".
- Rests on [ADR 0230](0230-the-ui-machine-and-its-format.md), the machine and its conditions,
  on [ADR 0205](index.md#0205), the points no round can reach, and on
  [ADR 0247](0247-a-stash-is-of-the-branch-it-was-made-on-as-github-desktop-marks-it.md), the
  stash of a branch, which is the relation GitDesk would state.
- Impacted by gap ce2c4d9, "Stashed Changes' reasons off a branch are reached only by a status git
  never gives": its points are the 22 above.
- Impacts [ADR 0285](0285-a-world-may-hold-a-property-of-a-step.md), a property of a step: a
  relation is a property of one picture, which the machine states and the simulator holds; that
  proposal's are of two.
