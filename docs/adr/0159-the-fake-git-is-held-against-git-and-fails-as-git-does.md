# The fake git is held against git, and fails as git does

The simulation's world answers the app core's effects from repositories in memory
(`test/gitdesk_world.zig`). What it finds is bounded by what the fake does: a refusal the fake
never makes, a state it can't be in and a failure that leaves nothing behind are courses no
round takes. Eleven tests take the fake and git through the same effects
(`test/fake_git_test.zig`), each written by hand for a difference someone thought of.

It is built in the steps below, in their order, each a commit with the checks passing.

## 1. The fake is held against git by random sequences

- **A test draws sequences of effects** from a seed, takes a repository of the fake and one of
  git in a sandbox through each, and expects the same outcome of both after every effect: its
  result or its error by name, and then the status, the history, the branches, the stash and
  the worktrees as the app core reads them.
- **It draws what a session could ask for**: the requests are made from what the repository
  holds, as the candidates of the simulation are, and now and then from what it doesn't.
- **A difference the fake keeps is named in the test**, as the points an exploration never
  reaches are, with why. One that is not named fails the test, and prints the sequence
  shortened.
- **Its budget is small**, a few hundred effects on a fixed seed, since each runs git. The
  tests by hand stay for the differences they pin.

## 2. The fake refuses what git refuses

- A merge, a pull, a switch and a stash pop over local changes they would overwrite; a commit
  with nothing staged, unless it is allowed to be empty; a commit without an identity; a patch
  of lines another patch took.
- Giving up what waits keeps the changes that have nothing to do with it.
- A change of a file holds which of its lines changed, by number, in place of a count, so two
  patches of the same lines are told apart.

## 3. A failure leaves what it did

- **The simulator asks the world what an effect left that it fails or cancels.** A world may
  have a hook `left(effect, job, outcome, random)`, called for the failure the simulator
  draws and for a cancelled call, before the outcome is handed over. A world without it is
  left as it was. The hook is the library's, for any world.
- **An effect of the fake that changes things has stages**, and what it leaves is drawn among
  them: a pull that fetched and merged nothing; a push that sent the tags and not the branch;
  a clone or a new repository whose folder is there, empty or half filled; a commit a hook
  refused, whose index stays; a rebase or a cherry-pick that applied some of its commits and
  waits; a stash pop that brought back some files and kept the stash; a discard that reached
  some of its files; a worktree whose folder is there and that git doesn't list.
- **An effect that only reads leaves nothing**, and neither does one that saves the state: the
  store writes a file beside it and renames it into place, so the state is written whole or
  not at all.

## 4. A failure has a cause that lasts

The world has states in which the effects they touch fail, each time, until the state ends.
`disturb` begins and ends them, and a round may start in one. Each fails with the error an
executor finds by looking
([ADR 0165](0165-a-failure-whose-cause-lasts-is-an-error-of-its-own.md)):

- **The remote can't be reached**: a fetch, a pull, a push and a clone fail with
  `Remote.Failed`, with git's words for a host that is not found; and **the remote refuses who
  asks**, with its words for that.
- **Another git holds the index**: what writes the index fails on `index.lock`, with
  `Repository.Locked`.
- **The folder is gone**, or is no repository any more, and what runs in it fails with
  `Repository.Missing`; and it comes back.
- **The disk is full**: what writes fails with `Git.Failed`, and what it leaves is as in
  step 3.
- **Git is not there**: every git effect fails with `Git.Missing`. **Git is too old**:
  `Git.Version` answers its version, which ends the start, and every other git effect fails
  ([ADR 0162](0162-gitdesk-names-the-oldest-git-it-runs-with-and-checks-it-at-start.md)).

## 5. The history is a graph

- **A commit names its parents, a branch names a commit, and the remote has branches and
  commits of its own.** Ahead and behind are counted from them. A merge makes a commit of two
  parents, a pull adds the remote's commits, and a comparison lists the commits two branches
  don't share.
- **A commit holds its files, each with a number for its content**, so a switch, a merge and a
  pick know which files two commits differ in, and refuse where a change of the working tree is
  one of them. The fake keeps the text of a `.gitignore` alone.
