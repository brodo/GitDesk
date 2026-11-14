"""Format semantics, independent of the GitDesk machine (uim/docs/ui-machine-format.md)."""

import copy
import json
import unittest

from uim import (SCHEMA_PATH, App, Failed, Finished, Host, Machine, MachineError, NoSuchList, NotRunning, OpError, Rejected,
                 Requested, Runtime, Shown, evaluate, schema_errors)

FORMAT_SCHEMA = json.loads(SCHEMA_PATH.read_text(encoding="utf-8"))


# The view model of every view of `doc`: ToyApp's names the view.
NAMED = {"properties": {"view": {"type": "string"}}}


def doc(views, operations=None, routes=None, start="Home", global_=None, errors=None, state_props=None):
    d = {
        "format": "ui-machine/1",
        "start": start,
        "state": {"type": "object", "properties": state_props or {
            "ok": {"type": "boolean"},
            "forms": {"type": "object", "properties": {"F": {"type": "object"}}},
        }},
        "notifications": {"x": {"type": "object"}, "watcher": {"type": "object"}},
        "forms": {"F": {"properties": {"name": {"type": "string"}}}} if not state_props else {},
        "views": {name: {"viewModel": NAMED, **v} if isinstance(v, dict) else v for name, v in views.items()},
        "operations": operations or {},
    }
    if routes:
        d["routes"] = routes
    if global_:
        d["global"] = global_
    if errors:
        d["errors"] = errors
    return d


def main(actions, **kw):
    return {"kind": "main", "actions": actions, **kw}


def dialog(actions, **kw):
    return {"kind": "dialog", "actions": actions, **kw}


class ToyApp(App):
    """A minimal app core: state is a plain dict; every operation becomes one request."""

    def __init__(self, world):
        self.w = world

    def state(self):
        return self.w.state

    def prepare(self, call):
        return None if call.op in self.w.pure else {"op": call.op}

    def apply(self, call, result):
        self.w.applied.append((call.op, result))

    def apply_error(self, call, error):
        self.w.applied.append((call.op, error.name))

    def view_model(self, frame):
        return {"view": frame.view}

    def on_open(self, frame):
        self.w.opened.append(frame.view)

    def on_close(self, frame):
        self.w.closed.append(frame.view)

    def on_external(self, kind, data):
        self.w.state.update(data)


class World:
    """Test executor + app state. `fail[op]` makes the executor raise for that op once."""

    def __init__(self, **state):
        self.state = {"ok": True, "forms": {}, **state}
        self.calls, self.fail, self.pure = [], {}, set()
        self.opened, self.closed, self.applied = [], [], []

    def execute(self, req):
        self.calls.append(req.call)
        if req.op in self.fail:
            raise self.fail.pop(req.op)
        return {"done": req.op}

    def session(self, d):
        return Driven(Host(Runtime(Machine(d, FORMAT_SCHEMA), ToyApp(self)), {"x": self.execute}))


class Driven:
    """A Host whose runtime queries (stack, is_available, ...) are reachable directly."""

    def __init__(self, host):
        self.host = host

    def __getattr__(self, name):
        return getattr(self.host, name) if name in ("start", "send", "notify") else getattr(self.host.runtime, name)


class Navigation(unittest.TestCase):
    D = doc(
        views={
            "Home": main({"open": {"do": "Dlg"}, "menu": {"do": "Menu"}, "fold": {"do": "Fold"}, "other": {"do": "Other"}}),
            "Other": main({"home": {"do": "Home"}}),
            "Dlg": dialog({"inner": {"do": "Dlg2"}, "close": {"do": "back"}, "run": {"do": "Op.Done"},
                           "fail": {"do": "Op.Fails"}}),
            "Dlg2": dialog({"close": {"do": "back"}, "home": {"do": "home"}}),
            "Fold": {"kind": "foldout", "actions": {"menu": {"do": "Menu"}, "dlg": {"do": "Dlg"}, "close": {"do": "back"}}},
            "Menu": {"kind": "menu", "actions": {"close": {"do": "back"}, "fold": {"do": "Fold"}}},
            "Err": dialog({"close": {"do": "back"}}),
            "Swap": dialog({"close": {"do": "back"}}),
        },
        operations={
            "Op.Done": {"then": "back"},
            "Op.Fails": {"then": "stay", "errors": {"E.Swap": {"replace": "Swap"}, "E.Stay": "stay"}},
        },
        errors={"*": "Err"},
    )

    def setUp(self):
        self.w = World()
        self.s = self.w.session(copy.deepcopy(self.D))
        self.s.start()

    def stack(self):
        return [f.view for f in self.s.stack]

    def test_dialogs_stack_and_back_pops_one(self):
        self.s.send("open")
        self.s.send("inner")
        self.assertEqual(self.stack(), ["Home", "Dlg", "Dlg2"])
        self.assertEqual(self.s.send("close").view, "Dlg")
        self.s.send("inner")
        self.assertEqual(self.s.send("home").view, "Home")
        self.assertEqual(self.stack(), ["Home"])

    def test_main_view_replaces_the_stack(self):
        self.s.send("open")
        self.s.send("close")
        self.s.send("other")
        self.assertEqual(self.stack(), ["Other"])
        self.assertIn("Home", self.w.closed)

    def test_transients_close_for_dialogs_and_higher_ranks_nest(self):
        self.s.send("fold")
        self.s.send("menu")
        self.assertEqual(self.stack(), ["Home", "Fold", "Menu"], "a menu opens over a foldout")
        self.s.send("fold")
        self.assertEqual(self.stack(), ["Home", "Fold"], "a foldout closes menus and foldouts")
        self.s.send("dlg")
        self.assertEqual(self.stack(), ["Home", "Dlg"], "a dialog closes transients")

    def test_back_never_pops_the_main_view(self):
        self.s.send("open")
        self.s.send("run")
        self.assertEqual(self.stack(), ["Home"])

    def test_error_routes_and_error_is_cleared_on_next_action(self):
        self.s.send("open")
        self.w.fail["Op.Fails"] = OpError("E.Other", "boom")
        ev = self.s.send("fail")
        self.assertEqual((ev.view, ev.stack), ("Err", ["Home", "Dlg", "Err"]))
        self.assertEqual(ev.error, {"name": "E.Other", "cause": "boom"})
        self.assertIsNone(self.s.send("close").error)

    def test_replace_and_stay(self):
        self.s.send("open")
        self.w.fail["Op.Fails"] = OpError("E.Swap")
        self.assertEqual(self.s.send("fail").stack, ["Home", "Swap"])
        self.s.send("close")
        self.s.send("open")
        self.w.fail["Op.Fails"] = OpError("E.Stay", "try again")
        ev = self.s.send("fail")
        self.assertEqual((ev.view, ev.error["name"]), ("Dlg", "E.Stay"))
        self.assertEqual(self.w.opened.count("Dlg"), 2, "stay does not reopen the dialog")

    def test_handler_exception_becomes_internal_error(self):
        self.s.send("open")
        self.w.fail["Op.Fails"] = ZeroDivisionError("x")
        ev = self.s.send("fail")
        self.assertEqual((ev.view, ev.error["name"]), ("Err", "Internal"))


