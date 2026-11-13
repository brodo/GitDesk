"""sim: simulation testing for a UI machine (uim/docs/architecture.md, section 5.1).

A `Simulator` drives a `uim.Host` with random messages: user actions with generated payloads, form
edits, results and failures of requests in any order, progress, cancelling, tasks and changes from
outside. After every message it checks invariants:

- generic ones that hold for every machine (`Simulator.check`), among them that what the app core
  builds matches the machine's schemas: the simulator turns on the runtime's `check_app`, so a
  view model, a list item or a subject that doesn't match fails the machine,
- the machine file's own `invariants`,
- and those of the project's `AppSim.check`, which may compare the core with the fake world.

Everything is driven by one seed, and the core is deterministic. A violation therefore names the
seed and the messages that led to it, and running that seed again reproduces it. Each message is
also kept as a step that can be replayed without the seed, so `shrink` can drop the steps that
don't matter and report a short sequence that still violates.

    sim = Simulator(host, AppSim(), seed=7)
    sim.run(steps=300)          # raises Violation
    shrink(make, violation)     # the same violation, from as few messages as it can find
"""

from __future__ import annotations

import random
import re
from dataclasses import dataclass
from typing import Any, Callable

from uim import DEFER, Failed, Finished, Host, OpError, Rejected, Request, Requested, Shown, _resolve_ref

__all__ = ["AppSim", "Simulator", "Violation", "replay", "shrink", "simulate"]

# A step is one message in a form that can be replayed: ("start",), ("send", action, payload),
# ("edit", form, fields), ("misuse", kind, action, payload), ("finish", op, k),
# ("fail", op, k, error), ("progress", op, k, percent), ("cancel", op, k), ("task", name) or
# ("notify", seed). `op, k` names the k-th held request of that operation, oldest first, so a step
# still means something after earlier ones are dropped. Each step is kept with the deferral
# decisions the executors made while it ran.
Step = tuple


