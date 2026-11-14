"""uim: loader, checker and reference runtime for the UI machine format.

The format is specified in uim/docs/ui-machine-format.md, and its JSON Schema is
uim/docs/ui-machine.schema.json. This module is the executable reference for both. It only uses
the Python 3.9+ standard library.

    python3 prototype/uim/uim.py check docs/ux/gitdesk-ui.json   # schema + semantic checks
    python3 prototype/uim/uim.py fmt machine.json                # rewrite in canonical layout

docs/ux/gitdesk-ui.json is generated from docs/ux/gitdesk-ui.ziggy by `zig build json`, already in
that layout. Edit the .ziggy file, not the JSON.

Runtime in short (pure: it never does IO itself):

    rt = Runtime(Machine.load(path), app)      # app: the project's App (model, reducers, view models)
    ev = rt.start()                            # Shown | Requested(request) | ...
    ev = rt.send("changes.file.select", {"path": "app.js"})
                                               # -> Requested(Request(id, "Op.LoadDiff", {...}))
    ev = rt.resolve(ev.request.id, result={...})   # or error=OpError(...); -> Shown(view, view_model, actions)

`Host` drives a runtime with injected executors, the way the Zig bridge will.
"""

from __future__ import annotations

import copy
import functools
import json
import re
import sys
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Callable, Union

FORMAT = "ui-machine/1"
# The errors the runtime and the host raise themselves. They carry no data.
OWN_ERRORS = frozenset({"Internal", "Busy", "Superseded", "Cancelled"})
SCHEMA_PATH = Path(__file__).resolve().parents[2] / "uim" / "docs" / "ui-machine.schema.json"
RESERVED_TARGETS = ("back", "home", "stay", "quit")
TRANSIENT_RANK = {"foldout": 1, "popover": 2, "menu": 3}
MAX_STEPS = 1000

__all__ = [
    "MachineError", "NoSuchList", "NotRunning", "OpError", "Machine", "App", "Runtime", "Host", "OpCall", "Request", "Frame", "DEFER",
    "Shown", "Requested", "Rejected", "Finished", "Failed", "schema_errors",
]


class MachineError(Exception):
    """The machine file is invalid."""


class NotRunning(RuntimeError):
    """A message arrived before `start`, or one that needs a running session after it finished."""


class NoSuchList(LookupError):
    """`slice` for a list the top view's view model doesn't have. App.slice raises it; the runtime
    passes it to the caller and the machine doesn't change."""


class OpError(Exception):
    """A failed operation. `name` selects the error route, e.g. "Git.MergeConflict". `data` is
    passed to App.apply_error, e.g. the repository status a conflict left behind. If the machine
    declares a schema for `name` in `errorData`, data that doesn't match it makes the error
    Internal."""

    def __init__(self, name: str, cause: str = "", data: Any = None):
        super().__init__(f"{name}: {cause}" if cause else name)
        self.name = name
        self.cause = cause
        self.data = data


# ───────────────────────────── JSON Schema (subset) ─────────────────────────────
# Supported: type, const, enum, properties, required, additionalProperties, propertyNames,
# items, minItems, minLength, minimum, maximum, minProperties, maxProperties, anyOf, $ref to
# "#/..." in the root document. Annotations (title, description, ...) are ignored. `pattern` is
# checked too, but only the format schema may use it: a machine's schemas are limited to
# SCHEMA_KEYWORDS, the keywords the Zig validator checks as well.

SCHEMA_KEYWORDS = frozenset({
    "type", "const", "enum", "properties", "required", "additionalProperties", "propertyNames", "items",
    "minItems", "minLength", "minimum", "maximum", "minProperties", "maxProperties", "anyOf", "$ref", "$defs",
    "$schema", "title", "description", "comment", "$comment", "default", "examples",
})

_TYPES = {
    "object": lambda v: isinstance(v, dict),
    "array": lambda v: isinstance(v, list),
    "string": lambda v: isinstance(v, str),
    "boolean": lambda v: isinstance(v, bool),
    # A number without a fractional part is an integer, however it is written (3 or 3.0).
    "integer": lambda v: (isinstance(v, int) and not isinstance(v, bool))
    or (isinstance(v, float) and v.is_integer()),
    "number": lambda v: isinstance(v, (int, float)) and not isinstance(v, bool),
    "null": lambda v: v is None,
}
# The order in which the checker names types, and tells the type of a constant.
_TYPE_ORDER = ("null", "boolean", "integer", "number", "string", "array", "object")


def _a(noun: str) -> str:
    return f"an {noun}" if noun[0] in "aeiou" else f"a {noun}"


def _resolve_ref(root: dict, ref: str) -> dict:
    if not ref.startswith("#/"):
        raise MachineError(f"only local $refs are supported: {ref}")
    node: Any = root
    for part in ref[2:].split("/"):
        if not isinstance(node, dict) or part not in node:
            raise MachineError(f"unresolvable $ref {ref}")
        node = node[part]
    return node


def schema_errors(schema: Any, value: Any, root: Any = None, path: str = "$") -> list[str]:
    """Validate `value` against `schema`. Returns a list of messages (empty when valid)."""
    root = schema if root is None else root
    if schema is True or schema == {}:
        return []
    if schema is False:
        return [f"{path}: not allowed"]
    if "$ref" in schema:
        errs = schema_errors(_resolve_ref(root, schema["$ref"]), value, root, path)
        rest = {k: v for k, v in schema.items() if k != "$ref"}
        return errs + (schema_errors(rest, value, root, path) if rest else [])
    errs: list[str] = []
    t = schema.get("type")
    if t is not None:
        types = t if isinstance(t, list) else [t]
        if not any(_TYPES[x](value) for x in types):
            return [f"{path}: expected {' or '.join(types)}, got {type(value).__name__}"]
    if "const" in schema and value != schema["const"]:
        errs.append(f"{path}: must be {schema['const']!r}")
    if "enum" in schema and value not in schema["enum"]:
        errs.append(f"{path}: must be one of {schema['enum']}")
    if "anyOf" in schema and not any(not schema_errors(s, value, root, path) for s in schema["anyOf"]):
        detail = min((schema_errors(s, value, root, path) for s in schema["anyOf"]), key=len)
        errs.append(f"{path}: matches no alternative ({'; '.join(detail[:2])})")
    if isinstance(value, str):
        if "minLength" in schema and len(value) < schema["minLength"]:
            errs.append(f"{path}: shorter than {schema['minLength']}")
        if "pattern" in schema and not re.search(schema["pattern"], value):
            errs.append(f"{path}: does not match {schema['pattern']}")
    if _TYPES["number"](value):
        if "minimum" in schema and value < schema["minimum"]:
            errs.append(f"{path}: below {schema['minimum']}")
        if "maximum" in schema and value > schema["maximum"]:
            errs.append(f"{path}: above {schema['maximum']}")
    if isinstance(value, list):
        if "minItems" in schema and len(value) < schema["minItems"]:
            errs.append(f"{path}: fewer than {schema['minItems']} items")
        if "items" in schema:
            for i, item in enumerate(value):
                errs += schema_errors(schema["items"], item, root, f"{path}[{i}]")
    if isinstance(value, dict):
        if "minProperties" in schema and len(value) < schema["minProperties"]:
            errs.append(f"{path}: fewer than {schema['minProperties']} properties")
        if "maxProperties" in schema and len(value) > schema["maxProperties"]:
            errs.append(f"{path}: more than {schema['maxProperties']} properties")
        for key in schema.get("required", []):
            if key not in value:
                errs.append(f"{path}: missing {key!r}")
        props = schema.get("properties", {})
        extra = schema.get("additionalProperties", True)
        for key, item in value.items():
            sub = f"{path}.{key}"
            if "propertyNames" in schema:
                errs += [f"{sub}: bad name ({e.split(': ', 1)[-1]})"
                         for e in schema_errors(schema["propertyNames"], key, root, sub)]
            if key in props:
                errs += schema_errors(props[key], item, root, sub)
            elif extra is False:
                errs.append(f"{sub}: unexpected property")
            elif isinstance(extra, dict):
                errs += schema_errors(extra, item, root, sub)
    return errs


# ───────────────────────────── conditions ─────────────────────────────

_MISSING = object()
_OPERATORS: dict[str, Callable[[Any, Any], bool]] = {
    "StringEquals": lambda v, x: isinstance(v, str) and v == x,
    "StringMatches": lambda v, x: isinstance(v, str) and _glob(v, x),
    "NumericEquals": lambda v, x: _TYPES["number"](v) and v == x,
    "NumericLessThan": lambda v, x: _TYPES["number"](v) and v < x,
    "NumericLessThanEquals": lambda v, x: _TYPES["number"](v) and v <= x,
    "NumericGreaterThan": lambda v, x: _TYPES["number"](v) and v > x,
    "NumericGreaterThanEquals": lambda v, x: _TYPES["number"](v) and v >= x,
    "BooleanEquals": lambda v, x: isinstance(v, bool) and v is x,
    "IsNull": lambda v, x: (v is None) is x,
    "IsString": lambda v, x: isinstance(v, str) is x,
    "IsNumeric": lambda v, x: _TYPES["number"](v) is x,
    "IsBoolean": lambda v, x: isinstance(v, bool) is x,
}


