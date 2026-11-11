"""A fake GitDesk core for running docs/ux/gitdesk-ui.asl.json without git.

`FakeWorld` holds the live state that the machine reads (`$.app`, `$.repo`, `$.settings`,
`$.selection`). It also provides handlers for the `gitdesk:op/*` tasks. Those handlers change that
state the way the real operations would, roughly. Call `world.fail_next("Op.Push",
"Git.PushRejected")` to make the next call of an operation raise an error, which exercises the
Catch routes.
"""

from __future__ import annotations

import copy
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
            **kw,
        )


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
    "Op.CreateBranch": _set_many(repo__branchIsDefault=False, repo__branchPublished=False,
                                 repo__remoteStatus="unpublishedBranch"),
    "Op.CompleteWelcome": _set_many(app__welcomeCompleted=True),
    "Op.CreateRepository": _set_many(app__hasRepositories=True, repo__remoteStatus="unpublishedRepository",
                                     repo__hasChanges=False),
    "Op.AddLocalRepository": _set_many(app__hasRepositories=True),
    "Op.CloneRepository": _set_many(app__hasRepositories=True, repo__remoteStatus="upToDate", repo__hasChanges=False),
    "Op.RemoveRepository": _set_many(app__hasRepositories=False),
    "Op.PublishRepository": _set_many(repo__remoteStatus="upToDate"),
    "Op.PublishBranch": _set_many(repo__remoteStatus="upToDate", repo__branchPublished=True),
    "Op.Commit": _set_many(**NO_CHANGES, repo__canUndoCommit=True, repo__remoteStatus="ahead"),
    "Op.AmendCommit": _set_many(**NO_CHANGES, repo__amending=False, repo__remoteStatus="diverged"),
    "Op.BeginAmend": _set_many(repo__amending=True),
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
