"""GitDesk's app core: the project-specific, side-effect-free part (see docs/architecture.md).

It owns the model and implements the uim.App hooks:
- state()       projects the model to the live state that docs/ux/gitdesk-ui.json's conditions read
- prepare()     turns an operation into one effect request (or None when no IO is needed)
- apply*()      reducers: fold effect results and errors into the model
- view_model()  what each view renders
- forms         validators and per-view form setup (the shells send field edits via edit_form)

No IO happens here. Git facts arrive as data from executors, in this shape ("status"):

    {"version": int, "repository": str, "branch": str, "defaultBranch": str, "branches": [str], "published": [str],
     "remote": bool, "ahead": int, "behind": int, "unpushedTags": int,
     "changes": [{"path": str, "kind": "new" | "modified" | "deleted"}],
     "stash": bool, "operation": null | "merge" | "rebase" | "cherryPick", "conflicts": [str],
     "commits": [{"sha": str, "summary": str, "pushed": bool, "tags": [str]}],   # first page, newest first
     "totalCommits": int}

The JSON Schema of this snapshot is $defs.Status in docs/ux/gitdesk-ui.json. A repository is
identified by its path: "repository", here and in every param, payload and request, is that path;
the name shown is its last part. Versions count per
repository. A snapshot with a lower version than the one the model holds for that repository is
stale (a slow request finished after a newer one) and is ignored. So is a snapshot of a repository
that is not the current one, and the whole outcome of a request that was made for another
repository than the current one.
"""

from __future__ import annotations

import copy
import re
from pathlib import PurePosixPath
from typing import Any, Callable

from uim import App, Frame, OpCall, OpError

PROMPTS = [
    "removingRepositories", "discardingChanges", "discardingChangesPermanently", "discardingStash",
    "checkingOutCommit", "forcePushing", "undoCommit", "overridingCommitMessage",
    "removingWorktrees", "committingHiddenChanges",
]
EMPTY_STATUS = {"version": 0, "totalCommits": 0, "repository": None, "branch": "main", "defaultBranch": "main", "branches": ["main"],
                "published": [], "remote": False, "ahead": 0, "behind": 0, "unpushedTags": 0, "changes": [],
                "stash": False, "operation": None, "conflicts": [], "commits": []}

# Operations the core does without IO: the runtime applies them right away.
PURE_OPS = {"Op.UpdatePartialSelection", "Op.SetCommitOption", "Op.SetMergeStrategy", "Op.BeginAmend",
            "Op.StopAmend"}
# Operations a shell runs (platform effects). Everything else goes to the Zig executors.
SHELL_OPS = {"Op.OpenExternal", "Op.CopyToClipboard", "Op.RequestNotificationPermission",
             "Op.OpenConflictExternally"}
SUBMITS = ("dialog.submit", "commit.submit")
# Operations that talk to the remote: while one runs, the toolbar shows the remote as busy.
REMOTE_OPS = {"Op.Fetch", "Op.Pull", "Op.Push", "Op.ForcePush", "Op.PublishBranch", "Op.PublishRepository",
              "Op.CloneRepository"}
# Operations whose result says which repository is current. Their reducer runs before the status
# of the result is taken, because that status belongs to the new repository.
REPOSITORY_OPS = {"Op.LoadAppState", "Op.CreateRepository", "Op.AddLocalRepository", "Op.CloneRepository",
                  "Op.SwitchRepository", "Op.RemoveRepository"}
CHECKOUT_OPS = {"Op.CheckoutBranch", "Op.StashAndCheckout"}
PAGE = 50  # commits per history page


def initial_model() -> dict:
    return {
        "welcomeCompleted": False, "repositories": [], "current": None, "account": None,
        "identity": {"name": "", "email": ""},
        "settings": {"prompts": {p: True for p in PROMPTS}, "branchSwitchBehavior": "ask"},
        "status": None,
        "excluded": set(), "amending": False, "allowEmptyCommit": False, "commitOptions": set(),
        "canUndoCommit": False, "mergeStrategy": "merge",
        "selection": {"file": None, "diffShown": False, "diffCanExpand": False, "commit": None},
        "history": {"comparing": False, "compareBranch": None, "tab": "behind", "ahead": [], "behind": [],
                    "commits": [], "total": 0},
        "createdBranch": None,  # set by Op.CreateBranch for the checkout that follows it
        "menuBranch": None,  # the branch of the open BranchContextMenu: branch actions act on it
        "inflight": {},   # request id -> {"op", "task": name | None, "progress": data | None, "repository"}
        "notice": None,   # the last failure of a task or a concurrent operation, shown as a banner
        "diffSettings": {"layout": "unified", "hideWhitespace": False},
        "forms": {},
    }


