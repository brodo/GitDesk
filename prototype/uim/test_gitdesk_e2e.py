"""End-to-end scenarios: pure runtime + GitDesk app core + fake executors, driven through a Host.

These check that the pieces fit together (the fake git answers what the core asks). Behaviour of
the core alone is tested in test_gitdesk_app.py, without any executor.
"""

import unittest

from fake_executors import MACHINE_PATH, FakeGit, FakeShell, gitdesk_host
from uim import Finished, Machine, Rejected, Shown

MACHINE = Machine.load(MACHINE_PATH)


class Driver:
    def __init__(self, git=None):
        self.git, self.shell = git or FakeGit(), FakeShell()
        self.host = gitdesk_host(self.git, self.shell, machine=MACHINE)
        self.rt, self.app = self.host.runtime, self.host.runtime.app
        self.ev = self.host.start()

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

    @property
    def ops(self):
        return [r.op for _, r in self.host.log[self._mark:]]

    def can(self, action):
        return self.rt.is_available(action)

    def act(self, action, **payload):
        self._mark = len(self.host.log)
        self.ev = self.host.send(action, payload)
        return self

    def edit(self, form, **values):
        """A field edit sent to the core's view model; not a machine action."""
        self.ev = self.host.edit(form, values)
        assert isinstance(self.ev, Shown), self.ev
        return self

    def watcher(self, **repo_changes):
        """Something changed on disk or on the remote; the file watcher reports a fresh status."""
        for k, v in repo_changes.items():
            setattr(self.git.repo, k, v)
        self.ev = self.host.notify("status", self.git.status())
        return self

    def form(self, name):
        return self.app.m["forms"].get(name)

    _mark = 0


class Startup(unittest.TestCase):
    def test_machine_loads(self):
        self.assertGreater(len(MACHINE.views), 50)

    def test_a_failed_start_can_be_retried(self):
        git = FakeGit()
        git.fail_next("Op.LoadAppState", "Io.Unreadable", "settings.json: permission denied")
        git.fail_next("Op.LoadAppState", "Io.Unreadable", "settings.json: permission denied")
        d = Driver(git)
        self.assertEqual((d.stack, d.shown.error["cause"]), (["StartErrorView"], "settings.json: permission denied"))
        self.assertEqual(sorted(d.shown.actions), ["app.quit", "start.retry"])
        self.assertEqual(d.act("start.retry").stack, ["StartErrorView"], "it failed again")
        self.assertEqual((d.act("start.retry").stack, d.shown.error), (["ChangesView"], None))
        self.assertEqual(d.app.status["repository"], d.git.current)

    def test_first_run_onboarding_then_create_repository(self):
        d = Driver(FakeGit(welcome_completed=False, repositories=()))
        self.assertEqual(d.view, "WelcomeFlow")
        self.assertEqual(d.act("welcome.skip").view, "WelcomeConfigureGit")
        self.assertTrue(d.can("dialog.submit"), "identity is prefilled from git config")
        d.edit("WelcomeConfigureGit", email="not-an-email")
        self.assertFalse(d.can("dialog.submit"))
        d.edit("WelcomeConfigureGit", email="ada@example.com")
        self.assertEqual(d.act("dialog.submit").view, "NoRepositoriesView")
        d.act("repository.create.open")
        self.assertTrue(d.act("dialog.submit").rejected, "name is required")
        d.edit("CreateRepositoryDialog", name="scratch").act("dialog.submit")
        self.assertEqual((d.stack, d.ops), (["ChangesView"], ["Op.CreateRepository"]))
        self.assertTrue(d.can("repository.publish.open"), "a new repository is local only")

    def test_enterprise_sign_in_during_onboarding(self):
        d = Driver(FakeGit(welcome_completed=False))
        self.assertEqual(d.act("welcome.signInEnterprise").stack, ["WelcomeFlow", "SignInDialog"])
        d.edit("SignInDialog", enterprise=True, host="ghe.example.com").act("dialog.submit")
        self.assertEqual(d.stack, ["WelcomeConfigureGit"])
        self.assertEqual(d.app.m["account"]["host"], "ghe.example.com")


