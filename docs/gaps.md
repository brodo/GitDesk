# Known gaps

What GitDesk does short of what one would expect, and what its tests don't hold, where nothing
is planned for it: a gap with a task is in [TODO.md](../TODO.md), and one the user accepted is
in [limits.md](limits.md).

## The app core

- **A watcher of the working tree that ends by itself** stays off while the same working tree is
  open: the app core has no `onSourceEnded` for `Folder.Watch`, and nothing tells the user that
  changes made outside are no longer seen. The simulator ends such a run now and then
  (`uim/src/sim.zig`). Whether the fake git, once a run is on again, posts a change made while
  none watched (`changed_outside` of `test/fake_git/outside.zig`), which the real watcher, armed
  after it, doesn't see, goes with that decision.
- **The windows**
  ([ADR 0236](adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md)).
  - A removal of a window's repository leaves the window with none, its params naming the
    repository still: a new window of none doesn't bring it forward, and one of the repository,
    once it is added again, does, showing none. A `.reopenWith` of the removal
    ([ADR 0239](adr/0239-a-window-takes-the-params-a-call-found.md)) doesn't end it: a removal
    of another repository than the window's leaves the window as it is, where a `.reopenWith`
    would begin it again and read its status anew; and where a window of none is open already,
    that one would come forward and this one keep the params it has. Whether such a window
    closes is a choice.
  - A window whose repository's folder is gone at the start says it can't find it, with Check
    Again and Remove, as GitHub Desktop does; GitHub Desktop's Locate… and Clone Again are not
    there. A start that failed and was tried again leaves the window of none that said why,
    beside those it opened.
  - A quit is kept out while the start loads the app's state, which then ends the app at once,
    and while the windows are saved.
  - The window a quit saves last, as the one in front, is the one the user last opened a view in,
    closed one in or edited a form of: the shell tells the core no window is in front.
  - Every view model of every window is built with each event: in a release build a `shown`
    event takes 1.6 µs with one window of a repository of 10 changed files and 4.5 µs with three,
    25 µs and 75 µs with 1 000 files each, 243 µs and 742 µs with 10 000; in Debug 38 µs and
    110 µs, 375 µs and 1.1 ms, 3.4 ms and 10.6 ms (`zig build bench`). The cost grows with the
    windows as with the files.
- **The worded times.** The date of a fetch seven days old or more is in UTC, the only zone a
  file's time has. `FETCH_HEAD` is a linked worktree's own, as git keeps it: a fetch in one
  worktree leaves the others "Never fetched" or older, and a clone is "Never fetched" until
  its first fetch.
- **The filter of the changed files** matches whatever the case of letters of ASCII only: a
  letter beyond them matches in its own case alone.
- **The dialogs' models.**
  - The setting `discardingChangesPermanently` has no confirmation it turns off, and
    `AmendRequiresForcePushDialog` has no setting, so no box. The box of a confirmation is one
    value of the core, read when its call starts: no path opens another confirmation while a
    confirmed call waits, since such a call blocks and a force push needs the remote idle.
  - The local git config that `RepositorySettingsDialog` writes is shared by the linked
    worktrees of the repository.
  - `ConflictsDialog` has no count of conflicts per file: the status carries none. A merged
    side whose commit no local branch's tip is, or several are, is "the merged branch", and a
    cherry-pick's side "the picked commit": git keeps no branch it came from.
  - The status line of `MergeDialog`, `RebaseDialog` and `CherryPickDialog` says what will
    happen and counts no commits: no request counts them for a branch not compared.
- **A merge in a page of the history that isn't loaded.** The core refuses a reorder or a
  squash that would write a loaded merge again; one beyond the loaded commits is the
  executor's to refuse, with git's words.
- **The subject of `Op.SwitchRepository`** is the repository's path, also when it opens a
  worktree.
