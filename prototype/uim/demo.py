"""Click through the GitDesk UI machine in a terminal.

    python3 prototype/uim/demo.py                                # interactive
    python3 prototype/uim/demo.py < prototype/uim/tour.txt       # scripted

At each view the demo shows the view (and what it is shown over), its parameters and form, the
actions available right now with their payload fields, and the ones that are disabled. Type an
action followed by payload fields: `changes.file.select path=app.js`. A field marked `?` is
optional. Disabled or malformed actions are rejected and nothing runs.

Commands:
    :edit CreateBranchDialog name="feature y"
                                   edit form fields (a view-model call, not a machine action)
    :set repo.remoteStatus=ahead   change the fake core's live state
    :fail Op.Push Git.PushRejected make the next call of an operation fail with that error
    :global                        list the global actions (menu bar, toolbar, shortcuts)
    :state                         print the live state
    :trace                         targets resolved since the last view
    :quit                          exit
"""

from __future__ import annotations

import json
import shlex
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from fakeworld import FakeWorld  # noqa: E402
from uim import Failed, Finished, Rejected, Session, Shown  # noqa: E402


def signature(session: Session, action: str) -> str:
    spec = session.machine.actions_of(session.top.view)[action]
    schema = session.machine.payload_schema(spec)
    required = set(schema.get("required", []))
    fields = [f if f in required else f + "?" for f in schema.get("properties", {})]
    return f"{action}({', '.join(fields)})" if fields else action


def list_actions(session: Session, global_only: bool = False) -> tuple[list[str], list[str]]:
    view = session.machine.views[session.top.view]
    names = session.machine.global_actions if global_only else (
        view["actions"] if view.get("global") else session.machine.actions_of(session.top.view))
    available = [signature(session, a) for a in names if session.is_available(a)]
    disabled = [a for a in names if not session.is_available(a)]
    return available, disabled


def form_status(world: FakeWorld, form_id: str) -> str:
    form = world.state["forms"].get(form_id)
    if form is None:
        return f"  form {form_id}: (not open)"
    values = ", ".join(f"{k}={v!r}" for k, v in form["values"].items())
    line = f"  form {form_id}: {'valid' if form['valid'] else 'INVALID'}  [{values}]"
    for f, msg in form["errors"].items():
        line += f"\n    ✖ {f}: {msg}"
    for f, msg in form["hints"].items():
        line += f"\n    ℹ {f}: {msg}"
    return line


def show(ev, session: Session, world: FakeWorld) -> None:
    ops = [t for t in session.trace if isinstance(t, str) and t.startswith("Op.")]
    session.trace.clear()
    if isinstance(ev, Rejected):
        print(f"  ✖ {ev.action}: {ev.reason}")
        return
    if ops:
        print(f"  ran {', '.join(ops)}")
    if isinstance(ev, Finished):
        print("\n■ quit")
        return
    if isinstance(ev, Failed):
        print(f"\n✖ machine failed: {ev.error} — {ev.cause}")
        return
    view = session.machine.views[ev.view]
    over = f"  (over {' › '.join(ev.stack[:-1])})" if len(ev.stack) > 1 else ""
    print(f"\n▶ {ev.view} [{ev.kind}]{over}  — {view.get('comment', '')}")
    if ev.params:
        print(f"  params: {ev.params}")
    if ev.error:
        print(f"  error: {ev.error['name']} — {ev.error['cause']}")
    if view.get("form"):
        print(form_status(world, view["form"]))
    available, disabled = list_actions(session)
    print("  actions:  " + (", ".join(available) or "–") + ("  (+ :global)" if view.get("global") else ""))
    if disabled:
        print("  disabled: " + ", ".join(disabled))


def parse_value(text: str):
    try:
        return json.loads(text)
    except json.JSONDecodeError:
        return text


def main() -> int:
    world = FakeWorld()
    session = world.session()
    ev = session.start()
    show(ev, session, world)
    echo = not sys.stdin.isatty()
    while isinstance(ev, (Shown, Rejected)):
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
        fields = {k: parse_value(v) for k, _, v in (a.partition("=") for a in args)}
        if cmd == ":quit":
            return 0
        if cmd == ":state":
            print(json.dumps(world.state, indent=2))
        elif cmd == ":trace":
            print(" → ".join(map(str, session.trace)) or "(empty)")
        elif cmd == ":global":
            available, disabled = list_actions(session, global_only=True)
            print("  global:   " + ", ".join(available))
            print("  disabled: " + (", ".join(disabled) or "–"))
        elif cmd == ":set":
            for key, value in fields.items():
                world.set(key, value)
        elif cmd == ":fail":
            world.fail_next(args[0], args[1], " ".join(args[2:]) or "injected by demo")
        elif cmd == ":edit":
            form_id = args[0]
            if form_id not in world.state["forms"]:
                print(f"  form {form_id!r} is not open; open forms: {', '.join(sorted(world.state['forms']))}")
                continue
            world.edit_form(form_id, **{k: v for k, v in fields.items() if k != form_id})
            print(form_status(world, form_id))
            print("  actions:  " + (", ".join(list_actions(session)[0]) or "–"))
        elif cmd.startswith(":"):
            print(__doc__)
        else:
            ev = session.send(cmd, fields)
            show(ev, session, world)
    return 0 if isinstance(ev, Finished) else 1


if __name__ == "__main__":
    sys.exit(main())