class ChangesAndCommits(unittest.TestCase):
    def test_commit_only_included_files(self):
        d = Driver()
        d.act("changes.file.toggleInclude", path="notes.txt")
        self.assertEqual(d.ops, [], "excluding is pure core work")
        d.edit("CommitMessageForm", summary="Update app.js").act("commit.submit")
        self.assertEqual(d.ops, ["Op.Commit"])
        self.assertEqual([c["path"] for c in d.git.repo.changes], ["notes.txt"])
        self.assertEqual(d.git.repo.commits[0]["summary"], "Update app.js")
        self.assertTrue(d.can("commit.undo"))

    def test_undo_restores_files_and_message(self):
        d = Driver().edit("CommitMessageForm", summary="Oops").act("commit.submit")
        d.act("commit.undo")
        self.assertEqual(d.view, "ConfirmUndoCommitDialog")
        d.act("dialog.submit")
        self.assertEqual(d.form("CommitMessageForm")["values"]["summary"], "Oops")
        self.assertEqual(len(d.shown.view_model["files"]), 2)

    def test_context_menu_discard(self):
        d = Driver().act("changes.file.contextMenu", path="notes.txt").act("changes.file.discard")
        self.assertEqual(d.stack, ["ChangesView", "ConfirmDiscardChangesDialog"])
        d.act("dialog.submit")
        self.assertEqual([c["path"] for c in d.git.repo.changes], ["app.js"])

    def test_amend_pushed_commit_needs_force_push(self):
        d = Driver().act("view.history")
        head = d.shown.view_model["commits"]["items"][0]["sha"]
        d.act("commit.contextMenu", sha=head)
        self.assertEqual(d.act("commit.amend").view, "AmendRequiresForcePushDialog")
        d.act("dialog.submit")
        self.assertEqual(d.form("CommitMessageForm")["values"]["summary"], "Add app.js", "prefilled from HEAD")
        d.edit("CommitMessageForm", summary="Add app.js properly").act("commit.submit")
        self.assertEqual(d.ops, ["Op.AmendCommit"])
        self.assertTrue(d.can("remote.forcePush"))

    def test_stash_and_restore(self):
        d = Driver()
        self.assertFalse(d.can("stash.show"))
        d.act("changes.stashAll").act("stash.show")
        self.assertEqual(d.view, "StashView")
        d.act("stash.restore")
        self.assertEqual((d.stack, len(d.git.repo.changes)), (["ChangesView"], 2))

    def test_the_stash_view_closes_when_the_stash_is_gone(self):
        d = Driver().act("changes.stashAll").act("stash.show")
        d.watcher(stash=[])  # `git stash drop` in a terminal
        self.assertEqual(d.stack, ["ChangesView"])
        d = Driver().act("changes.stashAll").act("stash.show").act("stash.discard")
        self.assertEqual(len(d.stack), 2, "the prompt is open")
        d.watcher(stash=[])
        self.assertEqual(d.stack[0], "StashView", "the prompt stays; the view under it is checked when it shows")
        d.act("dialog.cancel")
        self.assertEqual(d.stack, ["ChangesView"])


class Remote(unittest.TestCase):
    def test_push_rejected_fetch_pull_push(self):
        d = Driver().edit("CommitMessageForm", summary="Mine").act("commit.submit")
        d.git.repo.remote_ahead = 1  # someone else pushed; we have not fetched
        d.act("remote.push")
        self.assertEqual(d.stack, ["ChangesView", "PushRejectedDialog"])
        d.act("dialog.submit")
        self.assertEqual((d.ops, d.app.state()["repo"]["remoteStatus"]), (["Op.Fetch"], "diverged"))
        d.act("remote.pull").act("remote.push")
        self.assertEqual(d.app.state()["repo"]["remoteStatus"], "upToDate")

    def test_force_push_respects_prompt_setting(self):
        d = Driver().watcher(ahead=1, behind=1)
        self.assertEqual(d.act("remote.forcePush").view, "ConfirmForcePushDialog")
        self.assertEqual(d.act("dialog.submit").ops, ["Op.ForcePush"])
        d.app.m["settings"]["prompts"]["forcePushing"] = False
        d.watcher(ahead=1, behind=1)
        self.assertEqual(d.act("remote.forcePush").ops, ["Op.ForcePush"])

    def test_errors_route_to_dialogs(self):
        d = Driver()
        d.git.fail_next("Op.Fetch", "Git.Network", "offline")
        self.assertEqual(d.act("remote.fetch").view, "ErrorDialog")
        self.assertEqual(d.act("dialog.submit").view, "ChangesView")
        d.git.fail_next("Op.Fetch", "Auth.Required")
        self.assertEqual(d.act("remote.fetch").view, "SignInDialog")