- **Stashed Changes under a dialog outlives its stash.** Where a terminal drops the branch's
  stash while a dialog is open over Stashed Changes, such as the confirmation of its discard, the
  empty stash view stays under it, and the sidebar lists no Stashed Changes, until the dialog
  closes: the runtime checks the `requires` of the top view alone, and `StashView`'s `hasStash`
  is read once it is on top again. A discard confirmed there fails, as no stash of the branch is
  left.
- **A long list of changes, and a long comparison, cost each event what grows with them.**
  `zig build bench` (`-Doptimize=ReleaseFast` for a release build) times the view models; the
  runtime adds 0.1 to 2 µs around the hooks (`cd uim; zig build bench`). The changes view lists
  every changed file with no range: 1.8 ms in a release build and 31 ms in Debug for 100 000
  files, the C conversion not included. The history's model carries the sha of every commit of
  the comparison (`Compare.ahead`, `Compare.behind`): 0.09 ms in a release build and 0.6 ms in
  Debug with 50 000 behind; the history alone takes 4 µs and 0.1 ms however many commits are
  loaded. What is left of the history is the check of a tag's name against the tags of every
  commit loaded (`forms.hasTag`).
- **What the app core asserts of a list that is git's is only what holds of any**
  ([ADR 0242](adr/0242-the-core-asserts-what-must-hold-where-it-holds.md)). A status may name
  a changed path twice, a page of the history a sha twice, and the saved state a repository
  twice, and none is refused where it comes in: so the paths left out are not asserted to be
  without doubles, nor the lists of commits and of repositories. The checkbox of a file leaves
  out the path its payload names, a change or not, until the next status drops it: the paths
  left out are not asserted to be changes. A file is selected, and a branch shown, as the call
  starts, by what its payload names: neither is asserted to be one the status holds.

## The executors

- **Any command of git that fails while another git holds the lock is `Repository.Locked`,**
  as the executor finds the lock after the failure: a rebase onto a branch that is not there,
  or a squash of a commit that is not there, is worded as a lock while one is held. The fake
  git does the same (`World.lockedAfter`), and refuses with `Git.Failed` only what the executor
  refuses before git is asked (`World.refuse`).
- **A remote's refusal is known by the command, not by git's words:** a clone and a deletion on
  the remote fail as `Remote.Failed` whatever git said, worded as the command that failed with
  git's words as its cause. The executors refuse before git is asked only a branch without a
  commit to push and a folder to clone into that holds something. A deletion on the remote
  that fails says "its remote": the model knows the remote of the current branch alone.
- **What needs which git.** GitDesk runs with git 2.36, and the start ends on an older one
  ([ADR 0227](adr/0227-gitdesk-is-a-zig-core-behind-a-c-abi-with-a-native-shell-per-platform.md)):
  the status lists the worktrees with `git worktree list --porcelain -z` (2.36). The stash
  shows from 2.35 (`# stash` of `--porcelain=v2`); the files of a commit and of the stash
  (`--diff-merges`) and the watcher (`rev-parse --path-format`) need 2.31; the diff of several
  commits 2.30 (`rev-parse --end-of-options`), below which it is taken against the empty tree;
  the paths of `git add` 2.25 (`--pathspec-from-file`). The worktrees read without `-z` and the
  stash counted from `refs/stash` would bring the whole app to 2.31, for a shell on a system
  whose git is older than 2.36; Ubuntu 22.04 has 2.34. The tests ran with 2.54, and their
  sandbox needs 2.28 (`init.defaultBranch`).
- **A rebase stopped at an `edit` step.** The status tells it by `amend` in `rebase-merge` and
  an `edit` as the last step of `done`, as git 2.54 writes them; no older git was tried.
- **A revert of several whose next commit a hook refuses.** git's `prepare-commit-msg` refuses
  a commit the sequencer reverts cleanly; git leaves its changes added and writes no
  `REVERT_HEAD`, so the continue fails with git's words. The revert then waits with nothing
  conflicted, and the banner offers to continue, which `git revert --continue` refuses each
  time, as the changes added would be overwritten; Abort gives it up, and a commit in a
  terminal goes on (`test/exec_test.zig`, "a next commit a hook refuses").
