"""Background work, progress and cancelling, typed requests and results, and long lists
(architecture.md, section 7), run against the fake executors.

- Background work: tasks run alongside the user, never navigate, and stale snapshots are ignored.
- Progress and cancelling: long requests report progress; cancellable ones can be cancelled.
- Typed requests and results: schemas are checked at the core's boundary.
- Large view models: history is paged; the shell reads windows with slice().
"""

import json
import unittest

import gitdesk_app
from fake_executors import FakeGit
from test_gitdesk_e2e import MACHINE, Driver
from uim import NoSuchList, OpError, Rejected, Requested, Shown, schema_errors


class D(Driver):
    def task(self, name):
        self.ev = self.host.start_task(name)
        return self

    def held(self, op):
        return next(req for req, _ in self.git.held.values() if req.op == op)

    def complete(self, op):
        req = self.held(op)
        result, error = self.git.complete(req)
        self.ev = self.host.finish(req.id, result=result, error=error)
        return self

    def progress(self, op, **data):
        self.ev = self.host.progress(self.held(op).id, data)
        return self

    def cancel(self, op):
        self.ev = self.host.cancel(self.held(op).id)
        return self

    @property
    def now(self) -> Shown:
        """What the shell shows right now, even while the machine waits for a blocking request."""
        return self.rt.refresh()

    def remote(self):
        return self.app.state()["repo"]["remoteStatus"]


