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
    """A signed-in user with one repository, uncommitted changes and default settings."""
    return {
        "app": {"welcomeCompleted": True, "hasRepositories": True},
        "repo": {"remoteStatus": "upToDate", "hasChanges": True, "amending": False, "operation": None},
        "selection": {"commitIsHead": True, "commitPushed": False},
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


_EFFECTS: dict[str, Callable[[FakeWorld, Any], None]] = {
    "Op.CompleteWelcome": _set_many(app__welcomeCompleted=True),
    "Op.CreateRepository": _set_many(app__hasRepositories=True, repo__remoteStatus="unpublishedRepository",
                                     repo__hasChanges=False),
    "Op.AddLocalRepository": _set_many(app__hasRepositories=True),
    "Op.CloneRepository": _set_many(app__hasRepositories=True, repo__remoteStatus="upToDate", repo__hasChanges=False),
    "Op.RemoveRepository": _set_many(app__hasRepositories=False),
    "Op.PublishRepository": _set_many(repo__remoteStatus="upToDate"),
    "Op.PublishBranch": _set_many(repo__remoteStatus="upToDate"),
    "Op.Commit": _set_many(repo__hasChanges=False, repo__remoteStatus="ahead"),
    "Op.AmendCommit": _set_many(repo__hasChanges=False, repo__amending=False, repo__remoteStatus="diverged"),
    "Op.BeginAmend": _set_many(repo__amending=True),
    "Op.StopAmend": _set_many(repo__amending=False),
    "Op.UndoCommit": _set_many(repo__hasChanges=True),
    "Op.Push": _set_many(repo__remoteStatus="upToDate"),
    "Op.ForcePush": _set_many(repo__remoteStatus="upToDate"),
    "Op.Pull": _set_many(repo__remoteStatus="upToDate"),
    "Op.StashAll": _set_many(repo__hasChanges=False),
    "Op.StashAndCheckout": _set_many(repo__hasChanges=False),
    "Op.RestoreStash": _set_many(repo__hasChanges=True),
    "Op.DiscardChanges": _set_many(repo__hasChanges=False),
    "Op.Merge": _set_many(repo__remoteStatus="ahead"),
    "Op.ContinueOperation": _set_many(repo__operation=None, repo__remoteStatus="ahead"),
    "Op.AbortOperation": _set_many(repo__operation=None),
}
