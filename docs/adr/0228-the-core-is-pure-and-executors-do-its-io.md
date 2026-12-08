# The core is pure, and executors do its IO

This ADR covers the boundary between GitDesk's logic and its IO: a core that does none, the
executors that are injected into it and run the `git` command line, how a request names what it
acts on, what a core is given of the process it runs in, the watcher of the working tree, and
the copy of nightwatch the watcher is built on. The format of what is saved is in
[ADR 0235](0235-what-gitdesk-saves-on-disk.md), and what is the core's and what a shell's in
[ADR 0229](0229-what-is-the-cores-and-what-is-a-shells.md).

## Decision

### The core and its executors

- **The runtime and the app core do no IO.** Every piece of IO is an effect request, which an
  injected executor runs and resolves. The whole core is then tested by resolving requests by
  hand, in journeys and in the simulation
  ([ADR 0234](0234-the-simulation-and-what-a-world-implements.md)), with no git and no UI. A
  core that does its own IO can't be tested without real repositories.
- **The git, file and network executors are written in Zig, beside the core.** Only platform
  effects, such as the clipboard, opening a URL and a file picker, run in a shell: an effect
  without a route is the shell's. With all IO in the shells, as in
  [Crux](https://github.com/redbadger/crux), the git logic is written once per platform.
- **An operation is steps the app core orders, and an executor runs one effect.** The machine
  declares effects, each one piece of IO with the types of its `request`, `result` and
  `progress`, and an operation lists those it may ask for. The hook `step` is handed the effect
  that ended, with its result or its error, and answers with the next effect, with `done` or
  with an error; one effect of a call is in flight at a time. Which step follows which, and
  what a failed step leaves to do, is logic: with the steps in an executor they run in no
  journey and no seed, and the fake git of the simulation does them a second time. The hook is
  in [ADR 0231](0231-the-hooks-an-app-core-is-written-against.md), the declaration in
  [ADR 0230](0230-the-ui-machine-and-its-format.md).
- **An operation keeps its request, and has one outcome.** `prepare` takes every value the call
  needs from the model once, and every step reads that request, never a model that changed
  while the call ran. A failed or cancelled step is handed to `step` like a result, so the app
  core says what is left to do before the operation ends.
- **An executor is written on the types of one effect, and a job holds no host.** The host
  routes by effect, and one implementation may serve many. A job is the request, its arena and
  `Io`, the flag that says it is cancelled and an interface that takes its progress, so a test
  runs any executor on a test job, with no runtime, app core or thread.

### What a request names

- **Every request carries its subject**, which the app core names when the request is made; in
  GitDesk the repository, or git's global config. An executor acts on the subject, and tracks
  no current repository beside the core, where the two could disagree. The subject is no field
  of a payload: that mixes addressing with arguments.
- **The app core tracks a request in flight by its id**, and is told of every request's end,
  including one a newer request replaced. Under the operation's name, two requests of one
  operation share an entry.
- **A repository is identified by the path of its working tree**, in the model, in snapshots
  and in every param, payload and request; a worktree is named the same way, by its folder.
  The name shown is the last part of the path, so two repositories may share one. Identified by
  name, the second replaces the first.
- **The calls of one subject that write it run one at a time, in the runtime.** A call waits
  for the call that began before it on its subject, across every window
  ([ADR 0236](0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md)); a call that
  only reads its subject waits for none, and different subjects run at the same time. The order
  is data the simulation sees. A lock in the executors holds during one effect and not across
  the steps of a call, and no seed can order it; without an order, two commands that want
  `index.lock` fail.

### git

- **The executors run the `git` command line as a child process**, in the working tree the
  subject names. There is no git library in the core. The user's git is the one that knows
  their config, hooks, credential helpers, signing and SSH setup, and a library is a second
  implementation that differs in exactly those places.
- **Only output made for programs is parsed**: porcelain formats, formats GitDesk spells out,
  exit codes. What git prints for people changes with its version and language; it is passed on
  as the cause of an error and never read.
- **git runs quiet, the same everywhere, and inside its working tree.** The executors set
  `GIT_TERMINAL_PROMPT=0`, `LC_ALL=C`, no pager, no editor, `GIT_OPTIONAL_LOCKS=0`, so a read
  never takes the index's lock from a command the user runs in a terminal, and
  `GIT_CEILING_DIRECTORIES`, so a command whose working tree is gone fails and never acts on a
  repository around it.

### What a core gets of its process

- **A core reads nothing of the process it runs in.** It reads no environment and no global of
  the process, links no libc for it, and its `Io` holds no environment. A core that reads
  `environ` depends on the process it is loaded into, and a test has to set variables for every
  thread at once.
- **A shell creates a core with settings of a type the machine names**, and with nothing else.
  The type crosses the C ABI like the machine's other types and is `<p>_settings` in the header
  ([ADR 0232](0232-the-c-abi-and-the-header.md)), so the header shows what a core uses.
- **The settings have a field for each thing the core uses.** GitDesk's `CoreSettings` name the
  folder of the app's state, the git program by its absolute path, and, in `gitEnvironment`,
  each variable git runs with as optional text. A child gets exactly those and what the
  executors set on purpose. The whole environment, or a list of name and value pairs, says
  nothing of what the core uses and hands git variables nobody chose.
- **The shell names the state folder and the git program; the core works out neither.** The
  shell knows where its platform keeps the data of an app and where git is found there: the
  search path of an app started from the Finder or the Start menu often lacks git. A relative
  folder or program fails `gd_create`.

### The watcher

- **The watcher of the working tree is the executors'**, one for all shells. It watches the
  working tree open, its git folder and the git folder its worktrees share. A watcher in each
  shell is written once per platform, and polling the status costs a read every few seconds.
  How a change reaches the core is a source of the machine (ADR 0230).
- **The timing is the executor's, and no change is dropped by time.** The core has no clock.
  The watcher counts the status reads of its working tree, and reports a change only where no
  status read began after it; then it waits until the events settle.
- **`third_party/nightwatch/` holds [nightwatch](https://github.com/neurocyte/nightwatch)** as
  of its commit `421667358e907be504918f339f3d09a42fc1c90a`, with its license, and
  `build.zig.zon` names it by its path. On macOS it runs FSEvents: one stream covers a tree,
  where kqueue holds a descriptor per file and exhausts the limit of a GUI app.
- **The copy has three patches**, in `src/backend/FSEvents.zig`: `stop_stream` runs an empty
  block on its serial queue and waits for it before it frees what a callback reads, so a
  watcher ended while a change is reported doesn't crash; in `build.zig`, `gen_version` asks
  `git diff --quiet HEAD` whether the tree differs, where a diff read whole fails the build
  past a megabyte ([ADR 0245](0245-the-copy-of-nightwatch-asks-git-whether-the-tree-differs.md));
  and in `build.zig.zon`, the lazy dependency xcode-frameworks is the user's copy on Codeberg,
  at the commit of its tag `v27.2`, where hexops' server doesn't answer
  ([ADR 0291](0291-the-copy-of-nightwatch-takes-xcode-frameworks-from-codeberg.md)).
  A fork on a host keeps a repository for one function. A change to the copy is a patch too,
  and is listed here.

## Consequences

- To undo: IO in the core, or steps in the executors, rewrites `src/app/`, `src/exec/`, every
  journey and every world of the simulation; a git library replaces every executor and its
  tests against real git; a core that reads its process changes `gd_settings` and every shell;
  identifying a repository other than by path changes the saved state and every type that names
  one; another watcher library replaces `src/exec/watcher.zig` and the copy.
- An operation takes as many messages as it has steps. The fake git answers effects, each about
  one command, and each executor is tested against real git: what can differ is one command,
  not an order.
- git must be at the path the shell names. A variable git or a helper needs and the settings
  don't name, such as a proxy or `GNUPGHOME`, doesn't reach it until it gets a field.
- A command of the user in a terminal is no call of the core: git's own locks decide between it
  and GitDesk.
- An update of nightwatch is a new copy, on which the patch is made again unless it has it.
  `THIRD_PARTY_NOTICES.md` names nightwatch from the copy's `LICENSE`, and the app carries it.
