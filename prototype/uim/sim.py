"""sim: simulation testing for a UI machine (docs/architecture.md, section 5.1).

A `Simulator` drives a `uim.Host` with random messages: user actions with generated payloads, form
edits, results and failures of requests in any order, progress, cancelling, tasks and changes from
outside. After every message it checks invariants:

- generic ones that hold for every machine (`Simulator.check`),
- the machine file's own `invariants`,
- and those of the project's `AppSim.check`, which may compare the core with the fake world.

Everything is driven by one seed, and the core is deterministic. A violation therefore names the
seed and the messages that led to it, and running that seed again reproduces it.

    sim = Simulator(host, AppSim(), seed=7)
    sim.run(steps=300)          # raises Violation
"""

from __future__ import annotations

import random
from dataclasses import dataclass
from typing import Any, Callable

from uim import DEFER, Failed, Finished, Host, OpError, Rejected, Request, Requested, Shown, _resolve_ref

__all__ = ["AppSim", "Simulator", "Violation", "simulate"]


class Violation(AssertionError):
    """An invariant did not hold. `log` lists the messages sent so far, the last one last."""

    def __init__(self, seed: int, problem: str, log: list[str]):
        tail = "\n  ".join(log[-12:])
        super().__init__(f"seed {seed}, message {len(log)}: {problem}\n  last messages:\n  {tail}")
        self.seed, self.problem, self.log = seed, problem, log


class AppSim:
    """What the simulator needs to know about a project. Subclass and override what applies."""

    def candidates(self, name: str, shown: Shown) -> list | None:
        """Values a user could pick for the payload or form field `name`, e.g. the changed paths for
        "path". Return [] if there are none right now (the action is then skipped), or None if the
        name means nothing special (the simulator then makes a value up from the schema)."""
        return None

    def disturb(self, rng: random.Random) -> tuple[str, Any] | None:
        """Change the world outside the app. Return the (kind, data) to notify the core with."""
        return None

    def fail(self, request: Request, error: str) -> OpError:
        """The error an executor would report for `request`, with the data it carries."""
        return OpError(error, "simulated")

    def check(self, sim: "Simulator", shown: Shown) -> list[str]:
        """Project invariants: return the problems found. `sim.quiet` is true when no request is in flight."""
        return []


class _NoValue(Exception):
    """There is nothing a user could pick for a required value right now."""


class _Deferring:
    """Wraps an executor: some requests stay in flight until the simulator finishes or cancels them."""

    def __init__(self, inner: Callable[[Request], Any], sim: "Simulator"):
        self.inner, self.sim = inner, sim

    def __call__(self, req: Request) -> Any:
        if hasattr(self.inner, "accept"):
            self.inner.accept(req)  # the executor notes when the request arrived
        if self.sim.rng.random() < self.sim.defer:
            self.sim.held[req.id] = (req, self.inner)
            return DEFER
        return self.inner(req)

    def cancel(self, req: Request) -> OpError | None:
        if self.sim.held.pop(req.id, None):
            return OpError("Cancelled", f"{req.op} was cancelled")
        return None


@dataclass
class _Choice:
    weight: int
    run: Callable[[], str | None]