class GitDeskApp(App):
    def __init__(self, model: dict | None = None):
        self.m = model or initial_model()
        self.reset_form("CommitMessageForm")

    # ── live state (what conditions read) ──────────────────────

    @property
    def status(self) -> dict:
        return self.m["status"] or EMPTY_STATUS

    def included(self) -> list[str]:
        return [c["path"] for c in self.status["changes"] if c["path"] not in self.m["excluded"]]

    def remote_status(self) -> str:
        s = self.status
        if REMOTE_OPS & {made["op"] for made in self.m["inflight"].values()}:
            return "busy"
        if not s["remote"]:
            return "unpublishedRepository"
        if s["branch"] not in s["published"]:
            return "unpublishedBranch"
        ahead = s["ahead"] > 0 or s["unpushedTags"] > 0
        if ahead and s["behind"]:
            return "diverged"
        return "ahead" if ahead else "behind" if s["behind"] else "upToDate"

    def selected_commit(self) -> dict | None:
        sha = self.m["selection"]["commit"]
        return next((c for c in self.m["history"]["commits"] if c["sha"] == sha), None)

    def state(self) -> dict:
        s, m = self.status, self.m
        commit = self.selected_commit()
        head = s["commits"][0]["sha"] if s["commits"] else None
        return {
            "app": {"welcomeCompleted": m["welcomeCompleted"], "hasRepositories": bool(m["repositories"])},
            "repo": {
                "remoteStatus": self.remote_status(),
                "hasChanges": bool(s["changes"]), "hasIncludedChanges": bool(self.included()),
                "allowEmptyCommit": m["allowEmptyCommit"], "amending": m["amending"],
                "canUndoCommit": m["canUndoCommit"], "hasStash": s["stash"], "operation": s["operation"],
                "conflictedFiles": len(s["conflicts"]), "branchIsDefault": s["branch"] == s["defaultBranch"],
                "actsOnDefaultBranch": (m["menuBranch"] or s["branch"]) == s["defaultBranch"],
                "branchPublished": s["branch"] in s["published"], "hasGitHubRemote": s["remote"],
            },
            "selection": {
                "file": m["selection"]["file"], "diffShown": m["selection"]["diffShown"],
                "diffCanExpand": m["selection"]["diffCanExpand"],
                "commitIsHead": commit is not None and commit["sha"] == head,
                "commitPushed": bool(commit and commit["pushed"]),
                "commitHasTag": bool(commit and commit["tags"]),
            },
            "history": {"comparing": m["history"]["comparing"],
                        "hasMore": len(m["history"]["commits"]) < m["history"]["total"]},
            "settings": copy.deepcopy(m["settings"]),
            # A form publishes its validity, errors and hints; its values stay here (format section 8).
            "forms": {f: {k: copy.deepcopy(v) for k, v in st.items() if k != "values"} for f, st in m["forms"].items()},
        }

    # ── forms ──────────────────────────────────────────────────

    def edit(self, form: str, fields: dict) -> None:
        self.edit_form(form, **fields)

    def edit_form(self, form: str, **values: Any) -> dict:
        """A field edit from the shell (not a machine action); reducers use it too."""
        return self._validate(form, {**self.m["forms"][form]["values"], **values})

    def reset_form(self, form: str, **overrides: Any) -> dict:
        return self._validate(form, {**copy.deepcopy(INITIAL_FORMS[form]), **overrides})

    def form_values(self, form: str) -> dict:
        return self.m["forms"][form]["values"]

    def _validate(self, form: str, values: dict) -> dict:
        errors, hints = VALIDATORS[form](self, values)
        self.m["forms"][form] = {"valid": not errors, "errors": errors, "hints": hints, "values": values}
        return self.m["forms"][form]

    def on_open(self, frame: Frame) -> None:
        if frame.view in INITIAL_FORMS and frame.view != "CommitMessageForm":
            initial = INITIAL_FORMS[frame.view]
            prefill = {k: v for k, v in frame.params.items() if k in initial}
            if frame.view in ("WelcomeConfigureGit", "AppSettingsDialog"):
                prefill = {**self.m["identity"], **prefill}  # from git config, loaded at start
            self.reset_form(frame.view, **prefill)
        if frame.view == "CommitContextMenu":
            self.m["selection"]["commit"] = frame.params.get("sha")
        if frame.view == "BranchContextMenu":
            self.m["menuBranch"] = frame.params.get("branch")

    def on_close(self, frame: Frame) -> None:
        if frame.view == "BranchContextMenu":
            self.m["menuBranch"] = None
        if frame.view in INITIAL_FORMS and frame.view != "CommitMessageForm":
            self.m["forms"].pop(frame.view, None)
        if frame.view == "SwitchBranchDialog":
            self.m["createdBranch"] = None  # the checkout it asked about is over, or was cancelled

    # ── operations → effect requests ───────────────────────────

    def prepare(self, call: OpCall) -> dict | None:
        form = OP_FORMS.get(call.op)
        if form and call.action in SUBMITS:
            checked = self._validate(form, self.form_values(form))  # re-check: the model may have changed
            if not checked["valid"]:
                raise OpError("Form.Invalid", "; ".join(checked["errors"].values()))
        if self._is_local(call):
            return None
        build = REQUESTS.get(call.op)
        request = build(self, call) if build else {}
        self.m["inflight"][call.id] = {"op": call.op, "task": call.task, "progress": None,
                                       "repository": self.m["current"]}
        return request

    def subject(self, call: OpCall) -> dict:
        """Every request names the repository that was current when it was made, if any."""
        return {"repository": self.m["current"]} if self.m["current"] else {}

    @staticmethod
    def _is_local(call: OpCall) -> bool:
        """The app core does this call itself: no request leaves the core."""
        return call.op in PURE_OPS or (call.op == "Op.LoadCompare" and call.action != "compare.branch.select")

    # ── reducers ───────────────────────────────────────────────

    def _for_another_repository(self, call: OpCall) -> bool:
        """Take the request off the in-flight list. True if its outcome says nothing about what is
        shown now: it was made for a repository that is no longer the current one, or the user has
        since abandoned what it was for."""
        if self._is_local(call):
            return False  # no request was made; one of the same operation may still be in flight
        made = self.m["inflight"].pop(call.id, None)
        if made is None:
            return False
        return made.get("abandoned", False) or (call.op not in REPOSITORY_OPS and made["repository"] != self.m["current"])

    def apply(self, call: OpCall, result: Any) -> None:
        if self._for_another_repository(call):
            return
        if self.m["notice"] and self.m["notice"]["op"] == call.op:
            self.m["notice"] = None  # it worked this time
        result = result or {}
        reducer = REDUCERS.get(call.op)
        if reducer and call.op in REPOSITORY_OPS:
            reducer(self, call, result)
        if "status" in result:
            self._take_status(result["status"])
        if reducer and call.op not in REPOSITORY_OPS:
            reducer(self, call, result)

    def apply_error(self, call: OpCall, error: OpError) -> None:
        if self._for_another_repository(call):
            return
        if call.op in CHECKOUT_OPS and "SwitchBranchDialog" not in call.stack:
            self.m["createdBranch"] = None
        if call.mode == "concurrent" and error.name not in ("Cancelled", "Superseded"):  # no dialog shows these
            self.m["notice"] = {"op": call.op, "task": call.task, "error": error.name, "cause": error.cause}
        if isinstance(error.data, dict) and "status" in error.data:
            self._take_status(error.data["status"])

    def on_progress(self, call: OpCall, data: Any) -> None:
        if call.id in self.m["inflight"]:
            self.m["inflight"][call.id]["progress"] = copy.deepcopy(data)

    def on_external(self, kind: str, data: Any) -> None:
        if kind == "status":
            self._take_status(data)
        elif kind == "settings":
            self.m["settings"] = {**self.m["settings"], **data}

    def _take_status(self, status: dict) -> None:
        if status["repository"] != self.m["current"]:
            return  # of a repository that is not shown, e.g. a file watcher that reports late
        held = self.m["status"]
        if held is not None and held["repository"] == status["repository"] \
                and status.get("version", 0) < held.get("version", 0):
            return  # stale: a slower request finished after a newer snapshot arrived
        self.m["status"] = copy.deepcopy(status)
        page, loaded = status["commits"], self.m["history"]["commits"]
        if [c["sha"] for c in loaded[:len(page)]] == [c["sha"] for c in page]:
            loaded[:len(page)] = copy.deepcopy(page)  # same history: keep the pages loaded so far
        else:
            self.m["history"]["commits"] = copy.deepcopy(page)  # history changed: start from the first page
        self.m["history"]["total"] = status.get("totalCommits", 0)
        paths = {c["path"] for c in status["changes"]}
        self.m["excluded"] &= paths
        sel = self.m["selection"]
        if sel["file"] is not None and sel["file"] not in paths:
            sel.update(file=None, diffShown=False, diffCanExpand=False)
        for form in ("CreateBranchDialog", "RenameBranchDialog", "CreateTagDialog", "MergeDialog",
                     "RebaseDialog", "CherryPickDialog"):
            if form in self.m["forms"]:
                self._validate(form, self.form_values(form))  # live re-validation against new facts

    # ── view models ────────────────────────────────────────────

    def view_model(self, frame: Frame) -> dict:
        build = VIEW_MODELS.get(frame.view)
        vm = build(self, frame) if build else {}
        if self.m["inflight"]:
            vm["activity"] = [{"id": id_, "op": info["op"], "task": info["task"], "progress": info["progress"]}
                              for id_, info in self.m["inflight"].items()]
        if self.m["notice"]:
            vm["notice"] = copy.deepcopy(self.m["notice"])
        form = FORM_OF_VIEW.get(frame.view)
        if form and form in self.m["forms"]:
            vm["form"] = copy.deepcopy(self.m["forms"][form])
        return vm

    def slice(self, frame: Frame, name: str, offset: int, limit: int) -> list:
        """The commits loaded so far; the view model says how many there are and are loaded."""
        if frame.view == "HistoryView" and name == "commits":
            return copy.deepcopy(self.m["history"]["commits"][offset:offset + limit])
        return super().slice(frame, name, offset, limit)


