---
name: milestone
description: >-
  How a milestone of GitDesk starts and ends - its decisions, the pass over the open gaps,
  the push of main and the runs of CI. Load when a milestone's first step starts, when its
  last step is merged, before any git push, and before a run of CI is watched, read or rerun.
---

# A milestone

A todo is in a milestone, and CLAUDE.md names the order of the open ones. A milestone is done
when the runs of CI for its commit of `main` are green.

## Its start

The main session puts the issues of it that have `needs-decision` to the user, all at once,
before its first step.

## Its end

1. **A pass over the open gaps,** before its runs of CI: each becomes a todo, is put to the
   user as a limit, or stays, with the reason in a comment where it is not plain. A limit is
   put to the user, who accepts it where GitHub Desktop has it too. A gap that is accepted
   moves to `docs/limits.md` and is closed as `wontfix`.
2. **The push.** The main session pushes `main` unasked, with every step of the milestone
   merged, after uim's `main` where the milestone changed uim (skill `uim-change`).
3. **The runs of CI,** all green, for that commit. The push starts GitDesk's "Full suite"
   (`zig build test`, some 145 minutes) and "Smoke test" (every part, some 40), and uim's
   "Suite" (some 10).
4. What the runs find is fixed before the milestone is marked complete.

## The runs

- `gh run list --commit <sha>` names them.
- Each is watched in the background with `gtimeout 3h gh run watch <id> --exit-status`, never
  in a shell loop or on a schedule.
- Each is read with `gh run view <id>`, whose summary names the seeds or the parts that
  failed; a failing run's artifact is downloaded into the scratch space with
  `gh run download <id>`.
- A run that GitHub cancels because no runner took the job ("The job was not acquired by
  Runner") is no failure of the code: it is rerun with `gh run rerun <id>`.
- `.github/workflows/` holds the jobs: `zig build test-sim-daily` each day, `zig build test`
  and the smoke test on each push to `main`. `.github/actions/` holds the step they share,
  which keeps Zig's packages between runs.
- `zig build test` and `zig build smoke` stay for a person to run on a Mac.

## A push that is no milestone's end

Push only at a milestone's end or when asked, and no branch for the runs of CI. A push cancels
the runs in progress on `main`: one that isn't a milestone's end waits for a run whose result
is wanted, unless the user says otherwise.
