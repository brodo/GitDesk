"""Scenarios against docs/ux/gitdesk-ui.json, driven like a user would through FakeWorld."""

import unittest

from fakeworld import MACHINE_PATH, FakeWorld, default_state
from uim import Finished, Machine, Rejected, Shown

MACHINE = Machine.load(MACHINE_PATH)


class Driver:
    def __init__(self, state=None):
        self.world = FakeWorld(state)
        self.s = self.world.session(MACHINE)
        self.ev = self.s.start()

    @property
    def rejected(self):
        return isinstance(self.ev, Rejected)

    @property
    def shown(self) -> Shown:
        ev = self.ev.shown if self.rejected else self.ev
        assert isinstance(ev, Shown), self.ev
        return ev

    @property
    def view(self):
        return self.shown.view

    @property
    def stack(self):
        return self.shown.stack

    def can(self, action):
        return self.s.is_available(action)

    def act(self, action, **payload):
        self.world.calls.clear()
        self.ev = self.s.send(action, payload)
        return self

    def edit(self, form, **values):
        """A field edit sent to the core's view model; not a machine action."""
        self.world.edit_form(form, **values)
        return self

    def commit(self, summary="Change things"):
        return self.edit("CommitMessageForm", summary=summary).act("commit.submit")

    def merge(self, branch="feature-x"):
        return self.act("branch.merge.open").edit("MergeDialog", branch=branch).act("dialog.submit")


class Startup(unittest.TestCase):
    def test_machine_loads(self):
        self.assertGreater(len(MACHINE.views), 50)

    def test_first_run_onboarding_then_blank_slate(self):
        s = default_state()
        s["app"].update(welcomeCompleted=False, hasRepositories=False)
        d = Driver(s)
        self.assertEqual(d.view, "WelcomeFlow")
        self.assertEqual(d.act("welcome.skip").view, "WelcomeConfigureGit")
        self.assertTrue(d.can("dialog.submit"), "identity is prefilled from git config")
        d.edit("WelcomeConfigureGit", email="not-an-email")
        self.assertFalse(d.can("dialog.submit"))
        self.assertTrue(d.can("dialog.cancel"), "going back a step is always possible")
        d.edit("WelcomeConfigureGit", email="ada@example.com")
        self.assertEqual(d.act("dialog.submit").view, "NoRepositoriesView")
        self.assertEqual(d.act("repository.create.open").view, "CreateRepositoryDialog")
        self.assertTrue(d.act("dialog.submit").rejected, "name is required")
        d.edit("CreateRepositoryDialog", name="scratch")
        self.assertEqual(d.act("dialog.submit").stack, ["ChangesView"])
        self.assertEqual(d.world.calls, ["Op.CreateRepository"])

    def test_enterprise_sign_in_during_onboarding_continues_onboarding(self):
        s = default_state()
        s["app"].update(welcomeCompleted=False)
        d = Driver(s)
        self.assertEqual(d.act("welcome.signInEnterprise").stack, ["WelcomeFlow", "SignInDialog"])
        self.assertEqual(d.act("dialog.cancel").view, "WelcomeFlow")
        d.act("welcome.signInEnterprise").edit("SignInDialog", enterprise=True, host="ghe.example.com")
        self.assertEqual(d.act("dialog.submit").stack, ["WelcomeConfigureGit"])