class BackgroundWork(unittest.TestCase):
    def test_auto_fetch_runs_alongside_the_user(self):
        d = D()
        d.git.hold("Op.Fetch")
        d.task("AutoFetch")
        self.assertIsInstance(d.ev, Shown, "starting a task does not block the UI")
        self.assertEqual([(r["op"], r["background"], r["task"]) for r in d.ev.running],
                         [("Op.Fetch", True, "AutoFetch")])
        self.assertEqual(d.remote(), "busy")
        self.assertFalse(d.can("remote.fetch"), "the toolbar shows 'Fetching…'")
        d.edit("CommitMessageForm", summary="Meanwhile").act("commit.submit")
        self.assertEqual(d.ops, ["Op.Commit"], "the user keeps working")
        d.git.repo.remote_ahead = 1  # the fetch finds a new remote commit
        d.complete("Op.Fetch")
        self.assertEqual((d.stack, d.ev.running), (["ChangesView"], []))
        self.assertEqual(d.remote(), "diverged", "fetch result and the commit both count")
        self.assertTrue(d.can("remote.pull"))

    def test_a_stale_snapshot_is_ignored(self):
        d = D()
        d.git.hold("Op.Fetch", snapshot="start")  # its snapshot still has both changed files
        d.task("AutoFetch")
        d.edit("CommitMessageForm", summary="Commit all").act("commit.submit")
        self.assertEqual(d.now.view_model["files"], [])
        d.complete("Op.Fetch")
        self.assertEqual(d.ev.view_model["files"], [], "the older snapshot did not bring the files back")

    def two_repositories(self):
        d = D(FakeGit(repositories=("a", "b")))
        for _ in range(5):
            d.watcher()  # a's snapshots are numbered far ahead of b's
        return d

    def switch_to_b(self, d):
        d.act("repositoryList.toggle").act("repository.select", repository="b")
        self.assertEqual((d.app.m["current"], d.app.status["repository"]), ("b", "b"),
                         "b's first snapshot counts, although a's had higher versions")
        return d

    def test_a_late_result_for_another_repository_is_dropped(self):
        d = self.two_repositories()
        d.git.hold("Op.Fetch")
        d.task("AutoFetch")
        fetch = d.held("Op.Fetch")
        self.switch_to_b(d)
        late = d.git.repos["a"].status()
        d.ev = d.host.finish(fetch.id, result={"status": {**late, "branch": "only-in-a"}})
        self.assertEqual((d.app.status["repository"], d.app.status["branch"], d.ev.running), ("b", "main", []))
        self.assertEqual(d.remote(), "upToDate", "the fetch is no longer in flight")

    def test_a_late_failure_for_another_repository_is_silent(self):
        d = self.two_repositories()
        d.git.hold("Op.Fetch")
        d.task("AutoFetch")
        fetch = d.held("Op.Fetch")
        self.switch_to_b(d)
        d.ev = d.host.finish(fetch.id, error=OpError("Git.Network", "offline", {"status": d.git.repos["a"].status()}))
        self.assertEqual(d.app.status["repository"], "b")
        self.assertNotIn("notice", d.ev.view_model)

    def test_late_history_of_another_repository_is_not_mixed_in(self):
        d = D(FakeGit(repositories=("a", "b"), history=120)).act("view.history")
        d.git.hold("Op.LoadHistory")
        d.act("history.loadMore")
        page = d.held("Op.LoadHistory")
        self.switch_to_b(d)
        result, _ = d.git.complete(page)
        d.ev = d.host.finish(page.id, result={**result, "commits": [{"sha": "fromA", "summary": "x", "pushed": True, "tags": []}]})
        self.assertEqual(len(d.app.m["history"]["commits"]), 2, "b has two commits")

    def test_a_watcher_of_another_repository_is_ignored(self):
        d = self.switch_to_b(self.two_repositories())
        d.ev = d.host.notify("status", d.git.repos["a"].status())
        self.assertEqual(d.app.status["repository"], "b")

    def comparing(self):
        d = D()
        d.act("view.history").act("compare.branch.select", branch="main")
        d.git.hold("Op.LoadCompare")
        d.act("compare.branch.select", branch="main")
        return d

    def test_a_cleared_comparison_is_not_reopened_by_its_late_result(self):
        d = self.comparing()
        d.act("compare.clear")
        self.assertEqual([r["op"] for r in d.ev.running], ["Op.LoadCompare"], "the request is still in flight")
        d.complete("Op.LoadCompare")
        self.assertEqual((d.app.m["history"]["comparing"], d.ev.running, d.app.m["inflight"]), (False, [], {}))

    def test_switching_the_compare_tab_keeps_a_load_in_flight(self):
        d = self.comparing()
        d.act("compare.tab.ahead")
        self.assertEqual([made["op"] for made in d.app.m["inflight"].values()], ["Op.LoadCompare"])
        d.complete("Op.LoadCompare")
        self.assertEqual((d.app.m["history"]["comparing"], d.app.m["history"]["tab"], d.app.m["inflight"]),
                         (True, "ahead", {}))

    def test_two_repositories_may_share_a_name(self):
        d = D().act("repository.create.open").edit("CreateRepositoryDialog", name="gitdesk-ux-test", path="~/work")
        d.act("dialog.submit")
        self.assertEqual(d.app.m["repositories"], ["~/Documents/GitHub/gitdesk-ux-test", "~/work/gitdesk-ux-test"])
        self.assertEqual((d.app.m["current"], d.app.status["repository"]), ("~/work/gitdesk-ux-test",) * 2)
        d.act("repositoryList.toggle")
        self.assertEqual([r["name"] for r in d.ev.view_model["repositories"]], ["gitdesk-ux-test"] * 2)

    def test_a_path_holds_one_repository(self):
        d = D().act("repository.create.open").edit("CreateRepositoryDialog", name="gitdesk-ux-test")
        self.assertFalse(d.form("CreateRepositoryDialog")["valid"], "the form says so before it is sent")
        self.assertFalse(d.can("dialog.submit"))
        with self.assertRaises(OpError) as raised:
            d.git.op_CreateRepository({"name": "gitdesk-ux-test", "path": "~/Documents/GitHub"})
        self.assertEqual(raised.exception.name, "Repository.Exists")
        d.act("dialog.cancel").act("repository.addLocal.open").edit("AddLocalRepositoryDialog", path="~/Documents/GitHub/gitdesk-ux-test")
        d.act("dialog.submit")
        self.assertEqual((d.app.m["repositories"], d.stack), (["~/Documents/GitHub/gitdesk-ux-test"], ["ChangesView"]), "adding it again shows it")

    def test_a_request_names_its_repository(self):
        d = self.two_repositories()
        d.git.hold("Op.Fetch")
        d.task("AutoFetch")
        fetch = d.held("Op.Fetch")
        self.assertEqual((fetch.subject, fetch.id, fetch.call.id), ("a", fetch.id, fetch.id))
        self.switch_to_b(d)
        d.git.repos["a"].remote_ahead = 2
        d.complete("Op.Fetch")
        self.assertEqual((d.git.repos["a"].behind, d.git.repos["b"].behind), (2, 0), "a was fetched, not b")

    def test_two_requests_of_one_operation_are_tracked_apart(self):
        d = D()
        d.git.hold("Op.Fetch")
        d.task("AutoFetch")
        first = d.held("Op.Fetch")
        d.app.m["inflight"][99] = {"op": "Op.Fetch", "task": None, "progress": None, "repository": d.app.m["current"]}
        d.progress("Op.Fetch", percent=10)
        self.assertEqual([m["progress"] for m in d.app.m["inflight"].values()], [{"percent": 10}, None])
        d.complete("Op.Fetch")
        self.assertEqual(list(d.app.m["inflight"]), [99], "only the finished request is taken off")
        self.assertNotIn(first.id, d.app.m["inflight"])

    def test_a_replaced_load_is_taken_off_the_in_flight_list(self):
        d = D()
        d.git.hold("Op.LoadDiff")
        d.act("changes.file.select", path="app.js")
        d.git.hold("Op.LoadDiff")
        d.act("changes.file.select", path="notes.txt")
        self.assertEqual((len(d.app.m["inflight"]), len(d.ev.running), d.ev.view_model.get("notice")), (1, 1, None))

        d = D()
        d.git.hold("Op.Fetch")
        d.task("AutoFetch")
        self.assertEqual(d.task("AutoFetch").ev.reason, "already running")
        d.complete("Op.Fetch")
        d.watcher(remote=False)
        self.assertEqual(d.task("AutoFetch").ev.reason, "not available in the current state")

    def test_background_errors_never_navigate(self):
        d = D().act("branch.new.open").edit("CreateBranchDialog", name="wip")
        d.git.fail_next("Op.Fetch", "Git.Network", "offline")
        d.task("AutoFetch")
        self.assertEqual(d.ev.stack, ["ChangesView", "CreateBranchDialog"], "the dialog stays open")
        self.assertEqual(d.form("CreateBranchDialog")["values"]["name"], "wip")
        self.assertEqual(d.ev.view_model["notice"], {"op": "Op.Fetch", "task": "AutoFetch", "error": "Git.Network", "cause": "offline"})
        self.assertIsNone(d.ev.error, "not a user-facing error dialog")
        self.assertNotIn("notice", d.task("AutoFetch").ev.view_model, "the next successful run clears it")

    def test_a_reducer_bug_in_a_background_result_is_a_notice(self):
        d = D()
        d.git.hold("Op.Fetch")
        d.task("AutoFetch")
        fetch = d.held("Op.Fetch")
        d.ev = d.host.finish(fetch.id, result={"status": {**d.git.status(), "changes": [{"kind": "new"}]}})  # no path
        self.assertEqual((d.stack, d.ev.error), (["ChangesView"], None))
        self.assertEqual((d.ev.view_model["notice"]["error"], d.remote()), ("Internal", "upToDate"))

    def test_no_auto_fetch_while_a_push_is_in_flight(self):
        d = D().watcher(ahead=1)
        d.git.hold("Op.Push")
        d.act("remote.push")
        self.assertEqual((d.ev.busy, [r["mode"] for r in d.ev.running]), (None, ["detached"]))
        self.assertEqual(d.task("AutoFetch").ev.reason, "not available in the current state",
                         "the remote is busy with the push")
        d.complete("Op.Push")
        self.assertEqual((d.remote(), d.ev.busy), ("upToDate", None))


