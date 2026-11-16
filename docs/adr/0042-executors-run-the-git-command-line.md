# Executors run the git command line, one repository at a time

GitDesk's executors do their git work by running the `git` command line as a child process in
the repository the request's subject names. The calls of one repository run one after the
other, and what GitDesk remembers between sessions is one JSON file in a folder the shell
names.

- **git is a child process.** An executor starts `git` through the `Io` of its job, with the
  working tree as the current directory, and reads what it prints. There is no git library in
  the core.
- **Only output made for programs is parsed**: `git status --porcelain=v2 -z --branch`,
  `git for-each-ref` and `git log` with a format GitDesk spells out, `git push --porcelain`,
  exit codes. What git prints for people is passed on as the cause of an error and never read.
- **The environment keeps git quiet and the same everywhere.** `GIT_TERMINAL_PROMPT=0`,
  `LC_ALL=C`, no pager and no editor are set beside the variables the settings name
  ([ADR 0056](0056-a-core-has-no-environment-and-its-settings-name-what-it-uses.md)). Every
  command runs with `GIT_OPTIONAL_LOCKS=0`, so a status never takes the lock of the index from a
  command the user runs in a terminal
  ([ADR 0081](0081-a-call-that-only-reads-its-subject-takes-no-turn.md)).
- **git looks for a repository in the working tree and not above it.** A command runs with
  `GIT_CEILING_DIRECTORIES` set to the folder that holds the working tree. If the working tree
  is gone, the command fails; it never acts on a repository that happens to be around it.
- **An executor runs one effect**: about one git command, or one read of several such as the
  status. Which effect follows which is the app core's
  ([ADR 0060](0060-an-operation-is-steps-the-app-core-orders-and-an-executor-runs-one-effect.md)).
- **One call per repository at a time.** The runtime runs the calls of one subject one after
  the other, in the order they were made, so the steps of two calls never mix. The work of
  different repositories runs at the same time. The executors hold no lock.
- **A status snapshot is numbered by the executor that reads it.** The `version` of a snapshot
  counts the snapshots of its repository since the core was created, so a higher version was
  read later.
- **`AutoFetch` is skipped, not queued.** The task starts only while `remoteStatus` is not
  `busy`, which the machine checks. A fetch that does start waits for the calls before it like
  any other work, behind a commit for example.
- **The app's state is `state.json`** in the folder the shell names in `gd_settings`
  ([ADR 0048](0048-a-core-gets-settings-and-a-job-needs-no-host.md)), where the shell's platform
  keeps the data of an app, such as `~/Library/Application Support/GitDesk` on macOS. It holds whether the onboarding is done, the repositories, the current one, their aliases and
  how a diff is shown. The executors read it once and write it whole after each change. The
  identity is not in it: it is `user.name` and `user.email` of git's global config.

## Considered options

- **libgit2, or a git library in Zig.** No process to start for every command, and structured
  results instead of text. But the user's git is the one that knows their config, hooks,
  credential helpers, signing and SSH setup, and a library is a second implementation that
  differs from it in exactly those places. GitHub Desktop runs the command line for the same
  reason.
- **Parse what git prints for people.** It is there for every command, but it changes with the
  version and the language of git.
- **One call at a time for all repositories.** Simpler, but a clone or a fetch of one
  repository would hold up a commit in another.
- **No order, and rely on git's own locks.** Two commands that both want `index.lock` fail
  instead of waiting, and the user would see "another git process seems to be running".
- **A lock per repository in the executors.** It holds while one executor runs, not across the
  steps of a call, and no seed of the simulation can order it.
- **Queue `AutoFetch` behind a running remote operation.** It would fetch right after a push or
  a pull, which has just talked to the remote.
- **The state in git's config or in a database.** A file GitDesk writes whole is the least to
  get wrong, and JSON is what `std` reads and writes without a schema.

## Consequences

- git must be installed where the shell looks for it. Without it every operation fails as
  `Git.Failed` with a cause that says so.
- A status snapshot costs seven short git commands. A repository with a very large working tree
  pays for them after every operation.
- The executors are tested against real git in temporary repositories, with a home and a
  config home in which git reads no config of the user.
- A test, or a shell that wants its own place, names the folder in `gd_settings`.
- Snapshot versions start again when the core is created, as the model does.
- A command of the user in a terminal is no call of the core. git's own locks decide between it and
  GitDesk, and the loser fails with git's message.
