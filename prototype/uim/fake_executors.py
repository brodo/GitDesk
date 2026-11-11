"""Fake executors for GitDesk: the IO side, injected into a uim.Host.

- FakeGit stands in for the Zig executors (git, files, network). It keeps a tiny in-memory
  repository and answers each request with results and a fresh "status" snapshot, the way the real
  executor re-reads `git status` after every operation.
- FakeShell stands in for platform effects a shell runs (clipboard, open in browser/editor, ...).

Long-running work: `git.hold("Op.CloneRepository")` makes the next such request stay in flight
(the executor returns DEFER). The test then reports progress with `host.progress(id, ...)`,
cancels with `host.cancel(id)`, or finishes it with `git.complete(request)`, which computes the
result at that moment (or `snapshot="start"` to deliver a snapshot taken when it started, the way
a slow request can arrive after a newer one).

`gitdesk_host()` wires them to a runtime with the routing a real bridge would use.
"""

from __future__ import annotations

import copy
import itertools
from dataclasses import dataclass, field
from pathlib import PurePosixPath
from typing import Any

from gitdesk_app import PAGE, REPOSITORY_OPS, SHELL_OPS, GitDeskApp
from uim import DEFER, Host, Machine, OpError, Request, Runtime

MACHINE_PATH = __import__("pathlib").Path(__file__).resolve().parents[2] / "docs" / "ux" / "gitdesk-ui.json"
_sha = (f"{n:07x}" for n in itertools.count(0x4e99f16))


@dataclass
class FakeRepo:
    path: str  # where it is on disk: this is what identifies a repository
    remote: bool = True
    branch: str = "main"
    default: str = "main"
    branches: list = field(default_factory=lambda: ["main", "feature-x"])
    published: set = field(default_factory=lambda: {"main", "feature-x"})
    ahead: int = 0
    behind: int = 0
    remote_ahead: int = 0  # commits on the remote that a fetch has not seen yet
    unpushed_tags: int = 0
    changes: list = field(default_factory=lambda: [{"path": "app.js", "kind": "modified"},
                                                   {"path": "notes.txt", "kind": "new"}])
    stash: list = field(default_factory=list)
    operation: str | None = None
    conflicts: list = field(default_factory=list)
    commits: list = field(default_factory=lambda: [
        {"sha": next(_sha), "summary": "Add app.js", "pushed": True, "tags": [], "files": []},
        {"sha": next(_sha), "summary": "Initial commit", "pushed": True, "tags": [], "files": []}])
    versions: Any = field(default_factory=lambda: itertools.count(1))  # snapshots are numbered per repository

    def status(self) -> dict:
        return {
            "version": next(self.versions), "totalCommits": len(self.commits),
            "repository": self.path, "branch": self.branch, "defaultBranch": self.default,
            "branches": list(self.branches), "published": sorted(self.published), "remote": self.remote,
            "ahead": self.ahead, "behind": self.behind, "unpushedTags": self.unpushed_tags,
            "changes": copy.deepcopy(self.changes), "stash": bool(self.stash), "operation": self.operation,
            "conflicts": list(self.conflicts),
            "commits": [_info(c) for c in self.commits[:PAGE]],
        }

    def commit(self, summary: str, files: list) -> dict:
        c = {"sha": next(_sha), "summary": summary, "pushed": False, "tags": [], "files": files}
        self.commits.insert(0, c)
        self.ahead += 1
        return c


def _info(commit: dict) -> dict:
    return {k: commit[k] for k in ("sha", "summary", "pushed", "tags")}