class ChangesAndCommits(unittest.TestCase):
    def test_selecting_a_file_needs_a_path_and_enables_expand(self):
        d = Driver()
        self.assertFalse(d.can("diff.expand"))
        self.assertIn("missing 'path'", d.act("changes.file.select").ev.reason)
        d.act("changes.file.select", path="app.js")
        self.assertEqual(d.world.state["selection"]["file"], "app.js")
        self.assertEqual(d.world.call_log[-1].payload, {"path": "app.js"})
        self.assertTrue(d.can("diff.expand"))
        self.assertTrue(d.act("diff.expandWholeFile").rejected, "only in the diff's context menu")
        d.act("diff.text.contextMenu").act("diff.expandWholeFile")
        self.assertEqual((d.stack, d.world.calls), (["ChangesView"], ["Op.LoadDiff"]))
        self.assertFalse(d.can("diff.expand"))

    def test_context_menu_params_reach_the_confirmation_and_operation(self):
        d = Driver()
        d.act("changes.file.contextMenu", path="notes.txt")
        self.assertEqual((d.stack, d.shown.params), (["ChangesView", "ChangedFileContextMenu"], {"path": "notes.txt"}))
        d.act("changes.file.discard")
        self.assertEqual(d.stack, ["ChangesView", "ConfirmDiscardChangesDialog"], "the dialog replaced the menu")
        self.assertEqual(d.shown.params, {"path": "notes.txt"})
        d.act("dialog.submit")
        self.assertEqual(d.world.call_log[-1].params, {"path": "notes.txt"})
        self.assertEqual(d.stack, ["ChangesView"])

    def test_commit_rules(self):
        d = Driver()
        self.assertFalse(d.can("commit.submit"), "summary is required")
        d.edit("CommitMessageForm", summary="   ")
        self.assertFalse(d.can("commit.submit"), "whitespace is not a summary")
        d.edit("CommitMessageForm", summary="x" * 60)
        self.assertTrue(d.can("commit.submit"))
        self.assertIn("summary", d.world.state["forms"]["CommitMessageForm"]["hints"], "length warning")
        d.act("changes.includeAll.toggle")
        self.assertFalse(d.can("commit.submit") or d.can("commit.message.generate"))
        d.act("commitOptions.open").act("commitOptions.toggle", option="allowEmpty")
        self.assertTrue(d.can("commit.submit"))
        d.act("commit.submit")
        self.assertEqual(d.world.calls, ["Op.Commit"])
        self.assertTrue(d.can("commit.undo"))
        self.assertEqual(d.world.form_values("CommitMessageForm")["summary"], "", "form cleared after commit")

    def test_commit_with_hidden_changes_asks_first(self):
        d = Driver().edit("CommitMessageForm", summary="Partial")
        self.assertEqual(d.act("commit.submit", hasChangesHiddenByFilter=True).view, "ConfirmCommitFilteredChangesDialog")
        d.act("dialog.submit")
        self.assertEqual((d.world.calls, d.stack), (["Op.Commit"], ["ChangesView"]))

    def test_amend_pushed_commit(self):
        d = Driver()
        d.world.set("selection.commitPushed", True)
        d.act("view.history").act("commit.contextMenu", sha="4e99f16")
        self.assertEqual(d.view, "CommitContextMenu")
        self.assertEqual(d.act("commit.amend").view, "AmendRequiresForcePushDialog")
        self.assertEqual(d.act("dialog.submit").stack, ["ChangesView"])
        self.assertEqual(d.world.form_values("CommitMessageForm")["summary"], "Previous commit message")
        d.act("commit.submit")
        self.assertEqual(d.world.calls, ["Op.AmendCommit"])

    def test_stash_and_restore(self):
        d = Driver()
        self.assertFalse(d.can("stash.show"))
        d.act("changes.stashAll")
        self.assertEqual(d.act("stash.show").view, "StashView")
        self.assertTrue(d.act("stash.show").rejected, "already there")
        self.assertEqual(d.act("stash.restore").stack, ["ChangesView"])


class Remote(unittest.TestCase):
    def test_commit_then_toolbar_pushes_then_fetches(self):
        d = Driver().commit()
        self.assertEqual(d.act("remote.primary").world.calls, ["Op.Push"])
        self.assertEqual(d.act("remote.primary").world.calls, ["Op.Fetch"])

    def test_remote_actions_follow_remote_status(self):
        d = Driver()
        names = ("remote.fetch", "remote.push", "remote.pull", "remote.forcePush")
        self.assertEqual([d.can(a) for a in names], [True, False, False, False])
        d.world.set("repo.remoteStatus", "diverged")
        self.assertEqual([d.can(a) for a in names], [True, False, True, True])
        d.world.set("repo.remoteStatus", "busy")
        self.assertFalse(d.can("remote.primary") or d.can("remote.fetch"))

    def test_push_rejected_offers_fetch(self):
        d = Driver()
        d.world.set("repo.remoteStatus", "ahead")
        d.world.fail_next("Op.Push", "Git.PushRejected", "newer commits")
        self.assertEqual(d.act("remote.push").stack, ["ChangesView", "PushRejectedDialog"])
        self.assertEqual(d.shown.error, {"name": "Git.PushRejected", "cause": "newer commits"})
        self.assertEqual(d.act("dialog.submit").stack, ["ChangesView"])
        self.assertEqual(d.world.calls, ["Op.Fetch"])
        self.assertIsNone(d.shown.error)

    def test_force_push_respects_prompt_setting(self):
        d = Driver()
        d.world.set("repo.remoteStatus", "diverged")
        self.assertEqual(d.act("remote.forcePush").view, "ConfirmForcePushDialog")
        self.assertEqual(d.act("dialog.submit").world.calls, ["Op.ForcePush"])
        d.world.set("settings.prompts.forcePushing", False)
        d.world.set("repo.remoteStatus", "diverged")
        self.assertEqual(d.act("remote.forcePush").world.calls, ["Op.ForcePush"])

    def test_errors(self):
        d = Driver()
        d.world.fail_next("Op.Fetch", "Git.Network", "offline")
        self.assertEqual(d.act("remote.fetch").view, "ErrorDialog")
        self.assertEqual(d.act("dialog.submit").view, "ChangesView")
        d.world.fail_next("Op.Fetch", "Auth.Required")
        self.assertEqual(d.act("remote.fetch").view, "SignInDialog")
        self.assertEqual(d.act("dialog.cancel").view, "ChangesView")