class Branches(unittest.TestCase):
    def test_checkout_with_changes_leaves_them_stashed(self):
        d = Driver().act("branchList.toggle")
        self.assertEqual([b["name"] for b in d.shown.view_model["branches"]], ["main", "feature-x"])
        self.assertEqual(d.act("branch.checkout", branch="feature-x").stack, ["ChangesView", "SwitchBranchDialog"])
        d.act("dialog.submit", changes="leave")
        self.assertEqual((d.stack, d.ops), (["ChangesView"], ["Op.StashAndCheckout"]))
        self.assertEqual((d.git.repo.branch, d.git.repo.changes), ("feature-x", []))
        self.assertTrue(d.can("stash.show"))

    def test_create_branch_and_publish_with_cmd_p(self):
        d = Driver().act("branch.new.open")
        d.edit("CreateBranchDialog", name="feature x")
        self.assertEqual(d.form("CreateBranchDialog")["errors"], {"name": "A branch named feature-x already exists"})
        d.edit("CreateBranchDialog", name="feature y").act("dialog.submit")
        self.assertEqual(d.stack, ["ChangesView", "SwitchBranchDialog"], "the create dialog was replaced")
        d.act("dialog.submit", changes="bring")
        self.assertEqual((d.git.repo.branch, len(d.git.repo.changes)), ("feature-y", 2))
        self.assertTrue(d.can("remote.push") and not d.can("pullRequest.preview"))
        self.assertEqual(d.act("remote.push").ops, ["Op.PublishBranch"])
        self.assertTrue(d.can("pullRequest.preview"))

    def test_squash_merge_dialog_gets_its_strategy(self):
        d = Driver().act("branch.squashMerge.open")
        self.assertEqual(d.form("MergeDialog")["values"]["strategy"], "squash")


class Conflicts(unittest.TestCase):
    def test_conflict_resolve_continue(self):
        d = Driver().act("branch.merge.open").edit("MergeDialog", branch="feature-x")
        d.git.fail_next("Op.Merge", "Git.MergeConflict")
        d.act("dialog.submit")
        self.assertEqual(d.stack, ["ChangesView", "ConflictsDialog"])
        self.assertFalse(d.can("operation.continue"))
        d.act("dialog.cancel")
        self.assertEqual(d.shown.view_model["banner"], {"operation": "merge", "conflicts": 1})
        d.act("conflicts.view").act("conflict.useOurs", path="app.js")
        self.assertTrue(d.can("operation.continue"))
        d.act("conflict.undo", path="app.js")
        self.assertTrue(d.act("operation.continue").rejected)
        d.act("conflict.useTheirs", path="app.js").act("operation.continue")
        self.assertEqual((d.stack, d.ops), (["ChangesView"], ["Op.ContinueOperation"]))
        self.assertIsNone(d.git.repo.operation)

    def test_abort(self):
        d = Driver().act("branch.merge.open").edit("MergeDialog", branch="feature-x")
        d.git.fail_next("Op.Merge", "Git.MergeConflict")
        d.act("dialog.submit").act("operation.abort")
        self.assertEqual(d.act("dialog.cancel").view, "ConflictsDialog")
        d.act("operation.abort").act("dialog.submit")
        self.assertEqual((d.stack, d.git.repo.operation), (["ChangesView"], None))


class ShellEffects(unittest.TestCase):
    def test_copy_and_open_go_to_the_shell(self):
        d = Driver().act("repositoryList.toggle").act("repository.contextMenu", repository="~/Documents/GitHub/gitdesk-ux-test")
        d.act("repository.copyName")
        self.assertEqual((d.shell.clipboard, d.stack), ("gitdesk-ux-test", ["ChangesView", "RepositoryListFoldout"]))
        d.act("repository.contextMenu", repository="~/Documents/GitHub/gitdesk-ux-test").act("repository.copyPath")
        self.assertEqual(d.shell.clipboard, "~/Documents/GitHub/gitdesk-ux-test")
        d.act("dismiss").act("app.settings.open").act("git.config.edit")
        self.assertEqual((d.view, d.shell.opened[-1]["what"]), ("AppSettingsDialog", "git.config.edit"))
        self.assertEqual([name for name, _ in d.host.log if name == "shell"], ["shell"] * 3)