- **A patch that is not applied.** The conflicts dialog of a rebase's commit not applied names
  "the base", not the branch rebased onto: the status of a rebase names no branch, as HEAD is
  detached, and `rebase-apply` keeps the base by its commit only.
- **The files resolved.**
  - git keeps the conflict of a file resolved past a commit and past the end of the operation,
    until the index is set back or a command stops at a conflict again; the status reads it
    only while something waits, so a resolution is not undone once the operation is continued
    to its end, though git could.
  - A stop that writes no index, such as a `git am` at a patch it doesn't apply, lists a file
    resolved at a patch before it, whose undo would make that older conflict again; the dialog
    of a patch that is not applied has no rows, so nothing offers it there, nor the undo of a
    conflict of that patch resolved to the branch's side by mistake.
- **The watcher of the working tree.** The patches of the copy of nightwatch
  ([ADR 0228](adr/0228-the-core-is-pure-and-executors-do-its-io.md)) are not in nightwatch
  itself. An ignored file that changes costs a status read.
- **Picked lines.** A discard confirmed in its dialog names rows of the diff shown when it is
  confirmed. A new file whose patch fails keeps its intent-to-add entry until the commit's
  `Git.ResetIndex`.
- **Discarding.** What is discarded is gone, not moved to the trash.
- **Diffs.** A diff of commits without a file has no lines. An expansion reads the patch of
  the whole file. The diff of several commits takes them as the history lists them, newest
  first.

## The macOS shell

- **What it draws.** `WelcomeConfigureGit`, `NoRepositoriesView`, `StartErrorView`,
  `ChangesView`, `HistoryView`, `StashView`, every dialog with a `ConfirmModel`, a
  `FormDialogModel` or a `BranchPickModel`, `SwitchBranchDialog`, `DeleteBranchDialog`,
  `ConflictsDialog`, `ErrorDialog` and `AboutDialog`, the menus of a changed file, a commit,
  a branch and a worktree, `RemoteActionMenu`, `RepositoryListFoldout` as a menu,
  `DiffSettingsPopover` and `ChangesFilterPopover`: 52 of the machine's 54 views, and a control
  or a key sends 134 of its 145 actions. Any other view is a sheet that can only be closed. It
  draws no `RemoteButton.subtitle`: the remote's button has one line.
- **The main view under a view over it** is drawn from its entry of every event, and its
  controls stay enabled as the last event that had it on top said: the event's `actions` are
  the top view's, and a control drawn disabled under a popover or a menu would flicker each
  time one opens. A click on one while a popover is open is refused by the core, which the
  shell logs. A sheet that is under a menu or a popover is closed, not drawn from its entry.
- **Rules the shell holds.** The field of a comparison accepts a typed branch only if the list
  has it. Where git's global config is, which the settings' button opens, the shell works out
  as git does from `HOME` and `XDG_CONFIG_HOME`; a file that isn't there yet fails as
  `Path.Missing`. The blank slate's "Settings…", the Repository menu's "Show in Finder" and a
  conflicted file's "Reveal in Finder" and "Open with Default Program" are the platform's
  words, as the menus have them.
- **The smoke test** is the step `zig build smoke`, not part of `zig build test`. It fails
  while the display is asleep or the screen is locked: a sheet that follows another never
  shows. Its PNGs are captured from the screen with `screencapture`, glass and sidebar as the
  window server draws them; where the system gives no picture, such as to a process that may
  not record the screen, the views draw themselves and the glass is blank.

## What the tests don't hold

- **A `Form.Invalid` of `prepare` shows every error of the form,** which no journey reaches:
  no form under a confirmation is invalid through quiet fields alone.
- **The simulation does not catch an app core that ignores a minute it got:** through a host the
  time a run of `Clock.Minute` posts reaches the core after the world gave it, or never, so the
  world's check takes any time it gave since the one it last saw (`holdTime` of
  `test/fake_git/outside.zig`). The journeys of the time hold the minute.
