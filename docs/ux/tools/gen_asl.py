"""Generates docs/ux/gitdesk-ui.asl.json (Amazon States Language) for the GitDesk UI.

Usage:  python3 docs/ux/tools/gen_asl.py [--stdout]

Writes ../gitdesk-ui.asl.json next to the catalog, then runs validate_asl.py on it.
Names and conventions: docs/ux/ui-catalog.md. Edit this file, never the JSON.
"""
import json
import pathlib
import subprocess
import sys

S = {}
MAIN_VIEWS = {"Main.Changes": "ChangesView", "Main.History": "HistoryView", "Main.Stash": "StashView"}
GENERIC_CATCH = {"ErrorEquals": ["States.ALL"], "ResultPath": "$.error", "Next": "ErrorDialog"}


def _add(name, state):
    assert name not in S, f"duplicate state {name}"
    S[name] = state


def view(name, comment, routes, default=None):
    """A UI surface: Task that resolves when the user acts, then a Choice on $.ui.action."""
    _add(name, {
        "Type": "Task",
        "Comment": comment,
        "Resource": f"gitdesk:ui/{MAIN_VIEWS.get(name, name)}",
        "ResultPath": "$.ui",
        "Next": f"{name}.Route",
    })
    _add(f"{name}.Route", {
        "Type": "Choice",
        "Choices": [{"Variable": "$.ui.action", "StringEquals": a,
                     "Next": form_guarded(name, n) if a == "dialog.submit" and name in FORMS else guarded(a, n)}
                    for a, n in routes],
        "Default": default or name,
    })


def dialog(name, comment, submit, extra=(), cancel="Main.Return"):
    view(name, comment, [("dialog.submit", submit), ("dialog.cancel", cancel), *extra])


def op(name, comment, nxt, catches=()):
    assert name.startswith("Op.")
    if name in FORM_OPS:
        catches = [("Form.Invalid", FORM_OPS[name]), *catches]
    _add(name, {
        "Type": "Task",
        "Comment": comment,
        "Resource": f"gitdesk:op/{name[3:]}",
        "ResultPath": "$.result",
        "Next": nxt,
        "Catch": [{"ErrorEquals": [e], "ResultPath": "$.error", "Next": n} for e, n in catches] + [GENERIC_CATCH],
    })


def nav(name, value, nxt):
    _add(name, {"Type": "Pass", "Comment": "Arriving at a main view: forget any handled error.",
                "Result": None, "ResultPath": "$.error", "Next": f"{name}.View"})
    _add(f"{name}.View", {"Type": "Pass", "Comment": f"Remember '{value}' as the active sidebar view.",
                          "Result": value, "ResultPath": "$.nav.view", "Next": nxt})


def prompt(name, key, dialog_state, op_state):
    _add(name, {
        "Type": "Choice",
        "Comment": f"Settings › Prompts › {key}: confirm first, or run straight away.",
        "Choices": [{"Variable": f"$.settings.prompts.{key}", "BooleanEquals": True, "Next": dialog_state}],
        "Default": op_state,
    })


def choice(name, comment, rules, default):
    _add(name, {"Type": "Choice", "Comment": comment, "Choices": rules, "Default": default})


def eq(var, value, nxt):
    key = "BooleanEquals" if isinstance(value, bool) else "StringEquals"
    return {"Variable": var, key: value, "Next": nxt}


# ───────────────────────── Availability guards ─────────────────────────
# An action listed here only runs when its rule holds. Otherwise it goes to Action.Disabled
# (or the given fallback). Runtimes find out whether an action is available by dry-running
# the side-effect-free states (Choice/Pass): an action is disabled if it reaches Action.Disabled
# or comes straight back to the view it started from. Shells use the same check to grey out widgets.

def is_(var, value):
    key = "BooleanEquals" if isinstance(value, bool) else "StringEquals"
    return {"Variable": var, key: value}


def any_(*rules):
    return {"Or": list(rules)}


def all_(*rules):
    return {"And": list(rules)}


def not_(rule):
    return {"Not": rule}


def status(*values):
    return any_(*[is_("$.repo.remoteStatus", v) for v in values]) if len(values) > 1 else is_("$.repo.remoteStatus", values[0])


