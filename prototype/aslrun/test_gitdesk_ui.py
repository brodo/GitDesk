"""Scenarios against docs/ux/gitdesk-ui.asl.json, driven like a user would through FakeWorld."""

import unittest

from aslrun import ActionRejected, StateMachine, Succeeded, ViewRequested
from fakeworld import MACHINE_PATH, FakeWorld, default_state

MACHINE = StateMachine.load(MACHINE_PATH)


class Driver:
    def __init__(self, state=None):
        self.world = FakeWorld(state)
        self.ex = self.world.execution(MACHINE)
        self.ev = self.ex.start()

    @property
    def rejected(self):
        return isinstance(self.ev, ActionRejected)

    @property
    def view(self):
        ev = self.ev.view if self.rejected else self.ev
        assert isinstance(ev, ViewRequested), self.ev
        return ev.view

    def can(self, action, **payload):
        return self.ex.is_available({"action": action, **payload})

    def act(self, action, **payload):
        self.world.calls.clear()
        self.ev = self.ex.send({"action": action, **payload})
        return self


class GitDeskUi(unittest.TestCase):
    def test_whole_machine_loads(self):
        self.assertGreater(len(MACHINE.states), 200)

    def test_first_run_shows_welcome_then_blank_slate(self):
        s = default_state()
        s["app"].update(welcomeCompleted=False, hasRepositories=False)
        d = Driver(s)
        self.assertEqual(d.view, "WelcomeFlow")
        self.assertEqual(d.act("welcome.skip").view, "WelcomeConfigureGit")
        self.assertEqual(d.act("dialog.submit").view, "NoRepositoriesView")
        self.assertEqual(d.act("repository.create.open").view, "CreateRepositoryDialog")
        self.assertEqual(d.act("dialog.submit").view, "ChangesView")
        self.assertEqual(d.world.calls, ["Op.CreateRepository"])

    def test_commit_then_toolbar_pushes(self):
        d = Driver()
        self.assertEqual(d.view, "ChangesView")
        d.act("commit.submit", hasChangesHiddenByFilter=False)
        self.assertEqual((d.view, d.world.calls), ("ChangesView", ["Op.Commit"]))
        d.act("remote.primary")
        self.assertEqual((d.view, d.world.calls), ("ChangesView", ["Op.Push"]))
        d.act("remote.primary")
        self.assertEqual(d.world.calls, ["Op.Fetch"])

    def test_commit_with_hidden_changes_asks_first(self):
        d = Driver()
        self.assertEqual(d.act("commit.submit", hasChangesHiddenByFilter=True).view,
                         "ConfirmCommitFilteredChangesDialog")
        self.assertEqual(d.act("dialog.submit").world.calls, ["Op.Commit"])

    def test_push_rejected_offers_fetch(self):
        d = Driver()
        d.world.set("repo.remoteStatus", "ahead")
        d.world.fail_next("Op.Push", "Git.PushRejected")
        self.assertEqual(d.act("remote.primary").view, "PushRejectedDialog")
        self.assertEqual(d.ev.input["error"]["Error"], "Git.PushRejected")
        d.act("dialog.submit")
        self.assertEqual((d.view, d.world.calls), ("ChangesView", ["Op.Fetch"]))

    def test_merge_conflict_resolve_and_continue(self):
        d = Driver()
        self.assertEqual(d.act("branch.merge.open").view, "MergeDialog")
        d.world.fail_next("Op.Merge", "Git.MergeConflict")
        self.assertEqual(d.act("dialog.submit").view, "ConflictsDialog")
        self.assertEqual(d.act("conflict.useTheirs").view, "ConflictsDialog")
        self.assertEqual(d.act("operation.continue").view, "ChangesView")
        self.assertEqual(d.world.calls, ["Op.ContinueOperation"])

    def test_abort_confirmation_cancel_returns_to_conflicts(self):
        d = Driver()
        d.world.fail_next("Op.Merge", "Git.MergeConflict")
        d.act("branch.merge.open").act("dialog.submit").act("operation.abort")
        self.assertEqual(d.view, "ConfirmAbortOperationDialog")
        self.assertEqual(d.act("dialog.cancel").view, "ConflictsDialog")

    def test_dialogs_return_to_the_view_they_came_from(self):
        d = Driver()
        self.assertEqual(d.act("view.history").view, "HistoryView")
        self.assertEqual(d.act("app.settings.open").view, "AppSettingsDialog")
        self.assertEqual(d.act("dialog.cancel").view, "HistoryView")
        self.assertEqual(d.act("view.changes").view, "ChangesView")

    def test_unknown_action_is_rejected(self):
        d = Driver()
        self.assertEqual(d.act("no.such.action").view, "ChangesView")
        self.assertTrue(d.rejected)
        self.assertEqual(d.act("view.history").act("still.nothing").view, "HistoryView")
        self.assertTrue(d.rejected)
        self.assertTrue(d.act("view.history").rejected, "already on History")

    def test_diff_expand_needs_an_expandable_diff(self):
        d = Driver()
        self.assertFalse(d.can("diff.expand"))
        self.assertTrue(d.act("diff.expand").rejected)
        self.assertEqual(d.world.calls, [])
        d.act("changes.file.select")
        self.assertTrue(d.can("diff.expand"))
        self.assertTrue(d.act("diff.expandWholeFile").rejected, "only in the diff's context menu")
        d.act("diff.text.contextMenu").act("diff.expandWholeFile")
        self.assertEqual((d.view, d.world.calls), ("ChangesView", ["Op.LoadDiff"]))
        self.assertFalse(d.can("diff.expand"))

    def test_commit_actions_follow_included_changes(self):
        d = Driver()
        self.assertTrue(d.can("commit.submit") and d.can("commit.message.generate"))
        self.assertFalse(d.can("commit.undo"))
        d.act("changes.includeAll.toggle")
        self.assertFalse(d.can("commit.submit") or d.can("commit.message.generate"))
        d.world.set("repo.allowEmptyCommit", True)
        self.assertTrue(d.can("commit.submit"))
        d.act("commit.submit", hasChangesHiddenByFilter=False)
        self.assertTrue(d.can("commit.undo"))
        self.assertFalse(d.can("changes.file.select"))

    def test_remote_actions_follow_remote_status(self):
        d = Driver()
        self.assertEqual([d.can(a) for a in ("remote.fetch", "remote.push", "remote.pull", "remote.forcePush")],
                         [True, False, False, False])
        d.world.set("repo.remoteStatus", "diverged")
        self.assertEqual([d.can(a) for a in ("remote.fetch", "remote.push", "remote.pull", "remote.forcePush")],
                         [True, False, True, True])
        d.world.set("repo.remoteStatus", "busy")
        self.assertFalse(d.can("remote.primary") or d.can("remote.fetch"))

    def test_cmd_p_publishes_an_unpublished_branch(self):
        d = Driver()
        d.act("branch.new.open").act("dialog.submit")
        self.assertEqual(d.view, "SwitchBranchDialog")
        d.act("dialog.submit", changes="bring")
        self.assertEqual(d.world.calls, ["Op.CheckoutBranch"])
        self.assertTrue(d.can("remote.push") and d.can("branch.publish"))
        self.assertFalse(d.can("pullRequest.preview"))
        d.act("remote.push")
        self.assertEqual(d.world.calls, ["Op.PublishBranch"])
        self.assertTrue(d.can("pullRequest.preview"))

    def test_continue_merge_needs_all_conflicts_resolved(self):
        d = Driver()
        self.assertFalse(d.can("conflicts.view"))
        d.world.fail_next("Op.Merge", "Git.MergeConflict")
        d.act("branch.merge.open").act("dialog.submit")
        self.assertFalse(d.can("operation.continue"))
        d.act("dialog.cancel")
        self.assertTrue(d.can("conflicts.view"))
        d.act("conflicts.view").act("conflict.useOurs")
        self.assertTrue(d.can("operation.continue"))
        d.act("conflict.undo")
        self.assertTrue(d.act("operation.continue").rejected)

    def test_commit_context_menu_items(self):
        d = Driver()
        d.act("view.history").act("commit.contextMenu")
        self.assertEqual([d.can(a) for a in ("commit.amend", "commit.reset", "commit.checkout", "tag.delete")],
                         [True, True, False, False])
        d.world.state["selection"].update(commitIsHead=False, commitPushed=True, commitHasTag=True)
        self.assertEqual([d.can(a) for a in ("commit.amend", "commit.reset", "commit.checkout", "tag.delete")],
                         [False, False, True, True])

    def test_force_push_respects_prompt_setting(self):
        d = Driver()
        d.world.set("repo.remoteStatus", "diverged")
        self.assertEqual(d.act("remote.forcePush").view, "ConfirmForcePushDialog")
        self.assertEqual(d.act("dialog.submit").world.calls, ["Op.ForcePush"])
        d.world.set("settings.prompts.forcePushing", False)
        d.world.set("repo.remoteStatus", "diverged")
        d.act("remote.forcePush")
        self.assertEqual((d.view, d.world.calls), ("ChangesView", ["Op.ForcePush"]))

    def test_checkout_with_changes(self):
        d = Driver()
        d.act("branchList.toggle")
        self.assertEqual(d.view, "BranchListFoldout")
        self.assertEqual(d.act("branch.checkout").view, "SwitchBranchDialog")
        d.act("dialog.submit", changes="leave")
        self.assertEqual((d.view, d.world.calls), ("ChangesView", ["Op.StashAndCheckout"]))
        d.world.set("repo.hasChanges", False)
        d.act("branchList.toggle").act("branch.checkout")
        self.assertEqual(d.world.calls, ["Op.CheckoutBranch"])

    def test_amend_pushed_commit(self):
        d = Driver()
        d.world.set("selection.commitPushed", True)
        d.act("view.history").act("commit.contextMenu")
        self.assertEqual(d.view, "CommitContextMenu")
        self.assertEqual(d.act("commit.amend").view, "AmendRequiresForcePushDialog")
        self.assertEqual(d.act("dialog.submit").view, "ChangesView")
        d.act("commit.submit", hasChangesHiddenByFilter=False)
        self.assertEqual(d.world.calls, ["Op.AmendCommit"])

    def test_stash_restore_returns_to_changes(self):
        d = Driver()
        d.act("changes.stashAll")
        self.assertEqual(d.act("stash.show").view, "StashView")
        self.assertEqual(d.act("stash.restore").view, "ChangesView")

    def test_unexpected_op_error_shows_error_dialog(self):
        d = Driver()
        d.world.fail_next("Op.Fetch", "Git.Network", "offline")
        self.assertEqual(d.act("remote.fetch").view, "ErrorDialog")
        self.assertEqual(d.ev.input["error"], {"Error": "Git.Network", "Cause": "offline"})
        self.assertEqual(d.act("dialog.submit").view, "ChangesView")
        self.assertIsNone(d.ev.input["error"], "a handled error must not leak into later views")

    def test_auth_required_goes_to_sign_in(self):
        d = Driver()
        d.world.fail_next("Op.Fetch", "Auth.Required")
        self.assertEqual(d.act("remote.fetch").view, "SignInDialog")
        self.assertEqual(d.act("dialog.cancel").view, "ChangesView")

    def test_removing_last_repository_shows_blank_slate(self):
        d = Driver()
        self.assertEqual(d.act("repository.remove.open").view, "RemoveRepositoryDialog")
        self.assertEqual(d.act("dialog.submit").view, "NoRepositoriesView")

    def test_quit(self):
        d = Driver()
        d.act("app.quit")
        self.assertIsInstance(d.ev, Succeeded)


if __name__ == "__main__":
    unittest.main()
