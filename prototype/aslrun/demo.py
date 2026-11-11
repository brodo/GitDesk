"""Click through the GitDesk UI state machine in a terminal.

    python3 prototype/aslrun/demo.py                      # interactive
    python3 prototype/aslrun/demo.py < prototype/aslrun/tour.txt   # scripted

At each view the demo shows the view name and comment, which of its actions are available right now,
and which are disabled. Type an action, optionally followed by payload fields
(`commit.submit hasChangesHiddenByFilter=false`). Disabled actions are rejected and nothing runs.

Commands:
    :edit CreateBranchDialog name="feature y"
                                   edit form fields (a view-model call, not a state-machine step)
    :set repo.remoteStatus=ahead   change the fake core's live state
    :fail Op.Push Git.PushRejected make the next call of an operation raise that error
    :global                        list available and disabled global actions (menu bar, toolbar)
    :state                         print the live state
    :trace                         print the states visited since the last view
    :quit                          exit
"""

from __future__ import annotations

import json
import shlex
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from aslrun import ActionRejected, Failed, Succeeded, ViewRequested  # noqa: E402
from fakeworld import FORM_OF_VIEW, FakeWorld  # noqa: E402


def form_status(world, state_name: str) -> str | None:
    form_id = FORM_OF_VIEW.get(state_name)
    if not form_id:
        return None
    form = world.state["forms"].get(form_id)
    if form is None:
        return f"  form {form_id}: (not published, counts as invalid)"
    values = ", ".join(f"{k}={v!r}" for k, v in form["values"].items())
    line = f"  form {form_id}: {'valid' if form['valid'] else 'INVALID'}  [{values}]"
    for field, msg in form["errors"].items():
        line += f"\n    ✖ {field}: {msg}"
    for field, msg in form["hints"].items():
        line += f"\n    ℹ {field}: {msg}"
    return line


def _actions_of(machine, choice_state: str) -> list[str]:
    st = machine.states.get(choice_state, {})
    return [r["StringEquals"] for r in st.get("Choices", []) if r.get("Variable") == "$.ui.action"]


def view_actions(ex, state_name: str) -> tuple[list[str], list[str], bool]:
    """(available, disabled) actions the view routes itself, and whether global actions apply."""
    acts = _actions_of(ex.machine, f"{state_name}.Route")
    available = [a for a in acts if ex.is_available({"action": a})]
    has_global = ex.machine.states.get(f"{state_name}.Route", {}).get("Default") == "Global.Route"
    return available, [a for a in acts if a not in available], has_global


def global_actions(ex) -> tuple[list[str], list[str]]:
    acts = _actions_of(ex.machine, "Global.Route")
    available = [a for a in acts if ex.is_available({"action": a})]
    return available, [a for a in acts if a not in available]


def parse_value(text: str):
    try:
        return json.loads(text)
    except json.JSONDecodeError:
        return text


def show(ev, ex, world) -> None:
    """Print the event, plus the operations run since the previous view."""
    if isinstance(ev, ViewRequested):
        st = ex.machine.states[ev.state]
        ops = [s for s in ex.trace if s.startswith("Op.")]
        if ops:
            print(f"  ran {', '.join(ops)}")
        print(f"\n▶ {ev.view}  — {st.get('Comment', '')}")
        available, disabled, has_global = view_actions(ex, ev.state)
        print("  actions:  " + (", ".join(available) or "–") + ("  (+ :global)" if has_global else ""))
        if disabled:
            print("  disabled: " + ", ".join(disabled))
        status = form_status(world, ev.state)
        if status:
            print(status)
        if "error" in ev.input and isinstance(ev.input["error"], dict):
            print(f"  error: {ev.input['error'].get('Error')} — {ev.input['error'].get('Cause')}")
    elif isinstance(ev, ActionRejected):
        print(f"  ✖ '{ev.result.get('action')}' is not available here; still in {ev.view.view}")
    elif isinstance(ev, Succeeded):
        print("\n■ quit")
    elif isinstance(ev, Failed):
        print(f"\n✖ execution failed in {ev.state}: {ev.error} — {ev.cause}")
    ex.trace.clear()


def main() -> int:
    world = FakeWorld()
    ex = world.execution()
    ev = ex.start()
    show(ev, ex, world)
    echo = not sys.stdin.isatty()
    while isinstance(ev, (ViewRequested, ActionRejected)):
        try:
            line = input("> ").strip()
        except EOFError:
            print()
            return 0
        if echo:
            print(line)
        if not line or line.startswith("#"):
            continue
        cmd, *args = shlex.split(line)
        if cmd == ":quit":
            return 0
        if cmd == ":state":
            print(json.dumps(world.state, indent=2))
            continue
        if cmd == ":global":
            available, disabled = global_actions(ex)
            print("  global:   " + ", ".join(available))
            print("  disabled: " + (", ".join(disabled) or "–"))
            continue
        if cmd == ":trace":
            print(" → ".join(ex.trace) or "(empty)")
            continue
        if cmd == ":set":
            for arg in args:
                key, _, val = arg.partition("=")
                world.set(key, parse_value(val))
            continue
        if cmd == ":fail":
            world.fail_next(args[0], args[1], " ".join(args[2:]) or "injected by demo")
            continue
        if cmd == ":edit":
            form_id, *fields = args
            if form_id not in world.state["forms"]:
                print(f"  unknown form {form_id!r}; forms: {', '.join(sorted(world.state['forms']))}")
                continue
            world.edit_form(form_id, **{k: parse_value(v) for k, _, v in (f.partition("=") for f in fields)})
            view_state = (ev.view if isinstance(ev, ActionRejected) else ev).state
            print(form_status(world, view_state) if FORM_OF_VIEW.get(view_state) == form_id
                  else form_status(world, form_id) or "")
            avail, _, _ = view_actions(ex, view_state)
            print("  actions:  " + (", ".join(avail) or "–"))
            continue
        if cmd.startswith(":"):
            print(__doc__)
            continue
        payload = {"action": cmd}
        for arg in args:
            key, _, val = arg.partition("=")
            payload[key] = parse_value(val)
        ev = ex.send(payload)
        show(ev, ex, world)
    return 0 if isinstance(ev, Succeeded) else 1


if __name__ == "__main__":
    sys.exit(main())