def _glob(value: str, pattern: str) -> bool:
    parts, i = [], 0
    while i < len(pattern):
        if pattern[i] == "\\" and i + 1 < len(pattern):
            parts.append(re.escape(pattern[i + 1]))
            i += 2
        else:
            parts.append(".*" if pattern[i] == "*" else re.escape(pattern[i]))
            i += 1
    return re.fullmatch("".join(parts), value, re.S) is not None


def _lookup(ctx: Any, path: str) -> Any:
    """The value at `path`, or _MISSING. A key left out of an object that exists is None, as in a `?T`."""
    cur = ctx
    keys = path.split(".")[1:]
    for i, key in enumerate(keys):
        if not isinstance(cur, dict):
            return _MISSING
        if key not in cur:
            return None if i == len(keys) - 1 else _MISSING
        cur = cur[key]
    return cur


def evaluate(cond: dict, ctx: dict) -> bool:
    """Evaluate a condition (ui-machine-format.md, section 6). A missing Variable makes a comparison false."""
    if "And" in cond:
        return all(evaluate(c, ctx) for c in cond["And"])
    if "Or" in cond:
        return any(evaluate(c, ctx) for c in cond["Or"])
    if "Not" in cond:
        return not evaluate(cond["Not"], ctx)
    op, operand = next((k, v) for k, v in cond.items() if k != "Variable")
    value = _lookup(ctx, cond["Variable"])
    if op == "IsPresent":
        return (value is not _MISSING and value is not None) is operand
    return value is not _MISSING and _OPERATORS[op](value, operand)


def _variables(cond: dict):
    if "And" in cond or "Or" in cond:
        for c in cond.get("And", cond.get("Or")):
            yield from _variables(c)
    elif "Not" in cond:
        yield from _variables(cond["Not"])
    else:
        yield cond["Variable"]


# ───────────────────────────── machine ─────────────────────────────