HAS_CHANGES = is_("$.repo.hasChanges", True)
DIFF_SHOWN = is_("$.selection.diffShown", True)
COMPARING = is_("$.history.comparing", True)
GUARDS = {  # action → (rule, fallback when the rule fails)
    **{a: (HAS_CHANGES, None) for a in [
        "changes.file.select", "changes.file.toggleInclude", "changes.includeAll.toggle",
        "changes.file.contextMenu", "changesFilter.open", "changes.discardAll", "changes.stashAll"]},
    **{a: (DIFF_SHOWN, None) for a in [
        "diff.line.toggleInclude", "diff.hunk.toggleInclude", "diff.gutter.contextMenu",
        "diff.text.contextMenu", "diffSettings.open"]},
    "diff.expand": (is_("$.selection.diffCanExpand", True), None),
    "diff.expandWholeFile": (is_("$.selection.diffCanExpand", True), None),
    "commit.message.generate": (is_("$.repo.hasIncludedChanges", True), None),
    "commit.submit": (any_(is_("$.repo.amending", True), is_("$.repo.hasIncludedChanges", True),
                           is_("$.repo.allowEmptyCommit", True)), None, "CommitMessageForm"),
    "commit.undo": (is_("$.repo.canUndoCommit", True), None),
    "amend.stop": (is_("$.repo.amending", True), None),
    "stash.show": (is_("$.repo.hasStash", True), None),
    **{a: (COMPARING, None) for a in [
        "compare.clear", "compare.tab.behind", "compare.tab.ahead", "compare.merge", "mergeStrategyMenu.open"]},
    "remote.pull": (status("behind", "diverged"), None),
    "remote.forcePush": (status("diverged"), None),
    "remote.fetch": (not_(status("unpublishedRepository", "busy")), None),
    "branch.publish": (status("unpublishedBranch"), None),
    "repository.publish.open": (status("unpublishedRepository"), None),
    "conflicts.view": (not_({"Variable": "$.repo.operation", "IsNull": True}), None),
    "pullRequest.preview": (all_(is_("$.repo.branchPublished", True), is_("$.repo.branchIsDefault", False)), None),
    "pullRequest.create": (all_(is_("$.repo.branchPublished", True), is_("$.repo.branchIsDefault", False)), None),
    "branch.compareOnGitHub": (is_("$.repo.branchPublished", True), None),
    "branch.viewOnGitHub": (is_("$.repo.branchPublished", True), None),
    "branch.updateFromDefault": (is_("$.repo.branchIsDefault", False), None),
    "repository.viewOnGitHub": (is_("$.repo.hasGitHubRemote", True), None),
    "issue.create": (is_("$.repo.hasGitHubRemote", True), None),
    "commit.viewOnGitHub": (is_("$.selection.commitPushed", True), None),
    "commit.amend": (is_("$.selection.commitIsHead", True), None),
    "commit.reset": (is_("$.selection.commitPushed", False), None),
    "commit.checkout": (is_("$.selection.commitIsHead", False), None),
    "tag.delete": (is_("$.selection.commitHasTag", True), None),
    "commit.copyTag": (is_("$.selection.commitHasTag", True), None),
    "operation.continue": ({"Variable": "$.repo.conflictedFiles", "NumericEquals": 0}, "ConflictsDialog"),
}
_GUARD_TARGETS = {}


def guarded(action, target):
    """Route `action` through its guard, if it has one. Guards are shared by every view routing the action."""
    if action not in GUARDS:
        return target
    rule, fallback, *form = GUARDS[action]
    fallback = fallback or "Action.Disabled"
    name = f"Guard.{action}"
    if name in S:
        assert _GUARD_TARGETS[name] == target, f"{action} routed to {target} and {_GUARD_TARGETS[name]}"
        return name
    _GUARD_TARGETS[name] = target
    choices = [{**rule, "Next": target}]
    if form:
        choices = [{**form_missing(form[0]), "Next": fallback}, {**all_(form_valid(form[0]), rule), "Next": target}]
    _add(name, {"Type": "Choice", "Comment": f"Is '{action}' available right now?",
                "Choices": choices, "Default": fallback})
    return name


# ───────────────────────── Forms ─────────────────────────
# Form rules live in the core's view models, not in this machine. For every form step the core
# publishes $.forms.<FormId> = {valid, errors, hints, values}; the machine only reads `valid`.
# A missing flag counts as invalid. The operation behind a submit validates again (shell payloads
# are not trusted, and the world can change while a dialog is open). If that fails it raises
# Form.Invalid, which is caught back into the same step with $.error set.

FORMS = {  # view (step) → form id; exactly one validity flag per step
    "WelcomeConfigureGit": "WelcomeConfigureGit",
    "CreateRepositoryDialog": "CreateRepositoryDialog",
    "AddLocalRepositoryDialog": "AddLocalRepositoryDialog",
    "CloneRepositoryDialog": "CloneRepositoryDialog",
    "PublishRepositoryDialog": "PublishRepositoryDialog",
    "RepositorySettingsDialog": "RepositorySettingsDialog",
    "CreateAliasDialog": "CreateAliasDialog",
    "AddWorktreeDialog": "AddWorktreeDialog",
    "CreateBranchDialog": "CreateBranchDialog",
    "RenameBranchDialog": "RenameBranchDialog",
    "MergeDialog": "MergeDialog",
    "RebaseDialog": "RebaseDialog",
    "CreateTagDialog": "CreateTagDialog",
    "CherryPickDialog": "CherryPickDialog",
    "AppSettingsDialog": "AppSettingsDialog",
    "SignInDialog": "SignInDialog",
}
FORM_OPS = {  # operation → step it re-validates and returns to on Form.Invalid
    "Op.CompleteWelcome": "WelcomeConfigureGit",
    "Op.CreateRepository": "CreateRepositoryDialog",
    "Op.AddLocalRepository": "AddLocalRepositoryDialog",
    "Op.CloneRepository": "CloneRepositoryDialog",
    "Op.PublishRepository": "PublishRepositoryDialog",
    "Op.SaveRepositorySettings": "RepositorySettingsDialog",
    "Op.SetRepositoryAlias": "CreateAliasDialog",
    "Op.AddWorktree": "AddWorktreeDialog",
    "Op.CreateBranch": "CreateBranchDialog",
    "Op.RenameBranch": "RenameBranchDialog",
    "Op.Merge": "MergeDialog",
    "Op.Rebase": "RebaseDialog",
    "Op.CreateTag": "CreateTagDialog",
    "Op.CherryPick": "CherryPickDialog",
    "Op.SaveAppSettings": "AppSettingsDialog",
    "Op.SignIn": "SignInDialog",
    "Op.Commit": "Main.Changes",
    "Op.AmendCommit": "Main.Changes",
}


def form_valid(form):
    return is_(f"$.forms.{form}.valid", True)


def form_missing(form):
    return {"Not": {"Variable": f"$.forms.{form}.valid", "IsPresent": True}}


