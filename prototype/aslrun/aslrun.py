"""aslrun: a small Amazon States Language interpreter for prototyping the GitDesk UI.

It runs the subset of ASL (https://states-language.net) that docs/ux/gitdesk-ui.asl.json uses,
plus a few neighbouring features:

  States    Task, Choice, Pass, Succeed, Fail
  Fields    Next/End, InputPath, OutputPath, ResultPath (including null), Result (Pass), Catch,
            Error/Cause (Fail), Comment
  Choice    StringEquals, StringMatches, NumericEquals, NumericLessThan(Equals),
            NumericGreaterThan(Equals), BooleanEquals, IsPresent, IsNull, IsString, IsNumeric,
            IsBoolean, And, Or, Not
  Paths     "$", "$.a.b", "$.list[0]" (no wildcards, filters or slices)

Anything else (Retry, Parameters, Map, Parallel, Wait, JSONata, ...) is rejected when the machine
is loaded, so a definition never silently half-runs.

Waiting for the user
--------------------
A Task whose Resource starts with one of `await_prefixes` (default "gitdesk:ui/") pauses the
execution. `start()` / `send()` then return a `ViewRequested` event. The host renders the view
and calls `send(result)` with the user's answer (e.g. {"action": "commit.submit"}), which becomes
that Task's result. This is the same message loop the Zig core will expose over the C ABI.

Every other Task calls a handler: `handlers[resource](input)`, or
`default_handler(resource, input)`. To route through a Catch, a handler raises
`TaskError("Git.MergeConflict", "cause")`. Any other exception counts as "States.TaskFailed".

Is an action available?
-----------------------
`is_available(result)` dry-runs what `send(result)` would do through the side-effect-free states
(Choice and Pass), stopping at the first Task. The action is unavailable if the dry run reaches
one of `disabled_states` (default "Action.Disabled"), or comes straight back to the view it
started from. In that case `send()` returns `ActionRejected` and the view stays put. Shells use
the same call to grey out widgets, so the machine is the only place availability is defined.
If a rule reads a field the payload has not supplied, the answer depends on the payload, and the
action counts as available.

Live state (an extension to ASL)
--------------------------------
In GitDesk, `$.app`, `$.repo`, `$.settings`, ... describe what the core currently knows, not data
that flows through the machine. If you pass `live_state=callable`, its returned dict is merged
over the top-level keys of the execution data each time a state is entered.
"""

from __future__ import annotations

import copy
import json
import re
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Callable, Union

__all__ = [
    "AslError", "TaskError", "StateMachine", "Execution",
    "ViewRequested", "ActionRejected", "Succeeded", "Failed",
]


class AslError(Exception):
    """The definition is invalid or uses something this interpreter does not support."""


class TaskError(Exception):
    """Raised by a Task handler to signal a named error that Catch clauses can match."""

    def __init__(self, error: str, cause: str = ""):
        super().__init__(f"{error}: {cause}" if cause else error)
        self.error = error
        self.cause = cause


class _PathMissing(Exception):
    pass


# ───────────────────────────── JSONPath subset ─────────────────────────────

_TOKEN = re.compile(r"\.([A-Za-z_][\w\-]*)|\[(\d+)\]")


def _parse_path(path: str) -> list[str | int]:
    if not isinstance(path, str) or not path.startswith("$"):
        raise AslError(f"unsupported path {path!r}: must start with '$'")
    tokens: list[str | int] = []
    pos = 1
    while pos < len(path):
        m = _TOKEN.match(path, pos)
        if not m:
            raise AslError(f"unsupported path {path!r}: only '.member' and '[index]' are allowed")
        tokens.append(m.group(1) if m.group(1) is not None else int(m.group(2)))
        pos = m.end()
    return tokens


def _get(data: Any, path: str) -> Any:
    cur = data
    for tok in _parse_path(path):
        if isinstance(tok, int):
            if not isinstance(cur, list) or tok >= len(cur):
                raise _PathMissing(path)
            cur = cur[tok]
        else:
            if not isinstance(cur, dict) or tok not in cur:
                raise _PathMissing(path)
            cur = cur[tok]
    return cur


