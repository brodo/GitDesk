# 6. Threads, the core actor and the C ABI

Section 6 of [GitDesk's architecture](architecture.md). The macOS shell is section 6.6, in
[architecture-macos-shell.md](architecture-macos-shell.md).

Why: [ADR 0006](adr/index.md#0006).

The core thread, the mailbox, the host and the C ABI are the library's. What GitDesk adds:

- **The project** (`src/core.zig`) is what `uim.abi` builds a core from: the machine, the app
  core, the executors as the host's routes, and the runners of its three sources: the
  executors' watcher for `Folder.Watch`, and `uim.host.every` for the two intervals, which
  posts `minute` with the time it reads from the clock of the host's `Io`
  ([ADR 0152](adr/index.md#0152),
  [ADR 0158](adr/index.md#0158)).
- **Intervals.** The source `Fetch.Due` starts `AutoFetch` every five minutes while a remote is
  idle: it has the condition of its task, so it is off while its task has no use, and its
  interval starts again when it is on again; it does not start the task as it is turned on.
  `Clock.Minute` posts `minute` with the time while a working tree is open: at once as its run
  is turned on, and every minute after. The app core gives the intervals (`auto_fetch_every` and `minute` of
  `src/app.zig`), and the machine names no source of the shell's
  ([ADR 0156](adr/index.md#0156),
  [ADR 0157](adr/index.md#0157)).
- **Changes from outside.** The source `Folder.Watch` is on while a working tree is open, and
  its request is the folder of that working tree, which the app core's `sources` gives: another
  working tree opened turns the run of the one left off, and what it posts late is refused. Its
  runner is the executors' (`src/exec/watcher.zig`, with nightwatch, on macOS with FSEvents): a
  run watches the working tree and the git folders of it outside it, from on to off, and leaves
  out what git writes beside a change: objects, logs but the stash's, lock files, GitDesk's own
  `GITDESK_PATCH` and `GITDESK_PATHS`, and another working tree's own files in the git folder but
  its `HEAD` and its lock. A write of
  the working tree's own `FETCH_HEAD` is a change: a fetch from outside that brings nothing new
  starts a read of the status, and with it of the time of the last fetch
  ([ADR 0182](adr/index.md#0182)). Once a
  change settled, unless a status read began after
  it, which GitDesk's own calls do after their commands, the run starts `ReadChanges`, once: not
  again until an event comes after that start. A start while a read runs, which may have begun
  before the change, makes the task run once more after it, and that read begins after the
  change ([ADR 0198](adr/index.md#0198)).
  It looks every 50 ms. Between changes no
  call runs ([ADR 0157](adr/index.md#0157)). A run turned off
  frees its watch once the backend's callbacks returned
  ([ADR 0155](adr/index.md#0155)); a run on a
  folder that can't be watched ends with the error. The status is fresh after each operation,
  and after `Op.RefreshStatus`, which `ReadChanges` runs and a shell starts with the action
  `app.activated` when the app becomes active again. It only reads the repository, and starts
  beside a call of it that runs. A call without words runs unseen
  ([ADR 0139](adr/index.md#0139)); every call of
  GitDesk's has words.
- **The calls that change one subject run one at a time**, in the runtime's order, so a fetch
  started by a task never comes between the add and the commit of another call. A call acts on
  the working tree that was open when it was made, the current repository's or a worktree open
  in it; one that opens, makes or forgets a repository acts on that one, one that opens a
  worktree on that worktree, and the calls that read or write git's global config have the
  subject `{globalConfig: true}`. The calls of different subjects run at the same time. The
  executors hold no lock for it.
- **The calls that only read their subject run beside them**
  ([ADR 0081](adr/index.md#0081)). Their operations
  say `reads`: loading a diff, a page of the history, a comparison or the status
  (`Op.LoadDiff`, `Op.LoadHistory`, `Op.LoadCompare`, `Op.RefreshStatus`), loading the app's
  state, and the shell's effects that touch no repository (opening something, copying).
  A call of one starts when it is made, and
  no call waits for it. git runs with `GIT_OPTIONAL_LOCKS=0`, and the diff of a file of the
  working tree is read with `git diff-index`, which leaves the index alone: a read takes no lock
  a command beside it needs. What a read brings may be a state between two commands of a call
  that changes the repository; that call ends with a status of its own, newer than any read
  beside it, which replaces what the read showed. A call that can change the diff that is shown
  then reads that diff again, and it replaces the one a read beside it brought
  ([ADR 0082](adr/index.md#0082)).
- **`AutoFetch` is skipped, not queued**, while another remote operation runs: its `when`, and
  that of its source, read `remoteStatus`, so `Fetch.Due` is off meanwhile. A fetch that starts
  waits for the call of its repository before it like any other call.
- **The app's state** is the file `state.json` (`src/exec/store.zig`): whether the onboarding
  is done, the repositories, the current one, their aliases, the worktree each has open in
  place of its own folder, how a diff is shown and how the diff of an image compares its two
  versions ([ADR 0302](adr/0302-how-images-are-compared-is-kept-between-launches.md)), and the
  app's settings: which confirmations
  are shown, what a branch switch does with the changes, and the editor and the terminal. A file
  without the settings, or without one of them, has the defaults: every confirmation shown, a
  switch that asks, and the system's editor and terminal
  ([ADR 0119](adr/index.md#0119),
  [ADR 0207](adr/index.md#0207)). The
  executors read it once and write it whole after each change (`State.Open`, `State.Forget`,
  …), to a temporary file that is synced to the disk and then takes its place. It lives in the
  folder the shell names in
  `gd_settings`, which must be absolute. At the start the app core asks for git's version, and
  ends the start on a git older than 2.38 (§2), then reads it, then the identity,
  then the status of the repository that was current, then of each other one until one opens: a
  repository whose folder is gone stays in the list. A repository with a worktree open is read
  in that worktree first, and in its own folder if the worktree's is gone
  ([ADR 0115](adr/index.md#0115)); so is a
  repository switched to. Removing the current repository goes the
  same way: none is current until the status of one of the others is read, the first of them
  first.
  The identity is `user.name` and `user.email` of git's global config; `Git.Identity` reads with
  it `init.defaultBranch`, the branch a new repository starts on, which the settings show.
- **What git runs with** is named in `gd_settings`
  ([ADR 0056](adr/index.md#0056)): the
  core reads nothing of the process, links no libc for it, and its `Io` holds no environment.
  git is the file `git` names, started by that path with no search (`src/exec/git.zig`); one
  that can't be started, not there or no file that runs, fails the operation as `Git.Missing`,
  with a cause that names the path (ADR 0165). A
  child gets the variables of the fields of `gitEnvironment` that are set, and those GitDesk
  sets on purpose (`GIT_TERMINAL_PROMPT=0`, `LC_ALL=C`, `LANGUAGE=C`, `GIT_PAGER=cat`,
  `GIT_EDITOR=true`, `GIT_MERGE_AUTOEDIT=no`, `GIT_OPTIONAL_LOCKS=0`), and nothing else. A shell fills each field from a
  variable of its own environment, the same one the core sets for git:

  | Field            | macOS and Linux       | Windows                          |
  | ---------------- | --------------------- | -------------------------------- |
  | `searchPath`     | `PATH`                | `PATH`                           |
  | `home`           | `HOME`                | `HOME`                           |
  | `user`           | `USER`                | `USERNAME`                       |
  | `tempDir`        | `TMPDIR`              | `TEMP` (set as `TEMP` and `TMP`) |
  | `sshAgentSocket` | `SSH_AUTH_SOCK`       | `SSH_AUTH_SOCK`                  |
  | `xdgConfigHome`  | `XDG_CONFIG_HOME`     | `XDG_CONFIG_HOME`                |
  | `noSystemConfig` | `GIT_CONFIG_NOSYSTEM` | `GIT_CONFIG_NOSYSTEM`            |
  | `userProfile`    | ignored               | `USERPROFILE`                    |
  | `appData`        | ignored               | `APPDATA`                        |
  | `localAppData`   | ignored               | `LOCALAPPDATA`                   |
  | `systemRoot`     | ignored               | `SYSTEMROOT`                     |
  | `programData`    | ignored               | `PROGRAMDATA`                    |

  A field that is unset leaves its variable out. `noSystemConfig` is set by the tests and the
  smoke test, so that git reads no system config of the machine, such as the credential helper
  beside Apple's git; an app started from the Finder has no such variable and leaves it out
  ([ADR 0250](adr/0250-a-setting-turns-gits-system-config-off.md)). The
  map for the commands in a repository, with `GIT_CEILING_DIRECTORIES` beside those, is built
  once, when a command first runs there (`Environments` in `src/exec/git.zig`); it never
  changes after, so concurrent effects read it without a lock and it lives as long as the
  executors.
- **The time and the time zone** are in `gd_settings` too, as the core reads no clock: `started`,
  the milliseconds since 1970-01-01 00:00 UTC when the shell made the core, which is the core's
  time until a minute passes, and `utcOffset`, the seconds its time zone was ahead of UTC then,
  negative behind it. A new repository's license names the year of that time in that zone
  ([ADR 0272](adr/0272-the-shell-passes-the-time-and-a-new-license-names-this-year.md)), and
  the remote's button words the date of a fetch seven days old or more in it.
- **The askpass helper** is named in `gd_settings` too: `askpass`, the absolute path of the
  program `gitdesk-askpass` the shell ships, which `zig build` installs in the prefix's `bin`, or
  null for none. A relative path fails `gd_create`, as a relative `git` does. With a helper, a
  command that talks to a remote runs with `GIT_ASKPASS` and `SSH_ASKPASS` naming it, and its
  effect ends with git's question while git waits; with null, git asks nothing and a remote
  that wants a password fails as it does in no terminal
  ([ADR 0252](adr/0252-git-asks-for-credentials-in-a-dialog.md), §3). The socket the helper
  asks through is in `tempDir`, else in the folder of the app's state. `gd_destroy` gives up
  every command that waits for an answer, and ends its git, before it returns.
- **C ABI.** GitDesk exports the library's functions under the prefix `gd`: `gd_create`,
  which takes a `gd_settings` (the machine's `CoreSettings`) and a `gd_create_failure` of the
  shell's, or null, which it writes where it makes no core: a kind, `GD_CREATE_FAILURE_SETTINGS`
  for a field that can't be read, `_PROJECT` for a path that is not absolute, with the name of
  the error (`StateDirNotAbsolute`, `GitNotAbsolute`, `AskpassNotAbsolute`), `_MEMORY`,
  `_THREADS` and `_ROUTES`, and a sentence for a log
  ([ADR 0275](adr/0275-the-librarys-create-says-why-it-made-no-core.md)); `gd_start`,
  which takes the callbacks and before which every message is dropped, `gd_send`,
  `gd_slice`, `gd_release_event` and so on, a message naming its window by its id. The
  project's `create` (`src/core.zig`) creates the
  executors with the paths and what git runs with, and the app core with `App.Given.of`, what it
  uses of the settings: `can`, the set of `ShellCan`, which crosses as `const gd_ShellCan *can`
  and `can_len`, as a list of an enum does, and which the app core keeps as an enum set. A
  replay makes its app core from the settings of the log's first line the same way, and a test
  with `App.Given` as it needs it. The project declares `build`, the commit the core is made
  from with `+changes` where git listed a change, which `tools/build_name.zig` asks git for at
  every build and the first line of a log names
  ([ADR 0281](adr/0281-a-log-names-the-build-it-was-recorded-on.md)). `zig build` writes the core as
  `zig-out/lib/libgitdesk.a` and as a dynamic library, and their C header, with the event
  structs, an id type per kind (`gd_view_id` with the `GD_VIEW_*` constants, `gd_effect_id`, …), a
  struct for each type a value of the ABI has and the typed inline functions for GitDesk's
  machine (`gd_send_commit_submit`, `gd_edit_CommitMessageForm_summary`, `gd_shown_ChangesView`,
  `gd_shown_as_ConfirmModel`, `gd_app_error_model`, the model of the app's error a shown event
  carries ([ADR 0270](adr/0270-the-apps-error-has-a-model-the-app-core-builds.md)), …), as
  `zig-out/include/gitdesk.h`, each struct, field, enum,
  case and word with the doc comment of its Zig source
  ([ADR 0262](adr/0262-the-header-carries-the-doc-comments-of-the-source.md)). None of them is
  checked in.
  Every value of GitDesk's
  machine that crosses is a struct; `zig build test` compares the header's structs and constants
  with the Zig side ([ADR 0017](adr/index.md#0017),
  [ADR 0046](adr/index.md#0046)).
- **The command line tool** is named in `gd_settings` too: `commandLineTool`, the absolute path of
  the program `gitdesk` the shell ships, `tool`, and the link Install Command Line Tool… makes to
  it, `link`, or null where the shell ships none, which leaves the install out
  ([ADR 0294](adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md)). The shell sends
  what the tool, the Dock or `open` hands the app as the app's actions `app.openRequest`, the
  tool's URL, and `app.openFolder`, a folder, which the core offers once its start is done.
- **An issue's text as a document**
  ([ADR 0303](adr/0303-an-issues-text-is-a-document-read-from-markdown.md)) crosses as a list of
  structs with lists does: `gd_Document` with `blocks` and `blocks_len`; `gd_Block` with `kind`
  (`gd_BlockKind`), `level`, `listDepth`, `quoteDepth`, `marker` (`gd_ListMarker`), `number`,
  `language`, `row`, `column` and `columnAlign` (`gd_ColumnAlign`), `has_readFrom` and
  `readFrom`, `runs` and `runs_len`; and `gd_Run` with `text`, `bold`, `italic`, `strike`, `code`
  and `link`. A table is its cells, blocks of the kind `GD_BlockKind_tableCell` in the order of
  the text, each with its row and column, and each names the table's first cell as the block it
  was read from ([ADR 0304](adr/0304-a-table-of-an-issues-text-is-cells-of-the-document.md)).
  A model has it beside the Markdown it was read
  from: `gd_IssueDetails.document` beside `description`, `gd_IssueCommentItem.document` beside
  `text`. The form's field is one too: `gd_IssueFields.description` and `comment`,
  `gd_NewIssueFields.description`, which a shell reads from `gd_form_IssueForm` and
  `gd_form_NewIssueDialog`, and sends whole with each change, as
  `gd_edit_IssueForm_description(core, window, revision, const gd_Document *)`; the core copies
  it. A block the shell got from the form's document keeps its `readFrom`, which the shell sends
  back with it, edited or not; one the person made has none. A shell that edits the Markdown as
  plain text sends one block of the kind `GD_BlockKind_opaque` with one run of its text, and none
  for an empty one. The completion of an issue's text takes `beforeCaret` as the text before the
  caret within the block it is in.
- **How a shell's build finds the core.** `zig build` installs the core in its prefix,
  `zig-out` or the folder `-p` names: the static library in its `lib` folder, the header in
  `include` and the askpass helper and the command line tool in `bin`. A shell's build is a step
  of `build.zig` that runs the shell's own build script once the core is installed, and passes it
  the absolute paths of the four, `libgitdesk.a`, the folder of `gitdesk.h`, `gitdesk-askpass`
  and `gitdesk`, as its arguments
  after the version and the configuration; the script reads the core from nowhere else. The
  macOS shell's script is `shells/macos/build.sh` ([section 6.6](architecture-macos-shell.md)).
- **Typed executors.** The machine names the Zig types of each effect's request, result and
  progress. GitDesk's executors are written on them, so one that returns the wrong shape doesn't
  compile
  ([ADR 0036](adr/index.md#0036)).
