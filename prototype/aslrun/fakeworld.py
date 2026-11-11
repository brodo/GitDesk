"""A fake GitDesk core for running docs/ux/gitdesk-ui.asl.json without git.

`FakeWorld` holds the live state that the machine reads (`$.app`, `$.repo`, `$.settings`,
`$.selection`, `$.forms`). It also provides handlers for the `gitdesk:op/*` tasks. Those handlers
change that state the way the real operations would, roughly. Call `world.fail_next("Op.Push",
"Git.PushRejected")` to make the next call of an operation raise an error, which exercises the
Catch routes.

Forms: `world.edit_form("CreateBranchDialog", name="feature x")` stands in for the shell sending a
field edit to the core's view model. That is an ordinary ABI call, not a state-machine step. The
validators below play the role of the Zig core's view-model validators. They publish
`$.forms.<FormId> = {valid, errors, hints, values}`. Operations behind a submit validate again and
raise Form.Invalid if the world has changed in the meantime.
"""

from __future__ import annotations

import copy
import re
from pathlib import Path
from typing import Any, Callable

from aslrun import Execution, StateMachine, TaskError

MACHINE_PATH = Path(__file__).resolve().parents[2] / "docs" / "ux" / "gitdesk-ui.asl.json"

PROMPTS = [
    "removingRepositories", "discardingChanges", "discardingChangesPermanently", "discardingStash",
    "checkingOutCommit", "forcePushing", "undoCommit", "overridingCommitMessage",
    "removingWorktrees", "committingHiddenChanges",
]


def default_state() -> dict:
    """A signed-in user on the published default branch with included changes and no file selected."""
    return {
        "app": {"welcomeCompleted": True, "hasRepositories": True},
        "repo": {
            "remoteStatus": "upToDate", "hasChanges": True, "hasIncludedChanges": True,
            "allowEmptyCommit": False, "amending": False, "canUndoCommit": False, "hasStash": False,
            "operation": None, "conflictedFiles": 0,
            "branchIsDefault": True, "branchPublished": True, "hasGitHubRemote": True,
        },
        "selection": {"diffShown": False, "diffCanExpand": False,
                      "commitIsHead": True, "commitPushed": False, "commitHasTag": False},
        "history": {"comparing": False},
        "settings": {"prompts": {p: True for p in PROMPTS}, "branchSwitchBehavior": "ask"},
    }


class FakeWorld:
    def __init__(self, state: dict | None = None):
        self.state = state or default_state()
        self.calls: list[str] = []
        self._failures: dict[str, list[tuple[str, str]]] = {}
        self.branches = {"main", "feature-x"}
        self.current_branch = "main"
        self.tags: set[str] = set()
        self._last_view: str | None = None
        self.state["forms"] = {}
        for form in INITIAL_FORMS:
            self.reset_form(form)

    # forms (stand-in for the core's view models) ──────────────

    def edit_form(self, form: str, **values: Any) -> dict:
        """The shell reports field edits; the core re-validates and publishes the result."""
        merged = {**self.state["forms"][form]["values"], **values}
        return self._validate(form, merged)

    def reset_form(self, form: str) -> dict:
        return self._validate(form, copy.deepcopy(INITIAL_FORMS[form]))

    def _validate(self, form: str, values: dict) -> dict:
        errors, hints = VALIDATORS[form](self, values)
        self.state["forms"][form] = {"valid": not errors, "errors": errors, "hints": hints, "values": values}
        return self.state["forms"][form]

    def form_values(self, form: str) -> dict:
        return self.state["forms"][form]["values"]

    def on_enter(self, name: str, st: dict, _data: Any) -> None:
        """A dialog opened afresh starts with a fresh form; returning to it after Form.Invalid keeps the input."""
        if not st.get("Resource", "").startswith("gitdesk:ui/"):
            return
        if name in INITIAL_FORMS and name != self._last_view:
            self.reset_form(name)
        self._last_view = name

    # test / demo controls ─────────────────────────────────────

    def fail_next(self, op: str, error: str, cause: str = "injected by FakeWorld") -> None:
        self._failures.setdefault(op, []).append((error, cause))

    def set(self, dotted: str, value: Any) -> None:
        cur = self.state
        *parents, last = dotted.split(".")
        for p in parents:
            cur = cur.setdefault(p, {})
        cur[last] = value

    def live(self) -> dict:
        return copy.deepcopy(self.state)

    # operation handlers ───────────────────────────────────────

    def handle(self, resource: str, data: Any) -> Any:
        name = "Op." + resource.removeprefix("gitdesk:op/")
        self.calls.append(name)
        queued = self._failures.get(name)
        if queued:
            error, cause = queued.pop(0)
            if error == "Git.MergeConflict":
                _set_many(repo__operation="merge", repo__conflictedFiles=1, repo__hasChanges=True)(self, data)
            raise TaskError(error, cause)
        form = OP_FORMS.get(name)
        if form and _ui(data).get("action") in ("dialog.submit", "commit.submit"):
            checked = self._validate(form, self.form_values(form))  # never trust the earlier result
            if not checked["valid"]:
                raise TaskError("Form.Invalid", "; ".join(checked["errors"].values()))
        effect = _EFFECTS.get(name)
        if effect:
            effect(self, data)
        return {"ok": True, "op": name}

    def execution(self, machine: StateMachine | None = None, **kw) -> Execution:
        return Execution(
            machine or StateMachine.load(MACHINE_PATH),
            input={"nav": {"view": "changes"}},
            default_handler=self.handle,
            live_state=self.live,
            on_enter=kw.pop("on_enter", self.on_enter),
            **kw,
        )


