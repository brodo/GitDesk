# The fake git is held to the real executors

An operation makes one request, so git work of several steps is one executor call: a commit
sets the index back, adds the files, commits and reads the status
([ADR 0042](0042-executors-run-the-git-command-line.md)). The journeys and the simulation never
run that code. They run the fake git of the simulation's `World` (`test/gitdesk_world.zig`),
which answers the same requests from repositories in memory
([ADR 0012](0012-invariants-checked-by-simulation.md)). What the simulation proves of the app
core holds for the app only as far as the fake answers as git does.

A test holds the fake to the executors (`test/world_git_test.zig`). It runs seeds of the
simulation with two gits: the fake, whose outcomes the session goes on with, and the real
executors in a temporary repository, which get every request the fake gets.

- **The same start.** The repositories the fake starts with are made with real git: the same
  files, commits, branches and remote, which is a bare repository.
- **The same requests.** Each request the app core makes goes to the fake and, as the same
  value, to the executor of its operation, called the way a host calls it, without one
  (`test/sandbox.zig`).
- **The same changes from outside.** The world says a change from outside as a value, a file
  written or deleted or a commit made in a terminal, and applies it to both.
- **The same outcome.** After each request both must have succeeded, or failed with the same
  error. Their results and the data of their errors are compared field by field, the status
  among them. A sha, the `version` of a snapshot and the cause of an error are not compared:
  a sha is equal where the fake's is equal, so two commits that are one in the fake are one in
  git.
- **Only what an executor runs.** In this test the world fails a request of an operation
  without an executor, as a shell does, so the two repositories stay in step. An executor that
  is added is held to the fake from then on, with no test written for it.
- **The first difference fails the test**, with the seed, the request and the two outcomes.

The test needs git, runs fewer seeds than the simulation and is skipped where there is no git,
like every test with git.

## Considered options

- **Several requests per operation, composed in the app core**, as Crux's `Command` does. The
  steps would be pure and a journey would see each. The machine waits for one outcome per
  operation ([ADR 0010](0010-operation-modes.md)), and the steps of a commit run in one turn
  of their repository so that a fetch can't come between them: the app core would have to hold
  that turn, which is a lock in a core that has none.
- **The steps as operations of the machine, chained by `then`.** Each step would have a mode,
  an error route and a state between it and the next that the user can see and act in.
- **A fake of the `git` command line.** The executors would run on it in the simulation, so
  nothing could differ. The fake would answer `git status --porcelain=v2` and every other
  command in git's formats: a second git to write and to keep right.
- **Simulating with real git only.** Random sessions would take minutes, a push that the remote
  refuses or a remote that is offline can't be had at will, and a seed would no longer replay.
- **Tests of each executor only** (`test/exec_test.zig`). They say what an executor does, not
  that the fake does the same.

## Consequences

- The fake and the executors can differ only where the test doesn't look: in shas, causes,
  progress and timing, and in what no seed reaches.
- A change from outside is a value the world makes, not something it does to its repositories
  in passing.
- The fake has to say what git says, also where that is awkward: a renamed file as a deleted
  and a new one, a detached HEAD as the branch `HEAD`.
- A failure the fake raises by choice, such as `Git.PushRejected`, has to be brought about in
  the real repository too, or the seed leaves it out.