class Actions(unittest.TestCase):
    D = doc(
        views={
            "Home": main({
                "guarded": {"do": "Op.A", "when": {"Variable": "$.ok", "BooleanEquals": True}},
                "notHere": {"do": "Op.A", "when": {"Not": {"Variable": "$.view", "StringEquals": "Home"}}},
                "typed": {"do": "R", "payload": {"required": ["n"], "properties": {"n": {"type": "integer"}}}},
                "withParams": {"do": "D", "params": {"mode": "squash"}, "payload": {"properties": {"x": {"type": "string"}}}},
                "override": {"do": "Op.A", "then": "D"},
            }, **{"global": True}),
            "D": dialog({"submit": {"do": "Op.A", "validForm": True}, "close": {"do": "back"},
                         "onX": {"do": "Home", "when": {"Variable": "$.params.x", "IsPresent": True}},
                         "again": {"do": {"replace": "D"}}, "fresh": {"do": {"replace": "D"}, "drop": ["x"]}},
                        form="F", params={"properties": {"mode": {"type": "string"}, "x": {"type": "string"}}}),
            "Big": main({}),
            "Small": main({}),
        },
        operations={"Op.A": {"then": "back", "params": {"properties": {"mode": {"type": "string"}}}}},
        routes={"R": {"cases": [{"when": {"Variable": "$.payload.n", "NumericGreaterThan": 10}, "do": "Big"}],
                      "otherwise": "Small"}},
        global_={"g": {"do": "Op.A"}, "guarded": {"do": "Op.A"}},
    )

    def setUp(self):
        self.w = World()
        self.s = self.w.session(copy.deepcopy(self.D))
        self.s.start()

    def test_when_follows_live_state_and_view(self):
        self.assertTrue(self.s.is_available("guarded"))
        self.w.state["ok"] = False
        ev = self.s.send("guarded")
        self.assertIsInstance(ev, Rejected)
        self.assertEqual(ev.shown.view, "Home")
        self.assertEqual(self.w.calls, [])
        self.assertFalse(self.s.is_available("notHere"))

    def test_view_actions_override_global_ones(self):
        self.w.state["ok"] = False
        self.assertFalse(self.s.is_available("guarded"), "the view's guarded version wins")
        self.assertTrue(self.s.is_available("g"))
        self.assertEqual(set(self.s.available_actions()), {"typed", "withParams", "override", "g"})

    def test_unknown_action_is_rejected(self):
        self.assertIn("no action", self.s.send("nope").reason)

    def test_payload_is_validated_and_routes_can_read_it(self):
        self.assertIn("missing 'n'", self.s.send("typed").reason)
        self.assertIn("expected integer", self.s.send("typed", {"n": "7"}).reason)
        self.assertIn("unexpected property", self.s.send("typed", {"n": 7, "m": 1}).reason)
        self.assertEqual(self.s.send("typed", {"n": 70}).view, "Big")

    def test_params_reach_the_opened_view_and_operations(self):
        ev = self.s.send("withParams", {"x": "1"})
        self.assertEqual(ev.params, {"mode": "squash", "x": "1"})
        self.w.state["forms"]["F"] = {"valid": True}
        self.s.send("submit")
        self.assertEqual(self.w.calls[-1].params, {"mode": "squash"}, "the operation takes only what it declares")

    def test_a_view_holds_only_the_params_it_declares(self):
        self.s.send("withParams", {"x": "1"})
        self.assertTrue(self.s.is_available("onX"), "when may read the top view's params")
        self.assertEqual(self.s.send("onX").params, {}, "Home declares no params, so nothing carries over")
        self.s.send("withParams")
        self.assertEqual(self.s.top.params, {"mode": "squash"})
        self.assertFalse(self.s.is_available("onX"))

    def test_an_action_can_drop_params_of_its_view(self):
        self.s.send("withParams", {"x": "1"})
        self.assertEqual(self.s.send("again").params, {"mode": "squash", "x": "1"})
        self.assertEqual(self.s.send("fresh").params, {"mode": "squash"})

    def test_valid_form_gate(self):
        self.s.send("withParams")
        self.assertIn("form F is not valid", self.s.send("submit").reason, "a missing form counts as invalid")
        self.w.state["forms"]["F"] = {"valid": False}
        self.assertFalse(self.s.is_available("submit"))
        self.w.state["forms"]["F"] = {"valid": True}
        self.assertEqual(self.s.send("submit").view, "Home")

    def test_then_override(self):
        self.assertEqual(self.s.send("override").view, "D")


class Conditions(unittest.TestCase):
    def test_a_null_field_and_one_left_out_are_the_same(self):
        live = {"repo": {"operation": None}, "sync": {}}
        def holds(path, op, operand):
            return evaluate({"Variable": path, op: operand}, live)
        for path in ("$.repo.operation", "$.sync.status"):
            self.assertTrue(holds(path, "IsNull", True))
            self.assertFalse(holds(path, "IsPresent", True))
        # A missing parent: nothing is null, and the comparison is false.
        self.assertFalse(holds("$.account.name", "IsNull", True))
        self.assertFalse(holds("$.account.name", "IsNull", False))
        self.assertTrue(holds("$.account.name", "IsPresent", False))


class Requires(unittest.TestCase):
    OK = {"Variable": "$.ok", "BooleanEquals": True}
    D = doc(
        views={
            "Home": main({"extra": {"do": "Extra"}, "ask": {"do": "Ask"}}),
            "Extra": main({"ask": {"do": "Ask"}, "run": {"do": "Op.Slow"}},
                          requires={"holds": OK, "otherwise": "Home"}),
            "Ask": dialog({"close": {"do": "back"}, "more": {"do": "More"}}, requires={"holds": OK, "otherwise": "back"}),
            "More": dialog({"close": {"do": "back"}}, requires={"holds": OK, "otherwise": "home"}),
        },
        operations={"Op.Slow": {"then": "stay"}})

    def setUp(self):
        self.w = World()
        self.s = self.w.session(self.D)
        self.s.start()

    def test_a_view_is_left_when_its_ground_is_gone(self):
        self.assertEqual(self.s.send("extra").view, "Extra")
        revision = self.s.revision
        shown = self.s.notify("x", {"ok": False})
        self.assertEqual((shown.stack, self.w.closed), (["Home"], ["Home", "Extra"]))
        self.assertGreater(shown.revision, revision, "what the shell sent for Extra is now stale")

    def test_a_view_that_may_not_open_is_passed_over(self):
        self.w.state["ok"] = False
        self.assertEqual(self.s.send("extra").stack, ["Home"])
        self.assertEqual(self.s.send("ask").stack, ["Home"], "the dialog went back at once")

    def test_back_and_home(self):
        self.s.send("ask")
        self.assertEqual(self.s.send("more").stack, ["Home", "Ask", "More"])
        self.assertEqual(self.s.notify("x", {"ok": False}).stack, ["Home"], "home closes every dialog")
        self.w.state["ok"] = True
        self.s.send("ask")
        self.assertEqual(self.s.notify("x", {"ok": False}).stack, ["Home"])

    def test_only_the_top_view_is_checked(self):
        self.s.send("extra")
        self.s.send("ask")
        self.w.state["ok"] = False
        self.assertEqual(self.s.refresh().stack, ["Home"], "Ask goes back, then Extra is on top and leaves too")

    def test_nothing_moves_while_a_blocking_request_is_awaited(self):
        self.s.send("extra")
        req = self.s.host.runtime.send("run").request
        self.assertEqual(self.s.notify("x", {"ok": False}).stack, ["Extra"])
        self.assertEqual(self.s.resolve(req.id, {}).stack, ["Home"])

    def test_a_sole_view_that_loses_its_ground_fails_the_machine(self):
        for otherwise in ("back", "home"):
            s = World().session(doc({"Ask": dialog({"close": {"do": "back"}},
                                                   requires={"holds": self.OK, "otherwise": otherwise})}, start="Ask"))
            s.start()
            ev = s.notify("x", {"ok": False})
            self.assertEqual((type(ev), ev.error, ev.cause),
                             (Failed, "Internal", "the `requires` of Ask does not hold and no view is below it"))

    def test_checks(self):
        def bad(requires, fragment, kind=main):
            with self.assertRaises(MachineError) as cm:
                Machine(doc({"Home": main({"go": {"do": "V"}}), "V": kind({"close": {"do": "Home"}}, requires=requires),
                             "P": dialog({"close": {"do": "back"}}, params={"required": ["id"], "properties": {
                                 "id": {"type": "string"}}})}, global_=None), FORMAT_SCHEMA)
            self.assertIn(fragment, str(cm.exception))
        bad({"holds": self.OK, "otherwise": "back"}, "$.views.V.requires: a main view's \"otherwise\" must name a view")
        bad({"holds": self.OK, "otherwise": "V"}, '"otherwise" can\'t be the view itself')
        bad({"holds": self.OK, "otherwise": "quit"}, '"otherwise" must be back, home or a view, not "quit"')
        bad({"holds": {"Variable": "$.nope", "BooleanEquals": True}, "otherwise": "Home"},
            "$.views.V.requires.holds: $.nope is not in the state's type")
        bad({"holds": {"Variable": "$.params.id", "IsPresent": True}, "otherwise": "Home"},
            "$.views.V.requires.holds: $.params.id is not a declared param of the view")