class ProgressAndCancel(unittest.TestCase):
    def clone(self):
        d = D().act("repository.clone.open").edit("CloneRepositoryDialog", source="octo/big-repo")
        d.git.hold("Op.CloneRepository")
        return d.act("dialog.submit")

    def test_clone_reports_progress(self):
        d = self.clone()
        self.assertIsInstance(d.ev, Requested)
        self.assertTrue(d.ev.request.cancellable)
        shown = d.now
        self.assertEqual((shown.busy, shown.actions), ("Op.CloneRepository", []))
        self.assertIn("busy", d.act("dialog.cancel").ev.reason, "the dialog is blocked while cloning")
        d.progress("Op.CloneRepository", phase="Receiving objects", percent=40)
        self.assertEqual(d.ev.view_model["activity"], [{"id": d.held("Op.CloneRepository").id,
                                                        "op": "Op.CloneRepository", "task": None,
                                                        "progress": {"phase": "Receiving objects", "percent": 40}}])
        d.complete("Op.CloneRepository")
        self.assertEqual((d.ev.stack, d.app.m["current"]), (["ChangesView"], "~/Documents/GitHub/big-repo"))
        self.assertNotIn("activity", d.ev.view_model)

    def test_cancelling_a_clone_keeps_the_dialog(self):
        d = self.clone()
        d.cancel("Op.CloneRepository")
        self.assertEqual(d.ev.stack, ["ChangesView", "CloneRepositoryDialog"])
        self.assertEqual(d.ev.error["name"], "Cancelled")
        self.assertEqual(d.form("CloneRepositoryDialog")["values"]["source"], "octo/big-repo", "input kept")
        self.assertIn("dialog.submit", d.ev.actions, "the user can try again")
        self.assertEqual(([r.op for r in d.git.cancelled], d.app.m["repositories"]),
                         (["Op.CloneRepository"], ["~/Documents/GitHub/gitdesk-ux-test"]))

    def test_only_cancellable_requests_can_be_cancelled(self):
        d = D().edit("CommitMessageForm", summary="Slow commit")
        d.git.hold("Op.Commit")
        d.act("commit.submit")
        self.assertFalse(d.ev.request.cancellable)
        with self.assertRaises(ValueError):
            d.cancel("Op.Commit")
        d.complete("Op.Commit")
        self.assertEqual(d.host.cancel(d.git.requests[-1].id).running, [], "too late: the cancel is ignored")

    def test_cancelling_a_background_fetch_is_silent(self):
        d = D()
        d.git.hold("Op.Fetch")
        d.task("AutoFetch").cancel("Op.Fetch")
        self.assertEqual((d.ev.running, d.ev.error), ([], None))
        self.assertNotIn("notice", d.ev.view_model)
        self.assertEqual(d.remote(), "upToDate")


