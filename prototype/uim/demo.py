"""Click through the GitDesk UI in a terminal: pure runtime + app core, fake git and shell executors.

    python3 prototype/uim/demo.py                                # interactive
    python3 prototype/uim/demo.py < prototype/uim/tour.txt       # scripted

Each step shows the effect requests that ran (and which executor ran them), then the view: what it
is shown over, its params, error, view model, available actions with their payload fields (`?`
marks optional ones) and disabled actions. Type an action with payload fields:
`changes.file.select path=app.js`.

Commands:
    :edit CreateBranchDialog name="feature y"   edit form fields (a view-model call, not an action)
    :git behind=2                  change the fake repository, then report it like a file watcher
    :set settings.prompts.forcePushing=false    change the app model directly
    :fail Op.Push Git.PushRejected make the next git request fail with that error
    :task AutoFetch                start a background task (the host's timer would)
    :hold Op.CloneRepository       keep the next such git request in flight
    :progress Op.CloneRepository percent=40   report progress for a held request
    :finish Op.CloneRepository     let a held request finish
    :cancel Op.CloneRepository     cancel a held request
    :slice commits 100 20          read a window of a long list (view-model call)
    :global                        list the global actions (menu bar, toolbar, shortcuts)
    :model                         print the app model
    :quit                          exit
"""

from __future__ import annotations

import json
import shlex
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from fake_executors import FakeGit, FakeShell, gitdesk_host  # noqa: E402
from uim import Failed, Finished, Rejected, Requested, Shown  # noqa: E402


def signature(rt, action: str) -> str:
    schema = rt.machine.payload_schema(rt.machine.actions_of(rt.top.view)[action])
    required = set(schema.get("required", []))
    fields = [f if f in required else f + "?" for f in schema.get("properties", {})]
    return f"{action}({', '.join(fields)})" if fields else action


def show(ev, host, logged: int) -> int:
    rt = host.runtime
    for executor, req in host.log[logged:]:
        print(f"  → {executor}: {req.op} {json.dumps(req.payload)}")
    if isinstance(ev, Rejected):
        print(f"  ✖ {ev.action}: {ev.reason}")
        return len(host.log)
    if isinstance(ev, Requested):
        r = ev.request
        print(f"  … waiting for {r.op} (request {r.id}{', cancellable' if r.cancellable else ''})")
        return len(host.log)
    if isinstance(ev, Finished):
        print("\n■ quit")
        return len(host.log)
    if isinstance(ev, Failed):
        print(f"\n✖ machine failed: {ev.error} — {ev.cause}")
        return len(host.log)
    view = rt.machine.views[ev.view]
    over = f"  (over {' › '.join(ev.stack[:-1])})" if len(ev.stack) > 1 else ""
    print(f"\n▶ {ev.view} [{ev.kind}]{over}  — {view.get('comment', '')}")
    if ev.params:
        print(f"  params: {ev.params}")
    if ev.error:
        print(f"  error: {ev.error['name']} — {ev.error['cause']}")
    for r in ev.running:
        kind = f"background task {r['task']}" if r["background"] else "foreground"
        flags = ", cancellable" * r["cancellable"] + ", cancelling" * r["cancelling"]
        print(f"  running: {r['op']} (request {r['id']}, {kind}{flags})")
    vm = dict(ev.view_model)
    form = vm.pop("form", None)
    if vm:
        print("  view model: " + json.dumps(vm)[:300])
    if form:
        print(f"  form: {'valid' if form['valid'] else 'INVALID'} {json.dumps(form['values'])}")
        for f, msg in form["errors"].items():
            print(f"    ✖ {f}: {msg}")
        for f, msg in form["hints"].items():
            print(f"    ℹ {f}: {msg}")
    own = view["actions"] if view.get("global") else rt.machine.actions_of(ev.view)
    print("  actions:  " + (", ".join(signature(rt, a) for a in own if a in ev.actions) or "–")
          + ("  (+ :global)" if view.get("global") else ""))
    disabled = [a for a in own if a not in ev.actions]
    if disabled:
        print("  disabled: " + ", ".join(disabled))
    return len(host.log)


def parse_value(text: str):
    try:
        return json.loads(text)
    except json.JSONDecodeError:
        return text


def main() -> int:
    git, shell = FakeGit(), FakeShell()
    host = gitdesk_host(git, shell)
    app, rt = host.runtime.app, host.runtime
    ev = host.start()
    logged = show(ev, host, 0)
    echo = not sys.stdin.isatty()
    while isinstance(ev, (Shown, Rejected, Requested)):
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
        fields = {k: parse_value(v) for k, _, v in (a.partition("=") for a in args) if _}
        if cmd == ":quit":
            return 0
        if cmd == ":model":
            print(json.dumps(app.m, indent=2, default=sorted))
        elif cmd == ":global":
            print("  global:   " + ", ".join(signature(rt, a) for a in rt.machine.global_actions if a in ev.actions))
            print("  disabled: " + ", ".join(a for a in rt.machine.global_actions
                                             if a not in getattr(ev, "actions", [])))
        elif cmd == ":fail":
            git.fail_next(args[0], args[1], " ".join(args[2:]) or "injected by demo")
        elif cmd == ":task":
            ev = host.start_task(args[0])
            logged = show(ev, host, logged)
        elif cmd == ":hold":
            git.hold(args[0], *(args[1:2]))
        elif cmd in (":progress", ":finish", ":cancel"):
            req = next((r for r, _ in git.held.values() if r.op == args[0]), None)
            if req is None:
                print(f"  no held request for {args[0]}")
                continue
            if cmd == ":progress":
                ev = host.progress(req.id, fields)
            elif cmd == ":finish":
                result, error = git.complete(req)
                ev = host.finish(req.id, result=result, error=error)
            else:
                ev = host.cancel(req.id)
            logged = show(ev, host, logged)
        elif cmd == ":slice":
            window = rt.slice(args[0], int(args[1]), int(args[2]))
            print(f"  {args[0]}[{args[1]}:+{args[2]}] of {window.get('total')} ({window.get('loaded')} loaded): "
                  + ", ".join(i.get("summary", str(i)) for i in window["items"]))
        elif cmd == ":git":
            for key, value in fields.items():
                setattr(git.repo, key, value)
            ev = host.notify("status", git.status())
            logged = show(ev, host, logged)
        elif cmd == ":set":
            for key, value in fields.items():
                *parents, last = key.split(".")
                node = app.m
                for p in parents:
                    node = node[p]
                node[last] = value
            ev = rt.refresh()
            logged = show(ev, host, logged)
        elif cmd == ":edit":
            form_id = args[0]
            if form_id not in app.m["forms"]:
                print(f"  form {form_id!r} is not open; open forms: {', '.join(sorted(app.m['forms']))}")
                continue
            app.edit_form(form_id, **fields)
            ev = rt.refresh()
            logged = show(ev, host, logged)
        elif cmd.startswith(":"):
            print(__doc__)
        else:
            ev = host.send(cmd, fields)
            logged = show(ev, host, logged)
    return 0 if isinstance(ev, Finished) else 1


if __name__ == "__main__":
    sys.exit(main())