- **What a view draws that the world's check doesn't hold to the repository**
  ([architecture-simulation.md](architecture-simulation.md), "Invariants needing the world").
  - The lines of a diff and the files of a commit or of a diff: the fake holds a file's content
    as a number and which of its lines changed, not what they say, so a check of the rows would
    need the fake to hold the text of files.
  - The history of a branch not checked out, and a comparison: a read of either that fails after
    a command leaves them as they were, which the world can't tell from a core that kept them
    wrongly; the journeys hold them.
  - The details of a commit, and the commits of the history after its first page.
- **Points few seeds of the exploration reach.** The test's seeds, 2 to 5, each run
  rounds of 100 messages until they chose 900000, those their prefixes replay too, each round
  with features of its own left out (swarm testing), and
  together reach every point but those no round can reach and those that `unreached` in
  `test/simulation_test.zig` accepts, each held by a journey: `Git.MergeConflict` of
  `Op.ContinueOperation`, of `Op.StashAndCheckout`, of `Op.RevertCommit`, of `Op.SkipPatch` and
  of `Op.RestoreStash`;
  `Form.Invalid` of `Op.Commit`; a cherry-pick applied (the result of `Git.CherryPick` and the
  end of `Op.CherryPick`); the comparison's rebase over changes (the first case of
  `CompareMerge.Route`); and Remove of a repository not found that another window opened since
  (the first case of `RemoveMissing.Route`). A round goes on from a prefix the more often the fewer rounds reached
  what it is kept for, so a point one round reached is reached again from there. It accepts as
  well the copies of a
  window's error routes an operation misses (`windowRoute`, TODO.md "Library friction"). Some
  are reached by few of the four (`zig build test -Dthin=4` lists them). Which of them a seed
  reaches changes with any change to the app
  core, the machine, the simulator or the fake git; a point every seed misses fails the test,
  to be looked into and added to `unreached` with what a round needs to reach it.
  `zig build test-sim-daily` explores four other seeds each day, and says which of these it
  reached.
- **Seeds of the exploration reach uneven numbers of points.** With the suite's budget of
  900000 messages, seeds 2 to 25 each reach from 1762 (seed 9, 69% of its messages replayed in
  its prefixes) to 1801 (seed 11, 52%), and all of them together 1820 of 1907
  (`zig build test-sim-daily -Dseeds=2,3,… -Dthin=1`). A seed whose rounds replay more runs
  fewer of them, but the share replayed doesn't decide the points: seed 25 replays 78% and
  reaches 1780. Weighing the actions a prefix offers by what its round replays evens the seeds
  but reaches no more with all of them; a seed's own messages grown to half its prefix take seed
  3 to fewer points; running a round that reached something new again from shorter prefixes of
  its turns (trimming) moves a seed by up to 35 points either way and all of them by one, and
  lengthens the run by a sixth. Seeds that reached as many would give `zig build test` a point
  its seeds 2 to 5 miss by their paths alone: the restore of the stash that stops at a
  conflict.
- **The fake git and real git differ** (`test/fake_git/`).
  - The random test (`test/fake_git_random_test.zig`) names what it finds: a command stops at a
    conflict by the seed, not by what the files hold; the diff of a change has lines of the
    fake's own, so a patch of some of its lines leaves out other lines than git's; lines of
    `.gitignore` discarded leave the fake's `.gitignore` with the text it had, since it holds
    which lines changed and not what they say; a command that needs a repository at rest, run
    while a rebase or a `git am` waits, is refused by the fake, where git refuses some and runs
    others, such as a merge; an abort of a `git am` while another git holds the lock of the
    index fails in the fake, where git leaves the index as it is once HEAD moved since the am
    stopped, as the fake keeps no HEAD it started at.
  - Since the fake stops at a conflict by the seed, and in a file of its own, the two sides part
    at each conflict, and the random test takes no step while a file is conflicted: what is done
    to one, such as `Git.Add` and `Git.ResetIndex`, is held to git only by `fake_git_test.zig`.
  - The fake runs no hook on a commit a continue picks after its step: its next commit stops at
    a conflict, where git's `prepare-commit-msg` may stop a cherry-pick or a revert at a commit
    with its changes added and nothing conflicted, which `test/exec_test.zig` holds.
  - What the random test compares of neither side: the shas and times of commits, the time of
    the last fetch but whether there was one, and the progress a transfer reports. It draws no
    `Folder.Trash`, which moves a folder to the user's Trash, no `Git.Version`, which names the
    git installed, and no effect that is not git's, of the saved state, the platform or the
    shell. It clones only from the remote of its repository, as the fake makes a remote with a
    first commit of a URL it holds none at; it names no folder within a working tree, as the
    fake holds none, where git finds the top of the working tree around it; and it makes or clones
    none in the folder of its repository while that is moved away, which `fake_git_test.zig`
    holds.