class Machine:
    """A loaded and checked machine. Raises MachineError listing every problem found."""

    def __init__(self, doc: dict, schema: dict | None = None):
        schema = schema if schema is not None else json.loads(SCHEMA_PATH.read_text(encoding="utf-8"))
        problems = schema_errors(schema, doc)
        if problems:
            raise MachineError("does not match the format schema:\n  " + "\n  ".join(problems[:30]))
        self.doc = doc
        self.state_schema: dict = doc["state"]
        self.views: dict[str, dict] = doc["views"]
        self.routes: dict[str, dict] = doc.get("routes", {})
        self.operations: dict[str, dict] = doc["operations"]
        self.global_actions: dict[str, dict] = doc.get("global", {})
        self.errors: dict[str, Any] = doc.get("errors", {})
        self.error_data: dict[str, Any] = doc.get("errorData", {})
        self.notifications: dict[str, Any] = doc.get("notifications", {})
        self.form_fields: dict[str, Any] = doc.get("forms", {})
        self.tasks: dict[str, dict] = doc.get("tasks", {})
        self.invariants: dict[str, dict] = doc.get("invariants", {})
        self._exclusive: dict[tuple[str, str], bool] = {}
        problems = self._check()
        if problems:
            raise MachineError("semantic problems:\n  " + "\n  ".join(problems))

    @classmethod
    def load(cls, path: str | Path) -> "Machine":
        return cls(json.loads(Path(path).read_text(encoding="utf-8")))

    # lookups ────────────────────────────────────────────────

    def kind_of(self, name: str) -> str | None:
        if name in self.views:
            return "view"
        if name in self.routes:
            return "route"
        if name in self.operations:
            return "operation"
        return None

    def actions_of(self, view: str) -> dict[str, dict]:
        """Actions a view accepts: its own, plus the global ones if it is global. Own ones win."""
        v = self.views[view]
        return {**(self.global_actions if v.get("global") else {}), **v["actions"]}

    def _object_schema(self, schema: dict) -> dict:
        if "$ref" in schema:
            schema = {**_resolve_ref(self.doc, schema["$ref"]), **{k: v for k, v in schema.items() if k != "$ref"}}
        return {"type": "object", "additionalProperties": False, **schema}

    def payload_schema(self, spec: dict) -> dict:
        return self._object_schema(spec.get("payload", {}))

    def view_model_schema(self, view: str) -> dict:
        """The view model of a view, an object (ui-machine-format.md, section 3). None declared: `{}`."""
        return self._object_schema(self.views[view].get("viewModel", {}))

    def fields_schema(self, form: str) -> dict:
        """The fields an edit of a form sends, an object (section 8). None declared: none."""
        return self._object_schema(self.form_fields.get(form, {}))

    def subject_schema(self, op: str) -> dict:
        """The subject of an operation's request (section 5). None declared: null."""
        return self.operations[op].get("subject", {"type": "null"})

    def params_schema(self, name: str) -> dict:
        """The params a view or operation declares (ui-machine-format.md, section 3.2). None declared: none held."""
        spec = self.views.get(name) or self.operations[name]
        return self._object_schema(spec.get("params", {}))

    def scope(self, name: str, context: dict) -> tuple[dict, list[str]]:
        """What view or operation `name` takes from `context`: only the params it declares.
        Returns (params, problems); problems are schema violations, e.g. a missing required param."""
        schema = self.params_schema(name)
        params = {k: copy.deepcopy(v) for k, v in context.items() if k in schema.get("properties", {})}
        return params, schema_errors(schema, params, self.doc, "params")

    def mode_of(self, op: str) -> str:
        """How the machine treats an operation's request: "blocking", "detached" or "concurrent"."""
        return self.operations[op].get("mode", "blocking")

    def _reaches_exclusive(self, target: Any, then_override: Any = None, seen: set | None = None) -> bool:
        """Can resolving `target` start a blocking or detached operation before it shows a view?
        Routes may take any case, and a concurrent operation continues with its `then` at once."""
        name = target["replace"] if isinstance(target, dict) else target
        seen = set() if seen is None else seen
        if name in RESERVED_TARGETS or name in seen:
            return False
        seen.add(name)
        kind = self.kind_of(name)
        if kind == "route":
            route = self.routes[name]
            return any(self._reaches_exclusive(t, then_override, seen)
                       for t in [c["do"] for c in route["cases"]] + [route["otherwise"]])
        if kind == "operation":
            if self.mode_of(name) != "concurrent":
                return True
            return self._reaches_exclusive(then_override if then_override is not None
                                           else self.operations[name]["then"], None, seen)
        return False

    def is_exclusive(self, view: str, action: str) -> bool:
        """Does this action need the one slot that blocking and detached operations share?"""
        key = (view, action)
        if key not in self._exclusive:
            spec = self.actions_of(view)[action]
            self._exclusive[key] = self._reaches_exclusive(spec["do"], spec.get("then"))
        return self._exclusive[key]

    def _state_node(self, node: Any) -> Any:
        """`node` of the state schema without its `$ref`s, which point into the machine's `$defs`,
        and without the null of a `?T`, an `anyOf` of a schema and null."""
        for _ in range(32):
            if isinstance(node, dict) and isinstance(node.get("anyOf"), list):
                rest = [s for s in node["anyOf"] if s != {"type": "null"}]
                if len(rest) != 1:
                    return node
                node = rest[0]
            elif isinstance(node, dict) and isinstance(node.get("$ref"), str):
                try:
                    node = _resolve_ref(self.doc, node["$ref"])
                except MachineError:
                    return None  # reported as a $ref that can't be resolved
            else:
                return node
        return node

    def form_ids(self) -> set[str]:
        """The forms: the fields of the state's `forms`."""
        state = self._state_node(self.state_schema) or {}
        forms = self._state_node(state.get("properties", {}).get("forms", {})) or {}
        return set(forms.get("properties", {}))

    # checks ─────────────────────────────────────────────────
    # Problems are reported as "location: message", with the location as a path into the machine
    # file. The Zig loader (uim/src/load.zig, uim/src/check.zig) reports the same ones.

    def _where(self, name: str) -> str:
        return f"$.{self.kind_of(name)}s.{name}"

    def _action_where(self, view: str, action: str) -> str:
        """Where an action a view accepts is defined: in the view, or among the global ones."""
        return f"$.views.{view}.actions.{action}" if action in self.views[view]["actions"] else f"$.global.{action}"

    def _state_path_exists(self, path: str) -> bool:
        """Is the variable declared in the state's type? A dictionary has every key, and `any`
        every path; so does an object that doesn't list its properties, unless it forbids
        additional ones."""
        node: Any = self.state_schema
        for key in path.split(".")[1:]:
            node = self._state_node(node)
            if node is True or node == {}:
                return True
            if not isinstance(node, dict):
                return False
            props = node.get("properties")
            if props is None:
                extra = node.get("additionalProperties", True)
                if node.get("type") != "object" or extra is False:
                    return False
                if extra is True:
                    return True
                node = extra
                continue
            if not isinstance(props, dict) or key not in props:
                return False
            node = props[key]
        return True

    def _check(self) -> list[str]:
        """Every problem of the machine. The checks come in steps, and each step after the first
        only runs on a machine without problems so far: reachability, then detached operations,
        then params."""
        p: list[str] = []
        seen: dict[str, str] = {}
        for section in ("views", "routes", "operations"):
            for name in self.doc.get(section, {}):
                if name in seen:
                    p.append(f'$.{section}: "{name}" is already defined as {_a(seen[name])}')
                else:
                    seen[name] = section[:-1]
                if name in RESERVED_TARGETS:
                    p.append(f'$.{section}: "{name}" is a reserved word')
        forms = self.form_ids()
        state_roots = set((self._state_node(self.state_schema) or {}).get("properties", {}))
        for reserved in ("view", "params", "payload", "error"):
            if reserved in state_roots:
                p.append(f'$.state: "{reserved}" is reserved for the runtime')

        def target(where: str, t: Any) -> None:
            name = t["replace"] if isinstance(t, dict) else t
            if isinstance(t, dict) and name in RESERVED_TARGETS:
                p.append(f'{where}: "replace" needs a view, route or operation, not "{name}"')
            elif name not in RESERVED_TARGETS and self.kind_of(name) is None:
                p.append(f'{where + ".replace" if isinstance(t, dict) else where}: unknown target "{name}"')

        def declared(views: list[str]) -> set[str]:
            names: set[str] = set()
            for v in views:
                try:
                    names |= set(self.params_schema(v).get("properties", {}))
                except MachineError:
                    pass  # reported as a $ref that can't be resolved
            return names

        def condition(where: str, cond: dict, roots: set[str], params: set[str] | None = None) -> None:
            """`roots` is what the condition may read besides the live state and `$.view`; `params`
            are the params of the view it belongs to, or None where any may be read."""
            for var in _variables(cond):
                path = var.split(".")[1:]
                if path[0] == "view":
                    continue
                if path[0] in ("params", "payload", "error"):
                    if path[0] not in roots:
                        p.append(f"{where}: {var} is not available here")
                    elif path[0] == "params" and params is not None and len(path) > 1 and path[1] not in params:
                        p.append(f"{where}: {var} is not a declared param of the view")
                elif not self._state_path_exists(var):
                    p.append(f"{where}: {var} is not in the state's type")

        def actions(where: str, acts: dict, view: dict | None, params: set[str]) -> None:
            for name, spec in acts.items():
                w = f"{where}.{name}"
                target(f"{w}.do", spec["do"])
                if "then" in spec:
                    if self.kind_of(spec["do"] if isinstance(spec["do"], str) else "") != "operation":
                        p.append(f'{w}: "then" is only allowed when "do" is an operation')
                    target(f"{w}.then", spec["then"])
                if "when" in spec:
                    condition(f"{w}.when", spec["when"], {"params"}, params)
                if spec.get("validForm") and not (view and view.get("form")):
                    p.append(f'{w}: "validForm" is used on a view without a form')
                for dropped in spec.get("drop", []):
                    if dropped not in params:
                        p.append(f'{w}: drops "{dropped}", which is not a declared param of the view')

        # A global action may read and drop what at least one global view declares.
        actions("$.global", self.global_actions, None, declared([n for n, v in self.views.items() if v.get("global")]))
        for name, view in self.views.items():
            w = f"$.views.{name}"
            if view.get("form") and view["form"] not in forms:
                p.append(f'{w}: form "{view["form"]}" is not a field of the state\'s "forms"')
            if view["kind"] != "main" and not view["actions"]:
                p.append(f"{w}: a {view['kind']} needs at least one action, so it can be left")
            actions(f"{w}.actions", view["actions"], view, declared([name]))
            if "requires" in view:
                leave = view["requires"]["otherwise"]
                if leave in ("back", "home"):
                    if view["kind"] == "main":
                        p.append(f'{w}.requires: a main view\'s "otherwise" must name a view')
                elif leave == name:
                    p.append(f'{w}.requires: "otherwise" can\'t be the view itself')
                elif self.kind_of(leave) != "view":
                    kind = self.kind_of(leave)
                    p.append(f'{w}.requires: "otherwise" must be back, home or a view, not '
                             + (f'the {kind} "{leave}"' if kind else f'"{leave}"'))
                condition(f"{w}.requires.holds", view["requires"]["holds"], {"params"}, declared([name]))
        for name, route in self.routes.items():
            for i, case in enumerate(route["cases"]):
                condition(f"$.routes.{name}.cases[{i}].when", case["when"], {"params", "payload", "error"})
                target(f"$.routes.{name}.cases[{i}].do", case["do"])
            target(f"$.routes.{name}.otherwise", route["otherwise"])
        for name, op in self.operations.items():
            target(f"$.operations.{name}.then", op["then"])
            for err, t in op.get("errors", {}).items():
                target(f"$.operations.{name}.errors.{err}", t)
        for err, t in self.errors.items():
            target(f"$.errors.{err}", t)
        for err in self.error_data:
            if err in OWN_ERRORS:
                p.append(f"$.errorData: {err} is raised by the runtime or the host, without data")
        for form in self.form_fields:
            if form not in forms:
                p.append(f'$.forms: form "{form}" is not a field of the state\'s "forms"')
        target("$.start", self.doc["start"])
        for name, task in self.tasks.items():
            if name in seen:
                p.append(f'$.tasks: "{name}" is already defined as {_a(seen[name])}')
            if self.kind_of(task["op"]) != "operation":
                p.append(f'$.tasks.{name}: "op" must name an operation')
            if "when" in task:
                condition(f"$.tasks.{name}.when", task["when"], set())
        for name, invariant in self.invariants.items():
            condition(f"$.invariants.{name}.holds", invariant["holds"], set())
        for where, schema in self._schemas():
            p += [f"{where}: {e}" for e in self._unresolved_refs(schema, self.doc)]
        p += self._unsupported_keywords()
        p += self._without_c_layout()
        if not p:
            p += [f'{self._where(n)}: can\'t be reached from "start" or a task'
                  for n in seen if n not in self._reachable()]
        if not p:
            p += self._detached_problems()
        if not p:
            p += self._missing_params()
        return p

    def _schemas(self) -> list[tuple[str, Any]]:
        """Every schema of the machine with its location, except `$defs`."""
        found: list[tuple[str, Any]] = [("$.state", self.state_schema)]
        for where, acts in [("$.global", self.global_actions)] + [
                (f"$.views.{v}.actions", view["actions"]) for v, view in self.views.items()]:
            found += [(f"{where}.{a}.payload", spec["payload"]) for a, spec in acts.items() if "payload" in spec]
        for section, keys in (("views", ("params", "viewModel")),
                              ("operations", ("params", "request", "result", "subject", "progress"))):
            for name, spec in self.doc[section].items():
                found += [(f"$.{section}.{name}.{key}", spec[key]) for key in keys if key in spec]
        for name, view in self.views.items():
            found += [(f"$.views.{name}.lists.{list_}", item) for list_, item in view.get("lists", {}).items()]
        found += [(f"$.errorData.{name}", schema) for name, schema in self.error_data.items()]
        found += [(f"$.notifications.{kind}", schema) for kind, schema in self.notifications.items()]
        found += [(f"$.forms.{form}", schema) for form, schema in self.form_fields.items()]
        return found

    def _detached_problems(self) -> list[str]:
        """A detached operation holds the slot, and the view it started in may be gone when it
        ends. So its `then` cannot start another blocking or detached operation, and its error
        routes cannot close a view."""
        found: list[str] = []
        exclusive = "a detached operation can't continue with a blocking or detached one"

        def closes(t: Any) -> bool:
            return isinstance(t, dict) or t in ("back", "home")

        detached = [n for n in self.operations if self.mode_of(n) == "detached"]
        for name in detached:
            op = self.operations[name]
            if self._reaches_exclusive(op["then"]):
                found.append(f"$.operations.{name}.then: {exclusive}")
            found += [f"$.operations.{name}.errors.{err}: the error route of a detached operation can't close a view"
                      for err, t in op.get("errors", {}).items() if closes(t)]
        if detached:
            found += [f"$.errors.{err}: detached operations use this route, so it can't close a view"
                      for err, t in self.errors.items() if closes(t)]
        for where, acts in [("$.global", self.global_actions)] + [
                (f"$.views.{v}.actions", view["actions"]) for v, view in self.views.items()]:
            for action, spec in acts.items():
                if "then" in spec and spec["do"] in detached and self._reaches_exclusive(spec["then"]):
                    found.append(f"{where}.{action}.then: {exclusive}")
        return found

    def _missing_params(self) -> list[str]:
        """Every required param of a view or operation must be supplied on every way that leads to it:
        by the view the action is sent in (its required params, unless the action drops them), the
        action's constant `params`, or the required fields of its payload."""
        found: list[str] = []

        def walk(where: str, start: list[Any], supplied: set[str], sources: dict | None = None) -> None:
            """`sources` maps a param name to what may supply it: ("schema", what, schema) or
            ("value", what, constant). Each must fit the type the receiver declares."""
            seen, todo = set(), list(start)
            while todo:
                t = todo.pop()
                name = t["replace"] if isinstance(t, dict) else t
                if name in RESERVED_TARGETS or name in seen:
                    continue
                seen.add(name)
                kind = self.kind_of(name)
                if kind == "route":
                    route = self.routes[name]
                    todo += [c["do"] for c in route["cases"]] + [route["otherwise"]]
                    continue
                receiver = self.params_schema(name)
                missing = [r for r in receiver.get("required", []) if r not in supplied]
                if missing:
                    found.append(f"{where}: reaches {name} without its required params: {', '.join(missing)}")
                for param, schema in receiver.get("properties", {}).items():
                    for source in (sources or {}).get(param, []):
                        problem = self._type_mismatch(source, schema)
                        if problem:
                            found.append(f'{where}: {source[1]} doesn\'t fit the param "{param}" of {name} ({problem})')
                if kind == "operation":
                    op = self.operations[name]
                    todo += [op["then"], *op.get("errors", {}).values(), *self.errors.values()]

        for view in self.views:
            view_params = self.params_schema(view)
            for action, spec in self.actions_of(view).items():
                payload = self.payload_schema(spec)
                constants, always, drop = spec.get("params", {}), set(payload.get("required", [])), spec.get("drop", [])
                supplied = (set(view_params.get("required", [])) - set(drop)) | set(constants) | always
                # A payload field overrides a constant, which overrides a param of the view.
                sources: dict[str, list] = {}
                for param, schema in view_params.get("properties", {}).items():
                    if param not in drop and param not in constants and param not in always:
                        sources.setdefault(param, []).append(("schema", f'the param "{param}" of {view}', schema))
                for param, value in constants.items():
                    if param not in always:
                        sources.setdefault(param, []).append(("value", f"the constant {json.dumps(value)}", value))
                for param, schema in payload.get("properties", {}).items():
                    sources.setdefault(param, []).append(("schema", f'the payload field "{param}"', schema))
                # A global action is checked in every global view it is sent in.
                where = self._action_where(view, action)
                walk(where if where.startswith("$.views.") else f"{where} (sent in {view})",
                     [spec["do"]] + ([spec["then"]] if "then" in spec else []), supplied, sources)
        walk("$.start", [self.doc["start"]], set())
        for name, view in self.views.items():
            if "requires" in view:
                walk(f"$.views.{name}.requires.otherwise", [view["requires"]["otherwise"]], set())
        for name, task in self.tasks.items():
            walk(f"$.tasks.{name}", [task["op"]], set())
        return found

    def _types(self, schema: Any) -> set | None:
        """The JSON types a schema accepts, or None if it doesn't say (no `type`, `const` or `enum`)."""
        if not isinstance(schema, dict):
            return None
        if "$ref" in schema:
            schema = {**_resolve_ref(self.doc, schema["$ref"]), **{k: v for k, v in schema.items() if k != "$ref"}}
        values = [schema["const"]] if "const" in schema else schema.get("enum")
        if values is not None:
            return {next(t for t in _TYPE_ORDER if _TYPES[t](v)) for v in values}
        t = schema.get("type")
        if t is None:
            return None
        types = set(t) if isinstance(t, list) else {t}
        return types | {"integer"} if "number" in types else types

    def _type_mismatch(self, source: tuple, schema: dict) -> str | None:
        """Why a param source doesn't fit the receiver's schema, or None. A constant must match the
        schema; a schema must not admit a type the receiver refuses. Where either schema doesn't name
        its types, the runtime still catches a mismatch (the error `Internal`)."""
        kind, _, supplied = source
        if kind == "value":
            problems = schema_errors(schema, supplied, self.doc, "param")
            return problems[0].split(": ", 1)[1] if problems else None
        accepts, offers = self._types(schema), self._types(supplied)
        if accepts is None or offers is None or offers <= accepts:
            return None
        def names(types: set) -> str:  # "integer" isn't named next to "number", which includes it
            return " or ".join(t for t in _TYPE_ORDER if t in types and not (t == "integer" and "number" in types))
        return f"expected {names(accepts)}, may be {names(offers - accepts)}"

    def _unsupported_keywords(self) -> list[str]:
        """A schema may only use keywords the validator checks, so no rule is written down and then
        not enforced (annotations are allowed)."""
        found: list[str] = []

        def walk(schema: Any, where: str) -> None:
            if not isinstance(schema, dict):
                return
            for key, child in schema.items():
                if key not in SCHEMA_KEYWORDS:
                    found.append(f'{where}: "{key}" is not supported in schemas')
                elif key in ("properties", "$defs") and isinstance(child, dict):
                    for name, sub in child.items():
                        walk(sub, f"{where}.{name}")
                elif key == "anyOf" and isinstance(child, list):
                    for sub in child:
                        walk(sub, where)
                elif key in ("items", "additionalProperties", "propertyNames"):
                    walk(child, where)

        schemas = self._schemas()
        for where, schema in schemas[:1] + [(f"$.$defs.{n}", s) for n, s in self.doc.get("$defs", {}).items()] \
                + schemas[1:]:
            walk(schema, where)
        return found

    def _without_c_layout(self) -> list[str]:
        """A type of the types file (`$defs`) crosses the C ABI as a struct, so an item of a list and
        a value of a map is a string, a number, a boolean or a type by its name: not a list, a map
        or a value that may be null (types.zig refuses the same)."""
        found: list[str] = []

        def plain(schema: Any) -> bool:
            return isinstance(schema, dict) and ("$ref" in schema or "enum" in schema or
                                                 schema.get("type") in ("string", "integer", "number", "boolean"))

        def walk(schema: Any, where: str) -> None:
            if not isinstance(schema, dict):
                return
            for name, sub in schema.get("properties", {}).items():
                walk(sub, f"{where}.{name}")
            for sub in schema.get("anyOf", []):
                walk(sub, where)
            for key, what in (("items", "an item of a list"), ("additionalProperties", "a value of a map")):
                child = schema.get(key)
                if isinstance(child, dict):
                    if not plain(child):
                        found.append(f"{where}: {what} must be a string, a number, a boolean or a named type")
                    walk(child, where)

        for name, schema in self.doc.get("$defs", {}).items():
            walk(schema, f"$.$defs.{name}")
        return found

    def _unresolved_refs(self, schema: Any, root: Any = None) -> list[str]:
        root = self.doc if root is None else root
        found: list[str] = []
        if isinstance(schema, dict):
            if "$ref" in schema:
                try:
                    if not isinstance(schema["$ref"], str):
                        raise MachineError("not a string")
                    _resolve_ref(root, schema["$ref"])
                except MachineError:
                    found.append(f"can't resolve $ref {json.dumps(schema['$ref'])}")
            for key, v in schema.items():
                if key != "$ref":
                    found += self._unresolved_refs(v, root)
        elif isinstance(schema, list):
            for v in schema:
                found += self._unresolved_refs(v, root)
        return found

    def _reachable(self) -> set[str]:
        def names(t: Any) -> list[str]:
            n = t["replace"] if isinstance(t, dict) else t
            return [] if n in RESERVED_TARGETS else [n]

        edges: dict[str, list[str]] = {}
        default_errors = [n for t in self.errors.values() for n in names(t)]
        for name in self.views:
            edges[name] = [n for spec in self.actions_of(name).values()
                           for t in (spec["do"], spec.get("then", "stay")) for n in names(t)] \
                + names(self.views[name].get("requires", {}).get("otherwise", "stay"))
        for name, r in self.routes.items():
            edges[name] = [n for c in r["cases"] for n in names(c["do"])] + names(r["otherwise"])
        for name, op in self.operations.items():
            edges[name] = names(op["then"]) + [n for t in op.get("errors", {}).values() for n in names(t)] \
                + default_errors
        seen, todo = set(), names(self.doc["start"]) + [t["op"] for t in self.tasks.values()]
        while todo:
            n = todo.pop()
            if n not in seen:
                seen.add(n)
                todo += edges.get(n, [])
        return seen


