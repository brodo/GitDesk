# GitDesk architecture: pure core, injected IO, thin shells

GitDesk has three layers: a Zig core with all logic, IO that is injected into it, and three thin
native shells (AppKit, WinUI 3, GTK). The part that drives the UI is a **reusable library**, the
UI machine library in [uim/](../uim/README.md); GitDesk is its first user.

The library's architecture is described in
[uim/docs/architecture.md](../uim/docs/architecture.md): the layers, the message cycle, executors,
threads, the host, the C ABI, operation modes, cancelling and long lists. This document says how
GitDesk uses it. Its sections have the same numbers as the library's, and each one assumes the
library's section.

- [uim/docs/ui-machine-format.md](../uim/docs/ui-machine-format.md): The machine format
- [src/machine.zig](../src/machine.zig): GitDesk's machine and its conditions, each with the
  values of the live state, the view or the params it reads, and
  [src/types.zig](../src/types.zig) its types. A machine with a mistake doesn't compile
- [src/app.zig](../src/app.zig): GitDesk's app core, with its request builders, the steps of
  each operation, view models and forms in `src/app/`
- [src/core.zig](../src/core.zig): The core as a library with the C ABI, and its executors in
  `src/exec/`
- [adr/](adr/): The reasons behind the design, as architecture decision records

## 1. Layers

Why: [ADR 0001](adr/0001-zig-core-with-native-shells.md) (Zig core, native shells),
[ADR 0003](adr/0003-pure-core-with-injected-io.md) (pure core, injected IO) and
[ADR 0008](adr/0008-ui-machine-library-stays-in-gitdesk.md) (where the library lives).

- Runtime: the library, unchanged
- App core: the model of repositories, the request builders, the steps of each operation, the
  view models and form validators (`src/app.zig`)
- Host / bridge: the library, with GitDesk's routes of its effects and of its sources
- Executors: Zig executors for git, files and the app's saved state (`src/exec/`), one per
  effect. They run the `git` command line
  ([ADR 0042](adr/0042-executors-run-the-git-command-line.md)). GitDesk is a client for plain
  git, so there is no executor for a hosting service's API and no account
  ([ADR 0041](adr/0041-gitdesk-is-a-client-for-plain-git.md))
- Shells: AppKit, WinUI 3 and GTK. The AppKit shell exists, in `shells/macos`
  ([ADR 0045](adr/0045-the-macos-shell-is-a-swift-package-with-one-bridge.md))

## 2. The message cycle

The cycle is the library's. What GitDesk adds:

- **Operations without IO**: including or excluding a file, a hunk or lines of a file, setting
  the filter of the changed files, and entering amend mode.
- **An operation is steps** the app core orders (`src/app/steps.zig`,
  [ADR 0060](adr/0060-an-operation-is-steps-the-app-core-orders-and-an-executor-runs-one-effect.md)).
  Each step asks for one effect: one git command, one read of several such as the status, or one
  change of the app's saved state. Committing asks for `Git.ResetIndex`, then
  `Git.Add {paths}`, then `Git.Apply {lines}` for the files included in part, then
  `Git.Commit {message}`, then `Git.Status`. The model takes what each step brought as it ends.
- **Requests that say everything.** `prepare` makes a call's request from the model once: the
  checked values of the form that was submitted, the branch, sha or path the params stand for,
  the path a folder and a name make (§7.3). A commit or a rebase confirmed in a dialog is checked
  against the form under it, the commit message or the rebase dialog: one that is no longer valid
  fails the call with `Form.Invalid` before any step, the confirmation closes, and the form shows
  why on its field
  ([ADR 0093](adr/0093-a-confirmation-closes-when-the-form-under-it-is-no-longer-valid.md)). A
  form submitted without a confirmation is checked in the message that submits it, and stays
  open with the error should the check fail. Every step reads
  the request to make the request of its effect, so no step reads a model that changed while the
  call ran, but the one that reads the diff that is shown again after the status (§7.3). No
  executor gets it.
  `prepare` changes nothing: what a call changes when it starts, such as the file it selects,
  its first step changes (`started` in `app/steps.zig`). A call that waits for another of its
  repository starts once that one ends, so its first step checks the request against the model
  as it is then ([ADR 0079](adr/0079-prepare-only-reads-and-a-call-changes-the-model-in-its-first-step.md)).
  A call that only reads the repository waits for none, and starts when it is made: a file
  selected during a push is selected at once, and its diff loads while the push runs
  ([ADR 0081](adr/0081-a-call-that-only-reads-its-subject-takes-no-turn.md)).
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
  `git --version`. The oldest git GitDesk runs with, 2.36, is the constant `oldest_git` of the app
  core; an older one ends the start with `Git.TooOld`, which only the app core raises and whose
  data are the program and its version. `StartErrorView` says which git was found, at which path,
  and which version GitDesk needs: "The git at /usr/bin/git is version 2.34.1, and GitDesk needs
  git 2.36.0 or newer. Update git, then try again." Trying again asks for the version again. A
  git that can't be started ends the start with `Git.Missing`, and one whose version can't be
  read with `Git.Failed` and its words, on the same view. Nothing after the start asks for the
  version
  ([ADR 0162](adr/0162-gitdesk-names-the-oldest-git-it-runs-with-and-checks-it-at-start.md),
  [ADR 0165](adr/0165-a-failure-whose-cause-lasts-is-an-error-of-its-own.md)).
- **A status that can't be read after a command** is read once more. If that fails too, the call
  fails with the command's error, or with "It was done, but the changes couldn't be read after
  it:" and git's words; the model says its status is unread, a notice says so, and
  `ErrorDialog` offers `status.readAgain`, which runs `Op.RefreshStatus`
  ([ADR 0137](adr/0137-a-status-read-that-fails-after-a-command-is-read-again-and-then-said.md)).
- **The saved state names the working tree the core shows.** An operation that opens one reads
  its status first, then saves it, and the model takes the status after that; a start saves the
  working tree that opened where the saved state named another, and a removal of the current
  repository forgets it once it is known which opens in its place
  ([ADR 0138](adr/0138-the-saved-state-names-the-working-tree-the-core-shows.md)).
- **With no repository open, the blank slate shows.** `App.Route` leads to `NoRepositoriesView`
  while `app.repositoryOpen` doesn't hold: at a start where none of the repositories kept opens,
  and after a removal after which none does. The repositories kept stay in the saved state, and
  the blank slate offers their list, `RepositoryListFoldout`, while there is one
  (`app.hasRepositories`), where one whose folder is gone asks to be removed or opens once its
  folder is back. The list is a global view: over the blank slate it offers the menu bar's
  actions but those that act on the repository open, whose conditions read
  `app.repositoryOpen`, `repository.remove.open` among them. The app's own (the settings, About,
  Quit, installing the command line tool, creating, cloning and adding a repository, the list,
  the help) are offered whether one is open or not
  ([ADR 0191](adr/0191-with-no-repository-open-the-blank-slate-shows.md)).
- **A row of the list of repositories has no menu.** The list switches to a repository and adds
  one; what is done to a repository is done to the one open, from the Repository menu. A
  repository picked whose folder is gone, or holds no repository, fails `Op.SwitchRepository`
  with `Repository.Missing`, whose quiet error route goes to `RemoveMissingRepositoryDialog`, so
  the event carries no error beside it: a `ConfirmModel` that names the folder, whose Remove
  runs `Op.RemoveRepository` for it, with no folder to move to the trash, and whose Cancel keeps
  it
  ([ADR 0223](adr/0223-the-list-of-repositories-has-no-menu-of-its-rows.md)).
- **Changes from outside**, such as a terminal `git` command. The source `Folder.Watch` is on
  for the working tree open, and the executors watch it and its git folders
  ([ADR 0136](adr/0136-the-executors-watch-the-working-tree-and-a-task-waits-for-a-change.md)):
  once a change settled, its run starts the task `ReadChanges`, which reads the status again,
  the diff that is shown and the comparison, as `Op.RefreshStatus` does
  ([ADR 0157](adr/0157-the-watcher-and-the-tick-are-sources.md)). Started while a read runs,
  the task reads once more after it
  ([ADR 0198](adr/0198-a-task-asked-for-while-it-runs-runs-once-more-where-it-says-so.md)). A
  shell also sends the action
  `app.activated` when the app becomes active again, which runs `Op.RefreshStatus`
  ([ADR 0044](adr/0044-a-shell-asks-for-a-fresh-status-with-an-action.md)).
- **Background work**: a periodic fetch, as the task `AutoFetch`, which the source `Fetch.Due`
  starts with an interval; the read of changes from outside, as `ReadChanges`, which
  `Folder.Watch` starts (§7.1); and the notification `minute`, which the source `Clock.Minute`
  posts each minute while a working tree is open, for the times the app core words
  ([ADR 0156](adr/0156-the-machine-names-its-sources-and-the-host-runs-them.md),
  [ADR 0157](adr/0157-the-watcher-and-the-tick-are-sources.md)). `minute` changes nothing of
  the model: the view shown again after it words its times with the time of that message
  (§7.5).
- **Values a type can't rule out.** The app core checks a value where it comes in: an empty
  path in a payload fails the operation with `Input.Invalid`, and a result that holds one is
  refused with `Result.Invalid`, like a failure
  ([ADR 0038](adr/0038-the-app-core-checks-what-a-type-cant-say.md)).

## 3. Executors and routing

Why: [ADR 0042](adr/0042-executors-run-the-git-command-line.md).

- core
  - Effects with an executor (`routed` in `src/exec/executors.zig`):
    - the app's saved state: `State.Read`, `State.Welcomed`, `State.Open`, `State.Forget`,
      `State.Rename`, `State.ShowDiffs`, and the settings, `State.Settings` and
      `State.PromptOff`
    - git itself: `Git.Version`, which runs `git --version` and reads its first three numbers
      (ADR 0162)
    - git's global config: `Git.Identity`, `Git.SetGlobalConfig`
    - reads: `Git.Status`, `Git.TopLevel`, `Git.Diff`, `Git.Log`, `Git.Compare`
    - making a repository: `Git.Init`, `Git.Clone`
    - changes of a working tree: `File.Write`, `File.AppendLine`, `Git.ResetIndex`, `Git.Add`,
      `Git.Apply`, `Git.Commit`, `Git.ResetHard`, `Git.Clean`, `Git.RestoreFile`, `Git.ResetSoft`
    - commands that can stop at a conflict, and what follows one: `Git.Revert`, `Git.StashPop`,
      `Git.ResolveFile`, `Git.Continue`, `Git.Skip`, `Git.Abort`
    - branches: `Git.Branch`, `Git.Switch`, `Git.BranchRename`, `Git.BranchDelete`, and
      `Git.CheckoutDetached` for a commit without a branch
    - bringing commits from one place to another, and setting a branch back: `Git.Merge`,
      `Git.Rebase`, `Git.CherryPick`, `Git.ResetMixed`
    - commits of the current branch written again: `Git.Reorder`, `Git.Squash`
    - the stash and tags: `Git.StashPush`, `Git.StashDrop`, `Git.Tag`, `Git.TagDelete`
    - worktrees: `Git.WorktreeAdd`, `Git.WorktreeRemove`
    - the remote: `Git.SetRemote` for the URL of `origin`, `Git.RemoveRemote`, `Git.Fetch`,
      `Git.Pull`, `Git.Push` (plain, forced or publishing a branch)
    - the rest of the repository settings: `Git.RepositorySettings`, which reads what they start
      with, and `Git.SetLocalConfig`
  - Runs in: a Zig executor on a thread of the host, which runs `git` as a child process
  - Sources with a runner (`sourceRoutes` of `src/core.zig`): `Folder.Watch`, the executors'
    watcher of the working tree open (ADR 0136, ADR 0157), and the intervals `Fetch.Due` and
    `Clock.Minute`, which `uim.host.every` runs. Each run is on a thread of the host of its own,
    from on to off. No source is the shell's.
- shell
  - Effects: `Clipboard.Copy`, `External.Open` (browser, editor, terminal or Finder),
    `External.Programs`, the editors and the terminals installed, `Notifications.RequestPermission`,
    `Updates.Check`, `CLI.Install`, and `Folder.Trash`, which moves a repository's folder to the
    trash of the platform
    ([ADR 0122](adr/0122-a-removed-repository-goes-to-the-trash-through-the-shell.md))
  - Runs in: the shell, over the C ABI
  - A request to open something names its target: a path, a help topic or the global git config.
    It carries no URL ([ADR 0040](adr/0040-an-open-request-names-its-target.md)). An editor, a
    terminal and git's config name the program the settings name, by the id the shell gave it, or
    none for the system's default
    ([ADR 0207](adr/0207-the-settings-name-the-editor-and-the-terminal-and-the-shell-lists-those-installed.md))
  - Which programs a platform knows as editors and terminals, and how it finds those installed,
    is the shell's. `External.Programs` answers those it finds, each as a `Program`, its id and
    the name the system calls it; `app.settings.open` runs `Op.ListPrograms`, which asks for it
    before `AppSettingsDialog` opens. A shell that lists none answers two empty lists; a read
    that fails, with any error but a cancel, ends the call as done, and the dialog opens with no
    program found and no error shown (ADR 0207)
  - An effect without an executor is the shell's: that is the host's rule.
  - What a shell can do of what a shell may lack is `can` in `gd_settings`, a set of
    `ShellCan`, and the core offers an action whose effect needs a case only while the shell
    named it
    ([ADR 0175](adr/0175-a-shell-says-what-it-can-do-and-the-core-offers-nothing-it-cant.md)).
    The cases, each with its effect and the action a condition of the machine guards:

    | Case              | Effect                            | Action                          | Condition               |
    | ----------------- | --------------------------------- | ------------------------------- | ----------------------- |
    | `checkForUpdates` | `Updates.Check`                   | `about.checkForUpdates`         | `shellChecksForUpdates` |
    | `installCLI`      | `CLI.Install`                     | `app.cli.install`               | `shellInstallsCLI`      |
    | `notify`          | `Notifications.RequestPermission` | `notifications.grantPermission` | `shellNotifies`         |
    | `chooseProgram`   | `External.Open`, `chooser`        | `repository.openWith`           | `shellChoosesProgram`   |

    Without `checkForUpdates` the about dialog's model, `AboutModel`, has no `checkForUpdates`,
    the words of its button; without `notify` the settings' sections,
    `FormDialogModel.sections`, have no `notifications`.

    A case the settings don't name is one the shell can't: the action is absent, with no
    reason, and no model shows it. Opening a web page or a file, git's config among them, is no
    case: every shell can. The app core is created with what it uses of the settings,
    `App.Given`, which `App.Given.of` makes from them (§6).
- none
  - Operations: include or exclude a file, a hunk or lines, the filter of the changed files,
    commit options, merge strategy, entering or leaving amend mode, clearing a comparison
  - Runs in: the app core itself (the first step is `done`)

How an executor works:

- **It is written on the types of its effect**: it gets the effect's request and returns its
  result, and one that returns the wrong shape doesn't compile. One `Executors` value, with git
  and what it runs with, the environment of git in each repository and the app's state, is the
  implementation of every effect it routes: its `run` takes the effect at compile time, and
  `Host.routesOf` makes the routes
  ([ADR 0048](adr/0048-a-core-gets-settings-and-a-job-needs-no-host.md),
  [ADR 0051](adr/0051-a-core-reads-nothing-of-its-process-and-the-host-says-its-rules-in-types.md)).
- **It runs one effect and decides nothing.** Which step follows which, and what a failed step
  leaves to do, is the app core's.
- **It acts on the call's subject.** A git command runs in the working tree of the repository
  the subject names, and in no repository around it. `Git.Status` names the repository it
  reads, `Git.TopLevel` the folder whose working tree it looks for, and `Git.Init` the folder it
  makes a repository, and `Git.Clone` the folder it clones into; the commands of git's global
  config run in no repository.
