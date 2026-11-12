"""Simulation tests (docs/architecture.md, section 5.1): random messages, invariants after each.

The first class runs GitDesk. The second plants bugs to show that the simulator finds them.
"""

import copy
import random
import unittest

import gitdesk_sim
from fake_executors import MACHINE_PATH
from sim import AppSim, Simulator, Violation, replay, shrink, simulate
from test_uim import FORMAT_SCHEMA, ToyApp, World, dialog, doc, main
from uim import Host, Machine, OpError, Runtime

MACHINE = Machine.load(MACHINE_PATH)


class GitDesk(unittest.TestCase):
    def test_invariants_hold_for_random_sessions(self):
        for seed in range(10):
            simulate(gitdesk_sim.make, seed, steps=120)

    def test_an_action_without_its_guard_is_found(self):
        d = copy.deepcopy(MACHINE.doc)
        del d["global"]["commit.copySha"]["when"]  # offered everywhere, although it needs a commit
        broken = Machine(d)
        with self.assertRaises(Violation) as found:
            for seed in range(25):
                simulate(lambda: gitdesk_sim.make(broken), seed, steps=150)
        self.assertIn("Op.CopyToClipboard request does not match its schema", found.exception.problem)
        self.assertIn("send commit.copySha", found.exception.log[-1])


class PlantedBugs(unittest.TestCase):
    D = doc(
        views={"Home": main({"open": {"do": "Dlg"}, "flip": {"do": "Op.Flip"}}),
               "Dlg": dialog({"run": {"do": "Op.Run"}, "close": {"do": "back"}}),
               "Err": dialog({"close": {"do": "back"}})},
        operations={"Op.Run": {"then": "back"}, "Op.Flip": {"mode": "concurrent", "then": "stay"}},
        errors={"*": "Err"},
    )

    def maker(self, d, app=None, sim=None):
        def make():
            w = World()
            w.pure = {"Op.Flip"}
            return Host(Runtime(Machine(copy.deepcopy(d), FORMAT_SCHEMA), (app or ToyApp)(w)), {"x": w.execute}), sim or AppSim()
        return make

    def find(self, d, app=None, sim=None, seeds=30):
        with self.assertRaises(Violation) as found:
            for seed in range(seeds):
                simulate(self.maker(d, app, sim), seed, steps=60)
        return found.exception

    def test_the_planted_machine_is_fine_without_a_bug(self):
        def make():
            w = World()
            w.pure = {"Op.Flip"}
            return Host(Runtime(Machine(copy.deepcopy(self.D), FORMAT_SCHEMA), ToyApp(w)), {"x": w.execute}), AppSim()
        for seed in range(30):
            simulate(make, seed, steps=60)

    def test_an_operation_that_crashes_in_the_app_core(self):
        class Crashes(ToyApp):
            def prepare(self, call):
                if call.op == "Op.Run":
                    raise KeyError("path")
                return super().prepare(call)
        v = self.find(self.D, Crashes)
        self.assertIn("ended in Internal", v.problem)
        self.assertIn("send run", v.log[-1])

    def test_a_broken_invariant_of_the_machine_file(self):
        class Flips(ToyApp):
            def apply(self, call, result):
                if call.op == "Op.Flip":
                    self.w.state["ok"] = False
        d = copy.deepcopy(self.D)
        d["invariants"] = {"AlwaysOk": {"holds": {"Variable": "$.ok", "BooleanEquals": True}}}
        self.assertIn("invariant AlwaysOk does not hold", self.find(d, Flips).problem)

    def test_a_dialog_that_cannot_be_left(self):
        d = copy.deepcopy(self.D)
        d["views"]["Dlg"]["actions"]["close"]["when"] = {"Variable": "$.ok", "BooleanEquals": False}
        self.assertIn("Dlg cannot be left", self.find(d).problem)

    def test_a_core_that_is_not_deterministic(self):
        class Dice(ToyApp):
            def prepare(self, call):
                if random.random() < 0.5:
                    raise OpError("Sometimes")
                return super().prepare(call)
        self.assertIn("two runs of the same seed differ", self.find(self.D, Dice).problem)

    def test_a_project_invariant(self):
        class NeverInDialog(AppSim):
            def check(self, sim, shown):
                return ["a dialog is open"] if shown.view == "Dlg" else []
        v = self.find(self.D, sim=NeverInDialog())
        self.assertEqual((v.problem, v.log[-1]), ("a dialog is open", "send open {}"))


class Shrinking(unittest.TestCase):
    D, maker = PlantedBugs.D, PlantedBugs.maker

    def test_a_violation_shrinks_to_the_messages_that_matter(self):
        class Flips(ToyApp):
            def apply(self, call, result):
                if call.op == "Op.Flip":
                    self.w.state["ok"] = False
        d = copy.deepcopy(self.D)
        d["invariants"] = {"AlwaysOk": {"holds": {"Variable": "$.ok", "BooleanEquals": True}}}
        make = self.maker(d, Flips)
        with self.assertRaises(Violation) as found:
            for seed in range(30):
                simulate(make, seed, steps=200)
        long = found.exception
        short = shrink(make, long)
        self.assertEqual((short.problem, short.log), ("invariant AlwaysOk does not hold", ["start", "send flip {}"]))
        with self.assertRaises(Violation) as again:
            replay(make, short.steps)
        self.assertEqual(again.exception.log, short.log, "the shrunk steps reproduce it")

    def test_steps_replay_the_course_of_a_run(self):
        make = self.maker(self.D)
        first = Simulator(*make(), seed=3).run(80)
        second = Simulator(*make()).replay(first.steps)
        self.assertEqual(first.log, second.log)


if __name__ == "__main__":
    unittest.main()
