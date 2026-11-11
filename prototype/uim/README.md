# uim – Python reference for the GitDesk UI runtime

The executable reference for [the architecture](../../docs/architecture.md) and
[the machine format](../../docs/ux/ui-machine-format.md). It runs
[`docs/ux/gitdesk-ui.json`](../../docs/ux/gitdesk-ui.json) and checks it. It only needs the
Python 3.9+ standard library. The Zig core should behave the same way.

| File | Layer | Purpose |
|---|---|---|
| `uim.py` | generic library | `Machine` (loader and checker); `Runtime`, which is pure (`send`, `edit`, `resolve`, `take_started`, `start_task`, `progress`, `cancel`, `notify`, `refresh`, `slice`); the `App` hooks; `Host`, which runs requests through injected executors (an executor may return `DEFER` to finish later); the events; a JSON Schema subset validator; and the `check` and `fmt` commands |
| `gitdesk_app.py` | GitDesk app core (pure) | Model, the projection to live state, request builders, reducers, view models, form validators |
| `fake_executors.py` | IO side (fakes) | `FakeGit`: an in-memory repository answering core requests. `hold` keeps a request in flight, and `complete` finishes it later. It also supports cancelling, versioned snapshots, and a long history for paging. `FakeShell` handles platform effects. `gitdesk_host()` wires them up |
| `demo.py`, `tour.txt` | a pretend shell | Click through the UI, interactively or from a script. Shows every effect request and which executor ran it |
| `sim.py` | generic library | `Simulator`: sends random messages from one seed and checks invariants after each. `AppSim` is what a project tells it: payload values, changes from outside, its own invariants |
| `gitdesk_sim.py` | simulation for GitDesk | `GitDeskSim`, and a command that runs many seeds |
| `test_simulation.py` | simulation tests | GitDesk under random sessions, and planted bugs that the simulator must find |
| `test_uim.py` | runtime tests | Format behaviour plus requests, resolve, busy handling, operations without a request, notify |
| `test_gitdesk_app.py` | app-core journeys | The test acts as shell and executor: it checks each request and resolves it with a prepared result. No fake git |
| `test_gitdesk_e2e.py` | integration | `Host` + app core + fake executors |
| `test_gitdesk_concurrency_and_scale.py` | concurrency and scale | Operation modes, tasks, stale snapshots, progress, cancelling, typed requests and results, history paging (architecture.md §7) |

## Run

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

| Command | Effect |
|---|---|
| `:edit <FormId> field=value` | A form edit, the way a shell sends it to the core's view model |
| `:git attr=value` | Change the fake repository, then report it like a file watcher (e.g. `:git remote_ahead=1`) |
| `:set path=value` | Change the app model directly (e.g. `:set settings.prompts.forcePushing=false`) |
| `:fail Op.X Error.Name` | Make the next git request for that operation fail |
| `:task AutoFetch` | Start a background task, as the host's timer would |
| `:hold Op.X` | Keep the next git request for that operation in flight |
| `:progress Op.X field=value` | Report progress for a held request |
| `:finish Op.X` | Let a held request finish |
| `:cancel Op.X` | Cancel a held request |
| `:slice commits 100 20` | Read a window of a long list (a view-model call) |
| `:global` | List the global actions |
| `:model` | Print the app model |