class Checks(unittest.TestCase):
    def bad(self, d, fragment):
        with self.assertRaises(MachineError) as cm:
            Machine(d, FORMAT_SCHEMA)
        self.assertIn(fragment, str(cm.exception))

    def test_schema_violations(self):
        self.bad(doc({"Home": {"kind": "window", "actions": {}}}), "must be one of")
        self.bad(doc({"home": main({})}), "bad name")
        self.bad(doc({"Home": main({"Bad.Name": {"do": "back"}})}), "bad name")
        self.bad(doc({"Home": main({"a": {"do": "back", "extra": 1}})}), "unexpected property")
        self.bad(doc({"Home": main({"a": {"do": "back", "when": {"Variable": "$.ok"}}})}), "matches no alternative")

    def test_semantic_problems(self):
        self.bad(doc({"Home": main({"a": {"do": "Nowhere"}})}), '$.views.Home.actions.a.do: unknown target "Nowhere"')
        self.bad(doc({"Home": main({}), "Lost": main({})}), '$.views.Lost: can\'t be reached from "start" or a task')
        self.bad(doc({"Home": main({"a": {"do": "back", "when": {"Variable": "$.nope", "IsPresent": True}}})}),
                 "$.views.Home.actions.a.when: $.nope is not in the state's type")
        self.bad(doc({"Home": main({"a": {"do": "back", "when": {"Variable": "$.payload.x", "IsPresent": True}}})}),
                 "$.payload.x is not available here")
        self.bad(doc({"Home": main({})}, operations={"Op.A": {"then": "stay"}}, global_={"all": {"do": "Op.A"}}),
                 "$.operations.Op.A: can't be reached")  # a global action leads nowhere from a view that isn't global

    def test_a_variable_must_be_in_the_state_schema(self):
        user = {"type": "object", "additionalProperties": False, "properties": {"name": {"type": "string"}}}
        def machine(variable):
            d = doc({"Home": main({"a": {"do": "back", "when": {"Variable": variable, "IsPresent": True}}})},
                    state_props={"ok": {"type": "boolean"}, "repo": {"type": "object"}, "any": True,
                                 "user": {"anyOf": [{"$ref": "#/$defs/User"}, {"type": "null"}]},
                                 "tags": {"type": "object", "additionalProperties": {"type": "string"}}})
            d["$defs"] = {"User": user}
            return d
        for variable in ("$.nope", "$.ok.deeper", "$.user.age", "$.tags.a.b"):
            self.bad(machine(variable), f"$.views.Home.actions.a.when: {variable} is not in the state's type")
        # Through a `?T` of a $ref; a dictionary has every key, and so has an object that doesn't
        # list its properties; `any` has every path.
        for variable in ("$.ok", "$.user.name", "$.repo.any.thing", "$.any", "$.any.deeper", "$.view", "$.tags.a"):
            Machine(machine(variable), FORMAT_SCHEMA)
        self.bad(doc({"Home": main({"a": {"do": "D"}}), "D": dialog({})}), "$.views.D: a dialog needs at least one action, so it can be left")
        self.bad(doc({"Home": main({"a": {"do": "back", "validForm": True}})}), '"validForm" is used on a view without a form')
        self.bad(doc({"Home": main({"a": {"do": "back", "then": "stay"}})}), '"then" is only allowed when "do" is an operation')
        self.bad(doc({"Home": main({"a": {"do": "Home"}}, form="Nope")}), 'form "Nope" is not a field of the state\'s "forms"')
        self.bad(doc({"Home": main({})}, operations={"Home": {"then": "back"}}), '$.operations: "Home" is already defined as a view')
        d = doc({"Home": main({"a": {"do": "Op.A"}})}, operations={"Op.A": {"then": "stay"}})
        d["tasks"] = {"Op.A": {"op": "Op.A"}}
        self.bad(d, '$.tasks: "Op.A" is already defined as an operation')
        self.bad(doc({"Home": main({}, form="F", **{"global": True})}, global_={"all": {"do": "stay", "validForm": True}}),
                 '$.global.all: "validForm" is used on a view without a form')

    def test_required_params_must_be_supplied_on_every_way_in(self):
        needs_id = {"required": ["id"], "properties": {"id": {"type": "string"}}}
        item = dialog({"close": {"do": "back"}}, params=needs_id)
        self.bad(doc({"Home": main({"open": {"do": "Item"}}), "Item": item}),
                 "$.views.Home.actions.open: reaches Item without its required params: id")
        self.bad(doc({"Home": main({"open": {"do": "Op.X"}}), "Item": item}, operations={"Op.X": {"then": "Item"}}),
                 "$.views.Home.actions.open: reaches Item without its required params: id")
        self.bad(doc({"Home": main({"go": {"do": "Op.X"}})}, operations={"Op.X": {"then": "back", "params": needs_id}}),
                 "$.views.Home.actions.go: reaches Op.X without its required params: id")
        self.bad(doc({"Home": main({"a": {"do": "back", "when": {"Variable": "$.params.id", "IsPresent": True}}})}),
                 "$.params.id is not a declared param of the view")
        self.bad(doc({"Home": main({"open": {"do": "Item", "payload": needs_id}}),
                      "Item": dialog({"more": {"do": {"replace": "Item"}, "drop": ["id"]}, "close": {"do": "back"}},
                                     params=needs_id)}),
                 "$.views.Item.actions.more: reaches Item without its required params: id")
        self.bad(doc({"Home": main({"a": {"do": "back", "drop": ["id"]}})}),
                 '$.views.Home.actions.a: drops "id", which is not a declared param of the view')
        self.bad(doc({"Home": main({}, **{"global": True}), "Item": item}, global_={"open": {"do": "Item"}}),
                 "$.global.open (sent in Home): reaches Item without its required params: id")
        for supplied in ({"payload": needs_id}, {"params": {"id": "7"}}):  # by the payload, or as a constant
            Machine(doc({"Home": main({"open": {"do": "Item", **supplied}}), "Item": item}), FORMAT_SCHEMA)
        Machine(doc({"Home": main({"open": {"do": "Item", "payload": needs_id}}),  # or by the view it is sent in
                     "Item": dialog({"more": {"do": "Op.X"}, "close": {"do": "back"}}, params=needs_id)},
                    operations={"Op.X": {"then": "back", "params": needs_id}}), FORMAT_SCHEMA)

    def test_params_must_fit_the_type_the_receiver_declares(self):
        number = {"properties": {"id": {"type": "integer"}}}
        text = {"properties": {"id": {"type": "string"}}}
        item = dialog({"close": {"do": "back"}}, params=number)
        self.bad(doc({"Home": main({"open": {"do": "Item", "payload": text}}), "Item": item}),
                 '$.views.Home.actions.open: the payload field "id" doesn\'t fit the param "id" of Item '
                 "(expected integer, may be string)")
        self.bad(doc({"Home": main({"open": {"do": "Item", "params": {"id": "7"}}}), "Item": item}),
                 '$.views.Home.actions.open: the constant "7" doesn\'t fit the param "id" of Item (expected integer, got str)')
        self.bad(doc({"Home": main({"open": {"do": "Item", "payload": number}}),
                      "Item": dialog({"run": {"do": "Op.X"}, "close": {"do": "back"}}, params=number)},
                     operations={"Op.X": {"then": "back", "params": text}}),
                 '$.views.Item.actions.run: the param "id" of Item doesn\'t fit the param "id" of Op.X '
                 "(expected string, may be integer)")
        anything = {"properties": {"id": {"type": "number"}}}
        Machine(doc({"Home": main({"open": {"do": "Item", "payload": {"properties": {"id": {"enum": [1, 2]}}}},
                                   "more": {"do": "Wide", "payload": number}}),
                     "Item": item, "Wide": dialog({"close": {"do": "back"}}, params=anything)}), FORMAT_SCHEMA)
        # A constant or a payload field overrides a param of the view, which then doesn't reach the receiver.
        Machine(doc({"Home": main({"open": {"do": "Item", "payload": number}}),
                     "Item": dialog({"a": {"do": "Op.X", "params": {"id": "x"}},
                                     "b": {"do": "Op.X", "payload": {"required": ["id"], **text}},
                                     "close": {"do": "back"}}, params=number)},
                    operations={"Op.X": {"then": "back", "params": text}}), FORMAT_SCHEMA)

    def test_a_param_of_the_wrong_type_is_a_machine_bug(self):
        number = {"properties": {"id": {"type": "integer"}}}
        text = {"properties": {"id": {}}}  # says nothing about its type, so only the runtime can tell
        w = World()
        s = w.session(doc({"Home": main({"open": {"do": "Item", "payload": text}, "run": {"do": "Op.X", "payload": text}}),
                           "Item": dialog({"close": {"do": "back"}}, params=number),
                           "Err": dialog({"close": {"do": "back"}})},
                          operations={"Op.X": {"then": "back", "params": number}}, errors={"*": "Err"}))
        s.start()
        ev = s.send("run", {"id": "7"})
        self.assertEqual((ev.view, ev.error["name"]), ("Err", "Internal"))
        self.assertEqual(w.calls, [], "the operation never ran")
        s.send("close")
        self.assertEqual(s.send("open", {"id": "7"}).error, "Machine.Params")

    def test_runtime_failures(self):
        w = World()
        s = w.session(doc({"Home": main({"a": {"do": "Op.X"}, "loop": {"do": "R"}})},
                          operations={"Op.X": {"then": "back"}},
                          routes={"R": {"cases": [{"when": {"Variable": "$.ok", "BooleanEquals": True}, "do": "R"}],
                                        "otherwise": "Home"}}))
        s.start()
        w.fail["Op.X"] = OpError("Unrouted")
        self.assertIsInstance(s.send("a"), Failed)
        s2 = w.session(doc({"Home": main({"loop": {"do": "R"}})},
                           routes={"R": {"cases": [{"when": {"Variable": "$.ok", "BooleanEquals": True}, "do": "R"}],
                                         "otherwise": "Home"}}))
        s2.start()
        self.assertEqual(s2.send("loop").error, "Machine.Loop")

    def test_an_error_route_back_to_the_failing_operation_is_a_loop(self):
        w = World()
        s = w.session(doc({"Home": main({"a": {"do": "Op.A"}})}, operations={"Op.A": {"then": "back"}},
                          errors={"*": "Op.A"}))
        s.start()
        w.pure = {"Op.A"}
        s.host.runtime.app.prepare = lambda call: (_ for _ in ()).throw(OpError("Nope"))
        ev = s.send("a")
        self.assertEqual((type(ev), ev.error), (Failed, "Machine.Loop"))

    def test_messages_outside_a_running_session(self):
        d = doc({"Home": main({"q": {"do": "quit"}})}, operations={"Op.Bg": {"then": "stay"}})
        d["tasks"] = {"Tick": {"op": "Op.Bg"}}
        rt = Runtime(Machine(d, FORMAT_SCHEMA), ToyApp(World()))
        for message in (rt.refresh, lambda: rt.notify("watcher", {}), lambda: rt.send("q"),
                        lambda: rt.edit("F", {}), lambda: rt.start_task("Tick")):
            with self.assertRaises(NotRunning):
                message()
        self.assertIsNone(rt.slice("rows", 0, 1))
        rt.start()
        self.assertIsInstance(rt.send("q"), Finished)
        rt.app.on_external = lambda *_: self.fail("no hook runs after the session finished")
        for message in (rt.refresh, lambda: rt.notify("watcher", {}), lambda: rt.edit("F", {})):
            self.assertIsInstance(message(), Finished)
        for message in (lambda: rt.send("q"), lambda: rt.start_task("Tick")):
            with self.assertRaises(NotRunning):
                message()

    def test_live_state_is_checked_against_the_state_schema(self):
        w = World(ok="yes")  # wrong type: the state schema says boolean
        s = w.session(doc({"Home": main({"a": {"do": "back", "when": {"Variable": "$.ok", "BooleanEquals": True}}})}))
        ev = s.start()  # the first Shown computes available actions, which reads the state
        self.assertEqual((type(ev), ev.error), (Failed, "Internal"))
        self.assertIn("$.ok: expected boolean", ev.cause)

    def test_an_exception_in_a_hook_fails_the_machine(self):
        def boom(*_):
            raise KeyError("bug")
        d = doc({"Home": main({"open": {"do": "Dlg"}}, lists={"rows": {}}),
                 "Dlg": dialog({"close": {"do": "back"}}, form="F")},
                operations={"Op.Bg": {"then": "stay"}})
        d["tasks"] = {"Tick": {"op": "Op.Bg"}}
        for hook, message in [("on_external", lambda rt: rt.notify("watcher", {})),
                              ("on_progress", lambda rt: rt.progress(rt.start_task("Tick").request.id, {})),
                              ("edit", lambda rt: (rt.send("open"), rt.edit("F", {}))[1]),
                              ("on_open", lambda rt: rt.send("open")),
                              ("on_close", lambda rt: (rt.send("open"), rt.send("close"))[1]),
                              ("view_model", lambda rt: rt.refresh()),
                              ("state", lambda rt: rt.refresh()),
                              ("slice", lambda rt: (rt.slice("rows", 0, 1), rt.current)[1])]:
            rt = Runtime(Machine(copy.deepcopy(d), FORMAT_SCHEMA), ToyApp(World()))
            rt.start()
            setattr(rt.app, hook, boom)
            ev = message(rt)
            self.assertEqual((type(ev), ev.error), (Failed, "Internal"), hook)
            self.assertIn(f"{hook}: KeyError", ev.cause)
            self.assertIs(rt.notify("watcher", {}), ev, "a failed machine stays failed")
            self.assertEqual((rt.available_actions(), rt.slice("rows", 0, 1)), ([], None))

    def test_a_slice_for_a_list_the_view_does_not_have_is_refused_for_that_call_only(self):
        rt = Runtime(Machine(doc({"Home": main({"q": {"do": "quit"}}, lists={"rows": {}})}), FORMAT_SCHEMA),
                     ToyApp(World()))
        rt.start()
        with self.assertRaises(NoSuchList):
            rt.slice("cols", 0, 1)  # the view declares no such list
        with self.assertRaises(NoSuchList):
            rt.slice("rows", 0, 1)  # ToyApp has no lists
        self.assertIsInstance(rt.refresh(), Shown, "the machine runs on")

    def test_slice_returns_a_list_of_items_that_match_the_list_schema(self):
        d = doc({"Home": main({"q": {"do": "quit"}}, lists={"rows": {"type": "object", "required": ["n"]}})})
        for items, ok in (([{"n": 1}, {"n": 2}], True), ([{"n": 1}, {}], False), ({"rows": []}, False)):
            app = ToyApp(World())
            app.slice = lambda frame, name, offset, limit, items=items: items
            rt = Runtime(Machine(copy.deepcopy(d), FORMAT_SCHEMA), app)
            rt.start()
            self.assertEqual(rt.slice("rows", 0, 2), items if ok else None)
            if not ok:
                self.assertIsInstance(rt.refresh(), Failed)

    def test_a_view_model_that_does_not_match_its_schema_fails_the_machine(self):
        d = doc({"Home": main({"q": {"do": "quit"}}, viewModel={"properties": {"title": {"type": "string"}}})})
        ev = Runtime(Machine(d, FORMAT_SCHEMA), ToyApp(World())).start()
        self.assertEqual((type(ev), ev.error), (Failed, "Internal"))
        self.assertIn("the view model of Home does not match its schema", ev.cause)
        self.assertIsInstance(Runtime(Machine(d, FORMAT_SCHEMA), ToyApp(World()), check_app=False).start(), Shown)

    def test_a_subject_matches_the_operation_schema_and_is_null_without_one(self):
        d = doc({"Home": main({"named": {"do": "Op.Named"}, "bare": {"do": "Op.Bare"}})},
                operations={"Op.Named": {"then": "stay", "subject": {"type": "object", "required": ["repo"]}},
                            "Op.Bare": {"then": "stay"}})
        app = ToyApp(World())
        app.subject = lambda call: {"repo": "a"}
        rt = Runtime(Machine(d, FORMAT_SCHEMA), app)
        rt.start()
        req = rt.send("named")
        self.assertEqual(req.request.subject, {"repo": "a"})
        rt.resolve(req.request.id, {})
        ev = rt.send("bare")
        self.assertEqual((type(ev), ev.error), (Failed, "Internal"))
        self.assertIn("the subject of Op.Bare does not match its schema", ev.cause)

    def test_a_notification_of_an_unknown_kind_or_with_wrong_data_is_rejected(self):
        w = World()
        rt = Runtime(Machine(doc({"Home": main({"q": {"do": "quit"}})}), FORMAT_SCHEMA), ToyApp(w))
        rt.start()
        unknown = rt.notify("nobody", {})
        self.assertEqual((type(unknown), unknown.action, unknown.reason),
                         (Rejected, "notify:nobody", "the machine declares no such notification"))
        self.assertIn("invalid data", rt.notify("watcher", True).reason)
        self.assertIsInstance(rt.notify("watcher", {"x": 1}), Shown)
        self.assertEqual(w.state["x"], 1)

    def test_an_edit_whose_fields_do_not_match_the_form_is_rejected(self):
        rt = Runtime(Machine(doc({"Home": main({"q": {"do": "quit"}}, form="F")}), FORMAT_SCHEMA), ToyApp(World()))
        rt.start()
        self.assertIn("invalid fields", rt.edit("F", {"name": 1}).reason)
        self.assertIn("invalid fields", rt.edit("F", {"other": "x"}).reason)
        self.assertIsInstance(rt.edit("F", {"name": "x"}), Shown)

    def test_quit(self):
        s = World().session(doc({"Home": main({"q": {"do": "quit"}})}))
        s.start()
        self.assertIsInstance(s.send("q"), Finished)


