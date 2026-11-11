# uim – Python reference for the GitDesk UI runtime

The executable reference for [the architecture](../../docs/architecture.md) and
[the machine format](../../docs/ux/ui-machine-format.md). It runs
[`docs/ux/gitdesk-ui.json`](../../docs/ux/gitdesk-ui.json) and checks it. It only needs the
Python 3.9+ standard library. The Zig core should behave the same way.

| File | Layer | Purpose |
|---|---|---|
| `uim.py` | generic library | `Machine` (loader and checker), `Runtime` (pure: `send`, `resolve`, `notify`, `refresh`), the `App` hooks, `Host` (runs requests through injected executors), the events, a JSON Schema subset validator, and the `check` and `fmt` commands |
| `gitdesk_app.py` | GitDesk app core (pure) | Model, the projection to live state, request builders, reducers, view models, form validators |
| `fake_executors.py` | IO side (fakes) | `FakeGit` (an in-memory repository answering core requests), `FakeShell` (platform effects), `gitdesk_host()` |
| `demo.py`, `tour.txt` | a pretend shell | Click through the UI, interactively or from a script. Shows every effect request and which executor ran it |
| `test_uim.py` | runtime tests | Format behaviour plus requests, resolve, busy handling, operations without a request, notify |
| `test_gitdesk_app.py` | app-core journeys | The test acts as shell and executor: it checks each request and resolves it with a prepared result. No fake git |
| `test_gitdesk_e2e.py` | integration | `Host` + app core + fake executors |

## Run

```bash
python3 prototype/uim/uim.py check docs/ux/gitdesk-ui.json
```

```bash
python3 -m unittest discover -s prototype/uim -t prototype/uim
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
| `:global` | List the global actions |
| `:model` | Print the app model |