class Violation(AssertionError):
    """An invariant did not hold. `log` lists the messages sent so far, the last one last; `steps`
    holds them as replayable steps."""

    def __init__(self, seed: int, problem: str, log: list[str], steps: list | None = None):
        tail = "\n  ".join(log[-12:])
        super().__init__(f"seed {seed}, message {len(log)}: {problem}\n  last messages:\n  {tail}")
        self.seed, self.problem, self.log, self.steps = seed, problem, log, steps or []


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
        if self.sim.defers():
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
        self.rt.check_app = True
        self.app = app or AppSim()
        self.seed, self.rng, self.defer = seed, random.Random(seed), defer
        self.held: dict[int, tuple[Request, Callable[[Request], Any]]] = {}
        self.log: list[str] = []
        self.steps: list[tuple[Step, list[bool]]] = []
        self.trace: list[tuple] = []
        self.ev: Any = None
        self._defers: list[bool] = []  # the deferral decisions of the step that runs
        self._replaying: list[bool] | None = None  # the recorded ones, while replaying a step
        host.executors = {name: _Deferring(ex, self) for name, ex in host.executors.items()}

    # ── running ────────────────────────────────────────────────

    def run(self, steps: int = 200) -> "Simulator":
        self._start(("start",))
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

    def replay(self, steps: list[tuple[Step, list[bool]]]) -> "Simulator":
        """Run recorded steps, skipping those that no longer apply (e.g. the action is not available
        or the request is not held), then settle."""
        for step, defers in steps:
            if isinstance(self.ev, Finished):
                break
            self._replaying = list(defers)
            getattr(self, "_" + step[0])(step)
        self._replaying = []  # settling defers nothing
        self.settle()
        return self

    def defers(self) -> bool:
        """Whether an executor keeps the request it was just given in flight."""
        if self._replaying is not None:
            held = bool(self._replaying and self._replaying.pop(0))
        else:
            held = self.rng.random() < self.defer
        self._defers.append(held)
        return held

    def settle(self) -> None:
        """Let every request in flight finish. Afterwards nothing may be running."""
        for _ in range(1000):
            if not self.held or isinstance(self.ev, Finished):
                break
            self._finish(("finish", *self._ref(min(self.held))))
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
            _Choice(10, self._pick_send),
            _Choice(4, self._pick_edit),
            _Choice(1, self._pick_misuse),
            _Choice(6 if held else 0, lambda: self._finish(("finish", *self._ref(self.rng.choice(held))))),
            _Choice(2 if held else 0, lambda: self._pick_fail(self.rng.choice(held))),
            _Choice(1 if flying else 0, lambda: self._progress(
                ("progress", *self._ref(self.rng.choice(flying)), self.rng.randrange(100)))),
            _Choice(1 if flying else 0, lambda: self._pick_cancel(flying)),
            _Choice(1 if self.machine.tasks else 0, lambda: self._task(("task", self.rng.choice(sorted(self.machine.tasks))))),
            _Choice(2, lambda: self._notify(("notify", self.rng.getrandbits(32)))),
        ]

    def _in_flight(self, request_id: int) -> bool:
        return request_id in self.rt.background or bool(self.rt.pending and self.rt.pending.request.id == request_id)

    def _ref(self, request_id: int) -> tuple[str, int]:
        """How a step names a held request: its operation and its place among those held for it."""
        op = self.held[request_id][0].op
        return op, sorted(i for i, (r, _) in self.held.items() if r.op == op).index(request_id)

    def _held(self, op: str, k: int) -> int | None:
        ids = sorted(i for i, (r, _) in self.held.items() if r.op == op)
        return ids[k] if k < len(ids) else None

    def _begin(self, step: Step) -> None:
        """A step is about to run: keep it, and collect its deferral decisions."""
        self._defers = []
        self.steps.append((step, self._defers))

    # ── choosing messages ──────────────────────────────────────

    def _pick_send(self) -> str | None:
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
            return self._send(("send", action, payload))
        return None

    def _pick_edit(self) -> str | None:
        shown = self._shown()
        if shown is None:
            return None
        forms = [f for f in (self.machine.views[v].get("form") for v in shown.stack) if f]
        if not forms:
            return None
        form = self.rng.choice(forms)
        fields = self.machine.fields_schema(form).get("properties", {})
        if not fields:
            return None
        field = self.rng.choice(sorted(fields))
        picks = self.app.candidates(field, shown)
        if picks is None:  # text a validator may refuse for a string, otherwise a value of the field's schema
            if self._is_text(fields[field]):
                picks = ["", "topic", "two words", "x" * 60]
            else:
                try:
                    picks = [self._value(fields[field], field, shown)]
                except _NoValue:
                    return None
        if not picks:
            return None
        return self._edit(("edit", form, {field: self.rng.choice(picks)}))

    def _pick_misuse(self) -> str | None:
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
            return self._misuse(("misuse", kind, self.rng.choice(unavailable), {}))
        if kind == "stale":
            return self._misuse(("misuse", kind, self.rng.choice(shown.actions), {}))
        action = self.rng.choice(shown.actions)
        if self.machine.payload_schema(own[action]).get("additionalProperties") is not False:
            return None
        return self._misuse(("misuse", kind, action, {"not a field": 1}))

    def _pick_fail(self, request_id: int) -> str:
        req, _ = self.held[request_id]
        op = self.machine.operations[req.op]
        names = sorted({*op.get("errors", {}), *self.machine.errors, "Sim.Unknown"} - {"*", "Form.Invalid", "Cancelled"})
        return self._fail(("fail", *self._ref(request_id), self.rng.choice(names)))

    def _pick_cancel(self, flying: list[int]) -> str | None:
        ids = [i for i in flying if self.held[i][0].cancellable]
        return self._cancel(("cancel", *self._ref(self.rng.choice(ids)))) if ids else None

    # ── running steps (each returns None if it doesn't apply now) ──

    def _start(self, step: Step) -> str:
        self._begin(step)
        return self._did("start", self.host.start())

    def _send(self, step: Step) -> str | None:
        _, action, payload = step
        shown = self._shown()
        if shown is None or action not in shown.actions:
            return None
        self._begin(step)
        ev = self.host.send(action, payload, shown.revision)
        what = self._did(f"send {action} {payload}", ev)
        if isinstance(ev, Rejected):
            self._violation(f"{action} was available in {shown.view} but rejected: {ev.reason}")
        return what

    def _edit(self, step: Step) -> str | None:
        _, form, fields = step
        shown = self._shown()
        if shown is None or form not in [self.machine.views[v].get("form") for v in shown.stack]:
            return None
        self._begin(step)
        ev = self.host.edit(form, fields, shown.revision)
        what = self._did(f"edit {form} {fields}", ev)
        if isinstance(ev, Rejected):
            self._violation(f"an edit of the open form {form} was rejected: {ev.reason}")
        return what

    def _misuse(self, step: Step) -> str | None:
        _, kind, action, payload = step
        shown = self._shown()
        if shown is None or action not in self.machine.actions_of(shown.view) \
                or (action in shown.actions) == (kind == "unavailable"):
            return None
        self._begin(step)
        ev = self.host.send(action, payload, shown.revision - (kind == "stale"))
        what = self._did(f"misuse ({kind})", ev, check=False)
        if not isinstance(ev, Rejected):
            self._violation(f"a {kind} message was not rejected")
        after = self._shown()
        if after != shown:
            self._violation(f"a rejected {kind} message changed what is shown")
        self._check(after)
        return what

    def _finish(self, step: Step) -> str | None:
        request_id = self._held(*step[1:3])
        if request_id is None:
            return None
        self._begin(step)
        req, inner = self.held.pop(request_id)
        try:
            result, error = inner(req), None
        except OpError as e:
            result, error = None, e
        except Exception as e:  # noqa: BLE001
            result, error = None, OpError("Internal", f"{type(e).__name__}: {e}")
        return self._did(f"finish {req.op} #{req.id}" + (f" with {error.name}" if error else ""),
                         self.host.finish(req.id, result=result, error=error))

    def _fail(self, step: Step) -> str | None:
        request_id = self._held(*step[1:3])
        if request_id is None:
            return None
        self._begin(step)
        req, _ = self.held.pop(request_id)
        error = self.app.fail(req, step[3])
        return self._did(f"fail {req.op} #{req.id} with {error.name}", self.host.finish(req.id, error=error))

    def _progress(self, step: Step) -> str | None:
        request_id = self._held(*step[1:3])
        if request_id is None or not self._in_flight(request_id):
            return None
        self._begin(step)
        return self._did(f"progress #{request_id}", self.host.progress(request_id, {"percent": step[3]}))

    def _cancel(self, step: Step) -> str | None:
        request_id = self._held(*step[1:3])
        if request_id is None or not self._in_flight(request_id) or not self.held[request_id][0].cancellable:
            return None
        self._begin(step)
        return self._did(f"cancel #{request_id}", self.host.cancel(request_id))

    def _task(self, step: Step) -> str | None:
        if not self.rt.stack:
            return None
        self._begin(step)
        return self._did(f"task {step[1]}", self.host.start_task(step[1]), check_rejected=False)

    def _notify(self, step: Step) -> str | None:
        """A change from outside. Its seed drives the project's `disturb`, so a replayed change may
        differ from the recorded one when the world does."""
        if not self.rt.stack:
            return None
        self._begin(step)
        change = self.app.disturb(random.Random(step[1]))
        if change is None:
            self.steps.pop()
            return None
        ev = self.host.notify(*change)
        what = self._did(f"notify {change[0]}", ev)
        if isinstance(ev, Rejected):
            self._violation(f"the notification {change[0]} was rejected: {ev.reason}")
        return what

    # ── payloads from schemas ──────────────────────────────────

    def _is_text(self, schema: Any) -> bool:
        """A value of `schema` is a string: its type, after a `$ref`, is or includes "string", and it
        has no `enum` or `const`."""
        if "$ref" in schema:
            schema = _resolve_ref(self.machine.doc, schema["$ref"])
        kind = schema.get("type")
        return "enum" not in schema and "const" not in schema and (
            kind == "string" or isinstance(kind, list) and "string" in kind)

    def _value(self, schema: Any, name: str, shown: Shown) -> Any:
        if "$ref" in schema:
            schema = {**_resolve_ref(self.machine.doc, schema["$ref"]), **{k: v for k, v in schema.items() if k != "$ref"}}
        if "const" in schema:
            return schema["const"]
        if "enum" in schema:
            return self.rng.choice(schema["enum"])
        if "anyOf" in schema:  # `?T` of a named type: mostly a value of the type, sometimes null
            options = schema["anyOf"]
            return self._value(options[0] if self.rng.random() < 0.75 else self.rng.choice(options), name, shown)
        kind = schema.get("type")
        if kind == "null":
            return None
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
        raise Violation(self.seed, problem, self.log, self.steps)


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


