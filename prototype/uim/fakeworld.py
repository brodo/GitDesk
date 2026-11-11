"""A fake GitDesk core for running docs/ux/gitdesk-ui.json without git.

`FakeWorld` holds the live state that the machine reads (`$.app`, `$.repo`, `$.selection`,
`$.history`, `$.settings`, `$.forms`). It runs the operations by changing that state roughly the
way the real ones would. `world.fail_next("Op.Push", "Git.PushRejected")` makes the next call of
an operation fail, which exercises the error routes.

Forms: `world.edit_form("CreateBranchDialog", name="feature x")` stands in for the shell sending a
field edit to the core's view model. That is an ordinary ABI call, not a machine action. The
validators below play the role of the Zig core's validators: they publish
`$.forms.<FormId> = {valid, errors, hints, values}`. Operations behind a submit validate again and
raise Form.Invalid if the world has changed in the meantime.
"""

from __future__ import annotations

import copy
import re
from pathlib import Path
from typing import Any, Callable

from uim import Frame, Machine, OpCall, OpError, Session

MACHINE_PATH = Path(__file__).resolve().parents[2] / "docs" / "ux" / "gitdesk-ui.json"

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
        "selection": {"file": None, "diffShown": False, "diffCanExpand": False,
                      "commitIsHead": True, "commitPushed": False, "commitHasTag": False},
        "history": {"comparing": False},
        "settings": {"prompts": {p: True for p in PROMPTS}, "branchSwitchBehavior": "ask"},
        "forms": {},
    }


class FakeWorld:
    def __init__(self, state: dict | None = None):
        self.state = state or default_state()
        self.state.setdefault("forms", {})
        self.calls: list[str] = []
        self.call_log: list[OpCall] = []
        self._failures: dict[str, list[tuple[str, str]]] = {}
        self.branches = {"main", "feature-x"}
        self.published = {"main", "feature-x"}
        self.current_branch = "main"
        self.tags: set[str] = set()
        self.reset_form("CommitMessageForm")

    # forms (stand-in for the core's view models) ──────────────

    def edit_form(self, form: str, **values: Any) -> dict:
        """The shell reports field edits; the core re-validates and publishes the result."""
        merged = {**self.state["forms"][form]["values"], **values}
        return self._validate(form, merged)

    def reset_form(self, form: str, **overrides: Any) -> dict:
        return self._validate(form, {**copy.deepcopy(INITIAL_FORMS[form]), **overrides})

    def _validate(self, form: str, values: dict) -> dict:
        errors, hints = VALIDATORS[form](self, values)
        self.state["forms"][form] = {"valid": not errors, "errors": errors, "hints": hints, "values": values}
        return self.state["forms"][form]

    def form_values(self, form: str) -> dict:
        return self.state["forms"][form]["values"]

    def on_open(self, frame: Frame) -> None:
        """A view with a form gets a fresh form each time it opens (params can prefill it)."""
        if frame.view in INITIAL_FORMS and frame.view != "CommitMessageForm":
            prefill = {k: v for k, v in frame.params.items() if k in INITIAL_FORMS[frame.view]}
            self.reset_form(frame.view, **prefill)

    def on_close(self, frame: Frame) -> None:
        if frame.view in INITIAL_FORMS:
            self.state["forms"].pop(frame.view, None)

    # controls for tests and the demo ──────────────────────────

    def fail_next(self, op: str, error: str, cause: str = "injected by FakeWorld") -> None:
        self._failures.setdefault(op, []).append((error, cause))

    def set(self, dotted: str, value: Any) -> None:
        cur = self.state
        *parents, last = dotted.split(".")
        for p in parents:
            cur = cur.setdefault(p, {})
        cur[last] = value

    def live(self) -> dict:
        return self.state

    # operations ───────────────────────────────────────────────

    def run(self, call: OpCall) -> None:
        self.calls.append(call.op)
        self.call_log.append(call)
        queued = self._failures.get(call.op)
        if queued:
            error, cause = queued.pop(0)
            if error == "Git.MergeConflict":
                self._set(repo__operation="merge", repo__conflictedFiles=1, repo__hasChanges=True)
            raise OpError(error, cause)
        form = OP_FORMS.get(call.op)
        if form and call.action in ("dialog.submit", "commit.submit"):
            checked = self._validate(form, self.form_values(form))  # never trust the earlier result
            if not checked["valid"]:
                raise OpError("Form.Invalid", "; ".join(checked["errors"].values()))
        effect = _EFFECTS.get(call.op)
        if effect:
            effect(self, call)

    def _set(self, **changes: Any) -> None:
        for k, v in changes.items():
            self.set(k.replace("__", "."), v)

    def checkout(self, branch: str) -> None:
        self.current_branch = branch
        self._set(repo__branchIsDefault=branch == "main", repo__branchPublished=branch in self.published,
                  repo__remoteStatus="upToDate" if branch in self.published else "unpublishedBranch")

    def session(self, machine: Machine | None = None, **kw) -> Session:
        return Session(machine or Machine.load(MACHINE_PATH), live_state=self.live, run_op=self.run,
                       on_open=self.on_open, on_close=self.on_close, **kw)