class RequestsAndResolve(unittest.TestCase):
    """The runtime is pure: operations become requests; the caller resolves them."""

    D = doc(
        views={
            "Home": main({"run": {"do": "Op.A"}, "pure": {"do": "Op.P"}, "check": {"do": "Op.Check"},
                          "guarded": {"do": "Op.A", "when": {"Variable": "$.ok", "BooleanEquals": True}}}),
            "Err": dialog({"close": {"do": "back"}}),
            "Done": main({"home": {"do": "Home"}}),
        },
        operations={"Op.A": {"then": "Done"}, "Op.P": {"then": "Done"},
                    "Op.Check": {"then": "Done", "errors": {"Form.Invalid": "stay"}}},
        errors={"*": "Err"},
    )

    def setUp(self):
        self.w = World()
        self.w.pure = {"Op.P"}
        self.app = ToyApp(self.w)
        self.rt = Runtime(Machine(copy.deepcopy(self.D), FORMAT_SCHEMA), self.app)
        self.rt.start()

    def test_operation_becomes_one_request_and_resolve_continues(self):
        ev = self.rt.send("run")
        self.assertIsInstance(ev, Requested)
        self.assertEqual((ev.request.id, ev.request.op, ev.request.payload), (1, "Op.A", {"op": "Op.A"}))
        self.assertEqual(ev.request.call.action, "run")
        self.assertEqual(self.w.applied, [], "nothing applied before the result arrives")
        ev = self.rt.resolve(1, result={"x": 1})
        self.assertEqual((ev.view, self.w.applied), ("Done", [("Op.A", {"x": 1})]))

    def test_busy_while_a_request_is_pending(self):
        self.rt.send("run")
        self.assertEqual(self.rt.available_actions(), [])
        ev = self.rt.send("run")
        self.assertIsInstance(ev, Rejected)
        self.assertIn("busy: waiting for Op.A", ev.reason)
        self.assertEqual(ev.shown.view, "Home", "the last view shown")
        with self.assertRaises(ValueError):
            self.rt.resolve(99, result={})

    def test_error_outcome_reaches_apply_error_and_routes(self):
        self.rt.send("run")
        ev = self.rt.resolve(1, error=OpError("Git.Boom", "bad", data={"status": 1}))
        self.assertEqual((ev.view, ev.error), ("Err", {"name": "Git.Boom", "cause": "bad"}))
        self.assertEqual(self.w.applied, [("Op.A", "Git.Boom")])

    def test_pure_operation_runs_without_a_request(self):
        ev = self.rt.send("pure")
        self.assertIsInstance(ev, Shown)
        self.assertEqual((ev.view, self.w.applied), ("Done", [("Op.P", None)]))

    def test_prepare_can_fail_early_without_a_request(self):
        def prepare(call):
            raise OpError("Form.Invalid", "name taken")
        self.app.prepare = prepare
        ev = self.rt.send("check")
        self.assertEqual((ev.view, ev.error["name"]), ("Home", "Form.Invalid"))

    def test_shown_carries_view_model_and_available_actions(self):
        self.w.state["ok"] = False
        ev = self.rt.refresh()
        self.assertEqual(ev.view_model, {"view": "Home"})
        self.assertEqual(ev.actions, ["run", "pure", "check"])

    def test_notify_updates_the_app_and_reshows(self):
        ev = self.rt.notify("watcher", {"ok": False})
        self.assertNotIn("guarded", ev.actions)
        self.rt.send("run")
        ev = self.rt.notify("watcher", {"ok": True})
        self.assertEqual((ev.busy, ev.actions), ("Op.A", []), "re-rendered while busy, but nothing is clickable")


