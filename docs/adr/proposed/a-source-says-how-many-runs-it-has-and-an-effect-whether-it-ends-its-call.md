# A source says how many runs it has, and an effect whether it ends its call

An exploration has a point for each source with a type of request, two of its runs on at once
(`source_twice`), and one for each effect, a report for a step that asked for it refused as
stale after its call went on to a later step (`stale`): `Simulation(M).points` makes both from
the machine's tables (`uim/src/sim.zig`, `twice_places` and `layout.stale`).

- **Two runs on.** `Runtime.turn` (`uim/src/runtime.zig`) tells the probe of `source_twice`
  where two runs of a source are on after it turned them for the requests the app core's
  `sources` hook gives, a `[]const M.SourceRequestOf(source)`. It turns off the runs whose
  request is gone before it turns on the new ones, so an app core that gives at most one request
  never has two on, also where the request changes. Whether it gives one is in the hook's code.
- **A stale report.** `Simulator.lateReport` reports for a step kept in `passed`.
  `Simulator.pass` keeps a step only where the runtime still holds its call after the step ended
  (`turnOf`), and `prunePassed` lets go of one whose call ended. So `stale` of an effect is
  reached only where a call asks for another effect after one of it ended, with a result or an
  error. A report for a call that ended is not stale: `Runtime.wrongStep` takes no call the
  runtime no longer holds, and `resolve` takes the report as late and shows the top view again.
  What a call asks for next is what `step` answers (`advance`), an `M.Next(op)`, a union of
  every effect the operation lists, whatever ended
  ([ADR 0060](../0060-an-operation-is-steps-the-app-core-orders-and-an-executor-runs-one-effect.md)).
  An operation that lists one effect may ask for it again, as a page after a page.

The library can't tell either from the machine. Both depend on a hook of the app core, which
reads the live model: Zig can't call it at compile time (a spike that calls such a hook in a
`comptime` block fails with "unable to resolve comptime value"), and `Simulation(M)` builds its
points from the machine alone, with no type of the app core.

Neither costs an exploration its rounds: nothing seeks a second run, and the late reports that
come first (`passedUnreported`, `lateFor`) are of steps kept in `passed`. Each is a point no
round reaches. The project lists it among those, and an exploration with one runs every round
of its budget: `explore` goes on while `ex.count() < points.len`. `test/simulation_test.zig`
lists 14 points no round can reach: `source_twice` of `Fetch.Due`, `Folder.Watch` and
`Clock.Minute`, as GitDesk's `App.sources` (`src/app.zig`) gives each one request; `stale` of
nine effects that are the last step of every call that asks for them (`State.Welcomed`,
`State.Open`, `State.Settings`, `Notifications.RequestPermission`, `Updates.Check`,
`CLI.Install`, `External.Open`, `Clipboard.Copy`, `Git.RepositorySettings`); and `Form.Invalid`
of `Op.Merge` and `Op.CherryPick`, which neither is.

## Decision

- **A source with a type of request says how many runs it has:** `def.Source.runs`, an enum,
  `.one` by default, or `.many`:

  ```zig
  .{ .name = .@"Folder.Watch", .starts = &.{.ReadChanges}, .when = .repositoryOpen, .request = t.Folder },
  .{ .name = .@"Mail.Watch", .posts = &.{.arrived}, .request = Mailbox, .runs = .many },
  ```

- **The app core's `sources` hook answers by it,** an `M.SourceRequestsOf(source)`: `?R` for a
  source of one run, `[]const R` for one of many, where `R` is its type of request. The runtime
  turns either into the requests `turn` reads. A source of one run is on at most once by the type
  of its hook, and has no `source_twice` point. A source without a type of request is on at most
  once, as it is; `uim/src/check.zig` refuses `.many` on it.
- **An effect says whether it ends every call that asks for it:** `def.Effect.ends_call`,
  `false` by default:

  ```zig
  .{ .name = .@"Note.Upload", .request = Upload, .ends_call = true },
  ```

- **After a step of such an effect, the call ends.** `step`, handed how it ended, with a result
  or an error, `Cancelled` among them, answers `done` or `fail`. Where it asks for an effect, the
  runtime asks for none and ends the call with `Internal`, as a `fail` it answered, and the
  simulator's generic invariant that no operation ends in `Internal` reports it, in a journey as
  in an exploration. An effect that ends its call has no `stale` point.
- **What no round can reach is said in two places.** What the machine says makes no point: an
  action whose condition can't hold in a view
  ([ADR 0077](../0077-a-condition-names-the-variables-it-reads.md)), a source of one run on twice,
  a report late for an effect that ends its call, and a way of a route no place can take
  ([the ways of a route are tried](the-ways-of-a-route-are-tried-and-a-project-names-the-points-no-round-can-reach.md)).
  What only the app core keeps out, the project names to the exploration, as that proposal
  says. A runtime holds what the machine says in every session; what a project names, an
  exploration holds as far as its rounds go.

