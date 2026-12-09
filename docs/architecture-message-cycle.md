# 2. The message cycle

Section 2 of [GitDesk's architecture](architecture.md).

The cycle is the library's. What GitDesk adds:

- **Operations without IO**: including or excluding a file, a hunk or lines of a file, setting
  the filter of the changed files, and entering amend mode.
- **An operation is steps** the app core orders (`src/app/steps.zig`,
  [ADR 0060](adr/index.md#0060)), from the commands each operation runs, its command table
  (`src/app/steps/commands.zig`); what the model takes from each step is the folds'
  (`src/app/steps/folds.zig`).
  Each step asks for one effect: one git command, one read of several such as the status, or one
  change of the app's saved state. Committing asks for `Git.ResetIndex`, then
  `Git.Add {paths}`, then `Git.Apply {lines}` for the files included in part, then
  `Git.Commit {message}`, then `Git.Status`. The model takes what each step brought as it ends.
  A step may also ask the person: a command that talks to a remote ends with git's question,
  the call asks with its dialog, and the next step is `Git.Answer` with what was typed, or
  `Git.GiveUp` after a cancel
  ([architecture-operations.md](architecture-operations.md), "git's questions").
- **Requests that say everything.** `prepare` makes a call's request from the model once: the
  checked values of the form that was submitted, the branch, sha or path the params stand for,
  the path a folder and a name make (§7.3). A commit or a rebase confirmed in a dialog is checked
  against the form under it, the commit message or the rebase dialog: one that is no longer valid
  fails the call with `Form.Invalid` before any step, the confirmation closes, and the form shows
  why on its field
  ([ADR 0093](adr/index.md#0093)). A
  form submitted without a confirmation is checked in the message that submits it, and stays
  open with the error should the check fail. Every step reads the request to make the request
  of its command, so no command does what a model that changed while the call ran says. No
  executor gets the request. The steps that read the model read what it holds when they run,
  because that is what they are for: the first step checks the call against the model once its
  turn comes, and keeps what the call needs of it, such as the repository a removal leaves open;
  each step asks whether the window still shows the working tree the call was made for; the
  status names the tags that wait for a push and the branches already counted; the reads after
  the status read again the diff that is shown (§7.3), the comparison asked for, the first
  page of the branch the history shows and what a move of HEAD changed of what the window
  shows; and a failure is worded with the names the model holds, such as the remote of the
  branch shown. The header of `src/app/steps.zig` lists them.
  `prepare` changes nothing: what a call changes when it starts, such as the file it selects,
  its first step changes (`started` in `app/steps.zig`). A call that waits for another of its
  repository starts once that one ends, so its first step checks the request against the model
  as it is then ([ADR 0079](adr/index.md#0079)).
  A call that only reads the repository waits for none, and starts when it is made: a file
  selected during a push is selected at once, and its diff loads while the push runs
  ([ADR 0081](adr/index.md#0081)). So does one that writes the app's saved state alone, the diff
  settings and an alias, beside a fetch in the background; a change of the layout of a diff
  reads no status.
- **The status after every operation.** An operation that changes a repository ends with
  `Git.Status`, a fresh **status snapshot**, the way GitHub Desktop re-reads `git status` after
  each operation.
- **What follows a failed step.** A command that fails doesn't end the call at once: the status
  it left is read, and then the operation fails with the command's error. Where the status has
  conflicts and the operation can stop at them (a pull, a merge, a rebase, a cherry-pick, a
  revert, restoring the stash, continuing), the error is `Git.MergeConflict`, which only the app
  core raises. Such an error carries no data: the status is the model's already.
- **The start checks git's version first.** `Op.LoadAppState` asks for `Git.Version` before any
  other effect of git: the path of the program the settings name and the three numbers of
  `git --version`. The oldest git GitDesk runs with, 2.38, is the constant `oldest_git` of the app
  core; an older one ends the start with `Git.TooOld`, which only the app core raises and whose
  data are the program and its version. `StartErrorView` says which git was found, at which path,
  and which version GitDesk needs: "The git at /usr/bin/git is version 2.34.1, and GitDesk needs
  git 2.38.0 or newer. Update git, then try again." Trying again asks for the version again. A
  git that can't be started ends the start with `Git.Missing`, and one whose version can't be
  read with `Git.Failed` and its words, on the same view. Nothing after the start asks for the
  version. The start runs in no window: once git's version, the saved state and the identity are
  read, it opens the windows a quit saved (`.openEach`), or the window of no repository where it
  saved none, and each reads its repository (`Op.OpenWindow`). A start that fails opens the window
  of no repository, which shows `StartErrorView`, and one tried again from there opens the windows
  saved beside it
  ([ADR 0236](adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md))
  ([ADR 0162](adr/index.md#0162),
  [ADR 0165](adr/index.md#0165)).
- **A status that can't be read after a command** is read once more. If that fails too, the call
  fails with the command's error, or with "It was done, but the changes couldn't be read after
  it:" and git's words; the model says its status is unread, a notice says so, and
  `ErrorDialog` offers `status.readAgain`, which runs `Op.RefreshStatus`
  ([ADR 0137](adr/index.md#0137)).
- **The saved state names the worktree each repository has open.** An operation that opens one
  reads its status first, then saves it, and the model takes the status after that; where the
  save fails, nothing opens, and the window takes the status read only where it is of the working
  tree it shows, as of the repository open picked again from the list; a window
  that opens saves the working tree that opened where the saved state named another, its own
  folder where the worktree is gone, and a removal of a window's repository forgets it, and the
  window shows none
  ([ADR 0138](adr/index.md#0138)).
- **With no repository open, the blank slate shows.** `App.Route` leads to `NoRepositoriesView`
  while the window's `repositoryOpen` doesn't hold: in the window of no repository and after a
  removal of its repository. A window whose repository can't be opened, its folder gone or
  holding no repository, shows `MissingRepositoryView`, as GitHub Desktop does: "Can't find …",
  with Check Again, which opens the window anew, and Remove (`window.missing`). The
  repositories kept stay in the saved state, and the blank slate offers their list,
  `RepositoryListFoldout`, while there is one (`app.hasRepositories`), where one whose folder is
  gone asks to be removed or opens once its
  folder is back. The list is a global view: over the blank slate it offers the menu bar's
  actions but those that act on the repository open, whose conditions read the window's
  `repositoryOpen`, `repository.remove.open` among them. The app's own (the settings, About,
  Quit, a new window and the help, which act in no window, creating,
  cloning and adding a repository, the list) are offered whether one is open or not
  ([ADR 0191](adr/index.md#0191)). A page of the help that doesn't open is the app's error,
  which no window shows, until `app.error.dismiss`.
- **A row of the list of repositories has no menu.** The list opens a repository in the window
  and adds one; what is done to a repository is done to the one open, from the Repository menu.
  One open in another window brings that window forward, and `repository.openInNewWindow` opens
  one in a window of its own. A
  repository picked whose folder is gone, or holds no repository, fails `Op.SwitchRepository`
  with `Repository.Missing`, whose quiet error route goes to `RemoveMissingRepositoryDialog`, so
  the event carries no error beside it: a `ConfirmModel` that names the folder, whose Remove
  runs `Op.RemoveRepository` for it, with no folder to move to the trash, and whose Cancel keeps
  it. One that another window opened since, its folder there again, is not forgotten: Remove
  brings that window forward and closes the dialog (`RemoveMissing.Route`)
  ([ADR 0223](adr/index.md#0223)).
- **Changes from outside**, such as a terminal `git` command. The source `Folder.Watch` is on
  for the working tree open, and the executors watch it and its git folders
  ([ADR 0136](adr/index.md#0136)):
  once a change settled, its run starts the task `ReadChanges`, which reads the status again,
  the diff that is shown and the comparison, as `Op.RefreshStatus` does
  ([ADR 0157](adr/index.md#0157)). Started while a read runs,
  the task reads once more after it
  ([ADR 0198](adr/index.md#0198)). A
  shell also sends the action
  `app.activated` when the app becomes active again, which runs `Op.RefreshStatus`
  ([ADR 0044](adr/index.md#0044)), whatever is on top: the views that take the global actions
  take it, and so does each dialog over a repository but git's questions.
- **Background work**: a periodic fetch, as the task `AutoFetch`, which the source `Fetch.Due`
  starts with an interval; the read of changes from outside, as `ReadChanges`, which
  `Folder.Watch` starts (§7.1); and the notification `minute`, which the source `Clock.Minute`
  posts each minute while a working tree is open, for the times the app core words
  ([ADR 0156](adr/index.md#0156),
  [ADR 0157](adr/index.md#0157)). `minute` changes nothing of
  the model: the view shown again after it words its times with the time of that message
  (§7.5).
- **Values a type can't rule out.** The app core checks a value where it comes in: an empty
  path in a payload fails the operation with `Input.Invalid`, and a result that holds one is
  refused with `Result.Invalid`, like a failure
  ([ADR 0038](adr/index.md#0038)).
- **What must hold is asserted, where it holds.** The functions of the app core that change the
  model say with `uim.Always.at(.name, condition)` what they need and what they leave, each from
  what it has at hand ([ADR 0242](adr/0242-the-core-asserts-what-must-hold-where-it-holds.md),
  [ADR 0283](adr/0283-an-app-core-states-what-is-sometimes-so.md)). The name says the fact that
  holds, such as `.a_pick_for_each_line` or `.status_taken_once`, and the calls that state the
  same fact share it. A function that finds otherwise ends the process, with a panic that names
  the assertion:
  - a call's steps (`inOrder` and the steps, `src/app/steps.zig`, the command table and the
    folds of `src/app/steps/`): a call asks for its commands
    in their order, each once, and for no command once the status that ends them is read; it is
    done only where no command failed; it holds a status only while the saved state is made to
    name what it opens; it restores a stash only where its own `Git.StashPush` made one; the status it
    reads to open a working tree is of the first candidate left, the repository's own folder
    being the last; a page of the history adds to the commits loaded and takes none away, and a
    diff shown is no older than the one it replaces;
  - a window's model between two messages (`Window.consistent`, `src/app.zig`, after every
    step, status and view opened or closed): a diff is shown with its hunks and the number of
    its read, and a file is selected by the request kept as asked for last; no file selected is
    of the working tree, and the files of commits are those of the commits selected; a
    comparison is shown with its branch and both its sides, and not while the history shows a
    branch that is not checked out, the one branch whose commits the model holds apart; commits
    moved have a place among the commits loaded; the status held is of the working tree open,
    the commits loaded start with its first page, and its index holds each of its changed and
    conflicted paths, set with it in one place (`holdStatus` of `src/app/status.zig`, the index
    `src/app/status_index.zig`); without a status the model holds no commit and its index
    nothing; the commit message is open;
  - a window's model as it goes (`Window.step`): what a call read for the window is let go of by
    the window's start, and by any call that took a step after its first;
  - the lines picked (`src/app/lines.zig`, `Window.pickLines` of `src/app/picks.zig`): a pick
    has a flag for each line of its hunks, a file is included as its picks say, a checkbox
    leaves no file included in part, and a patch of picked lines has on its kept side the lines
    the diff has there;
  - the lists (`src/app/commit_list.zig`, `src/app/held.zig`, the lists of `Shared`): a list of
    commits names a sha once, at the place it keeps of it, a repository forgotten is in the list
    no more, and a repository has one alias and one worktree open at most.

  An assertion is of what the app core's own code made. What comes from outside, a result of
  git, a payload, the saved state, is checked where it comes in and refused, as above, and is
  never asserted: where a list is git's, the app core asserts of it only what holds of any, or
  what the executor that read it makes of it by its own code. A status names a changed and a
  conflicted path once, as `parseStatus` reads one that git names twice; a page of the history
  names a commit once, as `parseLog` reads a sha a log names twice; and the saved state names a
  repository once, as `Store.read` reads one a state file names twice
  ([architecture-executors.md](architecture-executors.md)).
  The texts, `templates.zig`, the view models, the dialogs, the rows of a diff and the checks of
  a form word, draw and check what a user typed, and assert nothing.