def _set(data: Any, path: str, value: Any) -> Any:
    """Return a copy of `data` with `value` placed at `path` (ResultPath semantics)."""
    tokens = _parse_path(path)
    if not tokens:
        return copy.deepcopy(value)
    root = copy.deepcopy(data)
    if not isinstance(root, dict):
        raise _PathMissing(f"cannot apply ResultPath {path!r} to non-object input")
    cur = root
    for tok in tokens[:-1]:
        if isinstance(tok, int):
            raise AslError(f"ResultPath {path!r}: array indexes are not supported")
        nxt = cur.get(tok)
        if not isinstance(nxt, dict):
            nxt = {}
            cur[tok] = nxt
        cur = nxt
    last = tokens[-1]
    if isinstance(last, int):
        raise AslError(f"ResultPath {path!r}: array indexes are not supported")
    cur[last] = copy.deepcopy(value)
    return root


_ABSENT = object()


def _select(data: Any, path: Any) -> Any:
    """InputPath / OutputPath: absent → whole value, null → {}."""
    if path is _ABSENT or path == "$":
        return copy.deepcopy(data)
    if path is None:
        return {}
    return copy.deepcopy(_get(data, path))


def _place(raw_input: Any, result_path: Any, result: Any) -> Any:
    """ResultPath: absent → result replaces input, null → input kept, path → merged."""
    if result_path is _ABSENT:
        return copy.deepcopy(result)
    if result_path is None:
        return copy.deepcopy(raw_input)
    return _set(raw_input, result_path, result)


# ───────────────────────────── Choice rules ─────────────────────────────

def _is_num(v: Any) -> bool:
    return isinstance(v, (int, float)) and not isinstance(v, bool)


def _string_matches(value: str, pattern: str) -> bool:
    out, i = [], 0
    while i < len(pattern):
        ch = pattern[i]
        if ch == "\\" and i + 1 < len(pattern):
            out.append(re.escape(pattern[i + 1]))
            i += 2
            continue
        out.append(".*" if ch == "*" else re.escape(ch))
        i += 1
    return re.fullmatch("".join(out), value, re.S) is not None


_COMPARATORS: dict[str, Callable[[Any, Any], bool]] = {
    "StringEquals": lambda v, x: isinstance(v, str) and v == x,
    "StringMatches": lambda v, x: isinstance(v, str) and _string_matches(v, x),
    "NumericEquals": lambda v, x: _is_num(v) and v == x,
    "NumericLessThan": lambda v, x: _is_num(v) and v < x,
    "NumericLessThanEquals": lambda v, x: _is_num(v) and v <= x,
    "NumericGreaterThan": lambda v, x: _is_num(v) and v > x,
    "NumericGreaterThanEquals": lambda v, x: _is_num(v) and v >= x,
    "BooleanEquals": lambda v, x: isinstance(v, bool) and v is x,
}
_TYPE_TESTS: dict[str, Callable[[Any], bool]] = {
    "IsNull": lambda v: v is None,
    "IsString": lambda v: isinstance(v, str),
    "IsNumeric": _is_num,
    "IsBoolean": lambda v: isinstance(v, bool),
}
_OPERAND_TYPES = {
    "StringEquals": str, "StringMatches": str, "BooleanEquals": bool,
    **{k: (int, float) for k in _COMPARATORS if k.startswith("Numeric")},
}


def _validate_rule(rule: dict, where: str, top_level: bool) -> None:
    if not isinstance(rule, dict):
        raise AslError(f"{where}: choice rule must be an object")
    allowed_meta = {"Next", "Comment"} if top_level else {"Comment"}
    if top_level and "Next" not in rule:
        raise AslError(f"{where}: top-level choice rule needs Next")
    if not top_level and "Next" in rule:
        raise AslError(f"{where}: nested choice rule must not have Next")
    body = {k: v for k, v in rule.items() if k not in allowed_meta}
    if set(body) in ({"And"}, {"Or"}):
        subs = next(iter(body.values()))
        if not isinstance(subs, list) or not subs:
            raise AslError(f"{where}: And/Or needs a non-empty list")
        for i, sub in enumerate(subs):
            _validate_rule(sub, f"{where}.{next(iter(body))}[{i}]", False)
        return
    if set(body) == {"Not"}:
        _validate_rule(body["Not"], f"{where}.Not", False)
        return
    ops = set(body) - {"Variable"}
    if "Variable" not in body or len(ops) != 1:
        raise AslError(f"{where}: rule needs Variable and exactly one supported operator, got {sorted(body)}")
    op = ops.pop()
    _parse_path(body["Variable"])
    if op == "IsPresent" or op in _TYPE_TESTS:
        if not isinstance(body[op], bool):
            raise AslError(f"{where}: {op} takes true/false")
    elif op in _COMPARATORS:
        operand = body[op]
        if not isinstance(operand, _OPERAND_TYPES[op]) or (op.startswith("Numeric") and isinstance(operand, bool)):
            raise AslError(f"{where}: {op} has an operand of the wrong type: {operand!r}")
    else:
        raise AslError(f"{where}: unsupported choice operator {op!r}")