# ───────────────────────────── request builders ─────────────────────────────

def _form(name: str) -> Callable[[GitDeskApp, OpCall], dict]:
    return lambda app, call: copy.deepcopy(app.form_values(name))


def _branch_of(app: GitDeskApp, call: OpCall) -> str:
    """The branch an operation acts on: the one picked in the UI, or the current one."""
    return call.params.get("branch") or app.status["branch"]


def _checkout_target(app: GitDeskApp, call: OpCall) -> str:
    """The branch to check out: the one picked in the UI, or the one Op.CreateBranch just created
    (Op.CreateBranch continues with the checkout; nothing else reads the created branch)."""
    return call.params.get("branch") or app.m["createdBranch"] or app.status["branch"]


def _load_diff(app: GitDeskApp, call: OpCall) -> dict:
    sel, p = app.m["selection"], call.params
    if call.action == "commit.select":
        return {"kind": "commits", "shas": p["shas"]}
    if call.action in ("diff.expand", "diff.expandWholeFile"):
        return {"kind": "expand", "path": sel["file"], "hunk": p.get("hunk"), "direction": p.get("direction"),
                "wholeFile": call.action == "diff.expandWholeFile"}
    kind = {"commitFile.select": "commit", "stashFile.select": "stash"}.get(call.action, "working")
    return {"kind": kind, "path": p["path"]}