- **The log shows the newest commits first, and of one time the one it reached first**, as git
  does; the random test writes git's commits at one time, so both sides order them alike.
- **The worktrees of a repository share its commits, branches, tags and stash**, and each has
  its own HEAD, index, working tree and what waits. A switch to a branch another worktree has
  checked out is refused.
- **A repository has any number of remotes**, and a branch an upstream on one of them.
- **The remote changes by itself**: a branch is pushed there by force, deleted, or made.

## 6. More states a repository is in

- A branch without a commit; HEAD on no branch, with and without commits made there; a tag and
  a branch of one name.
- A file renamed, copied, a binary one, an empty one, one whose mode changed, a symbolic link,
  one of a type git doesn't diff as text; a file conflicted in each way git names (both
  changed, deleted by one, added by both).
- Names with spaces, quotes, a newline, not in UTF-8, long, and differing by case only.
- A sparse or a shallow repository, and one with a submodule, as far as the status names them:
  the fake has them where the executors read them. The executors read nothing of a sparse or a
  shallow repository beside what any has, so the fake has a submodule alone, a file whose diff
  names the commit it was at and the one it is at.

## 7. More states a session starts in, and more that changes outside

- **A round starts** with no repository; with one without a commit; with a history of
  thousands of commits, hundreds of branches or of changed files; in the middle of what waits;
  in a linked worktree; and in a state of step 4.
- **`disturb` also** deletes and renames a branch, the one checked out too; sets HEAD to no
  branch; removes or renames the remote and changes its URL; edits `.gitignore` and the
  identity; deletes a tag; removes a stash that is not the newest; and does each while an
  effect of the app is in flight, between its stages.

## 8. The fake is a folder

`test/fake_git/` holds the repository, the commands, what changes outside, the states of step
4 and the world, each a file; `test/gitdesk_world.zig` is what the simulation is given.

## Considered options

- **Real git in the simulation**, in a sandbox. A round of eighty messages would run hundreds
  of processes, and four thousand rounds an hour; and git fails in no way on demand.
- **The fake checked by the tests by hand alone.** They find the differences someone thought
  of; the ones in the TODO were found by reading.
- **A failure the simulator draws leaves nothing**, as an executor that fails before it runs
  git. It is one of the ways; the app's model and the disk part where a command got halfway.
- **The fake decides by chance that an effect fails**, with nothing behind it. The next try
  succeeds, where a remote that is down fails again: what an app does on a retry would stay
  unseen.
- **One history that branches leave by the seed.** A merge, a pull and a comparison have no
  commits to show, and worktrees no history to share.
- **File contents**, lines of text the fake diffs. The app core reads a diff as git wrote it,
  and the executors' tests hold the parsing against git; the fake needs which lines changed,
  not what they say.
- **The outside changes only between effects.** A terminal doesn't wait for the app.

## Consequences

- `uim/src/sim.zig` has the hook `left`, and `uim/docs/architecture.md` names it in the section
  on the world. A world without it explores as before.
- Step 5 takes the place of the fake's one history and of what
  [ADR 0118](0118-the-fake-gits-linked-worktree-is-a-repository-its-main-one-lists.md) says of
  what a linked worktree keeps apart, and
  [ADR 0114](0114-the-fake-git-counts-the-changed-lines-of-a-file.md) gives way to step 2's
  lines by number; each is brought in line with its step.
- The invariants hold through every step: the app core that a new refusal, state or failure
  shows to be wrong is fixed in the commit that finds it, or is an entry of the TODO.
- The course of a seed changes with every step, and the points a budget reaches with it. The
  seed and the budget of the simulation stay; a point that newly goes unreached is reported.
- The machine may lack an error for a cause of step 4: one is added where the app says
  something else for it than for a git that failed, as
  [ADR 0165](0165-a-failure-whose-cause-lasts-is-an-error-of-its-own.md) adds four.
- The test of step 1 runs git a few hundred times, and `zig build test` takes that longer.