- **The status snapshot** is read with `git status --porcelain=v2 -z --branch --show-stash`,
  `git for-each-ref`, `git remote`, `git config` for the remote each branch names,
  `git worktree list --porcelain -z`, `git rev-list`, `git log`
  with a format of GitDesk's own and, with a stash, `git log` of the stash's commits. It holds
  the worktrees of the repository, the main one first, each with its branch or commit and
  whether git keeps it locked or finds its folder gone, the one it is read in named by the path
  the status names
  ([ADR 0117](adr/0117-the-worktree-list-is-worded-by-its-model-and-offers-what-git-does.md)).
  It holds the branch, the default
  branch (the one `origin/HEAD` names, else `main` or `master`), the branches and which of them
  have an upstream, the remote the branch's fetch, pull and push use (the one
  `branch.<name>.remote` names, with a branch to merge or without one, else `origin`, else the
  first there is, [ADR 0148](adr/0148-the-remote-of-a-branch-is-the-one-its-config-names.md)),
  the distance to the upstream, the changes, the files of the newest stash, the operation in progress and its conflicts, and the first page of
  commits. It lists the branches of the remotes too, from the same `git for-each-ref`, in the
  order of their full refs: each with its remote, the longest name `git remote` lists that starts
  its ref, so a remote whose name has a slash is cut right; whether the remote's HEAD names it,
  which has no entry of its own; and the local branch whose upstream it is, read as a full ref,
  the current one if it is, else the first by name
  ([ADR 0215](adr/0215-the-sidebar-lists-the-branches-as-a-tree-and-selecting-one-shows-its-history.md)).
  A change has a kind of the status's own, `StatusKind`, which is what git says of the
  path against the last commit and the index: `untracked` (`?`), `added` (the index has it and
  the last commit has not: `A` in the index, or `A` in the working tree of a file added with
  intent only, as a patch of picked lines that failed leaves it), `modified` or `deleted`. A row
  of the changes view, the filter of the changed files, and a file of a commit or of the stash
  have the kind a person sees, `ChangeKind`: `new`, `modified` or `deleted`, where untracked and
  added are both new; what depends on git tracking a file reads the status's kind
  ([ADR 0186](adr/0186-the-status-says-of-a-new-file-whether-git-tracks-it.md)). The files of
  the stash are its changes against the commit it was made on, and the
  untracked files it took, which are new. The operation is the merge, rebase, cherry-pick,
  revert or `git am` git keeps a file or folder of: a squash merge that waits for its commit
  (`SQUASH_MSG`) is a merge, a cherry-pick or a revert of several commits is named while git's
  sequencer has commits left, and `rebase-apply` that holds `applying` is a `git am`. A rebase
  whose folder `rebase-merge` holds `amend` and whose last step done is an `edit` waits for the
  commit to be changed: the status says `editing`
  ([ADR 0168](adr/0168-patches-that-stop-are-named-as-such-and-a-rebase-stopped-to-edit-says-what-it-waits-for.md)).
  While a `git am` or a rebase that applies patches (`rebase-apply` without `applying`) waits,
  `patch` is the subject of the patch it stopped at, the first line of
  `rebase-apply/final-commit`, for a rebase that of the commit picked; with no file conflicted,
  `patchNotApplied` says that the index holds what HEAD has
  (`git diff-index --cached --quiet HEAD`): none of the patch is applied, whether it didn't
  apply or each conflict was resolved to the branch's side
  ([ADR 0177](adr/0177-a-patch-that-is-not-applied-is-skipped-by-its-own-action.md),
  [ADR 0181](adr/0181-a-rebase-that-applies-patches-skips-a-patch-not-applied-by-its-own-action.md)).
  Else it is `conflictsLeft` while a file is conflicted: the
  conflicts of a command that is over, such as a stash pop, so a status with a conflicted file
  always names why
  ([ADR 0071](adr/0071-the-status-names-why-files-are-conflicted.md),
  [ADR 0091](adr/0091-commits-are-picked-in-the-order-of-the-history-and-wait-while-some-are-left.md),
  [ADR 0100](adr/0100-a-squash-merge-waits-as-a-merge-until-it-is-committed.md)). While an
  operation waits or conflicts are left, `resolved` names the files whose conflict was resolved
  and git still holds, as `git ls-files --resolve-undo -z` lists them, read beside the history:
  git keeps them past the end of the operation, so the status names none while nothing waits,
  and none that is conflicted again
  ([ADR 0173](adr/0173-the-conflicts-dialog-lists-the-files-resolved-and-undoing-is-theirs.md)).
  A detached HEAD is the
  branch `HEAD`. A renamed file is
  a deleted and a new one. `unpushedTags` is always 0: which tags the remote lacks is known only
  by asking it. `lastFetched` is the time git last wrote `FETCH_HEAD`, in seconds, which
  `git rev-parse --git-path FETCH_HEAD` names: a fetch or a pull writes it, in GitDesk or
  outside it, and a clone or a push doesn't; a linked worktree has one of its own, as git keeps
  it. It is null without the file
  ([ADR 0152](adr/0152-a-time-is-worded-by-how-long-ago-it-was.md)).
- **The history** is read a page at a time, by `Git.Status` for the first and `Git.Log` for the
  next ones, with `git log -z` and fields that NUL ends, which no message holds: of each commit
  its sha, its tags, its summary, its author's name and email, the time with the author's time
  zone, and its description, the message after the summary without the line ends after it
  ([ADR 0097](adr/0097-a-commit-of-the-history-says-whether-it-is-selected-and-who-wrote-it.md)).
  Which commits of the page are pushed `git name-rev` says: those a branch of a remote holds,
  none without a remote. The history marks a commit as not pushed only while the repository has
  a remote (`CommitInfo.unpushed`, which the app core sets,
  [ADR 0147](adr/0147-a-commit-is-marked-as-not-pushed-only-where-there-is-a-remote.md)).
- **A diff** is of a file of the working tree, of the stash or of the selected commits, and
  holds its hunks. The diff of the selected commits without a file holds no hunks but the files
  they change, in git's order, a renamed file as a deleted and a new one: one commit against its
  first parent, the first commit of a repository against nothing, and several from before the
  oldest to the newest. The diff of a file of one commit is against its first parent too, a
  merge commit's as well, so a file a merge brought has the lines it brought
  ([ADR 0146](adr/0146-the-diff-of-a-file-of-a-merge-commit-is-against-its-first-parent.md)).
  A line that is not UTF-8 has U+FFFD for the bytes that are not, and the diff says so
  (`LoadedDiff.notUtf8`): no line of it can be picked
  ([ADR 0150](adr/0150-no-line-is-picked-in-a-file-whose-lines-are-not-utf-8.md)).
- **A failure of git** is the error `Git.Failed` with what git printed as its cause. A push or a
  publish the remote refuses is `Git.PushRejected`, which opens `PushRejectedDialog`
  ([ADR 0109](adr/0109-a-rejected-publish-asks-to-fetch-as-a-rejected-push-does.md)).
- **A failure whose cause lasts** is an error of its own, which an executor finds by what is there
  after the command failed, never by git's words, where the failure becomes an error
  (`Work.failureOf` in `src/exec/executors.zig`,
  [ADR 0165](adr/0165-a-failure-whose-cause-lasts-is-an-error-of-its-own.md)):
  - `Git.Missing`: the program the settings name can't be started; the executor looks for it once
    a start of it failed, a file that runs.
  - `Repository.Missing`: the folder of the working tree the command ran in is not there, or holds
    no repository: no `.git`, or a `.git` file that names a git folder that is not there.
  - `Remote.Failed`: a command that talks to a remote failed, known by the command: a fetch, a
    push other than one the remote refuses (`Git.PushRejected`), a clone, a deletion of a branch
    of the remote, and the fetch of a pull, which the executor runs apart from its merge
    (`git fetch`, then `git merge FETCH_HEAD`, or a rebase where `pull.rebase` asks for one). A
    branch without a commit to push and a folder to clone into that holds something are refused
    before git is asked, with `Git.Failed`.
  - `Repository.Locked`: a command git ran failed, and the git folder of the working tree, a linked
    worktree's own, holds `index.lock`.

  `step` words each, from the error, the request of the effect and the model (`lastingFailure` in
  `src/app/texts.zig`): what is wrong, what ends it, and that the same happens until then, and what
  git said after it, as "The remote origin can't be reached, or it refuses access to you: git
  doesn't tell which. Check your connection and your access to it, then try again. Until then,
  this fails each time." `Remote.Failed` names the remote of the branch the model shows, where
  the call is of it, the URL of a clone, or else "The remote"; `Repository.Missing` and
  `Repository.Locked` name the working tree. Each is shown where `Git.Failed` is: in the error
  dialog, as a notice, on `StartErrorView` at the start. A full disk stays `Git.Failed`: nothing
  but git's words tells it from another failure. Whatever else failed is `Git.Failed`.
- **A failure of the platform** is one of three errors without data, which a shell fails an
  effect with, and its cause is what the platform said, as the platform words it, or nothing
  ([ADR 0065](adr/0065-a-shell-fails-an-effect-with-an-error-of-the-machine-and-the-core-words-it.md)).
  `step` fails the operation with the same error, and words the cause from the error, the
  effect and its request (`shellFailure` in `src/app/texts.zig`), with what the platform said
  after it:
  - `Shell.Unsupported`, the shell doesn't run the effect, one of a case it named or one that
    needs no case (§3): "Couldn't open /r/demo with another program: this version of GitDesk
    can't do it."
  - `Path.Missing`, what the effect is to open or show is not there: "Couldn't show
    /r/demo/notes.txt: it is not there any more."
  - `Shell.Refused`, the platform was asked and didn't do it: "Couldn't copy to the clipboard:
    the system didn't do it."
  - `Program.Missing`, the editor or the terminal the request names is not there, and nothing
    opens in its place: "Couldn't open /r/demo in Zed: Zed is not there any more. Choose another
    editor in the settings." The name is the one the settings keep with the program, or the
    shell listed
    ([ADR 0207](adr/0207-the-settings-name-the-editor-and-the-terminal-and-the-shell-lists-those-installed.md)).

  What couldn't be done is "open *path*", "show *path*" (in the file manager), "open *path* in an
  editor", "in a terminal", "in *program*" where the request names one the model knows, or "with
  another program", "open the help", "open git's config file" (with "in *program*" likewise),
  "copy to the clipboard", "ask to show notifications", "check for updates", "install the
  command-line tool", and "do this" for a command of git the shell is handed. The error goes its
  route like any other: to the error dialog, or for a concurrent call to a notice. The app
  core keeps which call failed, its task and its error (`App.Failure`); the view model's
  notice carries the text alone. Only
  `Git.Failed` is read as more: a status read after it that has conflicts makes it
  `Git.MergeConflict`. A repository whose status fails at the start with `Git.Failed`,
  `Repository.Missing` or `Repository.Locked` is skipped, as one that is gone. A
  command that fails with one of the three is followed by the status read as after any other,
  where the operation reads one.
- **A commit** holds the files and the lines its request names and nothing else: the app core
  asks for the index to be set back to the last commit, the files included whole to be added to
  it, and the patch of the lines of those included in part to be applied to it
  ([ADR 0113](adr/0113-picked-lines-are-a-patch-the-app-core-builds-and-git-applies.md)).
  `Git.Apply` writes the patch to `GITDESK_PATCH` in the git folder, adds a file git doesn't
  track as one it is to track, runs `git apply --cached` and deletes the patch; git applies all
  of it or nothing, and refuses lines a file no longer has. A command of a commit that fails is
  followed by `Git.ResetIndex`, so GitDesk leaves nothing in the index between its calls. While
  the status names an operation, the index holds its result and is kept: the app core asks for
  no `Git.ResetIndex`, and includes files whole. No commit is offered while a file is
  conflicted, and a commit that starts, or goes on, once the model knows of one fails before
  git is asked ([ADR 0107](adr/0107-no-commit-is-offered-while-files-are-conflicted.md)).
- **Conflicts.** A revert and a stash pop that stop at a conflict fail with what git said, and
  the status after them has the conflicted files, each with what ours and theirs did to it,
  `modified`, `added` or `deleted`, by the two letters of its unmerged entry. A side that has
  no version of the file deleted it: `DU`, `UD` and `DD` name deletions, and where one side
  added the file (`AU`, `UA`), as after a rename on that side, the other has no version of it
  ([ADR 0167](adr/0167-the-status-says-what-each-side-did-to-a-conflicted-file.md)). Resolving
  a file checks out ours or theirs and adds it, or removes it with `git rm` where the side taken
  has no version of it. Undoing that puts back the stages git holds of it with
  `git update-index --unresolve`, whatever the kind of conflict, and where both sides have the
  file writes it again with its markers with `git checkout -m`; where a side deleted it, the file
  stays as the resolution left it. A git older than 2.43 can't make the conflict of a removed
  file again, and fails with its words. Of a file git holds no conflict of, git succeeds and says
  nothing: the undo reads the stages after it, and fails with words of its own
  ([ADR 0173](adr/0173-the-conflicts-dialog-lists-the-files-resolved-and-undoing-is-theirs.md)).
  `Git.Continue` and
  `Git.Abort` find the operation git keeps, as the status does, and run its command with
  `--continue` or `--abort`. A cherry-pick or a revert whose commit brings nothing once resolved
  is continued with `--skip`: that commit is left out
  ([ADR 0092](adr/0092-continuing-with-nothing-to-commit-skips-the-commit.md)). A squash merge
  is continued with `git commit --no-edit`, and given up with `git reset --merge`. Without an
  operation, `Git.Abort` gives up the conflicts a command left
  with `git reset --merge`, which keeps the changes never added to the index and loses those
  that were, and `Git.Continue` fails. A `git am` is continued and given up with `git am`. It
  and a rebase that applies patches are not skipped by continuing: where the patch they stopped
  at is not applied, `Git.Continue` fails and runs nothing. `Git.Skip` leaves that patch out
  with `git am --skip` or `git rebase --skip`, once it asked right before whether the index
  holds what HEAD has, and fails without running anything where it doesn't, since a skip sets
  the index back and would drop what was added
  ([ADR 0177](adr/0177-a-patch-that-is-not-applied-is-skipped-by-its-own-action.md),
  [ADR 0181](adr/0181-a-rebase-that-applies-patches-skips-a-patch-not-applied-by-its-own-action.md)).
  A continue or a skip that goes past its step and stops at the next one, conflicted or not
  applied, has done what it was asked, though git exits non-zero: `Git.Continue` and `Git.Skip`
  read the place of what waits before their command, and again after one that fails, and return
  where it moved on. The place is `rebase-apply/next` for a `git am` and a rebase that applies
  patches, `rebase-merge/msgnum` for a rebase by the sequencer, and the commit `CHERRY_PICK_HEAD`
  or `REVERT_HEAD` names for a cherry-pick or a revert, none while commits are left after one
  committed by hand; a merge and a squash merge have none. Where the place is the same, as at a
  hook or a lock that refuses the step itself, the command fails with git's words. After either,
  the route `Stopped.Route` keeps the conflicts dialog with the next stop where a file is
  conflicted or a patch is not applied (`stoppedAtConflict`), and goes home otherwise
  ([ADR 0187](adr/0187-a-skip-or-a-continue-that-stops-at-the-next-step-has-succeeded.md)).
  The conflicts dialog offers to continue only while an operation other than `conflictsLeft`
  waits with no conflicted file, at an `edit` step of a rebase once no file git tracks is
  changed (`repo.hasTrackedChanges`, set while the status has a change whose kind is not
  `untracked`: git goes on over an untracked file and keeps it untracked,
  [ADR 0185](adr/0185-continuing-at-an-edit-stop-goes-on-over-an-untracked-file.md)), and at a
  `git am` or a rebase that applies patches once its patch is applied. While
  it doesn't, the condition `canContinue`
  says why by a reason, `ContinueWithheld`: nothing waits, the conflicts a command left, files
  still conflicted, changes at an `edit` stop, or a patch not applied; the event lists
  continuing as withheld for it, and the app core's `whyNot` words it
  ([ADR 0178](adr/0178-an-action-that-is-not-offered-says-why-by-a-reason-of-its-condition.md)).
  While the patch is not applied, the dialog is titled "Patch not applied", has no rows, and
  offers `operation.skip`, `Op.SkipPatch`, by its button "Skip Patch"; for a rebase, whose patch
  is a commit of the branch, "Commit not applied" and "Skip Commit". It offers to abort while
  the status names an operation.
- **Branches.** A branch is made with `git branch` and not checked out; the app core asks for
  the switch after it. A switch, to a branch or to a commit without one, brings the changes of
  the working tree along, and git refuses one it would overwrite. A renamed branch leaves its
  upstream: under its new name it is unpublished, and the remote keeps the old one. Deleting a
  branch deletes it merged or not; the current branch is left for the default branch first, and
  the default branch is not deleted. Asked to, it deletes the branch of the remote its upstream
  names first, if the last fetch saw it there, so a remote that refuses leaves the local branch
  as it was.
- **Merging, rebasing and cherry-picking.** A merge fast-forwards when it can and else makes a
  merge commit with git's message. Squashing commits the changes of the branch as one commit
  with git's message, and commits nothing if they are in already; one that stops at a conflict
  waits as a merge until it is committed
  ([ADR 0100](adr/0100-a-squash-merge-waits-as-a-merge-until-it-is-committed.md)). A rebase is
  refused while the working tree has changes. A cherry-pick switches to its branch first and
  picks the commits oldest first, in the order of the history, whatever order the request
  names them in; once the commit that stopped is committed by hand, the commits left wait to be
  continued, and giving up keeps the commits made
  ([ADR 0091](adr/0091-commits-are-picked-in-the-order-of-the-history-and-wait-while-some-are-left.md)).
  Each stops at a conflict as a revert does, and the status names it.
  Resetting to a commit keeps the changes in the working tree.