def _discard(app: GitDeskApp, call: OpCall) -> dict:
    p = call.params
    if "from" in p:
        return {"path": p["path"], "from": p["from"], "to": p["to"]}
    if "path" in p:
        return {"paths": [p["path"]]}
    return {"all": True}


def _merge(app: GitDeskApp, call: OpCall) -> dict:
    if call.action == "compare.merge":
        return {"branch": app.m["history"]["compareBranch"], "strategy": app.m["mergeStrategy"]}
    if call.params.get("mergeFrom") == "default":
        return {"branch": app.status["defaultBranch"], "strategy": "merge"}
    return copy.deepcopy(app.form_values("MergeDialog"))


def repository_name(path: str | None) -> str | None:
    """What a repository is called in the UI: the last part of its path."""
    return PurePosixPath(path).name if path else None


def _copy(app: GitDeskApp, call: OpCall) -> dict:
    p, s = call.params, app.status
    repository = p.get("repository") or s["repository"]
    text = {"repository.copyName": repository_name(repository),
            "repository.copyPath": repository,
            "branch.copyName": _branch_of(app, call),
            "commit.copySha": p.get("sha"),
            "commit.copyTag": ", ".join((app.selected_commit() or {}).get("tags", [])),
            "file.copyPath": p.get("path"), "file.copyRelativePath": p.get("path"),
            "diff.copy": p.get("text", "")}.get(call.action, "")
    return {"text": text}