def form_guarded(view_name, target):
    """dialog.submit of a form step: only when the core reports the step's form as valid."""
    form = FORMS[view_name]
    name = f"Guard.{view_name}.submit"
    _add(name, {"Type": "Choice", "Comment": f"Submit only when the core reports $.forms.{form} as valid.",
                "Choices": [{**form_missing(form), "Next": view_name}, {**form_valid(form), "Next": target}],
                "Default": view_name})
    return name


CONFLICT = ("Git.MergeConflict", "ConflictsDialog")
AUTH = ("Auth.Required", "SignInDialog")
REJECTED = ("Git.PushRejected", "PushRejectedDialog")

# ───────────────────────── App start, onboarding, navigation hub ─────────────────────────
op("Op.LoadAppState", "Load accounts, repositories, settings and the last selected repository.", "App.Route")
choice("App.Route", "First run shows onboarding; otherwise go to repositories.",
       [eq("$.app.welcomeCompleted", False, "WelcomeFlow")], "App.RouteRepositories")
choice("App.RouteRepositories", "Blank slate when no repository has been added yet.",
       [eq("$.app.hasRepositories", False, "NoRepositoriesView")], "Nav.Changes")

view("WelcomeFlow", "† Onboarding: sign in to GitHub.com / Enterprise or skip.", [
    ("welcome.signIn", "Op.SignIn"),
    ("welcome.signInEnterprise", "SignInDialog"),
    ("welcome.skip", "WelcomeConfigureGit"),
])
view("WelcomeConfigureGit", "† Onboarding: configure the Git author name and email.", [
    ("dialog.submit", "Op.CompleteWelcome"),
    ("dialog.cancel", "WelcomeFlow"),
])
op("Op.CompleteWelcome", "Write git user.name/user.email and mark onboarding complete.", "App.RouteRepositories")

view("NoRepositoriesView", "† Blank slate: create, clone or add a repository.", [
    ("repository.create.open", "CreateRepositoryDialog"),
    ("repository.clone.open", "CloneRepositoryDialog"),
    ("repository.addLocal.open", "AddLocalRepositoryDialog"),
    ("app.settings.open", "AppSettingsDialog"),
    ("app.about.open", "AboutDialog"),
    ("app.quit", "Quit"),
])

nav("Nav.Changes", "changes", "Main.Changes")
nav("Nav.History", "history", "Main.History")
nav("Nav.Stash", "stash", "Main.Stash")

_add("Main.Return", {"Type": "Pass", "Comment": "Leaving a dialog, menu or operation: forget any handled error.",
                     "Result": None, "ResultPath": "$.error", "Next": "Main.ReturnRoute"})
choice("Main.ReturnRoute", "Go back to whatever the main window showed before a dialog, menu or operation.", [
    eq("$.app.welcomeCompleted", False, "WelcomeFlow"),
    eq("$.app.hasRepositories", False, "NoRepositoriesView"),
    eq("$.nav.view", "history", "Main.History"),
    eq("$.nav.view", "stash", "Main.Stash"),
], "Main.Changes")

# ───────────────────────── Main window views ─────────────────────────
view("Main.Changes", "ChangesTab active. Main pane shows NoChangesView (with SuggestionCards) or WorkingDiffView.", [
    ("changes.file.select", "Op.LoadDiff"),
    ("diff.expand", "Op.LoadDiff"),
    ("changes.file.toggleInclude", "Op.UpdatePartialSelection"),
    ("changes.includeAll.toggle", "Op.UpdatePartialSelection"),
    ("diff.line.toggleInclude", "Op.UpdatePartialSelection"),
    ("diff.hunk.toggleInclude", "Op.UpdatePartialSelection"),
    ("changes.file.contextMenu", "ChangedFileContextMenu"),
    ("changesFilter.open", "ChangesFilterPopover"),
    ("diffSettings.open", "DiffSettingsPopover"),
    ("diff.gutter.contextMenu", "DiffGutterContextMenu"),
    ("diff.text.contextMenu", "DiffTextContextMenu"),
    ("commitOptions.open", "CommitOptionsMenu"),
    ("commit.message.generate", "Prompt.OverrideCommitMessage"),
    ("commit.submit", "Commit.Route"),
    ("commit.undo", "Prompt.UndoCommit"),
    ("amend.stop", "Op.StopAmend"),
], "Global.Route")

choice("Commit.Route", "Amend mode, filtered-out changes, or a normal commit.", [
    eq("$.repo.amending", True, "Op.AmendCommit"),
    {"And": [{"Variable": "$.ui.hasChangesHiddenByFilter", "BooleanEquals": True},
             {"Variable": "$.settings.prompts.committingHiddenChanges", "BooleanEquals": True}],
     "Next": "ConfirmCommitFilteredChangesDialog"},
], "Op.Commit")

view("Main.History", "HistoryTab active. Commit list (optionally comparing to a branch) and CommitDetailsView.", [
    ("compare.branch.select", "Op.LoadCompare"),
    ("compare.clear", "Op.LoadCompare"),
    ("compare.tab.behind", "Op.LoadCompare"),
    ("compare.tab.ahead", "Op.LoadCompare"),
    ("compare.merge", "Op.Merge"),
    ("mergeStrategyMenu.open", "MergeStrategyMenu"),
    ("commit.select", "Op.LoadDiff"),
    ("commitFile.select", "Op.LoadDiff"),
    ("diff.expand", "Op.LoadDiff"),
    ("commit.contextMenu", "CommitContextMenu"),
    ("commitFile.contextMenu", "CommittedFileContextMenu"),
    ("diff.text.contextMenu", "DiffTextContextMenu"),
    ("diffSettings.open", "DiffSettingsPopover"),
    ("commit.drag", "Drag.Route"),
], "Global.Route")

