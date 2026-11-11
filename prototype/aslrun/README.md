# aslrun – Python prototype of the GitDesk UI runtime

A small [Amazon States Language](https://states-language.net) interpreter that runs
[`docs/ux/gitdesk-ui.asl.json`](../../docs/ux/gitdesk-ui.asl.json). It only uses the Python 3.9+
standard library. It is a reference for the Zig core's state-machine runtime.

| File | Purpose |
|---|---|
| `aslrun.py` | The interpreter. Supports Task, Choice, Pass, Succeed and Fail, plus `Catch`, `InputPath`, `OutputPath` and `ResultPath`. Choice rules can use the comparison operators, type tests, `IsPresent`, and `And`/`Or`/`Not`. It rejects anything else when loading a machine |
| `fakeworld.py` | A fake core: the live `$.app` / `$.repo` / `$.settings` state, operation handlers, and error injection |
| `demo.py`, `tour.txt` | A terminal demo for clicking through the UI. It can run interactively or from a script |
| `test_aslrun.py` | Tests for the interpreter's behaviour |
| `test_gitdesk_ui.py` | User scenarios run against the real machine |

## How it maps to the core

Tasks whose `Resource` starts with `gitdesk:ui/` pause the execution: `start()` / `send()`
return `ViewRequested(view, input)`. The shell renders the view and answers with
`send({"action": ..., ...payload})`. Every other Task calls a handler. To send an execution
through a `Catch` route, a handler raises `TaskError("Git.MergeConflict", cause)`.

`is_available(result)` reports whether an action would do anything in the current state. It
dry-runs the guard states without side effects. `send()` uses it to reject unavailable actions:
it returns `ActionRejected`, nothing runs, and the view stays pending. Shells use the same call to
grey out widgets.

Forms work the way the Zig core should handle them.
- `world.edit_form("CreateBranchDialog", name="feature x")` stands in for a field edit sent to
  the view model. It doesn't go through `send()`.
- The validators in `fakeworld.py` play the role of the core's view-model validators. They
  publish `$.forms.<FormId>` with `valid`, `errors` and `hints`. One hint is the sanitized
  branch name ("Will be created as feature-x").
- The machine only checks the `valid` flag, so `dialog.submit` is unavailable until the form is
  valid.
- Operations validate again at submit and raise `Form.Invalid` if the world has changed in the
  meantime.
- In the demo, `:edit <FormId> field=value` edits a form.

There is one extension to ASL. `live_state()` is merged over the top-level data each time a state
is entered, because `$.repo` and the other top-level keys are views of the core's state, not data
that flows through the machine.

## Run

```bash
python3 -m unittest discover -s prototype/aslrun -t prototype/aslrun
```

```bash
python3 prototype/aslrun/demo.py
```

```bash
python3 prototype/aslrun/demo.py < prototype/aslrun/tour.txt
```
