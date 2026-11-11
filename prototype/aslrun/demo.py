"""Click through the GitDesk UI state machine in a terminal.

    python3 prototype/aslrun/demo.py                      # interactive
    python3 prototype/aslrun/demo.py < prototype/aslrun/tour.txt   # scripted

At each view the demo shows the view name, its comment and the actions it routes. Type an action,
optionally followed by payload fields (`commit.submit hasChangesHiddenByFilter=false`).

Commands:
    :set repo.remoteStatus=ahead   change the fake core's live state
    :fail Op.Push Git.PushRejected make the next call of an operation raise that error
    :state                         print the live state
    :trace                         print the states visited since the last view
    :quit                          exit
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from aslrun import Failed, Succeeded, ViewRequested  # noqa: E402
from fakeworld import FakeWorld  # noqa: E402


def routed_actions(machine, state_name: str) -> list[str]:
    """Actions a view handles itself, plus the global ones when it falls through to Global.Route."""
    route = machine.states.get(f"{state_name}.Route", {})
    acts = [r["StringEquals"] for r in route.get("Choices", []) if r.get("Variable") == "$.ui.action"]
    if route.get("Default") == "Global.Route":
        acts.append("…global (menu bar, toolbar, shortcuts)")
    return acts


def parse_value(text: str):
    try:
        return json.loads(text)
    except json.JSONDecodeError:
        return text


def show(ev, ex) -> None:
    """Print the event, plus the operations run since the previous view."""
    if isinstance(ev, ViewRequested):
        st = ex.machine.states[ev.state]
        ops = [s for s in ex.trace if s.startswith("Op.")]
        if ops:
            print(f"  ran {', '.join(ops)}")
        print(f"\n▶ {ev.view}  — {st.get('Comment', '')}")
        print("  actions: " + ", ".join(routed_actions(ex.machine, ev.state)))
        if "error" in ev.input and isinstance(ev.input["error"], dict):
            print(f"  error: {ev.input['error'].get('Error')} — {ev.input['error'].get('Cause')}")
    elif isinstance(ev, Succeeded):
        print("\n■ quit")
    elif isinstance(ev, Failed):
        print(f"\n✖ execution failed in {ev.state}: {ev.error} — {ev.cause}")
    ex.trace.clear()


def main() -> int:
    world = FakeWorld()
    ex = world.execution()
    ev = ex.start()
    show(ev, ex)
    echo = not sys.stdin.isatty()
    while isinstance(ev, ViewRequested):
        try:
            line = input("> ").strip()
        except EOFError:
            print()
            return 0
        if echo:
            print(line)
        if not line or line.startswith("#"):
            continue
        cmd, *args = line.split()
        if cmd == ":quit":
            return 0
        if cmd == ":state":
            print(json.dumps(world.state, indent=2))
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
        if cmd.startswith(":"):
            print(__doc__)
            continue
        payload = {"action": cmd}
        for arg in args:
            key, _, val = arg.partition("=")
            payload[key] = parse_value(val)
        ev = ex.send(payload)
        show(ev, ex)
    return 0 if isinstance(ev, Succeeded) else 1


if __name__ == "__main__":
    sys.exit(main())