class TasksProgressCancelTyped(unittest.TestCase):
    """Background tasks, progress, cancelling and typed request/result checks, generic."""

    D = doc(
        views={"Home": main({"run": {"do": "Op.A"}, "slow": {"do": "Op.Slow"}}),
               "Err": dialog({"close": {"do": "back"}}), "Elsewhere": main({})},
        operations={
            "Op.A": {"then": "Elsewhere", "request": {"type": "object", "required": ["op"]},
                     "result": {"type": "object", "required": ["done"]}},
            "Op.Slow": {"then": "Elsewhere", "cancellable": True},
            "Op.Bg": {"then": "Elsewhere"},
        },
        errors={"Cancelled": "stay", "*": "Err"},
    )

    def setUp(self):
        d = copy.deepcopy(self.D)
        d["tasks"] = {"Tick": {"op": "Op.Bg", "when": {"Variable": "$.ok", "BooleanEquals": True}}}
        self.w = World()
        self.rt = Runtime(Machine(d, FORMAT_SCHEMA), ToyApp(self.w))
        self.rt.start()

    def test_a_task_never_navigates_and_runs_beside_a_blocking_request(self):
        fg = self.rt.send("slow").request
        bg = self.rt.start_task("Tick").request
        self.assertTrue(bg.background and not fg.background)
        ev = self.rt.resolve(bg.id, result={})
        self.assertEqual((ev.view, ev.busy, [r["op"] for r in ev.running]), ("Home", "Op.Slow", ["Op.Slow"]))
        self.assertEqual(self.rt.resolve(fg.id, result={}).view, "Elsewhere")

    def test_app_core_bugs_in_a_task_become_internal_errors(self):
        def boom(*_):
            raise KeyError("bug")
        app, apply, prepare = self.rt.app, self.rt.app.apply, self.rt.app.prepare
        app.apply = boom
        ev = self.rt.resolve(self.rt.start_task("Tick").request.id, result={})
        self.assertEqual((ev.view, ev.error, self.w.applied), ("Home", None, [("Op.Bg", "Internal")]), "a reducer bug")
        app.apply, app.prepare = apply, boom
        self.assertEqual((self.rt.start_task("Tick").view, self.w.applied[-1]), ("Home", ("Op.Bg", "Internal")),
                         "a bug while building the request")
        self.w.pure, app.prepare, app.apply = {"Op.Bg"}, prepare, boom
        self.assertEqual((self.rt.start_task("Tick").view, len(self.w.applied)), ("Home", 3), "a task without a request")
        self.w.pure, app.apply, app.apply_error = set(), apply, boom
        ev = self.rt.resolve(self.rt.start_task("Tick").request.id, error=OpError("Offline"))
        self.assertEqual((type(ev), ev.error), (Failed, "Internal"), "only a bug in apply_error fails the machine")

    def test_task_when_and_single_instance(self):
        self.rt.start_task("Tick")
        self.assertEqual(self.rt.start_task("Tick").reason, "already running")
        with self.assertRaises(ValueError):
            self.rt.start_task("Nope")

    def test_progress_and_cancel(self):
        req = self.rt.send("slow").request
        self.assertEqual(self.rt.progress(req.id, {"percent": 5}).running[0]["cancellable"], True)
        self.assertIs(self.rt.cancel(req.id), req)
        self.assertTrue(self.rt.refresh().running[0]["cancelling"])
        ev = self.rt.resolve(req.id, error=OpError("Cancelled"))
        self.assertEqual((ev.view, ev.error["name"]), ("Home", "Cancelled"))

    def test_late_messages_about_a_finished_request_are_ignored(self):
        req = self.rt.send("slow").request
        self.rt.resolve(req.id, result={})
        self.assertEqual(self.rt.progress(req.id, {}).view, "Elsewhere")
        self.assertIsNone(self.rt.cancel(req.id))
        self.assertEqual(self.rt.resolve(req.id, result={}).view, "Elsewhere")
        self.assertEqual(self.w.applied, [("Op.Slow", {})], "applied once")
        with self.assertRaises(ValueError):
            self.rt.progress(99, {})  # never made: a bug in the caller

    def test_typed_request_and_result(self):
        self.w.state["ok"] = True
        req = self.rt.send("run").request  # ToyApp builds {"op": ...}: matches
        ev = self.rt.resolve(req.id, result={"nope": 1})
        self.assertEqual((ev.view, ev.error["name"]), ("Err", "Internal"))
        self.assertIn("result does not match", ev.error["cause"])

    def test_checker_validates_tasks_and_schema_refs(self):
        d = copy.deepcopy(self.D)
        d["tasks"] = {"Tick": {"op": "Home"}}
        d["operations"]["Op.A"]["result"] = {"$ref": "#/$defs/Missing"}
        with self.assertRaises(MachineError) as cm:
            Machine(d, FORMAT_SCHEMA)
        self.assertIn('$.tasks.Tick: "op" must name an operation', str(cm.exception))
        self.assertIn('$.operations.Op.A.result: can\'t resolve $ref "#/$defs/Missing"', str(cm.exception))