choice("Drag.Route", "† Commit drag and drop: reorder within the list, squash onto a commit, cherry-pick onto a branch.", [
    eq("$.ui.dropTarget", "commitList", "Op.ReorderCommits"),
    eq("$.ui.dropTarget", "commit", "Op.SquashCommits"),
    eq("$.ui.dropTarget", "branch", "Op.CherryPick"),
], "Main.History")

view("Main.Stash", "StashView: stashed changes of the current branch.", [
    ("stashFile.select", "Op.LoadDiff"),
    ("stash.restore", "Op.RestoreStash"),
    ("stash.discard", "Prompt.DiscardStash"),
], "Global.Route")

view("ReorderMode", "† Reorder mode entered from 'Reorder Commit': drag a commit to its new position.", [
    ("commit.drag", "Op.ReorderCommits"),
    ("reorder.cancel", "Main.Return"),
], "Global.Route")

# ───────────────────────── Global routing: menu bar, toolbar, shortcuts, suggestion cards ─────────────────────────
GLOBAL = [
    ("app.settings.open", "AppSettingsDialog"),
    ("app.about.open", "AboutDialog"),
    ("app.cli.install", "Op.InstallCLI"),
    ("app.quit", "Quit"),
    ("repository.create.open", "CreateRepositoryDialog"),
    ("repository.addLocal.open", "AddLocalRepositoryDialog"),
    ("repository.clone.open", "CloneRepositoryDialog"),
    ("repository.publish.open", "PublishRepositoryDialog"),
    ("repository.remove.open", "Prompt.RemoveRepository"),
    ("repository.settings.open", "RepositorySettingsDialog"),
    ("view.changes", "Nav.Changes"),
    ("view.history", "Nav.History"),
    ("branch.compare", "Nav.History"),
    ("stash.show", "Nav.Stash"),
    ("repositoryList.toggle", "RepositoryListFoldout"),
    ("repositoryList.open", "RepositoryListFoldout"),
    ("branchList.toggle", "BranchListFoldout"),
    ("branchList.open", "BranchListFoldout"),
    ("worktreeList.toggle", "WorktreeListFoldout"),
    ("worktreeList.open", "WorktreeListFoldout"),
    ("remoteMenu.toggle", "RemoteActionMenu"),
    ("remote.primary", "RemoteAction.Route"),
    ("remote.fetch", "Op.Fetch"),
    ("remote.pull", "Op.Pull"),
    ("remote.push", "Push.Route"),
    ("remote.forcePush", "Prompt.ForcePush"),
    ("branch.publish", "Op.PublishBranch"),
    ("branch.new.open", "CreateBranchDialog"),
    ("branch.rename.open", "RenameBranchDialog"),
    ("branch.delete.open", "DeleteBranchDialog"),
    ("branch.merge.open", "MergeDialog"),
    ("branch.squashMerge.open", "MergeDialog"),
    ("branch.rebase.open", "RebaseDialog"),
    ("branch.updateFromDefault", "Op.Merge"),
    ("changes.discardAll", "ConfirmDiscardAllChangesDialog"),
    ("changes.stashAll", "Op.StashAll"),
    ("pullRequest.preview", "PreviewPullRequestDialog"),
    ("worktree.new.open", "AddWorktreeDialog"),
    ("conflicts.view", "ConflictsDialog"),
]
for a in ["repository.openInEditor", "repository.showInFinder", "repository.openInTerminal",
          "repository.viewOnGitHub", "repository.openWith", "issue.create", "branch.compareOnGitHub",
          "branch.viewOnGitHub", "pullRequest.create", "commit.viewOnGitHub", "help.open",
          "file.reveal", "file.openInEditor", "file.openDefault"]:
    GLOBAL.append((a, "Op.OpenExternal"))
for a in ["repository.copyName", "repository.copyPath", "branch.copyName", "commit.copySha",
          "commit.copyTag", "file.copyPath", "file.copyRelativePath", "diff.copy"]:
    GLOBAL.append((a, "Op.CopyToClipboard"))
choice("Global.Route", "Actions available from any main-window state: menu bar, toolbar, keyboard shortcuts, suggestion cards. "
       "Anything else is not an action here.",
       [eq("$.ui.action", a, guarded(a, n)) for a, n in GLOBAL], "Action.Disabled")

_add("Action.Disabled", {
    "Type": "Pass",
    "Comment": "The action is not available in the current state. Runtimes reject it before it gets here "
               "(see aslrun.Execution.is_available); a runtime that does not falls back to the main window.",
    "Next": "Main.Return",
})

choice("RemoteAction.Route", "RemoteActionButton: what the toolbar's primary remote button does in the current state.", [
    eq("$.repo.remoteStatus", "unpublishedRepository", "PublishRepositoryDialog"),
    eq("$.repo.remoteStatus", "unpublishedBranch", "Op.PublishBranch"),
    eq("$.repo.remoteStatus", "ahead", "Op.Push"),
    eq("$.repo.remoteStatus", "behind", "Op.Pull"),
    eq("$.repo.remoteStatus", "diverged", "Op.Pull"),
    eq("$.repo.remoteStatus", "busy", "Action.Disabled"),
], "Op.Fetch")
choice("Push.Route", "Repository › Push (⌘P): publishes what is unpublished, pushes when ahead, otherwise disabled.", [
    eq("$.repo.remoteStatus", "unpublishedRepository", "PublishRepositoryDialog"),
    eq("$.repo.remoteStatus", "unpublishedBranch", "Op.PublishBranch"),
    eq("$.repo.remoteStatus", "ahead", "Op.Push"),
], "Action.Disabled")

