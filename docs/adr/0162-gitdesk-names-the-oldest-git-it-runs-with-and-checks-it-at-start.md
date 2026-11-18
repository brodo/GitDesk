# GitDesk names the oldest git it runs with, and checks it at start

The executors run the git the shell's settings name
([ADR 0056](0056-a-core-has-no-environment-and-its-settings-name-what-it-uses.md)), with
options git has had since different versions. The newest of them is in the status:
`git worktree list --porcelain -z`, of git 2.36. With an older git the status fails, so a start
skips every saved repository as one that is gone and opens none, and a repository added fails
with the usage text of `git worktree`. Nothing says that git is too old.

- **The oldest git GitDesk runs with is 2.36.** The number is a constant of the app core, and
  the README states it.
- **The start asks for git's version first.** `Op.LoadAppState` asks the effect `Git.Version`
  before any other of git. Its result is the path of the program and the three numbers of
  `git --version`; what follows them, as in `2.54.0 (Apple Git-157)` or `2.56.1.windows.1`,
  is left out.
- **The app core compares.** A version below the constant ends the start with the error
  `Git.TooOld`, whose data are the program and its version. The executor reports and holds no
  rule.
- **`StartErrorView` words it**: which git it found, at which path, and which version GitDesk
  needs. Trying again asks for the version again, so a git updated since is taken.
- **A git that is not there, or whose version can't be read, fails as it does**, on the same
  view: one that can't be started with `Git.Missing`
  ([ADR 0165](0165-a-failure-whose-cause-lasts-is-an-error-of-its-own.md)), one whose version
  can't be read with `Git.Failed` and what was said.
- **The check is of the start alone.** The program of a session is the one its settings name,
  and a status read after the start asks nothing more.

## Considered options

- **Fallbacks for an older git**: the worktrees read without `-z`, and the stashes counted from
  `refs/stash`, which bring the whole app to git 2.31. Each is a second way through the status
  that no system a shell runs on needs: macOS 26 has a git above 2.36. A shell for a system
  with an older git is the time for them.
- **The executor compares**, and fails the effect. The oldest version is a rule and has a
  wording: both are the app core's.
- **The shell checks**, before it creates the core. Every shell would hold the number and the
  words.
- **Read it from a failure**: a command that fails with a usage text is taken for a git too
  old. It would read git's words, and a status that fails for another reason says the same.
- **Check with every status.** One more command each time, for a program that does not change
  while the app runs.
- **The oldest version as a setting of the core.** A shell has nothing to say about what the
  executors need.
- **No check, and the number in the README alone.** A user with an older git sees an app that
  opens nothing.

## Consequences

- The machine has the effect `Git.Version`, with a result of its own type, and the error
  `Git.TooOld` with its data; `Op.LoadAppState` lists the effect first.
- The executor of `Git.Version` runs `git --version` and reads the numbers; a test runs it on
  git and on the texts of Apple's git and of Git for Windows.
- The fake git answers `Git.Version`, and a git too old is a state a session starts in: the
  start ends on `StartErrorView`, until a change from outside updates git and the user tries
  again ([ADR 0159](0159-the-fake-git-is-held-against-git-and-fails-as-git-does.md), whose
  cause "git is too old" is this one).
- `docs/architecture.md` says so where it describes the start, and the README names the
  version.
- What needs which git is in TODO.md: the status 2.36, the stash shown 2.35, the files of a
  commit and the watcher 2.31, the diff of several commits 2.30, the paths of `git add` 2.25.
- A start costs one more git command.