# ───────────────────────────── form validators ─────────────────────────────

def sanitize_ref(name: str) -> str:
    """Roughly what GitHub Desktop does to branch and tag names: invalid runs become '-'."""
    clean = re.sub(r"[\s~^:?*\[\\]+", "-", name.strip())
    clean = re.sub(r"\.{2,}", ".", clean)
    return clean.strip("-./")


def _required(values: dict, *fields: str) -> dict:
    return {f: "Required" for f in fields if not str(values.get(f) or "").strip()}


def _ref_name(existing: set, kind: str, verb: str, current: str | None = None):
    def validate(_world: FakeWorld, v: dict):
        raw = v.get("name") or ""
        clean = sanitize_ref(raw)
        errors, hints = {}, {}
        if not clean:
            errors["name"] = "Required"
        elif clean == current:
            errors["name"] = "Enter a new name"
        elif clean in existing:
            errors["name"] = f"A {kind} named {clean} already exists"
        elif clean != raw:
            hints["name"] = f"Will be {verb} as {clean}"
        return errors, hints
    return validate


def _branch_pick(allow_current: bool):
    def validate(world: FakeWorld, v: dict):
        b = v.get("branch")
        if not b:
            return {"branch": "Choose a branch"}, {}
        if b not in world.branches:
            return {"branch": f"Branch {b} no longer exists"}, {}
        if b == world.current_branch and not allow_current:
            return {"branch": f"Already on {b}"}, {}
        return {}, {}
    return validate


def _identity(_w: FakeWorld, v: dict):
    errors = _required(v, "name", "email")
    if "email" not in errors and "@" not in v["email"]:
        errors["email"] = "Not an email address"
    return errors, {}


def _commit_message(_w: FakeWorld, v: dict):
    errors = _required(v, "summary")
    hints = {"summary": "Summary is longer than 50 characters"} if len(v.get("summary") or "") > 50 else {}
    return errors, hints


def _sign_in(_w: FakeWorld, v: dict):
    return (_required(v, "host") if v.get("enterprise") else {}), {}