class ErrorData(unittest.TestCase):
    """`errorData` declares the data each error name carries; the runtime checks it."""

    D = doc(
        views={"Home": main({"go": {"do": "Op.Go"}}), "Conflicts": dialog({"close": {"do": "back"}}),
               "Err": dialog({"close": {"do": "back"}})},
        operations={"Op.Go": {"then": "stay", "errors": {"E.Conflict": "Conflicts"}}, "Op.Bg": {"then": "stay"}},
        errors={"*": "Err"},
    )

    def setUp(self):
        d = copy.deepcopy(self.D)
        d["$defs"] = {"Conflict": {"type": "object", "required": ["files"],
                                   "properties": {"files": {"type": "array", "items": {"type": "string"}}}}}
        d["errorData"] = {"E.Conflict": {"$ref": "#/$defs/Conflict"}}
        d["tasks"] = {"Tick": {"op": "Op.Bg"}}
        self.w = World()
        self.app = ToyApp(self.w)
        self.rt = Runtime(Machine(d, FORMAT_SCHEMA), self.app)
        self.rt.start()

    def go_fails(self, error):
        return self.rt.resolve(self.rt.send("go").request.id, error=error)

    def test_data_that_matches_routes_by_name(self):
        ev = self.go_fails(OpError("E.Conflict", data={"files": ["a.txt"]}))
        self.assertEqual((ev.view, ev.error["name"]), ("Conflicts", "E.Conflict"))

    def test_data_that_does_not_match_is_internal(self):
        for data in ({"files": 3}, None):
            ev = self.go_fails(OpError("E.Conflict", data=data))
            self.assertEqual((ev.view, ev.error["name"]), ("Err", "Internal"))
            self.assertIn("Op.Go E.Conflict: its data does not match its schema", ev.error["cause"])
            self.rt.send("close")
        self.assertEqual(self.w.applied, [("Op.Go", "Internal")] * 2)

    def test_an_error_without_declared_data_may_carry_any(self):
        self.assertEqual(self.go_fails(OpError("E.Other", data=42)).error["name"], "E.Other")

    def test_errors_from_prepare_and_tasks_are_checked_too(self):
        def prepare(call):
            raise OpError("E.Conflict", data=1)
        prepare_ok, self.app.prepare = self.app.prepare, prepare
        self.assertEqual(self.rt.send("go").error["name"], "Internal")
        self.rt.send("close")
        self.app.prepare = prepare_ok
        self.rt.resolve(self.rt.start_task("Tick").request.id, error=OpError("E.Conflict", data=1))
        self.assertEqual(self.w.applied[-1], ("Op.Bg", "Internal"))

    def test_checker(self):
        d = copy.deepcopy(self.D)
        d["errorData"] = {"Cancelled": {}, "E.A": {"$ref": "#/$defs/Gone"}, "E.B": {"pattern": "x"}}
        with self.assertRaises(MachineError) as cm:
            Machine(d, FORMAT_SCHEMA)
        for problem in ("$.errorData: Cancelled is raised by the runtime or the host, without data",
                        '$.errorData.E.A: can\'t resolve $ref "#/$defs/Gone"',
                        '$.errorData.E.B: "pattern" is not supported in schemas'):
            self.assertIn(problem, str(cm.exception))
        d["errorData"] = {"git.conflict": {}}
        with self.assertRaises(MachineError) as cm:
            Machine(d, FORMAT_SCHEMA)
        self.assertIn("does not match the format schema", str(cm.exception))