REQUESTS: dict[str, Callable[[GitDeskApp, OpCall], dict]] = {
    "Op.CompleteWelcome": _form("WelcomeConfigureGit"),
    "Op.SaveAppSettings": _form("AppSettingsDialog"),
    "Op.SignIn": lambda app, call: (copy.deepcopy(app.form_values("SignInDialog"))
                                    if "SignInDialog" in app.m["forms"] else {"enterprise": False}),
    "Op.CreateRepository": _form("CreateRepositoryDialog"),
    "Op.AddLocalRepository": _form("AddLocalRepositoryDialog"),
    "Op.CloneRepository": _form("CloneRepositoryDialog"),
    "Op.PublishRepository": _form("PublishRepositoryDialog"),
    "Op.SaveRepositorySettings": _form("RepositorySettingsDialog"),
    "Op.SetRepositoryAlias": lambda app, call: {"repository": call.params.get("repository"),
                                                **app.form_values("CreateAliasDialog")},
    "Op.AddWorktree": _form("AddWorktreeDialog"),
    "Op.RemoveRepository": lambda app, call: {"repository": call.params.get("repository") or app.m["current"],
                                              "moveToTrash": call.payload.get("moveToTrash", False)},
    "Op.SwitchRepository": lambda app, call: {"repository": call.params["repository"]},
    "Op.SwitchWorktree": lambda app, call: {"worktree": call.params["worktree"]},
    "Op.RemoveWorktree": lambda app, call: {"worktree": call.params.get("worktree")},
    "Op.Fetch": lambda app, call: {"branch": app.status["branch"]},
    "Op.Pull": lambda app, call: {"branch": app.status["branch"]},
    "Op.Push": lambda app, call: {"branch": app.status["branch"]},
    "Op.ForcePush": lambda app, call: {"branch": app.status["branch"]},
    "Op.PublishBranch": lambda app, call: {"branch": app.status["branch"]},
    "Op.CreateBranch": lambda app, call: {"name": sanitize_ref(app.form_values("CreateBranchDialog")["name"]),
                                          "from": call.params.get("sha")},
    "Op.CheckoutBranch": lambda app, call: {"branch": _checkout_target(app, call), "stash": False},
    "Op.StashAndCheckout": lambda app, call: {"branch": _checkout_target(app, call), "stash": True},
    "Op.CheckoutPullRequest": lambda app, call: {"number": call.params["number"]},
    "Op.RenameBranch": lambda app, call: {"from": _branch_of(app, call),
                                          "to": sanitize_ref(app.form_values("RenameBranchDialog")["name"])},
    "Op.DeleteBranch": lambda app, call: {"branch": _branch_of(app, call),
                                          "deleteRemote": call.payload.get("deleteRemote", False)},
    "Op.Merge": _merge,
    "Op.Rebase": lambda app, call: {"onto": app.form_values("RebaseDialog")["branch"]},
    "Op.CherryPick": lambda app, call: {"shas": call.params.get("shas") or [call.params.get("sha")],
                                        "branch": app.form_values("CherryPickDialog")["branch"]
                                        if "CherryPickDialog" in app.m["forms"] else call.params.get("onto")},
    "Op.ResolveConflictedFile": lambda app, call: {"path": call.params["path"], "choice": {
        "conflict.useOurs": "ours", "conflict.useTheirs": "theirs", "conflict.undo": "undo"}[call.action]},
    "Op.LoadDiff": _load_diff,
    "Op.LoadCompare": lambda app, call: {"branch": call.params["branch"]},
    "Op.LoadHistory": lambda app, call: {"offset": len(app.m["history"]["commits"]), "limit": PAGE},
    "Op.LoadPullRequestPreview": lambda app, call: {"base": call.params.get("branch", app.status["defaultBranch"])},
    "Op.SaveDiffSettings": lambda app, call: (
        {"layout": call.params["layout"]} if call.action == "diffSettings.layout.set"
        else {"hideWhitespace": not app.m["diffSettings"]["hideWhitespace"]}),
    "Op.DiscardChanges": _discard,
    "Op.IgnorePath": lambda app, call: {"pattern": call.params["path"] if call.action == "changes.file.ignore"
                                        else "*" + (re.search(r"\.[^./]+$", call.params["path"]) or [""])[0]},
    "Op.GenerateCommitMessage": lambda app, call: {"paths": app.included()},
    "Op.Commit": lambda app, call: {**app.form_values("CommitMessageForm"), "paths": app.included(),
                                    "allowEmpty": app.m["allowEmptyCommit"],
                                    "options": sorted(app.m["commitOptions"])},
    "Op.AmendCommit": lambda app, call: {**app.form_values("CommitMessageForm"), "paths": app.included()},
    "Op.ResetToCommit": lambda app, call: {"sha": call.params["sha"]},
    "Op.CheckoutCommit": lambda app, call: {"sha": call.params["sha"]},
    "Op.RevertCommit": lambda app, call: {"sha": call.params["sha"]},
    "Op.ReorderCommits": lambda app, call: {"shas": call.params["shas"], "onto": call.params.get("onto")},
    "Op.SquashCommits": lambda app, call: {"shas": call.params["shas"], "onto": call.params.get("onto")},
    "Op.CreateTag": lambda app, call: {"name": sanitize_ref(app.form_values("CreateTagDialog")["name"]),
                                       "sha": call.params.get("sha")},
    "Op.DeleteTag": lambda app, call: {"sha": call.params.get("sha")},
    # shell effects
    "Op.OpenExternal": lambda app, call: {"what": call.action, **call.params},
    "Op.CopyToClipboard": _copy,
    "Op.OpenConflictExternally": lambda app, call: {"how": call.action, "path": call.params.get("path")},
}


# ───────────────────────────── reducers ─────────────────────────────

def _load_app_state(app: GitDeskApp, call: OpCall, r: dict) -> None:
    for key in ("welcomeCompleted", "repositories", "current", "account", "identity"):
        if key in r:
            app.m[key] = copy.deepcopy(r[key])
    app.m["settings"] = {**app.m["settings"], **r.get("settings", {})}