- **Comparing** lists, newest first, the commits the current branch has that the other hasn't,
  and those the other has that it hasn't, each read as the history reads a commit
  (`git log --left-right` in the history's format, and `git name-rev` for those a remote has);
  a branch without a commit has none of its own
  ([ADR 0116](adr/0116-a-comparison-lists-its-commits-as-the-history-does.md)). The app core
  asks for the comparison again after the status of every call that can change the commits of a
  branch, a commit, a pull, a reset or a refresh among them, while one is asked for
  ([ADR 0149](adr/0149-a-comparison-is-read-again-whenever-a-call-can-have-changed-its-commits.md)).
- **Reordering and squashing** are an interactive rebase whose steps GitDesk writes and hands to
  git through its sequence editor
  ([ADR 0090](adr/0090-reordering-and-squashing-is-a-rebase-whose-steps-gitdesk-writes.md)).
  Commits move to just after another, which is then their parent, or to the newest end, and
  keep their order in the history. A squash keeps the commit squashed into in its place, with
  the messages of all of them. Either is refused over changes of the working tree and across a
  merge, and a conflict waits as a rebase. The history says which commit is a merge, and the
  app core sends neither across a merge it has loaded, nor with commits dropped next to or onto
  themselves, which is no action
  ([ADR 0108](adr/0108-the-core-sends-no-reorder-or-squash-git-refuses.md)).
- **Moving commits by the keyboard.** "Reorder Commit" of a commit's menu, `commit.reorder`,
  starts a move in the history (`Op.BeginReorder`), and opens no view: of the commit of the menu,
  or of the commits selected where it is one of them and each can be written again, as a drag
  takes them; the item counts them ("Reorder 3 Commits…"). The app core holds which commits are
  moved and the place they would go, the row of the loaded commits it is just over, and the
  history's model says both, `HistoryModel.moving`, with the place as a drop into the list has it
  and the hint's words ("Moving: Fix it"), which name no key. The place starts just over the
  newest commit moved, and `reorder.up` and `reorder.down` (`Op.MoveReorderPlace`) take it one
  row towards the newest commit or the oldest, among the loaded commits that can be written
  again: at an end, the state's `history.placeUp` or `history.placeDown` is false and the action
  is not offered. `reorder.drop` leads where a drag's drop into the list leads (`Drop.Route`):
  where the place is next to a commit moved (`history.placeByMoved`), nothing moves
  (`Op.StopReorder`), else `Reorder.Route`, as a drag's: `Op.ReorderCommits`, whose request the
  app core makes from the move, or over changes the question below; `reorder.cancel` ends it. A move ends with what would make it stale: commits loaded that are
  not those it started with or more after them, another branch or working tree open, a
  comparison shown, or a reorder that starts. While one goes on (`history.moving`), the history
  offers neither `commit.drag` nor a commit's menu, and `commit.reorder` is not offered in a
  comparison, whose list is not the history the place moves in
  ([ADR 0184](adr/0184-commits-are-moved-by-the-keyboard-in-the-history-and-the-place-is-the-cores.md)).
- **A rewrite over changes stashes them first.** Where the working tree has a change
  (`hasChanges`), a rebase, a reorder and a squash ask before they run, in
  `StashBeforeRebaseDialog`, a `ConfirmModel` worded by what was asked ("Stash Changes and
  Rebase", "… and Reorder", "… and Squash"). `Rebase.Route` leads to it, after the warning of a
  force push where the branch is published, whose submit (`RebaseConfirmed.Route`) puts it in
  the warning's place; so does the comparison's button where its strategy is `rebase`
  (`CompareMerge.Route`, reading `history.mergeStrategy`), and a drop into the list or onto a
  commit, by a drag or by the keyboard (`Reorder.Route`, `Squash.Route`). The dialog's params
  hold what it was opened for, `StashFor`, and the drag's commits and drop; its submit leads by
  them (`StashBeforeRebase.Route`) to `Op.StashAndRebase`, `Op.StashAndReorder` or
  `Op.StashAndSquash`, which stash as a switch does (`Git.StashPush`), run the command of the
  operation they stand for with its request and its errors, and restore the changes
  (`Git.StashPop`). A rebase's base is the one of the rebase dialog under the question, or the
  compared branch; a reorder's commits are the drag's, or those moved by the keyboard. The pop
  runs only after a push that stashed (`Kept.stashed`). A command that stops at a conflict ends
  the commands: the stash stays on git's stack, and the user restores it from the stash view
  once the rebase is done; GitDesk restores no stash by itself later. One that fails without
  stopping, or a refusal between the push and it, leaves nothing waiting: the status is read,
  the stash is restored, and the status is read again, and the call fails with the command's
  error, whose cause has the pop's words too where the pop fails as well
  ([ADR 0218](adr/0218-a-stash-push-says-whether-it-stashed-and-a-stash-is-restored-where-nothing-was-rewritten.md)).
  A restore that conflicts ends the call with `Git.MergeConflict`, the conflicts left and the
  stash kept. Cancelling goes back to what asked, and ends a move by the
  keyboard. Neither a cherry-pick nor a pull that rebases asks; the setting of a switch of
  branches is not read
  ([ADR 0210](adr/0210-a-rebase-over-changes-offers-to-stash-them-first.md)).
- **Worktrees.** A worktree is added with a branch checked out, which git makes from a remote's
  branch of that name if only a remote has it, and refuses one another worktree has checked out.
  Removing one deletes its folder with any changes in it; the main worktree and the one that is
  open are not removed. A worktree opens in place of the repository's folder: the app core makes
  it the working tree the calls act on, as a switch of repositories does, and saves it with the
  repository ([ADR 0115](adr/0115-a-worktree-is-the-working-tree-a-repository-has-open.md)).
- **The stash and tags.** Stashing takes every change, untracked files too, and leaves ignored
  ones; git stacks stashes, and dropping or restoring takes the newest. `Git.StashPush` says
  whether it made a stash (`Stashed`): `refs/stash`, read with `git rev-parse --verify --quiet`
  before and after the push, is there after and not before, or names another commit; a stash
  another git pushes between the two reads is taken for its own. A switch that stashed the
  changes and then fails restores them (`Op.StashAndCheckout`), as a rewrite does
  ([ADR 0218](adr/0218-a-stash-push-says-whether-it-stashed-and-a-stash-is-restored-where-nothing-was-rewritten.md)). A tag is annotated,
  with an empty message, so a push takes it along; deleting a tag deletes it here, not on the
  remote.
- **Discarding** throws the changes away for good; nothing is moved to the trash. A file the
  last commit has is restored from it, and a new one deleted, as the status the model holds
  says. Lines and a hunk are a patch of the diff shown that `Git.Apply` takes back out of the
  working tree with `git apply --reverse`, leaving the index; rows that hold every changed line
  of a file discard the file (ADR 0113).
- **Told to stop**, by a cancel or a quit, an executor kills the git of an effect that only reads
  or talks to a remote, and runs one that writes the repository, the saved state or a file to
  its end, shielded from the cancel of its task (`Io.swapCancelProtection`), so that a merge, a
  rebase, a cherry-pick, a revert, a reset, a commit, a stash, a checkout or a rewrite of the
  history never stops halfway (`executors.stoppingOf`,
  [ADR 0200](adr/0200-a-quit-waits-for-the-calls-that-run-and-says-what-it-waits-for.md)). A pull
  kills its fetch, stops between the fetch and the merge, leaving what a fetch leaves, and runs
  its merge or rebase to its end once git begins it.
- **The remote effects** run git with `--progress`, report the phase and the percentage it
  prints, and kill git when their call is cancelled. Fetching, pulling and pushing use the remote
  the branch's config names, else `origin`, else the first there is (ADR 0148). A clone makes its folder and the folders on the way
  to it; one that fails or is cancelled leaves the folder as it was: missing, or empty. Setting
  the remote's URL sets that of `origin`, and adds `origin` where there is none; removing it
  removes `origin`, with the branches git keeps of it.
- **The repository settings** read the URL of `origin` (`git config remote.origin.url`), the
  `.gitignore` at the top of the working tree, and the name and email of the repository's own
  config, which `Git.SetLocalConfig` sets, or unsets both so that git's global config names the
  author ([ADR 0121](adr/0121-the-repository-settings-start-with-what-the-repository-has.md)).

## 4. Where state lives

Why: [ADR 0004](adr/0004-logic-state-in-the-core.md); for forms,
[ADR 0005](adr/0005-form-rules-in-core-view-models.md) and
[ADR 0046](adr/0046-a-shell-owns-its-events-and-reads-them-through-typed-functions.md).

The library's rule, applied to GitDesk:

- Repository facts (status, branches, commits, stash, operation in progress)
  - Owner: core
  - Why: Conditions and operations read them
- Selection: the file, commits, compare branch
  - Owner: core
  - Why: Operations act on it. A file is selected when the call that loads its diff starts, not
    when the diff arrives, so its row is highlighted before the diff is read, and the diff area
    says the changes load: the view model finds the call in `running` whose request is the
    diff of the selection (`Running.call`,
    [ADR 0131](adr/0131-a-reading-hook-reads-what-a-call-in-flight-was-made-with.md),
    [ADR 0133](adr/0133-the-diff-area-says-the-changes-load-while-a-call-reads-them.md)). A
    call that waits for another of its repository, such as a push, starts once that one ends.
    The history shows the details, the files and the diff of the commits selected while its list
    shows every one of them: a commit of the comparison's other tab, or one a merge took out of
    the tab, stays selected and shows nothing
    ([ADR 0144](adr/0144-the-history-shows-the-selection-of-the-commits-it-lists.md))
- What a menu was opened on: a commit, a worktree
  - Owner: the machine, in the params of the menu and of what it opens
  - Why: The model holds no commit and no worktree of a menu. The menu of a commit holds its
    `sha`, the menu of a worktree its `worktree`, and the dialogs and operations reached from
    them declare the same param, so each acts on the commit or the worktree of its own menu,
    whichever menu opened before and however the list changed since. The model of a menu reads
    the param, and the conditions of its actions read the projections of it, which the app core
    answers from the index of each list of commits and from the worktrees of the status:
    `commitPushed`, `commitTagged`, `commitIsHead` and `commitRewritable` of `sha`, and
    `worktreeRemovable` and `worktreeIsOpen` of `worktree`, the latter also of the worktree a
    route's context names
    ([ADR 0196](adr/0196-a-condition-reads-a-projection-of-the-model-that-takes-a-param.md))
    ([ADR 0166](adr/0166-what-a-menu-was-opened-on-is-in-its-params-and-nowhere-else.md))
- Settings, last repository, the worktree each repository has open, recent branches
  - Owner: core, in its saved state. A shell holds no setting and sends none: the settings come
    with `State.Read`, the settings dialog changes them as a form, and a confirmation's box "Do
    not show this message again" turns its prompt off
    ([ADR 0119](adr/0119-the-settings-are-the-cores-and-a-confirmation-turns-its-prompt-off.md)).
    The editor and the terminal are among them, each a program by the shell's id and its name, or
    none for the default; which programs are installed is the shell's, which lists them each time
    the settings open
    ([ADR 0207](adr/0207-the-settings-name-the-editor-and-the-terminal-and-the-shell-lists-those-installed.md))
  - Why: They survive restarts, and conditions read them
- The values of a form
  - Owner: core (the app core), in a `uim.FormStore`. A form opens with the `initial` of its
    fields type (`src/types.zig`) and the params of its view, each filling the field of its
    name (`openFor`,
    [ADR 0066](adr/0066-a-form-opens-with-the-params-of-its-view.md)); the app core presets it
    from the model after, and sets it when a call is done: the summary after an undone commit or when amending starts.
    The commit message outlives `ChangesView`; another form is forgotten when its view closes
  - Why: Request builders and steps read them. Whether the form is valid, its errors, hints
    and edits are the library's: `validate` (`src/app/forms.zig`) is asked for them. The app
    core keeps which fields the user edited since the form opened or the core set it
    (`App.touched`); a field that is empty and untouched is quiet, so the form is not valid and
    a shell shows nothing under it
    ([ADR 0101](adr/0101-a-field-shows-its-error-once-it-is-touched-or-holds-something.md)). A
    submit the form refused, by the runtime or as `prepare` checked it again, touches every
    field, so every error shows
    ([ADR 0126](adr/0126-every-error-of-a-form-shows-after-a-submit-it-refused.md))
- The filter of the changed files: a text and five options, `included`, `excluded`, `new`,
  `modified` and `deleted`, of the working tree open
  - Owner: core (`App.filter`), not saved, and empty again when another working tree opens
  - Why: What it hides decides what "include all" acts on and whether a commit asks first
    ([ADR 0153](adr/0153-the-app-core-filters-the-changed-files.md)). A file shows when its path
    holds the text, whatever the case of its letters, and it passes both kinds of options,
    `included` and `excluded` one, `new`, `modified` and `deleted` the other: a kind none of whose
    options is on, or one of whose options that are on holds for it. A file included in part is
    included; a conflicted file always shows. `ChangesModel.files` are the files that show, and
    `filesLabel` counts them against all; `includeAll` says how those are included, and
    `changes.includeAll.toggle` includes or leaves out those. A commit takes every file included,
    hidden or not, and asks first in `ConfirmCommitFilteredChangesDialog` while one is hidden
    (`filter.hidesIncluded` of the state). A file selected that the filter hides is selected no
    more. The text is the payload of `changes.filter`, which a shell sends with each keystroke and
    which is refused as stale for a view stack that is gone, as an edit is; `changesFilter.toggle`
    turns an option on or off and leaves `ChangesFilterPopover` open, whose model counts the files
    each option holds for without the filter; `changes.filter.clear` empties both, offered while
    the filter hides every file and, in the popover, while an option is on
- The options of the next commit: bypassing the hooks, a `Signed-off-by` trailer and an empty
  commit
  - Owner: core (`App.commit_options`), not saved
  - Why: A commit's request reads them
    ([ADR 0171](adr/0171-the-commit-options-are-a-menu-whose-model-says-what-is-on.md)), and
    `canCommit` reads whether an empty commit is allowed. `commitOptions.toggle` turns one on or
    off and closes `CommitOptionsMenu`, whose model has an item for each, in the order of
    `CommitOption`, with its words and whether it is on; `ChangesModel.commitOptions` names those
    on in that order, and counts them while one is: "1 option"
- The area of the repository shown: the changes, the history or the stash
  - Owner: core, as the main view at the bottom of the stack: `ChangesView`, `HistoryView` or
    `StashView`
  - Why: The sidebar lists the areas, and the model of each of the three main views carries its
    rows as it carries the toolbar
    ([ADR 0213](adr/0213-the-main-window-has-a-sidebar-that-navigates-and-three-panes.md)):
    `sidebar.areas`, Changes and History while a repository is open and Stashed Changes while
    the current branch has a stash (`repo.hasStash`), none while no repository is open, each an
    `Area` worded by `Area.text`, the one shown `selected`, and Changes with the count of the
    changed files as its `badge`. `area.select` goes to the area its payload `AreaChoice` names,
    global and offered while a repository is open, whichever area it names: `Area.Route` stays
    on the area shown, and shows another, and `StashView` requires a stash, so the stash's area
    without one shows the changes. Under the branches, `sidebar.worktrees` lists the worktrees of
    the repository open, as `WorktreeItem`s in the status's order, while it has more than the one
    it was opened in; `worktree.select`, a double click, switches to one through
    `Worktree.Route`, which stays on the one open, and `worktree.contextMenu` opens
    `WorktreeContextMenu`, whose first item, `worktree.switch`, does too, withheld on the
    worktree open (`worktreeNotOpen`, of the projection `worktreeIsOpen`); both are global and
    offered while a repository is open
    ([ADR 0225](adr/0225-the-sidebar-lists-the-worktrees.md))
- Expanded or collapsed sections
  - Owner: shell
  - Why: Nothing reads them; they move to the core as soon as a rule does

## 5. Testing

The levels are the library's. GitDesk's tests at each level:

- Layers
  - What: The machine and the app core do no IO and use no host, C ABI or simulator; the
    executors know no app core and no runtime; only `src/core.zig` puts them together; no file
    reads the process ([ADR 0059](adr/0059-a-test-checks-the-layers-from-the-source.md))
  - Uses: the rules of each layer, in the module `gitdesk_layers` (`test/layers.zig`), which
    `test/layers_test.zig` and the app core's test read. `test/layers_test.zig` lists the files
    at the top of `src/` with their layer, reads the folders `src/app/` (the app core),
    `src/exec/` (the executors) and the library's `src/` (so that a path through `uim` is
    followed into it) from a copy of their `.zig` files when it runs, fails on a file of `src/`
    with no layer, follows a path through `uim`, `gitdesk_machine` or `gitdesk_app` into their
    root files, and checks by type what the public declarations of the machine hold, take and
    return, knowing the library's types by path. The app core checks its own files by type from
    its test: `src/app.zig` imports `src/app_types_test.zig`, of the layer `checks`, from its
    `test` declaration, and it walks `app.zig` and each file of `src/app/`, the private ones
    among them. Only a test of the layer `app` may import a file of `checks`
    ([ADR 0073](adr/0073-the-layers-check-follows-names-across-files-and-checks-types.md),
    [ADR 0128](adr/0128-a-folder-of-one-layer-is-read-when-the-check-runs.md),
    [ADR 0129](adr/0129-the-check-by-type-knows-the-modules-a-project-names.md),
    [ADR 0197](adr/0197-a-module-checks-its-private-files-by-type-from-a-test-inside-it.md))
- App core
  - What: Journeys through GitDesk's machine, with the steps of each call: "committing asks for
    `Git.ResetIndex`, then `Git.Add {paths}`, then `Git.Commit {message}`, then `Git.Status`"
  - Uses: `test/journey.zig`, which drives `uim.Runtime(M)` with no host and answers each effect
    under the step it was handed; the journeys are in `test/journey_*.zig`, one file per part of
    the app
- Executors
  - What: The executor of each effect against real git in temporary repositories: what it
    reads, what it leaves in the repository and in the app's state, and how it fails. The reads
    (the status, the diff of a file, a page of the history) run while a command holds the lock
    of the index, and leave the index and the lock as they are
  - Uses: `test/exec_test.zig`, which calls an executor the way a host does, without one, and
    the effects of a commit one after the other as the app core asks for them
    (`test/sandbox.zig`). The parsers of git's output have unit tests beside them in `src/exec/`
- Integration
  - What: From the first start to a commit, failures, and fetch, pull and push against a bare
    repository as the remote
  - Uses: `test/host_git_test.zig`: `Host` with the real executors and the test as the shell
- C ABI
  - What: A shell reaches the changes of a real repository through the `gd_` functions
  - Uses: `test/abi_test.zig`, which calls them through the header as a C compiler reads it.
    Its shell, and that of `test/replay_test.zig`, reads on from the view shown with nothing in
    flight that answers the number its message was returned, or a later one, and passes over an
    event that answers a runner's message, such as the time `Clock.Minute` posts, whenever it
    comes ([ADR 0199](adr/0199-an-event-names-the-message-it-answers.md))
- Shell
  - What: The macOS app through a first session, the onboarding, a repository, a diff, a commit,
    and through the sessions after it: the views, menus and dialogs, shortcuts as keys the UI
    script posts, the help of controls, a cancelled clone, and the shell's effects that open
    nothing outside the app: copying onto the clipboard, and a move to the Trash, which
    succeeds once and is refused once
  - Uses: `shells/macos/smoke.sh`, which drives the built app with its UI script and records
    its first session, run by `zig build smoke`. It is not part of `zig build test`: it needs an
    awake display, and leaves a folder in the user's Trash
    ([ADR 0140](adr/0140-the-smoke-test-is-a-build-step-apart-from-the-tests.md))
- Watcher
  - What: A run of `Folder.Watch` on real working trees: a change from outside starts
    `ReadChanges` once it settled, a status read that began after it covers it, a change starts
    it once and the next change again, a file written while a read runs is read by the call that
    runs once more, git's noise starts nothing, a fetch with nothing new
    starts it in its own working tree and nothing in another, a run turned off for another
    working tree starts nothing more, the branches a linked worktree shares, and a folder that is
    no working tree ends the run
  - Uses: `test/watch_test.zig`
- Replay
  - What: A session recorded through the `gd_` functions against a real repository replays on
    the app core alone to the view it ended on, at the same revision, its refused message
    refused again and every check of its log holding, with the settings it was recorded with
    read back; one with a change from outside replays the `ReadChanges` its watcher started,
    with no watcher; a log cut off in a line replays up to it, one of another machine is
    refused with both digests, and one whose check differs stops at that message
  - Uses: `test/replay_test.zig`, through `tools/replay.zig`, the tool
    `zig build replay -- <log file>` runs on the log of a report. The log holds the outcome of
    every effect, so the replay runs none and needs no git and no state; it makes the app
    core from the log's settings as the core does, so it can do what the recording shell could
    ([ADR 0080](adr/0080-the-macos-shell-records-to-a-file-and-a-tool-replays-a-log-on-the-app-core.md),
    [ADR 0160](adr/0160-a-log-is-handed-out-line-by-line-and-says-what-it-was-recorded-on.md)).
    It replays the log once through, and hears from the library how each message ended
    ([ADR 0135](adr/0135-a-replay-says-how-each-message-ended.md))
- The order of calls
  - What: A call that changes a repository waits for the one before it, and a read starts
    beside it: a diff asked for while a push or a refresh runs, the newer diff beside the one it
    replaced, a page of the history during a push
  - Uses: The journeys; the runtime's order is the library's and tested there

A test with git runs in a temporary folder outside every repository, with the app's state in a
folder of its own. Its settings give git a home and a config home in the folder, so git reads
and writes a global config of the test's and never the user's; it still reads the system
config. The commands the harness runs itself have `GIT_CEILING_DIRECTORIES`, which keeps git
inside the folder. The harness finds git on the `PATH` of the test process, as a shell would,
and a test is skipped if there is none. A test of one executor runs it on the library's
`TestJob(effect)`, which records the progress it reports; the tests of fetch, pull and push read
it. The tests through the C functions fill `gd_settings`, and set nothing in the environment
of the process.

`zig build test -Dsanitize-thread` builds the library, the machine, the app core, the core with
its executors and the copy of nightwatch they import, and the journeys and the tests of the
core, under the thread sanitizer, which fails a test on a data race it sees: among the seeds of
the exploration, each on a thread of its own, in the random sessions through a host with the
fake git on its threads, and in a host with the real executors and the
runs of its sources on their threads, in the integration, C ABI, watcher and replay tests. It
doesn't see into git, a process of its own, into the system's FSEvents beyond what it
intercepts of its dispatch queues, or into a shell.

### 5.1 Simulation testing

Why: [ADR 0012](adr/0012-invariants-checked-by-simulation.md),
[ADR 0069](adr/0069-the-simulator-explores-from-the-prefixes-that-reached-something-new.md),
[ADR 0070](adr/0070-the-start-of-a-session-carries-the-seed-of-its-world.md),
[ADR 0071](adr/0071-the-status-names-why-files-are-conflicted.md),
[ADR 0078](adr/0078-the-simulator-keeps-the-prefixes-that-ended-with-new-values.md) and
[ADR 0180](adr/0180-an-exploration-runs-several-seeds-at-once-and-a-point-any-of-them-reaches-is-reached.md).

The simulator is the library's (`uim/src/sim.zig`). What it needs to know about GitDesk comes
from GitDesk's `World` (`test/gitdesk_world.zig`), the fake git of the folder `test/fake_git/`:
its repositories (`repository.zig`), its commands (`commands.zig`), what changes outside
(`outside.zig`), the causes that last (`causes.zig`) and the world that holds them
(`world.zig`). Its app core is that of a shell that can do every case of `ShellCan`
(`App.Given.every`), so every action is explored
([ADR 0175](adr/0175-a-shell-says-what-it-can-do-and-the-core-offers-nothing-it-cant.md)).
`zig build test` explores GitDesk with the seeds 2, 3, 4 and 5, each on a thread of its own
and each in 4000 rounds of 80 messages (`test/simulation_test.zig`), and takes the time of the
slowest; a point is reached where a seed reached it, and a violation of any seed fails the
test, named by its seed. In each exploration, each round replays a prefix,
the steps that first reached a point, first made an action available that was never sent
there, or first ended with values of what a condition reads that no message ended with, such
as the remote's status or a prompt turned off
([ADR 0078](adr/0078-the-simulator-keeps-the-prefixes-that-ended-with-new-values.md)), and
goes on with random messages from there; one round in sixteen starts from nothing,
with a new seed for the fake git. An action whose route has a way no round took, of those it
takes from its view, counts as never sent: `worktree.remove` is sent again until it has both
asked and removed at once
([ADR 0095](adr/0095-an-action-counts-as-never-sent-while-its-route-has-a-way-not-taken.md)).
The library tries the ways of each route from each place it is reached from, and a way no place
takes has no point; each way of GitDesk's routes is taken from some place
([ADR 0205](adr/0205-the-ways-of-a-route-are-tried-and-a-project-names-the-points-no-round-can-reach.md)).
The machine has no point for an action whose condition can't hold in a view: one on a file or
a commit, whose condition reads a `path` or a `sha` the view doesn't hold, and one whose
condition reads the view and a flag of the state, and holds there for no value of the flag, as
`diffSelectable` would in a view but the changes view
([ADR 0077](adr/0077-a-condition-names-the-variables-it-reads.md)); nor a source on twice,
as each of GitDesk's three sources has one run, for which the app core answers one request or
none; nor a report late for a step of an effect that ends every call that asks for it
(`ends_call`): the saved state a call writes, the request to notify, the check for updates,
the install of the command line tool, a page opened, the clipboard and the read of a
repository's settings, each the last step of its calls
([ADR 0204](adr/0204-a-source-says-how-many-runs-it-has-and-an-effect-whether-it-ends-its-call.md)).
The world's maker names the points no round can reach, by what the app core does: `Form.Invalid`
of a merge and of a cherry-pick, whose forms are checked in the message that submits them. Each
exploration takes them as settled and ends once it reached every other point, and a round that
reaches one is a violation. The test lists the points no round of this budget reached, as values
of `Point`, each with why. The simulator sends a
result, a failure or progress of a step a call has left now and then, which must be refused as
stale and change nothing. It fails on a violation, with the shortest steps that still violate,
and on any other point no seed reached; one that only the budget leaves out may be reached. `zig build test -Dthin=N` prints the points
fewer than N seeds reached, and `-Dsanitize-thread` runs the seeds under the thread
sanitizer. It runs the exploration on an allocator that checks for leaks
without recording a stack trace with every allocation, which would cost more than the
messages.

Beside it, `test/hosted_simulation_test.zig` runs random sessions through `uim.Host`, with the
fake git as the executor of every effect on the host's threads
([ADR 0201](adr/0201-a-random-session-runs-through-the-host-with-the-world-on-its-threads.md)):
the seeds 1 to 128, each with a budget of 400 messages, on the same allocator. A session chooses
on the core thread as the exploration does, and `app.quit` once in `quit_weight` sends of an
action ([ADR 0202](adr/0202-a-session-through-the-host-quits-now-and-then.md)): it runs a few
hundred messages, and ends at a quit of its choosing, with calls in flight or none, or at its own
once its budget is sent; it checks the simulator's invariants and GitDesk's
after every event, in the order the threads hand in the executors' outcomes. A violation prints
the session's history, which replays to it on one thread. The fake reads neither the runtime nor
the app core as it executes: what a switch opens, which a change from outside spares, it reads
from the calls the simulator hands it. GitDesk's part of it:

- **A fake git** that answers each effect from repositories in memory, each about one command,
  one read or one change of the saved state, on the repository of the call's subject or the one
  the effect names. Like an executor, it reads what to do from the effect's request alone, and
  fails an effect with `Git.Failed`, `Git.PushRejected`, or the error of a cause that lasts. The
  simulator fails any step with
  any error an effect can end with, those of a shell's platform among them, holds any in
  flight and changes the world between two. The fake never reports an error only the app core
  raises: `Form.Invalid`, `Input.Invalid`, `Result.Invalid` and `Git.MergeConflict` are the
  machine's `core_errors`. It behaves as git does where a session can tell: a stack of stashes,
  refusals over tracked changes, a commit or a reset that ends what waits, a continue that
  skips a commit that brings nothing. It refuses what git refuses: a merge, a pull, a
  cherry-pick, a revert and a stash pop that would overwrite a change of the working tree, a
  commit with nothing added that is not allowed to be empty, does not amend and ends no merge,
  and a commit, a tag or a command that writes commits while neither the repository's config
  nor git's global one names someone (one session in six starts without an identity). Giving
  up what waits keeps the changes that were never added and have nothing to do with it. It
  keeps git's graph: a commit names its parents and holds its files, each with a number for its
  content; a branch, a tag and a branch of a remote as the last fetch saw it name a commit; a
  remote is a repository elsewhere, at its URL, with branches and tags of its own. The history,
  ahead and behind, and which commits are pushed are read from the graph, the log newest first
  and of one time in the order it reached them. A merge fast-forwards or makes a commit of two
  parents, a pull merges what it fetched, a rebase writes the branch's commits again on the
  other branch, a pick or a revert is empty where the branch has its changes, a comparison
  lists the commits each branch has that the other hasn't, and a switch or a checkout carries
  the changes of files the two commits hold alike and refuses one of a file they differ in. A
  push the remote's branch has commits for is refused, by force where the last fetch saw
  another commit there, and takes the tags of its commits along; a fetch brings the remote's
  branches, tags and HEAD
  ([ADR 0159](adr/0159-the-fake-git-is-held-against-git-and-fails-as-git-does.md)).
  `git init` makes a repository on a branch without a commit. Its status says a new file is
  added where its index holds it, whole or some of its lines, and untracked where not
  ([ADR 0186](adr/0186-the-status-says-of-a-new-file-whether-git-tracks-it.md)). A conflicted file holds what each
  side did to it, as git names the conflict: modified by both, added by both, deleted by one
  side, or by both, as after a rename on each; a stash pop's is what the index or the commits
  since and the stash did, a change or a deletion. A side that deleted the file, taken, removes
  it. A file resolved keeps its conflict, which undoing makes again whatever its kind, past a
  commit, until the index is set back or a command stops at a conflict again; the status names
  it while something waits
  ([ADR 0173](adr/0173-the-conflicts-dialog-lists-the-files-resolved-and-undoing-is-theirs.md)).
  A change from outside now and then edits
  a file of a name with a space, quotes or a line end, not in UTF-8, long, or differing from
  another by case, or a binary, an empty file, one whose mode changed, a link or a submodule,
  whose diffs have no lines, one or two.
  A change holds which of its lines changed, by number, which its diff shows in one hunk, each
  saying its number, and a patch names its lines: added to the index, committed, or discarded,
  and refused where the file lacks one or the index already holds it
  ([ADR 0114](adr/0114-the-fake-git-counts-the-changed-lines-of-a-file.md)).
  A linked worktree is a repository of the fake that its main one lists, with a working tree,
  an index, a HEAD and what waits of its own, and the main one's commits, branches, tags,
  stashes and remotes, which they share: a branch another worktree has checked out is not
  switched to and not deleted
  ([ADR 0118](adr/0118-the-fake-gits-linked-worktree-is-a-repository-its-main-one-lists.md)).
  `test/fake_git_test.zig` runs the same effects on the fake and on real git and expects the
  same outcome, each test for a difference someone thought of. `test/fake_git_random_test.zig`
  draws sequences of effects from a fixed seed, three hundred effects in all, as a session asks
  for them, from what the repository holds and now and then from what it doesn't, and takes a
  repository of the fake and one of git through each: after every effect both must end alike,
  with a result or an error of the same name, and have the same status but for the shas and
  the times, or fail to read it with the same error. One step in twelve begins or ends a cause
  that lasts on both sides, of those the sandbox makes: an empty `index.lock` in git's folder, the
  repository's folder moved away, the remote's folder moved away, so the error an executor
  finds by looking is held against the fake's
  ([ADR 0165](adr/0165-a-failure-whose-cause-lasts-is-an-error-of-its-own.md)). One step in
  sixteen of the others runs a `git am` on both sides where both are at rest, of a mailbox whose
  first patch doesn't apply and whose second, if it has one, is applied or doesn't apply either
  ([ADR 0177](adr/0177-a-patch-that-is-not-applied-is-skipped-by-its-own-action.md)). A difference the
  fake keeps is named in the test, with why, and ends its
  sequence; one that is not fails the test, which prints the sequence shortened to the steps
  that still part them
  ([ADR 0159](adr/0159-the-fake-git-is-held-against-git-and-fails-as-git-does.md)).
  The fake knows which files the last commit has from its files, so a
  write is a change of a file it has or a new file, and `.gitignore` leaves out only the files
  git doesn't track; what `.gitignore` holds follows the file, and one written as the last
  commit has it is no change.
- **A state to start in, by the seed.** The simulator hands the fake a seed when a session
  starts. One session in three starts in the ordinary state: two repositories, both known, each
  with a remote of its own, the first on `main` with `feature-x` a commit ahead of it, both
  published, two changed files, two linked worktrees without a branch and a history of two
  pages with a tag `v1.0`, the welcome finished, an identity in git's config, and git 2.54.0 at
  `/usr/bin/git`. The others change
  it by the seed: the welcome is pending, git knows no identity, GitDesk knows no repository or
  has none current, or knows one whose folder is gone, which may be the current one,
  the repository has no remote, one not called `origin`, or a second, `upstream`, that it was
  forked from and `main` may track, is on a published or an unpublished branch or on a detached
  HEAD, has commits the remote lacks or lacks some of the remote's, tags on its newest commits,
  a stash, no worktrees, a clean tree, a merge, rebase, cherry-pick, revert or `git am` that
  waits with a conflicted file, a rebase stopped at an `edit` step, a `git am` or a rebase that
  applies patches stopped at a patch that doesn't apply, before one that is applied, one that
  doesn't apply either, or none, or a
  conflicted file a stash pop left, with the stash kept; the repository
  has a name and email of its own config, or a `.gitignore`, a tag `feature-x` beside the
  branch, or a branch `Feature-X` beside `feature-x`, a history of thousands of commits,
  hundreds of branches or of changed files, or GitDesk's current repository has no commit; and
  the saved state names a
  linked worktree open in it, or one whose folder is gone, and holds settings that turned one
  prompt off, or each of them, with the way a branch switch treats changes. Apart from those
  draws, the seed also picks the editors and the terminals installed, or none, and settings that
  name an editor installed or one that is gone, and a terminal: an open with a program that is
  not installed fails with `Program.Missing`, and the settings' form picks among the programs
  installed and the one gone
  ([ADR 0207](adr/0207-the-settings-name-the-editor-and-the-terminal-and-the-shell-lists-those-installed.md)).
- **Conflicts.** A pull that has something to merge, a merge, a rebase, a cherry-pick, a
  revert, a reorder and a squash stop at a conflict one time in three, by the
  seed, what the command names and the commit HEAD names, so the same command
  stops again until the history changes. The repository is then in the middle of a merge,
  rebase, cherry-pick or revert with a conflicted file, and a rebase or a cherry-pick may stop
  once more when it is continued: the continue is done, as a skip or a continue that stops at the
  next patch of a series is
  ([ADR 0187](adr/0187-a-skip-or-a-continue-that-stops-at-the-next-step-has-succeeded.md)).
  A rebase stopped at an `edit` step, which only a session's
  start and a change from outside make, refuses to go on while a change git tracks is not
  added. A stash pop is refused, and keeps the stash, when it would
  overwrite a change of the working tree to a file the stash holds, or an untracked file in
  the way. It stops at a conflict one time in three in a file of the stash that the index or
  a commit since the stash changed too: it brings the rest of the stash back, leaves the
  conflicted file with no operation and keeps the stash. The fake's status names the operation
  as the executor does, `conflictsLeft` for the conflicts of the pop. Resolving a file,
  continuing, aborting and giving up go as in git, and a command that needs a repository at
  rest, or an index without conflicted files, fails while one waits or a file is conflicted.
- **The branches of the remote.** The remote has branches of its own, which a fetch sees.
  Deleting a branch leaves the remote's unless the request asks for it; asked, a remote with a
  hook that declines, as the ordinary state's has, refuses one time in three, which keeps the
  local branch. The status lists each remote's branches as the last fetch saw them, with the
  one its HEAD names and the local branch that tracks each; a switch with `track` makes the
  branch from the remote's with it as its upstream, and refuses, making nothing, where the name
  is taken, the remote's branch is not there, or the checkout would overwrite a change.
- **Commands that change the history and the working trees.** Amending, resetting to a commit,
  reordering and squashing write commits again, which then differ from the remote's; a commit
  is checked out detached; tags are made and deleted; worktrees are added, opened and removed,
  and fail for one that is not there; an alias, the way diffs are shown and the settings are
  saved and read back with the app's state, an alias also removed, after which the toolbar names
  the repository open by the last part of its path, as the saved state holds no alias of it, and
  a prompt turned off by a confirmation's box;
  the remote is removed, and the repository settings read back the URL, the `.gitignore` and
  the name and email of the repository's own config, which its commits then have. A folder
  moved to the trash is the platform's: nothing the fake holds changes.
- **What a failure left.** An effect the simulator fails, or whose call it cancels, leaves what
  the world's `left` draws among its stages
  ([ADR 0159](adr/0159-the-fake-git-is-held-against-git-and-fails-as-git-does.md)): nothing,
  all of it, or what a command that stops halfway leaves. A pull fetched and merged nothing; a
  push sent the tags and not the branch; a clone or a new repository left its folder, empty or,
  for a clone, half filled, which a later clone into it refuses and the top of a working tree
  doesn't find; a worktree left a folder git doesn't list; a commit a hook refused keeps its
  index; a rebase, a reorder or a squash applied its commits and waits, and a cherry-pick of
  several picked the first and waits; a stash pop brought back some files and kept the stash, a
  stash push made the stash and left the changes; a hard reset or a clean reached some of its
  files; the repository's own config got its name and not its email; a branch deletion deleted
  the remote's branch and kept the local one. The saved state is written whole or not at all,
  as the store renames it into place, and a read leaves nothing.
- **Causes that last.** The world has states in which the effects they touch fail, each time,
  with git's words and the error an executor finds by looking, until `disturb` ends them
  (ADR 0159, [ADR 0165](adr/0165-a-failure-whose-cause-lasts-is-an-error-of-its-own.md)): the
  remote's host is not found, or the remote refuses who asks, and the command that talks to it
  fails with `Remote.Failed`, in a fetch, a pull's fetch, a push, a clone and a deletion of a
  branch of the remote; another git holds the index of the repository shown, and what writes the
  index fails with `Repository.Locked` while a status reads on, a pull once it fetched and a
  branch deletion where it leaves the branch for the default one; the repository's folder is
  gone, or is no repository, and every command in it fails with `Repository.Missing`; the disk
  is full, and what writes fails with `Git.Failed` and leaves what it did, as a failure the
  simulator draws does, by the seed; git is not there, and every git effect fails with
  `Git.Missing`; git is too old, and `Git.Version` answers 2.34.1, which ends the start on
  `StartErrorView`, while every other git effect fails (ADR 0162). One varied session in eight
  starts in one, and a change from outside begins one where none is on and ends the one that is.
  With no working tree shown, as after a start that failed, a change from outside installs or
  updates git, and a start tried again opens: no watcher runs, so the change notifies the core of
  nothing (ADR 0170). A status read that fails for one counts as one the core couldn't make.
- **Changes from outside**, by the seed of their step, the way a terminal `git` would make
  them: a file is edited or an edit taken back, someone
  pushes a commit to the remote's branch, the last commit is written again, a branch is made or
  checked out as `git switch` would, the
  changes are stashed or the stash dropped, a commit is made, the newest commits get tags, a
  merge, rebase, cherry-pick, revert or `git am` stops at a conflict, a stash pop leaves one,
  a rebase stops at an `edit` step, a `git am` or a rebase that applies patches at a patch that
  doesn't apply, or what waits is
  given up, a worktree is added or one removed that the app doesn't have open or a switch in
  flight open, the remote is set or the branch published. The remote changes by itself: a
  branch of it is pushed
  by force, deleted or made, which a fetch sees, and a push by force refuses until one did.
  Seldom, a branch is deleted or renamed, the one checked out too, HEAD is set to no branch, a
  remote is removed, renamed or set to another URL, `.gitignore`, git's identity or the
  repository's changes, a tag is deleted, or a stash below the newest dropped. Any of them also
  happens now and then while an effect is in flight: once its command started, between the
  fetch and the merge of a pull, and between two picks, which the file watcher then reports.
- **Payloads.** For names such as `path` or `sha`, it says what a user could pick right now in
  the working tree the app shows, by where the value goes: the `path` of a form is a folder, that
  of a payload a changed file, a `worktree` one of the repository's, the main one first. The
  text of the filter of the changed files is none, one no path holds, or the start of the name
  of a change, as it is and in capitals, and an option of it any of the five (ADR 0153).
- **Invariants about the live state**, in `test/gitdesk_invariants.zig`, which the `check` hook
  of the `World` calls: conflicted files exist only while the status names an operation, lines
  are picked only in the diff of a change while none does, and commits are moved by the keyboard
  only while no comparison is shown, with a place only while they are.
- **Invariants needing the world**, in the `check` hook itself: the status shown belongs
  to the working tree open in the current repository, which is one on disk. A file included in part is a change whose
  lines can be picked, not left out, with some lines picked and some not. A changed file shows
  as the filter says, which the check works out on its own, and a file of the working tree that
  is selected shows (ADR 0153). The menu of the commit options has an item for each option, in
  their order, marked while the core holds it on, the commit form names and counts those on, and
  the request of a commit the runtime holds asks for an empty commit and for git's flags as they
  are on (ADR 0171).
  With nothing in flight, the core keeps
  nothing of a call, and its status equals the repository's unless it is older than the first
  read since an effect last changed what a status holds, and then the core says its status is
  unread (ADR 0137); the conflicts dialog then has a row for each conflicted file and one for
  each file resolved that the repository holds, in its order, none of them both (ADR 0173), and
  continuing is withheld for the changes at an `edit` stop, in the app core's words, exactly
  while the repository is a rebase stopped at an `edit` step with a change of a tracked file
  and no conflicted file (ADR 0178, ADR 0185), beside the simulator's own check of `withheld`;
  the saved state names the current repository and the worktree open in it,
  or, while the core shows none, none, one that is gone, or one whose last status read failed,
  which the core can't tell from one that is gone (ADR 0138). No notice and no error view reports `Internal` or a result that was
  refused. Once the core got every message the simulator sent (`settled`), the model's time is
  the one the world gave last, and none before it gave one. Through a host it may also be the one
  the check last saw or any the world gave since, and those given before it are let go of: there
  the time a run of `Clock.Minute` posts reaches the core after the world gave it, or never, where
  a message queued before the post turned the run off and the runtime refuses the post. So in a
  session through a host only, the check does not catch a core that ignores a minute it got.
  A row
  of the history shown says how long before the model's time its commit was written, and the
  remote's button when the repository was last fetched, as its status says: "just now" under a
  minute and for a time after it, the whole minutes, hours or days below seven days, a date from
  then on and while the model has no time, and "Never fetched" without `FETCH_HEAD`
  (ADR 0152, ADR 0158). These, the repository the toolbar names and whether the commit form
  says it amends hold for the main view under a dialog, a menu or a popover as for one on top:
  the check reads every entry of the event (ADR 0169). GitDesk's machine names no windows, so
  the check reads its one window, once it shows a view: before, while the start runs, it holds
  nothing.
- **The time.** The world has the time, and gives it when asked what a run of `Clock.Minute`
  posts: it starts at the time the newest commits of the ordinary state's first author were
  written, and each time it is asked moves by a drawn amount, of up to a second, a minute, an
  hour, a day, 30 days or a year, and back in one move of twelve, as a wall clock that is set
  jumps (ADR 0158). The fake stamps with it: a commit made in the app, or by `disturb`, has the
  world's time, and a fetch or a pull, in the app or by `disturb`, writes `FETCH_HEAD` at it; a
  push and a clone write none. The commits of the state a session starts in have times of their
  own, and the first repository of the ordinary state was fetched as the newest commits of its
  second author were written.
- **Sources.** A run of `Folder.Watch` starts `ReadChanges` once `disturb` changed its working
  tree since a run on it last started it, and else posts nothing; `disturb` reports the status
  it left with `notify` as well. A run of `Clock.Minute` posts the world's time. `Fetch.Due`
  starts `AutoFetch` when the exploration says it is due (ADR 0157).

## 6. Threads, the core actor and the C ABI

Why: [ADR 0006](adr/0006-one-core-thread-events-by-callback.md).

The core thread, the mailbox, the host and the C ABI are the library's. What GitDesk adds:

- **The project** (`src/core.zig`) is what `uim.abi` builds a core from: the machine, the app
  core, the executors as the host's routes, and the runners of its three sources: the
  executors' watcher for `Folder.Watch`, and `uim.host.every` for the two intervals, which
  posts `minute` with the time it reads from the clock of the host's `Io`
  ([ADR 0152](adr/0152-a-time-is-worded-by-how-long-ago-it-was.md),
  [ADR 0158](adr/0158-a-source-posts-the-time-and-a-message-carries-none.md)).
- **Intervals.** The source `Fetch.Due` starts `AutoFetch` every five minutes while a remote is
  idle: it has the condition of its task, so it is off while its task has no use, and its
  interval starts again when it is on again; it does not start the task as it is turned on.
  `Clock.Minute` posts `minute` with the time while a working tree is open: at once as its run
  is turned on, and every minute after. The app core gives the intervals (`auto_fetch_every` and `minute` of
  `src/app.zig`), and the machine names no source of the shell's
  ([ADR 0156](adr/0156-the-machine-names-its-sources-and-the-host-runs-them.md),
  [ADR 0157](adr/0157-the-watcher-and-the-tick-are-sources.md)).
- **Changes from outside.** The source `Folder.Watch` is on while a working tree is open, and
  its request is the folder of that working tree, which the app core's `sources` gives: another
  working tree opened turns the run of the one left off, and what it posts late is refused. Its
  runner is the executors' (`src/exec/watcher.zig`, with nightwatch, on macOS with FSEvents): a
  run watches the working tree and the git folders of it outside it, from on to off, and leaves
  out what git writes beside a change: objects, logs but the stash's, lock files, `GITDESK_PATCH`,
  and the `FETCH_HEAD` of another working tree. A write of the working tree's own `FETCH_HEAD`
  is a change: a fetch from outside that brings nothing new starts a read of the status, and
  with it of the time of the last fetch ([ADR 0182](adr/0182-a-write-of-fetch-head-is-a-change-of-the-working-tree-open.md)). Once a
  change settled, unless a status read began after
  it, which GitDesk's own calls do after their commands, the run starts `ReadChanges`, once: not
  again until an event comes after that start. A start while a read runs, which may have begun
  before the change, makes the task run once more after it, and that read begins after the
  change ([ADR 0198](adr/0198-a-task-asked-for-while-it-runs-runs-once-more-where-it-says-so.md)).
  It looks every 50 ms. Between changes no
  call runs ([ADR 0157](adr/0157-the-watcher-and-the-tick-are-sources.md)). A run turned off
  frees its watch once the backend's callbacks returned
  ([ADR 0155](adr/0155-nightwatch-is-a-copy-in-the-repository-with-a-patch.md)); a run on a
  folder that can't be watched ends with the error. The status is fresh after each operation,
  and after `Op.RefreshStatus`, which `ReadChanges` runs and a shell starts with the action
  `app.activated` when the app becomes active again. It only reads the repository, and starts
  beside a call of it that runs. A call without words runs unseen
  ([ADR 0139](adr/0139-a-call-the-core-has-no-words-for-runs-unseen.md)); every call of
  GitDesk's has words.
- **The calls that change one subject run one at a time**, in the runtime's order, so a fetch
  started by a task never comes between the add and the commit of another call. A call acts on
  the working tree that was open when it was made, the current repository's or a worktree open
  in it; one that opens, makes or forgets a repository acts on that one, one that opens a
  worktree on that worktree, and the calls that read or write git's global config have the
  subject `{globalConfig: true}`. The calls of different subjects run at the same time. The
  executors hold no lock for it.
- **The calls that only read their subject run beside them**
  ([ADR 0081](adr/0081-a-call-that-only-reads-its-subject-takes-no-turn.md)). Their operations
  say `reads`: loading a diff, a page of the history, a comparison or the status
  (`Op.LoadDiff`, `Op.LoadHistory`, `Op.LoadCompare`, `Op.RefreshStatus`), loading the app's
  state, and the shell's effects that touch no repository (opening something, copying,
  notifications, updates, the command-line helper). A call of one starts when it is made, and
  no call waits for it. git runs with `GIT_OPTIONAL_LOCKS=0`, and the diff of a file of the
  working tree is read with `git diff-index`, which leaves the index alone: a read takes no lock
  a command beside it needs. What a read brings may be a state between two commands of a call
  that changes the repository; that call ends with a status of its own, newer than any read
  beside it, which replaces what the read showed. A call that can change the diff that is shown
  then reads that diff again, and it replaces the one a read beside it brought
  ([ADR 0082](adr/0082-a-call-that-changes-the-repository-reads-the-diff-shown-again.md)).
