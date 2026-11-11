"""Interpreter semantics, independent of the GitDesk machine."""

import unittest

from aslrun import (ActionRejected, AslError, Execution, Failed, StateMachine, Succeeded, TaskError,
                    ViewRequested)


def machine(states: dict, start: str = "A", **top) -> StateMachine:
    return StateMachine({"StartAt": start, "States": states, **top})


def run(states: dict, data=None, **kw):
    ex = Execution(machine(states), input=data if data is not None else {}, **kw)
    return ex, ex.start()


class PassAndPaths(unittest.TestCase):
    def test_pass_result_and_result_path(self):
        _, ev = run({"A": {"Type": "Pass", "Result": {"x": 1}, "ResultPath": "$.out", "End": True}}, {"keep": True})
        self.assertEqual(ev, Succeeded({"keep": True, "out": {"x": 1}}))

    def test_result_path_absent_replaces_and_null_discards(self):
        _, ev = run({"A": {"Type": "Pass", "Result": 7, "End": True}}, {"a": 1})
        self.assertEqual(ev.output, 7)
        _, ev = run({"A": {"Type": "Pass", "Result": 7, "ResultPath": None, "End": True}}, {"a": 1})
        self.assertEqual(ev.output, {"a": 1})

    def test_input_and_output_path(self):
        _, ev = run({"A": {"Type": "Pass", "InputPath": "$.in", "ResultPath": "$.r", "OutputPath": "$.r", "End": True}},
                    {"in": {"v": [1, 2]}})
        self.assertEqual(ev.output, {"v": [1, 2]})

    def test_nested_result_path_creates_objects(self):
        _, ev = run({"A": {"Type": "Pass", "Result": "x", "ResultPath": "$.a.b.c", "End": True}}, {})
        self.assertEqual(ev.output, {"a": {"b": {"c": "x"}}})

    def test_array_index_in_input_path(self):
        _, ev = run({"A": {"Type": "Pass", "InputPath": "$.l[1]", "End": True}}, {"l": ["a", "b"]})
        self.assertEqual(ev.output, "b")

    def test_missing_input_path_fails_runtime(self):
        _, ev = run({"A": {"Type": "Pass", "InputPath": "$.nope", "End": True}}, {})
        self.assertIsInstance(ev, Failed)
        self.assertEqual(ev.error, "States.Runtime")


class Choices(unittest.TestCase):
    STATES = {
        "A": {"Type": "Choice", "Choices": [
            {"And": [{"Variable": "$.n", "NumericGreaterThan": 1}, {"Variable": "$.s", "StringMatches": "fe*-x"}],
             "Next": "Both"},
            {"Not": {"Variable": "$.b", "BooleanEquals": True}, "Next": "NotB"},
            {"Or": [{"Variable": "$.missing", "IsPresent": True}, {"Variable": "$.z", "IsNull": True}], "Next": "Or"},
        ], "Default": "Def"},
        "Both": {"Type": "Pass", "Result": "both", "End": True},
        "NotB": {"Type": "Pass", "Result": "notb", "End": True},
        "Or": {"Type": "Pass", "Result": "or", "End": True},
        "Def": {"Type": "Pass", "Result": "def", "End": True},
    }

    def go(self, data):
        return run(self.STATES, data)[1].output

    def test_and(self):
        self.assertEqual(self.go({"n": 2, "s": "feature-x", "b": True, "z": 0}), "both")

    def test_not(self):
        self.assertEqual(self.go({"n": 0, "s": "", "b": False, "z": 0}), "notb")

    def test_or_with_is_present(self):
        self.assertEqual(self.go({"n": 0, "s": "", "b": True, "z": None}), "or")

    def test_default(self):
        self.assertEqual(self.go({"n": 0, "s": "", "b": True, "z": 1}), "def")

    def test_type_mismatch_is_false_not_error(self):
        self.assertEqual(self.go({"n": "2", "s": "feature-x", "b": "yes", "z": 1}), "notb")

    def test_missing_variable_is_runtime_error(self):
        _, ev = run(self.STATES, {"s": ""})
        self.assertEqual((ev.error, ev.state), ("States.Runtime", "A"))

    def test_no_match_without_default(self):
        _, ev = run({"A": {"Type": "Choice", "Choices": [{"Variable": "$.x", "StringEquals": "y", "Next": "A"}]}},
                    {"x": "n"})
        self.assertEqual(ev.error, "States.NoChoiceMatched")