# ───────────────────────── Foldouts ─────────────────────────
view("RepositoryListFoldout", "Repository picker under RepositoryButton.", [
    ("repository.select", "Op.SwitchRepository"),
    ("addRepositoryMenu.open", "AddRepositoryMenu"),
    ("repository.contextMenu", "RepositoryContextMenu"),
    ("repositoryList.toggle", "Main.Return"),
], "Global.Route")
view("BranchListFoldout", "Branches / Pull Requests picker under BranchButton.", [
    ("branch.checkout", "Checkout.Route"),
    ("pullRequest.checkout", "Op.CheckoutPullRequest"),
    ("pullRequestList.refresh", "Op.RefreshPullRequests"),
    ("branch.contextMenu", "BranchContextMenu"),
    ("branchList.toggle", "Main.Return"),
], "Global.Route")
view("WorktreeListFoldout", "Worktree picker under WorktreeButton.", [
    ("worktree.select", "Op.SwitchWorktree"),
    ("worktree.contextMenu", "WorktreeContextMenu"),
    ("worktreeList.toggle", "Main.Return"),
], "Global.Route")

# ───────────────────────── Menus and popovers ─────────────────────────
view("RemoteActionMenu", "Drop-down under RemoteActionMenuButton: Fetch, Force push (when diverged).", [
    ("remote.fetch", "Op.Fetch"),
    ("remote.forcePush", "Prompt.ForcePush"),
], "Global.Route")
view("AddRepositoryMenu", "'Add ▾' menu in RepositoryListFoldout.", [
    ("repository.clone.open", "CloneRepositoryDialog"),
    ("repository.create.open", "CreateRepositoryDialog"),
    ("repository.addLocal.open", "AddLocalRepositoryDialog"),
], "Main.Return")
view("RepositoryContextMenu", "Right-click on a RepositoryRow.", [
    ("repository.alias.create", "CreateAliasDialog"),
    ("worktreeList.open", "WorktreeListFoldout"),
    ("worktree.new.open", "AddWorktreeDialog"),
    ("repository.remove.open", "Prompt.RemoveRepository"),
], "Global.Route")
view("BranchContextMenu", "Right-click on a BranchRow.", [
    ("branch.rename.open", "RenameBranchDialog"),
    ("branch.checkoutInWorktree", "AddWorktreeDialog"),
    ("branch.delete.open", "DeleteBranchDialog"),
], "Global.Route")
view("WorktreeContextMenu", "† Right-click on a WorktreeRow.", [
    ("worktree.remove", "Prompt.RemoveWorktree"),
], "Global.Route")
view("ChangedFileContextMenu", "Right-click on a ChangedFileRow.", [
    ("changes.file.discard", "Prompt.DiscardChanges"),
    ("changes.file.ignore", "Op.IgnorePath"),
    ("changes.file.ignoreExtension", "Op.IgnorePath"),
], "Global.Route")
view("CommittedFileContextMenu", "Right-click on a CommittedFileRow (history).", [
    ("file.reveal", "Op.OpenExternal"),
    ("file.openInEditor", "Op.OpenExternal"),
    ("file.openDefault", "Op.OpenExternal"),
], "Global.Route")
view("DiffGutterContextMenu", "Right-click in the diff gutter of a working-tree diff.", [
    ("diff.line.discard", "Prompt.DiscardChanges"),
    ("diff.hunk.discard", "Prompt.DiscardChanges"),
], "Global.Route")
view("DiffTextContextMenu", "Right-click on diff text: Copy, Select All, Expand Whole File.", [
    ("diff.expandWholeFile", "Op.LoadDiff"),
], "Global.Route")
view("CommitContextMenu", "Right-click on a CommitRow.", [
    ("commit.amend", "Amend.Route"),
    ("commit.reset", "ConfirmResetToCommitDialog"),
    ("commit.checkout", "Prompt.CheckoutCommit"),
    ("commit.reorder", "ReorderMode"),
    ("commit.revert", "Op.RevertCommit"),
    ("commit.createBranch", "CreateBranchDialog"),
    ("commit.createTag", "CreateTagDialog"),
    ("tag.delete", "ConfirmDeleteTagDialog"),
    ("commit.cherryPick", "CherryPickDialog"),
], "Global.Route")
view("ChangesFilterPopover", "Filter options: included/excluded/new/modified/deleted.", [
    ("changesFilter.close", "Main.Return"),
], "Global.Route")
view("DiffSettingsPopover", "Diff settings: hide whitespace, unified/split.", [
    ("diffSettings.hideWhitespace.toggle", "Op.SaveDiffSettings"),
    ("diffSettings.layout.set", "Op.SaveDiffSettings"),
    ("diffSettings.close", "Main.Return"),
], "Global.Route")
view("CommitOptionsMenu", "Commit options: bypass hooks, signed-off-by trailer, allow empty commit.", [
    ("commitOptions.toggle", "Main.Return"),
], "Main.Return")
view("MergeStrategyMenu", "Merge commit / Squash and merge / Rebase (History compare footer).", [
    ("merge.strategy.select", "Main.Return"),
], "Main.Return")

# ───────────────────────── Routing helpers ─────────────────────────
choice("Checkout.Route", "Checking out with uncommitted changes asks, brings or stashes (Settings › Prompts).", [
    eq("$.repo.hasChanges", False, "Op.CheckoutBranch"),
    eq("$.settings.branchSwitchBehavior", "ask", "SwitchBranchDialog"),
    eq("$.settings.branchSwitchBehavior", "bring", "Op.CheckoutBranch"),
], "Op.StashAndCheckout")
choice("SwitchBranch.Route", "Choice made in SwitchBranchDialog.",
       [eq("$.ui.changes", "leave", "Op.StashAndCheckout")], "Op.CheckoutBranch")