def _repository_added(app: GitDeskApp, call: OpCall, r: dict) -> None:
    if r.get("repository") and r["repository"] not in app.m["repositories"]:
        app.m["repositories"].append(r["repository"])
    app.m["current"] = r.get("repository", app.m["current"])


def _load_diff_result(app: GitDeskApp, call: OpCall, r: dict) -> None:
    d = r.get("diff", {})
    sel = app.m["selection"]
    sel.update(diffShown=True, diffCanExpand=bool(d.get("canExpand")))
    if call.action != "commit.select" and "path" in d:
        sel["file"] = d["path"]
    elif call.action == "commit.select":
        sel["file"] = None


def _compare(app: GitDeskApp, call: OpCall, r: dict) -> None:
    h = app.m["history"]
    if call.action == "compare.branch.select":
        h.update(comparing=True, compareBranch=call.params["branch"], ahead=r.get("ahead", []),
                 behind=r.get("behind", []))
    elif call.action == "compare.clear":
        h.update(comparing=False, compareBranch=None, ahead=[], behind=[])
        for made in app.m["inflight"].values():
            if made["op"] == call.op:
                made["abandoned"] = True  # a comparison still loading must not reopen it
    else:
        h["tab"] = call.action.rsplit(".", 1)[1]


def _partial(app: GitDeskApp, call: OpCall, r: dict) -> None:
    paths = {c["path"] for c in app.status["changes"]}
    if call.action == "changes.includeAll.toggle":
        app.m["excluded"] = set() if app.m["excluded"] else paths
    elif call.action == "changes.file.toggleInclude":
        app.m["excluded"] ^= {call.params["path"]}


def _commit_option(app: GitDeskApp, call: OpCall, r: dict) -> None:
    option = call.params["option"]
    if option == "allowEmpty":
        app.m["allowEmptyCommit"] = not app.m["allowEmptyCommit"]
    else:
        app.m["commitOptions"] ^= {option}


def _committed(app: GitDeskApp, call: OpCall, r: dict) -> None:
    app.m.update(canUndoCommit=call.op == "Op.Commit", amending=False, excluded=set())
    app.m["selection"].update(file=None, diffShown=False, diffCanExpand=False)
    app.reset_form("CommitMessageForm")


REDUCERS: dict[str, Callable[[GitDeskApp, OpCall, dict], None]] = {
    "Op.LoadAppState": _load_app_state,
    "Op.CompleteWelcome": lambda app, call, r: app.m.update(welcomeCompleted=True,
                                                            identity=copy.deepcopy(app.form_values("WelcomeConfigureGit"))),
    "Op.SignIn": lambda app, call, r: app.m.update(account=r.get("account")),
    "Op.SignOut": lambda app, call, r: app.m.update(account=None),
    "Op.SaveAppSettings": lambda app, call, r: app.m.update(
        identity={k: app.form_values("AppSettingsDialog")[k] for k in ("name", "email")}),
    "Op.CreateRepository": _repository_added,
    "Op.AddLocalRepository": _repository_added,
    "Op.CloneRepository": _repository_added,
    "Op.SwitchRepository": _repository_added,
    "Op.RemoveRepository": lambda app, call, r: app.m.update(
        repositories=copy.deepcopy(r.get("repositories", [])),
        current=(r.get("repositories") or [None])[0],
        status=app.m["status"] if r.get("repositories") else None),
    "Op.LoadDiff": _load_diff_result,
    "Op.LoadHistory": lambda app, call, r: app.m["history"].update(
        commits=app.m["history"]["commits"] + [c for c in r["commits"]
                                               if c["sha"] not in {x["sha"] for x in app.m["history"]["commits"]}],
        total=r["total"]),
    "Op.LoadCompare": _compare,
    "Op.UpdatePartialSelection": _partial,
    "Op.SetCommitOption": _commit_option,
    "Op.SetMergeStrategy": lambda app, call, r: app.m.update(mergeStrategy=call.params["strategy"]),
    "Op.BeginAmend": lambda app, call, r: (
        app.m.update(amending=True),
        app.edit_form("CommitMessageForm", summary=(app.status["commits"] or [{"summary": ""}])[0]["summary"])),
    "Op.StopAmend": lambda app, call, r: (app.m.update(amending=False), app.reset_form("CommitMessageForm")),
    "Op.Commit": _committed,
    "Op.AmendCommit": _committed,
    "Op.UndoCommit": lambda app, call, r: (app.m.update(canUndoCommit=False),
                                           app.edit_form("CommitMessageForm", summary=r.get("message", ""))),
    "Op.CreateBranch": lambda app, call, r: app.m.update(createdBranch=sanitize_ref(
        app.form_values("CreateBranchDialog")["name"])),
    "Op.CheckoutBranch": lambda app, call, r: app.m.update(createdBranch=None),
    "Op.StashAndCheckout": lambda app, call, r: app.m.update(createdBranch=None),
    "Op.GenerateCommitMessage": lambda app, call, r: app.edit_form("CommitMessageForm", summary=r.get("summary", "")),
    "Op.Push": lambda app, call, r: app.m.update(canUndoCommit=False),
    "Op.ForcePush": lambda app, call, r: app.m.update(canUndoCommit=False),
    "Op.SaveDiffSettings": lambda app, call, r: app.m["diffSettings"].update(
        {k: v for k, v in call.params.items() if k in ("layout",)} if call.action == "diffSettings.layout.set"
        else {"hideWhitespace": not app.m["diffSettings"]["hideWhitespace"]}),
}