class Simulator:
    def __init__(self, host: Host, app: AppSim | None = None, seed: int = 0, defer: float = 0.4):
        self.host, self.rt, self.machine = host, host.runtime, host.runtime.machine
        self.app = app or AppSim()
        self.seed, self.rng, self.defer = seed, random.Random(seed), defer
        self.held: dict[int, tuple[Request, Callable[[Request], Any]]] = {}
        self.log: list[str] = []
        self.trace: list[tuple] = []
        self.ev: Any = None
        host.executors = {name: _Deferring(ex, self) for name, ex in host.executors.items()}

    # ── running ────────────────────────────────────────────────

    def run(self, steps: int = 200) -> "Simulator":
        self._did("start", self.host.start())
        for _ in range(steps):
            if isinstance(self.ev, Finished):
                break
            choices = [c for c in self._choices() if c.weight]
            while choices:
                pick = self.rng.choices(choices, [c.weight for c in choices])[0]
                if pick.run() is not None:
                    break
                choices.remove(pick)  # nothing to do of that kind right now
        self.settle()
        return self

    def settle(self) -> None:
        """Let every request in flight finish. Afterwards nothing may be running."""
        for _ in range(1000):
            if not self.held or isinstance(self.ev, Finished):
                break
            self._finish(min(self.held))
        if isinstance(self.ev, Finished):
            return
        shown = self._shown()
        if shown is None or shown.running or shown.busy:
            self._violation(f"requests still in flight after every executor answered: {shown and shown.running}")

    @property
    def quiet(self) -> bool:
        return not self.held and not self.rt.pending and not self.rt.background

    def _choices(self) -> list[_Choice]:
        held = sorted(self.held)
        flying = [i for i in held if self._in_flight(i)]
        return [
            _Choice(10, self._act),
            _Choice(4, self._edit),
            _Choice(1, self._misuse),
            _Choice(6 if held else 0, lambda: self._finish(self.rng.choice(held))),
            _Choice(2 if held else 0, lambda: self._fail(self.rng.choice(held))),
            _Choice(1 if flying else 0, lambda: self._progress(self.rng.choice(flying))),
            _Choice(1 if flying else 0, lambda: self._cancel(flying)),
            _Choice(1 if self.machine.tasks else 0, self._task),
            _Choice(2, self._disturb),
        ]

    def _in_flight(self, request_id: int) -> bool:
        return request_id in self.rt.background or bool(self.rt.pending and self.rt.pending.request.id == request_id)

    # ── the messages ───────────────────────────────────────────

    def _act(self) -> str | None:
        shown = self._shown()
        if shown is None:
            return None
        actions = [a for a in shown.actions if self.machine.actions_of(shown.view)[a]["do"] != "quit"]
        self.rng.shuffle(actions)
        for action in actions[:5]:
            try:
                payload = self._value(self.machine.payload_schema(self.machine.actions_of(shown.view)[action]), "", shown)
            except _NoValue:
                continue
            ev = self.host.send(action, payload, shown.revision)
            what = self._did(f"send {action} {payload}", ev)
            if isinstance(ev, Rejected):
                self._violation(f"{action} was available in {shown.view} but rejected: {ev.reason}")
            return what
        return None

    def _edit(self) -> str | None:
        shown = self._shown()
        if shown is None:
            return None
        forms = [f for f in (self.machine.views[v].get("form") for v in shown.stack) if f]
        if not forms:
            return None
        form = self.rng.choice(forms)
        values = self.rt.app.state()["forms"].get(form, {}).get("values") or {}
        if not values:
            return None
        field = self.rng.choice(sorted(values))
        old = values[field]
        picks = self.app.candidates(field, shown)
        if picks is None:
            picks = [not old] if isinstance(old, bool) else ["", "topic", "two words", "x" * 60]
        if not picks:
            return None
        fields = {field: self.rng.choice(picks)}
        ev = self.host.edit(form, fields, shown.revision)
        what = self._did(f"edit {form} {fields}", ev)
        if isinstance(ev, Rejected):
            self._violation(f"an edit of the open form {form} was rejected: {ev.reason}")
        return what

    def _misuse(self) -> str | None:
        """Messages a correct shell would not send. They must be rejected and change nothing."""
        shown = self._shown()
        if shown is None:
            return None
        own = self.machine.actions_of(shown.view)
        unavailable = sorted(set(own) - set(shown.actions))
        kinds = (["unavailable"] if unavailable else []) + (["stale", "payload"] if shown.actions else [])
        if not kinds:
            return None
        kind = self.rng.choice(kinds)
        if kind == "unavailable":
            ev = self.host.send(self.rng.choice(unavailable), {}, shown.revision)
        elif kind == "stale":
            ev = self.host.send(self.rng.choice(shown.actions), {}, shown.revision - 1)
        else:
            action = self.rng.choice(shown.actions)
            if self.machine.payload_schema(own[action]).get("additionalProperties") is not False:
                return None
            ev = self.host.send(action, {"not a field": 1}, shown.revision)
        what = self._did(f"misuse ({kind})", ev, check=False)
        if not isinstance(ev, Rejected):
            self._violation(f"a {kind} message was not rejected")
        after = self._shown()
        if after != shown:
            self._violation(f"a rejected {kind} message changed what is shown")
        self._check(after)
        return what

    def _finish(self, request_id: int) -> str:
        req, inner = self.held.pop(request_id)
        try:
            result, error = inner(req), None
        except OpError as e:
            result, error = None, e
        except Exception as e:  # noqa: BLE001
            result, error = None, OpError("Internal", f"{type(e).__name__}: {e}")
        return self._did(f"finish {req.op} #{req.id}" + (f" with {error.name}" if error else ""),
                         self.host.finish(req.id, result=result, error=error))

    def _fail(self, request_id: int) -> str:
        req, _ = self.held.pop(request_id)
        op = self.machine.operations[req.op]
        names = sorted({*op.get("errors", {}), *self.machine.errors, "Sim.Unknown"} - {"*", "Form.Invalid", "Cancelled"})
        error = self.app.fail(req, self.rng.choice(names))
        return self._did(f"fail {req.op} #{req.id} with {error.name}", self.host.finish(req.id, error=error))

    def _progress(self, request_id: int) -> str:
        return self._did(f"progress #{request_id}", self.host.progress(request_id, {"percent": self.rng.randrange(100)}))

    def _cancel(self, flying: list[int]) -> str | None:
        ids = [i for i in flying if self.held[i][0].cancellable]
        if not ids:
            return None
        request_id = self.rng.choice(ids)
        return self._did(f"cancel #{request_id}", self.host.cancel(request_id))

    def _task(self) -> str:
        name = self.rng.choice(sorted(self.machine.tasks))
        return self._did(f"task {name}", self.host.start_task(name), check_rejected=False)

    def _disturb(self) -> str | None:
        change = self.app.disturb(self.rng)
        if change is None:
            return None
        return self._did(f"notify {change[0]}", self.host.notify(*change))

    # ── payloads from schemas ──────────────────────────────────

    def _value(self, schema: Any, name: str, shown: Shown) -> Any:
        if "$ref" in schema:
            schema = {**_resolve_ref(self.machine.doc, schema["$ref"]), **{k: v for k, v in schema.items() if k != "$ref"}}
        if "const" in schema:
            return schema["const"]
        if "enum" in schema:
            return self.rng.choice(schema["enum"])
        kind = schema.get("type")
        if isinstance(kind, list):
            kind = kind[0]
        if kind == "object" or "properties" in schema:
            required = set(schema.get("required", []))
            return {k: self._value(sub, k, shown) for k, sub in schema.get("properties", {}).items()
                    if k in required or self.rng.random() < 0.5}
        if kind == "array":
            count = self.rng.randint(max(1, schema.get("minItems", 0)), 3)
            return [self._value(schema.get("items", {}), name, shown) for _ in range(count)]
        picks = self.app.candidates(name, shown)
        if picks is not None:
            if not picks:
                raise _NoValue(name)
            return self.rng.choice(picks)
        if kind == "boolean":
            return self.rng.random() < 0.5
        if kind in ("integer", "number"):
            low = schema.get("minimum", 0)
            return self.rng.randint(low, min(low + 5, schema.get("maximum", low + 5)))
        return "sample"

    # ── invariants ─────────────────────────────────────────────

    def _did(self, what: str, ev: Any, check: bool = True, check_rejected: bool = True) -> str:
        self.log.append(what)
        self.ev = ev
        shown = ev.shown if isinstance(ev, Rejected) else ev
        self.trace.append((what, type(ev).__name__, getattr(shown, "stack", None), getattr(ev, "reason", None)))
        if isinstance(ev, Failed):
            self._violation(f"the machine failed: {ev.error} — {ev.cause}")
        if check and not isinstance(ev, Finished):
            self._check(self._shown())
        return what

    def _shown(self) -> Shown | None:
        """What is shown now; None before the first view (the start operation is still in flight)."""
        if not self.rt.stack:
            return None
        shown = self.rt.refresh()
        if isinstance(shown, Failed):
            self._violation(f"the machine failed: {shown.error} — {shown.cause}")
        assert isinstance(shown, Shown), shown
        return shown

    def _check(self, shown: Shown | None) -> None:
        if shown is None:
            return
        for problem in self.check(shown) + self.app.check(self, shown):
            self._violation(problem)

    def check(self, shown: Shown) -> list[str]:
        """The invariants that hold for every machine."""
        m, problems = self.machine, []
        if shown.error and shown.error["name"] == "Internal":
            problems.append(f"an operation ended in Internal: {shown.error['cause']}")
        if m.views[shown.stack[0]]["kind"] != "main" or any(m.views[v]["kind"] == "main" for v in shown.stack[1:]):
            problems.append(f"the stack must be one main view with others on top: {shown.stack}")
        if shown.actions != self.rt.available_actions():
            problems.append("Shown.actions differs from available_actions()")
        own = m.actions_of(shown.view)
        if shown.busy and any(own[a]["do"] != "quit" for a in shown.actions):
            problems.append(f"actions are available while the machine waits for {shown.busy}: {shown.actions}")
        if shown.kind != "main" and not shown.busy and not any(
                own[a]["do"] in ("back", "home") or m.views.get(str(own[a]["do"]), {}).get("kind") == "main"
                for a in shown.actions):
            problems.append(f"{shown.view} cannot be left: no available action goes back, home or to a main view")
        forms = self.rt.app.state().get("forms", {})
        problems += [f"{v} is open, but its form {m.views[v]['form']} is not published"
                     for v in shown.stack if m.views[v].get("form") and m.views[v]["form"] not in forms]
        lost = [r["op"] for r in shown.running if r["id"] not in self.held]
        if lost:
            problems.append(f"requests are in flight that no executor holds: {lost}")
        problems += [f"invariant {name} does not hold" for name in self.rt.violated_invariants()]
        return problems

    def _violation(self, problem: str) -> None:
        raise Violation(self.seed, problem, self.log)


def simulate(make: Callable[[], tuple[Host, AppSim]], seed: int, steps: int = 200) -> Simulator:
    """Run one seed twice and check that both runs took the same course: the core is deterministic."""
    runs = []
    for _ in range(2):
        host, app = make()
        runs.append(Simulator(host, app, seed).run(steps))
    first, second = runs
    if first.trace != second.trace:
        step = next(i for i, (a, b) in enumerate(zip(first.trace, second.trace)) if a != b)
        raise Violation(seed, f"two runs of the same seed differ at message {step + 1}: "
                              f"{first.trace[step]} != {second.trace[step]}", first.log[:step + 1])
    return first