# ───────────────────────────── operation effects ─────────────────────────────

Effect = Callable[[FakeWorld, OpCall], None]


def _set(**changes: Any) -> Effect:
    return lambda w, _c: w._set(**changes)


def _by_action(**per_action: Effect) -> Effect:
    """Pick the effect by the user action that triggered the operation ('.' becomes '_')."""
    def effect(w: FakeWorld, call: OpCall) -> None:
        chosen = per_action.get((call.action or "").replace(".", "_"), per_action.get("default"))
        if chosen:
            chosen(w, call)
    return effect


def _seq(*effects: Effect) -> Effect:
    def effect(w: FakeWorld, call: OpCall) -> None:
        for e in effects:
            e(w, call)
    return effect


NO_CHANGES = dict(repo__hasChanges=False, repo__hasIncludedChanges=False, selection__file=None,
                  selection__diffShown=False, selection__diffCanExpand=False)
SOME_CHANGES = dict(repo__hasChanges=True, repo__hasIncludedChanges=True)


def _select_file(w: FakeWorld, call: OpCall) -> None:
    w._set(selection__file=call.payload.get("path"), selection__diffShown=True, selection__diffCanExpand=True)


def _create_branch(w: FakeWorld, _call: OpCall) -> None:
    name = sanitize_ref(w.form_values("CreateBranchDialog")["name"])
    w.branches.add(name)
    w.checkout(name)


def _rename_branch(w: FakeWorld, _call: OpCall) -> None:
    new = sanitize_ref(w.form_values("RenameBranchDialog")["name"])
    w.branches.discard(w.current_branch)
    w.branches.add(new)
    w.current_branch = new


def _checkout(w: FakeWorld, call: OpCall) -> None:
    if "branch" in call.params:  # from the branch list; after Op.CreateBranch it is already checked out
        w.checkout(call.params["branch"])


def _toggle(path: str) -> Effect:
    def effect(w: FakeWorld, _c: OpCall) -> None:
        group, key = path.split(".")
        w.state[group][key] = not w.state[group][key]
    return effect