- **A patch that is not applied.**
  - The random test runs no rebase that applies patches, so nothing holds the fake's to git:
    the fake keeps the branch named while it waits, where git detaches HEAD, and the fake's own
    rebase, `Git.Rebase`, never runs the apply backend, as `rebase.backend = apply` makes git's.
  - The random test runs no `git am` with `--3way`, so only `test/fake_git_test.zig` holds the
    fake to git there: the files resolved kept past a continue where the next patch is not
    applied.
  - `shells/macos/smoke.sh` skips patches of a `git am`, one whose next patch doesn't apply
    either, and commits of a rebase that applies patches at the changes of the mode of a file
    the base deleted, one whose next commit doesn't apply either; it continues no series to the
    next patch's conflict; it clicks neither abort, and makes neither the whitespace stops nor
    the untracked file in the way.
- **What a quit leaves that is not tried against git:** a kill in the middle of a read of the
  status (it can't be timed), a push or a clone killed in a hook, and whether a task a
  shielded executor starts is shielded with it ([test/stop_git_test.zig](../test/stop_git_test.zig)).

## The UI machine library (`uim/`)

- **On x86_64 Linux the library's tests build `ReleaseSafe` alone.** Built for debugging, the
  compiler of Zig 0.17.1 ends with SIGSEGV on six of the test files (`sim_test`,
  `projections_test`, `runtime_test`, `stacks_test`, `message_log_test` and one more by the
  run), at one address, with `--test-no-exec` too, so before any test runs; with `-fllvm` the
  file compiles and its tests pass. `zig build test -Doptimize=ReleaseSafe` in `uim/` passes
  there, the scheduler's tests among them
  ([ADR 0241](adr/0241-a-session-through-the-host-runs-on-a-scheduler-the-simulator-controls.md)).
  On aarch64 macOS both builds pass. What the six come down to is in
  [upstream/zig-x86_64-getoffset](upstream/zig-x86_64-getoffset/README.md): a function that
  returns a struct with a field of an empty enum, as `runningOf` does for a machine with no
  operations.
- **On x86_64 Linux GitDesk's exploration, built for debugging, ends with "integer overflow":**
  as the app core keeps the settings a repository's read returned (`fold` of
  `Git.RepositorySettings` in `src/app/steps.zig`), the copy of an optional field of the result
  asks for a text of a length no text has. Built `ReleaseSafe` there, and built for debugging
  on aarch64 macOS, the same rounds pass, each with its checks for overflow. Whether Zig's
  x86_64 backend or a read of memory never written makes it is not looked into.
- **On Linux two tests of GitDesk against git fail,** with git 2.56.1 on ext4, where git 2.54.0
  on macOS passes them: "a read writes no index, though git would refresh it"
  (`test/exec_test.zig`) and "a read of the status takes no lock of the index, and leaves a
  stale index as it is" (`test/stop_git_test.zig`). Whether git's version or the file system
  parts them is not looked into. With an older git, 2.43, the tests that make a repository of
  the reftable format fail as well.