# ───────────────────────────── runtime ─────────────────────────────
# The runtime is pure: it never does IO, reads a clock or makes random numbers. Every operation
# becomes exactly one effect request (or none, for operations the app core can do by itself).
# Whoever drives the runtime runs the request and reports back with resolve(). `Host` below is the
# reference driver; the Zig bridge plays that role in GitDesk.
#
# An operation's `mode` says how the machine treats its request:
# - blocking: the machine waits. Actions are rejected as busy (only `quit` gets through), and the
#   operation's `then` or error route follows the outcome.
# - detached: the machine continues with `then` at once, so the user can go on. A failure still
#   follows the error route when it arrives.
# - concurrent: like detached, but the outcome never navigates, and a newer request for the same
#   operation replaces an older one. Tasks run their operation this way.
# Blocking and detached operations share one slot: while one is in flight, no other can start.
# Requests can report progress, and cancellable ones can be cancelled (the executor then fails
# them with the error "Cancelled"). Messages about a request that is no longer in flight are ignored.

DEFER = object()  # an executor returns this when it will resolve the request later (Host.finish)


@dataclass
class Frame:
    view: str
    params: dict = field(default_factory=dict)


@dataclass
class OpCall:
    """The context of an operation: which one, the user action behind it, and where it happened.
    For a background task, `action` is None and `task` names the task. `id` is the id of the
    request the call makes, if it makes one; a call that ends without a request has no id of its own."""
    op: str
    action: str | None
    payload: dict
    params: dict
    view: str | None
    stack: list[str]
    task: str | None = None
    mode: str = "blocking"
    id: int = 0