class TypedRequestsAndResults(unittest.TestCase):
    def test_executor_status_matches_the_machine_schema(self):
        git = FakeGit(history=120)
        self.assertEqual(schema_errors({"$ref": "#/$defs/Status"}, git.status(), MACHINE.doc), [])

    def test_a_malformed_result_is_an_internal_error(self):
        d = D().watcher(ahead=1)
        before = d.app.m["status"]["version"]
        d.git.op_Push = lambda p: {"status": {"branch": "main"}}  # an executor bug
        d.act("remote.push")
        self.assertEqual((d.view, d.shown.error["name"]), ("ErrorDialog", "Internal"))
        self.assertIn("result does not match its schema", d.shown.error["cause"])
        self.assertEqual(d.app.m["status"]["version"], before, "the bad result was not applied")
        self.assertNotEqual(d.remote(), "busy", "the request is no longer in flight")

    def test_a_malformed_request_never_leaves_the_core(self):
        d = D().watcher(ahead=1)
        original = gitdesk_app.REQUESTS["Op.Push"]
        gitdesk_app.REQUESTS["Op.Push"] = lambda app, call: {"branch": ""}  # an app-core bug
        try:
            d.act("remote.push")
        finally:
            gitdesk_app.REQUESTS["Op.Push"] = original
        self.assertEqual((d.view, d.shown.error["name"]), ("ErrorDialog", "Internal"))
        self.assertNotIn("Op.Push", [r.op for r in d.git.requests])
        self.assertEqual(d.remote(), "ahead")

    def test_every_typed_operation_declares_json_schema(self):
        typed = [n for n, op in MACHINE.operations.items() if "result" in op or "request" in op]
        self.assertGreater(len(typed), 40)
        json.dumps({n: (MACHINE.operations[n].get("request"), MACHINE.operations[n].get("result")) for n in typed})