class TheSchemasOfWhatCrossesTheAbi(unittest.TestCase):
    """View models, lists, subjects, notifications and form fields (ui-machine-format.md)."""

    def test_checker(self):
        d = doc({"Home": main({"q": {"do": "quit"}}, viewModel={"$ref": "#/$defs/Gone"},
                              lists={"rows": {"pattern": "x"}})},
                operations={"Op.A": {"then": "stay", "subject": {"$ref": "#/$defs/Gone"}}})
        d["tasks"] = {"T": {"op": "Op.A"}}
        d["notifications"] = {"status": {"maxLength": 1}}
        d["forms"] = {"G": {}}
        with self.assertRaises(MachineError) as cm:
            Machine(d, FORMAT_SCHEMA)
        for problem in ('$.views.Home.viewModel: can\'t resolve $ref "#/$defs/Gone"',
                        '$.views.Home.lists.rows: "pattern" is not supported in schemas',
                        '$.operations.Op.A.subject: can\'t resolve $ref "#/$defs/Gone"',
                        '$.notifications.status: "maxLength" is not supported in schemas',
                        '$.forms: form "G" is not a field of the state\'s "forms"'):
            self.assertIn(problem, str(cm.exception))
        for key, bad in (("notifications", {"Status": {}}), ("forms", [])):
            d = doc({"Home": main({"q": {"do": "quit"}})})
            d[key] = bad
            with self.assertRaises(MachineError) as cm:
                Machine(d, FORMAT_SCHEMA)
            self.assertIn("does not match the format schema", str(cm.exception))


class Revisions(unittest.TestCase):
    """Messages from the shell name the view stack they were sent for (ui-machine-format.md, section 10)."""

    D = doc(
        views={"Home": main({"open": {"do": "Ask"}}),
               "Ask": dialog({"submit": {"do": "Op.A"}, "cancel": {"do": "back"}}, form="F"),
               "Sure": dialog({"submit": {"do": "Op.B"}, "cancel": {"do": "back"}})},
        operations={"Op.A": {"then": "Sure"}, "Op.B": {"then": "home"}},
    )

    def setUp(self):
        self.w = World()
        self.edits = []
        app = ToyApp(self.w)
        app.edit = lambda form, fields: self.edits.append((form, fields))
        self.rt = Runtime(Machine(copy.deepcopy(self.D), FORMAT_SCHEMA), app)
        self.home = self.rt.start()

    def test_the_revision_changes_with_the_view_stack_only(self):
        ask = self.rt.send("open")
        self.assertNotEqual(ask.revision, self.home.revision)
        self.assertEqual([self.rt.notify("watcher", {"ok": False}).revision, self.rt.refresh().revision],
                         [ask.revision, ask.revision], "new data, same views")
        self.assertNotEqual(self.rt.send("cancel").revision, ask.revision)

    def test_a_second_click_does_not_confirm_the_next_dialog(self):
        ask = self.rt.send("open", revision=self.home.revision)
        first = self.rt.send("submit", revision=ask.revision).request
        sure = self.rt.resolve(first.id, result={})
        self.assertEqual(sure.view, "Sure")
        late = self.rt.send("submit", revision=ask.revision)  # the double click, meant for Ask
        self.assertIsInstance(late, Rejected)
        self.assertIn("stale", late.reason)
        self.assertEqual((self.rt.pending, self.rt.top.view), (None, "Sure"), "Op.B did not start")
        self.assertEqual(self.rt.send("submit", revision=sure.revision).request.op, "Op.B")

    def test_edits_reach_the_app_core_unless_stale_or_the_form_is_gone(self):
        ask = self.rt.send("open")
        self.assertEqual(self.rt.edit("F", {"name": "x"}, revision=ask.revision).view, "Ask")
        self.assertIn("stale", self.rt.edit("F", {"name": "y"}, revision=self.home.revision).reason)
        self.rt.send("cancel")
        self.assertIn("no open view has the form F", self.rt.edit("F", {"name": "z"}).reason)
        self.assertEqual(self.edits, [("F", {"name": "x"})])