choice("Amend.Route", "Amending a pushed commit warns about force push first.",
       [eq("$.selection.commitPushed", True, "AmendRequiresForcePushDialog")], "Op.BeginAmend")
choice("Rebase.Route", "† Rebasing a published branch warns about force push first.",
       [eq("$.ui.requiresForcePush", True, "ConfirmRebaseForcePushDialog")], "Op.Rebase")
_add("SignIn.ClearError", {"Type": "Pass", "Comment": "Signed in: forget a previous sign-in error.",
                           "Result": None, "ResultPath": "$.error", "Next": "SignIn.Done"})
choice("SignIn.Done", "After sign-in: continue onboarding, or go back.",
       [eq("$.app.welcomeCompleted", False, "WelcomeConfigureGit")], "Main.Return")
choice("SignIn.Cancelled", "Sign-in dismissed.",
       [eq("$.app.welcomeCompleted", False, "WelcomeFlow")], "Main.Return")

prompt("Prompt.DiscardChanges", "discardingChanges", "ConfirmDiscardChangesDialog", "Op.DiscardChanges")
prompt("Prompt.DiscardStash", "discardingStash", "ConfirmDiscardStashDialog", "Op.DiscardStash")
prompt("Prompt.CheckoutCommit", "checkingOutCommit", "ConfirmCheckoutCommitDialog", "Op.CheckoutCommit")
prompt("Prompt.ForcePush", "forcePushing", "ConfirmForcePushDialog", "Op.ForcePush")
prompt("Prompt.UndoCommit", "undoCommit", "ConfirmUndoCommitDialog", "Op.UndoCommit")
prompt("Prompt.OverrideCommitMessage", "overridingCommitMessage", "ConfirmOverrideCommitMessageDialog", "Op.GenerateCommitMessage")
prompt("Prompt.RemoveWorktree", "removingWorktrees", "ConfirmRemoveWorktreeDialog", "Op.RemoveWorktree")
prompt("Prompt.RemoveRepository", "removingRepositories", "RemoveRepositoryDialog", "Op.RemoveRepository")

# ───────────────────────── Dialogs ─────────────────────────
dialog("CreateRepositoryDialog", "File › New Repository…: name, path, description, README, .gitignore, license.", "Op.CreateRepository")
dialog("AddLocalRepositoryDialog", "File › Add Local Repository…: path picker.", "Op.AddLocalRepository",
       extra=[("repository.create.open", "CreateRepositoryDialog")])
dialog("CloneRepositoryDialog", "File › Clone Repository…: GitHub.com / Enterprise / URL tabs and local path.", "Op.CloneRepository",
       extra=[("clone.list.refresh", "Op.RefreshRemoteRepositories"), ("signIn.enterprise", "SignInDialog")])
dialog("PublishRepositoryDialog", "Publish a local-only repository: name, description, private, organization.", "Op.PublishRepository",
       extra=[("signIn.enterprise", "SignInDialog")])
dialog("RepositorySettingsDialog", "Remote URL, .gitignore editor, local/global git config.", "Op.SaveRepositorySettings")
dialog("RemoveRepositoryDialog", "Remove from GitDesk, optionally move the folder to Trash.", "Op.RemoveRepository")
dialog("CreateAliasDialog", "† Give a repository a display alias in the list.", "Op.SetRepositoryAlias")
dialog("AddWorktreeDialog", "Worktree name, local path, branch name.", "Op.AddWorktree")
dialog("CreateBranchDialog", "New branch from the current branch (or from a commit). Sanitizes the name live.", "Op.CreateBranch")
dialog("SwitchBranchDialog", "Uncommitted changes: leave them on the current branch (stash) or bring them along.", "SwitchBranch.Route")
dialog("RenameBranchDialog", "Rename the branch (warns that the remote branch is not renamed).", "Op.RenameBranch")
dialog("DeleteBranchDialog", "Delete the branch, optionally on the remote too.", "Op.DeleteBranch")
dialog("MergeDialog", "Pick a branch to merge into the current branch; split button picks the strategy.", "Op.Merge")
dialog("RebaseDialog", "† Pick a base branch to rebase the current branch onto.", "Rebase.Route")
dialog("ConfirmRebaseForcePushDialog", "† Rebase will require force push.", "Op.Rebase")
dialog("CreateTagDialog", "Tag the selected commit.", "Op.CreateTag")
dialog("CherryPickDialog", "Pick the target branch for the selected commit(s).", "Op.CherryPick",
       extra=[("branch.new.open", "CreateBranchDialog")])
dialog("AmendRequiresForcePushDialog", "Amending a pushed commit will require force push.", "Op.BeginAmend")
dialog("PreviewPullRequestDialog", "Open a Pull Request: base branch picker, file list and diff, mergeability.", "Op.OpenExternal",
       extra=[("pullRequest.base.select", "Op.LoadPullRequestPreview"), ("commitFile.select", "Op.LoadPullRequestPreview")])
dialog("PushRejectedDialog", "† Remote has newer commits; offer to fetch.", "Op.Fetch")
dialog("ConfirmAbortOperationDialog", "† Confirm aborting the merge/rebase/cherry-pick.", "Op.AbortOperation",
       cancel="ConflictsDialog")

view("ConflictsDialog", "Resolve conflicts before Merge/Rebase/Cherry-pick. Closing leaves the operation in progress (banner).", [
    ("conflict.useOurs", "Op.ResolveConflictedFile"),
    ("conflict.useTheirs", "Op.ResolveConflictedFile"),
    ("conflict.undo", "Op.ResolveConflictedFile"),
    ("conflict.openInEditor", "Op.OpenConflictExternally"),
    ("conflict.openDefault", "Op.OpenConflictExternally"),
    ("conflict.reveal", "Op.OpenConflictExternally"),
    ("conflict.openCommandLine", "Op.OpenConflictExternally"),
    ("conflict.resolveWithCopilot", "Op.ResolveConflictsWithCopilot"),
    ("operation.abort", "ConfirmAbortOperationDialog"),
    ("operation.continue", "Op.ContinueOperation"),
    ("dialog.cancel", "Main.Return"),
])

