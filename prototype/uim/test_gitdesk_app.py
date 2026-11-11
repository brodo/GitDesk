"""Journey tests for GitDesk's pure core: the test acts as shell and executor.

No fake git here. Each test sends actions, asserts the effect request the core makes, and resolves
it with a prepared result. This is what most core tests should look like (docs/architecture.md).
"""

import copy
import itertools
import unittest

from gitdesk_app import GitDeskApp
from uim import Machine, OpError, Rejected, Requested, Runtime, Shown

from fake_executors import MACHINE_PATH

MACHINE = Machine.load(MACHINE_PATH)
_version = itertools.count(1)


def status(**over):
    s = {"version": next(_version), "totalCommits": 2, "repository": "demo", "branch": "main", "defaultBranch": "main", "branches": ["main", "feature-x"],
         "published": ["main", "feature-x"], "remote": True, "ahead": 0, "behind": 0, "unpushedTags": 0,
         "changes": [{"path": "app.js", "kind": "modified"}, {"path": "notes.txt", "kind": "new"}],
         "stash": False, "operation": None, "conflicts": [],
         "commits": [{"sha": "b2", "summary": "Add app.js", "pushed": True, "tags": []},
                     {"sha": "a1", "summary": "Initial commit", "pushed": True, "tags": []}]}
    s.update(over)
    return s


class Journey:
    """Drives a Runtime by hand: expect() asserts the pending request, then resolves it."""

    def __init__(self, test: unittest.TestCase, st=None, welcome=True):
        self.t = test
        self.app = GitDeskApp()
        self.rt = Runtime(MACHINE, self.app)
        self.ev = self.rt.start()
        self.expect("Op.LoadAppState", {}, result={
            "welcomeCompleted": welcome, "repositories": ["demo"] if st is not False else [], "current": "demo",
            "identity": {"name": "Ada", "email": "ada@example.com"}, **({"status": st or status()} if st is not False else {})})

    def send(self, action, **payload):
        self.ev = self.rt.send(action, payload)
        return self

    def expect(self, op, payload=None, result=None, error=None):
        self.t.assertIsInstance(self.ev, Requested, f"expected a request for {op}, got {self.ev}")
        req = self.ev.request
        self.t.assertEqual(req.op, op)
        if payload is not None:
            self.t.assertEqual(req.payload, payload)
        self.ev = self.rt.resolve(req.id, result=result, error=error)
        return self

    @property
    def shown(self) -> Shown:
        return self.ev.shown if isinstance(self.ev, Rejected) else self.ev


class Startup(unittest.TestCase):
    def test_first_run_then_blank_slate(self):
        j = Journey(self, st=False, welcome=False)
        self.assertEqual(j.shown.view, "WelcomeFlow")
        j.send("welcome.skip")
        self.assertEqual(j.shown.view_model["form"]["values"], {"name": "Ada", "email": "ada@example.com"},
                         "identity from git config prefills the step")
        j.send("dialog.submit").expect("Op.CompleteWelcome", {"name": "Ada", "email": "ada@example.com"}, result={})
        self.assertEqual(j.shown.view, "NoRepositoriesView")


class Changes(unittest.TestCase):
    def test_select_file_requests_a_diff_and_enables_expand(self):
        j = Journey(self)
        self.assertNotIn("diff.expand", j.shown.actions)
        j.send("changes.file.select", path="app.js").expect(
            "Op.LoadDiff", {"kind": "working", "path": "app.js"}, result={"diff": {"path": "app.js", "canExpand": True}})
        self.assertIn("diff.expand", j.shown.actions)
        self.assertEqual([f["selected"] for f in j.shown.view_model["files"]], [True, False])

    def test_excluding_a_file_is_pure_and_shapes_the_commit_request(self):
        j = Journey(self)
        j.send("changes.file.toggleInclude", path="notes.txt")
        self.assertIsInstance(j.ev, Shown, "no request for a pure operation")
        self.assertEqual(j.shown.view_model["commitButton"], "Commit 1 file to main")
        j.app.edit_form("CommitMessageForm", summary="Update app.js")
        j.send("commit.submit").expect("Op.Commit", {"summary": "Update app.js", "description": "",
                                                     "paths": ["app.js"], "allowEmpty": False, "options": []},
                                       result={"status": status(ahead=1, changes=[{"path": "notes.txt", "kind": "new"}],
                                                                commits=[{"sha": "c3", "summary": "Update app.js",
                                                                          "pushed": False, "tags": []}])})
        self.assertIn("commit.undo", j.shown.actions)
        self.assertEqual(j.shown.view_model["form"]["values"]["summary"], "", "form cleared")
        self.assertEqual(j.app.state()["repo"]["remoteStatus"], "ahead")

    def test_exclusion_is_forgotten_when_the_file_goes_away(self):
        j = Journey(self)
        j.send("changes.file.toggleInclude", path="notes.txt")
        j.rt.notify("status", status(changes=[{"path": "app.js", "kind": "modified"}]))  # notes.txt deleted
        ev = j.rt.notify("status", status())  # ... and created again
        self.assertEqual([f["included"] for f in ev.view_model["files"]], [True, True])

    def test_busy_while_pushing(self):
        j = Journey(self, st=status(ahead=1))
        j.send("remote.push")
        self.assertEqual(j.ev.request.op, "Op.Push")
        self.assertIn("busy", j.rt.send("view.history").reason)
        j.expect("Op.Push", result={"status": status()})
        self.assertNotIn("remote.push", j.shown.actions)


