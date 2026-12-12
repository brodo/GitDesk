# 3. Executors and routing

Section 3 of [GitDesk's architecture](architecture.md).

Why: [ADR 0042](adr/index.md#0042).

## Which effect runs where

- core
  - Effects with an executor (`routed` in `src/exec/executors.zig`):
    - the app's saved state: `State.Read`, `State.Welcomed`, `State.Open`, `State.Forget`,
      `State.Rename`, `State.ShowDiffs`, the history's options, `State.HistoryOptions`,
      `State.Windows`, the settings, `State.Settings` and
      `State.PromptOff`, the tags that wait for a push, `State.TagsToPush`, and the branches
      pinned to the top of the sidebar, `State.PinnedBranches`
    - git itself: `Git.Version`, which runs `git --version` and reads its first three numbers
      (ADR 0162)
    - git's global config: `Git.Identity`, `Git.SetGlobalConfig`
    - reads: `Git.Status`, `Git.TopLevel`, `Git.Diff`, `Git.Log`, `Git.Compare`,
      `Git.MergeTree`, which foresees a merge of a branch into HEAD without writing it, and
      `Git.Reflog`, the newest entries of HEAD's reflog, and those of the area Files
      (`src/exec/files.zig`): `Git.Files`, a commit's tree (`git ls-tree -r`), `Git.FileContent`,
      a file of it coloured by its language (`git cat-file`, the tokeniser), and `Git.Blame`, the
      commit that last changed each of its lines (`git blame --porcelain`)
    - making a repository: `Git.Init`, `Git.Clone`
    - changes of a working tree: `File.Write`, `File.AppendLine`, `Git.ResetIndex`, `Git.Add`,
      `Git.Apply`, `Git.Commit`, `Git.ResetHard`, `Git.Clean`, `Git.RestoreFile`, `Git.ResetSoft`,
      and `Git.UndoFirstCommit`, which puts back the files of a branch's first commit that the
      working tree lacks, deletes the branch's ref where it names that commit, and empties the
      index, as GitHub Desktop does
      ([ADR 0271](adr/0271-the-first-commit-of-a-branch-is-undone-by-deleting-its-ref.md))
    - commands that can stop at a conflict, and what follows one: `Git.StashPop`,
      `Git.ResolveFile`, `Git.Continue`, `Git.Skip`, `Git.Abort`
    - branches: `Git.Branch`, `Git.Switch`, `Git.BranchRename`, `Git.BranchDelete`, and
      `Git.CheckoutDetached` for a commit without a branch
    - bringing commits from one place to another, and setting a branch back: `Git.Merge`,
      `Git.Rebase`, `Git.CherryPick`, `Git.Revert`, `Git.ResetMixed`, and `Git.ResetKeep`, which
      keeps the changes and refuses where one is in the way
    - commits of the current branch written again: `Git.Reorder`, `Git.Squash`, `Git.Reword`
      for a commit's message, which amends HEAD's alone, and `Git.Autosquash`, the folds the core
      found of `fixup!` and `squash!` commits as steps GitDesk writes, with git's messages
      (`Git.Commit` makes such a commit with `--fixup` or `--squash`)
    - the stash and tags: `Git.StashPush`, `Git.StashDrop`, `Git.Tag`, `Git.TagDelete`
    - Git LFS (`lfs.zig`): `Git.LfsTrack`, a pattern of the top `.gitattributes` tracked with
      `git lfs track`, a file by its name (`--filename`), after `git lfs install --local` where
      git's config, with the filters the executors hand it, sets none of Git LFS; or untracked,
      its lines taken out of the file by the
      executor, as `git lfs untrack` takes them, which needs no git-lfs; and after `Git.Clone`, in
      a clone that stores files with Git LFS where git-lfs is there, `git lfs install --local`,
      and `git lfs pull` where git's config set no filter of Git LFS as git checked out its files
      (`lfs.installInClone`)
    - commits written to a file the person picked (`exports.zig`): `Git.Archive`, the files of a
      commit or a ref as `git archive --format=zip` writes them, and `Git.FormatPatch`, commits
      as `git format-patch --stdout -1` writes each, one after the other, the oldest first
    - patch files the person picked (`patch_files.zig`): `Git.ChangesPatch`, the changes included,
      added to an index of their own (`GIT_INDEX_FILE`) that holds the last commit, as
      `git diff --cached --binary` writes them, the working tree's index left as it is; and
      `Git.ApplyPatch`, a patch applied to the working tree with `git apply`, or, one of
      `git format-patch`, as its commits with `git am`, given up with `git am --abort` where it
      stops
    - worktrees: `Git.WorktreeAdd`, `Git.WorktreeRemove`
    - the remotes: `Git.SetRemote` for the URL of a remote by its name, which adds one that is
      not there, `Git.RenameRemote`, `Git.RemoveRemote`, `Git.Fetch`, `Git.Pull`, `Git.Push`
      (plain, forced or publishing a branch)
    - a command that asked: `Git.Answer`, which hands the answer to git's question on, and
      `Git.GiveUp`, which refuses it
      ([ADR 0252](adr/0252-git-asks-for-credentials-in-a-dialog.md))
    - the rest of the repository settings: `Git.RepositorySettings`, which reads what they start
      with, and `Git.SetLocalConfig`
    - the issues the repository keeps: `Git.Issues`, which reads them and its milestones,
      `Git.IssueCommits`, which lists the commits of HEAD's history its `Fixed-By` names and
      whose message holds its id or its number (`git rev-list --grep`), `Git.CreateIssue`
      and `Git.EditIssue`, which write one, and `Git.EditWorkflowStates`, which writes the
      workflow states to `.gitissuez` and moves the issues of a state renamed
      ([ADR 0286](adr/0286-issues-are-an-area-of-the-window.md))
  - Runs in: a Zig executor on a thread of the host, which runs `git` as a child process
  - Sources with a runner (`sourceRoutes` of `src/core.zig`): `Folder.Watch`, the executors'
    watcher of the working tree open (ADR 0136, ADR 0157), and the intervals `Fetch.Due` and
    `Clock.Minute`, which `uim.host.every` runs. Each run is on a thread of the host of its own,
    from on to off. No source is the shell's.
- shell
  - Effects: `Clipboard.Copy`, `External.Open` (browser, editor, terminal or Finder),
    `External.Programs`, the editors and the terminals installed, `External.SaveAs`, the
    platform's save panel, which proposes the name the core gives, with the panel's title and
    button in the core's words, and answers the path picked, or fails as `Cancelled`,
    `External.PickFile`, the platform's open panel of a file the call reads, answered as the save
    panel is, and
    `Folder.Trash`, which moves a repository's folder to the trash of the platform
    ([ADR 0122](adr/index.md#0122))
  - Runs in: the shell, over the C ABI
  - A request to open something names its target: a path, an address on the web or the global
    git config ([ADR 0040](adr/index.md#0040)). The address is a page of the help, which the core
    names for the topic of `help.open`: `https://github.com/brodo/GitDesk` for GitDesk Help and
    its `/issues` for Report Issue…; the shell opens it in the default browser and holds no table
    of topics. An editor, a
    terminal and git's config name the program the settings name, by the id the shell gave it, or
    none for the system's default
    ([ADR 0207](adr/index.md#0207))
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
    ([ADR 0175](adr/index.md#0175)).
    The cases, each with its effect and the action a condition of the machine guards:

    | Case            | Effect                     | Action                | Condition             |
    | --------------- | -------------------------- | --------------------- | --------------------- |
    | `chooseProgram` | `External.Open`, `chooser` | `repository.openWith` | `shellChoosesProgram` |

    GitDesk checks for no updates, asks for no permission to notify, as it shows no
    notification, and ships no command-line tool: no case is for any of them
    ([ADR 0254](adr/0254-gitdesk-checks-for-no-updates.md),
    [ADR 0257](adr/0257-gitdesk-asks-for-no-permission-to-notify.md),
    [ADR 0258](adr/0258-gitdesk-ships-no-command-line-tool.md)).

    A case the settings don't name is one the shell can't: the action is absent, with no
    reason, and no model shows it. Opening a web page or a file, git's config among them, and
    asking where a file is saved are no case: every shell can. The app core is created with what
    it uses of the settings, `App.Given`, which `App.Given.of` makes from them (§6).
- none
  - Operations: include or exclude a file, a hunk or lines, the filter of the changed files,
    commit options, merge strategy, entering or leaving amend mode, clearing a comparison
  - Runs in: the app core itself (the first step is `done`)

## How an executor works

- **It is written on the types of its effect**: it gets the effect's request and returns its
  result, and one that returns the wrong shape doesn't compile. One `Executors` value, with git
  and what it runs with, the environment of git in each repository and the app's state, is the
  implementation of every effect it routes: its `run` takes the effect at compile time, and
  `Host.routesOf` makes the routes
  ([ADR 0048](adr/index.md#0048),
  [ADR 0051](adr/index.md#0051)).
- **The files of `src/exec/` depend on each other one way,** which the map of `zam` shows
  (CLAUDE.md, "Commands"), in this order:
  - `git.zig`, `disk.zig`, `lfs_patterns.zig`, `store.zig`, `patch.zig`, `stash_entries.zig`,
    `refs.zig`, `branch_config.zig`, `waiting.zig`, `history.zig` and `status.zig`: running git,
    the words of a disk's error, the patterns `.gitattributes` stores with Git LFS, the saved
    state, a patch read into the machine's types, git's stack of
    stashes read into the entries that name a branch, what the status reads, each by what it
    reads, into the machine's types (the refs and the counts of the branches against HEAD, what
    git's config says of the branches, the parent each is stacked on and what it lacks of it
    among it, what waits and where it stands, the history and its count), and the status
    snapshot, which reads the working tree, its worktrees and the stash and puts those together;
  - `diff_syntax.zig`: the colours of a diff's lines, its two files read and tokenised, on the
    tokeniser (`gitdesk_syntax`), whose grammars (`gitdesk_grammars`) `shared.zig` holds;
  - `images.zig`: the versions of an image a diff shows, its format by its extension, its bytes
    read and its width and height from its header;
  - `shared.zig`: the machine's names and `Shared`, what the executors share, the grammars and
    the time a side of a diff is coloured for among it;
  - `askpass.zig` and `watcher.zig`: the commands that may ask, and the runs of `Folder.Watch`;
  - `command_line_tool.zig`: the link to the command line tool, made by the person or by the
    administrator;
  - `work.zig`: `Work`, one effect on its way through its executor;
  - the files of the commands, each a function of a `Work` and its request: `stash.zig` and the
    others that need no other, and those that build on them, such as `changes.zig` and
    `remote.zig`; `stack.zig` writes the parent of a branch and its base in git's config as a
    branch is made, renamed and deleted, and restacks a line of them by the steps of a rebase it
    writes with `rewrite.zig`'s
    ([ADR 0299](adr/0299-a-branch-is-stacked-on-its-parent.md)); `git_flow.zig` writes git-flow's
    setup in git-flow AVH's keys, as `git flow init` does, and the base of a branch a Start makes,
    which `branch_config.zig` reads with the status, follows a rename and goes with a deletion,
    and finishes a branch by the steps of `git flow feature finish`, or of `git flow release
    finish` with its tag merged into the development branch, each skipped where it is done
    ([ADR 0300](adr/0300-branches-follow-a-workflow.md)); `tools.zig` finds the diff and
    merge tools GitDesk knows, and has git start one, `git difftool` beside GitDesk and `git
    mergetool` waited for, GitDesk's definition of the tool on their command line;
    `signing.zig` lists the keys that can sign, GPG's by `gpg --list-secret-keys
    --with-colons` and SSH's from `~/.ssh/*.pub` and `ssh-add -L`, reads and writes what a
    config says of signing, the file of the allowed signers among it, and reads a commit's signature, its kind from the
    header of the raw commit and git's verdict from `%G?`, `%GS` and `%GK`, which `changes.zig`
    adds to the diff of one commit without a file; `issues.zig` alone imports git-native-issuez,
    and the module `gitdesk_issues` (`src/issues.zig`), which turns the library's issues into the machine's types;
  - `executors.zig`: `Executors`, which names the function of each effect (`perform`).

  Within a file the map names cycles that are accepted: a command that may ask points at the
  socket that holds it (`askpass.zig`), and a parser and the type it fills name each other
  (`git.zig`, `history.zig`).
- **It runs one effect and decides nothing.** Which step follows which, and what a failed step
  leaves to do, is the app core's.
- **It acts on the call's subject.** A git command runs in the working tree of the repository
  the subject names, and in no repository around it: `GIT_CEILING_DIRECTORIES` names the folder
  around the working tree, so a working tree that is gone is `Repository.Missing`. That list is
  split at a colon (a semicolon on Windows), so where the path of the folder around it holds one,
  it names the nearest folder above whose path holds none, and the effect asks
  `git rev-parse --show-cdup` first, which fails, or names a folder above, where git found no
  working tree there or one around it (`git.ceilingHolds`, `Run.atTop`). `Git.Status` names
  the working tree it
  reads in and the repository of the list it is of (`StatusRead`), `Git.TopLevel` the folder
  whose working tree it looks for, and `Git.Init` the folder it makes a repository, and
  `Git.Clone` the folder it clones into; the commands of git's global config run in no
  repository. `Git.Init` starts the repository on the branch `init.defaultBranch` of the
  global config names, else on `main`, as GitHub Desktop does ([decisions](decisions.md)).

## Reading the status, the history, git's config and a diff

- **The status snapshot** is read with `git status --porcelain=v2 -z --branch --show-stash`,
  `git for-each-ref`, `git remote`, `git config` for the remote each branch names,
  `git worktree list --porcelain -z`, `git rev-list`, `git log`
  with a format of GitDesk's own, `git grep` of the conflicted files while there are any,
  and, where git has a stash and HEAD is on a branch with a commit,
  `git log -g refs/stash` of the stashes and `git log` of the commits of the branch's. A path
  git names twice is one change, as the later entry says: a file whose delete is staged and that
  is in the working tree again, `git rm --cached`, is untracked, as GitHub Desktop lists it
  (`test/exec_test.zig`, "a file git names twice in the status"); an unmerged path git names
  twice is one conflict, as the later entry says. A sha a log names twice is one commit, where
  it is named first (`parseLog`), in the status's history, a page of it and a branch's, as
  git names each commit once in a log. The app core asserts that a status, a page and the saved
  state name none twice ([architecture-message-cycle.md](architecture-message-cycle.md)). It
  holds the worktrees of
  the repository, the main one first, each with its branch or commit and whether git keeps it
  locked or finds its folder gone, the one it is read in named by the path the status names
  ([ADR 0117](adr/index.md#0117)). git names each worktree by its real path, without the links on
  the way to it; the repository's own folder, which the executor finds by resolving the list's
  path of it, is named by the list's path, so that its row opens the repository itself
  ([ADR 0244](adr/0244-the-main-worktree-is-named-as-the-list-names-it.md)).
  Where the working tree has a `.gitmodules`, `git submodule status` lists its submodules, each
  with its commit and its state against the commit recorded; without one, no command is run
  ([decisions](decisions.md)).
  It holds the branch, the default
  branch (the one `origin/HEAD` names, else `main` or `master`), the branches and which of them
  have an upstream, the remote the branch's fetch, pull and push use (the one
  `branch.<name>.remote` names, with a branch to merge or without one, else `origin`, else the
  first there is, [ADR 0148](adr/index.md#0148)),
  the distance to the upstream, the changes, whether the current branch has a stash and its files,
  the operation in progress and its conflicts, and the newest commits of the commit the status
  names as HEAD, as many as the read asks for (`StatusRead.commits`), the first page at least,
  with their tags and whether a branch of a remote holds each. How many commits that history holds,
  `git rev-list --count`, is counted where the executors hold no count of the working tree at
  that commit: they keep the last count of each working tree (`history.Totals`, in `Shared`),
  which holds while HEAD is the same commit and the file `shallow` git keeps of a shallow clone
  is as it was, so a read where HEAD didn't move, the watcher's among them, counts nothing, and
  one after a commit, a checkout, a reset or a fetch that deepened the clone counts again.
  It lists the branches of the remotes too, from the same `git for-each-ref`, in the order of
  their full refs: each with its remote, the longest name `git remote` lists that starts its ref,
  so a remote whose name has a slash is cut right; whether the remote's HEAD names it, which has
  no entry of its own; and the local branch whose upstream it is, read as a full ref, the
  current one if it is, else the first by name ([ADR 0215](adr/index.md#0215)).
  The same `git for-each-ref` reads the tip of each local branch, and `branchCounts` has every
  one but the current with the commits it and HEAD each have that the other hasn't, which the
  comparison's list and the merge and rebase dialogs show, as GitHub Desktop's `getAheadBehind`
  counts them ([decisions](decisions.md)). The read is handed the counts against HEAD that the
  app core holds of the working tree it reads, by the tips of the branches
  (`StatusRead.counted`): it answers those as they are while HEAD is the same commit, and
  counts the others only, beside the history: none while no branch moved and HEAD didn't, else
  one `git for-each-ref` with `%(ahead-behind:<HEAD>)` of the branches left, or on a git older
  than 2.41, which has no such field, a `git rev-list --left-right --count` of each. A branch at
  HEAD has none to count, and one git can't count has no counts. The status answered is whole,
  whichever window takes it, and what the app core holds grows with the branches and not with
  their commits.
  What a merge of a branch into HEAD would do is foreseen by `git merge-tree --write-tree
  --name-only --no-messages -z`, which writes objects and no ref, index or file: `Git.MergeTree`
  for the branch the merge or the rebase dialog picks, and `Git.Compare` for the branch compared,
  where it brings a commit. Its answer, `Mergeability`, is `clean`, the number of files that
  would conflict, `unrelated` where git refuses to merge unrelated histories, or `unknown` where
  the branch has no commit or git's answer is none of those: a git older than 2.38, which has no
  `--write-tree`, foresees nothing, and the dialogs and the comparison say what they say without
  it ([decisions](decisions.md)).
  A change has a kind of the status's own, `StatusKind`, which is what git says of the
  path against the last commit and the index: `untracked` (`?`), `added` (the index has it and
  the last commit has not: `A` in the index, or `A` in the working tree of a file added with
  intent only, as a patch of picked lines that failed leaves it), `modified` or `deleted`. A row
  of the changes view, the filter of the changed files, and a file of a commit or of the stash
  have the kind a person sees, `ChangeKind`: `new`, `modified` or `deleted`, where untracked and
  added are both new; what depends on git tracking a file reads the status's kind
  ([ADR 0186](adr/index.md#0186)). The files of
  the stash are its changes against the commit it was made on, and the
  untracked files it took, which are new. The operation is the merge, rebase, cherry-pick,
  revert or `git am` git keeps a file or folder of: a squash merge that waits for its commit
  (`SQUASH_MSG`) is a merge, a cherry-pick or a revert of several commits is named while git's
  sequencer has commits left, and `rebase-apply` that holds `applying` is a `git am`. A rebase
  whose folder `rebase-merge` holds `amend` and whose last step done is an `edit` waits for the
  commit to be changed: the status says `editing`
  ([ADR 0168](adr/index.md#0168)).
  While a `git am` or a rebase that applies patches (`rebase-apply` without `applying`) waits,
  `patch` is the subject of the patch it stopped at, the first line of
  `rebase-apply/final-commit`, for a rebase that of the commit picked; with no file conflicted,
  `patchNotApplied` says that the index holds what HEAD has
  (`git diff-index --cached --quiet HEAD`): none of the patch is applied, whether it didn't
  apply or each conflict was resolved to the branch's side
  ([ADR 0177](adr/index.md#0177),
  [ADR 0181](adr/index.md#0181)).
  While a rebase waits, `rebasedBranch` is the branch it rebases, `head-name` in `rebase-merge` or
  `rebase-apply` without `refs/heads/`, null for one started on a detached HEAD; while a merge
  waits, `mergedBranch` is the one local branch that
  `git for-each-ref --points-at MERGE_HEAD refs/heads/`, run beside the history, lists, null
  where it lists none or several, and for a squash merge, which keeps no `MERGE_HEAD`. The
  conflicts dialog names a side by them
  ([ADR 0246](adr/0246-the-sides-of-a-conflict-are-named-as-github-desktop-names-them.md)).
  Else it is `conflictsLeft` while a file is conflicted: the
  conflicts of a command that is over, such as a stash pop, so a status with a conflicted file
  always names why
  ([ADR 0071](adr/index.md#0071),
  [ADR 0091](adr/index.md#0091),
  [ADR 0100](adr/index.md#0100)). While an
  operation waits or conflicts are left, `resolved` names the files whose conflict was resolved
  and git still holds, as `git ls-files --resolve-undo -z` lists them, read beside the history:
  git keeps them past the end of the operation, so the status names none while nothing waits,
  and none that is conflicted again
  ([ADR 0173](adr/index.md#0173)).
  Each conflicted file both sides have says how many conflicts git's markers mark in it
  (`Conflict.marked`), which the conflicts dialog's row says as GitHub Desktop does
  ([decisions](decisions.md)): `git grep -I -c -z` of those files alone, run beside the history,
  counts their lines that begin a conflict, seven `<` and a space or the line's end, whatever
  `merge.conflictStyle` writes between them; a second asks, of the files with no such line, which
  are text (`-L`), and those have 0. A file a side deleted, one git takes as binary, by its
  content or its attributes, and one the working tree lacks have none. The paths are the
  commands' arguments, so a read with many conflicted files reads each once, and runs two git
  commands at most; one with none runs neither. A marker longer than seven, which the attribute
  `conflict-marker-size` asks for, is not counted.
  `tip` says what HEAD is on, as `git status` says it: `detached` where it names the branch
  `(detached)`, a commit, a tag or a rebase that waits checked out, with `branch` empty;
  `unborn` where it names the commit `(initial)`, a branch without one; else `branch`
  ([ADR 0277](adr/0277-the-status-says-what-head-is-on.md)). A fetch on no branch names none,
  and fetches the remote a repository has without one. A renamed file is
  a deleted and a new one. `unpushedTags` is 0, which the app core counts: the read is handed the
  tags made in GitDesk that wait for a push (`StatusRead.tags`), which the same `git for-each-ref`
  lists by their full refs, and names those the repository lacks (`goneTags`); it asks no remote
  ([ADR 0253](adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md)).
  Of the branches pinned to the top of the sidebar it is handed (`StatusRead.pinned`), it names
  those the local branches it read lack (`gonePinned`)
  ([ADR 0293](adr/0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md)).
  `branchTips` has each local branch with a commit, with when its tip was committed, the
  `%(committerdate:unix)` of the same `git for-each-ref`, and whether it is fully merged into the
  default branch: `git for-each-ref --merged=refs/heads/<default>`, run beside the counts where
  the repository has the default branch and another, lists it, and it is at another commit than
  the default branch ([decisions](decisions.md)). That is the one command a read adds for the
  marks; it lists names alone, and runs beside the others.
  `lastFetched` is the time git last wrote `FETCH_HEAD`, in seconds, which
  `git rev-parse --git-path FETCH_HEAD` names: a fetch or a pull writes it, in GitDesk or
  outside it, and a clone or a push doesn't; a linked worktree has one of its own, as git keeps
  it. It is null without the file
  ([ADR 0152](adr/index.md#0152)).
  `commitTemplate` is what the file `commit.template` names holds, its path as
  `git config --path` expands it from the home, and relative to the top of the working tree, as
  `git commit` reads it there; it is null where none is named, and where the value or the file
  can't be read, which fails no status. `lfsPatterns` are the patterns of the lines of the top
  `.gitattributes` that set `filter=lfs`, as written, read from the file with no git-lfs
  (`lfs_patterns.zig`).
- **The history** is read a page at a time, by `Git.Status` for the first and `Git.Log` for the
  next ones, with `git log -z` and fields that NUL ends, which no message holds: of each commit
  its sha, its tags, its summary, its author's name and email, the time with the author's time
  zone, and its description, the message after the summary without the line ends after it
  ([ADR 0097](adr/index.md#0097)).
  Which commits of the page are pushed `git rev-list <tip> --not --remotes` says, beside the
  log: every one but those it lists, which no branch of a remote holds, and none without a
  remote, as GitHub Desktop's `loadLocalCommits` reads its commits not pushed. Its cost grows
  with the commits not pushed, and not with those read: a status that reads every commit loaded
  (`StatusRead.commits`) costs little more than one that reads the first page. In a repository
  of 10 000 commits and 100 tags, 20 of them not pushed, with Apple's git 2.54 on an M-series
  Mac, a status read with 50 commits takes 45 ms, with 500 48 ms and with 5 000 77 ms, the log
  of 5 000 commits 48 ms of it; each of its other commands takes 15 to 20 ms, and the list of
  the commits not pushed 16 ms, or 57 ms where 9 000 commits are not pushed, as long as a count
  of the history (`zig build bench-status`, `bench/status_bench.zig`). The history marks a commit as not
  pushed only while the repository has a remote (`CommitInfo.unpushed`, which the app core sets,
  [ADR 0147](adr/index.md#0147)): one no branch of a remote holds, and one with a tag that waits
  for a push ([ADR 0253](adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md)).
- **A search of the history** is a `Git.Log` with `search` (`Search.read` of
  `src/exec/history.zig`): `git rev-list --regexp-ignore-case --fixed-strings --grep=<text>`
  lists the shas of the commits of the history of `from` whose message, summary or description,
  holds the text as it is, the whole history walked, newest first; before them the commit whose
  sha starts with the text, where it is four hex digits or more that git's `rev-parse
  <text>^{commit}` reads as one commit, and that commit is of the history of `from`
  (`merge-base --is-ancestor`), as Tower's search by a hash finds one commit alone. The page of
  them is written by `git log --no-walk=unsorted` with the fields of a page of the history, in
  that order, and marked pushed as a page is. Each page walks the history again; the count is
  that of the list.
- **A file's history** is a `Git.Log` with `file` (`Search.read` of `src/exec/history.zig`):
  `git log -z --follow --format="commit %H" --name-only from -- <path>` lists the commits of the
  history of `from` that changed the file, newest first, its renames followed, each with the path
  the file has in it, which `HistoryResult.paths` carries beside the page; a merge git lists with
  no path has that of the commit before it. With `search` too, the commits of it the grep of a
  search lists are kept in their order, the one a sha's prefix names first where the file's
  history has it. The page is written as a search's is.
- **One person's commits** are a `Git.Log` with `author`, an e-mail address (`Search.read` of
  `src/exec/history.zig`): `git rev-list --regexp-ignore-case --fixed-strings --author=<<email>>`
  lists the shas of the commits of the history of `from` whose author has it, the address in its
  angle brackets matching it whole and no longer one, newest first. With `search` or `file`
  too, the commits those find are kept in their order where the author's list has them. The page
  is written as a search's is.
- **git's config** is the person's, but for the keys that change what a command the executors
  read prints (`test/user_config_test.zig`). Every command runs with `Git.fixed` of
  `src/exec/git.zig`, which hands git config through `GIT_CONFIG_COUNT`, as a `-c` would, over
  every file of git's config; a `-c` of the command itself sets a key over it:
  - fixed: `diff.suppressBlankEmpty=false`, so a blank line of context is a space as any other;
    `log.showRoot=true`, so `git show` of the first commit has its patch; `log.showSignature=false`,
    so no check of a signature comes before a commit; `i18n.logOutputEncoding=UTF-8`, so a message
    is read in the encoding git stores it in.
  - Git LFS's filters, `filter.lfs.clean`, `filter.lfs.smudge`, `filter.lfs.process` and
    `filter.lfs.required`, as `git lfs install` writes them, where `git-lfs` is on the search path
    as the executors start and a `git config --get filter.lfs.process` in no repository reads
    none (`Git.handLfsFilters`): a repository that stores files with Git LFS works with no
    `git lfs install`, and GitDesk writes them into no config
    ([ADR 0301](adr/0301-git-lfs-is-shipped-with-the-app.md)).
  - read around, by the arguments of the commands: colour (`color.ui`, `color.diff` and the
    others), by `--no-color` on `log`, `diff` and `show`, where the formats for programs carry
    none; the names of a patch (`diff.noprefix`, `diff.mnemonicPrefix`, `diff.srcPrefix`,
    `diff.dstPrefix`, `core.quotePath`), which the parser doesn't read, where every list of paths
    is `-z`; `diff.external`, by `--no-ext-diff` on every patch; `diff.renames`, by
    `--no-renames` on every list of files, where a patch of one path has no other path to pair
    it with as a rename; `diff.context`, by `-U`;
    `diff.relative`, as every command runs at the top of its working tree; `status.*`, by
    `--porcelain=v2 -z --branch --show-stash --no-renames --untracked-files=all`; `log.date`, by
    `--date=raw`; `grep.patternType`, `grep.lineNumber`, `grep.column` and `color.grep`, by
    `--no-color -E -c -z` and `-L`; `log.decorate` and `log.excludeDecoration`, by `--decorate=full` and
    `--decorate-refs=refs/tags/`, the tags being all `%D` is read for; `log.abbrevCommit` and
    `format.pretty`, by a `--format` of full shas; `commit.cleanup`, by `--cleanup=whitespace`
    on a commit, so a line of its message that starts with `#` is kept, as a squash keeps it
    ([decisions](decisions.md)); `sequence.editor`, by `GIT_SEQUENCE_EDITOR=true` among the
    variables every command runs with, which a reorder and a squash set to their own, so a pull
    under `pull.rebase=interactive` runs no editor.
  - the person's: what changes how a diff looks and not how it reads, `diff.algorithm`,
    `diff.indentHeuristic`, `diff.interHunkContext` and `diff.orderFile`, and how a commit is
    written, `i18n.commitEncoding`.
- **A diff** is of a file of the working tree, of the stash or of the selected commits, and
  holds its hunks. The diff of the selected commits without a file holds no hunks but the files
  they change, in git's order, a renamed file as a deleted and a new one: one commit against its
  first parent, the first commit of a repository against nothing, and several from before the
  oldest to the newest. The diff of a file of one commit is against its first parent too, a
  merge commit's as well, so a file a merge brought has the lines it brought
  ([ADR 0146](adr/index.md#0146)).
  A file of the working tree that the index or the last commit has is diffed against the last
  commit, one removed from the index as well (`git rm`, the old path of a `git mv`,
  `git rm --cached`), which shows as deleted; one git tracks in neither is diffed against
  nothing with `git diff --no-index`, whose exit code 1 says it differs where git said nothing on
  stderr. A link git doesn't track shows its target as git shows a link's, one to a folder too,
  as a line without a line end; a folder the status names, a repository of its own, has no diff,
  and fails with words that say so. A file whose type changed, a file that became a link or the
  other way round, is one diff, of the lines the old one had removed and the new one's added.
  A line that is not UTF-8 has U+FFFD for the bytes that are not, and the diff says so
  (`LoadedDiff.notUtf8`): no line of it can be picked
  ([ADR 0150](adr/index.md#0150)).
  A request that hides white space (`DiffRequest.hideWhitespace`) has each patch read with
  `-w`, the one with a line more of context too: a line whose white space alone changed is a
  line of context, as the new file has it, and a file that changes nothing else is left out of
  the patch, which the diff says (`LoadedDiff.onlyWhitespace`) where the same patch showing white
  space names it; an empty new file is named in either. The files of commits are listed as they
  are
  ([decisions](decisions.md), "Hide Whitespace").
  A file the patch says is binary whose extension is that of an image GitHub Desktop shows
  (`images.formatOf`) has the content `image`: its old version is read by the blob its `index`
  line names, its new one from the working tree in a diff of a change, else by its blob, each
  whole, a side without a blob none. Each is handed over as its bytes in base64, which a text of
  the C ABI holds, with how many bytes it has, a key hashed of them, and its width and height
  where its header gives them (`LoadedDiff.oldImage`, `newImage`); a log keeps none of the base64
  (`Image.logged`). A version longer than `diff_cap` makes the diff `tooLong`, and one with
  neither version, such as of a file the working tree lost meanwhile, is a binary's
  ([decisions](decisions.md)).
  A patch of one hunk whose old lines and new lines, each side that has any, are a whole pointer
  of Git LFS, its version line first and a `size`, has the content `lfs` and no hunks: the sizes
  of the files the pointers stand for are `LoadedDiff.lfsSizes` (`patch.lfsSizes`).
  The lines of a diff of one file carry their colours, `DiffLine.syntax`, spans of a
  `SyntaxScope` each (`diff_syntax.zig`,
  [ADR 0288](adr/0288-the-diff-is-coloured-by-its-language.md)): every patch is read with
  `--full-index`, and after it the old file is read by the blob its `index` line names, the new
  one by its blob, or from the working tree in a diff of a change, each up to 64 MiB
  (`syntax_limit`, against a file of any size) without the line that limit cuts, with
  `git cat-file blob`, which is ended once it printed that much (`Run.head`), and validated as
  UTF-8 whole. Both are tokenised at once, the old on a task of the job's own, each through the
  runs of lines its hunks show, in their order, by the grammar of the file's language
  (`Shared.languages`, kept while the app runs), for 150 ms at most in all (`syntax_budget`,
  `Shared.syntax_budget`), the compiling of the grammar's regexes left out. A run whose first
  line lies within a thousand lines (`sync_reach`) of where the tokeniser is, the file's first
  line to begin with, is tokenised on from there; one further is tokenised anew, with no rule
  left open (`Lines.restart`), from 200 lines above it (`sync_lines`), at the first blank line
  among them where there is one, as Vim's `syntax sync minlines` does. A run that starts inside a
  comment or a string opened further above has the colours of code until it ends
  ([decisions](decisions.md)). The lines between are found in one pass over the text. A removed
  line takes the old file's spans, an added line the new file's, and a line of context the old
  file's, or the new one's where the diff only adds or hides white space, as GitHub Desktop picks
  them (`getLineFilters`), and only where its text is that line of the file. A side that is no
  file, no regular file, of a language not known, or not UTF-8, a diff with a line that is not
  UTF-8, a line past 64 MiB and a run the time didn't reach have none; a side that can't be read
  or that the tokeniser gives up on fails nothing.

## Failures

- **A failure of git** is the error `Git.Failed` with what git printed as its cause. A push or a
  publish the remote refuses as it has commits the push lacks, which a fetch ends, is
  `Git.PushRejected`, which opens `PushRejectedDialog`
  ([ADR 0109](adr/index.md#0109)): a ref `git push --porcelain` says is `[rejected]` for
  `fetch first`, `non-fast-forward` or, by force, `stale info`. Any other refusal, a hook's or a
  protected branch's (`[remote rejected]`) or a tag the remote has on another commit
  (`already exists`), is `Remote.Failed`, whose cause adds git's line of each ref refused, as
  GitHub Desktop shows such a refusal in its error dialog ([decisions](decisions.md)).
- **A write of the saved state the disk refuses** fails as an error no executor expected fails
  (below), `Internal`, with words for its cause: the file, and why, such as
  "…/state.json can't be written, as GitDesk may not write in its folder" or "the disk is full"
  (`store.whyNotWritten`); a file that can't be read fails the start as `Git.Failed`.
- **A file or a folder the disk or the system refuses** otherwise fails as `Git.Failed`, and its
  cause names the file or folder and says why in words, never by the name of the error:
  "notes.md can't be written, as GitDesk may not write there", ".gitignore can't be read, as
  GitDesk may not read it", "the folder … can't be created, as the disk is full", "the patch
  can't be written to …/GITDESK_PATCH, as the disk is read-only", "git could not be started in
  …, as …", "… can't be watched, as …". The reasons are one function's (`disk.why` in
  `src/exec/disk.zig`), which the saved state's share where they are the same; an error of
  memory or a cancel is returned as it is.
- **An error no executor expected,** one of memory among them, fails as `Internal` with words for
  its cause, never the name of the error: "GitDesk ran out of memory", "too many files are open",
  else "GitDesk met an error it didn't expect" (`disk.unexpected`, which `Executors.run` and the
  watcher ask). A cancel is returned as it is, which the host fails as `Cancelled`.
- **A failure whose cause lasts** is an error of its own, which an executor finds by what is there
  after the command failed, never by git's words, where the failure becomes an error
  (`Work.failureOf` in `src/exec/work.zig`,
  [ADR 0165](adr/index.md#0165)):
  - `Git.Missing`: the program the settings name can't be started; the executor looks for it once
    a start of it failed, a file that runs.
  - `Repository.Missing`: the folder of the working tree the command ran in is not there, or holds
    no repository: no `.git`, or a `.git` file that names a git folder that is not there.
  - `Remote.Failed`: a command that talks to a remote failed, known by the command: a fetch, a
    push other than one the remote refuses for its commits (`Git.PushRejected`), a clone, a
    deletion of a branch of the remote, and the fetch of a pull, which the executor runs apart from its merge
    (`git fetch`, then `git merge FETCH_HEAD`, or a rebase where `branch.<name>.rebase`, else
    `pull.rebase`, asks for one, as the status says in `pullRebases`), and the update of the
    submodules a clone (`--recurse-submodules`), a pull and a checkout of a branch or a commit
    run after it, which may fetch their commits (`src/exec/submodules.zig`,
    [decisions](decisions.md)). A
    branch without a commit to push and a folder to clone into that holds something are refused
    before git is asked, with `Git.Failed`.
  - `Repository.Locked`: a command git ran failed, and the git folder of the working tree, a linked
    worktree's own, holds `index.lock`.
  - `Lfs.Missing`: a command git ran failed, a clone's too, or a diff git ended with 0, no patch
    and words on stderr, in a working tree whose top `.gitattributes` stores files with Git LFS
    (`filter=lfs`), and no folder of the search path git runs with holds `git-lfs`, which git
    starts as their filter and Git LFS's hooks start (`lfs_patterns.missingIn`); and `git lfs
    track` asked for where none does. It comes before `Remote.Failed` and `Repository.Locked`:
    a clone stops at the checkout of such files, and a push at Git LFS's hook.

  `step` words each, from the error, the request of the effect and the model (`lastingFailure` in
  `src/app/texts/calls.zig`): what is wrong, what ends it, and that the same happens until then, and what
  git said after it. `Remote.Failed` says which command failed and nothing of why, which is git's
  to say: "Fetching from the remote origin failed. Git said: …", for a fetch and a pull's fetch;
  "Pushing feature to the remote origin failed." for a push of any kind; "Cloning the remote at
  https://example.com/ada/engine.git failed."; "Deleting feature on its remote failed."; and "…
  failed, and git said nothing of why." where git said nothing. It names the remote of the branch
  the model shows, where the call is of it, the URL of a clone, or else "the remote";
  `Repository.Missing` and `Repository.Locked` name the working tree. Each is shown where `Git.Failed` is: in the error
  dialog, as a notice, on `StartErrorView` at the start. A full disk stays `Git.Failed`: nothing
  but git's words tells it from another failure. Whatever else failed is `Git.Failed`.
- **A failure of the platform** is one of four errors without data, which a shell fails an
  effect with, and its cause is what the platform said, as the platform words it, or nothing
  ([ADR 0065](adr/index.md#0065)).
  `step` fails the operation with the same error, and words the cause from the error, the
  effect and its request (`shellFailure` in `src/app/texts/calls.zig`), with what the platform said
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
    ([ADR 0207](adr/index.md#0207)).

  What couldn't be done is "open *path*", "show *path*" (in the file manager), "open *path* in an
  editor", "in a terminal", "in *program*" where the request names one the model knows, or "with
  another program", "open *address*", "open git's config file" (with "in *program*" likewise),
  "copy to the clipboard", and "do this" for a command of git the shell is handed. The error
  goes its route like any other: to the error dialog, or for a concurrent call to a notice. The app
  core keeps which call failed, its task and its error (`App.Failure`); the view model's
  notice carries the text alone. Only
  `Git.Failed` is read as more: a status read after it that has conflicts makes it
  `Git.MergeConflict`. A repository whose status fails at the start with `Git.Failed`,
  `Repository.Missing` or `Repository.Locked` is skipped, as one that is gone. A
  command that fails with one of the three is followed by the status read as after any other,
  where the operation reads one.

## Commits and conflicts

- **A commit** holds the files and the lines its request names and nothing else: the app core
  asks for the index to be set back to the last commit, the files included whole to be added to
  it, and the patch of the lines of those included in part to be applied to it
  ([ADR 0113](adr/index.md#0113)).
  `Git.Apply` writes the patch to `GITDESK_PATCH` in the git folder, adds a file git doesn't
  track as one it is to track, runs `git apply --cached` and deletes the patch; git applies all
  of it or nothing, and refuses lines a file no longer has. A command of a commit that fails is
  followed by `Git.ResetIndex`, so GitDesk leaves nothing in the index between its calls. While
  the status names an operation, the index holds its result and is kept: the app core asks for
  no `Git.ResetIndex`, and includes files whole. No commit is offered while a file is
  conflicted, and a commit that starts, or goes on, once the model knows of one fails before
  git is asked ([ADR 0107](adr/index.md#0107)).
- **Conflicts.** A revert that stops at a conflict fails with what git said, and a stash pop that
  does fails once the stash is dropped (below); the status after them has the conflicted files,
  each with what each side did to it,
  `modified`, `added` or `deleted`, by the two letters of its unmerged entry: `head`, what HEAD
  holds, git's ours, and `incoming`, what the operation brings in, git's theirs, in a rebase too.
  A side that has
  no version of the file deleted it: `DU`, `UD` and `DD` name deletions, and where one side
  added the file (`AU`, `UA`), as after a rename on that side, the other has no version of it
  ([ADR 0167](adr/index.md#0167),
  [ADR 0246](adr/0246-the-sides-of-a-conflict-are-named-as-github-desktop-names-them.md)).
  Resolving a file checks out its side, `--ours` for `head` and `--theirs` for `incoming`, and
  adds it, or removes it with `git rm` where the side taken has no version of it. Undoing that
  puts back the stages git holds of it with
  `git update-index --unresolve`, whatever the kind of conflict, and where both sides have the
  file writes it again with its markers with `git checkout -m`; where a side deleted it, the file
  stays as the resolution left it. A git older than 2.43 can't make the conflict of a removed
  file again, and fails with its words. Of a file git holds no conflict of, git succeeds and says
  nothing: the undo reads the stages after it, and fails with words of its own
  ([ADR 0173](adr/index.md#0173)).
  `Git.Continue` and
  `Git.Abort` find the operation git keeps, as the status does, and run its command with
  `--continue` or `--abort`. `Git.Continue` first adds each conflicted file whose markers were all
  edited out, as GitHub Desktop's continue stages it ([decisions](decisions.md)): it lists the
  files both sides have with `git ls-files --unmerged -z`, counts their markers as the status does,
  and adds those with none with `git add`; one with a marker left, or none to count, stays
  conflicted, and git refuses to go on. A cherry-pick or a revert whose commit brings nothing once resolved
  is continued with `--skip`: that commit is left out
  ([ADR 0092](adr/index.md#0092)). A squash merge
  is continued with `git commit --no-edit`, and given up with `git reset --merge`. Without an
  operation, `Git.Abort` and `Git.Continue` fail and run nothing: the conflicts a command left
  that is over are resolved, and have nothing to abort
  ([ADR 0248](adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md)).
  A `git am` is continued and given up with `git am`. It and a rebase that applies patches are
  not skipped by continuing: where the patch they stopped
  at is not applied, `Git.Continue` fails and runs nothing. `Git.Skip` leaves that patch out
  with `git am --skip` or `git rebase --skip`, once it asked right before whether the index
  holds what HEAD has, and fails without running anything where it doesn't, since a skip sets
  the index back and would drop what was added
  ([ADR 0177](adr/index.md#0177),
  [ADR 0181](adr/index.md#0181)).
  A continue or a skip that goes past its step and stops at the next one, conflicted or not
  applied, has done what it was asked, though git exits non-zero: `Git.Continue` and `Git.Skip`
  read the place of what waits before their command, and again after one that fails, and return
  where it moved on. The place is `rebase-apply/next` for a `git am` and a rebase that applies
  patches, `rebase-merge/msgnum` for a rebase by the sequencer, and the commit `CHERRY_PICK_HEAD`
  or `REVERT_HEAD` names for a cherry-pick or a revert, none while commits are left with none
  picked, after one committed by hand or a hard reset; a merge and a squash merge have none. A
  place of none is before any commit picked: a continue that leaves a commit picked is past it.
  git's sequencer picks a commit that applies cleanly without `pre-commit` and `commit-msg`,
  and stops where `prepare-commit-msg` refuses it, with its changes added: a cherry-pick names
  that commit by `CHERRY_PICK_HEAD`, and a continue that stops there is past its step; a
  revert writes no `REVERT_HEAD`, its place reads as none, and the continue fails with git's
  words (`test/exec_test.zig`). Where the place is the same, as at a
  hook or a lock that refuses the step itself, the command fails with git's words. After either,
  the route `Stopped.Route` keeps the conflicts dialog with the next stop where a file is
  conflicted or a patch is not applied (`stoppedAtConflict`), and goes home otherwise
  ([ADR 0187](adr/index.md#0187)).
  The conflicts dialog offers to continue only while an operation other than `conflictsLeft`
  waits with no conflicted file, at an `edit` step of a rebase once no file git tracks is
  changed (`repo.hasTrackedChanges`, set while the status has a change whose kind is not
  `untracked`: git goes on over an untracked file and keeps it untracked,
  [ADR 0185](adr/index.md#0185)), and at a
  `git am` or a rebase that applies patches once its patch is applied. While
  it doesn't, the condition `canContinue`
  says why by a reason, `ContinueWithheld`: nothing waits, the conflicts a command left, files
  still conflicted, changes at an `edit` stop, or a patch not applied; the event lists
  continuing as withheld for it, and the app core's `whyNot` words it
  ([ADR 0178](adr/index.md#0178)).
  While the patch is not applied, the dialog is titled "Patch Not Applied", has no rows, and
  offers `operation.skip`, `Op.SkipPatch`, by its button "Skip Patch"; for a rebase, whose patch
  is a commit of the branch, "Commit Not Applied" and "Skip Commit". It offers to abort while
  the status names an operation other than `conflictsLeft` (`canAbort`,
  [ADR 0248](adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md)).

## Branches, merges, rebases and reordering

- **Branches.** A branch is made with `git branch` and not checked out; the app core asks for
  the switch after it. A switch, to a branch or to a commit without one, brings the changes of
  the working tree along. Where git refuses a switch to a branch over a change it would
  overwrite, the executor of `Git.Switch` stashes the changes for the branch switched to, runs
  the switch again and pops that stash there by its commit, as GitHub Desktop's
  `checkoutAndBringChanges` does: the stash of neither branch is touched, a pop that conflicts
  drops the stash and fails on the branch switched to, and a switch that fails again restores
  the stash on the branch left. It tells that refusal from any other failure by what git prints
  for programs: a change of the working tree, `git status --porcelain -z`, at a path that
  differs between HEAD and the branch, `git diff --name-only -z`, or in its way. A renamed branch leaves its
  upstream: under its new name it is unpublished, and the remote keeps the old one. It takes its
  stash along: the stash's commit is made again with `git commit-tree` and a message of the new
  name, stored with `git stash store`, and the old entry dropped, as GitHub Desktop's
  `moveStashEntry` does (ADR 0247). A branch deleted leaves its stash on git's stack. Deleting a
  branch deletes it merged or not; the current branch is left for the default branch first, and
  the default branch is not deleted. Asked to, it deletes the branch of the remote its upstream
  names first, if the last fetch saw it there, so a remote that refuses leaves the local branch
  as it was.
- **Merging, rebasing and cherry-picking.** A merge fast-forwards when it can and else makes a
  merge commit with git's message. Squashing commits the changes of the branch as one commit
  with git's message, and commits nothing if they are in already; one that stops at a conflict
  waits as a merge until it is committed
  ([ADR 0100](adr/index.md#0100)). A rebase is
  refused while the working tree has changes. A cherry-pick switches to its branch first and
  picks the commits oldest first, in the order of the history, whatever order the request
  names them in; once the commit that stopped is committed by hand, the commits left wait to be
  continued, and giving up keeps the commits made
  ([ADR 0091](adr/index.md#0091)).
  Each stops at a conflict as a revert does, and the status names it.
  Resetting to a commit keeps the changes in the working tree.
- **Comparing** lists, newest first, the commits the current branch has that the other hasn't,
  and those the other has that it hasn't, each read as the history reads a commit
  (`git log --left-right` in the history's format, and `git rev-list` of the range without the
  remotes' branches for those no remote has, with arguments that don't grow with the commits);
  a branch without a commit has none of its own
  ([ADR 0116](adr/index.md#0116)). The app core
  asks for the comparison again after the status of every call that can change the commits of a
  branch, a commit, a pull, a reset or a refresh among them, while one is asked for
  ([ADR 0149](adr/index.md#0149)).
- **Reordering and squashing** are an interactive rebase whose steps GitDesk writes and hands to
  git through its sequence editor
  ([ADR 0090](adr/index.md#0090)).
  The place of a move is named by the commit above it: the commits move to right before it,
  which is then the child of the newest of them, or to the newest end, which names none, and
  keep their order in the history. Every place has a commit loaded to name, the place under the
  last row loaded and under the first commit too. The rebase starts at the parent of the oldest
  commit named, so under a last row that has a parent only commits loaded are written again,
  and under the first commit it is a rebase from the root. A squash keeps the commit squashed
  into in its place, with the message of its request: git's editor of the message is a shell
  function, as the sequence editor is, that writes the message from a variable of the command's
  environment over git's, and `commit.cleanup=whitespace` keeps its lines that start with `#`,
  as a commit with `-m` does; no program of GitDesk's runs. A squash that stops at a conflict
  takes git's message, that of the commit squashed into and then the others', once it
  continues, since `Git.Continue` runs git's editor as `true`. Either is refused over changes of the
  working tree and across a merge, and a conflict waits as a rebase. The history says which
  commit is a merge, and the app core sends neither across a merge it has loaded, the commit a
  drop names being written again too, nor with commits dropped next to or onto themselves,
  which is no action
  ([ADR 0108](adr/index.md#0108)). GitHub Desktop names the place so (docs/decisions.md).
- **Moving commits by the keyboard.** "Reorder Commit" of a commit's menu, `commit.reorder`,
  starts a move in the history (`Op.BeginReorder`), and opens no view: of the commit of the menu,
  or of the commits selected where it is one of them and each can be written again, as a drag
  takes them; the item counts them ("Reorder 3 Commits…"). The app core holds which commits are
  moved and the place they would go, the row of the loaded commits it is just over or the place
  under the last, and the history's model says both, `HistoryModel.moving`, with the place as a
  drop into the list has it, by the commit of the row above, and the hint's words ("Moving: Fix
  it"), which name no key. The place starts just over the newest commit moved, and `reorder.up`
  and `reorder.down` (`Op.MoveReorderPlace`) take it one row towards the newest commit or the
  oldest, under the loaded commits that can be written again, down to the place under the oldest
  of them: at an end, the state's `history.placeUp` or `history.placeDown` is false and the
  action is not offered. `reorder.drop` leads where a drag's drop into the list leads
  (`Drop.Route`): where the place is just over or under a commit moved
  (`history.placeByMoved`), nothing moves
  (`Op.StopReorder`), else `Reorder.Route`, as a drag's: `Op.ReorderCommits`, whose request the
  app core makes from the move, or over changes the question below; `reorder.cancel` ends it.
  A move ends with what would make it stale: commits loaded that are
  not those it started with or more after them, another branch or working tree open, a
  comparison shown, or a reorder that starts. While one goes on (`history.moving`), the history
  offers neither `commit.drag` nor a commit's menu, and `commit.reorder` is not offered in a
  comparison, whose list is not the history the place moves in
  ([ADR 0184](adr/index.md#0184)).

## Stashes, worktrees, tags and discarding

- **A rewrite over changes stashes them first, and so does a pull that rebases.** Where the
  working tree has a change on a branch with a commit (`changesOnBranch`), a rebase, a reorder
  and a squash ask before they run, in `StashBeforeRebaseDialog`, a `ConfirmModel` worded by
  what was asked ("Stash Changes and Rebase", "… and Reorder", "… and Squash", "… and Pull").
  `Rebase.Route` leads to it, and so does the comparison's button where its strategy is `rebase`
  (`CompareMerge.Route`, reading `history.mergeStrategy`), a drop into the list or onto a
  commit, by a drag or by the keyboard (`Reorder.Route`, `Squash.Route`), each after the warning
  of a force push where the upstream holds a commit the rewrite writes again
  (`ConfirmRebaseForcePushDialog`, `src/app/upstream.zig`: `repo.rebaseRewritesUpstream`,
  `history.compareRebaseRewritesUpstream`, `history.moveRewritesUpstream`, and the projections
  `commitsRewriteUpstream` and `dropRewritesUpstream` of a drag's commits and drop), whose
  submit turns Settings › Prompts › Force pushing off where its box is ticked
  (`Op.BeginRewrite`, whose one step is `State.PromptOff`), then puts the question in the
  warning's place, with what the warning was opened for (`RewriteConfirmed.Route`); and a pull,
  from the menu or the remote's button, where the status says it rebases (`Pull.Route`,
  `pullRebasesOverChanges`): `Status.pullRebases` is read with the remotes of the branches from
  git's config, `branch.<name>.rebase`, else `pull.rebase`, and is false where
  `rebase.autoStash` has git stash the changes itself. The question comes before the pull, as
  before a rewrite, where GitHub Desktop offers the stash once git refused the pull
  ([decisions](decisions.md)). A pull that merges asks once it fetched, before it merges: the
  executor of `Git.Pull` reads what the merge of `FETCH_HEAD` would write
  (`branches.inTheWayOfMerge`: the files `git diff --name-only HEAD...FETCH_HEAD` names, or each
  file of it on a branch with no commit) against `git status --porcelain`, and
  where a changed or untracked file is at such a path, where it writes a folder or in a folder
  where it writes a file, or, for a merge that writes a commit, a change is in the index, it runs
  no merge and ends with them (`RemoteEnd.inTheWay`). `Op.Pull` then reads the status and fails
  with `Pull.ChangesInTheWay`, whose quiet route (`PullInTheWay.Route`) opens the dialog for
  `StashFor.pullMerge`, which names the files in the way, as the model keeps them
  (`in_the_way`); git's refusal is never shown, and a pull nothing is in the way of asks
  nothing. A revert git refused asks the same: where `git revert` or `git cherry-pick` fails, HEAD
  did not move, the index is not locked (which git refuses for first, and which fails as
  `Repository.Locked`), and changes are in the way of the commits (`branches.inTheWayOfPicks`: the files
  `git diff-tree` names of each, against `git status --porcelain`, and any change in the index,
  as each writes a commit), the executor forgets the list of the commits left (`--quit`) and ends
  with them (`PickEnd.inTheWay`). `Op.RevertCommit` fails with `Revert.ChangesInTheWay`, whose
  quiet route (`RevertInTheWay.Route`) opens the dialog for `StashFor.revert` with the commit, and
  its submit runs `Op.StashAndRevert`; a cherry-pick, and a revert refused again once stashed,
  fail as `Git.Failed` with the app's sentence, "The revert would overwrite your changes to
  app.js. Commit or stash them first." (`texts.inTheWay`). The dialog's params
  hold what it was opened for, `StashFor`, and the drag's commits and drop; where the branch has
  a stash, its submit asks first in `ConfirmOverwriteStashDialog`, as Stash All Changes and a
  switch that leaves the changes do (`StashAll.Route`, `Checkout.Route`, `SwitchBranch.Route`),
  whose params carry the same, and whose submit leads by them (`OverwriteStash.Route`) as the
  question's does. Asked from this question or from the Switch Branch dialog, it opens over that
  dialog, as GitHub Desktop's stack of popups has it; done, the call closes both, and the
  conflicts a rewrite stopped at show in place of both (`StashConflict.Route`) (ADR 0247). Its
  submit leads by
  them (`StashBeforeRebase.Route`) to `Op.StashAndRebase`, `Op.StashAndReorder`,
  `Op.StashAndSquash`, `Op.StashAndEditMessage`, `Op.StashAndAutosquash` or `Op.StashAndPull`, which
  stash as a switch does (`Git.StashPush`), run
  the command of the operation they stand for with its request and its errors, and restore the
  changes (`Git.StashPop`). A rebase's base is the one of the rebase dialog under the question,
  or the compared branch; a reorder's commits are the drag's, or those moved by the keyboard.
  `Op.StashAndPull` blocks the window while the changes are stashed, where `Op.Pull` runs
  beside it; git may ask it for credentials, over the question, and the remote's button says
  "Pulling origin" while it runs. The pop
  runs only where `Git.StashPush` made a stash (`Kept.stashed`). A command that stops at a conflict ends
  the commands: the stash stays on git's stack, and the user restores it from the stash view
  once the rebase is done; GitDesk restores no stash by itself later. One that fails without
  stopping, is cancelled, or whose question of git's is given up (`Git.GiveUp` ends no
  command, `Kept.taken`), or a refusal between the push and it, leaves nothing waiting: the
  status is read,
  the stash is restored, and the status is read again, and the call fails with the command's
  error, whose cause has the pop's words too where the pop fails as well
  ([ADR 0218](adr/index.md#0218)).
  A restore that conflicts ends the call with `Git.MergeConflict`, the conflicts left and the
  stash dropped, as every pop that conflicts drops it (below): every dialog closes, and the
  changes show the conflicts with their banner (`restoreConflicted`); where the command had
  failed, the window's notice says why
  ([ADR 0248](adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md)). A switch
  that fails and whose restore conflicts ends the same way. Cancelling goes back to what
  asked, and ends a move by the
  keyboard; cancelling the question of a pull that merges leaves what its fetch brought. A pull
  that stashed first and finds a change in the way all the same, as one made from outside
  between the two, restores the stash and fails with `Git.Failed`, which names the files. A
  cherry-pick doesn't ask; the setting of a switch of branches is not read
  ([ADR 0210](adr/index.md#0210)).
- **Worktrees.** A worktree is added with a branch checked out, which git makes from a remote's
  branch of that name if only a remote has it, and refuses one another worktree has checked out.
  Removing one deletes its folder with any changes in it; the main worktree and the one that is
  open are not removed. A worktree opens in place of the repository's folder: the app core makes
  it the working tree the calls act on, as a switch of repositories does, and saves it with the
  repository ([ADR 0115](adr/index.md#0115)).
- **The stash and tags.** A stash is of the branch it was made on, as GitHub Desktop marks it:
  `Git.StashPush` runs `git stash push --include-untracked -m '!!GitHub_Desktop<branch>'`, and
  an entry of git's stack is a branch's where its message ends with that marker; one without it,
  made in a terminal, is no branch's, and GitDesk neither shows, restores nor drops it. The
  branch's stash is its newest entry, listed with `git log -g refs/stash` by its place, its commit
  and its message (`src/exec/stash_entries.zig`). Stashing takes every change, untracked files too, and
  leaves ignored ones; a detached HEAD stashes nothing, and the push fails before git is asked.
  Once the new stash is made, the branch's older one is dropped: a branch has one. Restoring and
  dropping find the branch's entry and pop or drop it by its place, `refs/stash@{<n>}`; without
  one they fail and run nothing
  ([ADR 0247](adr/0247-a-stash-is-of-the-branch-it-was-made-on-as-github-desktop-marks-it.md)).
  A pop that fails leaves the entry on git's stack. Where it exits with 1 and says nothing on
  stderr, git applied the stash with conflicts, and the entry is then dropped by its place, as
  GitHub Desktop's `popStashEntry` drops it; the pop fails still, with words of GitDesk's own,
  and the conflicts are left. A pop git refuses, or whose untracked files are in the way, says
  why on stderr, and the stash stays (`test/exec_test.zig`, "git keeps a stash whose pop stops
  at a conflict, says so on stdout alone, and drops it by place").
  `Git.StashPush` says
  whether it made a stash (`Stashed`): `refs/stash`, read with `git rev-parse --verify --quiet`
  before and after the push, is there after and not before, or names another commit; a stash
  another git pushes between the two reads is taken for its own. A switch that stashed the
  changes and then fails restores them (`Op.StashAndCheckout`), as a rewrite does
  ([ADR 0218](adr/index.md#0218)). A tag is annotated,
  with an empty message, so a push takes it along; deleting a tag deletes it here, not on the
  remote. A push runs `git push --follow-tags`, which takes the annotated tags of the pushed
  commits, and names the tags made in GitDesk that wait for it after the branch, as
  `refs/tags/<name>`, which go whatever their kind and their commit; one the repository lacks
  fails the push as one of the remote
  ([ADR 0253](adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md)).
- **Discarding** throws the changes away for good; nothing is moved to the trash. A file the
  last commit has is restored from it, and a new one deleted, as the status the model holds
  says. A submodule restored, or every one where all changes go, checks out the commit
  recorded, its own changes thrown away, with `git submodule update --recursive --force`, as
  GitHub Desktop does ([decisions](decisions.md)). Lines and a hunk are a patch of the diff
  shown that `Git.Apply` takes back out of the working tree with `git apply --reverse`, leaving
  the index; rows that hold every changed line of a file discard the file (ADR 0113).

## Stopping, progress and what git asks

- **Told to stop**, by a cancel, the close of its call's window or a quit, and as it starts
  where its call asked for it while it stops
  ([ADR 0237](adr/0237-a-call-of-a-window-that-closes-hears-how-its-effect-ended.md)), an
  executor kills the git of an effect that only reads or talks to a remote, a sync of the issues
  among them, whose library writes each change of its refs in one transaction, and runs one that
  writes the repository, the saved state or a file to
  its end, shielded from the cancel of its task (`Io.swapCancelProtection`), so that a merge, a
  rebase, a cherry-pick, a revert, a reset, a commit, a stash, a checkout or a rewrite of the
  history never stops halfway (`executors.stoppingOf`,
  [ADR 0200](adr/index.md#0200)). A pull
  kills its fetch, stops between the fetch and the merge, leaving what a fetch leaves, and runs
  its merge or rebase to its end once git begins it. Git runs in a process group of its own, on
  every platform but Windows, and a kill sends `SIGTERM` to the group: what git waits for, a hook
  or the program that serves a fetch, ends with it. A command that ended leaves its group as it is.
- **The remote effects** run git with `--progress`, report the phase and the percentage it
  prints, and kill git when their call is cancelled. Fetching, pulling and pushing use the remote
  the branch's config names, else `origin`, else the first there is (ADR 0148). A push names
  both sides by their full refs: a branch whose upstream is on that remote goes to the
  upstream's branch, whatever its name, by force with `--force-with-lease` where asked; one
  without goes to its own name with `--set-upstream`, whatever was asked, as GitHub Desktop
  pushes ([decisions](decisions.md)). A clone makes
  its folder and the folders on the way to it; one that fails or is cancelled leaves the folder
  as it was: missing, or empty. Setting
  the remote's URL sets that of `origin`, and adds `origin` where there is none; removing it
  removes `origin`, with the branches git keeps of it.
- **git asks through the askpass helper**
  ([ADR 0252](adr/0252-git-asks-for-credentials-in-a-dialog.md), `src/exec/askpass.zig`),
  where the settings name one (`CoreSettings.askpass`, §6). A clone, a fetch, a pull, a push, a
  sync of the issues and a deletion of a branch on its remote whose request says its call can ask (`mayAsk`, which the
  app core sets) run with `GIT_ASKPASS` and `SSH_ASKPASS` naming the helper,
  `SSH_ASKPASS_REQUIRE=force`, and `GIT_TERMINAL_PROMPT=0` as every command; git asks the
  person's credential helpers and SSH agent first, and starts the helper only where none
  answers. Without a helper in the settings, or for a request without `mayAsk`, such as one of a
  task's call, nothing of this is set, git asks nothing, and a command that needs an answer
  fails with git's "terminal prompts disabled".
  - **The helper** (`askpass/askpass.zig`, built as `gitdesk-askpass`) is a program of its own,
    which git or ssh starts with the question as its argument. It reads two variables of its
    environment, `GITDESK_ASKPASS_SOCKET`, the path of the executors' socket, and
    `GITDESK_ASKPASS_NUMBER`, a number of 128 random bits made for the command, sends the number
    and the question, and writes the answer it is handed to its output, or exits with 1 where
    it is refused. It reads nothing else and keeps nothing.
  - **The socket** is a Unix socket the executors listen on from their start, in the temporary
    folder of the settings (`tempDir`), else in the folder of the app's state; a platform or a
    folder where none can be made leaves git asking nothing. A helper whose number names no
    command, or whose command is given up, ended or asks already, is refused.
  - **A command that may ask runs on a task of its own**, kept by the id of its call; the effect
    that started it waits for it, and reports its progress as its own. It ends as the command
    ends: with its result, its failure, or `RemoteEnd.prompt`, the question the helper waits on,
    as a `GitPrompt`: `credentials` with the host and the username the URL names, read from
    git's question; `passphrase` with the path of the key, as much of it as ssh names;
    `host` with the host of the URL the command talks to, and the key's type and fingerprint of
    ssh's second line; `other` with the question's text. git stays waiting on the helper.
  - **`Git.Answer`** hands the answer to the helper of its call's command, and ends as the
    command ends, the next question among the ends. To `credentials` it hands git the username
    and keeps the password for git's second question of the same host, which it answers without
    ending an effect; where git asked for the password alone, it hands that. To `passphrase`
    and `other` it hands the secret, to `host` "yes". The executors overwrite the request's copy
    of the secret and their own once the helper has it. A wrong password ends as `Remote.Failed`
    with git's words; a wrong passphrase ends with the question again, as ssh asks three times.
  - **The answers a fetch, a pull or a push went through with serve the sync of the issues that
    follows in its call,** which asks the same remote the same questions: a username, a password
    or a passphrase asked again in the same words is answered without ending an effect, so the
    person is asked once for the call. They are kept from the end of the command until the next
    command that may ask begins, of any call, its call is given up, or the executors are
    destroyed, and overwritten then. A host trusted is in ssh's known hosts already, and the
    answer to any other question serves once.
  - **`Git.GiveUp`** refuses the question the command waits on, and every one after it, and
    waits until git ended; nothing waits where the call has no command. An answer cancelled
    refuses as a give-up does, and kills git as a cancel of the remote effect does, and the
    effect ends as `Cancelled`. Destroyed, the executors give up every command, end its git and
    the helper with it, and remove the socket.
  - **The app core asks the person** in a dialog of the question's kind, and hands the answer on
    or gives git up ([architecture-operations.md](architecture-operations.md), "git's questions").

## Issues, the repository settings and requests from outside

- **The issues** a repository keeps under `refs/issues/` and its milestones under
  `refs/milestones/`, as `git issue` writes them, are read by git-native-issuez, a package
  `build.zig.zon` names by its URL and hash, whose module `issuez` the executor of `Git.Issues`
  alone imports (`src/exec/issues.zig`,
  [ADR 0286](adr/0286-issues-are-an-area-of-the-window.md)). Its `Repo` runs over `GitProcess`,
  which starts the git of the settings in the working tree of the call's subject with that
  working tree's environment, keeps its `cat-file` open for the read, and kills its git once the
  job is cancelled, whose flag it is handed; the read is killed when told to stop. The library
  reads the settings of git's config (`issue.workflowStates`, `issue.doneStates`), loads every
  issue and milestone, and projects them as its front ends do; the executor answers that in the
  machine's types, `Issues`, and nothing of the library's leaves its file. What opens, loads and
  projects them over a backend of the library, and turns the projection and the milestones into
  `Issues`, is the module `gitdesk_issues` (`src/issues.zig`), of the layer `issue_types`: it
  imports `issuez` and the machine's types and does no IO of its own, and the executor reads
  through it over `GitProcess` as the fake git does over `GitSim`. An issue deleted is
  left out, and the others are in the order `git issue ls` lists them, the newest made first,
  each with its short id as the library shortens it (`issuez.shortId`), which `git issue` takes
  in place of the id, and with its ids on the forges, as the library finds them
  (`issuez.forge_ids`): the mirrors of `.gitissuez`, which the library reads of the work tree
  with no command of git (`repo_config.load`), give each issue a number on each forge its
  `Provider-ID`s name, the default mirror's the number `#40` names; with no such file it has
  none, and its `Provider-ID`s as written. An issue is `open`, or `closed` where it is done:
  closed, or in a state the config counts as done. Its labels and its workflow state are places
  in the lists of the result, the labels by their names and the states in the config's order,
  then those only an issue names; the result says how many the config names
  (`configuredStates`), and where they come from (`WorkflowSource`): `issue.workflowStates` of
  git's config, which overrides `[issue] workflowStates` of `.gitissuez`, which overrides
  git-native-issuez's defaults (`backlog,ready,in-progress,review`). Its rank is its `X-Rank`,
  its place in the order the person gave its column, as `git issue ls --sort rank` orders them:
  those with a key by key, then those without, oldest first; its milestone, its parent and its blockers are ids: the
  milestone its own or its parent's, the parent one that is there and makes no cycle, the
  blockers those that are there. Its comments are those written as text, as the library's front
  end shows each, and not a change of a field or of the state alone. A milestone has how many of
  the issues in it that have no sub-issue are done, and how many there are. How many issues are
  not pushed is what the library's status (`git issue status`) counts against the remote a fetch
  of the current branch uses, which the executor finds as a fetch does: none without a remote. A
  failure of git is `Git.Failed` with what git said, a folder with no repository
  `Repository.Missing`, and what the library refuses `Git.Failed` with its words ("the issues of
  … can't be read: issue data is damaged").
  The writes go through the same library and module, each by whom git's identity names, now, as
  the library reads it (`git var`): `Git.CreateIssue` writes a `NewIssue`, its labels by their
  names, its milestone, parent and blockers by their ids, and answers the id the library gave it
  (`gitdesk_issues.create`, which turns the request into the library's spec, once, for the
  executor and the fake git); `Git.EditIssue` writes an `IssueEdit`, one change of an issue:
  its title, its description, which the library writes only where it was edited as many times
  as the request says (`expect_edits`, each issue read with `Issue.descriptionEdits`) and else
  fails as `Issue.Changed`, the labels and the blockers it gives and takes away, its
  milestone and parent, none for none, a milestone of none not even the parent's, a comment, or
  its state, closed or open again, or closed with the commit HEAD names as its `Fixed-By`
  (`closedByHead`, after a commit whose message closes it; the executor reads HEAD's sha with
  `git rev-parse`, the fake git its own, and HEAD naming none, it is closed with none)
  (`gitdesk_issues.edit`, the library's `Repo.update`), or a move to a column, a workflow state
  or done work, placed right before or after another issue or last there, as
  git-native-issuez's board writes a card dropped: closed where it goes to done work, open again
  in its state where it leaves it, its workflow state where it changes, and its key with those
  of the issues above it that have none, in one batch, all or none (`Repo.reorderBeside` in the
  order of the other issue's column, `Repo.reorder` for the last place). A write runs to its end when told to
  stop. Where git names no one,
  the failure is `Git.Failed` with what git said, as a commit's is; what the library refuses is
  `Git.Failed` with its words ("the milestone is completed; reopen it first").
  `Git.EditWorkflowStates` writes a `WorkflowStatesEdit`, the workflow states in their order and
  the states renamed, as git-native-issuez's terminal UI writes them
  (`gitdesk_issues.editWorkflowStates`): `[issue] workflowStates` of the work tree's `.gitissuez`,
  its comments and order kept, unset where the list is the defaults, and no file made only to
  unset it (`repo_config.issueSettingEdit`, `repo_config.editFile`); then every issue in a state
  renamed, its own or, open and naming none, the first the config named, moves to the new name, in
  one batch, all or none (`Repo.editBatch`). The file is written first, as the library takes a
  state for an issue only where the config names it; where the batch fails after it, the issues
  stay in states only they name, and the same edit again moves them. Before it writes anything it
  refuses, each with an error of its own and why in words: `Issue.WorkflowStateInvalid`, a name
  that is not one (lowercase letters, digits and `-`, a letter first), a rename to a state the
  list doesn't hold, or no state at all; `Issue.WorkflowStateRepeated`, a state named twice, or
  two renames of one state or to one; `Issue.WorkflowStatesOverridden`, git's config sets
  `issue.workflowStates`; `Issue.NoWorkTree`, a bare repository, with no file to write. What it
  refuses and its words are the machine's (`t.WorkflowRefusal`, `t.stateRefusal`), which the
  dialog Edit Columns says of its rows too; a test of `src/issues.zig` holds the machine's check
  of a name and its words to the library's (`isSlug`, `workflow_states_rule`). The fake
  git's working tree holds the `.gitissuez` its library reads and writes, a change of the
  working tree as git's is.
  `Git.SyncIssues` syncs them with the remote a fetch of the request's branch uses, found as a
  fetch finds it, as `git issue sync` does (`gitdesk_issues.sync`, the library's `Sync.sync`): it
  fetches the remote's issues and milestones into the library's own refs, merges what both sides
  changed, and pushes, never by force; an issue the library can't merge by itself is left as it
  is, and counted by the next read (`Issues.unmerged`: those a merge left with changes in
  conflict, and those of the remote it quarantined, unless one kept its own over them). It talks
  to the remote as a fetch does: its `GitProcess` runs git with the environment of the working
  tree, the askpass helper among it where the request says the call may ask, on a task of its
  own as a fetch's command that may ask does, in a session of its own (`no_terminal`), and kills
  git, with what it started, once the job is cancelled, whose flag it is handed. Its progress is
  the library's phase ("Fetching issues", "Merging issues", "Pushing issues"), with no
  percentage. A fetch or a push of it that fails is `Remote.Failed` with what git said, as a
  fetch's is; one that runs past the library's limit, `Remote.Failed` with the library's words.
- **The repository settings** read the URL of `origin` (`git config remote.origin.url`), the
  `.gitignore` at the top of the working tree, and the name and email of the repository's own
  config, which `Git.SetLocalConfig` sets, or unsets both so that git's global config names the
  author ([ADR 0121](adr/index.md#0121)).
- **A request from outside GitDesk** is located by `Git.Locate` (`repositories.zig`), which runs
  in no repository: the working tree of the folder it names, or of a file's folder
  (`git rev-parse --show-toplevel`), its main working tree where it is a linked one (`git
  rev-parse --git-common-dir` against `--git-dir`), and, as asked, whether a branch is there
  (`git rev-parse --verify --quiet refs/heads/<branch>`) or the commit a revision names
  (`git rev-parse --verify --quiet --end-of-options <rev>^{commit}`), whether HEAD holds it
  (`git merge-base --is-ancestor`) and else the local branches that do (`git branch --contains`).
  A folder in no working tree is found as none, no error
  ([ADR 0294](adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md)).
- **The command line tool's link** is made by `CommandLineTool.Install` (`command_line_tool.zig`):
  a link at the path the settings name, to the tool the shell ships, its folder made where it is
  missing. A link there into a `GitDesk.app` is made again; any other file stays, and the result
  says what it is. Where the folder is the administrator's, it runs `/usr/bin/osascript` with
  `do shell script … with administrator privileges`, which asks for the password in the
  system's dialog; a cancel there fails with words of its own.

## The tokeniser and the grammars

- **The tokeniser of TextMate grammars,** `src/syntax/`, the module `gitdesk_syntax`, which the
  executors alone import (the layer `syntax` of `tools/layers.zig`): it runs a grammar as
  vscode-textmate's `src/rule.ts` and `src/grammar/tokenizeString.ts` do, on Oniguruma 6.9.10,
  whose C `build.zig` compiles into it from the release `build.zig.zon` names, so the core
  library links libc; the machine, the app core and the journeys build without it
  ([ADR 0288](adr/0288-the-diff-is-coloured-by-its-language.md)). Its files, in the order they
  depend on each other:
  - `onig.zig`: the declarations of `oniguruma.h` it calls, and `initialize`, which readies
    UTF-8 and sets the limit of a search's retries (`onig_set_retry_limit_in_search`), past which
    a search finds nothing;
  - `scopes.zig`: the `Case` a scope name maps to, by the table of the ADR's decision 6, the
    innermost scope that begins with a name of it: a case of the machine's types' `SyntaxScope`,
    or `operator`, which a span makes `keyword` where the token's text begins with a letter and
    leaves out where it is a symbol; and the captures a match fills into a name;
  - `block.zig`: a grammar as one block of bytes without pointers, `write` and `Block`, which
    reads it where it lies: its strings in one run addressed by offset, its rules records of
    packed indices, its lists of patterns and captures runs of them, each name that holds no
    capture already the case it maps to, a name that maps to none dropped, and the entries of its
    top-level repository by name, for another grammar's include;
  - `convert.zig`: a grammar's JSON made a block, its rules compiled once each where the
    grammar's patterns first reach them, as `RuleFactory` compiles them, each include within the
    grammar resolved to its rule; an include of `$base` and one of another grammar by its scope
    name, with or without an entry of its repository, stay rules of their own. A key given twice
    is its last, as JavaScript reads it;
  - `files.zig`: `Table`, a file's language as its grammar's scope name: by the file's whole
    name, else by the longest end of its name from a dot, else by its first line, `<?xml` or a
    `#!` whose interpreter it reads as linguist does, case aside, as GitHub Desktop knows a
    language by name and extension and then by the first line;
  - `regex.zig`: a rule's regex with `\z` rewritten and its variants where `\A` and `\G` may not
    match, an end's back-references filled in by its begin's groups, and the scanner of a list of
    them, searched as Oniguruma's set below 1000 bytes of line and by each regex alone, with its
    last result kept for the text, above;
  - `grammar.zig`: `Languages`, the blocks by scope name, read, and unpacked from raw flate
    where packed, where first needed (`Blocks`), and the grammars made of them, each a
    language's block and the blocks its includes reach, one thread's at a time (`acquire`, or
    `acquireFile` with a file's path and first line by the table, and `release`) and kept with
    their scanners while the app runs; and `badRegex`, the first regex of a block Oniguruma
    doesn't compile. A rule's patterns leave out an include the tokeniser has nothing for, and
    a rule whose patterns are all such, as vscode-textmate leaves them out; the root of another
    grammar is taken to be there where its scope is known, so that its block is read only when
    a line reaches it. A rule reached again while its patterns are collected adds nothing more;
  - `tokenizer.zig`: `Lines`, a file's lines tokenised in order, the stack of the rules open
    kept from one to the next, each line's tokens made its spans, `start`, `end` and a
    `SyntaxScope`, joined where two of a case meet; past its deadline a line fails as
    `OutOfTime`. `restart` empties the stack, for a line in the middle of a file tokenised as
    though it were its first, by the same deadline.

  Its tests, in `test-fast`, run on grammars of their own (`tests.zig`), and need no grammar
  the build fetches.
- **The grammars the app ships,** the module `gitdesk_grammars`, which the executors alone
  import beside `gitdesk_syntax`: `entries`, each grammar's scope name and its block packed as
  raw flate, embedded, with its length unpacked, and `table`, the `Table` of the languages of
  files. An executor tokenises a file so:

      const grammars = @import("gitdesk_grammars");
      var languages: Languages = .init(gpa, io, &grammars.entries, grammars.table);
      const grammar = try languages.acquireFile(path, first_line) orelse return; // no colours
      defer languages.release(grammar);

  `tools/grammars.zig`, a program of the build, writes the module from the packages
  `build.zig.zon` names ([ADR 0288](adr/0288-the-diff-is-coloured-by-its-language.md),
  decisions 4 and 5). Its list `shipped` names each grammar by its package and file, with the
  licence tm-grammars' `NOTICE` gives it, which the program checks: 204 of tm-grammars (those
  whose licence is named and lets them be shipped, with `cpp-macro`, which the grammar of C++
  includes), the five files of Visual Studio Code's YAML and taplo's TOML. It converts each to
  its block, checks that `Block` reads it and that Oniguruma compiles each regex but an end with
  back-references (`badRegex`), and packs it at the best compression of the standard library's
  flate; a grammar that fails fails the build. The table is linguist's `languages.yml`: each
  file name, extension and interpreter of a language, in lower case, with the scope name of its
  grammar, the one the list names the language for or else the one its `tm_scope` names. A name
  linguist gives languages of more than one grammar is the grammar's whose first extension it
  is, else the one the list `preferred` gives it, as GitHub Desktop does, else none's. Its other
  mode writes the notices the grammars carry into `THIRD_PARTY_NOTICES.md`, each text once with
  the files and links of the grammars it holds for (`zig build notices`), or checks that the
  file holds them, in `test-fast`.