In GitDesk:

- **Its three sources have one run each:** `App.sources` answers `?uim.Every` for `Fetch.Due`
  and `Clock.Minute`, and `?t.Folder` for `Folder.Watch`, null where no working tree is open.
- **The nine effects end their calls,** as `test/simulation_test.zig` says of them.
- **Its list of points no round can reach keeps two,** `Form.Invalid` of `Op.Merge` and of
  `Op.CherryPick`, of 14.

## Considered options

- **As it is.** The project lists a point the machine could rule out, with why, and an
  exploration with such a point runs every round of its budget.
- **The project names them all,** as the proposal on the ways of a route lets it, and the
  machine says nothing. That a call ends after an effect holds then as far as an exploration's
  rounds reach, where the runtime holds it in every session once the machine says so; and that a
  source has one run is the type of what its hook answers, which a list can't make it.
- **The library reads the hook's type:** `@TypeOf` of a call of `sources` gives `?R` or
  `[]const R` without running it (tried in the spike). The points are built from the machine,
  with no type of the app core, and the hook's form would be a declaration the machine doesn't
  show.
- **The library runs the hooks at compile time.** They read the live model, which compile time
  doesn't have.
- **`stale` covers a report for a call that ended.** That is another branch of the runtime: a
  report of a call that ended is taken as late, and the top view shown again. The point would
  no longer say that a report for a step left was refused for the effect.
- **`step`'s answer typed by the effect that ended,** with only `done` and `fail` after one that
  ends its call: `step` would take the effect at compile time, and every app core's `step`
  would change its form, for one point of an effect.
- **The operation says after which of its effects its calls end,** `Operation.ends_after`. It
  can say an effect ends the calls of one operation and not those of another; the point is of
  the effect, and an effect that ends its call in six operations, as `State.Open` does, would be
  named six times.
- **Two fields, `request` for a source of one run and `requests` for one of many.** One of the
  two must be null, and nothing names the default.
- **`runs` defaulting to `.many`,** as a source runs now. A source of one run, the more common,
  would say so each time, and the point is made where nothing was said.

## Consequences

- To undo: `runs` and `ends_call` go, the hook answers a list for every source, and the runtime
  takes any step after any effect. Not hard: the C header, the format of a log, the settings a
  shell passes and what a world implements don't change. The digest of a machine with a source
  or an effect changes with its tables, so a log recorded on one side is refused on the other,
  as with any change of the tables.
- `uim/src/def.zig`: `Source.runs`, `Runs`, `Effect.ends_call`. `uim/src/compile.zig` puts both
  in the tables, with a table of the effects, and gives `M.SourceRequestsOf`;
  `uim/src/digest.zig` hashes them with the tables. `uim/src/check.zig` refuses `.many` on a
  source without a type of request.
- `uim/src/runtime.zig`: the `sources` hook answers `M.SourceRequestsOf(source)`; `advance`
  ends a call with `Internal` where `step` asks for an effect after one that ends its call.
- `uim/src/sim.zig`: `twice_places` counts the sources of many runs; `points` has `stale` only
  for the effects that don't end their call, and `pointIndex` gives null for the others.
- `uim/test/`: a source of one run whose request changes is never on twice; `step` asking for an
  effect after one that ends its call ends the call with `Internal`; an exploration of a machine
  with an effect that ends its call and a source of one run lists neither point. The machines of
  `uim/test/` whose sources give two requests say `.many`.
- `uim/docs/ui-machine-format.md` says it in its sections on sources and on effects;
  `uim/docs/architecture.md` in §5.1 (the points) and where it names the `sources` hook. ADR 0156
  and ADR 0161 are brought in line where they say a source with a type of request is on twice
  and an effect has a point no round reaches.
- In GitDesk, `src/machine.zig` marks the nine effects; `src/app.zig`'s `sources` answers an
  optional for each source; `test/simulation_test.zig` lists the two points left, and
  `docs/architecture.md` §5.1 says what makes them out of reach. TODO.md's entries "A report late
  for a step is a point of every effect" and "A source on twice is a point of every source with
  a type of request" go.

Tried first, in a spike outside the repository:

- A hook answering `?R` for a source of one run and `[]const R` for one of many, its type chosen
  by the source's declaration, and the runtime's side turning either into a list: it compiles,
  and `@TypeOf` of the hook's call is `?R` without running it.
- A hook that reads its app core, called at compile time: refused, "unable to resolve comptime
  value".

Tried against GitDesk when built: its journeys and its exploration with the nine effects marked,
which end no call with `Internal` if each is the last step of every call that asks for it.