for name, comment, target in [
    ("ConfirmDiscardChangesDialog", "Confirm discarding file/line/hunk changes (moved to Trash).", "Op.DiscardChanges"),
    ("ConfirmDiscardAllChangesDialog", "Branch › Discard All Changes…", "Op.DiscardChanges"),
    ("ConfirmDiscardStashDialog", "† Confirm dropping the stash.", "Op.DiscardStash"),
    ("ConfirmCheckoutCommitDialog", "† Checking out a commit detaches HEAD.", "Op.CheckoutCommit"),
    ("ConfirmForcePushDialog", "Are you sure you want to force push?", "Op.ForcePush"),
    ("ConfirmUndoCommitDialog", "† Confirm undoing the last commit.", "Op.UndoCommit"),
    ("ConfirmOverrideCommitMessageDialog", "† Copilot message would replace the typed message.", "Op.GenerateCommitMessage"),
    ("ConfirmRemoveWorktreeDialog", "† Confirm removing a linked worktree.", "Op.RemoveWorktree"),
    ("ConfirmCommitFilteredChangesDialog", "† Some included changes are hidden by the filter.", "Op.Commit"),
    ("ConfirmResetToCommitDialog", "† Reset the branch to the selected (unpushed) commit.", "Op.ResetToCommit"),
    ("ConfirmDeleteTagDialog", "† Delete a local tag.", "Op.DeleteTag"),
]:
    dialog(name, comment, target)

view("AppSettingsDialog", "Settings: Accounts, Integrations, Copilot, Git, Appearance, Notifications, Prompts, Advanced, Accessibility.", [
    ("dialog.submit", "Op.SaveAppSettings"),
    ("dialog.cancel", "Main.Return"),
    ("account.signOut", "Op.SignOut"),
    ("account.signIn", "SignInDialog"),
    ("signIn.enterprise", "SignInDialog"),
    ("notifications.grantPermission", "Op.RequestNotificationPermission"),
    ("git.config.edit", "Op.OpenExternal"),
])
view("AboutDialog", "† Version, release notes, check for updates.", [
    ("about.checkForUpdates", "Op.CheckForUpdates"),
    ("dialog.cancel", "Main.Return"),
])
view("SignInDialog", "† Sign in to GitHub.com (browser OAuth) or a GitHub Enterprise host.", [
    ("dialog.submit", "Op.SignIn"),
    ("dialog.cancel", "SignIn.Cancelled"),
])
view("ErrorDialog", "Generic error from any operation ($.error). Optional 'Open in Terminal'.", [
    ("dialog.submit", "Main.Return"),
    ("dialog.cancel", "Main.Return"),
    ("error.openInTerminal", "Op.OpenExternal"),
])