class Navigation(unittest.TestCase):
    def test_dialogs_return_to_where_they_came_from(self):
        d = Driver()
        self.assertEqual(d.act("view.history").stack, ["HistoryView"])
        self.assertEqual(d.act("app.settings.open").act("dialog.cancel").view, "HistoryView")
        self.assertTrue(d.act("view.history").rejected, "already there")

    def test_removing_last_repository_shows_blank_slate(self):
        d = Driver().act("repository.remove.open")
        self.assertEqual(d.act("dialog.submit", moveToTrash=False).stack, ["NoRepositoriesView"])

    def requests(self, d, op):
        return [r.payload for r in d.git.requests if r.op == op]

    def test_a_context_menus_branch_does_not_follow_the_user_to_another_view(self):
        d = Driver().act("branchList.toggle").act("branch.contextMenu", branch="feature-x").act("view.history")
        self.assertEqual(d.shown.params, {})
        d.act("branch.rename.open").edit("RenameBranchDialog", name="trunk").act("dialog.submit")
        self.assertEqual(self.requests(d, "Op.RenameBranch"), [{"from": "main", "to": "trunk"}])
        d = Driver().act("branchList.toggle").act("branch.contextMenu", branch="feature-x")
        d.act("branch.delete.open").act("dialog.submit")
        self.assertEqual(self.requests(d, "Op.DeleteBranch"), [{"branch": "feature-x", "deleteRemote": False}])

    def test_the_default_branch_cannot_be_deleted(self):
        d = Driver()
        self.assertFalse(d.can("branch.delete.open"), "main is checked out")
        d.act("branchList.toggle").act("branch.contextMenu", branch="feature-x")
        self.assertTrue(d.can("branch.delete.open"), "the menu is about feature-x")
        d.act("dismiss").act("branch.contextMenu", branch="main")
        self.assertFalse(d.can("branch.delete.open"))
        d.act("dismiss").act("dismiss")
        d.git.repo.branch = "feature-x"
        d.watcher()
        self.assertTrue(d.can("branch.delete.open"))
        d.act("branchList.toggle").act("branch.contextMenu", branch="main")
        self.assertFalse(d.can("branch.delete.open"), "the menu's branch counts, not the current one")

    def test_a_checked_out_commit_is_not_the_base_of_later_branches(self):
        d = Driver().act("view.history")
        old = d.git.repo.commits[1]["sha"]
        d.act("commit.contextMenu", sha=old).act("commit.checkout").act("dialog.submit")
        self.assertEqual((d.view, d.shown.params, self.requests(d, "Op.CheckoutCommit")), ("ChangesView", {}, [{"sha": old}]))
        d.act("branch.new.open").edit("CreateBranchDialog", name="topic").act("dialog.submit")
        self.assertEqual(self.requests(d, "Op.CreateBranch"), [{"name": "topic", "from": None}])
        d = Driver().act("view.history").act("commit.contextMenu", sha=old).act("commit.createBranch")
        d.edit("CreateBranchDialog", name="topic").act("dialog.submit")
        self.assertEqual(self.requests(d, "Op.CreateBranch"), [{"name": "topic", "from": old}])

    def test_new_branch_in_the_cherry_pick_dialog_starts_from_head(self):
        d = Driver().act("view.history")
        d.act("commit.contextMenu", sha=d.git.repo.commits[1]["sha"]).act("commit.cherryPick")
        d.act("branch.new.open").edit("CreateBranchDialog", name="topic").act("dialog.submit")
        self.assertEqual(self.requests(d, "Op.CreateBranch"), [{"name": "topic", "from": None}])

    def test_a_created_branch_is_forgotten_when_its_checkout_is_cancelled(self):
        d = Driver().act("branch.new.open").edit("CreateBranchDialog", name="topic").act("dialog.submit")
        self.assertEqual(d.view, "SwitchBranchDialog")
        d.act("dialog.cancel")
        self.assertEqual(d.git.repo.branch, "main")
        d.act("branch.copyName")
        self.assertEqual(d.shell.clipboard, "main")
        d = Driver().act("branch.new.open").edit("CreateBranchDialog", name="topic").act("dialog.submit")
        d.act("dialog.submit", changes="leave")
        self.assertEqual((d.git.repo.branch, d.app.m["createdBranch"]), ("topic", None))

    def test_discard_all_discards_all_after_a_file_menu(self):
        d = Driver().act("view.history").act("commitFile.contextMenu", path="app.js").act("view.changes")
        d.act("changes.discardAll").act("dialog.submit")
        self.assertEqual((self.requests(d, "Op.DiscardChanges"), d.git.repo.changes), ([{"all": True}], []))

    def test_actions_on_a_commit_or_file_need_one(self):
        d = Driver()
        for action in ("commit.copySha", "file.copyPath", "file.reveal"):
            self.assertFalse(d.can(action), action)
        d.act("changes.file.contextMenu", path="app.js")
        self.assertTrue(d.can("file.copyPath") and d.can("file.reveal") and not d.can("commit.copySha"))
        d.act("file.copyPath")
        self.assertEqual(d.shell.clipboard, "app.js")
        d.act("view.history").act("commit.contextMenu", sha=d.git.repo.commits[0]["sha"]).act("commit.copySha")
        self.assertEqual(d.shell.clipboard, d.git.repo.commits[0]["sha"])

    def test_unknown_action_is_rejected_and_quit(self):
        d = Driver()
        self.assertTrue(d.act("no.such.action").rejected)
        self.assertIsInstance(d.act("app.quit").ev, Finished)


if __name__ == "__main__":
    unittest.main()
