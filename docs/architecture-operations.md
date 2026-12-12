# 7. Calls beside the user, cancelling, typed steps and long lists

Section 7 of [GitDesk's architecture](architecture.md).

## 7.1 Operation modes and tasks

Why: [ADR 0010](adr/index.md#0010) and, for tasks and snapshot versions,
[ADR 0007](adr/index.md#0007).

- `blocking`: Commit, checkout, merge, clone: work with a dialog or a view that waits for it
- `detached`: Fetch, pull, push
- `concurrent`: Loading diffs, history and comparisons; reading the status again; operations
  that need no IO

- **One slot** means two git operations that change the repository never run at once.
- **Latest wins, of one subject.** Selecting three files in a row makes three diff calls, and
  only the last takes its steps. A call replaces only the older call of its operation and its
  subject, the working tree open when it was made: a repository is open in one window at most, so
  a refresh, a diff, a comparison or a page of the history of one window ends none of another's
  ([ADR 0287](adr/0287-latest-wins-of-one-subject.md)). A reading of a working tree the window
  has left since runs to its end, and what it brings is dropped. A diff only reads the
  repository, so the newest starts at once, beside the replaced call's effect in flight, whose
  outcome no step takes. A replaced call that changes the repository holds it until its effect
  ends. Clearing a comparison is a call of `Op.LoadCompare`
  too, so a comparison still loading is replaced, and never opens again
  ([ADR 0084](adr/index.md#0084)). Picking
  its tab is `Op.ShowCompareTab`, which reads nothing, since a comparison holds both tabs: a
  comparison still loading goes on
  ([ADR 0085](adr/index.md#0085)). The field of a comparison sends the name typed into it: one
  no branch of the comparison's list has, every branch but the current, fails before any step
  with `Input.Invalid`, whose route is quiet, so it compares nothing and says nothing.
- **Tasks.** `AutoFetch: {op: Op.Fetch, when: …}`, which `Fetch.Due` starts. Its errors become
  a notice such as "Couldn't fetch: offline". It says a remote that fails once: while
  `Remote.Failed` is the last result of a fetch of the remote of the working tree shown
  (`Window.fetch_failed`), an `AutoFetch` that fails the same way shows nothing new; a fetch that
  succeeds or fails otherwise ends that, and one the user starts says its failure in the error
  dialog ([ADR 0165](adr/index.md#0165)).
  `ReadChanges: {op: Op.RefreshStatus, when:
  repositoryOpen, while_running: once_more}`, which `Folder.Watch` starts, reads a change from
  outside, and its errors become "Couldn't read the changes: …", as a refresh's do. Started
  while it runs, it runs once more after the call that runs ends; `AutoFetch` is refused while
  it runs, a fetch due then being covered by the one that runs
  ([ADR 0198](adr/index.md#0198)).
  `ReadHeadFiles: {op: Op.ReadHeadFiles, when: headTreeWanted, while_running: once_more}`,
  which `Op.ShowIssues` names in its `starts`, reads HEAD's files beside the issues
  ([ADR 0308](adr/0308-an-operation-or-an-action-starts-and-stops-tasks-beside-its-target.md)).
- **Repo-wide effects.** In-flight work shows in the state: while a remote operation runs,
  started by the user or by a task, `remoteStatus` is `busy`. That withholds the remote's button,
  Fetch, Pull and Push with the reason `busy`, as GitHub Desktop's menu turns them off while
  `networkActionInProgress`: a call of `AutoFetch` is concurrent and keeps no action out by
  itself. It also stops `AutoFetch` from starting during a push. A save of the repository
  settings that publishes the branch is one; a deletion of a branch that deletes it on the
  remote too is none, as in GitHub Desktop ([decisions](decisions.md)). Sync Issues is one, and is
  withheld with `busy` while another runs.
- **Ordering.** The executor of `Git.Status` numbers the snapshots when their read begins
  (`version`). A call that changes the repository reads its status after its commands, so its
  snapshot is newer than any read beside it by a call that only reads. The app core ignores a
  snapshot older than the one it holds, such as one a read brings after the call beside it
  ended, or a `notify` that arrives late. A notice holds the id of the call that failed: a call
  of its operation that ends well ends the notice only where it began after that call, as a
  read of the changes that a change from outside started runs beside the one a refresh makes.
- **Switching repositories and worktrees.** A call belongs to the working tree that was open
  when it was made. What the model holds of a working tree (its status, the selection, the
  history) is forgotten when another repository becomes current or another worktree opens in
  it. If another working tree is open when a step of it ends, the app core takes nothing of the
  step, and nothing of its failure; the call still takes its steps. It also ignores a snapshot
  of a working tree that isn't open. Only the operations that change the current repository or
  its worktree (open, create, clone, switch, remove, switch the worktree) are exempt, and those
  of git's global config. A comparison also ends with a status of another branch
  ([ADR 0116](adr/index.md#0116)). A switch away
  and back makes the repository of a call current again:
  a comparison or the diff of a file is shown only if it is what was asked for last
  (`HistoryModel.compare_asked`, `Selection.asked`), which the switch cleared
  ([ADR 0086](adr/index.md#0086)), a
  page of the history only if it continues the commits loaded, and a status only if it is newer
  than the one held. A read whose result would be dropped so ends quietly: its status is taken
  as any, and its failure is no notice
  ([ADR 0094](adr/index.md#0094)).
- **Calls name their subject.** The `subject` of every call, a `Subject`, holds the path of the
  working tree it acts on, or says that it acts on git's global config
  ([ADR 0015](adr/index.md#0015)). `Subject` is the
  machine's one subject type; the 18 operations that act on no working tree and on no config
  have none: those of the app, its settings and its help, and those that change only what a
  window shows, such as the filter, the text selected of a diff and a move of commits.
- **The calls in flight are the runtime's.** The app core keeps no table of them: the live
  state reads `remoteStatus` from the list the runtime hands it, the view models list no
  calls, and the `doing` hook words each call and its step for the event's `running`. `step`
  reads the request and the subject from the call
  ([ADR 0039](adr/index.md#0039),
  [ADR 0060](adr/index.md#0060)).
  It takes what the request said, such as the alias that was set, the repository that is
  current after a removal or how a diff is shown after its settings are saved, and doesn't work
  it out again from the model, which may have changed while the call ran. What a call found on
  the way, such as the top of the working tree of a folder or the error a command failed with,
  `step` keeps on the call, in `call.kept`: each operation with effects names `Of` of
  `src/machine/kept.zig` as its `keeps_of`, which the library calls with the machine compiled,
  `machine.Kept` is that type, and the runtime frees it when the call ends
  ([ADR 0063](adr/index.md#0063)). The
  `doing` hook words a call by `call.effect`, the effect of its step, and a failure of the
  platform is worded from the request of its step as one of all effects, `M.requestOf`. `step`
  hands `failed`, which `applyError` also calls, its call as the other hooks get it,
  `call.read()`
  ([ADR 0067](adr/index.md#0067)).
- **The hooks that only read take `*const App`**: `state`, `prepare`, `viewModel`, `validate`,
  `doing`, `whyNot`, `slice` and `subject`, and the functions they call, down to the request builders of
  `app/requests.zig`, the view models of `app/view_models.zig` and the checks of
  `app/forms.zig`, and `Window.dropped`, which the steps ask. The forms are read through
  `FormStore.get`. What is worth keeping is kept by a hook that changes the model, such as
  `step` ([ADR 0062](adr/index.md#0062),
  [ADR 0079](adr/index.md#0079)).
- **Which action led to an operation** is `call.action`, an enum of the actions that can
  reach that operation. The request builders and the steps switch over it without an `else`,
  so an action that newly reaches an operation doesn't compile until it is handled.
- **Repository identity.** A repository is identified by the path of its working tree,
  everywhere: in the model, in snapshots, in params and requests. Its name in the UI is its
  alias, or the last part of the path, so two repositories may share a name
  ([ADR 0013](adr/index.md#0013)). A worktree is named by the
  path of its folder; the snapshots and the subjects name the working tree open
  ([ADR 0115](adr/index.md#0115)).
- **A status from outside** is a `notify` of the kind `status`. It needs no call and no effect,
  only "something changed, here is the new status". The watcher of the working tree sends none:
  it starts `ReadChanges`, which reads
  ([ADR 0157](adr/index.md#0157)). A shell has no status to
  report: it asks for one with `app.activated`.
- **A minute passed** is the notification `minute`, which carries nothing and comes with a run
  of `Clock.Minute`. The runtime shows the view again after it, worded at the minute's time.

## 7.2 Progress and cancelling

- **Progress** is the latest progress data the runtime keeps with each call, that of its effect
  in flight, a `Progress` with the phase and the percent. It comes with the call's entry in the
  event's `running`, beside what the call is doing, the same for every view; a view model lists
  no calls
  ([ADR 0064](adr/index.md#0064)).
- **Cancellable operations**: clone, fetch, pull, push, force push, publishing a branch,
  saving the repository settings, which publishes the branch where a remote was set, deleting a
  branch, which may delete it on its remote, and syncing the issues.
  Cancelling tells the executor of the effect in flight; the status is read after it, and the
  operation ends with `Cancelled`. A pull whose merge or rebase began runs it to its end, and
  reports what it did; so does the local deletion of a branch.
- **git's questions**
  ([ADR 0252](adr/0252-git-asks-for-credentials-in-a-dialog.md),
  [ADR 0251](adr/0251-a-call-asks-the-person-and-waits-for-the-answer.md)). The operations that
  talk to a remote, `Op.CloneRepository`, `Op.Fetch`, `Op.FetchRemote`, `Op.FetchAllRemotes`,
  `Op.Pull`, `Op.StashAndPull`, `Op.Push`, `Op.ForcePush`,
  `Op.PublishBranch`, `Op.SaveRepositorySettings`, `Op.DeleteBranch` and `Op.SyncIssues`, ask
  with four dialogs
  (`asks`), which only their calls open, over whatever their window shows:
  - `SignInDialog` (params `CredentialsPrompt`: the host, and the username git named, which fills
    its field): "Sign in to example.com", GitHub Desktop's words on a personal access token as
    its message, Username and Password, Cancel and Sign In. A username the URL names is git's
    already: the model's `asksUsername` is false, and the shell leaves the field out.
  - `PassphraseDialog` (params `PassphrasePrompt`: the key's path, as much as ssh names):
    "SSH Key Passphrase", with the message "Enter the passphrase for the key
    ~/.ssh/id_ed25519.", a path in the person's folder (`GitEnvironment.home`) named from `~`,
    and one of 100 bytes, as many as ssh names (`ssh_key_path_max`,
    `src/app/texts/questions.zig`), ended by an ellipsis; Passphrase, Cancel and Unlock.
  - `TrustHostDialog` (params `HostPrompt`), a confirmation: "Trust example.com?", ssh's words
    of the key's type and fingerprint, Cancel and Trust.
  - `GitQuestionDialog` (params `OtherPrompt`): any other question, "Git Asks", with git's text
    as its message, one field, Cancel and OK.

  What each of the three with a form says is its model's `message`, which the shell draws over
  the fields, and none has an `explanation` under them, where macOS draws its AutoFill button.

  Password, Passphrase and the answer are secret fields, `?uim.Secret`. Sign In is withheld
  while the username or the password is empty, Unlock while the passphrase is, each saying
  "Required" once typed in; an empty answer to another question is one. Where a remote effect,
  or `Git.Answer`, ends with `RemoteEnd.prompt`, `step` asks with the dialog of the question;
  Sign In, Unlock, Trust and OK (`.answer`) hand the form to `Git.Answer`, which ends as the
  command does, its next question among the ends: a wrong passphrase opens the dialog again,
  empty, as ssh asks three times. Cancel (`.cancel`), the driver's cancel, the close of the
  window and a quit hand `step` `Cancelled`: it asks for `Git.GiveUp`, then reads the status as
  after any cancel, unless the call stops, and ends with `Cancelled` by its quiet route. A
  failure of the answer is the command's, worded as it (`Remote.Failed`, "Pushing main to the
  remote origin failed. Git said: …"). While a call asks, its entry in `running` names the
  dialog (`asking`), says "Waiting for your answer…", and has no progress; the remote's button
  stays busy, and a clone blocks again once answered.
- **A call that can't ask gives git no helper.** `step` asks only for a call the person made in
  a window that showed a view, that is no task's, not concurrent and not stopping (`canAsk`),
  and the request of each remote effect says so (`mayAsk`): an `AutoFetch` and a command a close
  or a quit stops run git with no helper, and fail as git does with no terminal. A question that
  reaches such a call all the same is given up at once, and the call fails as `Remote.Failed`
  with what git asked ("…Git said: it asked for a username and a password for example.com, and
  nothing answered.").
- **A quit** saves the windows open first: `Op.SaveWindows` is the operation a quit runs first
  (`at_quit`), made whatever runs, the start among it, while every action is busy; it saves none
  while the start has not read the saved state, nor after a start that failed, and the quit goes
  on once it is done or failed, and is withdrawn where it ends `Cancelled`
  ([ADR 0265](adr/0265-a-quit-runs-the-machines-quit-operation-whatever-blocks.md)). A call
  that ends meanwhile follows no target, and its window shows its views as the quit found them:
  a removal of its repository leaves them over none, which they require, and they are left for
  the blank slate once the views move again, where a save that ends `Cancelled` withdraws the
  quit. The quit then
  waits for the calls that run, and each call stops, as the calls of a window do at
  its close. Its step hears the report of its effect, and once stopping it asks for no read,
  the status, the diff, the comparison and the history: a working tree no window shows is read
  when one shows it. In their place it asks for what records what it did, then ends: a clone
  whose git ended, a new repository and one added are named in the saved state (`State.Open`),
  and the model lists them; the current repository removed is forgotten (`State.Forget`) with
  none current. A switch to a repository runs no command, and knows what opens from its status
  alone: one whose status was read is named in the saved state as at any switch, and one stopped
  before it records nothing, since it showed nothing and wrote nothing, and the saved state
  names the repository shown before it
  ([ADR 0138](adr/index.md#0138)). A command it asks for runs, told to stop: the executor runs one that writes to
  its end, and kills one that talks to a remote. The session ends after the last
  ([section 3](architecture-executors.md), ADR 0200,
  [ADR 0237](adr/0237-a-call-of-a-window-that-closes-hears-how-its-effect-ended.md)).
- **`Cancelled`** is routed to `stay` by a quiet route, so a cancelled clone leaves the dialog
  open with its input and no error, and a cancelled fetch is silent. The event after a cancel
  carries no error, and a dialog draws none; the app core is handed `Cancelled` as any error
  ([ADR 0208](adr/index.md#0208)).
- **Where an error falls back.** An error an operation routes none of takes the routes of the
  kind of the window its call was made in: `Repository` names the quiet cancel and any other
  error to `ErrorDialog`, and `Settings`, whose operations can't be cancelled, any error to it.
  A call made in no window, a page of the help among them, falls back to the machine's own, any
  error to `stay`: the app's error, which no window shows
  ([ADR 0268](adr/0268-an-error-falls-back-to-the-routes-of-where-its-call-runs.md)).

## 7.3 Typed requests, effects and results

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
  - `Identity`: the name and email of the onboarding. `AppSettingsRequest`: what of the app
    settings waits to be saved, the name, the email and the branch a new repository starts on
    each where it waits, and the settings the core keeps with what waits over them, where any
    does; a call that replaced one in flight writes what that one would have (ADR 0260).
  - `RepositorySettingsRequest`: what the repository settings change of what they were read
    with, and the branch to publish once a remote is set.
  - `CommitRequest`: a commit and an amended commit, with the files included whole, the patch
    of the lines of those included in part, and whether the index is kept; each step takes what
    its effect needs of it, such as `Git.Commit {message}`.
  - `DiscardRequest`: all changes, a file, or the patch of lines of a file.
  - `OpenRequest`: everything opened outside GitDesk, a tagged union with a case per target
    that holds what the target needs: a path, the address of a page of the help (`Op.OpenHelp`,
    in no window, whose failure is the app's error) or of a link of a commit's message or of an
    issue's text as read (`Op.OpenLink`, which the app core finds again from the part clicked, or
    from the link's place in the document it reads from the issue's Markdown), or the files of the
    global git config;
    the editor's, the terminal's and the global git config's carry the id of the program the
    settings name, or none for the default, which `prepare` reads from the settings as the call
    starts
    ([ADR 0207](adr/index.md#0207)).
  - A form with a folder and a name sends the path they make: `CreateRepositoryRequest`,
    `CloneRequest` and `AddWorktreeRequest`. `CreateRepositoryRequest` holds the texts of the
    `.gitignore` and the license picked, from templates compiled into the core, the license
    with the year of the form, which opens with this year (§7.5), and the author of git's
    identity where its text has a line of
    copyright
    ([ADR 0120](adr/index.md#0120)),
    and Apache-2.0, GPL-3.0 and MPL-2.0 as their official texts, the files of `src/app/licenses/`
    ([ADR 0163](adr/index.md#0163)).
  - What a request can't hold makes no request: a squash without a commit to squash into or
    without the summary of its dialog, or a
    file without an extension whose extension is to be ignored, fails with `Input.Invalid`.
    An undo with no commit to undo fails before any step with `Git.Failed`. A
    discard of rows without a changed line, a toggle of lines of a file whose diff is not shown
    or of rows it hasn't, a selection or a toggle of a changed file the status doesn't hold, as
    a row a status since dropped sends, a selection of a file the stash doesn't change or of a
    file of commits the history doesn't list, a selection of commits that names one twice, and
    a tag to delete that its commit doesn't have, fail with `Input.Invalid`. So the files the
    next commit leaves out and the changed file selected are changes of the status, the file of
    the stash selected is one it changes, and the commits selected name none twice, which the
    app core asserts, as it asserts that the status, the commits loaded and the repositories of
    the list name none twice; a status that says the stash doesn't change the file selected of
    it any more drops it from the selection. The menus of a row require it, open for none that is
    gone, and close as it goes, so what they call is of a row that is there: the menu of a
    changed file a change the status holds (`changedFileListed`), that of a file of commits a
    file the history lists of those selected (`commitFileListed`), that of a commit a commit the
    history lists (`commitListed`), and that of a diff's gutter rows of the diff shown, of its
    file and its commit (`gutterRowsShown`). The executors
    read a path git names twice in a status as one change or one conflict, a sha a log names
    twice as one commit, and a repository a state file names twice once, and the pages and reads
    again joined to the commits loaded leave out those they hold.
- **Results beside the status.** `Git.TopLevel` and `Git.Init` say where the working tree is,
  and the status read last is of that one. `Op.UndoCommit` takes the message of the commit it
  undoes from the model, its summary and its description, which go into the commit form once the
  call is done, and names the commit where it is the first of its branch, which the status
  counts alone: its step is then `Git.UndoFirstCommit`, which deletes the branch's ref, and else
  `Git.ResetSoft`
  ([ADR 0271](adr/0271-the-first-commit-of-a-branch-is-undone-by-deleting-its-ref.md)). Undo
  and "Committed: …" are offered from the status alone, for HEAD where it is the most recent
  local commit, however it was made (`Window.canUndoCommit`, as GitHub Desktop offers it:
  [decisions](decisions.md)).
  `Op.RemoveRepository` reads the status of the repository its request names as current
  afterwards, so that one is shown with its status at once; without one left, it reads none.
  With the box that moves the folder to the trash ticked, it asks the shell for `Folder.Trash`
  first, and a folder that stays fails the call before anything is forgotten (ADR 0122).
  `Op.LoadRepositorySettings` keeps what it read for the repository settings, whose form opens
  with it, and against which `prepare` finds what a save changes (ADR 0121). The issues and
  milestones of the working tree open are read as the window opens it: `Op.ReadIssues`, a
  concurrent read that `Op.OpenWindow` and `Op.SwitchWorktree` reach as their `then`, and whose
  own `then` is `App.Route`, so the window shows its changes once the status is read, and the
  issues come beside them. A window that opened none reads none, and a read that fails ends
  quietly, its notice unset. `Op.RefreshStatus` reads them again, last, after its other reads
  (`issuesAgain` in `src/app/steps.zig`): a read again that fails keeps what was read, and the
  call ends as its status did. `Op.ArriveInWorktree`, which opens the worktree a request from
  outside GitDesk came from, reaches `Op.ReadArrivedIssues`, the same read, whose `then` is
  `Arrive.Route`, so the window goes on to show what the request asks for. The model keeps what
  was read for the working tree open (`Window.issues`), until another opens. `Op.ShowIssues`,
  which `area.select` of Issues and `milestone.select` start beside the window's other calls,
  shows the area Issues at once, of every milestone or of the one selected; it reads the issues
  only where none were read in the working tree open, so that a read that fails is said in the
  area's notice. Beside them it starts the task `ReadHeadFiles`, which reads HEAD's tree
  (`Git.Files` of `HEAD`, `Op.ReadHeadFiles`) where the window holds none of HEAD as it is now
  (the condition `headTreeWanted`): an issue's text completes it after `\` and refers to it as
  paths. The two reads begin in the same message and either may end first; the list is drawn
  without the files, the commits related to the issue selected follow the issues alone, and a
  read of the files that fails ends quietly. The area shown again while the files are read leaves
  that read running, which reads once more after it where HEAD moved meanwhile. On a repository
  of some 20,000 files it takes some 20 ms and keeps some 1.5 MB. A milestone the issues read
  hold none of fails `Op.ShowIssues` in `prepare` with `Input.Invalid`, whose route is quiet.
  `Op.SelectIssue` and `Op.FilterIssues` read nothing: they select an issue, or set the search,
  Open or Closed, or the label of the list (`Window.issues_area`), and refuse an issue or a label
  the issues read have none of in the same way. `Op.ShowIssues` and `Op.SelectIssue` go on to
  `Op.ReadIssueCommits`, which lists the commits of HEAD's history related to the issue selected
  (`Git.IssueCommits`), what may name it, as git finds it; the detail keeps those whose message
  names it as a link of the history does (`src/app/links.zig`), and the one its `Fixed-By` names.
  With no issue selected or no commit, `prepare` fails it with `Input.Invalid`, quiet.
  `Op.ShowCommit`, which `issue.commit.select` of a commit so listed starts, and
  `files.blame.select` of a commit the blame of the file the area Files shows names, shows the
  History with the commit selected and reads its diff, after a page of a search of the history
  by its sha (`Git.Log`) where the commits loaded don't hold it. `Op.CreateIssue`, the submit of the sheet New
  Issue, blocks the window: its request is the issue the sheet holds, its labels by their names,
  and it writes it (`Git.CreateIssue`), selects the issue made, and reads the issues again
  (`Git.Issues`), which ends it. `Op.EditIssue` writes a change of the issue selected the same
  way (`Git.EditIssue`): a title or a description the form `IssueForm` holds, which
  `Op.EditIssueText`, reading nothing, begins and ends, or a field the detail picked; `prepare`
  turns labels and blockers into what is given and taken away, and fails a title that is not
  valid with `Form.Invalid`, which its field shows, and what the issues read hold none of, or
  no change, with `Input.Invalid`, whose route is quiet; done, an edit of a text ends. A
  description is written with the count of its edits the person read as the edit began; where
  another edited it since, the write fails as `Issue.Changed`, worded for the person, and the
  read after it makes the edit expect the description as it is now, which the detail shows, the
  field keeping the text typed.
  `Op.CommentOnIssue` writes the comment the form holds, which it needs, and empties the field
  once done; `Op.CloseIssue` and `Op.ReopenIssue` write the state, each offered where the
  library would write it (`canCloseIssue`, `canReopenIssue`, reading `WindowState.issues`). A
  write that fails reads them too, as another may have changed
  them, and the call fails with the write's error; a read after a write that ended that fails ends
  the call, which keeps what was read
  ([ADR 0286](adr/0286-issues-are-an-area-of-the-window.md)). `Op.Commit` closes the open issues
  its message closes, which `prepare` finds as the links of the history's details find them
  (`CommitRequest.closes`, `links.closedIssues`): after `Git.Commit`, a `Git.EditIssue` of each,
  `closedByHead`, then its status, and the issues read again last; a close that fails leaves the
  commit done, with a notice, and the next close follows (docs/decisions.md). `Op.SyncIssues`, the toolbar's
  Sync Issues, is detached and cancellable as a fetch is, and its request is the branch a fetch's
  is, whose remote it talks to: `Git.SyncIssues` merges the remote's issues and pushes them, as
  `git issue sync` does, asking as a fetch asks, and the issues are read again after it, whether
  it failed or not, also after git was given up as it asked; the call fails with the sync's error,
  `Remote.Failed` worded as a fetch's ("Syncing the issues with the remote origin failed. Git
  said: …"). What the library can't merge by itself is counted with the issues
  (`Issues.unmerged`), and left to `git issue`. A fetch, a pull and a push of the branch,
  `Op.Fetch`, `Op.Pull`, `Op.StashAndPull`, `Op.Push`, `Op.ForcePush` and `Op.PublishBranch`,
  sync the issues too, once their command went through, with the remote it used
  (`Git.SyncIssues` of the request's branch, after the tags that wait are saved, and after the
  changes a pull stashed are back), and read them again after their status and the history. A
  fetch of a remote from its row's menu, `Op.FetchRemote`, and of every remote,
  `Op.FetchAllRemotes`, sync none: they name their remotes in `Git.Fetch`'s request
  (`FetchedRemotes`), and the issues' remote is the one of the branch.
  `AutoFetch`'s call syncs too, asking nothing, as its fetch asks nothing, and holds the turn of
  the repository and the remote's busy state until its read of the issues, as through its own
  reads; a call that stops leaves the sync out with its reads (`stopped`). A sync that fails, the
  answer to its question, or a question of one that can't ask, which is given up, leaves the
  fetch, the pull or the push done: the call goes on to its status, and the window's notice says
  "The issues were not synced: …" with the sync's error (`Failure.issues`), which the next sync
  that goes through ends, of whichever call, Sync Issues' own and the answer to a sync's question
  among them (`issuesSynced`). Behind `AutoFetch`, a sync that fails with `Remote.Failed` as the
  last one of its remote did (`Window.sync_failed`) says nothing new, as such a fetch does: the
  notice stays as it is, and one of a fetch that failed goes as the fetch ends done; a cancel ends
  the call as one does. `Op.ListPrograms`
  keeps the editors and the terminals the shell found: the settings list them after "Default",
  with a program the settings name that is not among them marked "Not found", a choice is one
  of those, and a save keeps the program chosen with its name. Where the read failed, it keeps
  none, and the program the settings name is listed without the mark (ADR 0207).
- **The diff of a commit** is asked for with the commits that are selected: the request of a
  file of theirs, and of more context for a diff, carries their shas and says which diff it
  expands. Selecting commits asks for their diff without a file, whose `files` are those they
  change: the app core keeps them while a file of theirs is picked, and the history lists them
  ([ADR 0097](adr/index.md#0097)).
- **An expanded diff** is asked for with the lines of the new file it shows: `shown` in the
  request. The app core works them out from the hunks it holds, the hunk the action names and
  its direction (`src/app/diffs.zig`).
- **The diff shown, read again.** A refresh, and an operation that can change the working tree,
  the index, HEAD or the stash, asks for the status, then for the diff that is shown if its file
  is still a change, or still in the stash
  ([ADR 0082](adr/index.md#0082)). It
  asks for it as the selection asked for it last, `Selection.asked`, which is the one step that
  reads the model and not the call's request; a diff that is still loading is asked for too. The
  app core numbers each diff its steps ask for, and keeps the number of the one shown: a diff
  asked for before it is dropped, whichever call asked for it. A diff read again replaces the one
  shown if its file is still selected; the old one stays shown until it arrives. One that fails
  leaves the diff as it is, and the operation ends as its commands did; a refresh fails with it.
  The diff of commits names them by their shas, and is not read again.
- **The comparison, read again.** A merge that is done asks, after its status and the diff
  shown, for the comparison asked for, `HistoryModel.compare_asked`, as the diff is asked for
  ([ADR 0116](adr/index.md#0116)); one that
  fails leaves the comparison as it is.
- **What HEAD moved, read again.** An operation that can move HEAD lists the reads that follow
  it in one place, `head_moves.effects` (`src/machine/operations/head_moves.zig`), and asks
  for each after its status, in the order of `ReadAgain` in `src/app/steps.zig`, where the
  window holds what it reads: the search of the history listed, from the newest commit of the
  history where the search started from another, as many commits as it found, its commits shown
  until the page arrives; HEAD's reflog where the window read it; and the tree of HEAD the area
  Files read, or the window's files of HEAD the area Issues read, where HEAD is another commit
  now, one read for both, then, where the area shows HEAD, the content and the blame of its file
  selected, of the new commit, each shown as read before until it arrives. One that fails leaves
  what was read as it is.
- **A result that breaks a rule** of `src/app/check.zig` is refused: `step` fails the operation
  with `Result.Invalid`, and it goes the way of a failure, to its error route or, for a
  concurrent call, to a notice
  ([ADR 0038](adr/index.md#0038)).

## 7.4 Long lists: pages in the core, ranges for the shell

- **History.** The view model carries `commits: {total, loaded, items}`, and `HistoryView`
  declares the list `commits` of `CommitInfo` items for `slice`. An item of either says whether
  its commit is selected, by its sha, and who wrote it how long ago, in words (`byline`, §7.5)
  ([ADR 0097](adr/index.md#0097)),
  whether it is a merge (`merge`), and whether a reorder or a squash can write it again
  (`rewritable`) ([ADR 0108](adr/index.md#0108)).
  While a comparison is shown, both hold the commits of its tab, all of them, and there is no
  page to load
  ([ADR 0116](adr/index.md#0116)).
  Near the end of what's
  loaded, the shell sends `history.loadMore`, available while `history.hasMore` of the state. That runs
  `Op.LoadHistory {from, offset, limit}`, which asks for `Git.Log {from, offset, limit}`, then
  `Git.Status`. `from` is the sha of the newest commit loaded, so the page is of that commit's
  history whatever `HEAD` is while it is read
  ([ADR 0083](adr/index.md#0083)).
- **The graph and the order of the history.** An item names its commit's parents (`parents`) and,
  while the history draws its graph, its row of it (`graph`: the lane of its dot, its colour, and
  the lines of its upper and lower halves, each from a lane to a lane in a colour), which the app
  core lays out once for each list it holds; `HistoryModel.graphLanes` is the width the column
  needs, 0 while none is drawn: the graph is off, or the list is a search's, a file's history or
  a comparison's. `history.graph.toggle` and `history.order.set {order}` run
  `Op.SaveHistoryOptions`, which saves the options with `State.HistoryOptions`; an order picked
  then reads the status in it (`Git.Status {order}`, git's `--topo-order` for `topology`), and the
  first page of a branch shown (`Git.Log {order}`), and every page after asks for the order its
  history was read in. A page of another order than the window's history is dropped; a status
  read in the order the options name starts the history over in it, and one of neither order
  leaves the history's commits as they are.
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
  (`history.showsBranch`, the one checked out included) runs `Op.ShowHistory`, concurrent and
  without an effect, which shows none ([ADR 0222](adr/index.md#0222)); `branch.compare`, but over
  a history that offers a comparison, runs `Op.CompareToBranch`, which does the same and goes on
  `.over(.HistoryView, …)` at `CompareList.Route`, which opens `CompareListFoldout` where the
  history offers a comparison
  ([ADR 0306](adr/0306-a-target-shows-a-view-and-opens-one-over-it.md)). A commit of a branch
  not checked out is not amended, reset to, reverted, reordered or squashed, its drop into the
  list stays, and no comparison is offered; `branch.checkoutSelected` checks out the branch of a
  row's menu, else the one shown ([ADR 0215](adr/index.md#0215)).
- **The search of the history.** The history's search field sends `history.search` at each
  keystroke, offered while no comparison is shown and no commits are moved
  (`canSearchHistory`). It runs `Op.SearchHistory`: concurrent, its one effect `Git.Log` with
  `search`, the text without the white space around it, and `from` the sha of the newest commit
  of the history listed, HEAD's or the branch's shown, or that branch's full ref while its first
  page loads. The app core holds the search (`HistoryModel.search`): its text, its `from`, and
  the commits found, which the history lists while it is (`history.searching`), "Loading…" until
  the first page arrives and "12 commits found" after it. The next pages are `Op.LoadHistory`'s,
  of the same text from the same `from`; a page of a text typed before another is dropped. Each
  keystroke's call replaces the one before, which the host tells to stop: its git is killed, and
  only the walk of the text typed last runs to its end (`test/stop_git_test.zig`). An
  empty text ends the search and reads nothing, as does a history without a commit, which finds
  none. A comparison asked for, another branch shown, History selected and another working tree
  opened end it. The commits found are not reordered or squashed, whose place is among the rows
  of the whole history (`ReorderWithheld.searching`). A call that moves the branch reads the
  search again ("What HEAD moved, read again", above).
- **The history of a file.** `file.history`, of the menu of a changed file, of a file of a commit
  and of File in the menu bar, is given the file (`MaybePath`) and runs `Op.ShowFileHistory`:
  concurrent, to the history, its one effect `Git.Log` with `file`, from the newest commit of the
  history listed where the history asks, and of HEAD's where the changes do, which selects
  History. It is a search of the history (`HistoryModel.Search.file`): it ends a comparison, a
  move and a search by a text, `Op.LoadHistory` reads its next pages, and the search field's text
  searches its commits (`HistoryPage` with both). Each page has the file's path in each commit
  (`HistoryResult.paths`), which the app core keeps beside the commits found, so one commit
  selected reads the diff of the file under the name it had there (`DiffOf.commit`), with no list
  of the commit's files. The window says it (`history.ofFile`): a reorder and a message's edit
  are withheld (`ReorderWithheld.fileHistory`), and `fileHistory.end`, Show All Commits, runs the
  same operation without the file, of the search's text where there is one, or reads nothing; it
  leaves no commit selected. A comparison asked for, another branch shown and History selected end
  it as they end a search. The executor follows renames (`git log --follow`); the fake renames no
  file.
- **The menu bar acts on what is selected.** Why:
  [ADR 0259](adr/0259-the-menu-bar-acts-on-what-is-selected.md), and how:
  [ADR 0267](adr/0267-an-action-takes-what-the-app-core-gives-it.md). The items of the menus of
  a changed file and a file of a commit are actions of `ChangesView` and `HistoryView` too, each
  given the file selected as a `MaybePath` (`Window.given`: `Window.selectedChangedFile`,
  `Window.selectedCommitFile`), which the menu's conditions `hasPath` and `pathHasExtension` read
  as they read the menu's `path`; a view's own action wins over the global one of its name, which
  the menus keep. What the action is given fills its context, so the operations and dialogs take
  the path as they take the menu's. A status that says the file is no change clears the
  selection, and the items with it. The items of a commit's menu are actions of `HistoryView`
  too, each given the one commit selected as a `MaybeSha` (`Window.selectedCommit`), null while
  none or several are, and read by the menu's conditions `commitIsHead`, `commitNotPushed`,
  `commitIsNotHead`, `commitHasTag`, `oneCommitSelected` and `oneCommitOfCurrentSelected`, with
  their reasons, none of them while commits are moved by the keyboard: they prove the commit
  there, so the dialogs and operations they lead to require it, and `Amend.Route` warns of a
  force push where a remote holds HEAD, the commit `commitIsHead` proves
  (`repo.amendRewritesPushed`, `src/app/upstream.zig`). Create Branch from Commit… is given the commit as its
  start (`SelectedStart` in the history, `StartPoint` of the menu's commit). Reorder acts on the
  commits selected: the state's `selection.commits` counts those the history lists, and
  `commitsRewritable` says whether a reorder can write each of them. `HistoryModel.reorder` and
  `deleteTag` word the items whose words have values.
- **The branches of the remotes.** `Sidebar.remoteBranches` has a row of each remote the status
  lists, with a branch known or none, its whole name as its title and `refs/remotes/<remote>/` as its id, then its
  branches as the local ones are a tree, marked "Default" where the remote's HEAD names them and
  "Tracked by feature" (`trackedBy`); its rows carry the remote. A click sends
  `remoteBranch.show` with a `RemoteBranch`, its remote and its name, which `Op.ShowBranch` reads
  by `refs/remotes/<remote>/<name>`; a remote's branch is never checked out, so its history is
  always its own, and one gone from the status leaves History selected. A double click sends
  `remoteBranch.checkout`, and a right click `remoteBranch.contextMenu`, which opens
  `RemoteBranchContextMenu` (`Window.menu_remote_branch`), whose items are the global
  `branch.checkoutSelected` and `branch.copyName`, which copies `origin/feature`. While it is
  open, the global actions that take a local branch, `branch.checkout`, `branch.new.open`,
  `branch.rename.open` and `branch.delete.open`, are not offered (`actsOnLocalBranch`): its
  `branch` is the remote's name of the branch, which no local branch need have. A checkout of a
  remote's branch goes through `Checkout.Route` with `CheckoutParams` (`branch`, `remote`): the
  app core checks out the local branch the status says tracks it, else asks `Git.Switch` for a
  `SwitchRequest` with `track`, which makes a branch of the remote's name from it, tracking it,
  in one `git switch --create --track`, and git refuses a name that is taken; the dialog over
  changes names the local branch the switch goes to. `Op.CheckoutBranch` brings the changes:
  where git refuses to carry them, its executor stashes, switches and restores them in one step
  (`docs/architecture-executors.md`, "Branches"). A restore that conflicted fails it on the
  branch switched to: the status read after it names that branch and has conflicts, so it fails
  as `Git.MergeConflict`, which closes the dialogs and shows the changes with their banner and
  no notice, as GitHub Desktop shows its changes after such a checkout
  ([ADR 0248](adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md)). A failure on
  the branch left, conflicted files there among them, is git's words over the dialog.
- **The remotes.** The status lists each remote (`Status.remotes`, a `RemoteInfo`): its name, its
  first URL and the local branches whose config names it. `remote.add.open` opens
  `AddRemoteDialog`, its name proposed as `origin` where the status lists none; a right click on
  a remote's row sends `remote.contextMenu` with a `Remote`, which opens `RemoteContextMenu`,
  whose items open `RenameRemoteDialog`, `EditRemoteUrlDialog` and `ConfirmRemoveRemoteDialog`
  for that remote; the app core holds it as `Window.edited_remote` while a dialog of it is open,
  so its form can tell the name it has from a new one. A name is cleaned as a branch's is, and
  one another remote has is refused. `Op.AddRemote` and `Op.EditRemoteUrl` ask `Git.SetRemote`
  with a `RemoteSettings`, `Op.RenameRemote` `Git.RenameRemote`, `Op.RemoveRemote`
  `Git.RemoveRemote`, each then the status; the confirmation names the local branches that track
  the remote, which its removal leaves with no upstream. A remote's branch shown in the history
  that a rename or a removal takes leaves History selected, as a branch gone from the status does.
- **Keeping pages.** A page is `page_size` commits, a constant of the data beside the types
  (`src/types/status.zig`). A status snapshot carries the first page, which the executor reads with
  it, and the app core asks for the next pages with `Git.Log`. Pages loaded so far are kept as
  long as that first page is unchanged. A new commit shifts every page, so loading starts over.
  A read of the status reads as many commits as the window holds loaded of HEAD's history
  (`StatusRead.commits`), and the app core holds the first page in its status and the rest as
  the commits loaded, so the tags and the marks of a remote of every commit loaded follow the
  newest status, as a refresh of GitHub Desktop reads its tags and the commits not pushed again
  ([decisions](decisions.md)). A read again of the branch the history shows reads as many as
  are loaded of it.
  A page is added when it arrives if it continues the commits loaded then: the commit it names
  is the newest loaded, and it skips as many commits as are loaded. Otherwise it is dropped: the
  history started over to another commit, or another page was added meanwhile.
- **Finding a commit by its sha.** The app core holds the commits loaded, and those of each
  side of a comparison, each as a `CommitList` (`src/app/commit_list.zig`): the list, the
  place of each commit in it by its sha, how many of its commits come before the first merge,
  and a hash of what it holds, of which the view model makes `CommitList.rowsKey`, set and
  cleared with the list. A row of the comparison finds its place in the history,
  a view the commit it names, the selection whether the list shows it, and a row whether a
  reorder or a squash can write it again, in constant time, however many commits are loaded. The
  simulation checks after each message that every place is the commit's and the count before the
  first merge is the list's (`Window.commitListsAgree`).
- **A page is followed by a status.** If that status starts the history over, the page
  continues a history that is gone, and loading starts over from the first page. A page that
  continues no history loaded when its call fails fails quietly: no notice says so
  ([ADR 0094](adr/index.md#0094)).
- **Diffs.** Why: [ADR 0043](adr/index.md#0043). A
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
  ([ADR 0102](adr/index.md#0102)). The view model of
  each carries `diff.lines: {total, items}`, the first 200 rows, where a row is the header of a
  hunk or one of its lines, and the file's `path`, `folder` and `name`, as a file row has them
  ([ADR 0103](adr/index.md#0103)); each declares the list
  `diffLines` of `DiffRow` items for `slice`. A binary file and a patch beyond the cap have no
  lines, which `diff.content` says. In the split layout `diff.pairs` carries the first 200 rows
  of that layout, `DiffPair`s, and the list `diffPairs` has them all (`src/app/diffs.zig`): the
  header of a hunk, a line of context on both sides, and in each run of changed lines the first
  removed line beside the first added one, and so on, the rest of the longer side beside
  nothing, as GitHub Desktop pairs them ([decisions](decisions.md)). A side is a `DiffRow`,
  which carries its `row` in `diffLines`: the actions on lines name the unified rows in either
  layout. A changed line paired in a run as long on both sides carries the part that differs
  from its pair, `changed`, between their common start and common end. In the layout Words
  `diff.words` carries the first 200 rows of that layout, `DiffRow`s, and the list `diffWords`
  has them all ([ADR 0289](adr/0289-the-diff-compares-by-words.md)): the header of a hunk and a
  line of context a row each, and a run of changed lines between two of context that removes and
  adds a row of the kind `changed` for each line it adds, the line's words with the removed words
  before its line break, the words removed and added marked (`words`), a removed line break as
  "⏎", marked of its own kind (`removedLineBreak`).
  The app core compares the words of the hunks held, beside `changedParts`: the run's
  removed lines joined by their line breaks against its added lines, each cut into words (a run
  of letters, digits and `_`, bytes from 0x80 counting as letters; a run of white space; any
  other character alone; a line break), by Myers' algorithm in linear space, which gives up past
  1024 edits each way and marks the words it compares all removed and all added. A run that
  only removes or only adds is a row of its kind for each line, and one with a side of 8 KiB or
  more (`word_limit`) is not compared and has the rows of the unified layout. The rows are
  counted without comparing, and only the runs of the page asked for are compared. A row of
  Words carries its place in `diffWords` as `row`, and the rows of `diffLines` it stands for as
  `lines`. Every line's row carries
  its line's colours, `syntax`, the spans the executor gave it, in any layout, a row of Words
  those of its removed words' old lines and of its added line, cut as its words are; a hunk's
  header has none ([ADR 0288](adr/0288-the-diff-is-coloured-by-its-language.md)).
- **Picking lines.** Why: [ADR 0112](adr/index.md#0112).
  The next commit includes a file whole, none of it, or some of its changed lines, which
  `FileChange.inclusion` says (`all`, `some`, `none`), and nothing else of the row
  ([ADR 0194](adr/index.md#0194)). The app core keeps the files included in
  part with the hunks of their diff as read last and whether each line is picked
  (`Window.partial`, `src/app/lines.zig`). A row of the diff of a change says how much of it is
  included (`inclusion`: of a line `all` or `none`, of a hunk's header how many of its changed
  lines) and whether its gutter toggles it (`toggles`); a row of Words of a run stands for the
  run, how many of its lines are included, and names its rows of `diffLines` by `lines`, from the
  run's first to its last, which are next to each other there, so a click toggles them all and
  lines picked in one layout are the same in another
  ([ADR 0289](adr/0289-the-diff-compares-by-words.md)). `diff.line.toggleInclude` names rows of
  `diffLines`, the first being 1, and toggles their changed lines as the first of them says;
  `diff.hunk.toggleInclude` includes a hunk whole unless it is. Lines are picked in the changes
  view, in the diff of a new or modified file that is not conflicted, while no operation waits
  and white space is shown, in a diff read so: `selection.diffSelectable` and
  `DiffView.selectable` say so, and the condition `diffSelectable` offers the toggles and the
  gutter's menu. Over the diff of a
  commit's file the history offers the gutter's menu too, `commitDiff.gutter.contextMenu`, whose
  params name the commit: it discards nothing there, and copies the commit's sha and its tag
  ([ADR 0166](adr/index.md#0166)). It is
  offered over the diff of a file of one commit only, as the state's `selection.diffOfOneCommit`
  says and the condition `diffOfOneCommitShown` reads; the diff's other actions are offered over
  the diff of several commits too
  ([ADR 0190](adr/index.md#0190)). A diff read again keeps
  each changed line's pick by its kind, its text and its place among lines of the same text; a
  file that is no change, deleted or conflicted, or a status that names an operation, includes
  the file whole, and so does a commit for every file. A diff read hiding white space leaves the
  picks as they are.
- **Hiding white space.** Every read of a diff hides white space as the diff settings say
  (`DiffRequest.hideWhitespace`, `Window.diffRequest`), and so does a read of the diff shown
  again. `diffSettings.hideWhitespace.toggle` saves the setting, leaves out of the next commit
  every file included in part, and reads the diff shown again, of a file of commits too; a read
  asked for before it is still wanted, and the one after it replaces it. A diff of a file that
  changes nothing but white space shows `DiffArea.onlyWhitespace` in place of its rows
  ([decisions](decisions.md), "Hide Whitespace").
- **Expanding a diff.** The executor reads the patch of the whole file and cuts out the hunks
  that show its changes, three lines of context around them and the lines the request names.
  Each hunk says whether it grows up and down: whether a line of the file not shown is right
  above it, before the first line or the hunk above, and right below it, before the last line
  or the hunk below. A diff with three lines of context says so from its hunks' numbers, and of
  the last hunk from its lines: fewer than three lines of context after its last change, or a
  last line without a line break, end the file; where its last three lines are of context, the
  same patch with four tells. A file that is new or deleted, a binary one, a diff of the whole
  file and one beyond the cap have no hunk that grows. The diff of commits without a file is of
  several files: it has no lines and can't be expanded. `diff.expand` is offered while a hunk
  grows, and a hunk and a direction it doesn't grow are refused. A hunk grows by 20 lines, to the
  hunk beside it at most, and the two join there. The header of a hunk stands for the lines
  hidden above it, as in GitHub Desktop (`HunkExpansion`): the first hunk's grows it up; another's,
  where more than 20 lines are hidden, grows the hunk above down and its own up, and where 20 or
  fewer are, shows them all by growing its own up; and a row after the last hunk (`end`) grows it
  down. The changes view and the history expand their diffs; the stash view expands nothing.
  `diff.expandWholeFile` asks for
  the file whole while a hunk grows, and `diff.collapseExpanded` asks for the diff without
  more lines once the diff was asked for whole (`selection.diffExpandedWhole`), from the view
  and from the menu of the diff's text, as GitHub Desktop offers them.
- **Selecting and copying a diff's text.** The app core keeps the text selected of the diff
  shown (`Selection.diff_text`, a `DiffTextSelection`): from a place in the text of a row of
  `diffLines` to a place in another, a row and a byte of its text, of every line or of one
  side's in the split layout, as GitHub Desktop keeps a selection in the column it starts in
  ([decisions](decisions.md)). In the layout Words it names rows of `diffWords`, with no side,
  their text as drawn, removed words included (`Selection.diff_text_words`); it holds while
  diffs are shown in the layout it was made in, and is none in another, whose rows show none of
  it ([ADR 0289](adr/0289-the-diff-compares-by-words.md)). `diff.text.select` sets it, and one
  of places the diff shown doesn't have, or inside a character, is refused, quietly;
  `diff.text.selectAll` selects every row of the side its payload names. Each row says the part
  of its text selected (`selected`),
  and a line of context on the other side's half of a pair none. `diff.copy` is offered while
  text is selected (`diffTextSelected`) and copies `diffs.selectedText`: the part of each row
  of its side, without the signs and the numbers, a line break between two. A diff read again
  keeps the selection where its hunks have the same text, and drops it otherwise, as after an
  expansion. `diff.text.contextMenu` opens `DiffTextContextMenu` with the side clicked; Copy and
  Select All are global, so Edit's items send them too. The stash's diff is selected and copied
  as the others are. The row after the last hunk (`end`) is in no list: no selection reaches it.
- A diff followed by a status in which its file is no change any more is not shown.

## 7.5 Times worded by how long ago

Why: [ADR 0152](adr/index.md#0152),
[ADR 0158](adr/index.md#0158),
[ADR 0272](adr/0272-the-shell-passes-the-time-and-a-new-license-names-this-year.md).

- **The model keeps the time.** The app core reads no clock. The shell passes the time it
  started the core at, `started` of the settings, in milliseconds since 1970 UTC, and the model
  starts with it as `now`. `minute`, which `Clock.Minute` posts while a working tree is open,
  carries the time, a `uim.Instant` in the same milliseconds, which the host's interval reads
  from the clock of its `Io` (§6), and `now` is set to it; nothing else sets it. The view models
  and `slice` word their times against it, in every window. A time git keeps is in seconds.
- **The run of `Clock.Minute` posts at once** as a working tree opens, so the first views of a
  working tree are worded by the time of the clock. With no working tree open, no minute
  passes, and the time stays the one the shell started the core at.
- **The year of a new repository's license** is the year of `now` in the shell's time zone:
  `utcOffset` of the settings, the seconds it was ahead of UTC when the shell started the core
  (`texts.yearOf`). The dialog that creates a repository opens with it in its field "Year of
  the License", which the person may type over, as GitHub Desktop's license names the current
  year of the person's zone ([decisions](decisions.md)).
- **A commit's time** is worded against `now` in a row of the history (`byline`, of
  `texts.byline`): under a minute, and for a time after `now`, as a clock set back has it, "just
  now"; then the whole minutes, hours and days, counted down ("1 minute ago", "3 hours ago", "6
  days ago"); from seven days on the date in the author's zone, "2026-11-17 14:03". The details
  of a commit say
  its date in the author's zone with the offset, "2026-11-17 14:03 +0100". The wording counts
  durations only: it needs no time zone of the user's.
- **The remote's button says when the repository was last fetched** (`RemoteButton.fetched`),
  from the status's `lastFetched`, worded as a commit's time is: "Last fetched 5 minutes ago",
  from seven days on the date in the shell's time zone, `utcOffset` as for the license's year,
  "Last fetched 2026-11-10 15:03" ([decisions](decisions.md)), and "Never fetched"
  without `FETCH_HEAD`. Without a remote it says nothing. The macOS shell shows it beside the
  button's title.
- **The tick.** `minute` changes the model's time and nothing else; the view shown again after
  it is worded at that time. A text worded by the time is as old as the last time posted, at
  most a minute while a working tree is open. The time zone is the one at the start: a change
  of it while GitDesk runs moves the year of a license by at most the hours of the change.