- **On the scheduler a task that needs more than its stack writes past it.** A task's stack is
  16 MiB with no page to guard it: the scheduler looks at the word at the stack's end at each
  change of task and panics where it was written, which catches a stack that grew past its
  end and not one that jumped over the word.
- **On the scheduler the host's `slice` answers `error.WouldDeadlock` to every task** once the
  core thread runs: the host tells its core thread by a variable of the thread, and every task
  of the scheduler runs on one. A session of the simulator asks for no range.
- **On Windows a kill of git ends git alone:** a hook it waits for, or the program that serves
  a fetch, lives on. Elsewhere git runs in a process group of its own, which the kill ends
  whole; a job object would do so on Windows.
- **On Windows a test that ends in a session of the simulator names none.** The simulator
  writes the sessions that run from a handler of `SIGABRT`, which Windows' abort does not
  raise (`uim.sim.sessions.signalled`). A program whose root declares `uim.sim.panic` names
  them there too; a test's root is its runner.
- **A session on real threads that ends at an assertion can't be run again from what it
  prints.** Its history is printed for reading: `replayHosted` takes the entries as values,
  and no form of a history that a later process reads back exists. Its seed runs on the
  scheduler, where it takes a course of its own. GitDesk runs every seed on the scheduler
  before any on threads, so a fault that needs no race ends there first, by its seed.
- **A round of an exploration that ends at an assertion runs again only with its whole
  exploration,** by its seed and budget up to the round of its number: what a round chooses
  follows from what the rounds before it reached. A round that ends at a violation runs again
  by the turns its violation holds (`courseTurns`); one that ends at an assertion writes its
  turns' places and seeds, and not what each turn knew of the exploration, which no form a
  later process reads back holds.
- **No violation of a simulation is made shorter:** it is read from the history of its whole
  session, which replays to it (ADR 0243).
- **The exploration does not run under the thread sanitizer,** which does not follow the
  scheduler's fibers, nor where the scheduler has no fibers (`uim.sim.Scheduled.supported`):
  there the tests of an exploration skip. The seeds of an exploration, each on a thread of its
  own with schedulers of its own, are held sound by what they share, the table of sessions,
  which they enter by a compare and swap, and by the host's variable of the thread, and not by
  the sanitizer. The sessions on the host's threads run under it.
- **A count of one is told from none and from many by unit tests and journeys, the exploration
  in brief telling few of them.** The world draws one of something (a branch `x`, one changed
  file, a repository of one commit with one tag, names and a description of one character), and
  the check holds the filter that hides every file to it, but the two seeds of `test-fast`
  reach a filter that hides the one changed file seldom; an item of one character in a status
  they reach. Five of the faults that take a count of one for another change nothing any input
  can show, and no test holds them: the `; ` between the errors of a form, `..` after one
  character of a name, which its trim takes off, the hunk of an expansion, which its payload
  always names, a prompt turned off from a stack of one view, a main view, and the first page
  of a branch at an offset of one, which a page asked for by a sha never is.
- **Three conditions of one place change nothing any input can show, and no test holds them:**
  the value a window's `made` starts with, which each dialog that reads it sets as it opens; the
  pick a diff read again gives a line of context, which no patch and no count reads; and the
  status read that keeps a call that stops from recording what it made (`recordOf`), since no
  call that records a clone, a new repository or one added reads anything after its status. A
  fault that drops `ownFolderLast` drops assertions alone.
- **A prefix that takes another course is not found by the exploration.** A round goes on from
  the place of an earlier session and does not check that it comes there as that session did,
  so an app core or a world that draws from elsewhere than its seed, or answers the same
  messages otherwise the second time, explores what it explores and fails nothing. A session
  run twice holds it (`Course.eql`): the seeds 1 to 8 of `test/hosted_simulation_test.zig` and
  the tests of the library that run a seed twice.