class LargeViewModels(unittest.TestCase):
    def test_history_is_paged_and_sliced(self):
        d = D(FakeGit(history=1000)).act("view.history")
        commits = d.shown.view_model["commits"]
        self.assertEqual((commits["total"], commits["loaded"], len(commits["items"])), (1000, 50, 50))
        self.assertTrue(d.can("history.loadMore"))
        window = d.rt.slice("commits", 40, 20)
        self.assertEqual((window["loaded"], len(window["items"]), window["items"][0]["summary"]),
                         (50, 10, "Commit 960"), "only loaded commits can be sliced")
        d.act("history.loadMore")
        self.assertEqual(d.git.requests[-1].payload, {"offset": 50, "limit": 50})
        window = d.rt.slice("commits", 40, 20)
        self.assertEqual((window["loaded"], len(window["items"])), (100, 20))
        self.assertEqual(len(d.shown.view_model["commits"]["items"]), 50, "the view model itself stays small")

    def test_load_more_stops_at_the_end(self):
        d = D(FakeGit(history=120)).act("view.history").act("history.loadMore").act("history.loadMore")
        self.assertEqual(d.shown.view_model["commits"]["loaded"], 120)
        self.assertFalse(d.can("history.loadMore"))
        self.assertTrue(d.act("history.loadMore").rejected)

    def test_loaded_pages_survive_unrelated_updates_but_not_new_commits(self):
        d = D(FakeGit(history=200)).act("view.history").act("history.loadMore")
        d.watcher(stash=[])  # a status refresh with the same history
        self.assertEqual(d.shown.view_model["commits"]["loaded"], 100)
        d.act("view.changes").edit("CommitMessageForm", summary="New").act("commit.submit").act("view.history")
        commits = d.shown.view_model["commits"]
        self.assertEqual((commits["loaded"], commits["total"], commits["items"][0]["summary"]), (50, 201, "New"),
                         "a new commit shifts every page, so loading starts over")

    def test_a_stale_slice_gets_no_answer(self):
        d = D(FakeGit(history=120)).act("view.history")
        history = d.ev.revision
        self.assertEqual(len(d.rt.slice("commits", 0, 3, revision=history)["items"]), 3)
        d.act("view.changes")
        self.assertIsNone(d.rt.slice("commits", 0, 3, revision=history), "the list belongs to a view that is gone")

    def test_an_edit_for_a_closed_dialog_is_rejected(self):
        d = D().act("branch.new.open")
        dialog = d.ev.revision
        d.act("dialog.cancel")
        ev = d.host.edit("CreateBranchDialog", {"name": "late"}, revision=dialog)
        self.assertIn("stale", ev.reason)
        self.assertIn("no open view has the form", d.host.edit("CreateBranchDialog", {"name": "late"}).reason)

    def test_unknown_list_is_refused_for_that_call_only(self):
        d = D()
        with self.assertRaises(NoSuchList):
            d.rt.slice("commits", 0, 10)  # ChangesView has no commit list
        self.assertIsInstance(d.rt.refresh(), Shown, "the machine runs on")


if __name__ == "__main__":
    unittest.main()
