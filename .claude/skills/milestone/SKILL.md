---
name: milestone
description: >-
  How a milestone of GitDesk starts and ends - its decisions, the pass over the open gaps,
  the full suite on the rented server, the push of main and the run of CI. Load when a
  milestone's first step starts, when its last step is merged, before any git push, before
  the full suite is run, and before a run of CI is watched, read or rerun.
---

# A milestone

A todo is in a milestone, and CLAUDE.md names the order of the open ones. A milestone is done
when the full runs for its commit of `main` are green: the full suite on the rented server
and the smoke test of CI.

## Its start

The main session puts the issues of it that have `needs-decision` to the user, all at once,
before its first step.

## Its end

1. **A pass over the open gaps,** before its full runs: each becomes a todo, is put to the
   user as a limit, or stays, with the reason in a comment where it is not plain. A limit is
   put to the user, who accepts it where GitHub Desktop has it too. A gap that is accepted
   moves to `docs/limits.md` and is closed as `wontfix`.
2. **The full suite,** `zig build test`, which the main session runs from this Mac on a
   server rented at Hetzner, with every step of the milestone merged and the checkout clean
   (below). It takes some 80 minutes.
3. **The push.** The main session pushes `main` unasked, after uim's `main` where the
   milestone changed uim (skill `uim-change`). The push starts GitDesk's "Smoke test" (every
   part, some 40 minutes), and uim's "Suite" (some 10). It need not wait for the full suite:
   the two run side by side.
4. What the runs find is fixed before the milestone is marked complete, and both are green
   for the same commit.

## The full suite

```bash
tools/cloud-run.sh -t ccx53 -m 240 -o <scratch>/full zig build test --color off --summary all > <scratch>/full.log 2>&1; echo "full suite exit $?"
```

- It is run in the background, and its notification waited for. The script copies the
  checkout as it is, rents the server, runs the command there and deletes the server on
  every way out; its last line says whether a server is left. `-t ccx53` is needed: the
  script's default has two cores.
- `<scratch>/full.log` holds the run. `Build Summary` is its result, and a test that failed
  starts with `error:`; the simulation's says its seed, its round and the history made
  shorter. `<scratch>/full/histories/` holds the histories of the rounds that failed, which
  `readKept` reads back (docs/architecture-simulation.md).
- The server runs Linux on x86-64, with git of the version this Mac has. What a step's
  tests against git show on the Mac, the full suite shows there.
- `zig build test` and `zig build smoke` stay for a person to run on a Mac.

## The runs of CI

- `gh run list --commit <sha>` names them.
- Each is watched in the background with `gtimeout 3h gh run watch <id> --exit-status`, never
  in a shell loop or on a schedule.
- Each is read with `gh run view <id>`, whose summary names the parts that failed; a failing
  run's artifact is downloaded into the scratch space with `gh run download <id>`.
- A run that GitHub cancels because no runner took the job ("The job was not acquired by
  Runner") is no failure of the code: it is rerun with `gh run rerun <id>`.
- `.github/workflows/` holds the jobs: `zig build test-sim-daily` each day, and the smoke
  test on each push to `main`. `.github/actions/` holds the step they share, which keeps
  Zig's packages between runs.

## A push that is no milestone's end

Push only at a milestone's end or when asked, and no branch for the runs of CI. A push cancels
the runs in progress on `main`: one that isn't a milestone's end waits for a run whose result
is wanted, unless the user says otherwise.
