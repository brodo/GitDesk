"""Scenarios against docs/ux/gitdesk-ui.asl.json, driven like a user would through FakeWorld."""

import unittest

from aslrun import StateMachine, Succeeded, ViewRequested
from fakeworld import MACHINE_PATH, FakeWorld, default_state

MACHINE = StateMachine.load(MACHINE_PATH)


class Driver:
    def __init__(self, state=None):
        self.world = FakeWorld(state)
        self.ex = self.world.execution(MACHINE)
        self.ev = self.ex.start()

    @property
    def view(self):
        assert isinstance(self.ev, ViewRequested), self.ev
        return self.ev.view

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

    def test_unknown_action_keeps_view(self):
        d = Driver()
        self.assertEqual(d.act("no.such.action").view, "ChangesView")
        self.assertEqual(d.act("view.history").act("still.nothing").view, "HistoryView")

    def test_force_push_respects_prompt_setting(self):
        d = Driver()
        self.assertEqual(d.act("remote.forcePush").view, "ConfirmForcePushDialog")
        self.assertEqual(d.act("dialog.submit").world.calls, ["Op.ForcePush"])
        d.world.set("settings.prompts.forcePushing", False)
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
