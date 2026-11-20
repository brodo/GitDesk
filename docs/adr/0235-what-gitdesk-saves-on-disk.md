# What GitDesk saves on disk

What GitDesk remembers between sessions is one file, `state.json`. This ADR says who reads and
writes it, and what it holds as far as a file written by one version must be read by the next.
How worktrees, the settings and the windows behave is not its subject.

## Decision

### The file

- **The saved state is one JSON file, `state.json`, in the folder the shell names.** The folder
  is `stateDir` of the settings the shell creates the core with
  ([ADR 0232](0232-the-c-abi-and-the-header.md)), absolute, where the platform keeps the data of
  an app; the core looks for no place itself
  ([ADR 0228](0228-the-core-is-pure-and-executors-do-its-io.md)). A file GitDesk writes whole is
  the least to get wrong, and JSON is what `std` reads and writes without a schema; git's config
  and a database are refused.
- **Only the executors of the `State.*` effects touch it.** They read it once and write it whole
  after each change, to a temporary file that is synced and then takes its place, so a crash
  leaves the old state and not half a file. A shell reads and writes none of it: what a shell
  keeps is the platform's own, such as where a window is and how large
  ([ADR 0229](0229-what-is-the-cores-and-what-is-a-shells.md)).
- **A file of another version reads.** A field the file lacks has its default, a setting too,
  and one GitDesk doesn't know is skipped; a missing file is a first start. The file has no
  version number and no migration: a change to it adds a field with a default, so an older and a
  newer GitDesk each read what the other wrote. A file that is not what GitDesk wrote fails the
  start; it is not replaced.
- **The order of the writes is the runtime's.** Every effect that reads or writes the file names
  the turn `SavedState`, an effect's turn of the library
  ([ADR 0236](0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md)): a step waits
  until no step that asked before it is in flight, and holds the turn for its effect alone. The
  store holds no lock. A lock would leave the order to the threads, where the simulator can't
  hold it and a log doesn't record it; the state as a subject of the whole call would let a
  clone keep every other window from saving.

### What it holds

- **Whether the welcome is done** (`welcomeCompleted`).
- **The repositories, each by the path of its working tree** (`repositories`, in the order they
  were added). The path is a repository's identity everywhere: in the model, the snapshots and
  every param, payload and request. The name shown is the last part of the path or an alias, so
  two repositories may share a name; identified by name, the second would replace the first.
  What is kept per repository names it by that path: its alias (`aliases`) and its worktree.
- **The worktree a repository has open in place of its own folder** (`worktrees`, pairs of
  repository and worktree, the worktree by its folder). A repository is in the list once,
  whatever worktree is open in it; a worktree as a repository of its own would put a row per
  worktree in the list. Kept for every repository, not for one, so that going to another
  repository and back opens the worktree that was open.
- **The windows open at the last quit** (`windows`, the repositories open in windows, the one in
  front last), written at the quit and at no other time
  ([ADR 0236](0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md)). The file names
  no single current repository.
- **How a diff is shown** (`diff`).
- **The app's settings** (`settings`): which confirmations are shown, what a branch switch does
  with the changes, and the editor and the terminal. The settings are the core's and no shell
  holds or sends them ([ADR 0229](0229-what-is-the-cores-and-what-is-a-shells.md)): kept in
  each shell, three shells would save the same values, and a confirmation could not turn its
  own prompt off.
- **The editor and the terminal are each a program or none.** A program is the id the shell
  gives it, the platform's own, such as a bundle identifier, with the name it had when it was
  chosen. The core never reads into the id; none means the system's default. The name is kept
  so that a program that is gone can still be named. An enum of programs in the core would make
  each program a change to the core and the header.
- **The identity is not in it.** It is `user.name` and `user.email` of git's global config,
  which git itself reads.

### What the file says and what the core shows

- **The file names what opened.** An operation that opens a working tree reads its status first,
  then saves, and only then changes the model; a read or a save that fails leaves both as they
  were. A saved worktree whose folder is gone gives way to the repository's own folder, in the
  model and in the file. A repository whose folder is gone stays in the file, and opens once its
  folder is back, such as a disk plugged in again.

## Consequences

- To undo: a field taken out of the file, or one whose meaning changes, needs a migration, which
  GitDesk does not have: files of both shapes are on users' disks. Moving the file, or handing
  it to a shell, changes the settings every shell passes and what every shell implements.
  Identifying a repository by anything but its path changes the file, the C header and every
  request. Taking the settings out of the core changes the header and every shell.
- A test, or a shell that wants its own place, names another folder.
- The file is read once, so a change made to it while GitDesk runs is lost at the next write.
- The simulation's fake keeps a saved state of its own, and holds that with nothing in flight
  it names what the core shows ([ADR 0234](0234-the-simulation-and-what-a-world-implements.md)).