VALIDATORS: dict[str, Callable[[FakeWorld, dict], tuple[dict, dict]]] = {
    "WelcomeConfigureGit": _identity,
    "AppSettingsDialog": _identity,
    "CreateRepositoryDialog": lambda w, v: (_required(v, "name", "path"),
                                            {"path": f"The repository will be created at {v['path']}/{v['name']}"}
                                            if v.get("name") else {}),
    "AddLocalRepositoryDialog": lambda w, v: (_required(v, "path"), {}),
    "CloneRepositoryDialog": lambda w, v: (_required(v, "source", "path"), {}),
    "PublishRepositoryDialog": lambda w, v: (_required(v, "name"), {}),
    "RepositorySettingsDialog": lambda w, v: ({}, {}),
    "CreateAliasDialog": lambda w, v: (_required(v, "alias"), {}),
    "AddWorktreeDialog": lambda w, v: (_required(v, "name", "path", "branch"), {}),
    "CreateBranchDialog": lambda w, v: _ref_name(w.branches, "branch", "created")(w, v),
    "RenameBranchDialog": lambda w, v: _ref_name(w.branches, "branch", "renamed", w.current_branch)(w, v),
    "CreateTagDialog": lambda w, v: _ref_name(w.tags, "tag", "created")(w, v),
    "MergeDialog": _branch_pick(allow_current=False),
    "RebaseDialog": _branch_pick(allow_current=False),
    "CherryPickDialog": _branch_pick(allow_current=False),
    "SignInDialog": _sign_in,
    "CommitMessageForm": _commit_message,
}
_IDENTITY = {"name": "Ada Lovelace", "email": "ada@example.com"}
INITIAL_FORMS: dict[str, dict] = {
    "WelcomeConfigureGit": dict(_IDENTITY),
    "AppSettingsDialog": dict(_IDENTITY),
    "CreateRepositoryDialog": {"name": "", "path": "~/Documents/GitHub", "description": "", "readme": False},
    "AddLocalRepositoryDialog": {"path": ""},
    "CloneRepositoryDialog": {"source": "", "path": "~/Documents/GitHub"},
    "PublishRepositoryDialog": {"name": "my-repo", "description": "", "private": True},
    "RepositorySettingsDialog": {"remoteUrl": ""},
    "CreateAliasDialog": {"alias": ""},
    "AddWorktreeDialog": {"name": "", "path": "~/Documents/GitHub", "branch": ""},
    "CreateBranchDialog": {"name": ""},
    "RenameBranchDialog": {"name": "main"},
    "CreateTagDialog": {"name": ""},
    "MergeDialog": {"branch": None, "strategy": "merge"},
    "RebaseDialog": {"branch": None},
    "CherryPickDialog": {"branch": None},
    "SignInDialog": {"enterprise": False, "host": ""},
    "CommitMessageForm": {"summary": "", "description": ""},
}
OP_FORMS = {  # operations that re-validate a form before running
    "Op.CompleteWelcome": "WelcomeConfigureGit", "Op.SaveAppSettings": "AppSettingsDialog",
    "Op.CreateRepository": "CreateRepositoryDialog", "Op.AddLocalRepository": "AddLocalRepositoryDialog",
    "Op.CloneRepository": "CloneRepositoryDialog", "Op.PublishRepository": "PublishRepositoryDialog",
    "Op.SaveRepositorySettings": "RepositorySettingsDialog", "Op.SetRepositoryAlias": "CreateAliasDialog",
    "Op.AddWorktree": "AddWorktreeDialog", "Op.CreateBranch": "CreateBranchDialog",
    "Op.RenameBranch": "RenameBranchDialog", "Op.CreateTag": "CreateTagDialog", "Op.Merge": "MergeDialog",
    "Op.Rebase": "RebaseDialog", "Op.CherryPick": "CherryPickDialog", "Op.SignIn": "SignInDialog",
    "Op.Commit": "CommitMessageForm", "Op.AmendCommit": "CommitMessageForm",
}
FORM_OF_VIEW = {**{f: f for f in INITIAL_FORMS if f != "CommitMessageForm"}, "Main.Changes": "CommitMessageForm"}


def _ui(data: Any) -> dict:
    return data.get("ui", {}) if isinstance(data, dict) else {}


def _set_many(**changes: Any) -> Callable[[FakeWorld, Any], None]:
    def effect(world: FakeWorld, _data: Any) -> None:
        for k, v in changes.items():
            world.set(k.replace("__", "."), v)
    return effect


def _by_action(**per_action: Callable[[FakeWorld, Any], None]) -> Callable[[FakeWorld, Any], None]:
    """Pick the effect from the action that triggered the operation ($.ui.action)."""
    def effect(world: FakeWorld, data: Any) -> None:
        chosen = per_action.get(_ui(data).get("action", "").replace(".", "_"), per_action.get("default"))
        if chosen:
            chosen(world, data)
    return effect


NO_CHANGES = dict(repo__hasChanges=False, repo__hasIncludedChanges=False,
                  selection__diffShown=False, selection__diffCanExpand=False)