def _eval_rule(rule: dict, data: Any) -> bool:
    if "And" in rule:
        return all(_eval_rule(r, data) for r in rule["And"])
    if "Or" in rule:
        return any(_eval_rule(r, data) for r in rule["Or"])
    if "Not" in rule:
        return not _eval_rule(rule["Not"], data)
    var = rule["Variable"]
    op = next(k for k in rule if k not in ("Variable", "Next", "Comment"))
    if op == "IsPresent":
        try:
            _get(data, var)
            present = True
        except _PathMissing:
            present = False
        return present is rule[op]
    value = _get(data, var)  # a missing Variable is a runtime error, as in AWS
    if op in _TYPE_TESTS:
        return _TYPE_TESTS[op](value) is rule[op]
    return _COMPARATORS[op](value, rule[op])


# ───────────────────────────── Definition ─────────────────────────────

_COMMON = {"Type", "Comment"}
_ALLOWED_FIELDS = {
    "Task": _COMMON | {"Resource", "Next", "End", "InputPath", "OutputPath", "ResultPath", "Catch"},
    "Pass": _COMMON | {"Result", "Next", "End", "InputPath", "OutputPath", "ResultPath"},
    "Choice": _COMMON | {"Choices", "Default", "InputPath", "OutputPath"},
    "Succeed": _COMMON | {"InputPath", "OutputPath"},
    "Fail": _COMMON | {"Error", "Cause"},
}
_TOP_LEVEL = {"StartAt", "States", "Comment", "Version", "QueryLanguage"}


class StateMachine:
    """A validated ASL definition."""

    def __init__(self, definition: dict):
        if not isinstance(definition, dict):
            raise AslError("definition must be a JSON object")
        unknown = set(definition) - _TOP_LEVEL
        if unknown:
            raise AslError(f"unsupported top-level fields: {sorted(unknown)}")
        if definition.get("QueryLanguage", "JSONPath") != "JSONPath":
            raise AslError("only QueryLanguage JSONPath is supported")
        self.definition = definition
        self.states: dict[str, dict] = definition.get("States") or {}
        self.start_at: str = definition.get("StartAt", "")
        if self.start_at not in self.states:
            raise AslError(f"StartAt {self.start_at!r} is not a state")
        for name, st in self.states.items():
            self._validate_state(name, st)

    @classmethod
    def load(cls, path: str | Path) -> "StateMachine":
        return cls(json.loads(Path(path).read_text(encoding="utf-8")))

    def _target(self, name: str, target: Any) -> None:
        if target not in self.states:
            raise AslError(f"{name}: transition to unknown state {target!r}")

    def _validate_state(self, name: str, st: dict) -> None:
        typ = st.get("Type")
        if typ not in _ALLOWED_FIELDS:
            raise AslError(f"{name}: unsupported state type {typ!r}")
        unknown = set(st) - _ALLOWED_FIELDS[typ]
        if unknown:
            raise AslError(f"{name}: unsupported fields for {typ}: {sorted(unknown)}")
        for key in ("InputPath", "OutputPath", "ResultPath"):
            if st.get(key) is not None and key in st:
                _parse_path(st[key])
        if typ in ("Task", "Pass"):
            if ("Next" in st) == bool(st.get("End")):
                raise AslError(f"{name}: needs exactly one of Next or End: true")
            if "Next" in st:
                self._target(name, st["Next"])
        if typ == "Task":
            if not isinstance(st.get("Resource"), str):
                raise AslError(f"{name}: Task needs a string Resource")
            for i, c in enumerate(st.get("Catch", [])):
                errs = c.get("ErrorEquals")
                if not errs or not all(isinstance(e, str) for e in errs):
                    raise AslError(f"{name}.Catch[{i}]: ErrorEquals must be a non-empty list of strings")
                if "States.ALL" in errs and (len(errs) != 1 or i != len(st["Catch"]) - 1):
                    raise AslError(f"{name}.Catch[{i}]: States.ALL must stand alone in the last catcher")
                if set(c) - {"ErrorEquals", "Next", "ResultPath", "Comment"}:
                    raise AslError(f"{name}.Catch[{i}]: unsupported fields {sorted(set(c) - {'ErrorEquals', 'Next', 'ResultPath', 'Comment'})}")
                if c.get("ResultPath") is not None and "ResultPath" in c:
                    _parse_path(c["ResultPath"])
                self._target(f"{name}.Catch[{i}]", c.get("Next"))
        if typ == "Choice":
            choices = st.get("Choices")
            if not isinstance(choices, list) or not choices:
                raise AslError(f"{name}: Choice needs a non-empty Choices list")
            for i, rule in enumerate(choices):
                _validate_rule(rule, f"{name}.Choices[{i}]", True)
                self._target(name, rule["Next"])
            if "Default" in st:
                self._target(name, st["Default"])