class FakeGit:
    """Answers core requests from an in-memory repository. `fail_next` injects errors."""

    def __init__(self, welcome_completed: bool = True, repositories: tuple = ("~/Documents/GitHub/gitdesk-ux-test",),
                 history: int = 0):
        self.welcome_completed = welcome_completed
        self.repos = {path: FakeRepo(path) for path in repositories}
        self.current = repositories[0] if repositories else None
        if history and self.current:  # a long history, for paging
            self.repo.commits = [{"sha": next(_sha), "summary": f"Commit {n}", "pushed": True, "tags": [],
                                  "files": []} for n in range(history, 0, -1)]
        self.identity = {"name": "Ada Lovelace", "email": "ada@example.com"}
        self.account = {"login": "ada"}
        self.requests: list[Request] = []
        self._failures: dict[str, list[tuple[str, str]]] = {}
        self._holds: dict[str, str] = {}          # op -> "start" | "end"
        self.held: dict[int, tuple[Request, Any]] = {}   # id -> (request, early snapshot or None)
        self.made_for: dict[int, str | None] = {}        # id -> the repository that was current then
        self.cancelled: list[Request] = []

    @property
    def repo(self) -> FakeRepo:
        return self.repos[self.current]

    def fail_next(self, op: str, error: str, cause: str = "injected by FakeGit") -> None:
        self._failures.setdefault(op, []).append((error, cause))

    def hold(self, op: str, snapshot: str = "end") -> None:
        """Keep the next request for `op` in flight until complete() (or cancel)."""
        self._holds[op] = snapshot

    def complete(self, request: Request) -> tuple[Any, OpError | None]:
        """Finish a held request now. Returns (result, error) for Host.finish."""
        _, early = self.held.pop(request.id)
        try:
            result = self._run(request)
        except OpError as e:
            return None, e
        if early is not None:
            result["status"] = early
        return result, None

    def cancel(self, request: Request) -> OpError | None:
        if request.id in self.held:
            self.held.pop(request.id)
            self.cancelled.append(request)
            return OpError("Cancelled", f"{request.op} was cancelled")
        return None

    def status(self) -> dict | None:
        return self.repo.status() if self.current else None

    def accept(self, req: Request) -> None:
        """A request arrived. It acts on the repository that is current now, even if it runs later."""
        self.made_for.setdefault(req.id, self.current)

    def __call__(self, req: Request) -> Any:
        self.accept(req)
        self.requests.append(req)
        if req.op in self._holds:
            when = self._holds.pop(req.op)
            self.held[req.id] = (req, self.status() if when == "start" and self.current else None)
            return DEFER
        return self._run(req)

    def _run(self, req: Request) -> Any:
        made_for, current = self.made_for.get(req.id, self.current), self.current
        if made_for == current or made_for is None or req.op in REPOSITORY_OPS:
            return self._run_here(req)
        if made_for not in self.repos:
            raise OpError("Git.NoRepository", f"{made_for} is no longer open")
        self.current = made_for  # the user switched repositories while the request was in flight
        try:
            return self._run_here(req)
        finally:
            self.current = current

    def _run_here(self, req: Request) -> Any:
        queued = self._failures.get(req.op)
        if queued:
            error, cause = queued.pop(0)
            if error == "Git.MergeConflict":
                self.repo.operation, self.repo.conflicts = "merge", ["app.js"]
                self.repo.changes = [{"path": "app.js", "kind": "modified"}]
            raise OpError(error, cause, {"status": self.status()} if self.current else None)
        handler = getattr(self, "op_" + req.op[3:], None)
        result = handler(req.payload) if handler else {}
        if self.current and "status" not in (result or {}):
            result = {**(result or {}), "status": self.status()}
        return result

    # ── app and repositories ──

    def op_LoadAppState(self, p):
        return {"welcomeCompleted": self.welcome_completed, "repositories": list(self.repos),
                "current": self.current, "account": self.account, "identity": dict(self.identity),
                "settings": {}}

    def op_CompleteWelcome(self, p):
        self.identity = {k: p[k] for k in ("name", "email")}
        self.welcome_completed = True
        return {}

    def op_SaveAppSettings(self, p):
        self.identity = {k: p[k] for k in ("name", "email")}
        return {}

    def op_SignIn(self, p):
        return {"account": {"login": "ada", "host": p.get("host") or "github.com"}}

    def _add(self, path, remote):
        if path in self.repos:
            raise OpError("Repository.Exists", f"{path} already holds a repository")
        self.repos[path] = FakeRepo(path, remote=remote, changes=[], published={"main"} if remote else set(),
                                    branches=["main"])
        self.current = path
        return {"repository": path}

    def op_CreateRepository(self, p):
        return self._add(f"{p['path']}/{p['name']}", remote=False)

    def op_AddLocalRepository(self, p):
        if p["path"] in self.repos:  # already in the list: show it
            self.current = p["path"]
            return {"repository": p["path"]}
        return self._add(p["path"], remote=False)

    def op_CloneRepository(self, p):
        return self._add(f"{p['path']}/{PurePosixPath(p['source']).name}", remote=True)

    def op_SwitchRepository(self, p):
        self.current = p["repository"]
        return {"repository": self.current}

    def op_RemoveRepository(self, p):
        self.repos.pop(p["repository"], None)
        self.current = next(iter(self.repos), None)
        return {"repositories": list(self.repos), "status": self.status()} if self.current else {"repositories": []}

    def op_PublishRepository(self, p):
        self.repo.remote = True
        self.repo.published.add(self.repo.branch)
        for c in self.repo.commits:
            c["pushed"] = True
        self.repo.ahead = 0

    # ── remote ──

    def op_Fetch(self, p):
        self.repo.behind += self.repo.remote_ahead
        self.repo.remote_ahead = 0

    def op_Pull(self, p):
        self.repo.behind = 0

    def op_Push(self, p):
        if self.repo.behind or self.repo.remote_ahead:
            raise OpError("Git.PushRejected", "Updates were rejected because the remote contains work you do not have",
                          {"status": self.status()})
        self._pushed()

    def op_ForcePush(self, p):
        self.repo.behind = 0
        self._pushed()

    def op_PublishBranch(self, p):
        self.repo.published.add(self.repo.branch)
        self._pushed()

    def _pushed(self):
        self.repo.ahead = self.repo.unpushed_tags = 0
        for c in self.repo.commits:
            c["pushed"] = True

    # ── branches ──

    def op_CreateBranch(self, p):
        if p["name"] in self.repo.branches:
            raise OpError("Git.RefExists", f"a branch named {p['name']} already exists")
        self.repo.branches.append(p["name"])

    def _checkout(self, branch, stash):
        if stash and self.repo.changes:
            self.repo.stash, self.repo.changes = self.repo.changes, []
        self.repo.branch = branch
        self.repo.ahead = self.repo.behind = 0

    def op_CheckoutBranch(self, p):
        self._checkout(p["branch"], stash=False)

    def op_StashAndCheckout(self, p):
        self._checkout(p["branch"], stash=True)

    def op_RenameBranch(self, p):
        r = self.repo
        r.branches = [p["to"] if b == p["from"] else b for b in r.branches]
        r.branch = p["to"] if r.branch == p["from"] else r.branch

    def op_DeleteBranch(self, p):
        r = self.repo
        if p["branch"] not in r.branches:
            raise OpError("Git.RefNotFound", f"there is no branch named {p['branch']}")
        if p["branch"] == r.default:
            raise OpError("Git.DefaultBranch", f"{r.default} is the default branch")
        r.branches.remove(p["branch"])
        r.published.discard(p["branch"])
        if r.branch == p["branch"]:  # GitHub Desktop switches to the default branch first
            self._checkout(r.default, stash=False)

    def op_Merge(self, p):
        self.repo.commit(f"Merge branch '{p['branch']}' into {self.repo.branch}", [])

    def op_Rebase(self, p):
        self.repo.ahead += 1

    def op_CherryPick(self, p):
        self.repo.commit("Cherry-picked commit", [])

    def op_ResolveConflictedFile(self, p):
        r = self.repo
        if p["choice"] == "undo":  # choices: ours, theirs, undo
            r.conflicts = sorted(set(r.conflicts) | {p["path"]})
        else:
            r.conflicts = [c for c in r.conflicts if c != p["path"]]

    def op_ContinueOperation(self, p):
        r = self.repo
        r.operation, r.conflicts, r.changes = None, [], []
        r.commit(f"Merge into {r.branch}", [])

    def op_AbortOperation(self, p):
        r = self.repo
        r.operation, r.conflicts, r.changes = None, [], []

    # ── working tree and commits ──

    def op_LoadDiff(self, p):
        return {"diff": {"path": p.get("path"), "canExpand": not p.get("wholeFile", False)}}

    def op_LoadHistory(self, p):
        commits = self.repo.commits
        return {"commits": [_info(c) for c in commits[p["offset"]:p["offset"] + p["limit"]]],
                "total": len(commits)}

    def op_LoadCompare(self, p):
        return {"ahead": [c["sha"] for c in self.repo.commits if not c["pushed"]], "behind": []}

    def op_Commit(self, p):
        r = self.repo
        files = [c for c in r.changes if c["path"] in p["paths"]]
        r.changes = [c for c in r.changes if c["path"] not in p["paths"]]
        r.commit(p["summary"], files)

    def op_AmendCommit(self, p):
        r = self.repo
        head = r.commits[0]
        if head["pushed"]:
            head["pushed"] = False
            r.ahead, r.behind = 1, 1
        head["summary"] = p["summary"]
        r.changes = [c for c in r.changes if c["path"] not in p["paths"]]

    def op_UndoCommit(self, p):
        r = self.repo
        head = r.commits.pop(0)
        r.changes = head["files"] + r.changes
        r.ahead = max(0, r.ahead - 1)
        return {"message": head["summary"]}

    def op_GenerateCommitMessage(self, p):
        return {"summary": "Update " + ", ".join(p["paths"])}

    def op_StashAll(self, p):
        self.repo.stash, self.repo.changes = self.repo.changes, []

    def op_RestoreStash(self, p):
        self.repo.changes, self.repo.stash = self.repo.changes + self.repo.stash, []

    def op_DiscardStash(self, p):
        self.repo.stash = []

    def op_DiscardChanges(self, p):
        r = self.repo
        if p.get("all"):
            r.changes = []
        elif "paths" in p:
            r.changes = [c for c in r.changes if c["path"] not in p["paths"]]

    def op_IgnorePath(self, p):
        r = self.repo
        pattern = p["pattern"]
        keep = [c for c in r.changes if not (c["path"] == pattern or (pattern.startswith("*") and
                                                                      c["path"].endswith(pattern[1:])))]
        r.changes = keep + [{"path": ".gitignore", "kind": "modified"}]

    def op_CreateTag(self, p):
        r = self.repo
        commit = next((c for c in r.commits if c["sha"] == p["sha"]), r.commits[0])
        commit["tags"].append(p["name"])
        r.unpushed_tags += 1

    def op_DeleteTag(self, p):
        for c in self.repo.commits:
            if c["sha"] == p["sha"]:
                c["tags"] = []


class FakeShell:
    """Platform effects: records what would have happened."""

    def __init__(self):
        self.clipboard = ""
        self.opened: list[dict] = []
        self.requests: list[Request] = []

    def __call__(self, req: Request) -> Any:
        self.requests.append(req)
        if req.op == "Op.CopyToClipboard":
            self.clipboard = req.payload["text"]
        elif req.op in ("Op.OpenExternal", "Op.OpenConflictExternally"):
            self.opened.append(req.payload)
        return {}


def route(req: Request) -> str:
    return "shell" if req.op in SHELL_OPS else "git"


def gitdesk_host(git: FakeGit | None = None, shell: FakeShell | None = None,
                 app: GitDeskApp | None = None, machine: Machine | None = None) -> Host:
    runtime = Runtime(machine or Machine.load(MACHINE_PATH), app or GitDeskApp())
    return Host(runtime, {"git": git or FakeGit(), "shell": shell or FakeShell()}, route)