- **`AutoFetch` is skipped, not queued**, while another remote operation runs: its `when`, and
  that of its source, read `remoteStatus`, so `Fetch.Due` is off meanwhile. A fetch that starts
  waits for the call of its repository before it like any other call.
- **The app's state** is the file `state.json` (`src/exec/store.zig`): whether the onboarding
  is done, the repositories, the current one, their aliases, the worktree each has open in
  place of its own folder, how a diff is shown, and the app's settings: which confirmations
  are shown, what a branch switch does with the changes, and the editor and the terminal. A file
  without the settings, or without one of them, has the defaults: every confirmation shown, a
  switch that asks, and the system's editor and terminal
  ([ADR 0119](adr/0119-the-settings-are-the-cores-and-a-confirmation-turns-its-prompt-off.md),
  [ADR 0207](adr/0207-the-settings-name-the-editor-and-the-terminal-and-the-shell-lists-those-installed.md)). The
  executors read it once and write it whole after each change (`State.Open`, `State.Forget`,
  …), to a temporary file that is synced to the disk and then takes its place. It lives in the
  folder the shell names in
  `gd_settings`, which must be absolute. At the start the app core asks for git's version, and
  ends the start on a git older than 2.36 (§2), then reads it, then the identity,
  then the status of the repository that was current, then of each other one until one opens: a
  repository whose folder is gone stays in the list. A repository with a worktree open is read
  in that worktree first, and in its own folder if the worktree's is gone
  ([ADR 0115](adr/0115-a-worktree-is-the-working-tree-a-repository-has-open.md)); so is a
  repository switched to. Removing the current repository goes the
  same way: none is current until the status of one of the others is read, the first of them
  first.
  The identity is `user.name` and `user.email` of git's global config.