@dataclass
class Request:
    """One effect request. `payload` is what the executor needs; the app core builds it. `subject`
    is what the request acts on, as the app core named it when the request was made (GitDesk: the
    repository). The runtime only passes it on."""
    id: int
    op: str
    payload: dict
    call: OpCall
    mode: str = "blocking"
    cancellable: bool = False
    subject: Any = None

    @property
    def background(self) -> bool:
        """The outcome never navigates: a concurrent operation, or a task."""
        return self.mode == "concurrent"


class App:
    """The project-specific, side-effect-free part of the core. Subclass and override what you need.

    The runtime calls these hooks; none of them may do IO. An exception in prepare, apply or
    apply_error is handled as the error "Internal" of that operation. An exception in any other
    hook fails the machine.
    """

    def state(self) -> dict:
        """The live state the machine's conditions read (must match the machine's `state` schema)."""
        return {}

    def prepare(self, call: OpCall) -> dict | None:
        """Build the effect request for an operation. Return None when the app core can do the
        operation itself (no IO needed); then apply() runs right away. Raise OpError to fail early,
        e.g. Form.Invalid when re-validating a form."""
        return {}

    def subject(self, call: OpCall) -> Any:
        """What the request of this call acts on, e.g. which repository. It travels with the request,
        so an executor never has to guess it from what is current when the request arrives."""
        return None

    def apply(self, call: OpCall, result: Any) -> None:
        """Reducer for a successful operation (result is None for operations without a request)."""

    def apply_error(self, call: OpCall, error: OpError) -> None:
        """Reducer for a failed operation, e.g. to take over the repository status a merge conflict left.
        Every call that prepare() built a request for ends in exactly one apply() or apply_error().
        A concurrent request that a newer one replaced ends with the error Superseded."""

    def on_progress(self, call: OpCall, data: Any) -> None:
        """A running request reported progress (e.g. clone: phase and percent)."""

    def view_model(self, frame: Frame) -> dict:
        """What the shell renders for this view."""
        return {}

    def slice(self, frame: Frame, name: str, offset: int, limit: int) -> list:
        """The items of a window into a large list of a view model (e.g. commits 500–549), for
        virtualized lists. Each matches the schema the view's `lists` declares for the list.
        Raise NoSuchList if the view has no list of that name."""
        raise NoSuchList(f"{frame.view} has no list {name!r}")

    def edit(self, form: str, fields: dict) -> None:
        """The shell reports edited fields of a form. Validate and publish the form in state()."""

    def on_open(self, frame: Frame) -> None:
        """A view opened (e.g. set up its form)."""

    def on_close(self, frame: Frame) -> None:
        """A view closed (e.g. discard its form)."""

    def on_external(self, kind: str, data: Any) -> None:
        """Something changed outside the app (file watcher, remote) and the host reports it."""


@dataclass
class Shown:
    """The top view changed, was re-shown, or its data changed. The shell renders `view_model` for
    `view` (over `stack`) and enables exactly the actions in `actions`. `busy` names the blocking
    operation the machine waits for, if any (then `actions` holds at most `quit` actions);
    `running` lists all requests in flight. `revision` changes whenever the view stack changes;
    the shell passes it back with send(), edit() and slice()."""
    view: str
    kind: str
    params: dict
    stack: list[str]
    error: dict | None
    view_model: dict
    actions: list[str]
    busy: str | None = None
    running: list[dict] = field(default_factory=list)
    revision: int = 0


@dataclass
class Requested:
    """Run `request` and report back with resolve(). The machine waits for a blocking request.
    Requests it does not wait for are handed out by Runtime.take_started()."""
    request: Request


@dataclass
class Rejected:
    """`send()`, `edit()` or `start_task()` refused; nothing ran. `shown` is the last view shown."""
    action: str
    reason: str
    shown: Shown | None


@dataclass
class Finished:
    pass


@dataclass
class Failed:
    """The machine itself is stuck, e.g. an error nobody routes, or a loop. A bug, not a user error."""
    error: str
    cause: str


Event = Union[Shown, Requested, Rejected, Finished, Failed]


@dataclass
class _Pending:
    request: Request
    then_override: Any
    action: str | None
    payload: dict
    params: dict


@dataclass
class _OpFailed:
    """An operation failed before or while making its request. `call` goes to apply_error; it is
    None if prepare never built a request."""
    error: OpError
    call: OpCall | None


class _Broken(Exception):
    """The app core broke its contract where no operation can take the blame: a hook raised, or the
    live state does not match the machine's schema. The machine fails."""


def _guarded(method):
    """A message to a failed machine returns its Failed event; a broken app core fails the machine."""
    @functools.wraps(method)
    def run(self, *args, **kwargs):
        if isinstance(self.current, Failed):
            return self.current
        self._steps = 0
        try:
            return method(self, *args, **kwargs)
        except _Broken as e:
            return self._fail("Internal", str(e))
    return run


