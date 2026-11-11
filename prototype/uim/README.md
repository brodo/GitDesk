# uim – Python reference for the GitDesk UI machine

The executable reference for [the machine format](../../docs/ux/ui-machine-format.md). It runs
[`docs/ux/gitdesk-ui.json`](../../docs/ux/gitdesk-ui.json) and checks it. It only needs the
Python 3.9+ standard library. The Zig core should behave the same way.

| File | Purpose |
|---|---|
| `uim.py` | Loader, checker and runtime: `Machine`, `Session`, the events `Shown`, `Rejected`, `Finished` and `Failed`, and a JSON Schema subset validator. It also has a command line: `check` and `fmt` |
| `fakeworld.py` | A fake core: live state, operation effects, form validators, error injection |
| `demo.py`, `tour.txt` | A terminal demo for clicking through the UI, interactively or from a script |
| `test_uim.py` | Tests for the format's behaviour: the view stack, availability, payloads, params, errors, checks |
| `test_gitdesk_ui.py` | User scenarios run against the real machine |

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
`changes.file.select path=app.js`. The list of available actions shows each action's fields; a
field marked `?` is optional. These commands are also available:

| Command | Effect |
|---|---|
| `:edit <FormId> field=value` | Edit a form, the way a shell sends field edits to the core's view model |
| `:set path=value` | Change the fake core's state |
| `:fail Op.X Error.Name` | Make the next call of an operation fail with that error |
| `:global` | List the global actions |
| `:state` | Print the live state |