# ───────────────────────────── view models ─────────────────────────────

def _files(n: int) -> str:
    return f"{n} file" if n == 1 else f"{n} files"


def _changes_vm(app: GitDeskApp, frame: Frame) -> dict:
    s, m = app.status, app.m
    return {
        "branch": s["branch"],
        "files": [{"path": c["path"], "kind": c["kind"], "included": c["path"] not in m["excluded"],
                   "selected": c["path"] == m["selection"]["file"]} for c in s["changes"]],
        "diff": ({"path": m["selection"]["file"], "canExpand": m["selection"]["diffCanExpand"],
                  **m["diffSettings"]} if m["selection"]["diffShown"] else None),
        "commitButton": ("Amend last commit" if m["amending"]
                         else f"Commit {_files(len(app.included()))} to {s['branch']}" if app.included()
                         else f"Commit to {s['branch']}"),
        "lastCommit": s["commits"][0]["summary"] if m["canUndoCommit"] and s["commits"] else None,
        "banner": {"operation": s["operation"], "conflicts": len(s["conflicts"])} if s["operation"] else None,
        "form": copy.deepcopy(m["forms"]["CommitMessageForm"]),
    }


VIEW_MODELS: dict[str, Callable[[GitDeskApp, Frame], dict]] = {
    "ChangesView": _changes_vm,
    "HistoryView": lambda app, frame: {
        "commits": {"total": app.m["history"]["total"], "loaded": len(app.m["history"]["commits"]),
                    "items": copy.deepcopy(app.m["history"]["commits"][:PAGE])},
        "compare": {k: copy.deepcopy(app.m["history"][k]) for k in ("comparing", "compareBranch", "tab", "ahead",
                                                                    "behind")},
    },
    "BranchListFoldout": lambda app, frame: {
        "branches": [{"name": b, "current": b == app.status["branch"], "isDefault": b == app.status["defaultBranch"],
                      "published": b in app.status["published"]} for b in app.status["branches"]],
    },
    "RepositoryListFoldout": lambda app, frame: {
        "repositories": [{"path": r, "name": repository_name(r)} for r in app.m["repositories"]],
        "current": app.m["current"]},
    "ConflictsDialog": lambda app, frame: {"operation": app.status["operation"],
                                           "conflicts": list(app.status["conflicts"])},
    "StashView": lambda app, frame: {"branch": app.status["branch"], "hasStash": app.status["stash"]},
}


# ───────────────────────────── form validators ─────────────────────────────

def sanitize_ref(name: str) -> str:
    """Roughly what GitHub Desktop does to branch and tag names: invalid runs become '-'."""
    clean = re.sub(r"[\s~^:?*\[\\]+", "-", name.strip())
    clean = re.sub(r"\.{2,}", ".", clean)
    return clean.strip("-./")


def _required(values: dict, *fields: str) -> dict:
    return {f: "Required" for f in fields if not str(values.get(f) or "").strip()}


def _ref_name(kind: str, verb: str, existing: Callable[[GitDeskApp], set], rename: bool = False):
    def validate(app: GitDeskApp, v: dict):
        raw = v.get("name") or ""
        clean = sanitize_ref(raw)
        errors, hints = {}, {}
        if not clean:
            errors["name"] = "Required"
        elif rename and clean == app.status["branch"]:
            errors["name"] = "Enter a new name"
        elif clean in existing(app):
            errors["name"] = f"A {kind} named {clean} already exists"
        elif clean != raw:
            hints["name"] = f"Will be {verb} as {clean}"
        return errors, hints
    return validate


def _branch_pick(app: GitDeskApp, v: dict):
    b = v.get("branch")
    if not b:
        return {"branch": "Choose a branch"}, {}
    if b not in app.status["branches"]:
        return {"branch": f"Branch {b} no longer exists"}, {}
    if b == app.status["branch"]:
        return {"branch": f"Already on {b}"}, {}
    return {}, {}


def _identity(_app: GitDeskApp, v: dict):
    errors = _required(v, "name", "email")
    if "email" not in errors and "@" not in v["email"]:
        errors["email"] = "Not an email address"
    return errors, {}