class Runtime:
    """Runs a machine against an App. Pure: drive it with start/send/resolve/progress/cancel/notify."""

    def __init__(self, machine: Machine, app: App, check_app: bool = True):
        """`check_app` checks what the app core builds against the machine's schemas: the live
        state each time it is read, every view model, the items slice() returns and the subject
        of every request."""
        self.machine = machine
        self.app = app
        self.check_app = check_app
        self.stack: list[Frame] = []
        self.error: dict | None = None
        self.trace: list[Any] = []
        self.current: Event | None = None
        self.pending: _Pending | None = None
        self.background: dict[int, Request] = {}
        self.cancelling: set[int] = set()
        self.revision = 0  # counts the changes of the view stack
        self._started: list[Request] = []
        self._last_shown: Shown | None = None
        self._next_id = 1
        self._steps = 0  # through routes and operations, counted over one message

    # public API ─────────────────────────────────────────────

    @_guarded
    def start(self) -> Event:
        if self.current is not None:
            raise RuntimeError("runtime already started")
        return self._resolve(self.machine.doc["start"], None, {}, {}, None)

    @property
    def top(self) -> Frame:
        return self.stack[-1]

    @property
    def waiting(self) -> Request | None:
        """The blocking request the machine waits for, if any."""
        return self.pending.request if self.pending and self.pending.request.mode == "blocking" else None

    def take_started(self) -> list[Request]:
        """The detached and concurrent requests started since the last call that are still in flight
        (a newer request may have replaced one already). Whoever drives the runtime runs them and
        reports back with resolve(), like a `Requested` one."""
        started, self._started = self._started, []
        pending = self.pending.request.id if self.pending else None
        return [r for r in started if r.id in self.background or r.id == pending]

    def _gate(self, finished_ok: bool) -> Event | None:
        """Outside a running session a message does nothing. Before `start` that is a bug in the
        caller (NotRunning). After `quit`, a message that only shows the top view again returns
        Finished, and one that would start something raises NotRunning."""
        if self.current is None or (isinstance(self.current, Finished) and not finished_ok):
            raise NotRunning("the session is not running")
        return self.current if isinstance(self.current, Finished) else None

    def available_actions(self) -> list[str]:
        try:
            return self._available_actions()
        except _Broken as e:
            self._fail("Internal", str(e))
            return []

    def is_available(self, action: str) -> bool:
        return action in self.available_actions()

    def _available_actions(self) -> list[str]:
        if not self.stack or isinstance(self.current, (Finished, Failed)):
            return []
        live = self._live()
        return [a for a in self.machine.actions_of(self.top.view) if self._unavailable_reason(a, live) is None]

    def violated_invariants(self) -> list[str]:
        """The names of the machine's `invariants` that do not hold in the current live state."""
        if not self.stack or not self.machine.invariants:
            return []
        ctx = {**self._live(), "view": self.top.view}
        return [name for name, inv in self.machine.invariants.items() if not evaluate(inv["holds"], ctx)]

    def _hook(self, name: str, *args: Any) -> Any:
        """Call an app-core hook that has no operation to route an error to."""
        try:
            return getattr(self.app, name)(*args)
        except Exception as e:  # noqa: BLE001
            raise _Broken(f"{name}: {type(e).__name__}: {e}") from e

    def _busy_reason(self, action: str) -> str | None:
        """Why an action cannot run beside the request that holds the slot."""
        if self.pending is None:
            return None
        spec = self.machine.actions_of(self.top.view).get(action) if self.stack else None
        if self.waiting:
            blocked = spec is None or spec["do"] != "quit"
        else:
            blocked = spec is not None and self.machine.is_exclusive(self.top.view, action)
        return f"busy: waiting for {self.pending.request.op}" if blocked else None

    def _stale(self, revision: int | None) -> str | None:
        """Why a message from the shell is out of date: it was sent for a view stack that has
        changed since, so it may be meant for a view that is no longer on top."""
        if revision is None or revision == self.revision:
            return None
        return f"stale: sent for revision {revision}, now at {self.revision}"

    @_guarded
    def send(self, action: str, payload: dict | None = None, revision: int | None = None) -> Event:
        """Deliver a user action. `revision` is that of the Shown event the user acted on; an
        action sent for an older view stack is rejected as stale."""
        self._gate(finished_ok=False)
        stale = self._stale(revision)
        if stale:
            return self._reject(action, stale)
        busy = self._busy_reason(action)
        if busy:
            return self._reject(action, busy)
        if not self.stack:
            raise NotRunning("no view is waiting for input")
        payload = {} if payload is None else payload
        reason = self._unavailable_reason(action)
        spec = self.machine.actions_of(self.top.view).get(action)
        if reason is None:
            problems = schema_errors(self.machine.payload_schema(spec), payload, self.machine.doc, "payload")
            if problems:
                reason = "invalid payload: " + "; ".join(problems)
        if reason is not None:
            return self._reject(action, reason)
        self.error = None
        kept = {k: v for k, v in self.top.params.items() if k not in spec.get("drop", [])}
        # `$.payload` is the payload alone: a constant is a param.
        params = {**kept, **spec.get("params", {}), **payload}
        return self._resolve(spec["do"], action, payload, params, spec.get("then"))

    @_guarded
    def start_task(self, name: str) -> Event:
        """Start a background task (the host calls this, e.g. from a timer)."""
        self._gate(finished_ok=False)
        task = self.machine.tasks.get(name)
        if task is None:
            raise ValueError(f"unknown task {name!r}")
        if not self.stack:
            return self._reject(f"task:{name}", "no view is open yet")
        if any(r.call.task == name for r in self.background.values()):
            return self._reject(f"task:{name}", "already running")
        if "when" in task and not evaluate(task["when"], {**self._live(), "view": self.top.view}):
            return self._reject(f"task:{name}", "not available in the current state")
        op = task["op"]
        call = OpCall(op, None, {}, {}, self.top.view, [f.view for f in self.stack], task=name, mode="concurrent",
                      id=self._next_id)
        try:
            payload = self.app.prepare(call)
            if payload is not None:
                self._check_io(op, "request", payload)
        except OpError as e:
            return self._settle(call, None, self._checked_error(op, e))
        except Exception as e:  # noqa: BLE001 - an app-core bug is handled like an error
            return self._settle(call, None, OpError("Internal", f"{type(e).__name__}: {e}"))
        if payload is None:
            return self._settle(call, None, None)
        request = self._new_request(op, payload, call, "concurrent")
        self.background[request.id] = request
        return Requested(request)

    @_guarded
    def resolve(self, request_id: int, result: Any = None, error: OpError | None = None) -> Event:
        """Report the outcome of a request in flight: a result, or an OpError."""
        if isinstance(self.current, (Finished, Failed)):
            return self.current
        self.cancelling.discard(request_id)
        if request_id in self.background:
            request = self.background.pop(request_id)
            error = self._checked_error(request.op, error) if error else self._result_error(request.op, result)
            return self._settle(request.call, result, error)
        if self._in_flight(request_id) is None:
            return self._snapshot()  # late: a newer request replaced it
        p, self.pending = self.pending, None
        call = p.request.call
        error = self._checked_error(call.op, error) if error else self._result_error(call.op, result)
        if error is None:
            try:
                self.app.apply(call, result)
            except Exception as e:  # noqa: BLE001 - a reducer bug is routed like an error
                error = OpError("Internal", f"{type(e).__name__}: {e}")
        if error is not None:
            return self._on_error(call.op, error, call, p.action, p.payload, p.params)
        if p.request.mode == "detached":
            return self._snapshot()  # its `then` was followed when it started
        target = p.then_override if p.then_override is not None else self.machine.operations[call.op]["then"]
        return self._resolve(target, p.action, p.payload, p.params, None)

    @_guarded
    def progress(self, request_id: int, data: Any) -> Event:
        """A request in flight reports progress. Returns a fresh Shown."""
        done = self._gate(finished_ok=True)
        if done:
            return done
        request = self._in_flight(request_id)
        if request is not None:
            schema = self.machine.operations[request.op].get("progress")
            if schema is not None:
                problems = schema_errors(schema, data, self.machine.doc, "data")
                if problems:
                    return Rejected(f"progress:{request.op}", "invalid data: " + "; ".join(problems[:3]),
                                    self._last_shown)
            self._hook("on_progress", request.call, data)
        return self._snapshot()

    def cancel(self, request_id: int) -> Request | None:
        """Ask to cancel a request in flight. Returns the request; the host tells its executor, which
        then resolves it with OpError("Cancelled") (or with a result, if it was too late). Returns
        None if the request is no longer in flight."""
        request = self._in_flight(request_id)
        if request is None:
            return None
        if not request.cancellable:
            raise ValueError(f"{request.op} cannot be cancelled")
        self.cancelling.add(request_id)
        return request

    @_guarded
    def notify(self, kind: str, data: Any = None) -> Event:
        """Report a change from outside the app. Returns a fresh Shown. Rejected if the machine
        declares no such kind of notification, or the data doesn't match its schema."""
        done = self._gate(finished_ok=True)
        if done:
            return done
        if kind not in self.machine.notifications:
            return self._reject(f"notify:{kind}", "the machine declares no such notification")
        problems = schema_errors(self.machine.notifications[kind], data, self.machine.doc, "data")
        if problems:
            return self._reject(f"notify:{kind}", "invalid data: " + "; ".join(problems[:3]))
        self._hook("on_external", kind, data)
        return self.refresh()

    @_guarded
    def refresh(self) -> Event:
        """Re-show the top view after the app changed outside an action, e.g. a form field edit."""
        return self._gate(finished_ok=True) or self._snapshot()

    @_guarded
    def edit(self, form: str, fields: dict, revision: int | None = None) -> Event:
        """The shell reports edited form fields (not an action: nothing navigates). Rejected if it is
        stale, no open view has the form, e.g. its dialog closed while the edit was on its way, or
        the fields don't match the form's schema."""
        done = self._gate(finished_ok=True)
        if done:
            return done
        problem = self._stale(revision)
        if problem is None and form not in [self.machine.views[f.view].get("form") for f in self.stack]:
            problem = f"no open view has the form {form}"
        if problem is None:
            problems = schema_errors(self.machine.fields_schema(form), fields, self.machine.doc, "fields")
            if problems:
                problem = "invalid fields: " + "; ".join(problems[:3])
        if problem:
            return self._reject(f"edit:{form}", problem)
        self._hook("edit", form, fields)
        return self._snapshot()

    def slice(self, name: str, offset: int, limit: int, revision: int | None = None) -> list | None:
        """The items of a window into a large list of the top view's view model (a view-model call,
        not an action). None if the request is stale: the list it asks for may belong to another
        view. Raises NoSuchList if the top view declares no such list or the app core has none;
        any other exception in the hook fails the machine, and so does a hook that returns anything
        but a list."""
        if self._stale(revision) or not self.stack or isinstance(self.current, (Finished, Failed)):
            return None
        lists = self.machine.views[self.top.view].get("lists", {})
        if name not in lists:
            raise NoSuchList(f"{self.top.view} has no list {name!r}")
        try:
            items = self._hook("slice", self.top, name, offset, limit)
        except _Broken as e:
            if isinstance(e.__cause__, NoSuchList):
                raise e.__cause__ from None
            self._fail("Internal", str(e))
            return None
        if not isinstance(items, list):
            self._fail("Internal", f"slice: {name} is not a list")
            return None
        if self.check_app:
            problems = [p for item in items for p in schema_errors(lists[name], item, self.machine.doc, "item")]
            if problems:
                self._fail("Internal", f"slice: an item of {name} in {self.top.view} does not match its schema: "
                           + "; ".join(problems[:3]))
                return None
        return items

    # internals ──────────────────────────────────────────────

    def _settle(self, call: OpCall, result: Any, error: OpError | None) -> Event:
        """Hand the outcome of a task or a concurrent operation to the app core. It never navigates.
        A bug in the reducer becomes the error Internal; only a bug in apply_error fails the machine."""
        if error is None:
            try:
                self.app.apply(call, result)
            except Exception as e:  # noqa: BLE001
                error = OpError("Internal", f"{type(e).__name__}: {e}")
        if error is not None:
            try:
                self.app.apply_error(call, error)
            except Exception as e:  # noqa: BLE001
                return self._fail("Internal", f"apply_error for {call.op}: {type(e).__name__}: {e}")
        return self._snapshot()

    def _in_flight(self, request_id: int) -> Request | None:
        """The request, or None if it was in flight once and no longer is (a late message)."""
        if request_id in self.background:
            return self.background[request_id]
        if self.pending and self.pending.request.id == request_id:
            return self.pending.request
        if 0 < request_id < self._next_id:
            return None
        raise ValueError(f"request {request_id} was never made")

    def _new_request(self, op: str, payload: dict, call: OpCall, mode: str) -> Request:
        subject = self._hook("subject", call)
        if self.check_app:
            problems = schema_errors(self.machine.subject_schema(op), subject, self.machine.doc, "subject")
            if problems:
                raise _Broken(f"the subject of {op} does not match its schema: " + "; ".join(problems[:3]))
        request = Request(call.id, op, copy.deepcopy(payload), call, mode,
                          bool(self.machine.operations[op].get("cancellable")), subject)
        self._next_id = call.id + 1
        return request

    def _check_io(self, op: str, key: str, value: Any) -> None:
        schema = self.machine.operations[op].get(key)
        if schema is not None:
            problems = schema_errors(schema, value, self.machine.doc, key)
            if problems:
                raise OpError("Internal", f"{op} {key} does not match its schema: " + "; ".join(problems[:3]))

    def _checked_error(self, op: str, error: OpError) -> OpError:
        """The error, or Internal if its data doesn't match the schema `errorData` declares for its name."""
        schema = self.machine.error_data.get(error.name)
        if schema is None:
            return error
        problems = schema_errors(schema, error.data, self.machine.doc, "data")
        if not problems:
            return error
        return OpError("Internal", f"{op} {error.name}: its data does not match its schema: " + "; ".join(problems[:3]))

    def _result_error(self, op: str, result: Any) -> OpError | None:
        try:
            self._check_io(op, "result", result)
        except OpError as e:
            return e
        return None

    def _reject(self, action: str, reason: str) -> Rejected:
        rejected = Rejected(action, reason, self._last_shown)
        if not self.waiting:
            self.current = rejected
        return rejected

    def _snapshot(self) -> Event:
        if not self.stack or isinstance(self.current, (Finished, Failed)):
            return self.current
        return self._shown()

    def _live(self) -> dict:
        live = copy.deepcopy(self._hook("state"))
        if self.check_app:
            problems = schema_errors(self.machine.state_schema, live, self.machine.doc)
            if problems:
                raise _Broken("app state does not match the machine's state type: " + "; ".join(problems[:5]))
        return live

    def _unavailable_reason(self, action: str, live: dict | None = None) -> str | None:
        view = self.top.view
        spec = self.machine.actions_of(view).get(action)
        if spec is None:
            return f"{view} has no action {action!r}"
        busy = self._busy_reason(action)
        if busy:
            return busy
        live = self._live() if live is None else live
        if "when" in spec and not evaluate(spec["when"], {**live, "view": view, "params": self.top.params}):
            return "not available in the current state"
        if spec.get("validForm"):
            form = self.machine.views[view]["form"]
            if not evaluate({"Variable": f"$.forms.{form}.valid", "BooleanEquals": True}, live):
                return f"form {form} is not valid"
        return None

    def _push(self, frame: Frame) -> None:
        self.stack.append(frame)
        self.revision += 1
        self._hook("on_open", frame)

    def _pop(self) -> None:
        self.revision += 1
        self._hook("on_close", self.stack.pop())

    def _kind(self, view: str) -> str:
        return self.machine.views[view]["kind"]

    def _show(self, view: str, context: dict) -> str | None:
        """Open `view` with the params it declares, taken from `context`. Returns a problem, or None."""
        params, problems = self.machine.scope(view, context)
        if problems:
            return f"{view}: " + "; ".join(problems[:3])
        kind = self._kind(view)
        if kind == "main":
            while self.stack:
                self._pop()
        elif kind in TRANSIENT_RANK:
            while self.stack and TRANSIENT_RANK.get(self._kind(self.top.view), 0) >= TRANSIENT_RANK[kind]:
                self._pop()
        else:  # dialog
            while self.stack and self._kind(self.top.view) in TRANSIENT_RANK:
                self._pop()
            if self.stack and self.top.view == view:
                return None
        self._push(Frame(view, params))
        return None

    def _running(self) -> list[dict]:
        requests = ([self.pending.request] if self.pending else []) + list(self.background.values())
        return [{"id": r.id, "op": r.op, "mode": r.mode, "background": r.background, "task": r.call.task,
                 "cancellable": r.cancellable, "cancelling": r.id in self.cancelling} for r in requests]

    def _leave_views_that_lost_their_ground(self) -> None:
        """A view with `requires` is only shown while that holds; otherwise the machine goes where
        it says. Checked for the top view, and not while the machine waits for a blocking request."""
        for _ in range(MAX_STEPS):
            spec = self.machine.views[self.top.view].get("requires")
            if spec is None or self.waiting or evaluate(
                    spec["holds"], {**self._live(), "view": self.top.view, "params": self.top.params}):
                return
            leave, view = spec["otherwise"], self.top.view
            self.trace.append(leave)
            if leave in ("back", "home") and len(self.stack) == 1:
                raise _Broken(f"the `requires` of {view} does not hold and no view is below it")
            if leave == "back":
                self._pop()
            elif leave == "home":
                while len(self.stack) > 1:
                    self._pop()
            else:
                problem = self._show(leave, {})
                if problem:
                    raise _Broken(f"the `requires` of {view} leads to a view that can't open: {problem}")
        raise _Broken(f"more than {MAX_STEPS} views in a row whose `requires` does not hold")

    def _shown(self) -> Shown:
        self._leave_views_that_lost_their_ground()
        top = self.top
        view_model = self._hook("view_model", top)
        if self.check_app:
            problems = schema_errors(self.machine.view_model_schema(top.view), view_model, self.machine.doc, "viewModel")
            if problems:
                raise _Broken(f"the view model of {top.view} does not match its schema: " + "; ".join(problems[:3]))
        shown = Shown(top.view, self._kind(top.view), copy.deepcopy(top.params), [f.view for f in self.stack],
                      copy.deepcopy(self.error), view_model, self._available_actions(),
                      self.waiting.op if self.waiting else None, self._running(), self.revision)
        self.current = self._last_shown = shown
        return shown

    def _fail(self, error: str, cause: str) -> Failed:
        self.current = Failed(error, cause)
        return self.current

    def _on_error(self, op_name: str, err: OpError, call: OpCall | None, action, payload, params) -> Event:
        nxt = self._error_route(op_name, err, call)
        return nxt if isinstance(nxt, Failed) else self._resolve(nxt, action, payload, params, None)

    def _error_route(self, op_name: str, err: OpError, call: OpCall | None) -> Any:
        """Hand a failed operation to the app core and return the target its error route names,
        or Failed."""
        self.error = {"name": err.name, "cause": err.cause}
        if call is not None:
            try:
                self.app.apply_error(call, err)
            except Exception as e:  # noqa: BLE001
                return self._fail("Internal", f"apply_error for {op_name}: {type(e).__name__}: {e}")
        routes = self.machine.operations[op_name].get("errors", {})
        nxt = next((m[k] for m in (routes, self.machine.errors) for k in (err.name, "*") if k in m), None)
        if nxt is None:
            return self._fail(err.name, f"{op_name}: {err.cause} (no error route)")
        return nxt

    def _operation(self, op: str, action: str | None, payload: dict, params: dict, then_override: Any) -> Any:
        """Start an operation. Returns the event to stop at (blocking: Requested), None to continue
        with its `then`, or _OpFailed."""
        def failed(error: OpError, call: OpCall | None) -> _OpFailed:
            return _OpFailed(error, call)

        scoped, problems = self.machine.scope(op, params)
        if problems:  # a machine bug the checker could not see (a param of the wrong type)
            return failed(OpError("Internal", f"{op} params: " + "; ".join(problems[:3])), None)
        mode = self.machine.mode_of(op)
        call = OpCall(op, action, copy.deepcopy(payload), scoped,
                      self.top.view if self.stack else None, [f.view for f in self.stack], mode=mode, id=self._next_id)
        try:
            request_payload = self.app.prepare(call)
            if request_payload is None:
                self.app.apply(call, None)
        except OpError as e:
            return failed(self._checked_error(op, e), None)
        except Exception as e:  # noqa: BLE001 - an app-core bug is routed like an error
            return failed(OpError("Internal", f"{type(e).__name__}: {e}"), None)
        if request_payload is None:
            return None
        try:
            self._check_io(op, "request", request_payload)
        except OpError as e:  # the app core built a bad request: it never leaves the core
            return failed(e, call)
        if mode != "concurrent" and self.pending is not None:  # a checked machine never gets here
            return failed(OpError("Busy", f"waiting for {self.pending.request.op}"), call)
        request = self._new_request(op, request_payload, call, mode)
        if mode == "concurrent":  # the latest request for an operation wins
            for old in [r for r in self.background.values() if r.op == op and r.call.task is None]:
                del self.background[old.id]
                self.cancelling.discard(old.id)
                try:
                    self.app.apply_error(old.call, OpError("Superseded", f"request {request.id} replaced it"))
                except Exception as e:  # noqa: BLE001
                    return self._fail("Internal", f"apply_error for {op}: {type(e).__name__}: {e}")
            self.background[request.id] = request
        else:
            self.pending = _Pending(request, then_override, action, payload, params)
        if mode == "blocking":
            self.current = Requested(request)
            return self.current
        self._started.append(request)
        return None

    def _resolve(self, target: Any, action: str | None, payload: dict, params: dict, then_override: Any) -> Event:
        """Follow `target` until a view shows, the machine waits for a request, or it quits. An error
        route that leads back to the failing operation loops here until MAX_STEPS, counted over the
        whole message."""
        while self._steps < MAX_STEPS:
            self._steps += 1
            if isinstance(target, dict):
                if self.stack and self._kind(self.top.view) != "main":
                    self._pop()
                target = target["replace"]
                continue
            self.trace.append(target)
            if target == "quit":
                self.current = Finished()
                return self.current
            if target in ("stay", "back", "home"):
                if not self.stack:
                    return self._fail("Machine.NoView", f"{target!r} with no view open")
                if target == "back" and len(self.stack) > 1:
                    self._pop()
                while target == "home" and len(self.stack) > 1:
                    self._pop()
                return self._shown()
            kind = self.machine.kind_of(target)
            if kind == "view":
                problem = self._show(target, params)
                return self._fail("Machine.Params", problem) if problem else self._shown()
            if kind == "route":
                route = self.machine.routes[target]
                ctx = {**self._live(), "view": self.top.view if self.stack else None,
                       "params": params, "payload": payload, "error": self.error}
                target = next((c["do"] for c in route["cases"] if evaluate(c["when"], ctx)), route["otherwise"])
                continue
            # operation: the app core turns it into one effect request, or does it itself
            outcome = self._operation(target, action, payload, params, then_override)
            if isinstance(outcome, _OpFailed):  # follow its error route
                nxt = self._error_route(target, outcome.error, outcome.call)
                if isinstance(nxt, Failed):
                    return nxt
                target = nxt
            elif outcome is not None:
                return outcome
            else:  # not waited for: continue with `then` at once
                target = then_override if then_override is not None else self.machine.operations[target]["then"]
            then_override = None
        return self._fail("Machine.Loop", f"more than {MAX_STEPS} steps without showing a view")