SOME_CHANGES = dict(repo__hasChanges=True, repo__hasIncludedChanges=True)

_EFFECTS: dict[str, Callable[[FakeWorld, Any], None]] = {
    "Op.LoadDiff": _by_action(
        diff_expandWholeFile=_set_many(selection__diffCanExpand=False),
        default=_set_many(selection__diffShown=True, selection__diffCanExpand=True)),
    "Op.LoadCompare": _by_action(
        compare_branch_select=_set_many(history__comparing=True),
        compare_clear=_set_many(history__comparing=False)),
    "Op.ResolveConflictedFile": _by_action(
        conflict_undo=_set_many(repo__conflictedFiles=1),
        default=_set_many(repo__conflictedFiles=0)),
    "Op.UpdatePartialSelection": _by_action(
        changes_includeAll_toggle=lambda w, _d: w.set(
            "repo.hasIncludedChanges", not w.state["repo"]["hasIncludedChanges"])),
    "Op.CreateBranch": lambda w, d: (
        w.branches.add(sanitize_ref(w.form_values("CreateBranchDialog")["name"])),
        setattr(w, "current_branch", sanitize_ref(w.form_values("CreateBranchDialog")["name"])),
        _set_many(repo__branchIsDefault=False, repo__branchPublished=False,
                  repo__remoteStatus="unpublishedBranch")(w, d)),
    "Op.RenameBranch": lambda w, d: (
        w.branches.discard(w.current_branch),
        setattr(w, "current_branch", sanitize_ref(w.form_values("RenameBranchDialog")["name"])),
        w.branches.add(w.current_branch)),
    "Op.CreateTag": lambda w, d: (
        w.tags.add(sanitize_ref(w.form_values("CreateTagDialog")["name"])),
        w.set("selection.commitHasTag", True)),
    "Op.CompleteWelcome": _set_many(app__welcomeCompleted=True),
    "Op.CreateRepository": _set_many(app__hasRepositories=True, repo__remoteStatus="unpublishedRepository",
                                     repo__hasChanges=False),
    "Op.AddLocalRepository": _set_many(app__hasRepositories=True),
    "Op.CloneRepository": _set_many(app__hasRepositories=True, repo__remoteStatus="upToDate", repo__hasChanges=False),
    "Op.RemoveRepository": _set_many(app__hasRepositories=False),
    "Op.PublishRepository": _set_many(repo__remoteStatus="upToDate"),
    "Op.PublishBranch": _set_many(repo__remoteStatus="upToDate", repo__branchPublished=True),
    "Op.Commit": lambda w, d: (
        _set_many(**NO_CHANGES, repo__canUndoCommit=True, repo__remoteStatus="ahead")(w, d),
        w.reset_form("CommitMessageForm")),
    "Op.AmendCommit": lambda w, d: (
        _set_many(**NO_CHANGES, repo__amending=False, repo__remoteStatus="diverged")(w, d),
        w.reset_form("CommitMessageForm")),
    "Op.BeginAmend": lambda w, d: (
        _set_many(repo__amending=True)(w, d),
        w.edit_form("CommitMessageForm", summary="Previous commit message")),
    "Op.StopAmend": _set_many(repo__amending=False),
    "Op.UndoCommit": _set_many(**SOME_CHANGES, repo__canUndoCommit=False),
    "Op.Push": _set_many(repo__remoteStatus="upToDate", repo__canUndoCommit=False),
    "Op.ForcePush": _set_many(repo__remoteStatus="upToDate"),
    "Op.Pull": _set_many(repo__remoteStatus="upToDate"),
    "Op.StashAll": _set_many(**NO_CHANGES, repo__hasStash=True),
    "Op.StashAndCheckout": _set_many(**NO_CHANGES, repo__hasStash=True),
    "Op.RestoreStash": _set_many(**SOME_CHANGES, repo__hasStash=False),
    "Op.DiscardStash": _set_many(repo__hasStash=False),
    "Op.DiscardChanges": _set_many(**NO_CHANGES),
    "Op.Merge": _set_many(repo__remoteStatus="ahead"),
    "Op.ContinueOperation": _set_many(**NO_CHANGES, repo__operation=None, repo__remoteStatus="ahead"),
    "Op.AbortOperation": _set_many(repo__operation=None, repo__conflictedFiles=0),
}