def _commit_message(_app: GitDeskApp, v: dict):
    errors = _required(v, "summary")
    hints = {"summary": "Summary is longer than 50 characters"} if len(v.get("summary") or "") > 50 else {}
    return errors, hints


def _taken(app: GitDeskApp, path: str, field: str) -> dict:
    return {field: f"{path} already holds a repository"} if path in app.m["repositories"] else {}


def _all_tags(app: GitDeskApp) -> set:
    return {t for c in app.m["history"]["commits"] for t in c["tags"]}


VALIDATORS: dict[str, Callable[[GitDeskApp, dict], tuple[dict, dict]]] = {
    "WelcomeConfigureGit": _identity,
    "AppSettingsDialog": _identity,
    "CreateRepositoryDialog": lambda app, v: (
        _required(v, "name", "path") or _taken(app, f"{v['path']}/{v['name']}", "name"),
        {"path": f"The repository will be created at {v['path']}/{v['name']}"} if v.get("name") else {}),
    "AddLocalRepositoryDialog": lambda app, v: (_required(v, "path"), {}),
    "CloneRepositoryDialog": lambda app, v: (
        _required(v, "source", "path") or _taken(app, f"{v['path']}/{PurePosixPath(v['source']).name}", "path"), {}),
    "PublishRepositoryDialog": lambda app, v: (_required(v, "name"), {}),
    "RepositorySettingsDialog": lambda app, v: ({}, {}),
    "CreateAliasDialog": lambda app, v: (_required(v, "alias"), {}),
    "AddWorktreeDialog": lambda app, v: (_required(v, "name", "path", "branch"), {}),
    "CreateBranchDialog": _ref_name("branch", "created", lambda app: set(app.status["branches"])),
    "RenameBranchDialog": _ref_name("branch", "renamed", lambda app: set(app.status["branches"]), rename=True),
    "CreateTagDialog": _ref_name("tag", "created", _all_tags),
    "MergeDialog": _branch_pick,
    "RebaseDialog": _branch_pick,
    "CherryPickDialog": _branch_pick,
    "SignInDialog": lambda app, v: ((_required(v, "host") if v.get("enterprise") else {}), {}),
    "CommitMessageForm": _commit_message,
}
_IDENTITY = {"name": "", "email": ""}
INITIAL_FORMS: dict[str, dict] = {
    "WelcomeConfigureGit": dict(_IDENTITY),
    "AppSettingsDialog": dict(_IDENTITY),
    "CreateRepositoryDialog": {"name": "", "path": "~/Documents/GitHub", "description": "", "readme": False},
    "AddLocalRepositoryDialog": {"path": ""},
    "CloneRepositoryDialog": {"source": "", "path": "~/Documents/GitHub"},
    "PublishRepositoryDialog": {"name": "my-repo", "description": "", "keepPrivate": True},
    "RepositorySettingsDialog": {"remoteUrl": ""},
    "CreateAliasDialog": {"alias": ""},
    "AddWorktreeDialog": {"name": "", "path": "~/Documents/GitHub", "branch": ""},
    "CreateBranchDialog": {"name": ""},
    "RenameBranchDialog": {"name": ""},
    "CreateTagDialog": {"name": ""},
    "MergeDialog": {"branch": None, "strategy": "merge"},
    "RebaseDialog": {"branch": None},
    "CherryPickDialog": {"branch": None},
    "SignInDialog": {"enterprise": False, "host": ""},
    "CommitMessageForm": {"summary": "", "description": ""},
}
FORM_OF_VIEW = {f: f for f in INITIAL_FORMS if f != "CommitMessageForm"}
OP_FORMS = {  # operations that re-check a form at submit
    "Op.CompleteWelcome": "WelcomeConfigureGit", "Op.SaveAppSettings": "AppSettingsDialog",
    "Op.CreateRepository": "CreateRepositoryDialog", "Op.AddLocalRepository": "AddLocalRepositoryDialog",
    "Op.CloneRepository": "CloneRepositoryDialog", "Op.PublishRepository": "PublishRepositoryDialog",
    "Op.SaveRepositorySettings": "RepositorySettingsDialog", "Op.SetRepositoryAlias": "CreateAliasDialog",
    "Op.AddWorktree": "AddWorktreeDialog", "Op.CreateBranch": "CreateBranchDialog",
    "Op.RenameBranch": "RenameBranchDialog", "Op.CreateTag": "CreateTagDialog", "Op.Merge": "MergeDialog",
    "Op.Rebase": "RebaseDialog", "Op.CherryPick": "CherryPickDialog", "Op.SignIn": "SignInDialog",
    "Op.Commit": "CommitMessageForm", "Op.AmendCommit": "CommitMessageForm",
}