class Host:
    """Reference driver: runs each requested effect through an injected executor and resolves it.

    `executors` maps an executor name to a function Request -> result. It may raise OpError to fail,
    or return DEFER to resolve later with finish() (long-running work: progress, cancel). An
    executor object may also have `cancel(request)`, returning an OpError to resolve with now, or
    None if it will resolve later. Detached and concurrent requests are run the same way. `route` picks the executor for a request. In GitDesk, the Zig
    bridge does this job, with Zig executors for git/files/network and the shell for platform
    effects."""

    def __init__(self, runtime: Runtime, executors: dict[str, Callable[[Request], Any]],
                 route: Callable[[Request], str] | None = None):
        self.runtime = runtime
        self.executors = executors
        self.route = route or (lambda _r: next(iter(executors)))
        self.log: list[tuple[str, Request]] = []
        self.deferred: dict[int, Request] = {}

    def start(self) -> Event:
        return self._drive(self.runtime.start())

    def send(self, action: str, payload: dict | None = None, revision: int | None = None) -> Event:
        return self._drive(self.runtime.send(action, payload, revision))

    def edit(self, form: str, fields: dict, revision: int | None = None) -> Event:
        return self.runtime.edit(form, fields, revision)

    def start_task(self, name: str) -> Event:
        return self._drive(self.runtime.start_task(name))

    def notify(self, kind: str, data: Any = None) -> Event:
        return self._drive(self.runtime.notify(kind, data))

    def progress(self, request_id: int, data: Any) -> Event:
        return self.runtime.progress(request_id, data)

    def finish(self, request_id: int, result: Any = None, error: OpError | None = None) -> Event:
        """Resolve a deferred request."""
        self.deferred.pop(request_id, None)
        return self._drive(self.runtime.resolve(request_id, result=result, error=error))

    def cancel(self, request_id: int) -> Event:
        request = self.runtime.cancel(request_id)
        if request is None:
            return self.runtime.refresh()
        executor = self.executors[self.route(request)]
        outcome = executor.cancel(request) if hasattr(executor, "cancel") else None
        if isinstance(outcome, OpError):
            return self.finish(request_id, error=outcome)
        return self.runtime.refresh()

    def _run(self, req: Request) -> Event | None:
        """Run one request through its executor. Returns the runtime's event, or None if deferred."""
        name = self.route(req)
        self.log.append((name, req))
        try:
            result = self.executors[name](req)
        except OpError as e:
            return self.runtime.resolve(req.id, error=e)
        except Exception as e:  # noqa: BLE001 - an executor crash is reported as an error
            return self.runtime.resolve(req.id, error=OpError("Internal", f"{type(e).__name__}: {e}"))
        if result is DEFER:
            self.deferred[req.id] = req
            return None
        return self.runtime.resolve(req.id, result=result)

    def _drive(self, ev: Event) -> Event:
        while True:
            started = self.runtime.take_started()
            for req in started:  # requests the machine does not wait for
                out = self._run(req)
                if not isinstance(ev, Requested):
                    ev = out if out is not None else self.runtime.refresh()
            if isinstance(ev, Requested) and ev.request.id not in self.deferred:
                req = ev.request
                out = self._run(req)
                if out is not None:
                    ev = out
                elif req.background:
                    ev = self.runtime.refresh()
            elif not started:
                return ev