- **A report that is late reaches the runtime through a host only between two effects of the
  shell's.** A host refuses a shell's report for a call whose effect an executor runs, and
  drops one for a call that ended. A session through a host reports late for a step it
  answered as the shell while its call waits at a later effect of the shell's, or for the turn
  of one: which effects are the shell's is a coin of its seed, so few random sessions report
  late for a given effect, and none for one whose call never waits at another after it. In an
  exploration a round's last turn aims at an effect no report was late for yet, and the session
  plays the shell for it and the effects a call was seen to ask for right after it. The host's
  routes are made once, so the session plays the shell for them from its start, and a turn can't
  aim at an effect a call of its prefix asked for before its place: a report late for an effect
  that every session asks for early, and seldom while its call waits at a later one, is reached
  only from a round that aimed at it from nothing.
- **A session through a host holds a report that is late to its refusal, not to what is
  shown.** The host hands the shell no event of a report refused as stale, so the session reads
  the refusal where the runtime tells its recorder what the message led to, and holds that the
  runtime takes one outcome of a step and no second, not that nothing shown changed.
- **A message a correct shell would not send is held to its refusal, not to what is shown:** a
  session through a host holds that the runtime refuses it as it must where no other event came
  between, and not that what every window shows stayed as it was.
- **A session of the simulator is read while it may change,** as the process ends on a thread
  that entered none: one on real threads under its lock where that comes free within a short
  time, and without it where not; one whose own thread leaves it at that moment may be read
  after it is gone.

- **The digest names the machine, not the code that runs on it.** `M.digest` hashes the
  machine's names, types and tables
  ([ADR 0233](adr/0233-the-log-of-a-session-and-its-replay.md)), not the functions of its
  conditions, the app core or the library's runtime: a log recorded before a change to one of
  them is not refused, and its replay stops at the first message whose check differs. The
  check of an event hashes a `rejected` event's `detail` too, which the runtime words for logs,
  so a change to that wording alone stops a replay at the first refused message.
- **Compile-time work that grows faster than the machine:** `reaching` and the check of the
  params (`follow` in `uim/src/check.zig`), which each walk the graph from each action; the
  trial of the ways of the routes, which tries each route from each place it is reached from;
  the names compared in pairs on short lists (the views, routes and operations, the effects,
  the conditions a `when` names) and the lists grown by a copy per item. Analysed alone on a
  clean cache without code (`zig test -fno-emit-bin`), GitDesk's machine takes about 2.4 s for
  its tables and checks, 0.9 s of them in the check of the params, 0.55 s in the parts and
  0.3 s in the reachability, and its digest, a byte at a time, about 1 s more; the machine of
  1100 actions takes about 4 s, 1 s of them in the check of the params. A machine of 1100
  actions in a view and 1100 cases in a route compiles, runs, writes its header, replays its
  log and has its points (`uim/test/many_actions_test.zig`); an exploration of it is not tried
  at that size.
- **A condition that can't run at compile time fails with Zig's error,** none of the library's
  ([ADR 0230](adr/0230-the-ui-machine-and-its-format.md)): one the library tries there, whose
  function reads a global `var`, calls an `extern` function or through a function pointer,
  gives `unable to resolve comptime value` at its function's line, called at comptime from
  `trial` or `caseHolds` in `uim/src/compile.zig`, and doesn't name where the machine uses it
  (`uim/test/refused/condition_not_at_compile_time.zig`). Zig 0.17 has no builtin that tells
  whether a call can be evaluated at compile time, and an evaluation error can't be caught.
  The one probe it allows, a call inlined in `@TypeOf` and whether its result is a comptime
  field of a tuple, calls a function unknown that reads a local `var`, as a loop does, though
  it runs at compile time: it would refuse, or leave untried, conditions tried today.
- **What the layers check doesn't see:** IO behind a function pointer or an `*anyopaque`; an
  `anytype` parameter, a generic function and a type made only inside a function, until a
  project checks an instance; an instance of a generic type of a module a project names, which
  is looked into and not known by the path of its function; a private declaration whose type
  no public declaration reaches; a constant that is an expression and not a chain of names,
  and `@field` with a computed name; a name a module re-exports whose root file is neither
  listed nor read from a folder, and a constant of a nested container.