_EFFECTS: dict[str, Effect] = {
    "Op.CompleteWelcome": _set(app__welcomeCompleted=True),
    "Op.CreateRepository": _set(app__hasRepositories=True, repo__remoteStatus="unpublishedRepository",
                                repo__hasChanges=False, repo__hasIncludedChanges=False),
    "Op.AddLocalRepository": _set(app__hasRepositories=True),
    "Op.CloneRepository": _set(app__hasRepositories=True, repo__remoteStatus="upToDate", repo__hasChanges=False),
    "Op.RemoveRepository": _set(app__hasRepositories=False),
    "Op.PublishRepository": _set(repo__remoteStatus="upToDate"),
    "Op.PublishBranch": lambda w, c: (w.published.add(w.current_branch), w.checkout(w.current_branch)),
    "Op.LoadDiff": _by_action(diff_expandWholeFile=_set(selection__diffCanExpand=False),
                              diff_expand=lambda w, c: None,
                              commit_select=_set(selection__file=None, selection__diffShown=True,
                                                 selection__diffCanExpand=True),
                              default=_select_file),
    "Op.LoadCompare": _by_action(compare_branch_select=_set(history__comparing=True),
                                 compare_clear=_set(history__comparing=False)),
    "Op.ResolveConflictedFile": _by_action(conflict_undo=_set(repo__conflictedFiles=1),
                                           default=_set(repo__conflictedFiles=0)),
    "Op.UpdatePartialSelection": _by_action(changes_includeAll_toggle=_toggle("repo.hasIncludedChanges")),
    "Op.SetCommitOption": lambda w, c: c.payload["option"] == "allowEmpty" and _toggle("repo.allowEmptyCommit")(w, c),
    "Op.CreateBranch": _create_branch,
    "Op.RenameBranch": _rename_branch,
    "Op.CheckoutBranch": _checkout,
    "Op.StashAndCheckout": _seq(_set(**NO_CHANGES, repo__hasStash=True), _checkout),
    "Op.CreateTag": lambda w, c: (w.tags.add(sanitize_ref(w.form_values("CreateTagDialog")["name"])),
                                  w._set(selection__commitHasTag=True)),
    "Op.Commit": lambda w, c: (w._set(**NO_CHANGES, repo__canUndoCommit=True,
                                      repo__remoteStatus="ahead" if w.state["repo"]["branchPublished"]
                                      else w.state["repo"]["remoteStatus"]),
                               w.reset_form("CommitMessageForm")),
    "Op.AmendCommit": lambda w, c: (w._set(**NO_CHANGES, repo__amending=False, repo__remoteStatus="diverged"),
                                    w.reset_form("CommitMessageForm")),
    "Op.BeginAmend": lambda w, c: (w._set(repo__amending=True),
                                   w.edit_form("CommitMessageForm", summary="Previous commit message")),
    "Op.StopAmend": lambda w, c: (w._set(repo__amending=False), w.reset_form("CommitMessageForm")),
    "Op.UndoCommit": lambda w, c: (w._set(**SOME_CHANGES, repo__canUndoCommit=False),
                                   w.edit_form("CommitMessageForm", summary="Undone commit message")),
    "Op.Push": _set(repo__remoteStatus="upToDate", repo__canUndoCommit=False),
    "Op.ForcePush": _set(repo__remoteStatus="upToDate"),
    "Op.Pull": _set(repo__remoteStatus="upToDate"),
    "Op.StashAll": _set(**NO_CHANGES, repo__hasStash=True),
    "Op.RestoreStash": _set(**SOME_CHANGES, repo__hasStash=False),
    "Op.DiscardStash": _set(repo__hasStash=False),
    "Op.DiscardChanges": _set(**NO_CHANGES),
    "Op.Merge": _set(repo__remoteStatus="ahead"),
    "Op.ContinueOperation": _set(**NO_CHANGES, repo__operation=None, repo__remoteStatus="ahead"),
    "Op.AbortOperation": _set(repo__operation=None, repo__conflictedFiles=0),
}


# ───────────────────────────── form validators ─────────────────────────────

def sanitize_ref(name: str) -> str:
    """Roughly what GitHub Desktop does to branch and tag names: invalid runs become '-'."""
    clean = re.sub(r"[\s~^:?*\[\\]+", "-", name.strip())
    clean = re.sub(r"\.{2,}", ".", clean)
    return clean.strip("-./")


def _required(values: dict, *fields: str) -> dict:
    return {f: "Required" for f in fields if not str(values.get(f) or "").strip()}


def _ref_name(kind: str, verb: str, existing: Callable[[FakeWorld], set], rename: bool = False):
    def validate(w: FakeWorld, v: dict):
        raw = v.get("name") or ""
        clean = sanitize_ref(raw)
        errors, hints = {}, {}
        if not clean:
            errors["name"] = "Required"
        elif rename and clean == w.current_branch:
            errors["name"] = "Enter a new name"
        elif clean in existing(w):
            errors["name"] = f"A {kind} named {clean} already exists"
        elif clean != raw:
            hints["name"] = f"Will be {verb} as {clean}"
        return errors, hints
    return validate


def _branch_pick(w: FakeWorld, v: dict):
    b = v.get("branch")
    if not b:
        return {"branch": "Choose a branch"}, {}
    if b not in w.branches:
        return {"branch": f"Branch {b} no longer exists"}, {}
    if b == w.current_branch:
        return {"branch": f"Already on {b}"}, {}
    return {}, {}


def _identity(_w: FakeWorld, v: dict):
    errors = _required(v, "name", "email")
    if "email" not in errors and "@" not in v["email"]:
        errors["email"] = "Not an email address"
    return errors, {}


def _commit_message(_w: FakeWorld, v: dict):
    errors = _required(v, "summary")
    hints = {"summary": "Summary is longer than 50 characters"} if len(v.get("summary") or "") > 50 else {}
    return errors, hints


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
    "CreateBranchDialog": _ref_name("branch", "created", lambda w: w.branches),
    "RenameBranchDialog": _ref_name("branch", "renamed", lambda w: w.branches, rename=True),
    "CreateTagDialog": _ref_name("tag", "created", lambda w: w.tags),
    "MergeDialog": _branch_pick,
    "RebaseDialog": _branch_pick,
    "CherryPickDialog": _branch_pick,
    "SignInDialog": lambda w, v: ((_required(v, "host") if v.get("enterprise") else {}), {}),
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