- **What git runs with** is named in `gd_settings`
  ([ADR 0056](adr/0056-a-core-has-no-environment-and-its-settings-name-what-it-uses.md)): the
  core reads nothing of the process, links no libc for it, and its `Io` holds no environment.
  git is the file `git` names, started by that path with no search (`src/exec/git.zig`); one
  that can't be started, not there or no file that runs, fails the operation as `Git.Missing`,
  with a cause that names the path (ADR 0165). A
  child gets the variables of the fields of `gitEnvironment` that are set, and those GitDesk
  sets on purpose (`GIT_TERMINAL_PROMPT=0`, `LC_ALL=C`, `LANGUAGE=C`, `GIT_PAGER=cat`,
  `GIT_EDITOR=true`, `GIT_MERGE_AUTOEDIT=no`, `GIT_OPTIONAL_LOCKS=0`), and nothing else. A shell fills each field from a
  variable of its own environment, the same one the core sets for git:

  | Field            | macOS and Linux   | Windows              |
  | ---------------- | ----------------- | -------------------- |
  | `searchPath`     | `PATH`            | `PATH`               |
  | `home`           | `HOME`            | `HOME`               |
  | `user`           | `USER`            | `USERNAME`           |
  | `tempDir`        | `TMPDIR`          | `TEMP` (set as `TEMP` and `TMP`) |
  | `sshAgentSocket` | `SSH_AUTH_SOCK`   | `SSH_AUTH_SOCK`      |
  | `xdgConfigHome`  | `XDG_CONFIG_HOME` | `XDG_CONFIG_HOME`    |
  | `userProfile`    | ignored           | `USERPROFILE`        |
  | `appData`        | ignored           | `APPDATA`            |
  | `localAppData`   | ignored           | `LOCALAPPDATA`       |
  | `systemRoot`     | ignored           | `SYSTEMROOT`         |
  | `programData`    | ignored           | `PROGRAMDATA`        |

  A field that is unset leaves its variable out. The
  map for the commands in a repository, with `GIT_CEILING_DIRECTORIES` beside those, is built
  once, when a command first runs there (`Environments` in `src/exec/git.zig`); it never
  changes after, so concurrent effects read it without a lock and it lives as long as the
  executors.