# ───────────────────────── Operations (git / IO) ─────────────────────────
for name, comment, nxt, catches in [
    ("Op.SignIn", "Authenticate (OAuth in browser or Enterprise host).", "SignIn.ClearError", ()),
    ("Op.SignOut", "Remove the account token.", "AppSettingsDialog", ()),
    ("Op.SaveAppSettings", "Persist application settings and global git config.", "Main.Return", ()),
    ("Op.RequestNotificationPermission", "Ask the OS for notification permission.", "AppSettingsDialog", ()),
    ("Op.CheckForUpdates", "Check for a newer app version.", "AboutDialog", ()),
    ("Op.InstallCLI", "Install the command-line helper.", "Main.Return", ()),
    ("Op.OpenExternal", "Open in editor/terminal/Finder/browser/default program.", "Main.Return", ()),
    ("Op.CopyToClipboard", "Copy a name, path, SHA, tag or diff text.", "Main.Return", ()),
    ("Op.CreateRepository", "git init + optional README/.gitignore/LICENSE + initial commit.", "Nav.Changes", ()),
    ("Op.AddLocalRepository", "Register an existing working tree.", "Nav.Changes", ()),
    ("Op.CloneRepository", "git clone with progress.", "Nav.Changes", [AUTH]),
    ("Op.RefreshRemoteRepositories", "Reload the account's repository list.", "CloneRepositoryDialog", [AUTH]),
    ("Op.PublishRepository", "Create the GitHub repository, add origin, push.", "Main.Return", [AUTH]),
    ("Op.SaveRepositorySettings", "Write remote URL, .gitignore, local git config.", "Main.Return", ()),
    ("Op.RemoveRepository", "Forget the repository (optionally trash the folder).", "App.RouteRepositories", ()),
    ("Op.SetRepositoryAlias", "Store a display alias.", "Main.Return", ()),
    ("Op.SwitchRepository", "Select another repository.", "Nav.Changes", ()),
    ("Op.SwitchWorktree", "Select another worktree of the repository.", "Nav.Changes", ()),
    ("Op.AddWorktree", "git worktree add.", "Main.Return", ()),
    ("Op.RemoveWorktree", "git worktree remove.", "Main.Return", ()),
    ("Op.Fetch", "git fetch the tracking remote.", "Main.Return", [AUTH]),
    ("Op.Pull", "git pull (merge or rebase per config).", "Main.Return", [CONFLICT, AUTH]),
    ("Op.Push", "git push (commits and tags).", "Main.Return", [REJECTED, AUTH]),
    ("Op.ForcePush", "git push --force-with-lease.", "Main.Return", [AUTH]),
    ("Op.PublishBranch", "git push -u for a new branch.", "Main.Return", [AUTH]),
    ("Op.CreateBranch", "git branch <name> [<commit>].", "Checkout.Route", ()),
    ("Op.CheckoutBranch", "git checkout/switch, carrying uncommitted changes.", "Nav.Changes", ()),
    ("Op.StashAndCheckout", "Stash changes on the current branch, then switch.", "Nav.Changes", ()),
    ("Op.CheckoutPullRequest", "Fetch and check out a pull request's head branch.", "Nav.Changes", [AUTH]),
    ("Op.RefreshPullRequests", "Reload open pull requests.", "BranchListFoldout", [AUTH]),
    ("Op.RenameBranch", "git branch -m.", "Main.Return", ()),
    ("Op.DeleteBranch", "git branch -D (+ optional remote delete).", "Main.Return", [AUTH]),
    ("Op.Merge", "Merge / squash-merge / rebase-merge the chosen branch into the current one.", "Main.Return", [CONFLICT]),
    ("Op.Rebase", "Rebase the current branch onto the chosen base.", "Main.Return", [CONFLICT]),
    ("Op.CherryPick", "Cherry-pick commit(s) onto a branch.", "Main.Return", [CONFLICT]),
    ("Op.ResolveConflictedFile", "Take ours/theirs for a file, or undo that choice.", "ConflictsDialog", ()),
    ("Op.OpenConflictExternally", "Open a conflicted file in an editor/Finder/terminal.", "ConflictsDialog", ()),
    ("Op.ResolveConflictsWithCopilot", "Ask Copilot to resolve the conflicts.", "ConflictsDialog", ()),
    ("Op.ContinueOperation", "Commit the merge / continue the rebase or cherry-pick.", "Main.Return", [CONFLICT]),
    ("Op.AbortOperation", "Abort the merge/rebase/cherry-pick.", "Main.Return", ()),
    ("Op.LoadDiff", "Load the diff for the current selection (file, commit, stash file) and context expansion.", "Main.Return", ()),
    ("Op.LoadCompare", "Compute ahead/behind commit lists against the compare branch.", "Main.History", ()),
    ("Op.LoadPullRequestPreview", "Compute the PR diff against the chosen base.", "PreviewPullRequestDialog", ()),
    ("Op.UpdatePartialSelection", "Update which files/hunks/lines are included in the next commit.", "Main.Changes", ()),
    ("Op.SaveDiffSettings", "Persist hide-whitespace and unified/split.", "DiffSettingsPopover", ()),
    ("Op.DiscardChanges", "Discard file/line/hunk changes (to Trash).", "Main.Changes", ()),
    ("Op.IgnorePath", "Append a path or extension pattern to .gitignore.", "Main.Changes", ()),
    ("Op.GenerateCommitMessage", "Copilot: draft summary/description from the included diff.", "Main.Changes", [AUTH]),
    ("Op.Commit", "git commit with summary, description, co-author trailers and commit options.", "Main.Changes", ()),
    ("Op.AmendCommit", "git commit --amend.", "Main.Changes", ()),
    ("Op.BeginAmend", "Enter amend mode: prefill the message from HEAD.", "Nav.Changes", ()),
    ("Op.StopAmend", "Leave amend mode.", "Main.Changes", ()),
    ("Op.UndoCommit", "Soft-reset HEAD~1, restoring the message into the form.", "Main.Changes", ()),
    ("Op.StashAll", "git stash for the current branch.", "Nav.Changes", ()),
    ("Op.RestoreStash", "git stash pop.", "Nav.Changes", [CONFLICT]),
    ("Op.DiscardStash", "git stash drop.", "Nav.Changes", ()),
    ("Op.ResetToCommit", "git reset --mixed to an unpushed commit.", "Nav.Changes", ()),
    ("Op.CheckoutCommit", "Detached checkout of a commit.", "Nav.Changes", ()),
    ("Op.RevertCommit", "git revert.", "Main.Return", [CONFLICT]),
    ("Op.ReorderCommits", "Interactive rebase to move commits.", "Nav.History", [CONFLICT]),
    ("Op.SquashCommits", "Interactive rebase to squash commits.", "Nav.History", [CONFLICT]),
    ("Op.CreateTag", "git tag.", "Main.Return", ()),
    ("Op.DeleteTag", "git tag -d.", "Main.Return", ()),
]:
    op(name, comment, nxt, catches)

_add("Quit", {"Type": "Succeed", "Comment": "Application quits."})

_unused = sorted(a for a in GUARDS if f"Guard.{a}" not in S)
assert not _unused, f"guards for actions no state routes: {_unused}"
_unused = sorted(v for v in FORMS if f"Guard.{v}.submit" not in S)
assert not _unused, f"form steps without a dialog.submit route: {_unused}"
_unused = sorted(o for o in FORM_OPS if o not in S)
assert not _unused, f"FORM_OPS names unknown operations: {_unused}"

machine = {
    "Comment": "GitDesk UI state machine, modelled on GitHub Desktop. See docs/ux/ui-catalog.md for names and conventions.",
    "QueryLanguage": "JSONPath",
    "StartAt": "Op.LoadAppState",
    "States": S,
}
text = json.dumps(machine, indent=2, ensure_ascii=False) + "\n"
if "--stdout" in sys.argv[1:]:
    sys.stdout.write(text)
    sys.exit(0)

here = pathlib.Path(__file__).resolve().parent
out = here.parent / "gitdesk-ui.asl.json"
out.write_text(text, encoding="utf-8")
print(f"wrote {out}", flush=True)
sys.exit(subprocess.call([sys.executable, str(here / "validate_asl.py"), str(out)]))
