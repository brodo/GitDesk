# uim – Python reference for the GitDesk UI runtime

The executable reference for the architecture of [the library](../../uim/docs/architecture.md)
and of [GitDesk](../../docs/architecture.md), and for
[the machine format](../../uim/docs/ui-machine-format.md). It runs
[`docs/ux/gitdesk-ui.json`](../../docs/ux/gitdesk-ui.json) and checks it. That file is the JSON
form of GitDesk's machine, [`docs/ux/gitdesk-ui.ziggy`](../../docs/ux/gitdesk-ui.ziggy): the
prototype doesn't read Ziggy, so `zig build json` writes the copy. It only needs the
Python 3.9+ standard library.

The prototype is frozen ([ADR 0029](../../docs/adr/0029-the-python-prototype-is-frozen.md)): the
Zig library in [`uim/`](../../uim/README.md) is the reference for the format, and the prototype
doesn't follow its changes. GitDesk's app core is ported to Zig from `gitdesk_app.py`.

- `uim.py`
  - Layer: generic library
  - Purpose: `Machine` (loader and checker); `Runtime`, which is pure (`send`, `edit`, `resolve`,
    `take_started`, `start_task`, `progress`, `cancel`, `notify`, `refresh`, `slice`); the `App`
    hooks; `Host`, which runs requests through injected executors (an executor may return `DEFER` to
    finish later); the events; a JSON Schema subset validator; and the `check` and `fmt` commands
- `gitdesk_app.py`
  - Layer: GitDesk app core (pure)
  - Purpose: Model, the projection to live state, request builders, reducers, view models, form
    validators
- `fake_executors.py`
  - Layer: IO side (fakes)
  - Purpose: `FakeGit`: an in-memory repository answering core requests. `hold` keeps a request in
    flight, and `complete` finishes it later. It also supports cancelling, versioned snapshots, and
    a long history for paging. `FakeShell` handles platform effects. `gitdesk_host()` wires them up
- `demo.py`, `tour.txt`
  - Layer: a pretend shell
  - Purpose: Click through the UI, interactively or from a script. Shows every effect request and
    which executor ran it
- `sim.py`
  - Layer: generic library
  - Purpose: `Simulator`: sends random messages from one seed and checks invariants after each.
    `AppSim` is what a project tells it: payload values, changes from outside, its own invariants.
    `shrink` reduces a violation to a short sequence of replayable steps
- `gitdesk_sim.py`
  - Layer: simulation for GitDesk
  - Purpose: `GitDeskSim`, and a command that runs many seeds
- `test_simulation.py`
  - Layer: simulation tests
  - Purpose: GitDesk under random sessions, and planted bugs that the simulator must find
- `test_uim.py`
  - Layer: runtime tests
  - Purpose: Format behaviour plus requests, resolve, busy handling, operations without a request,
    notify
- `test_gitdesk_app.py`
  - Layer: app-core journeys
  - Purpose: The test acts as shell and executor: it checks each request and resolves it with a
    prepared result. No fake git
- `test_gitdesk_e2e.py`
  - Layer: integration
  - Purpose: `Host` + app core + fake executors
- `test_gitdesk_concurrency_and_scale.py`
  - Layer: concurrency and scale
  - Purpose: Operation modes, tasks, stale snapshots, progress, cancelling, typed requests and
    results, history paging (architecture.md §7)

## Run

After an edit to `docs/ux/gitdesk-ui.ziggy` or its types, `docs/ux/gitdesk-ui.ziggy-schema`:

```bash
zig build fmt
```

```bash
zig build json
```

```bash
python3 prototype/uim/uim.py check docs/ux/gitdesk-ui.json
```

```bash
python3 -m unittest discover -s prototype/uim -t prototype/uim
```

```bash
python3 prototype/uim/gitdesk_sim.py
```

```bash
python3 prototype/uim/gitdesk_sim.py --seed 7 -v
```

```bash
python3 prototype/uim/demo.py
```

```bash
python3 prototype/uim/demo.py < prototype/uim/tour.txt
```

In the demo, an action takes its payload as `key=value` fields, as in
`changes.file.select path=app.js`. These commands are also available:

- `:edit <FormId> field=value`: A form edit, the way a shell sends it to the core's view model
- `:git attr=value`: Change the fake repository, then report it like a file watcher (e.g.
  `:git remote_ahead=1`)
- `:set path=value`: Change the app model directly (e.g. `:set settings.prompts.forcePushing=false`)
- `:fail Op.X Error.Name`: Make the next git request for that operation fail
- `:task AutoFetch`: Start a background task, as the host's timer would
- `:hold Op.X`: Keep the next git request for that operation in flight
- `:progress Op.X field=value`: Report progress for a held request
- `:finish Op.X`: Let a held request finish
- `:cancel Op.X`: Cancel a held request
- `:slice commits 100 20`: Read a window of a long list (a view-model call)
- `:global`: List the global actions
- `:model`: Print the app model