class Branches(unittest.TestCase):
    def test_checkout_with_changes(self):
        d = Driver()
        d.act("branchList.toggle")
        self.assertEqual(d.stack, ["ChangesView", "BranchListFoldout"])
        self.assertEqual(d.act("branch.checkout", branch="feature-x").stack, ["ChangesView", "SwitchBranchDialog"])
        self.assertIn("missing 'changes'", d.act("dialog.submit").ev.reason)
        d.act("dialog.submit", changes="leave")
        self.assertEqual((d.stack, d.world.calls), (["ChangesView"], ["Op.StashAndCheckout"]))
        self.assertEqual(d.world.current_branch, "feature-x", "the branch from the foldout reached the operation")
        d.act("branchList.toggle").act("branch.checkout", branch="main")
        self.assertEqual((d.stack, d.world.calls), (["ChangesView"], ["Op.CheckoutBranch"]))

    def test_create_branch_form_and_cmd_p_publish(self):
        d = Driver().act("branch.new.open")
        self.assertFalse(d.can("dialog.submit"))
        form = d.world.edit_form("CreateBranchDialog", name="feature x")
        self.assertEqual(form["errors"], {"name": "A branch named feature-x already exists"}, "checked after sanitizing")
        form = d.world.edit_form("CreateBranchDialog", name="feature y")
        self.assertEqual((form["valid"], form["hints"]), (True, {"name": "Will be created as feature-y"}))
        d.act("dialog.submit")
        self.assertEqual(d.stack, ["ChangesView", "SwitchBranchDialog"], "the create dialog was replaced")
        d.act("dialog.submit", changes="bring")
        self.assertEqual((d.stack, d.world.current_branch), (["ChangesView"], "feature-y"))
        self.assertTrue(d.can("remote.push") and d.can("branch.publish"))
        self.assertFalse(d.can("pullRequest.preview"))
        self.assertEqual(d.act("remote.push").world.calls, ["Op.PublishBranch"])
        self.assertTrue(d.can("pullRequest.preview"))

    def test_dialog_reopened_starts_fresh(self):
        d = Driver().act("branch.new.open").edit("CreateBranchDialog", name="abandoned")
        d.act("dialog.cancel")
        self.assertNotIn("CreateBranchDialog", d.world.state["forms"], "closed dialogs have no form")
        d.act("branch.new.open")
        self.assertEqual(d.world.form_values("CreateBranchDialog")["name"], "")

    def test_world_changing_behind_an_open_dialog_is_caught_at_submit(self):
        d = Driver().act("branch.new.open").edit("CreateBranchDialog", name="hotfix")
        d.world.branches.add("hotfix")  # created in a terminal while the dialog is open
        d.act("dialog.submit")
        self.assertEqual(d.stack, ["ChangesView", "CreateBranchDialog"], "back in the dialog")
        self.assertEqual(d.shown.error, {"name": "Form.Invalid", "cause": "A branch named hotfix already exists"})
        self.assertEqual(d.world.form_values("CreateBranchDialog")["name"], "hotfix", "input kept")
        d.edit("CreateBranchDialog", name="hotfix-2").act("dialog.submit").act("dialog.submit", changes="bring")
        self.assertEqual(d.stack, ["ChangesView"])
        self.assertIsNone(d.shown.error)

    def test_squash_merge_opens_the_merge_dialog_with_a_strategy(self):
        d = Driver().act("branch.squashMerge.open")
        self.assertEqual((d.view, d.shown.params), ("MergeDialog", {"strategy": "squash"}))
        self.assertEqual(d.world.form_values("MergeDialog")["strategy"], "squash", "params prefill the form")


