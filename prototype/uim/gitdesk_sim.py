"""Simulation testing for GitDesk: what `sim.Simulator` needs to know about the app, and a command.

    python3 prototype/uim/gitdesk_sim.py                 # seeds 0–49, 300 messages each
    python3 prototype/uim/gitdesk_sim.py --seed 7 -v     # one seed, printing every message

A violation is shrunk first: it is reported with as few messages as still show it.

`GitDeskSim` picks payload values from the fake repository, changes that repository from outside
the way a terminal `git` would, and checks GitDesk's own invariants against it.
"""

from __future__ import annotations

import argparse
import itertools
import random
import sys
from typing import Any

import fake_executors
from fake_executors import FakeGit, gitdesk_host
from sim import AppSim, Simulator, Violation, shrink, simulate
from uim import Host, Machine, OpError, Request, Shown

CONVERGED = ("repository", "branch", "branches", "changes", "stash", "operation", "conflicts", "ahead", "behind")
FILES = ["app.js", "notes.txt", "README.md", "src/main.zig"]


class GitDeskSim(AppSim):
    def __init__(self, git: FakeGit, host: Host):
        self.git, self.core = git, host.runtime.app

    def candidates(self, name: str, shown: Shown) -> list | None:
        if not self.git.current:
            return [] if name in ("path", "sha", "shas", "onto", "branch", "worktree", "number") else None
        repo = self.git.repo
        return {
            "path": lambda: sorted({c["path"] for c in repo.changes} | set(repo.conflicts)),
            "sha": lambda: [c["sha"] for c in repo.commits[:8]],
            "shas": lambda: [c["sha"] for c in repo.commits[:8]],
            "onto": lambda: [c["sha"] for c in repo.commits[:8]],
            "branch": lambda: list(repo.branches),
            "repository": lambda: list(self.git.repos),
            "worktree": lambda: ["wt-1"],
            "number": lambda: [1, 2],
            "from": lambda: [1, 2],
            "to": lambda: [3, 4],
            "strategy": lambda: ["merge", "squash"],
            "email": lambda: ["ada@example.com", "not an email", ""],
        }.get(name, lambda: None)()

    def disturb(self, rng: random.Random) -> tuple[str, Any] | None:
        if not self.git.current:
            return None
        repo = self.git.repo
        change = rng.choice(["edit", "revert", "remote", "branch", "stash"])
        if change == "edit" and not repo.operation:
            path = rng.choice(FILES)
            if path not in {c["path"] for c in repo.changes}:
                repo.changes.append({"path": path, "kind": "modified"})
        elif change == "revert" and repo.changes and not repo.operation:
            repo.changes.pop(rng.randrange(len(repo.changes)))
        elif change == "remote" and repo.remote:
            repo.remote_ahead += 1
        elif change == "branch" and "side" not in repo.branches:
            repo.branches.append("side")
        elif change == "stash":
            repo.stash = []
        return "status", repo.status()

    def fail(self, request: Request, error: str) -> OpError:
        if not self.git.current:
            return OpError(error, "simulated")
        repo = self.git.repo
        if error == "Git.MergeConflict":  # leaves the repository in the middle of the operation
            repo.operation, repo.conflicts = "merge", ["app.js"]
            repo.changes = [{"path": "app.js", "kind": "modified"}]
        return OpError(error, "simulated", {"status": repo.status()})

    def check(self, sim: Simulator, shown: Shown) -> list[str]:
        m, problems = self.core.m, []
        status = m["status"]
        if status is not None and m["current"] is not None and status["repository"] != m["current"]:
            problems.append(f"the status of {status['repository']} is shown for {m['current']}")
        running = {r["id"]: r["op"] for r in shown.running}
        tracked = {id_: made["op"] for id_, made in m["inflight"].items()}
        if tracked != running:
            problems.append(f"the app core tracks {tracked} in flight, the runtime {running}")
        if (shown.view_model.get("notice") or {}).get("error") == "Internal":
            problems.append(f"a notice reports Internal: {shown.view_model['notice']['cause']}")
        if sim.quiet and self.git.current and status is not None and m["current"] == self.git.current:
            world = self.git.repo.status()
            differs = [k for k in CONVERGED if status[k] != world[k]]
            if differs:
                problems.append("nothing is in flight, but the core's status differs from the repository in "
                                + ", ".join(f"{k} ({status[k]!r} != {world[k]!r})" for k in differs))
        return problems


def make(machine: Machine | None = None) -> tuple[Host, GitDeskSim]:
    """A fresh GitDesk with two repositories, one with a history long enough to page."""
    fake_executors._sha = (f"{n:07x}" for n in itertools.count(0x4e99f16))  # the same ids in every run
    git = FakeGit(repositories=("~/Documents/GitHub/gitdesk-ux-test", "~/work/other"), history=70)
    host = gitdesk_host(git, machine=machine)
    return host, GitDeskSim(git, host)


def main(argv: list[str]) -> int:
    args = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    args.add_argument("--seed", type=int, help="run only this seed")
    args.add_argument("--seeds", type=int, default=50, help="how many seeds to run (default 50)")
    args.add_argument("--steps", type=int, default=300, help="messages per seed (default 300)")
    args.add_argument("-v", "--verbose", action="store_true", help="print every message of a failing or single seed")
    opts = args.parse_args(argv)
    seeds = [opts.seed] if opts.seed is not None else range(opts.seeds)
    failed = 0
    for seed in seeds:
        try:
            run = simulate(make, seed, opts.steps)
            if opts.verbose and opts.seed is not None:
                print("\n".join(run.log))
        except Violation as found:
            failed += 1
            v = shrink(make, found)
            print(f"✖ seed {v.seed}: {v.problem}\n  shrunk from {len(found.log)} to {len(v.log)} messages:\n  "
                  + "\n  ".join(v.log))
    print(f"{len(seeds) - failed} of {len(seeds)} seeds passed")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