# ───────────────────────────── canonical formatting ─────────────────────────────

def dumps(doc: Any, width: int = 110) -> str:
    """JSON with small objects and arrays kept on one line, so the file stays easy to hand-edit."""
    def fmt(v: Any, indent: int) -> str:
        flat = json.dumps(v, ensure_ascii=False)
        if not isinstance(v, (dict, list)) or len(flat) + indent <= width:
            return flat
        pad, inner = " " * indent, " " * (indent + 2)
        if isinstance(v, dict):
            items = [f"{inner}{json.dumps(k, ensure_ascii=False)}: {fmt(x, indent + 2)}" for k, x in v.items()]
            return "{\n" + ",\n".join(items) + f"\n{pad}}}"
        return "[\n" + ",\n".join(f"{inner}{fmt(x, indent + 2)}" for x in v) + f"\n{pad}]"
    return fmt(doc, 0) + "\n"


def _main(argv: list[str]) -> int:
    if len(argv) != 3 or argv[1] not in ("check", "fmt"):
        print(__doc__)
        return 2
    path = Path(argv[2])
    try:
        machine = Machine.load(path)
    except (MachineError, json.JSONDecodeError) as e:
        print(f"{path}: {e}")
        return 1
    if argv[1] == "fmt":
        path.write_text(dumps(machine.doc), encoding="utf-8")
        print(f"formatted {path}")
        return 0
    n_actions = sum(len(v["actions"]) for v in machine.views.values()) + len(machine.global_actions)
    kinds: dict[str, int] = {}
    for v in machine.views.values():
        kinds[v["kind"]] = kinds.get(v["kind"], 0) + 1
    print(f"{path}: OK — {len(machine.views)} views {kinds}, {len(machine.routes)} routes, "
          f"{len(machine.operations)} operations, {n_actions} action entries "
          f"({len(machine.global_actions)} global)")
    return 0


if __name__ == "__main__":
    sys.exit(_main(sys.argv))