class Conflicts(unittest.TestCase):
    def test_conflicts_dialog_replaces_the_merge_dialog_and_gates_continue(self):
        d = Driver()
        self.assertFalse(d.can("conflicts.view"))
        d.act("branch.merge.open")
        self.assertFalse(d.can("dialog.submit"), "no branch chosen")
        d.edit("MergeDialog", branch="main")
        self.assertFalse(d.can("dialog.submit"), "cannot merge main into itself")
        d.edit("MergeDialog", branch="feature-x")
        d.world.fail_next("Op.Merge", "Git.MergeConflict")
        d.act("dialog.submit")
        self.assertEqual(d.stack, ["ChangesView", "ConflictsDialog"])
        self.assertFalse(d.can("operation.continue"))
        d.act("dialog.cancel")
        self.assertTrue(d.can("conflicts.view"), "banner offers to reopen")
        d.act("conflicts.view").act("conflict.useOurs", path="app.js")
        self.assertTrue(d.can("operation.continue"))
        d.act("conflict.undo", path="app.js")
        self.assertTrue(d.act("operation.continue").rejected)
        d.act("conflict.useTheirs", path="app.js").act("operation.continue")
        self.assertEqual((d.stack, d.world.calls), (["ChangesView"], ["Op.ContinueOperation"]))

    def test_abort_closes_both_dialogs_and_cancel_keeps_the_conflicts_dialog(self):
        d = Driver()
        d.world.fail_next("Op.Merge", "Git.MergeConflict")
        d.merge().act("operation.abort")
        self.assertEqual(d.stack, ["ChangesView", "ConflictsDialog", "ConfirmAbortOperationDialog"])
        self.assertEqual(d.act("dialog.cancel").view, "ConflictsDialog")
        d.act("operation.abort").act("dialog.submit")
        self.assertEqual(d.stack, ["ChangesView"])


class Navigation(unittest.TestCase):
    def test_dialogs_return_to_the_view_they_came_from(self):
        d = Driver()
        self.assertEqual(d.act("view.history").stack, ["HistoryView"])
        self.assertEqual(d.act("app.settings.open").stack, ["HistoryView", "AppSettingsDialog"])
        self.assertEqual(d.act("dialog.cancel").view, "HistoryView")
        self.assertTrue(d.act("view.history").rejected, "already there")

    def test_settings_link_keeps_the_dialog_open(self):
        d = Driver().act("app.settings.open").act("git.config.edit")
        self.assertEqual((d.view, d.world.calls), ("AppSettingsDialog", ["Op.OpenExternal"]))

    def test_menu_over_foldout(self):
        d = Driver().act("repositoryList.toggle").act("repository.contextMenu", repository="ffmpeg")
        self.assertEqual(d.stack, ["ChangesView", "RepositoryListFoldout", "RepositoryContextMenu"])
        d.act("repository.copyName")
        self.assertEqual(d.stack, ["ChangesView", "RepositoryListFoldout"], "the menu closed, the foldout stays")
        self.assertEqual(d.world.call_log[-1].params, {"repository": "ffmpeg"})

    def test_commit_context_menu_items(self):
        d = Driver().act("view.history").act("commit.contextMenu", sha="abc")
        names = ("commit.amend", "commit.reset", "commit.checkout", "tag.delete")
        self.assertEqual([d.can(a) for a in names], [True, True, False, False])
        d.world.state["selection"].update(commitIsHead=False, commitPushed=True, commitHasTag=True)
        self.assertEqual([d.can(a) for a in names], [False, False, True, True])

    def test_removing_last_repository_shows_blank_slate(self):
        d = Driver()
        self.assertEqual(d.act("repository.remove.open").view, "RemoveRepositoryDialog")
        self.assertEqual(d.act("dialog.submit", moveToTrash=False).stack, ["NoRepositoriesView"])

    def test_unknown_action_is_rejected(self):
        d = Driver()
        self.assertTrue(d.act("no.such.action").rejected)
        self.assertEqual(d.view, "ChangesView")

    def test_quit(self):
        self.assertIsInstance(Driver().act("app.quit").ev, Finished)


if __name__ == "__main__":
    unittest.main()