def replay(make: Callable[[], tuple[Host, AppSim]], steps: list, seed: int = 0) -> Simulator:
    """Run recorded steps against a fresh core (raises Violation)."""
    host, app = make()
    return Simulator(host, app, seed).replay(steps)


def _kind(problem: str) -> str:
    """What a problem is about, without the details that change when steps are dropped."""
    return re.sub(r"\d+", "N", re.split(r"[:(]", problem, maxsplit=1)[0]).strip()


def shrink(make: Callable[[], tuple[Host, AppSim]], violation: Violation, budget: int = 400) -> Violation:
    """The same kind of violation from fewer messages: drops chunks of steps, then single steps, as
    long as a replay still violates (delta debugging). Replays at most `budget` times."""
    best, n = violation, 2
    if not best.steps or best.problem.startswith("two runs of the same seed differ"):
        return violation

    def attempt(candidate: list) -> Violation | None:
        try:
            replay(make, candidate, violation.seed)
        except Violation as v:
            return v if _kind(v.problem) == _kind(violation.problem) else None
        return None

    while budget > 0:
        start, rest = best.steps[:1], best.steps[1:]  # the start step stays
        if not rest:
            break
        size = max(1, len(rest) // n)
        for i in range(0, len(rest), size):
            budget -= 1
            found = attempt(start + rest[:i] + rest[i + size:])
            if found is not None and len(found.steps) < len(best.steps):
                best, n = found, max(n - 1, 2)
                break
            if budget <= 0:
                break
        else:
            if size == 1:
                break
            n = min(n * 2, len(rest))
    return best