class Tasks(unittest.TestCase):
    def test_handler_result_and_await(self):
        states = {
            "A": {"Type": "Task", "Resource": "op:double", "ResultPath": "$.d", "Next": "V"},
            "V": {"Type": "Task", "Resource": "gitdesk:ui/Form", "ResultPath": "$.ui", "End": True},
        }
        ex, ev = run(states, {"n": 3}, handlers={"op:double": lambda d: d["n"] * 2})
        self.assertEqual(ev, ViewRequested("V", "gitdesk:ui/Form", "Form", {"n": 3, "d": 6}))
        self.assertEqual(ex.send({"action": "ok"}), Succeeded({"n": 3, "d": 6, "ui": {"action": "ok"}}))
        with self.assertRaises(RuntimeError):
            ex.send({})

    def test_catch_order_and_error_output(self):
        states = {
            "A": {"Type": "Task", "Resource": "op:x", "Next": "Ok", "Catch": [
                {"ErrorEquals": ["Git.Other"], "Next": "Other"},
                {"ErrorEquals": ["Git.MergeConflict"], "ResultPath": "$.error", "Next": "Conflict"},
                {"ErrorEquals": ["States.ALL"], "Next": "All"},
            ]},
            "Ok": {"Type": "Succeed"}, "Other": {"Type": "Succeed"},
            "Conflict": {"Type": "Succeed"}, "All": {"Type": "Succeed"},
        }

        def boom(_):
            raise TaskError("Git.MergeConflict", "2 files")

        ex, ev = run(states, {"k": 1}, handlers={"op:x": boom})
        self.assertEqual(ex.trace, ["A", "Conflict"])
        self.assertEqual(ev.output, {"k": 1, "error": {"Error": "Git.MergeConflict", "Cause": "2 files"}})

    def test_plain_exception_is_task_failed(self):
        states = {"A": {"Type": "Task", "Resource": "op:x", "End": True,
                        "Catch": [{"ErrorEquals": ["States.TaskFailed"], "ResultPath": "$.e", "Next": "C"}]},
                  "C": {"Type": "Succeed"}}
        _, ev = run(states, {}, handlers={"op:x": lambda d: 1 / 0})
        self.assertEqual(ev.output["e"]["Error"], "States.TaskFailed")
        self.assertIn("ZeroDivisionError", ev.output["e"]["Cause"])

    def test_uncaught_error_fails_execution(self):
        _, ev = run({"A": {"Type": "Task", "Resource": "op:none", "End": True}}, {})
        self.assertEqual(ev.error, "States.TaskFailed")

    def test_fail_state(self):
        _, ev = run({"A": {"Type": "Fail", "Error": "E", "Cause": "c"}})
        self.assertEqual(ev, Failed("E", "c", "A"))

    def test_loop_guard(self):
        _, ev = run({"A": {"Type": "Pass", "Next": "A"}}, max_transitions=50)
        self.assertEqual(ev.error, "States.Runtime")

    def test_live_state_is_merged_on_entry(self):
        world = {"repo": {"dirty": False}}
        states = {
            "A": {"Type": "Task", "Resource": "op:edit", "ResultPath": None, "Next": "B"},
            "B": {"Type": "Choice", "Choices": [{"Variable": "$.repo.dirty", "BooleanEquals": True, "Next": "Yes"}],
                  "Default": "No"},
            "Yes": {"Type": "Succeed"}, "No": {"Type": "Fail"},
        }
        _, ev = run(states, {}, handlers={"op:edit": lambda d: world["repo"].update(dirty=True)},
                    live_state=lambda: world)
        self.assertIsInstance(ev, Succeeded)

    def test_on_enter_runs_before_live_state_merge(self):
        world = {"form": {"valid": False}}

        def on_enter(name, st, data):
            if name == "V":
                world["form"]["valid"] = True  # e.g. the core initialises the form when its view opens

        ex = Execution(machine({"V": {"Type": "Task", "Resource": "gitdesk:ui/V", "End": True}}, start="V"),
                       live_state=lambda: world, on_enter=on_enter)
        ev = ex.start()
        self.assertEqual(ev.input["form"], {"valid": True})