# ───────────────────────────── Execution ─────────────────────────────

@dataclass
class ViewRequested:
    """The machine is waiting for the user. Render `view`, then call `send()` with the result."""
    state: str
    resource: str
    view: str
    input: Any


@dataclass
class ActionRejected:
    """`send()` got an action that is not available. Nothing ran; `view` is still pending."""
    result: Any
    view: ViewRequested


@dataclass
class Succeeded:
    output: Any


@dataclass
class Failed:
    error: str
    cause: str
    state: str | None = None


Event = Union[ViewRequested, ActionRejected, Succeeded, Failed]


@dataclass
class Execution:
    machine: StateMachine
    input: Any = field(default_factory=dict)
    handlers: dict[str, Callable[[Any], Any]] = field(default_factory=dict)
    default_handler: Callable[[str, Any], Any] | None = None
    await_prefixes: tuple[str, ...] = ("gitdesk:ui/",)
    live_state: Callable[[], dict] | None = None
    max_transitions: int = 10_000
    on_enter: Callable[[str, dict, Any], None] | None = None
    disabled_states: tuple[str, ...] = ("Action.Disabled",)
    reject_unavailable: bool = True

    def __post_init__(self) -> None:
        self.data: Any = copy.deepcopy(self.input)
        self.current: str | None = None
        self.trace: list[str] = []
        self.result: Event | None = None
        self._waiting: ViewRequested | None = None

    # public API ─────────────────────────────────────────────

    def start(self) -> Event:
        if self.current is not None:
            raise RuntimeError("execution already started")
        self.current = self.machine.start_at
        return self._run()

    def send(self, result: Any) -> Event:
        """Answer the pending ViewRequested with the user's result."""
        if self._waiting is None:
            raise RuntimeError("execution is not waiting for a view result")
        if self.reject_unavailable and not self.is_available(result):
            return ActionRejected(copy.deepcopy(result), self._waiting)
        self._waiting = None
        return self._finish_task(self.machine.states[self.current], result) or self._run()

    def is_available(self, result: Any) -> bool:
        """Would `send(result)` do anything? Dry-runs Choice/Pass states up to the first Task."""
        if self._waiting is None:
            raise RuntimeError("execution is not waiting for a view result")
        view_state = self.current
        st = self.machine.states[view_state]
        data = self._with_live(self.data)
        try:
            data = _select(_place(data, st.get("ResultPath", _ABSENT), result), st.get("OutputPath", _ABSENT))
        except _PathMissing:
            return True
        if st.get("End"):
            return True
        name = st["Next"]
        for _ in range(self.max_transitions):
            if name in self.disabled_states:
                return False
            s = self.machine.states[name]
            typ = s["Type"]
            if typ == "Task":
                return name != view_state
            if typ in ("Succeed", "Fail"):
                return True
            try:
                effective = _select(data, s.get("InputPath", _ABSENT))
                if typ == "Pass":
                    res = copy.deepcopy(s["Result"]) if "Result" in s else effective
                    data = _select(_place(data, s.get("ResultPath", _ABSENT), res), s.get("OutputPath", _ABSENT))
                    if s.get("End"):
                        return True
                    name = s["Next"]
                else:  # Choice
                    target = next((r["Next"] for r in s["Choices"] if _eval_rule(r, effective)), None)
                    target = target or s.get("Default")
                    if target is None:
                        return True
                    data = _select(effective, s.get("OutputPath", _ABSENT))
                    name = target
            except _PathMissing:
                return True  # depends on payload fields the caller did not supply
        return True

    def _with_live(self, data: Any) -> Any:
        if self.live_state is None or not isinstance(data, dict):
            return data
        return {**data, **copy.deepcopy(self.live_state())}

    @property
    def done(self) -> bool:
        return isinstance(self.result, (Succeeded, Failed))

    # internals ──────────────────────────────────────────────

    def _fail(self, error: str, cause: str) -> Failed:
        self.result = Failed(error, cause, self.current)
        return self.result

    def _goto(self, st: dict, output: Any) -> Event | None:
        self.data = output
        if st.get("End"):
            self.result = Succeeded(output)
            return self.result
        self.current = st["Next"]
        return None

    def _finish_task(self, st: dict, result: Any) -> Event | None:
        try:
            placed = _place(self.data, st.get("ResultPath", _ABSENT), result)
            output = _select(placed, st.get("OutputPath", _ABSENT))
        except _PathMissing as e:
            return self._fail("States.Runtime", f"{self.current}: path not found: {e}")
        return self._goto(st, output)

    def _catch(self, st: dict, error: str, cause: str) -> Event | None:
        for c in st.get("Catch", []):
            names = c["ErrorEquals"]
            if error in names or "States.ALL" in names or ("States.TaskFailed" in names and error != "States.Timeout"):
                try:
                    self.data = _place(self.data, c.get("ResultPath", _ABSENT), {"Error": error, "Cause": cause})
                except _PathMissing as e:
                    return self._fail("States.Runtime", f"{self.current}: path not found: {e}")
                self.current = c["Next"]
                return None
        return self._fail(error, cause)

    def _run(self) -> Event:
        steps = 0
        while True:
            steps += 1
            if steps > self.max_transitions:
                return self._fail("States.Runtime", f"more than {self.max_transitions} transitions without "
                                  "waiting for a view; the machine is probably looping")
            name = self.current
            st = self.machine.states[name]
            self.trace.append(name)
            if self.on_enter:  # before the live-state merge, so the hook can update live state for this state
                self.on_enter(name, st, self.data)
            if self.live_state is not None:
                if not isinstance(self.data, dict):
                    return self._fail("States.Runtime", f"{name}: live_state needs object data")
                self.data = self._with_live(self.data)
            try:
                effective = _select(self.data, st.get("InputPath", _ABSENT))
            except _PathMissing as e:
                return self._fail("States.Runtime", f"{name}: InputPath not found: {e}")

            typ = st["Type"]
            if typ == "Pass":
                result = copy.deepcopy(st["Result"]) if "Result" in st else effective
                ev = self._finish_task(st, result)
            elif typ == "Task":
                resource = st["Resource"]
                if resource.startswith(self.await_prefixes):
                    prefix = next(p for p in self.await_prefixes if resource.startswith(p))
                    self._waiting = ViewRequested(name, resource, resource[len(prefix):], effective)
                    return self._waiting
                handler = self.handlers.get(resource)
                try:
                    if handler is not None:
                        result = handler(effective)
                    elif self.default_handler is not None:
                        result = self.default_handler(resource, effective)
                    else:
                        raise TaskError("States.TaskFailed", f"no handler for resource {resource!r}")
                except TaskError as e:
                    ev = self._catch(st, e.error, e.cause)
                except Exception as e:  # noqa: BLE001 - any handler failure is a task failure
                    ev = self._catch(st, "States.TaskFailed", f"{type(e).__name__}: {e}")
                else:
                    ev = self._finish_task(st, result)
            elif typ == "Choice":
                try:
                    target = next((r["Next"] for r in st["Choices"] if _eval_rule(r, effective)), None)
                except _PathMissing as e:
                    return self._fail("States.Runtime", f"{name}: choice variable not found: {e}")
                target = target or st.get("Default")
                if target is None:
                    return self._fail("States.NoChoiceMatched", f"{name}: no rule matched and no Default")
                try:
                    self.data = _select(effective, st.get("OutputPath", _ABSENT))
                except _PathMissing as e:
                    return self._fail("States.Runtime", f"{name}: OutputPath not found: {e}")
                self.current = target
                ev = None
            elif typ == "Succeed":
                try:
                    self.result = Succeeded(_select(effective, st.get("OutputPath", _ABSENT)))
                except _PathMissing as e:
                    return self._fail("States.Runtime", f"{name}: OutputPath not found: {e}")
                return self.result
            else:  # Fail
                return self._fail(st.get("Error", "States.Fail"), st.get("Cause", ""))
            if ev is not None:
                return ev