- **C ABI.** GitDesk exports the library's functions under the prefix `gd`: `gd_create`,
  which takes a `gd_settings` (the machine's `CoreSettings`) and nothing else, `gd_start`,
  which takes the callbacks and before which every message is dropped, `gd_send`,
  `gd_slice`, `gd_release_event` and so on, a message naming its window by its id. The
  project's `create` (`src/core.zig`) creates the
  executors with the paths and what git runs with, and the app core with `App.Given.of`, what it
  uses of the settings: `can`, the set of `ShellCan`, which crosses as `const gd_ShellCan *can`
  and `can_len`, as a list of an enum does, and which the app core keeps as an enum set. A
  replay makes its app core from the settings of the log's first line the same way, and a test
  with `App.Given` as it needs it. `zig build` writes the core as
  `zig-out/lib/libgitdesk.a` and as a dynamic library, and their C header, with the event
  structs, an id type per kind (`gd_view_id` with the `GD_VIEW_*` constants, `gd_effect_id`, …), a
  struct for each type a value of the ABI has and the typed inline functions for GitDesk's
  machine (`gd_send_commit_submit`, `gd_edit_CommitMessageForm_summary`, `gd_shown_ChangesView`,
  `gd_shown_as_ConfirmModel`, …), as `zig-out/include/gitdesk.h`. None of them is checked in.
  Every value of GitDesk's
  machine that crosses is a struct; `zig build test` compares the header's structs and constants
  with the Zig side ([ADR 0017](adr/0017-how-a-value-crosses-the-c-abi.md),
  [ADR 0046](adr/0046-a-shell-owns-its-events-and-reads-them-through-typed-functions.md)).
- **Typed executors.** The machine names the Zig types of each effect's request, result and
  progress. GitDesk's executors are written on them, so one that returns the wrong shape doesn't
  compile
  ([ADR 0036](adr/0036-the-machine-is-written-in-zig-and-the-core-gets-simpler.md)).

### 6.6 The macOS shell

Why: [ADR 0045](adr/0045-the-macos-shell-is-a-swift-package-with-one-bridge.md).

- **Build.** `shells/macos` is a Swift package. Its target `CGitDesk` is a module map for
  `zig-out/include/gitdesk.h`, and the app links `zig-out/lib/libgitdesk.a`. `zig build shell`
  builds both and wraps the app as `shells/macos/.build/GitDesk.app`, with
  `THIRD_PARTY_NOTICES.md` among its resources, which names nightwatch with its license
  ([ADR 0155](adr/0155-nightwatch-is-a-copy-in-the-repository-with-a-patch.md)), and its
  `Info.plist`'s `CFBundleShortVersionString` written from the version `build.zig.zon` states,
  which `build.zig` passes to `shells/macos/build.sh`; `zig build run` runs it.
- **Bridge.** `Bridge.swift` owns the `gd_core`. It fills `gd_settings` from
  `ProcessInfo.processInfo.environment`: the folder `GITDESK_STATE_DIR` names, if that is set,
  else `GitDesk` in the user's Application Support folder; the first executable `git` in an
  absolute folder of its `PATH`, else `/usr/bin/git`; and `PATH`, `HOME`, `USER`, `TMPDIR`,
  `SSH_AUTH_SOCK` and `XDG_CONFIG_HOME` for git, each left out if it is not set. It names no
  case of `can`: the core offers neither checking for updates, nor installing the command-line
  tool, nor notifications, nor opening a folder with another program. It passes
  itself as the context of the callbacks with `gd_start`; the core holds it until `gd_destroy`.
  It passes no stop of an effect: none of its effects can be cancelled or replaced, and none of
  the platform's calls can be stopped, so it runs each to its end
  ([ADR 0212](adr/0212-a-shell-is-told-to-stop-an-effect-of-its-own-where-an-executor-is-told-to-stop.md)).
  Each callback puts its event or effect into an
  object of `Values.swift` that owns it and releases it in `deinit`, and queues the object for
  the main thread; of the `shown` events that wait, the newest is kept. The views read the C
  structs through the header's typed functions (`gd_shown_ChangesView`, `gd_form_…`) for as
  long as they keep the event. GitDesk's machine names no windows: its one window, of the kind
  `main`, opens at the start and never closes, and each event lists it first and alone. The
  bridge reads its id and its revision from the `shown` delivered last, and every message is a
  typed `gd_send_<action>` or `gd_edit_<Form>_<field>` to that window with that revision
  ([ADR 0216](adr/0216-a-machine-has-windows-each-with-its-own-views-and-calls.md)).
  The views read the window, `gd_shown_<View>(window)` and `gd_form_<Form>(window)`, and the
  overlay the call it waits for, `gd_blocking(event, window)`.
  `gd_slice` is called on the main thread, and a range is kept like an event.
- **Views.** `Shell.swift` shows the main view at the bottom of the last event's stack, a list
  and a detail beside the sidebar of the repository's areas, or the whole window where no
  repository is open (`Window.swift`,
  [ADR 0213](adr/0213-the-main-window-has-a-sidebar-that-navigates-and-three-panes.md)), drawn
  with the sidebar, the toolbar and the window's title from its entry in every event, under a
  dialog, a menu or a popover too
  ([ADR 0169](adr/0169-a-shown-event-carries-the-model-of-every-open-view.md)), its controls
  enabled as the last event that had it on top says while a view over it takes the input; a
  sheet for a dialog, an `NSMenu` for the menu of a changed file, each drawn from the top
  entry (`gd_top`, `gd_model_<View>`), and an overlay while a call in the event's
  `running` is blocking, which `gd_blocking` finds. The overlay says what the call is
  doing: the `doing` of that entry, the words of the app core's `doing` hook, whatever the
  view. Once the call's effect reports progress, it shows the phase and the percent of that
  entry's `progress`, which `gd_progress_as_Progress` reads for every effect that reports a
  `gd_Progress`, naming none
  ([ADR 0064](adr/0064-an-entry-of-running-carries-its-progress-and-its-words-are-built-once.md),
  [ADR 0068](adr/0068-the-header-reads-the-progress-of-a-call-by-its-type-too.md)).
  It draws every main view. A dialog, menu or popover it doesn't draw is a sheet that can only
  be closed; [TODO.md](../TODO.md) lists what it draws.
- **The changes view** lists the files the model lists with a checkbox each, under the filter's
  field and the button of its options, the diff of the selected file and the commit form. The
  field sends `changes.filter` with each keystroke and shows the text of the model while it is
  not being typed into; the button opens `ChangesFilterPopover`, a popover with a box per option
  as its model words it, and shows whether an option is on as `filterOptionOn` of the changes
  view's model says it; the list and the button under the popover follow an option toggled in it
  while it is open, drawn from the changes view's entry of each event; while the filter hides
  every file, the list says so with `filterHidesAll` and a button
  that clears the filter. The shell filters nothing (ADR 0153). By the commit button, a button
  sends `commitOptions.open`, with `GD_TEXT_commit_options_help` as its help and the `label` of
  the model's `commitOptions` beside its symbol while an option is on; `CommitOptionsMenu` is an
  `NSMenu` under it with an item per entry of its model, in the model's words and checked while
  it is on, and a pick sends `commitOptions.toggle` with the option
  ([ADR 0171](adr/0171-the-commit-options-are-a-menu-whose-model-says-what-is-on.md)). The
  diff is a table that makes views for the rows on screen: the event
  carries the first rows, and a row beyond them is read with `gd_slice`, 200 at a time. The
  header of a hunk has a button for each direction of `diff.expand`. What the diff area shows
  is the view model's `diff`, a tagged union
  ([ADR 0061](adr/0061-a-tagged-union-crosses-the-c-abi-as-a-tag-and-a-pointer-per-case.md)):
  its case `lines` points to the diff with its rows, and the other cases say why there are none
  (no changes, no file selected, a binary file, a diff too long, no lines changed, the changes
  of the selection loading). The shell
  shows the rows where `lines` is not `NULL`, and `gd_DiffArea_text` of the tag, which is empty
  for the rows; the commit button's title is the view model's `commitButton`. In amend mode the
  form shows the model's `amending` over its fields, with a button that sends `amend.stop`.
- **Words** ([ADR 0058](adr/0058-the-apps-wording-lives-in-the-core-and-the-core-formats-it.md)).
  The app's words are the core's, the same on every platform. What never changes is a text of
  the machine (`src/texts.zig`), a `GD_TEXT_<name>` of the header: the titles, explanations,
  labels, placeholders and buttons of the views but the labels of the fields of a form, the tabs, the items of the menu of a changed
  file that are the app's own, the diff settings, and the controls that open a dialog. The menus
  Repository and Branch of the menu bar are the app's, and so are their names and items
  (`GD_TEXT_repository_menu`, `GD_TEXT_branch_menu`, `GD_TEXT_merge_into_current_branch_ellipsis`,
  `GD_TEXT_copy_repository_name`, …), as are File › New Repository… and Clone Repository…, the
  button that leaves amend mode, the buttons drawn with the hint of commits moved by the keyboard
  ("Move Here", "Cancel"), and the items of a commit's menu
  ([ADR 0098](adr/0098-the-app-names-its-own-menus.md)), the help of the mark of a merge commit,
  and that of the button that ends a comparison. The marks of a branch's row of the sidebar are
  texts too, each shown where the row's bool says so: "Default" (`GD_TEXT_default_branch`) where
  `BranchRow.isDefault`, and "Not published" (`GD_TEXT_not_published`) where
  `BranchRow.published` is false; a row can have both, and a published branch has no mark
  ([ADR 0192](adr/0192-the-list-of-branches-marks-the-default-branch-and-one-not-published.md)).
  A case of an enum or a union has its text
  (`DiffArea.text`, `Layout.text`, `SettingsSection.text`, the title of a section of the
  settings), and the text of an `Inclusion` is the help of a mark of the
  diff's gutter: what it says and what a click on it does
  ([ADR 0141](adr/0141-the-gutter-words-its-menu-and-its-marks.md)). What has values in
  it is formatted by the app core (`src/app/texts.zig`): the commit button, the branch, the
  commit just made, the commit amend mode amends ("Amending: Fix it"), the banner of an operation that waits ("Resolve 2 conflicted files to
  continue the merge"), what each side did to a conflicted file and the choices of a side in its
  row of the conflicts dialog ("Modified on main, deleted on the merged branch", "Delete the
  file, as the merged branch did"; one choice, "Delete the file", where both deleted it,
  [ADR 0167](adr/0167-the-status-says-what-each-side-did-to-a-conflicted-file.md)), the item of
  a file's menu that ignores its extension ("Ignore All *.txt
  Files (Add to .gitignore)"), the remote's button with its counts ("Push origin", "2↑") and the
  items of the menu under it, which each main view's model carries
  ([ADR 0096](adr/0096-the-toolbar-is-worded-by-the-model-of-each-main-view.md)), the name of
  the repository open, its alias or the last part of its path, which those models carry as
  `repository` for the toolbar's repository button, under its caption "Current Repository", and
  which the list of repositories gives each repository beside its path, the open one marked
  `current`; the button opens and closes the list, which opens under it, and so does View › Show
  Repository List
  ([ADR 0164](adr/0164-the-toolbar-names-the-repository-and-opens-the-list-of-repositories.md));
  Repository › Edit Alias… opens the alias dialog for the repository open, its field starting
  with the alias the repository has, its `FormDialogModel` titled "Edit Alias" with the button
  "Save" for a repository that has one and "Create Alias" for one without, and Repository ›
  Remove Alias, offered while it has one,
  names it by the last part of its path again
  ([ADR 0172](adr/0172-the-repository-menu-gives-the-open-repository-its-alias.md)),
  the help of the remote's button
  ([ADR 0104](adr/0104-the-toolbar-words-its-help-and-the-remotes-menu.md)) and when the
  repository was last fetched ("Last fetched 5 minutes ago", §7.5), who wrote a commit and how
  long ago, and the initials of the author
  ([ADR 0105](adr/0105-a-commits-author-has-a-name-an-email-and-initials.md)), the count of the
  commits, of the changes and of a commit's files, the item of a commit's menu that moves commits,
  which counts them, and the hint of a move (ADR 0184), the item of a commit's menu that deletes
  its tags
  ([ADR 0097](adr/0097-a-commit-of-the-history-says-whether-it-is-selected-and-who-wrote-it.md))
  and, for a commit with several, the item that deletes each one, and *Update from {default}*
  of the Branch menu, which the main views' models carry
  ([ADR 0123](adr/0123-a-menu-item-that-names-a-value-is-worded-by-a-model.md)), the button
  under the branch list that opens the merge dialog ("Choose a branch to merge into main"), the
  item of the gutter's menu that counts the lines it discards (ADR 0141), what each strategy of
  a comparison's merge does with its branches
  ([ADR 0142](adr/0142-a-merge-strategy-says-what-it-does-with-the-branches.md)),
  and a notice, which the view model carries, the cause of a failure of the
  platform, which the error carries, and what a call in flight
  is doing, which its entry in the event's `running` carries, and why an action is withheld,
  which its entry in the event's `withheld` carries, worded by the `whyNot` hook
  ([ADR 0178](adr/0178-an-action-that-is-not-offered-says-why-by-a-reason-of-its-condition.md)). A dialog of a kind that many
  views share carries all its words in the model of that kind, so one piece of code draws them
  all ([ADR 0075](adr/0075-a-dialog-carries-its-words-in-a-model-of-its-kind.md)), and reads
  the model of its entry by its type, `gd_model_as_<Type>`, naming none of the views
  ([ADR 0130](adr/0130-the-header-reads-a-view-model-by-its-type-too.md)): a dialog that
  asks before it acts has a `ConfirmModel`, whose `confirmation` holds the title, the message
  with what it names, the text of the primary button and whether that button is `destructive`,
  and, for a confirmation a setting can turn off, `dontShowAgain`: the words of the box "Do not
  show this message again" and whether it is ticked, which `prompt.dontShowAgain.toggle`
  changes ([ADR 0119](adr/0119-the-settings-are-the-cores-and-a-confirmation-turns-its-prompt-off.md));
  `DeleteBranchModel` and `SwitchBranchModel` add the words of the choice their submit carries.
  The box of `RemoveRepositoryDialog` that moves the folder to the trash names the trash of the
  platform, a word the shell keeps
  ([ADR 0122](adr/0122-a-removed-repository-goes-to-the-trash-through-the-shell.md)).
  A dialog with a form has a `FormDialogModel` (title, primary button, explanation, and for the
  repository settings whether their name and email can be edited, which they can't while git's
  global config is picked:
  [ADR 0143](adr/0143-the-repository-settings-say-whether-their-name-and-email-apply.md)), one that
  picks a branch a `BranchPickModel` (also the branches to pick from and what a submit does with
  the one picked), and the label of each field is declared by the form's fields type
  (`src/types.zig`), which the header has as `gd_<Form>_label(field)`
  ([ADR 0076](adr/0076-a-form-labels-its-fields-as-an-enum-words-its-cases.md)). `ConflictsModel` words the title, the count of the files, the
  items that take one side and the buttons, by the operation and the branch, and says what a
  row of a file resolved is, "Resolved", whose undo is `undo`
  ([ADR 0173](adr/0173-the-conflicts-dialog-lists-the-files-resolved-and-undoing-is-theirs.md)).
  It carries the line on resolving the files elsewhere, `elsewhere`, while a file is conflicted,
  and the summary only where a file was conflicted or a patch is not applied: where a field is
  null, the shell hides what draws it
  ([ADR 0188](adr/0188-the-conflicts-dialog-speaks-of-resolving-only-where-a-file-was-conflicted.md)). The version the
  about dialog shows is the core's text `about_version`, the version `build.zig.zon` states,
  which the build hands the machine, and the header's generator, in the module of options
  `gitdesk_options`
  ([ADR 0183](adr/0183-a-machines-header-is-generated-with-the-modules-its-build-names.md)); its
  button that checks for updates is drawn where its `AboutModel` words it, which it doesn't for this shell, and the settings have
  the three sections their `FormDialogModel` lists for it, Integrations, Git and Prompts, titled by
  `gd_SettingsSection_text`
  ([ADR 0175](adr/0175-a-shell-says-what-it-can-do-and-the-core-offers-nothing-it-cant.md)).
  Integrations has a popup each for the editor and the terminal, of the choices the model lists
  (`editors`, `terminals`): their names, the mark of one not found under its name, and the one
  chosen selected
  ([ADR 0207](adr/0207-the-settings-name-the-editor-and-the-terminal-and-the-shell-lists-those-installed.md)).
  The shell keeps the words of its platform: the
  app, File, Edit, View, Window and Help menus by their names and their standard items (the
  Window menu's Minimize, Zoom and Bring All to Front; AppKit fills the Help menu with its
  search), Finder and the default program in the file menu, Finder in the Repository menu and
  "Settings…" on the blank slate, the standard buttons
  (OK, Cancel, Choose…) and its alerts when the core can't start or stops. The button that closes
  a dialog with nothing to cancel, "Close", is the core's (`GD_TEXT_close`), and so is the
  sentence it shows on a view it doesn't draw, beside the name of its id
  (`GD_TEXT_view_not_built`; [ADR 0189](adr/0189-close-is-a-text-of-the-core.md)). An effect
  that failed it reports with an error of the machine and what the platform said, and writes no
  sentence of its own.
- **Rules.** A control is enabled if the event lists its action. A field of a form sends an
  edit with every keystroke and shows the value and the error the core answers with, once the
  form's `edits` count every edit the bridge sent for the form: the core counts the ones it
  refuses too. It reads the error of a field with `gd_<Form>_error`, and shows it where there
  is one: a field that is empty and untouched is quiet, and has none (ADR 0101).
- **Effects.** The shell copies text to the clipboard (`Clipboard.Copy`) and opens a path in
  Finder, the default program, an editor or a terminal (`External.Open`), git's
  global config in that editor, from where git run with the `HOME` and `XDG_CONFIG_HOME` the
  bridge passes keeps it (`~/.gitconfig`, or `git/config` under the XDG config folder where
  only that one is there; ADR 0040 leaves the place to the shell). An editor or a terminal is
  the application of the bundle identifier the request names, and without one the program for
  plain text or Terminal. It lists the editors and the terminals it knows by their bundle
  identifiers and finds installed with `NSWorkspace.urlForApplication(withBundleIdentifier:)`
  (`External.Programs`), each named by its bundle's display name: TextEdit, Visual Studio Code,
  Xcode, Sublime Text 4, Zed, BBEdit and Nova; Terminal, iTerm2, Ghostty, kitty, WezTerm and
  Warp (ADR 0207). It
  resolves each with `gd_resolve_<Effect>`, under the id of the call and the `step` of the
  effect it was handed
  ([ADR 0161](adr/0161-an-effect-asked-for-has-its-number-in-its-call.md)). It fails one with
  `gd_fail`, under both too, and `Path.Missing` where
  the path is not there, `Program.Missing` where no application has the bundle identifier the
  request names, and `Shell.Refused` where `NSWorkspace` or the pasteboard returns
  failure, with the `localizedDescription` of the `NSError` it gave, if any, as the cause. It
  fails every other effect, and a case of `External.Open` it doesn't run (`help`, `chooser`), at
  once with
  `Shell.Unsupported` and no cause.
- **Becoming active.** The shell sends `app.activated` when the app becomes active and the
  event lists the action.
- **Quitting** ([ADR 0200](adr/0200-a-quit-waits-for-the-calls-that-run-and-says-what-it-waits-for.md)).
  The Quit item, its key, closing the window and the system asking the app to end
  (`applicationShouldTerminate`, answered later) each send `app.quit`, which every view takes;
  the shell ends nothing by itself, and only before the first view is shown does the app end at
  once. While the core waits for the calls that run, the event says `quitting`, and the shell
  draws it as the overlay of a blocking call with what each call is doing, its `doing`, and no
  Cancel. At `finished` it closes the sheet, destroys the core, outside the callback, and the
  app ends. The Quit item's word is the platform's
  ([ADR 0098](adr/0098-the-app-names-its-own-menus.md)).
- **The folder picker** fills the path field of `AddLocalRepositoryDialog` as an edit.
- **Recording** ([ADR 0080](adr/0080-the-macos-shell-records-to-a-file-and-a-tool-replays-a-log-on-the-app-core.md)).
  When `GITDESK_RECORD` names a file, the bridge makes it and calls `gd_record` before
  `gd_start`, with a function that appends each line the core hands it, and a newline, to the
  file, on the core thread; it closes the file after `gd_destroy`. A session that crashes
  leaves every line but that of the message it crashed in
  ([ADR 0160](adr/0160-a-log-is-handed-out-line-by-line-and-says-what-it-was-recorded-on.md)).
  `zig build replay -- <log file>` replays the log on the app core and says where it ended
  (section 5).

## 7. Calls beside the user, cancelling, typed steps and long lists

### 7.1 Operation modes and tasks

Why: [ADR 0010](adr/0010-operation-modes.md) and, for tasks and snapshot versions,
[ADR 0007](adr/0007-foreground-and-background-requests.md).

- `blocking`: Commit, checkout, merge, clone: work with a dialog or a view that waits for it
- `detached`: Fetch, pull, push
- `concurrent`: Loading diffs, history and comparisons; reading the status again; operations
  that need no IO

- **One slot** means two git operations that change the repository never run at once.
- **Latest wins.** Selecting three files in a row makes three diff calls, and only the last
  takes its steps. A diff only reads the repository, so the newest starts at once, beside the
  replaced call's effect in flight, whose outcome no step takes. A replaced call that changes the
  repository holds it until its effect ends. Clearing a comparison is a call of `Op.LoadCompare`
  too, so a comparison still loading is replaced, and never opens again
  ([ADR 0084](adr/0084-a-comparison-that-is-given-up-is-a-call-that-was-replaced.md)). Picking
  its tab is `Op.ShowCompareTab`, which reads nothing, since a comparison holds both tabs: a
  comparison still loading goes on
  ([ADR 0085](adr/0085-picking-a-tab-of-a-comparison-loads-nothing.md)).
- **Tasks.** `AutoFetch: {op: Op.Fetch, when: …}`, which `Fetch.Due` starts. Its errors become
  a notice such as "Couldn't fetch: offline". It says a remote that fails once: while
  `Remote.Failed` is the last result of a fetch of the remote of the working tree shown
  (`App.fetch_failed`), an `AutoFetch` that fails the same way shows nothing new; a fetch that
  succeeds or fails otherwise ends that, and one the user starts says its failure in the error
  dialog ([ADR 0165](adr/0165-a-failure-whose-cause-lasts-is-an-error-of-its-own.md)).
  `ReadChanges: {op: Op.RefreshStatus, when:
  repositoryOpen, while_running: once_more}`, which `Folder.Watch` starts, reads a change from
  outside, and its errors become "Couldn't read the changes: …", as a refresh's do. Started
  while it runs, it runs once more after the call that runs ends; `AutoFetch` is refused while
  it runs, a fetch due then being covered by the one that runs
  ([ADR 0198](adr/0198-a-task-asked-for-while-it-runs-runs-once-more-where-it-says-so.md)).
- **Repo-wide effects.** In-flight work shows in the state: while a remote operation runs,
  started by the user or by a task, `remoteStatus` is `busy`. That disables Fetch and stops
  `AutoFetch` from starting during a push.
- **Ordering.** The executor of `Git.Status` numbers the snapshots when their read begins
  (`version`). A call that changes the repository reads its status after its commands, so its
  snapshot is newer than any read beside it by a call that only reads. The app core ignores a
  snapshot older than the one it holds, such as one a read brings after the call beside it
  ended, or a `notify` that arrives late.
- **Switching repositories and worktrees.** A call belongs to the working tree that was open
  when it was made. What the model holds of a working tree (its status, the selection, the
  history) is forgotten when another repository becomes current or another worktree opens in
  it. If another working tree is open when a step of it ends, the app core takes nothing of the
  step, and nothing of its failure; the call still takes its steps. It also ignores a snapshot
  of a working tree that isn't open. Only the operations that change the current repository or
  its worktree (open, create, clone, switch, remove, switch the worktree) are exempt, and those
  of git's global config. A comparison also ends with a status of another branch
  ([ADR 0116](adr/0116-a-comparison-lists-its-commits-as-the-history-does.md)). A switch away
  and back makes the repository of a call current again:
  a comparison or the diff of a file is shown only if it is what was asked for last
  (`HistoryModel.compare_asked`, `Selection.asked`), which the switch cleared
  ([ADR 0086](adr/0086-a-comparison-or-a-diff-is-shown-if-it-is-what-was-asked-for-last.md)), a
  page of the history only if it continues the commits loaded, and a status only if it is newer
  than the one held. A read whose result would be dropped so ends quietly: its status is taken
  as any, and its failure is no notice
  ([ADR 0094](adr/0094-a-read-that-is-not-wanted-ends-quietly.md)).
- **Calls name their subject.** The `subject` of every call, a `Subject`, holds the path of the
  working tree it acts on, or says that it acts on git's global config
  ([ADR 0015](adr/0015-requests-name-their-subject-and-are-tracked-by-id.md)). `Subject` is the
  machine's one subject type; the eight operations the app core does itself have none.
- **The calls in flight are the runtime's.** The app core keeps no table of them: the live
  state reads `remoteStatus` from the list the runtime hands it, the view models list no
  calls, and the `doing` hook words each call and its step for the event's `running`. `step`
  reads the request and the subject from the call
  ([ADR 0039](adr/0039-a-hook-is-called-with-the-types-of-its-case.md),
  [ADR 0060](adr/0060-an-operation-is-steps-the-app-core-orders-and-an-executor-runs-one-effect.md)).
  It takes what the request said, such as the alias that was set, the repository that is
  current after a removal or how a diff is shown after its settings are saved, and doesn't work
  it out again from the model, which may have changed while the call ran. What a call found on
  the way, such as the top of the working tree of a folder or the error a command failed with,
  `step` keeps on the call, in `call.kept`: each operation with effects names `Kept` of
  `src/machine.zig` as what it `keeps`, and the runtime frees it when the call ends
  ([ADR 0063](adr/0063-a-call-keeps-a-value-of-the-app-cores-between-its-steps.md)). The
  `doing` hook words a call by `call.effect`, the effect of its step, and a failure of the
  platform is worded from the request of its step as one of all effects, `M.requestOf`. `step`
  hands `failed`, which `applyError` also calls, its call as the other hooks get it,
  `call.read()`
  ([ADR 0067](adr/0067-the-call-of-a-step-has-its-request-and-reads-as-the-call-of-the-other-hooks.md)).
- **The hooks that only read take `*const App`**: `state`, `prepare`, `viewModel`, `validate`,
  `doing`, `whyNot`, `slice` and `subject`, and the functions they call, down to the request builders of
  `app/requests.zig`, the view models of `app/view_models.zig` and the checks of
  `app/forms.zig`, and `App.dropped`, which the steps ask. The forms are read through
  `FormStore.get`. What is worth keeping is kept by a hook that changes the model, such as
  `step` ([ADR 0062](adr/0062-a-hook-that-only-reads-gets-a-const-app-core.md),
  [ADR 0079](adr/0079-prepare-only-reads-and-a-call-changes-the-model-in-its-first-step.md)).
- **Which action led to an operation** is `call.action`, an enum of the actions that can
  reach that operation. The request builders and the steps switch over it without an `else`,
  so an action that newly reaches an operation doesn't compile until it is handled.
- **Repository identity.** A repository is identified by the path of its working tree,
  everywhere: in the model, in snapshots, in params and requests. Its name in the UI is its
  alias, or the last part of the path, so two repositories may share a name
  ([ADR 0013](adr/0013-repositories-are-identified-by-path.md)). A worktree is named by the
  path of its folder; the snapshots and the subjects name the working tree open
  ([ADR 0115](adr/0115-a-worktree-is-the-working-tree-a-repository-has-open.md)).
- **A status from outside** is a `notify` of the kind `status`. It needs no call and no effect,
  only "something changed, here is the new status". The watcher of the working tree sends none:
  it starts `ReadChanges`, which reads
  ([ADR 0157](adr/0157-the-watcher-and-the-tick-are-sources.md)). A shell has no status to
  report: it asks for one with `app.activated`.
- **A minute passed** is the notification `minute`, which carries nothing and comes with a run
  of `Clock.Minute`. The runtime shows the view again after it, worded at the minute's time.

### 7.2 Progress and cancelling

- **Progress** is the latest progress data the runtime keeps with each call, that of its effect
  in flight, a `Progress` with the phase and the percent. It comes with the call's entry in the
  event's `running`, beside what the call is doing, the same for every view; a view model lists
  no calls
  ([ADR 0064](adr/0064-an-entry-of-running-carries-its-progress-and-its-words-are-built-once.md)).
- **Cancellable operations**: clone, fetch, pull, push, force push, publishing a branch, and
  saving the repository settings, which publishes the branch where a remote was set.
  Cancelling tells the executor of the effect in flight; the status is read after it, and the
  operation ends with `Cancelled`. A pull whose merge or rebase began runs it to its end, and
  reports what it did.
- **A quit** waits for the calls that run: each ends with the report of its effect and reads no
  status after it, and the session ends after the last (section 3, ADR 0200).
- **`Cancelled`** is routed to `stay` by a quiet route, so a cancelled clone leaves the dialog
  open with its input and no error, and a cancelled fetch is silent. The event after a cancel
  carries no error, and a dialog draws none; the app core is handed `Cancelled` as any error
  ([ADR 0208](adr/0208-an-error-route-says-that-its-error-is-not-shown-and-a-cancel-shows-none.md)).

### 7.3 Typed requests, effects and results

GitDesk shares one `Status` type, the result of `Git.Status`. In the C header it is the struct
`gd_Status`. Every value GitDesk's machine describes that crosses becomes a struct: its view
models, lists, payloads, the requests, results and progress of the effects, subjects,
notifications and form fields. An operation's request stays in the core. A test checks that
none crosses as JSON text.

- **Requests** are built in `src/app/requests.zig`. Operations of one shape share a type:
  - `Branch`: the current branch for fetch, pull, push, force push and publishing a branch; the
    base of a rebase; the branch to compare with.
  - `Commit`, `Worktree`, `Path`: the commit to reset to, check out or revert, the worktree to
    remove, the folder to add.
  - `OpenRepository`: the repository to switch to with the worktree it had open, and the current
    repository with the worktree to open in it; `State.Open` saves it.
  - `Identity`: the name and email of the onboarding. `AppSettingsRequest`: those of the app
    settings, with the settings the core keeps.
  - `RepositorySettingsRequest`: what the repository settings change of what they were read
    with, and the branch to publish once a remote is set.
  - `CommitRequest`: a commit and an amended commit, with the files included whole, the patch
    of the lines of those included in part, and whether the index is kept; each step takes what
    its effect needs of it, such as `Git.Commit {message}`.
  - `DiscardRequest`: all changes, a file, or the patch of lines of a file.
  - `OpenRequest`: everything opened outside GitDesk, a tagged union with a case per target
    that holds what the target needs: a path, a help topic, or nothing for the global git config;
    the editor's, the terminal's and the global git config's carry the id of the program the
    settings name, or none for the default, which `prepare` reads from the settings as the call
    starts
    ([ADR 0207](adr/0207-the-settings-name-the-editor-and-the-terminal-and-the-shell-lists-those-installed.md)).
  - A form with a folder and a name sends the path they make: `CreateRepositoryRequest`,
    `CloneRequest` and `AddWorktreeRequest`. `CreateRepositoryRequest` holds the texts of the
    `.gitignore` and the license picked, from templates compiled into the core, the license
    with the year of the form and the author of git's identity where its text has a line of
    copyright
    ([ADR 0120](adr/0120-a-new-repositorys-gitignore-and-license-are-templates-of-the-core.md)),
    and Apache-2.0, GPL-3.0 and MPL-2.0 as their official texts, the files of `src/app/licenses/`
    ([ADR 0163](adr/0163-apache-gpl-and-mpl-are-offered-as-their-official-texts.md)).
  - What a request can't hold makes no request: a squash without a commit to squash into, or a
    file without an extension whose extension is to be ignored, fails with `Input.Invalid`.
    What git can't do here fails before any step with `Git.Failed`: undoing the first commit. A
    discard of rows without a changed line, a toggle of lines of a file whose diff is not shown
    or of rows it hasn't, and a tag to delete that its commit doesn't have, fail with
    `Input.Invalid`.
- **Results beside the status.** `Git.TopLevel` and `Git.Init` say where the working tree is,
  and the status read last is of that one. `Op.UndoCommit` takes the message of the commit it
  undoes from the model, its summary and its description, which go into the commit form once the
  call is done.
  `Op.RemoveRepository` reads the status of the repository its request names as current
  afterwards, so that one is shown with its status at once; without one left, it reads none.
  With the box that moves the folder to the trash ticked, it asks the shell for `Folder.Trash`
  first, and a folder that stays fails the call before anything is forgotten (ADR 0122).
  `Op.LoadRepositorySettings` keeps what it read for the repository settings, whose form opens
  with it, and against which `prepare` finds what a save changes (ADR 0121). `Op.ListPrograms`
  keeps the editors and the terminals the shell found: the settings list them after "Default",
  with a program the settings name that is not among them marked "Not found", a choice is one
  of those, and a save keeps the program chosen with its name. Where the read failed, it keeps
  none, and the program the settings name is listed without the mark (ADR 0207).
- **The diff of a commit** is asked for with the commits that are selected: the request of a
  file of theirs, and of more context for a diff, carries their shas and says which diff it
  expands. Selecting commits asks for their diff without a file, whose `files` are those they
  change: the app core keeps them while a file of theirs is picked, and the history lists them
  ([ADR 0097](adr/0097-a-commit-of-the-history-says-whether-it-is-selected-and-who-wrote-it.md)).
- **An expanded diff** is asked for with the lines of the new file it shows: `shown` in the
  request. The app core works them out from the hunks it holds, the hunk the action names and
  its direction (`src/app/diffs.zig`).
- **The diff shown, read again.** A refresh, and an operation that can change the working tree,
  the index, HEAD or the stash, asks for the status, then for the diff that is shown if its file
  is still a change, or still in the stash
  ([ADR 0082](adr/0082-a-call-that-changes-the-repository-reads-the-diff-shown-again.md)). It
  asks for it as the selection asked for it last, `Selection.asked`, which is the one step that
  reads the model and not the call's request; a diff that is still loading is asked for too. The
  app core numbers each diff its steps ask for, and keeps the number of the one shown: a diff
  asked for before it is dropped, whichever call asked for it. A diff read again replaces the one
  shown if its file is still selected; the old one stays shown until it arrives. One that fails
  leaves the diff as it is, and the operation ends as its commands did; a refresh fails with it.
  The diff of commits names them by their shas, and is not read again.
- **The comparison, read again.** A merge that is done asks, after its status and the diff
  shown, for the comparison asked for, `HistoryModel.compare_asked`, as the diff is asked for
  ([ADR 0116](adr/0116-a-comparison-lists-its-commits-as-the-history-does.md)); one that
  fails leaves the comparison as it is.
- **A result that breaks a rule** of `src/app/check.zig` is refused: `step` fails the operation
  with `Result.Invalid`, and it goes the way of a failure, to its error route or, for a
  concurrent call, to a notice
  ([ADR 0038](adr/0038-the-app-core-checks-what-a-type-cant-say.md)).

### 7.4 Long lists: pages in the core, ranges for the shell

- **History.** The view model carries `commits: {total, loaded, items}`, and `HistoryView`
  declares the list `commits` of `CommitInfo` items for `slice`. An item of either says whether
  its commit is selected, by its sha, and who wrote it how long ago, in words (`byline`, §7.5)
  ([ADR 0097](adr/0097-a-commit-of-the-history-says-whether-it-is-selected-and-who-wrote-it.md)),
  whether it is a merge (`merge`), and whether a reorder or a squash can write it again
  (`rewritable`) ([ADR 0108](adr/0108-the-core-sends-no-reorder-or-squash-git-refuses.md)).
  While a comparison is shown, both hold the commits of its tab, all of them, and there is no
  page to load
  ([ADR 0116](adr/0116-a-comparison-lists-its-commits-as-the-history-does.md)).
  Near the end of what's
  loaded, the shell sends `history.loadMore`, available while `history.hasMore` of the state. That runs
  `Op.LoadHistory {from, offset, limit}`, which asks for `Git.Log {from, offset, limit}`, then
  `Git.Status`. `from` is the sha of the newest commit loaded, so the page is of that commit's
  history whatever `HEAD` is while it is read
  ([ADR 0083](adr/0083-a-page-of-the-history-names-the-commit-it-continues.md)).
- **The history of a branch.** The sidebar's model carries the local branches as a tree
  (`Sidebar.branches`): flat rows of `BranchRow`, a folder for each part of a name before a `/`,
  each row with its full ref as its `id` and the place of the row it is in as its `parent`, in
  the order of their full refs, byte by byte, and with the marks of the branch: checked out,
  default, not published, checked out in another worktree ("In wt-1"), and selected. A row's
  click sends `branch.show`, which runs `Op.ShowBranch`: concurrent, its one effect `Git.Log`
  with `from` the branch's full ref, `refs/heads/<name>`, so a tag of its name is not read. The
  app core holds the branch shown and its own commits (`HistoryModel.branch`, `branch_commits`):
  the history lists them while it is not checked out (`history.showsOther`), and HEAD's while it
  is, so the checked-out branch reads nothing; a page for a branch not asked for last is dropped,
  and the next pages are `Op.LoadHistory`'s, from the newest commit of the list shown. The
  operations that can move the branch shown or switch away from it list `Git.Log` after their
  status, and read its first page again where it is not checked out. A branch shown that is
  renamed is shown by its new name, one gone from the status leaves History selected, and a
  repository or a worktree opened shows none. `area.select` of History while a branch is shown
  (`history.showsBranch`, the one checked out included) and `branch.compare` run
  `Op.ShowHistory`, concurrent and without an effect, which shows none
  ([ADR 0222](adr/0222-an-operation-goes-back-to-the-history-of-the-branch-checked-out.md)). A commit of a branch not checked out is not amended,
  reset to, reverted, reordered or squashed, its drop into the list stays, and no comparison is
  offered; `branch.checkoutSelected` checks out the branch of a row's menu, else the one shown
  ([ADR 0215](adr/0215-the-sidebar-lists-the-branches-as-a-tree-and-selecting-one-shows-its-history.md)).
- **The branches of the remotes.** `Sidebar.remoteBranches` has a row of each remote with a
  branch known, its whole name as its title and `refs/remotes/<remote>/` as its id, then its
  branches as the local ones are a tree, marked "Default" where the remote's HEAD names them and
  "Tracked by feature" (`trackedBy`); its rows carry the remote. A click sends
  `remoteBranch.show` with a `RemoteBranch`, its remote and its name, which `Op.ShowBranch` reads
  by `refs/remotes/<remote>/<name>`; a remote's branch is never checked out, so its history is
  always its own, and one gone from the status leaves History selected. A double click sends
  `remoteBranch.checkout`, and a right click `remoteBranch.contextMenu`, which opens
  `RemoteBranchContextMenu` (`App.menu_remote_branch`), whose items are the global
  `branch.checkoutSelected` and `branch.copyName`, which copies `origin/feature`. A checkout of a
  remote's branch goes through `Checkout.Route` with `CheckoutParams` (`branch`, `remote`): the
  app core checks out the local branch the status says tracks it, else asks `Git.Switch` for a
  `SwitchRequest` with `track`, which makes a branch of the remote's name from it, tracking it,
  in one `git switch --create --track`, and git refuses a name that is taken; the dialog over
  changes names the local branch the switch goes to.
- **Keeping pages.** A page is `page_size` commits, a constant of the data beside the types
  (`src/types.zig`). Status snapshots carry only the first page, which the executor reads with
  it, and the app core asks for the next pages with `Git.Log`. Pages loaded so far are kept as
  long as that first page is unchanged. A new commit shifts every page, so loading starts over.
  A page is added when it arrives if it continues the commits loaded then: the commit it names
  is the newest loaded, and it skips as many commits as are loaded. Otherwise it is dropped: the
  history started over to another commit, or another page was added meanwhile.
- **Finding a commit by its sha.** The app core holds the commits loaded, and those of each
  side of a comparison, each as a `CommitList` (`src/app/commit_list.zig`): the list, the
  place of each commit in it by its sha, and how many of its commits come before the first
  merge, set and cleared with the list. A row of the comparison finds its place in the history,
  a view the commit it names, the selection whether the list shows it, and a row whether a
  reorder or a squash can write it again, in constant time, however many commits are loaded. The
  simulation checks after each message that every place is the commit's and the count before the
  first merge is the list's (`App.commitListsAgree`).
- **A page is followed by a status.** If that status starts the history over, the page
  continues a history that is gone, and loading starts over from the first page. A page that
  continues no history loaded when its call fails fails quietly: no notice says so
  ([ADR 0094](adr/0094-a-read-that-is-not-wanted-ends-quietly.md)).
- **Diffs.** Why: [ADR 0043](adr/0043-a-diff-is-hunks-of-lines-and-a-view-lists-rows.md). A
  diff is of one file. The diff of a change is of the file as the working tree has it, against the
  last commit, or against nothing on a branch without a commit; what the index holds of it doesn't
  matter, as a commit adds the files it names as the working tree has them. The executor reads
  its patch up to a cap of 4 MiB into hunks of lines
  (`src/exec/patch.zig`): each line with its kind and its numbers in the old and the new file.
  The app core keeps the hunks of the diff that is shown. A diff is shown in the view of the
  file's kind: that of a change in `ChangesView`, of a file of the selected commits in
  `HistoryView`, of a file of the stash in `StashView`. Its actions are offered in that view
  alone: the state's `selection.diffOf` says the kind, and the conditions `diffShown` and
  `diffCanExpand` read the view
  ([ADR 0102](adr/0102-a-diffs-actions-belong-to-the-view-that-shows-it.md)). The view model of
  each carries `diff.lines: {total, items}`, the first 200 rows, where a row is the header of a
  hunk or one of its lines, and the file's `path`, `folder` and `name`, as a file row has them
  ([ADR 0103](adr/0103-a-file-row-carries-its-folder-and-its-name.md)); each declares the list
  `diffLines` of `DiffRow` items for `slice`. A binary file and a patch beyond the cap have no
  lines, which `diff.content` says.
- **Picking lines.** Why: [ADR 0112](adr/0112-the-next-commit-includes-lines-of-a-file.md).
  The next commit includes a file whole, none of it, or some of its changed lines, which
  `FileChange.inclusion` says (`all`, `some`, `none`), and nothing else of the row
  ([ADR 0194](adr/0194-a-changed-file-says-how-much-is-included-once.md)). The app core keeps the files included in
  part with the hunks of their diff as read last and whether each line is picked
  (`App.partial`, `src/app/lines.zig`). A row of the diff of a change says how much of it is
  included (`inclusion`: of a line `all` or `none`, of a hunk's header how many of its changed
  lines) and whether its gutter toggles it (`toggles`). `diff.line.toggleInclude` names rows of
  `diffLines`, the first being 1, and toggles their changed lines as the first of them says;
  `diff.hunk.toggleInclude` includes a hunk whole unless it is. Lines are picked in the changes
  view, in the diff of a new or modified file that is not conflicted, while no operation waits
  and white space is shown: `selection.diffSelectable` and `DiffView.selectable` say so, and the
  condition `diffSelectable` offers the toggles and the gutter's menu. Over the diff of a
  commit's file the history offers the gutter's menu too, `commitDiff.gutter.contextMenu`, whose
  params name the commit: it discards nothing there, and copies the commit's sha and its tag
  ([ADR 0166](adr/0166-what-a-menu-was-opened-on-is-in-its-params-and-nowhere-else.md)). It is
  offered over the diff of a file of one commit only, as the state's `selection.diffOfOneCommit`
  says and the condition `diffOfOneCommitShown` reads; the diff's other actions are offered over
  the diff of several commits too
  ([ADR 0190](adr/0190-the-menu-of-a-commits-gutter-is-offered-over-the-diff-of-one-commit.md)). A diff read again keeps
  each changed line's pick by its kind, its text and its place among lines of the same text; a
  file that is no change, deleted or conflicted, or a status that names an operation, includes
  the file whole, and so does a commit for every file.
- **Expanding a diff.** The executor reads the patch of the whole file and cuts out the hunks
  that show its changes, three lines of context around them and the lines the request names. A
  diff can be expanded while a line of its file is not shown: not a file that is new or
  deleted, not a binary one, not a diff of the whole file, and not one beyond the cap. The diff
  of commits without a file is of several files: it has no lines and can't be expanded. The
  changes view and the history expand their diffs; the stash view expands nothing.
- A diff followed by a status in which its file is no change any more is not shown.

### 7.5 Times worded by how long ago

Why: [ADR 0152](adr/0152-a-time-is-worded-by-how-long-ago-it-was.md),
[ADR 0158](adr/0158-a-source-posts-the-time-and-a-message-carries-none.md).

- **The model keeps the time.** The app core reads no clock: `minute`, which `Clock.Minute`
  posts, carries the time, a `uim.Instant` in milliseconds since 1970 UTC, which the host's
  interval reads from the clock of its `Io` (§6), and the model keeps it as `now`, set by
  `minute` and by nothing else. The view models and `slice` word their times against it. A time
  git keeps is in seconds.
- **Before the first minute** the model has no time, and a time is worded by its date, as from
  seven days on. The run of `Clock.Minute` posts at once as a working tree opens, so the first
  views of a working tree are worded by the time.
- **A commit's time** is worded against `now` in a row of the history (`byline`, of
  `texts.byline`): under a minute, and for a time after `now`, as a clock set back has it, "just
  now"; then the whole minutes, hours and days, counted down ("1 minute ago", "3 hours ago", "6
  days ago"); from seven days on the date in the author's zone, "2026-11-17 14:03". The details
  of a commit say
  its date in the author's zone with the offset, "2026-11-17 14:03 +0100". The wording counts
  durations only: it needs no time zone of the user's.
- **The remote's button says when the repository was last fetched** (`RemoteButton.fetched`),
  from the status's `lastFetched`, worded as a commit's time is: "Last fetched 5 minutes ago",
  from seven days on the date in UTC, "Last fetched 2026-11-10 14:03 UTC", and "Never fetched"
  without `FETCH_HEAD`. Without a remote it says nothing. The macOS shell shows it beside the
  button's title.
- **The tick.** `minute` changes the model's time and nothing else; the view shown again after
  it is worded at that time. A text worded by the time is as old as the last time posted, at
  most a minute while a working tree is open.