class Availability(unittest.TestCase):
    STATES = {
        "V": {"Type": "Task", "Resource": "gitdesk:ui/V", "ResultPath": "$.ui", "Next": "V.Route"},
        "V.Route": {"Type": "Choice", "Choices": [
            {"Variable": "$.ui.action", "StringEquals": "go", "Next": "Guard.go"},
            {"Variable": "$.ui.action", "StringEquals": "stay", "Next": "Remember"},
            {"Variable": "$.ui.action", "StringEquals": "payload", "Next": "NeedsPayload"},
        ], "Default": "V"},
        "Guard.go": {"Type": "Choice", "Choices": [{"Variable": "$.ok", "BooleanEquals": True, "Next": "Op"}],
                     "Default": "Action.Disabled"},
        "Action.Disabled": {"Type": "Pass", "Next": "V"},
        "Remember": {"Type": "Pass", "Result": 1, "ResultPath": "$.n", "Next": "V"},
        "NeedsPayload": {"Type": "Choice", "Choices": [{"Variable": "$.ui.x", "BooleanEquals": True, "Next": "Op"}],
                         "Default": "V"},
        "Op": {"Type": "Task", "Resource": "op:x", "ResultPath": None, "Next": "V"},
    }

    def setUp(self):
        self.world = {"ok": False}
        self.calls = []
        self.ex = Execution(machine(self.STATES, start="V"), handlers={"op:x": self.calls.append},
                            live_state=lambda: dict(self.world))
        self.view = self.ex.start()

    def test_guard_failure_is_unavailable_and_rejected(self):
        self.assertFalse(self.ex.is_available({"action": "go"}))
        ev = self.ex.send({"action": "go"})
        self.assertIsInstance(ev, ActionRejected)
        self.assertIs(ev.view, self.view)
        self.assertEqual(self.calls, [])

    def test_guard_follows_live_state(self):
        self.world["ok"] = True
        self.assertTrue(self.ex.is_available({"action": "go"}))
        self.assertIsInstance(self.ex.send({"action": "go"}), ViewRequested)
        self.assertEqual(len(self.calls), 1)

    def test_path_back_to_same_view_is_unavailable(self):
        self.assertFalse(self.ex.is_available({"action": "unknown"}))
        self.assertFalse(self.ex.is_available({"action": "stay"}))

    def test_payload_dependent_rule_counts_as_available(self):
        self.assertTrue(self.ex.is_available({"action": "payload"}))
        self.assertTrue(self.ex.is_available({"action": "payload", "x": True}))
        self.assertFalse(self.ex.is_available({"action": "payload", "x": False}))

    def test_rejection_can_be_turned_off(self):
        self.ex.reject_unavailable = False
        self.assertIsInstance(self.ex.send({"action": "go"}), ViewRequested)
        self.assertIn("Action.Disabled", self.ex.trace)

    def test_dry_run_has_no_side_effects(self):
        before = self.ex.data
        self.ex.is_available({"action": "stay"})
        self.assertIs(self.ex.data, before)
        self.assertNotIn("n", self.ex.data)


class Validation(unittest.TestCase):
    def bad(self, states, **top):
        with self.assertRaises(AslError):
            machine(states, **top)

    def test_rejects_unsupported(self):
        self.bad({"A": {"Type": "Map", "End": True}})
        self.bad({"A": {"Type": "Task", "Resource": "r", "Retry": [], "End": True}})
        self.bad({"A": {"Type": "Pass", "Parameters": {}, "End": True}})
        self.bad({"A": {"Type": "Succeed"}}, QueryLanguage="JSONata")
        self.bad({"A": {"Type": "Succeed"}}, TimeoutSeconds=5)
        self.bad({"A": {"Type": "Pass", "InputPath": "$..x", "End": True}})
        self.bad({"A": {"Type": "Choice", "Choices": [{"Variable": "$.a", "StringLessThan": "b", "Next": "A"}]}})

    def test_rejects_bad_structure(self):
        self.bad({"A": {"Type": "Pass"}})
        self.bad({"A": {"Type": "Pass", "Next": "Nowhere"}})
        self.bad({"A": {"Type": "Succeed"}}, start="B")
        self.bad({"A": {"Type": "Choice", "Choices": [{"Variable": "$.a", "BooleanEquals": "true", "Next": "A"}]}})
        self.bad({"A": {"Type": "Task", "Resource": "r", "End": True,
                        "Catch": [{"ErrorEquals": ["States.ALL", "X"], "Next": "A"}]}})


if __name__ == "__main__":
    unittest.main()