class Modes(unittest.TestCase):
    """blocking, detached and concurrent operations (ui-machine-format.md, section 5.2)."""

    D = doc(
        views={
            "Home": main({"load": {"do": "Op.Load", "payload": {"properties": {"n": {"type": "integer"}}}},
                          "save": {"do": "Op.Save"}, "maybeSave": {"do": "R"}, "loadThenSave": {"do": "Op.Load", "then": "Op.Save"},
                          "open": {"do": "Dlg"}, "quit": {"do": "quit"}}),
            "Dlg": dialog({"push": {"do": "Op.Push"}, "close": {"do": "back"}}),
            "Other": main({"home": {"do": "Home"}}),
            "Err": dialog({"close": {"do": "back"}}),
        },
        operations={"Op.Load": {"mode": "concurrent", "then": "stay"},
                    "Op.Push": {"mode": "detached", "then": "back", "cancellable": True},
                    "Op.Save": {"then": "Other"}},
        routes={"R": {"cases": [{"when": {"Variable": "$.ok", "BooleanEquals": True}, "do": "Other"}], "otherwise": "Op.Save"}},
        errors={"*": "Err"},
    )

    def setUp(self):
        self.w = World()
        self.rt = Runtime(Machine(copy.deepcopy(self.D), FORMAT_SCHEMA), ToyApp(self.w))
        self.rt.start()

    def test_a_detached_operation_continues_at_once_and_keeps_other_operations_out(self):
        self.rt.send("open")
        ev = self.rt.send("push")
        self.assertEqual((ev.view, ev.busy, [(r["op"], r["mode"]) for r in ev.running]),
                         ("Home", None, [("Op.Push", "detached")]), "its `then` (back) ran at once")
        push, = self.rt.take_started()
        self.assertEqual(set(ev.actions), {"load", "open", "quit"}, "what could start a blocking operation is disabled")
        self.assertEqual(self.rt.send("save").reason, "busy: waiting for Op.Push")
        self.assertEqual(self.rt.send("maybeSave").reason, "busy: waiting for Op.Push", "even if its route would not")
        self.assertEqual(self.rt.send("open").view, "Dlg", "navigation goes on")
        ev = self.rt.resolve(push.id, result={})
        self.assertEqual((ev.view, ev.running, self.w.applied), ("Dlg", [], [("Op.Push", {})]), "success never navigates")
        self.assertIn("push", ev.actions)

    def test_a_detached_failure_follows_its_error_route_when_it_arrives(self):
        self.rt.send("open")
        self.rt.send("push")
        push, = self.rt.take_started()
        self.rt.send("open")
        ev = self.rt.resolve(push.id, error=OpError("Rejected"))
        self.assertEqual((ev.stack, ev.error["name"]), (["Home", "Dlg", "Err"], "Rejected"))

    def test_the_latest_concurrent_request_wins_and_its_outcome_never_navigates(self):
        self.rt.send("load", {"n": 1})
        ev = self.rt.send("load", {"n": 2})
        second, = self.rt.take_started()  # the replaced one no longer needs to run
        self.assertEqual(([r["id"] for r in ev.running], ev.busy), ([second.id], None))
        self.assertEqual(self.rt.resolve(second.id - 1, result={"n": 1}).view, "Home", "late: ignored")
        self.assertEqual(self.w.applied, [("Op.Load", "Superseded")], "the app core was told when it was replaced")
        self.rt.resolve(second.id, result={"n": 2})
        self.assertEqual(self.w.applied[1:], [("Op.Load", {"n": 2})])
        self.rt.send("load")
        ev = self.rt.resolve(self.rt.take_started()[0].id, error=OpError("Boom"))
        self.assertEqual((ev.view, ev.error, self.w.applied[-1]), ("Home", None, ("Op.Load", "Boom")))

    def test_a_concurrent_operation_runs_beside_a_blocking_one_but_not_the_other_way_round(self):
        self.rt.send("load")
        load, = self.rt.take_started()
        save = self.rt.send("save").request
        self.assertEqual(self.rt.send("load").reason, "busy: waiting for Op.Save", "blocking stops every action")
        self.assertEqual(self.rt.resolve(load.id, result={}).busy, "Op.Save")
        self.assertEqual(self.rt.resolve(save.id, result={}).view, "Other")

    def test_a_concurrent_operation_can_continue_with_a_blocking_one(self):
        ev = self.rt.send("loadThenSave")
        self.assertEqual((ev.request.op, [r.op for r in self.rt.take_started()]), ("Op.Save", ["Op.Load"]))

    def test_quit_gets_through_a_blocking_request(self):
        save = self.rt.send("save").request
        self.assertEqual(self.rt.available_actions(), ["quit"])
        self.assertIsInstance(self.rt.send("quit"), Finished)
        self.assertIsInstance(self.rt.resolve(save.id, result={}), Finished, "its outcome no longer matters")
        self.assertEqual(self.w.applied, [])

    def test_the_host_runs_requests_the_machine_does_not_wait_for(self):
        s = self.w.session(copy.deepcopy(self.D))
        s.start()
        s.send("open")
        self.w.fail["Op.Push"] = OpError("Rejected")
        ev = s.send("push")
        self.assertEqual((ev.stack, ev.error["name"], [c.op for c in self.w.calls]), (["Home", "Err"], "Rejected", ["Op.Push"]))

    def test_checks(self):
        def bad(change, fragment):
            d = copy.deepcopy(self.D)
            change(d)
            with self.assertRaises(MachineError) as cm:
                Machine(d, FORMAT_SCHEMA)
            self.assertIn(fragment, str(cm.exception))
        bad(lambda d: d["operations"]["Op.Push"].update(then="Op.Save"),
            "$.operations.Op.Push.then: a detached operation can't continue with a blocking or detached one")
        bad(lambda d: d["operations"]["Op.Push"].update(errors={"Rejected": {"replace": "Err"}}),
            "$.operations.Op.Push.errors.Rejected: the error route of a detached operation can't close a view")
        bad(lambda d: d["errors"].update({"Cancelled": "back"}), "$.errors.Cancelled: detached operations use this route, so it can't close a view")
        bad(lambda d: d["operations"]["Op.Push"].update(mode="sometimes"), "must be one of")


class SchemaSubset(unittest.TestCase):
    def test_keywords(self):
        root = {"$defs": {"N": {"type": "integer", "minimum": 1}}}
        self.assertEqual(schema_errors({"$ref": "#/$defs/N"}, 1, root), [])
        self.assertTrue(schema_errors({"$ref": "#/$defs/N"}, 0, root))
        self.assertTrue(schema_errors({"type": ["string", "null"]}, 3))
        self.assertEqual(schema_errors({"type": ["string", "null"]}, None), [])
        self.assertTrue(schema_errors({"type": "integer"}, True), "booleans are not integers")
        self.assertTrue(schema_errors({"enum": [None, "a"]}, "b"))
        self.assertTrue(schema_errors({"type": "array", "minItems": 1, "items": {"type": "string"}}, []))
        self.assertTrue(schema_errors({"propertyNames": {"pattern": "^[a-z]+$"}}, {"Bad": 1}))
        self.assertEqual(schema_errors({"type": "integer"}, 3.0), [], "a number without a fractional part")
        self.assertTrue(schema_errors({"type": "integer"}, 3.5))

    def test_a_machine_may_only_use_keywords_the_validator_checks(self):
        d = doc({"Home": main({"a": {"do": "back", "payload": {"properties": {"list": {"items": {"oneOf": []}}}}}})},
                state_props={"n": {"type": "string", "pattern": "^a"},
                             "pattern": {"type": "string"}})  # a property may be called "pattern"
        d["$defs"] = {"Name": {"type": "string", "maxLength": 3}}
        with self.assertRaises(MachineError) as cm:
            Machine(d, FORMAT_SCHEMA)
        problems = str(cm.exception).split("\n  ")[1:]
        self.assertEqual(problems, ['$.state.n: "pattern" is not supported in schemas',
                                    '$.$defs.Name: "maxLength" is not supported in schemas',
                                    '$.views.Home.actions.a.payload.list: "oneOf" is not supported in schemas'])

    def test_a_type_holds_lists_and_maps_of_what_has_a_c_layout(self):
        d = doc({"Home": main({"a": {"do": "back"}})})
        item = {"$ref": "#/$defs/Item"}
        d["$defs"] = {
            "Item": {"type": "object", "properties": {"tags": {"type": "array", "items": {"type": "string"}}}},
            "Fine": {"type": "object", "properties": {
                "items": {"type": "array", "items": item},
                "labels": {"anyOf": [{"type": "object", "additionalProperties": {"type": "integer"}},
                                     {"type": "null"}]}}},
            "Bad": {"type": "object", "properties": {
                "nested": {"type": "array", "items": {"type": "array", "items": {"type": "integer"}}},
                "nullable": {"type": "array", "items": {"type": ["string", "null"]}},
                "lists": {"type": "object", "additionalProperties": {"type": "array", "items": item}}}},
        }
        with self.assertRaises(MachineError) as cm:
            Machine(d, FORMAT_SCHEMA)
        rest = " must be a string, a number, a boolean or a named type"
        self.assertEqual(str(cm.exception).split("\n  ")[1:],
                         ["$.$defs.Bad.nested: an item of a list" + rest,
                          "$.$defs.Bad.nullable: an item of a list" + rest,
                          "$.$defs.Bad.lists: a value of a map" + rest])


if __name__ == "__main__":
    unittest.main()