class ErrorsAndRaces(unittest.TestCase):
    def test_push_rejected_then_fetch(self):
        j = Journey(self, st=status(ahead=1))
        j.send("remote.push").expect("Op.Push", error=OpError("Git.PushRejected", "newer commits"))
        self.assertEqual((j.shown.view, j.shown.stack), ("PushRejectedDialog", ["ChangesView", "PushRejectedDialog"]))
        j.send("dialog.submit").expect("Op.Fetch", {"branch": "main"}, result={"status": status(ahead=1, behind=1)})
        self.assertEqual(j.app.state()["repo"]["remoteStatus"], "diverged")
        self.assertIn("remote.pull", j.shown.actions)

    def test_merge_conflict_status_comes_with_the_error(self):
        j = Journey(self)
        j.send("branch.merge.open")
        j.app.edit_form("MergeDialog", branch="feature-x")
        conflicted = status(operation="merge", conflicts=["app.js"])
        j.send("dialog.submit").expect("Op.Merge", {"branch": "feature-x", "strategy": "merge"},
                                       error=OpError("Git.MergeConflict", "1 file", {"status": conflicted}))
        self.assertEqual(j.shown.stack, ["ChangesView", "ConflictsDialog"])
        self.assertEqual(j.shown.view_model, {"operation": "merge", "conflicts": ["app.js"]})
        self.assertNotIn("operation.continue", j.shown.actions)
        j.send("conflict.useTheirs", path="app.js").expect(
            "Op.ResolveConflictedFile", {"path": "app.js", "choice": "theirs"},
            result={"status": status(operation="merge", conflicts=[])})
        self.assertIn("operation.continue", j.shown.actions)

    def test_branch_created_elsewhere_invalidates_the_open_form(self):
        j = Journey(self)
        j.send("branch.new.open")
        j.app.edit_form("CreateBranchDialog", name="hotfix")
        self.assertIn("dialog.submit", j.rt.refresh().actions)
        ev = j.rt.notify("status", status(branches=["main", "feature-x", "hotfix"]))  # file watcher
        self.assertNotIn("dialog.submit", ev.actions, "re-validated against the new facts")
        self.assertEqual(ev.view_model["form"]["errors"], {"name": "A branch named hotfix already exists"})

    def test_executor_disagrees_at_submit(self):
        j = Journey(self)
        j.send("branch.new.open")
        j.app.edit_form("CreateBranchDialog", name="hotfix")
        j.send("dialog.submit").expect("Op.CreateBranch", {"name": "hotfix", "from": None},
                                       error=OpError("Git.RefExists", "exists"))
        self.assertEqual(j.shown.stack, ["ChangesView", "CreateBranchDialog", "ErrorDialog"],
                         "the dialog stays under the error, so the input survives")


class ShellEffects(unittest.TestCase):
    def test_copy_branch_name_is_a_request_with_the_text(self):
        j = Journey(self)
        j.send("branchList.toggle").send("branch.contextMenu", branch="feature-x").send("branch.copyName")
        j.expect("Op.CopyToClipboard", {"text": "feature-x"}, result={})
        self.assertEqual(j.shown.stack, ["ChangesView", "BranchListFoldout"])

    def test_context_menu_path_reaches_the_discard_request(self):
        j = Journey(self)
        j.send("changes.file.contextMenu", path="notes.txt").send("changes.file.discard").send("dialog.submit")
        j.expect("Op.DiscardChanges", {"paths": ["notes.txt"]},
                 result={"status": status(changes=[{"path": "app.js", "kind": "modified"}])})
        self.assertEqual([f["path"] for f in j.shown.view_model["files"]], ["app.js"])


class Determinism(unittest.TestCase):
    def test_same_messages_same_outcome(self):
        def run():
            j = Journey(self, st=status(ahead=1))
            j.send("changes.file.select", path="app.js").expect("Op.LoadDiff", result={"diff": {"path": "app.js", "canExpand": True}})
            j.send("remote.push").expect("Op.Push", error=OpError("Git.PushRejected"))
            return copy.deepcopy((j.shown, j.app.state()))
        self.assertEqual(run(), run())


if __name__ == "__main__":
    unittest.main()
