# 5.1 Simulation testing

Section 5.1 of [GitDesk's architecture](architecture.md), under
[section 5, Testing](architecture-testing.md).

Why: [ADR 0012](adr/index.md#0012),
[ADR 0069](adr/index.md#0069),
[ADR 0070](adr/index.md#0070),
[ADR 0071](adr/index.md#0071),
[ADR 0078](adr/index.md#0078) and
[ADR 0180](adr/index.md#0180).

## The world the simulator is given

The simulator is the library's (uim's `src/sim.zig`). What it needs to know about GitDesk comes
from GitDesk's `World` (`test/gitdesk_world.zig`), the fake git of the folder `test/fake_git/`:
its repositories (`repository.zig`), the text of their files and the diff of two texts
(`text.zig`), the issues a repository keeps, which git-native-issuez's repository in memory,
`GitSim`, holds and the module `gitdesk_issues` (`src/issues.zig`) reads with the function the
executor reads a real one with, with the ids and the
time of the seed, one repository in two keeping some, and writes them as the executors do,
by the world's identity at its time, and syncs them with what a remote of the world keeps of
its issues as the executor of `Git.SyncIssues` does, the two put together for the sync as two
clones of one world of `GitSim`'s, the remote's at `sim:hub`, for Sync Issues and after a fetch,
a pull or a push (`issues.zig`), its commands
(`commands.zig`), what changes outside (`outside.zig`), the causes that
last (`causes.zig`), the syncs of the issues and the notice they leave (`syncs.zig`) and the world
that holds them (`world.zig`). Its app core is that of a shell
that can do every case of `ShellCan` (`App.Given.every`), so every action is explored
([ADR 0175](adr/index.md#0175)).

## The exploration: its seeds, scripts and points

`zig build test` explores GitDesk with the seeds 2, 3, 4 and 5, each on a thread of its own
and each in rounds of 100 messages until its rounds chose 900000, those a round replays up to
its own too (`test/simulation_test.zig`, the seeds and budgets in `test/simulation_seeds.zig`,
which the probe for a planted fault takes too, `S.exploreScheduled`,
[ADR 0243](adr/0243-the-simulation-runs-through-the-host-alone.md)), and takes the time of the
slowest, which a budget of messages keeps close to the others; a point is reached where a seed
reached it, and a violation of any seed fails the test, named by its seed and its round. Each
round is a session through `uim.Host` on a scheduler of the simulator's, with the fake git as
the executor of an effect, or run by the session as the shell where a coin of its first seed,
or the aim of a turn (below), leaves the effect to it. A round goes on
from the place of an earlier session where it reached something new, with a seed of its own
from there: where it first reached a point, first had an action available that was never sent
there, or first ended with values of what a condition reads that no message ended with, such
as the remote's status or a prompt turned off
([ADR 0078](adr/index.md#0078)); one round in sixteen starts from nothing,
with a new seed for the fake git. Beside those places it goes on from the end of each script of
`test/scripts.zig`, the maker's `scripts` (`S.Script`): steps named by what they are, an action
sent with its payload, a form edited, an effect ended as aimed at a question or with an error,
an effect held in flight past the script, a change from outside the fake git names
(`outside.Change`: a folder of a repository no window shows goes missing, the folders that were
gone come back, someone pushes to the upstream of the branch checked out and a fetch sees it, a
branch not checked out is deleted, HEAD moves to a branch without a commit as `git checkout
--orphan` leaves it, the branch checked out and a new one each get a commit that changes the lines
of `app.js` its own way), a wait until the calls have ended, a check of what
must hold there, which the fake git answers as it answers any session, with
the invariants held after every event. Each brings a session to a place the rounds come to by a
rare conjunction of choices, and the rounds that go on from there reach its points: the
repository settings about to remove the remote, and opened again to give the repository its
first remote, whose push asks where a round aims it at a question, and given it with a name and
email of the repository's own config, the config set as the shell and the push held, so a report
late for the config comes; an alias set while the diff
of a change is shown, whose menus offer to remove it; the history comparing `feature-x` to
rebase onto, over changes; the menu of a commit open, the prompt to check one out turned off;
a line of a changed file picked to commit, which the commit applies first; and that commit sent,
the apply ended as the shell and the commit itself held, so the call waits at it where a report
late for the apply comes and is refused as stale
([ADR 0264](adr/0264-a-script-holds-an-effect-past-its-end.md)); the other repository's folder
gone as the first window picks it, which asks to remove it, and opened in a new window once it
is back, so Remove brings that window to the front, and forgotten once removed, the forget ended
as the shell and the status read after it held, so a report late for the forget comes; the base
of a rebase that warns of the force push deleted in a terminal under the warning, which its
confirmation finds not valid; HEAD moved to a branch without a commit before the menu of a
commit of a comparison opens and before the menu of a diff's gutter opens, whose items that need
a branch with a commit say so, and under the menu of a file of a commit, which closes;
and a commit of both changes made with a description, which the history shows with its files,
so a wrong list of them is found in the brief exploration, and the shell measures longer
than its box, so its button shows it whole; and the changes stashed and `main` and another
branch given commits that change `app.js` each its own way, so a merge, a rebase or a pick of one
onto the other stops at their conflict, and a restore of the stash at its own: behind such a stop
lie the reasons an operation that waits gives, which a seed that never comes to one by chance
misses whole. Each script runs
first, as a round of its own, and its end weighs as the rarest point it reached; a round from it
replays its two to five messages, which count in the budget. On the seeds 2 to 5 and the same
budget they take the points fewer than two seeds reach from 48 to 6, those the journeys alone
hold from 46 to 5, and the points a seed reaches from 2531 to 2723 to 2799 to 2819; with them a
seed replays 28 to 35 percent of its messages against 49 to 57, and runs 6779 to 7703 rounds
against 4525 to 5402. A script a change left behind fails the test that runs each,
named by its step and what was shown instead, in `test-fast` too: each checks after its first
wait that the first repository's window shows its changes with the welcome done, and the pick
checks that it left a changed line of `app.js` out of the commit. From its place a round
leaves out features of its own, as swarm testing does: each kind of message but an action,
holding effects in flight, and each action of the machine, each by a fair coin, and one round
in three keeps them all. A round that never sends `app.quit`, or never cancels a dialog, goes
deeper, and one that sends no outcome of an effect piles calls up in flight. It prefers what no
round had reached as its round began: an action never sent in its view, an error an effect
never ended with, a report late for a step whose effect none was late for, for which a round
plays the shell beside for such an effect: one a call of the round it goes on from asked for
after its place, where there is one; the report goes once its call waits at a later step,
whoever runs that ([ADR 0276](adr/0276-a-refused-message-is-held-to-what-is-shown.md)). It aims a
command that talks to a remote at a question of a kind no call of its operation was seen to ask
(the world's `Aim`, `commands.aims`), and while a dialog of such a question is open it answers
and cancels where no call of its operation was answered or cancelled there. A round goes on
from a prefix the more often the fewer rounds reached what the prefix is kept for, as a
fuzzer's power schedule weighs an input, and the less the longer the prefix is, so the rounds
go to rare places by what they cost. An action whose route has a way no round took, of those it
takes from its view, counts as never sent: `worktree.remove` is sent again until it has both
asked and removed at once
([ADR 0095](adr/index.md#0095)).
One round in two is directed (`budget.directed`, in the brief exploration and the run of the day
too): where nothing in view is one it prefers, it sends the action that leads nearer, in the
machine's graph of views, to a view where something is not reached yet, and fails an effect with
the error whose route leads there, and chooses everything else at random
([ADR 0282](adr/0282-an-exploration-has-directed-rounds.md)). In `ReleaseSafe`, the seeds 2 to 5
together reach with it in 600000 messages each what they reach in 900000 at random, and in
900000 each seed reaches about 16 points more; a directed round replays less of its prefix, and
the run takes about a fifth less time. The machine has some 5300 points, 35 of them in the
maker's `never`. In `ReleaseSafe`, the suite's seeds and budget reach 4573 to 4751 points a seed,
4968 together, the others held by journeys, in 397 s and 1108 s of CPU; built in Debug, as the
suite builds it, the exploration takes some 70 minutes on the rented server. A seed comes to a
merge, a rebase or a pick stopped at a
conflict only from two branches whose commits conflict, which a session's start and a change from
outside make only with the command that stops at them; the script of the two branches that
changed `app.js` gives every seed such a place to go on from. What 900000 messages miss, directed
or not, is mostly reasons,
which only a state of the world gives, then error routes, stale reports and closing a window.
The library tries the ways of each route from each place it is reached from, and a way no place
takes has no point; each way of GitDesk's routes is taken from some place
([ADR 0205](adr/index.md#0205)).
The machine has no point for an action whose condition can't hold in a view: one on a file or
a commit, whose condition reads a `path` or a `sha` the view doesn't hold, and one whose
condition reads the view and a flag of the state, and holds there for no value of the flag, as
`diffSelectable` would in a view but the changes view
([ADR 0077](adr/index.md#0077)); nor a source on twice,
as each of GitDesk's three sources has one run, for which the app core answers one request or
none; nor a report late for a step of an effect that ends every call that asks for it
(`ends_call`): the saved state a call writes, a page opened, the clipboard and the read of a
repository's settings, each the last step of its calls
([ADR 0204](adr/index.md#0204)).
What git gives makes no point either, where the machine names it as a relation, a condition
that always holds of a window's state, which the trial of a view's actions reads with the view's
`requires` and the simulation holds of every open view after every message
([ADR 0284](adr/0284-a-machine-says-how-values-of-its-state-go-together.md)): a stash is only
there while HEAD is on a branch with a commit (ADR 0247), so Stashed Changes, which requires one,
gives none of the 22 reasons of HEAD detached, a rebase that waits and a branch without a commit;
and a file the status lists as changed is a change of the repository, so the menu of a changed
file gives no reason of no change. A new branch is withheld for a rebase that waits wherever
HEAD is, and a branch checked out in a terminal while the rebase waits has a stash: that reason
of Stashed Changes is a point.
The world's maker names the 35 points no round can reach, by what the app core does: `Form.Invalid`
of a merge, a cherry-pick, a finish of git-flow, a save of the board's columns, a new issue and a
comment, whose forms are checked in the message that submits them; `Input.Invalid` of a close and
a reopen of an issue, whose request checks in the message that sends them the state of the issue
their action is offered for; the reasons the menu of a commit would give for no commit selected
and for a move; Open in Diff Tool under the menu of a file of a stash or of a tree, which has
nothing to compare it with; the reports of the identity and of the look for the
repository of a folder from outside late for their calls, each of which ends with it; the
close of About and Keyboard Shortcuts waiting for a call; and the start of the task
`ReadHeadFiles`, which only `Op.ShowIssues` starts beside its target, where the library counts a
task started by a message alone.
Each exploration takes them as settled and ends once it reached every other point, and a round that
reaches one is a violation. A point a round of this budget may miss is held by a journey: the
test runs the journeys, each with a counter on its runtime (`S.Counter`), which counts the points
it reaches as a session counts its own, and a point no round reached counts as reached where a
journey reached it. Beside the machine's points, the app core states what is sometimes so
([ADR 0283](adr/0283-an-app-core-states-what-is-sometimes-so.md)), each a point some round or
journey must reach: a call refused at its turn (`refused_at_its_turn`) or between its commands
(`refused_between_commands`) by what changed while it waited, one whose working tree closed
before the reads after its status (`dropped_after_its_status`), the branch the history shows read
again after a call (`branch_read_again`), and a history loaded past its first page
(`history_past_its_first_page`), in `src/app/steps.zig` and `src/app/steps/folds.zig`. The
session sends a result, a failure or
progress of a step its call
has left now and then, as the shell, which must be refused as stale; every message the runtime
refuses, that one, a misuse of the session's and an edit refused while the app decides to quit
among them, must leave what is shown as it was, but the count of a refused edit in its form
([ADR 0276](adr/0276-a-refused-message-is-held-to-what-is-shown.md)). One round in four, of the
exploration and of the brief one, is replayed through its message log once it kept every
invariant (`budget.replay_every`,
[ADR 0249](adr/0249-a-value-says-what-a-log-holds-of-it.md)): its messages, as a log holds
them, a password as `"•"`, are handed to a fresh app core with no fake git, and a message whose
check differs is a violation that holds its line, as an app core that decides by a password's
letters would be. A replay costs about what its round does: the brief exploration takes 14 s
with none, 17 s with one round in four and 27 s to 30 s with every round. A violation names its round
and the turns of its session, which take the same course to it on a scheduler, and its history,
which replays to it, and the test prints it made shorter by replays as well (`S.shrinkHosted`), as
the test of the sessions through the host does. Each round writes its history to
`zig-out/histories/history-round-of-<seed>.jsonl` as it goes, with its turns and what each
knew and the build it ran on (`budget.keep`), which stays where the round ended at a violation or an assertion ended
the test, and `S.readKept` reads back in a later process. The test fails on a violation and on a point that
no seed and no journey reached, which it names as one a journey is written for. It prints how
many points the journeys alone hold. `zig build test -Dthin=N` prints the points fewer than N
seeds reached, how many each seed reached in how many rounds and messages, the points by kind,
the wall and CPU time the exploration took, and the points the journeys alone hold. `zig build test-sim` runs the
exploration and the sessions through the host alone, in a slot as the suite is, and with
`-Doptimize=ReleaseSafe` is the cheapest run of a check of the world. `zig build test-sim-daily`
explores seeds of the day in `ReleaseSafe`, and fails on a violation alone
([architecture-testing.md](architecture-testing.md)). The exploration runs
where the scheduler does; under the thread sanitizer, which makes it seven times as slow, it
runs in brief alone, in `test-fast`, and the one at the suite's budget skips. It runs on an
allocator that checks for leaks without recording a stack trace with every allocation, which
would cost more than the messages.

## The sessions through the host

Beside them, in the same test binary, `test/hosted_simulation_test.zig` runs random sessions
through `uim.Host`, with the
fake git as the executor of an effect, or run by the session as the shell where a coin of the
seed leaves the effect without an executor, whichever effect it is: the session then reports
its outcome and its progress as a shell does, and now and then for a step its call has left
([ADR 0201](adr/index.md#0201),
[ADR 0243](adr/0243-the-simulation-runs-through-the-host-alone.md)):
the seeds 1 to 128, each with a budget of 400 messages, on the same allocator. A session chooses
on the core thread as the exploration does, and `app.quit` once in `quit_weight` sends of an
action ([ADR 0202](adr/index.md#0202)): it runs a few
hundred messages, and ends at a quit of its choosing, with calls in flight or none, or at its own
once its budget is sent; it checks the simulator's invariants and GitDesk's
after every event, and is replayed through its message log at its end, as a round of the
exploration is. Every seed runs on a scheduler of the simulator's (`S.courseScheduled`,
[ADR 0241](adr/0241-a-session-through-the-host-runs-on-a-scheduler-the-simulator-controls.md)):
the host's tasks run on the thread of the test in an order the seed gives, so a seed that
fails fails every time, a session in which every task waits ends as a violation that says who
waits for what, and the seeds 1 to 8 run twice and take the same course, entry by entry. One
seed in eight, 16 of them, runs on the host's threads as well (`S.simulateHosted`), in the order
the threads hand in the executors' outcomes: for the data races the thread sanitizer sees, and
for the host's locks as a shell uses them. A build with `-Dsanitize-thread` runs all 128 on
threads as well, where the sanitizer sees what they share. A violation prints
the session's history, which replays to it on one thread. A session on threads writes its
history to `zig-out/histories/history-<seed>.jsonl` as it goes (`S.simulateHostedKeeping`), which
stays where it ended at a violation or an assertion ended the test, and replays in a later
process. Its head names the build it ran on, as the first line of a log does, so that a replay
on another build that takes another course says so (`kept.replay`). Each session counts the
points of the
machine it reaches (`S.PointSet`), as the exploration does, and the histories of the seeds 1 to
8 are replayed and count the same; `zig build test -Dthin=N` prints how many the 128 reach, by
kind, and each point none of them reached, beside those the exploration missed. The test holds
them to no number. The fake reads neither the runtime nor
the app core as it executes: what a switch opens, which a change from outside spares, it reads
from the calls the simulator hands it.

## GitDesk's part of the simulation: the fake git

- **A fake git** that answers each effect from repositories in memory, each about one command,
  one read or one change of the saved state, on the repository of the call's subject or the one
  the effect names. Like an executor, it reads what to do from the effect's request alone, and
  fails an effect with `Git.Failed`, `Git.PushRejected`, or the error of a cause that lasts.
  Told to stop as an effect begins, by a cancel, a close or a quit, it ends a read and a command
  that talks to a remote with `Cancelled`, and runs the others, as the executors do: a read
  before it runs, and a transfer once it left what one killed halfway leaves, which `left`
  draws as for a call the simulator cancels, and nothing where a cause that lasts fails it
  before it reaches the remote (`killedWhenStopped`, held to `stoppingOf` by a test,
  [ADR 0237](adr/0237-a-call-of-a-window-that-closes-hears-how-its-effect-ended.md)). Its git
  asks only for a request that says its call can ask (`mayAsk`), as the executors give such a
  command the helper: in one session in three, by the seed (`World.asks`), a command that
  talks to a remote ends, by the seed and the call, with a question of each kind or none, and in
  any session with the question a round of the exploration aims it at (`commands.Aim`); it then
  waits, kept by the id of its call (`World.waiting`), having changed nothing. `Git.Answer`
  runs the command that waits and ends as it does, or with ssh's next question: a passphrase
  that is wrong, three times in all, and the passphrase of the key after a host trusted; a
  refused password and a third wrong passphrase fail it as `Remote.Failed`, and with none
  waiting it fails as the executors do. `Git.GiveUp`, and an answer cancelled, killed or
  failed by the simulator, end the command that waits
  ([ADR 0252](adr/0252-git-asks-for-credentials-in-a-dialog.md)). The
  simulator fails any step with
  any error an effect can end with, those of a shell's platform among them, holds any in
  flight and changes the world between two. The fake never reports an error only the app core
  raises: `Form.Invalid`, `Input.Invalid`, `Result.Invalid` and `Git.MergeConflict` are the
  machine's `core_errors`. It behaves as git does where a session can tell: a stack of stashes,
  each named for the branch it was made on or, made in a terminal without GitHub Desktop's
  marker, for none, of which the status, a pop and a drop take the current branch's newest, a
  push drops the branch's older one and a rename moves it to the top
  ([ADR 0247](adr/0247-a-stash-is-of-the-branch-it-was-made-on-as-github-desktop-marks-it.md)),
  refusals over tracked changes, a commit or a reset that ends what waits, a continue that
  skips a commit that brings nothing. It refuses what git refuses: a merge, a pull, a
  cherry-pick, a revert and a stash pop that would overwrite a change of the working tree, a
  commit with nothing added that is not allowed to be empty, does not amend and ends no merge,
  and a commit, a tag or a command that writes commits while neither the repository's config
  nor git's global one names someone by a name and an email, as git with `user.useConfigOnly`
  asks (one session in six starts without an identity). Giving
  up what waits keeps the changes that were never added and have nothing to do with it. It
  keeps git's graph: a commit names its parents and holds its files, each with a number for its
  content, whose text is what someone wrote, or what the fake makes up of the number, twenty to
  thirty-two lines that two contents of a file share but for a few (`madeText`); a branch, a
  tag and a branch of a remote as the last fetch saw it name a commit; a
  remote is a repository elsewhere, at its URL, with branches and tags of its own. The history,
  ahead and behind, and which commits are pushed are read from the graph, the log newest first
  and of one time in the order it reached them. A merge fast-forwards or makes a commit of two
  parents, a pull merges what it fetched, a rebase writes the branch's commits again on the
  other branch, a pick or a revert is empty where the branch has its changes, a comparison
  lists the commits each branch has that the other hasn't, and a switch or a checkout carries
  the changes of files the two commits hold alike and refuses one of a file they differ in. A
  push the remote's branch has commits for is refused, by force where the last fetch saw
  another commit there, and takes the tags of its commits along, and those it names whatever
  their commit; a fetch brings the remote's branches, tags and HEAD
  ([ADR 0159](adr/index.md#0159)). Its status counts no tag that waits for a push, as the executor
  counts none, and names those asked about that the repository lacks; its saved state keeps the
  tags that wait of each repository
  ([ADR 0253](adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md)).
  `git init` makes a repository on a branch without a commit, and an undo of a branch's first
  commit leaves one, every file of it untracked and a deleted one back, with the index the
  commit's where another git's lock kept it from being emptied
  ([ADR 0271](adr/0271-the-first-commit-of-a-branch-is-undone-by-deleting-its-ref.md)). Its status says a new file is
  added where its index holds it, whole or some of its lines, and untracked where not
  ([ADR 0186](adr/index.md#0186)). A conflicted file holds what each
  side did to it, as git names the conflict: modified by both, added by both, or deleted by one
  side; a stash pop's is what the index and the stash did. The fake keeps the texts of its
  stages, base, ours and theirs. A file both sides have holds what the merge wrote, git's
  markers around each conflict, which the status counts from the file as the executor does, so
  markers edited out leave none to count; one a side deleted holds the other side, and none to
  count. A side taken holds its stage's text; one that deleted the file, taken, removes it. A
  file resolved keeps its conflict, which undoing makes again whatever its kind, past a commit,
  until the index is set back or a command stops at a conflict again, writing the file again as
  `git checkout -m` merges the stages, its markers naming them "ours" and "theirs"; the status
  names it while something waits ([ADR 0173](adr/index.md#0173)).
  A change from outside now and then edits
  a file of a name with a space, quotes or a line end, not in UTF-8, long, or differing from
  another by case, or a binary, an empty file, one whose mode changed, a link or a submodule,
  whose diffs have no lines, one or two; or a file each change of which rewrites it whole, whose
  diff is too long to read and has no lines, of the working tree, of a commit and of the stash,
  and one of text not in UTF-8, whose diff says so where it has lines. One session in four of the
  varied ones starts with one of these two new in the working tree.
  The working tree and the index hold the text of each file (`test/fake_git/text.zig`): what was
  written, a patch applied, or, for a change no one wrote what it holds, the last commit's text
  with two to four lines edited, eight lines apart, the first of them the second line
  (`editedText`), or two to four lines of a new file; a change from outside adds a line to one
  that is a change. A file written as the last commit has it, with nothing else in the index, is
  no change, and HEAD that moves leaves the working tree as it is. Its diff is made from the two
  texts as git makes it, read as the executor reads git's patch: each change with three lines of
  context, those close together in one hunk, its header named by the last line before it that
  starts with a letter, each hunk saying whether it grows, a whole file as one hunk and an
  expanded one cut out of it, and, hiding white space, a line whose white space alone changed as
  context, or a file that changes nothing else said so; of a change of the working tree against
  the last commit, of a file of commits from before the oldest to the newest, and of a file of the
  stash against the commit it was made on, which fails where the current branch has no stash, as
  the executor's does. A conflicted file's diff is that of what the working tree holds, its
  markers among its lines, where both sides and the last commit have it, and has no lines else.
  A patch of lines applies as `git apply` applies it, where its lines are, to what the index
  holds or, taken back, to what the working tree holds, and is refused where they are not, as
  lines the index already holds are not ([ADR 0114](adr/index.md#0114)).
  A linked worktree is a repository of the fake that its main one lists, with a working tree,
  an index, a HEAD and what waits of its own, and the main one's commits, branches, tags,
  stashes and remotes, which they share: a branch another worktree has checked out is not
  switched to and not deleted
  ([ADR 0118](adr/index.md#0118)). Its folders have no links on the way to them, so a status
  names each worktree by the path the list has of it, and `Git.Status` reads in the folder its
  request names `worktree`.
  `test/fake_git_test.zig` runs the same effects on the fake and on real git and expects the
  same outcome, each test for a difference someone thought of. The fake does what git 2.54, the
  version it reports, does; where a newer git does otherwise, the test compares what both do,
  and what only one does against that one: a rebase whose pick a hook refused is continued with
  the changes added by git 2.56, and refused by git 2.54 and the fake until they are committed.
  `test/fake_git_random_test.zig`
  runs its fixed cases and then draws sequences of effects from three fixed seeds, three hundred
  effects each ([the fake git against git](architecture-testing.md)), as a session asks for them,
  from what the repository holds and now and then from what it doesn't, and takes a
  repository of the fake and one of git through each: after every effect both must end alike,
  with a result or an error of the same name, a diff with the same lines, and have the same
  status but for the shas and
  the time of the last fetch, or fail to read it with the same error. One step in twelve begins or ends a cause
  that lasts on both sides, of those the sandbox makes: an empty `index.lock` in git's folder, the
  repository's folder moved away, the remote's folder moved away, so the error an executor
  finds by looking is held against the fake's
  ([ADR 0165](adr/index.md#0165)), or a `prepare-commit-msg` hook that refuses a message holding
  a word, which the fake runs where git does: for a commit, a merge's commit, each commit a
  pick, a revert or a rebase by the sequencer makes, and a continue's, not for a `git am`. A
  merge it refuses waits with what it merged added, a pick or a rebase at the commit with its
  changes added, which a rebase goes on from only once they are committed, and a revert of one
  leaves them added with nothing waiting; or `rebase.backend = apply` in the repository's
  config, which makes the fake's rebase, as git's, apply each commit as a patch, as
  `git am --rebasing` does: a patch whose lines conflict stops conflicted, its markers naming it
  by its subject, and one that would overwrite a change or an untracked file stops not applied,
  with nothing conflicted, which a skip leaves out. One step in
  sixteen of the others runs a `git am` on both sides where both are at rest, of a mailbox whose
  first patch doesn't apply and whose second, if it has one, is applied or doesn't apply either
  ([ADR 0177](adr/index.md#0177)); half of them with `--3way`, whose first patch changes the
  first line of a file HEAD has from a text the repository holds with another first line, and
  stops conflicted, the files resolved kept past a continue where the second is not applied. One
  step in ten of the others makes, on both sides as a session asks for them, two commits that
  change a file's line and reverts the older or reorders them, or a commit on a branch and one
  beside it and merges the branch: each stops at a conflict, and the steps after it are taken
  while the file is conflicted, an add, a side taken, a continue and an abort among them, which
  the test holds it to. A difference the fake keeps is named in the test, with why, and ends its
  sequence; one that is not fails the test, which prints the sequence shortened to the steps
  that still part them
  ([ADR 0159](adr/index.md#0159)).
  The fake knows which files the last commit has from its files, so a
  write is a change of a file it has or a new file, and `.gitignore` leaves out only the files
  git doesn't track; what `.gitignore` holds follows the file.

## The states of the world

- **A state to start in, by the seed.** The simulator hands the fake a seed when a session
  starts. One session in three starts in the ordinary state: two repositories, both known, each
  with a remote of its own, the first on `main` with `feature-x` a commit ahead of it, both
  published, two changed files, two linked worktrees without a branch and a history of two
  pages with a tag `v1.0`, a third repository GitDesk doesn't know, `/work/plain`, with no
  remote, which the add dialog offers beside a folder that holds none, the welcome finished,
  an identity in git's config, and git 2.54.0 at
  `/usr/bin/git`. The others change
  it by the seed: the welcome is pending, git knows no identity, GitDesk knows no repository or
  has none current, or knows one whose folder is gone, which may be the current one,
  the repository has no remote, one not called `origin`, or a second, `upstream`, that it was
  forked from and `main` may track, is on a published or an unpublished branch or on a detached
  HEAD, has commits the remote lacks or lacks some of the remote's, tags on its newest commits,
  a stash of its branch, now and then over one without the marker, no worktrees, a clean
  tree, a merge, rebase, cherry-pick, revert or `git am` that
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
  ([ADR 0207](adr/index.md#0207)). Drawn apart as well is one of something, which tells a count
  of one from none and from many: the repository has a branch `x`, whose name has one character,
  or only one of its changed files, and the other repository, of one commit and one branch, has a
  tag `v0.1` on that commit and a new file `TODO` of one line. Drawn apart too are the
  workflows a repository is set up for, from one of the seed's own: one world in four has
  git-flow set up, with `develop` and now and then `feature/login` checked out
  ([ADR 0300](adr/0300-branches-follow-a-workflow.md)), one in three `feature-x` stacked on
  `main`, which may have moved on, so a restack has something to do, and now and then
  `feature-x` checked out in a linked worktree
  ([ADR 0299](adr/0299-a-branch-is-stacked-on-its-parent.md)), and one in three a submodule
  `vendor/lib`, initialised or not. HEAD's reflog holds where it was in the ordinary state: the
  clone, the commit of `feature-x` and `main` checked out again. The app core of each session is
  given a command line tool its app ships, so Install Command Line Tool… is offered.
  The worlds of a maker share the commits of the ordinary history, of each length and with or
  without a `.gitignore` (`Histories` of `test/fake_git/world.zig`): a commit never changes, so
  the first world that makes a history keeps it, and those after take it in place of making it.
- **A pull that rebases.** One world in three, drawn apart as the programs are, has a repository
  whose config asks a pull to rebase: its status says so (`pullRebases`), and its pull rebases
  onto what it fetched, which a change of a file git tracks refuses, as a rebase does. A pull
  that merges ends having fetched, with the changes in the way of its merge, as the executor
  tells them (`inTheWayOfMerge` of `test/fake_git/commands.zig`): each file its merge would
  refuse to overwrite is among them, so the merge that runs refuses none in git's words. A
  revert or a cherry-pick git refused, where HEAD did not move, ends with the changes in the way
  of its commits as the executor tells them (`refusedPicks`), and nothing waits of it.
- **Conflicts.** A merge, a pull's merge, a rebase, a cherry-pick, a revert, a reorder, a
  squash, a stash pop and a `git am` with `--3way` merge the files of three trees as git does
  (`mergeTrees` of `test/fake_git/repository.zig`): a file one side changed is as that side has
  it, one both changed alike is so, and one both changed otherwise is merged line by line as git's
  xdiff merges it (`merge` of `test/fake_git/text.zig`, held to git's by a test), or is conflicted
  where its lines conflict, a side deleted it, or it is a binary, a link or a submodule. The
  markers name the sides as git names them: `HEAD` and the branch merged, the commit picked by
  its sha and summary, `parent of` it for a revert, "Updated upstream" and "Stashed changes" for
  a stash. A command stops where its files conflict: the files it merged are in the index, and
  the repository in the middle of a merge, rebase, cherry-pick or revert. A rebase, a reorder and
  a squash pick their commits one by one, as git's sequencer does, from a HEAD that names no
  branch, which the branch names once the last is picked; a cherry-pick of several commits picks
  them so too. A continue commits the resolution with the message of the commit stopped at, or
  git's message of a merge or a revert, and goes on with the commits left, which may stop again:
  the continue is done, as a skip or a continue that stops at the next patch of a series is
  ([ADR 0187](adr/index.md#0187)). An abort goes back to the commit HEAD named as the operation
  began, the branch of a rebase checked out again; that of a `git am` sets the index back only
  while HEAD names the commit the am last stopped at, and else forgets the am.
  A rebase stopped at an `edit` step, which only a session's
  start and a change from outside make, refuses to go on while a change git tracks is not
  added. A stash pop is refused, and keeps the stash, when it would
  overwrite a change of the working tree to a file the stash holds, or an untracked file in
  the way. It merges the stash with the index, from the commit the stash was made on: where it
  conflicts, it leaves what it merged in the index and the conflicted file with no operation and,
  with no untracked file in the way, the executor drops the stash after git's pop; where it
  doesn't, the index is as it was. The fake's status names the operation
  as the executor does, `conflictsLeft` for the conflicts of the pop. Resolving a file,
  continuing and aborting go as in git; an abort without an operation that waits fails, as the
  executor's does, and a terminal gives such conflicts up as `git reset --merge` does. A command
  that needs a repository at rest, or an index without conflicted files, fails while one waits
  or a file is conflicted, but a merge, a cherry-pick and a revert, which git runs while a rebase
  or a `git am` waits. A session's start and a change from outside make commits whose texts
  conflict in `app.js`, and run the command that stops at them.
- **The branches of the remote.** The remote has branches of its own, which a fetch sees.
  Deleting a branch leaves the remote's unless the request asks for it; asked, a remote with a
  hook that declines, as the ordinary state's has, refuses one time in three, which keeps the
  local branch. The status lists each remote's branches as the last fetch saw them, with the
  one its HEAD names and the local branch that tracks each; a switch with `track` makes the
  branch from the remote's with it as its upstream, and refuses, making nothing, where the name
  is taken or the remote's branch is not there. A switch, with `track` or without, that git
  refuses over a change it would overwrite stashes the changes for the branch switched to,
  switches and pops them there, as the executor does, and the pop conflicts now and then.
- **Commands that change the history and the working trees.** Amending, resetting to a commit,
  reordering and squashing write commits again, which then differ from the remote's; a commit
  is checked out detached; tags are made and deleted; worktrees are added, opened and removed,
  and fail for one that is not there; an alias, the way diffs are shown and the settings are
  saved and read back with the app's state, an alias also removed, after which the toolbar names
  the repository open by the last part of its path, as the saved state holds no alias of it, and
  a prompt turned off by a confirmation's box;
  the remote is removed, and the repository settings read back the URL, the `.gitignore` and
  the name and email of the repository's own config, which its commits then have. A folder
  moved to the trash is gone from the fake's disk, as a repository's folder moved away is, with
  what a command left there: what reads it afterwards finds no folder, the linked worktrees of a
  repository in it keep folders that hold no repository, and a linked worktree in it is one the
  main one still lists, as git does until it is pruned.
- **What a failure left.** An effect the simulator fails, or whose call it cancels, and a
  transfer told to stop, leave what
  the world's `left` draws among its stages
  ([ADR 0159](adr/index.md#0159)): nothing,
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
  (ADR 0159, [ADR 0165](adr/index.md#0165)): the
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
  them: a file is edited or an edit taken back, a conflicted file is resolved as `git add` of
  it does, while an operation or a stash pop's conflict waits and no other git holds the
  index, which leaves it added and its conflict kept as resolved, someone
  pushes a commit to the remote's branch, the last commit is written again, a branch is made or
  checked out as `git switch` would, the
  changes are stashed, now and then without the marker, or the newest stash dropped, a commit is
  made, the newest commits get tags, a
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

## Payloads and invariants

- **Payloads.** For names such as `path` or `sha`, it says what a user could pick right now in
  the working tree the app shows, by where the value goes: the `path` of a form is a folder, that
  of a payload a changed file, and on a file of the commits selected in the history one of the
  files they change, whose diff's gutter names the commit selected; a `worktree` is one of the
  repository's, the main one first. The
  text of the filter of the changed files is none, one no path holds, or the start of the name
  of a change, as it is and in capitals, and an option of it any of the five (ADR 0153). The
  name of who the user is, the name of a branch or a tag the user makes and the description of a
  new repository are now and then of one character. The document of an issue's text, its
  description, its comment and New Issue's description, is of one to three blocks of any kind,
  opaque ones and a table's cells among them, at most two lists or quotes deep, some naming a
  block read, a cell in the header's row and column, the next or one further, of runs of plain
  words, of marks, of a trigger of the completion, of a table's row or of none, now and then with
  a link, and with nothing a reference refers to, which the read view alone names
  ([ADR 0303](adr/0303-an-issues-text-is-a-document-read-from-markdown.md),
  [ADR 0304](adr/0304-a-table-of-an-issues-text-is-cells-of-the-document.md)).
- **Invariants about the live state**, in `test/gitdesk_invariants.zig`, which the `check` hook
  of the `World` calls: a file is included in the next commit only while it is a change, a diff is
  expanded only while the diff of a file is shown, conflicted files exist only while the status
  names an operation, lines are picked only in the diff of a change while none does, a branch is
  published only while there is a remote, commits are moved by the keyboard only while no
  comparison is shown, with a place only while they are, and the repository's main views, and the
  menus and popovers over them, are shown only while a repository is open.
- **What the app core asserts**
  ([section 2](architecture-message-cycle.md),
  [ADR 0242](adr/0242-the-core-asserts-what-must-hold-where-it-holds.md)) is checked in every
  round and every session through the host, in the function that changes the model, before any
  invariant is: an assertion that fails ends the test's process at its line. So is what the
  library's runtime and host assert of their calls, windows, runs and mailbox
  ([uim's docs/architecture.md](https://github.com/brodo/uim/blob/main/docs/architecture.md),
  section 1). The test's output then
  holds Zig's panic line, which names the assertion, and its stack trace, and after them the
  session it ended in, which the simulator writes as the process aborts
  (uim's docs/architecture.md, section 5.1, "A process
  that ends in a session"); the tests install nothing for it. A seed of the exploration names
  its round, the places and seeds of its session's turns and its history, whose last entry is
  the message that failed, and runs again by `zig build test`, which reaches the assertion in
  the round of that number, or by the call of `S.exploreScheduled` it prints with its seed
  alone. A session on the scheduler names its
  seed and its history, whose last entry is the message that failed, and runs again by the
  call it prints, `S.courseScheduledWith(gpa, &maker, seed, 400, …)`, every time. A session on
  the host's threads, which fails on the core thread or an executor's, names its history for
  reading; every seed runs on the scheduler before any runs on threads, so an assertion that
  needs no race fails there first.
- **Invariants needing the world**, in the `check` hook itself: the status shown belongs
  to the working tree open in the current repository, which is one on disk. A file included in
  part is a change whose lines can be picked, not left out, with some lines picked and some not.
  A changed file shows as the filter says, which the check works out on its own, a file of
  the working tree that is selected shows, and the live state and the changes view say the filter
  hides every file exactly while there is a change and none shows (ADR 0153). The menu of the commit options has an item
  for each option, in their order, marked while the core holds it on, the commit form names and
  counts those on, and the request of a commit the runtime holds asks for an empty commit and for
  git's flags as they are on (ADR 0171). A branch just created is held for the checkout that
  follows it while a checkout of its window runs or the dialog that asks how a checkout treats
  the changes is open, and no longer. With nothing in flight, diffs are shown as the saved state
  keeps it, by the core, the diff settings and a diff shown, the defaults where the start
  couldn't read it. With nothing in flight, the core keeps nothing of a call, and its status
  equals the repository's, every field of it but its number, unless it is older than the first
  read since an effect last changed what a status holds, and then the core says its status is
  unread (ADR 0137); where no status was read since a command of git in its working tree changed
  it, and a read of it failed since, the core says so too. A read the user stopped, and a change
  by a command of another worktree or from outside, ask nothing of it. Then the main view draws
  what the repository holds, under a dialog, a menu or a popover as on top: the toolbar the
  branch checked out and the remote's ahead and behind; the sidebar an area for the changes,
  counting them, one for the history, one for the issues, counting the open ones the core read,
  with their open milestones under it, and one for the stash while there is one, a row for each
  local branch, marked current, default and published as git says, one for each branch of a
  remote the last fetch saw, and the worktrees while there are more than one; the changes view
  the changes git sees that the filter shows, in git's order and of git's kind, with a banner of
  the operation that waits and its conflicts; the history its title, the branch shown, else the
  current one, or the commit of a detached HEAD, and of the current branch git's count and every
  commit it loaded, as a shell reads the rows: git's log of HEAD in its order, the first page and
  each page after it, each commit's summary, author and description, its tags and whether a
  remote has it; the details of the commit selected, the one selected, its sha, summary,
  description, author and date as the core words them, and, of a commit of HEAD's history, its
  tags as git has them;
  the stash view the files of the stash; the area Issues the issues the repository keeps as the
  core read them, now or as a read answered them before a write, which a window keeps until it
  reads them again, a row for each issue its filter shows,
  once, a sub-issue under its parent where the list shows that and at the top where not, the
  detail of the issue selected, and under the list how many of the issues read are not pushed,
  while the status names a remote, and how many could not be merged. What HEAD is on and the branch checked out, whether
  there is a remote, the history's title, its commits after the first page, the details of a
  commit and which commits a branch of a remote reaches are held to the repository itself; the
  rest is held to its status, which the core's equals by then, and so holds the view models to
  the status alone. The diff a
  main view shows is one git gave of the file it names: what the fake answers now for what the
  core asked for last, or one the fake gave before, as a diff a read that failed after a command
  leaves as it was; its rows, in any layout, are the header of each of its hunks and its
  lines, each of the kind, the text and the numbers git gave it, and where it has none the view
  says why; the history shows none while it doesn't list every commit selected. The diff shown
  was asked for of what the view marks selected: the file of its row, of the working tree in the
  changes, of the stash in the stash, and of the commits the history's list marks, those of the tab
  of a comparison shown, in the history. The world hears each read of a diff (`heard`): git gave
  the diff shown for that file, and hiding white space as the model hides it where git answered
  such a read since the model last hid or showed it, or either way where it didn't, as a diff whose
  read after the change failed stays as it was. The history lists the files of the commits
  selected as git does, and marks those commits selected and no other. The world hears how each read of the
  first page of a branch's history and of a comparison ended, by the fake or failed by the
  simulator (`heard`), and keeps each with the call it was of and every answer given: the history
  of a branch not checked out starts with the first page git gave it last and counts its commits,
  and the comparison shown, both sides, is the one git gave last of the branch compared (ADR 0215).
  A read of a call that a newer call of its operation and its working tree replaced, the window's
  own refresh among them, reaches nobody, and counts for neither (`replaced`, from the calls
  handed to the world); a refresh of another window replaces none
  ([ADR 0287](adr/0287-latest-wins-of-one-subject.md)).
  The commits loaded after that first page are git's log from its newest, in its order. Properties
  of a step hold what a read that fails leaves as it was, from the picture the check before saw to
  this one (`checkStep`, [ADR 0285](adr/0285-a-world-may-hold-a-property-of-a-step.md)), in a
  window whose main view shows the same of the same working tree in both: the history of a branch
  not checked out lists what it listed before, or a first page git gave since, while it shows no
  search and no file's history, whose list the search's invariant holds; the comparison
  shows both sides as before, or as git gave them since; and the diff a main view shows is the one
  it showed before, or one git gave since, row for row. "Since" is since the last such step with
  nothing in flight, as an answer git gave before a picture may reach the core after it. What the
  view leaves out: whether the newest read came after the repository last changed; whether a diff
  shown is the newest; the tags and the marks of a remote of the commits of a branch not checked
  out loaded after its first page was read last; what is included in the next commit, which is the
  core's and not git's. The
  conflicts dialog then has a row for each conflicted file and one for
  each file resolved that the repository holds, in its order, none of them both (ADR 0173), each
  conflicted row counting the conflicts the file's markers mark where it has any, and
  continuing is withheld for the changes at an `edit` stop, in the app core's words, exactly
  while the repository is a rebase stopped at an `edit` step with a change of a tracked file
  and no conflicted file (ADR 0178, ADR 0185), beside the simulator's own check of `withheld`;
  the saved state knows the current repository and names the worktree open in it (ADR 0138). No
  notice and no error view reports `Internal` or a result that was refused. A window's notice says
  "The issues were not synced: …" exactly where the world holds that it does, after every event
  but in a window that closes or while the app quits (`test/fake_git/syncs.zig`): the world hears
  how each step of a sync ended, the sync and each answer to its question, by its call and its
  step, first heard first, and takes it once the calls the check is handed no longer wait for it,
  of a call no newer one replaced and of the working tree its window shows, as the core drops one
  of another. It keeps per window what the core does: whether the notice says so, which a sync
  that fails behind a fetch, a pull or a push makes so, but by a cancel, and a sync that goes
  through, Sync Issues' own among them, another working tree opened, or the same by another name,
  a window reopened, which has a new model, and another notice that takes its place end, a
  reopen told by the copy of the window's params the runtime makes for it, as the model's
  address may be the one of the model freed before it;
  and the working tree and the remote of its status whose last sync failed with
  `Remote.Failed`, behind which the next that fails so behind the background's fetch says nothing
  new. Once the core got every message the session
  sent (`settled`), the model's time is
  the one the world gave last where the run it was posted for is on still, as the runtime refuses
  a post only for a run that is off and turns no run on again under its id, so a core that
  ignores a minute it got is caught; and otherwise the one the check last saw or any the world
  gave since, as the time a run of `Clock.Minute` posts reaches the core after the world gave it,
  or never, where a message queued before the post turned the run off. Those given before the
  one held are let go of. The world reads the run's id from the runtime as it posts, where the
  source has one run on, as `Clock.Minute`, a source of the app, has.
  A row
  of the history shown says how long before the model's time its commit was written, the detail
  of an issue when the issue and each of its comments were, and the
  remote's button when the repository was last fetched, as its status says: "just now" under a
  minute and for a time after it, the whole minutes, hours or days below seven days, a date from
  then on and while the model has no time, and "Never fetched" without `FETCH_HEAD`
  (ADR 0152, ADR 0158). These, the repository the toolbar names and whether the commit form
  says it amends hold for the main view under a dialog, a menu or a popover as for one on top:
  the check reads every entry of the event (ADR 0169). The check reads each window that shows
  a view, with the model of its own: before, while the start runs, it holds nothing. Two windows
  never show one repository, and the saved state knows the repository each window shows, with
  the worktree it has open
  ([ADR 0236](adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md)). The saved
  state of the world names the windows a quit saved, one or two of the ordinary state's, or none,
  so a session starts with several windows; `State.Windows` sets them.

## Costs, the time and sources

- **A cost that grows.** The world measures the bytes the app core holds, through an allocator
  that counts them, against its windows and the rows their views show, every item of a list in
  an open view's model (`Core.measures`). The commits a window's history loaded and the rows of
  the diff its selection holds count whole and whatever the window shows: a model carries a page
  of them, and the window keeps the commits while another area is shown, and the diff of the
  commits selected while a tab of the comparison that doesn't list them is, to show them again
  ([ADR 0144](adr/index.md#0144)). The bytes are those of the whole app and no window's
  share of them: most are the app's own, its settings and its list of repositories. Past the
  first 96 checks of a session, the start of the app and of its repository, the bytes may not
  double and grow by 16 KiB over 96 checks while the windows and rows stay as many
  (`Core.growth`). The brief exploration finds no such growth.
- **The work of an event.** Per view, the rows the view models of the events since the last
  check held may be the rows that changed in them and 16 more, as many as a dialog shows of its
  own (`Core.workOf`). The views whose models hold more, built again with each event though
  nothing in them changed, are left out, each with the issue that says why (`Core.unbound`):
  the history, the changes and the stash, the dialogs that pick a branch and the sheet Review
  Branches, which list every branch, and the area Issues and the sheet New Issue, which list
  every issue, and the settings, the menu of templates and the sheet Custom Tools, which list
  every template and every tool the person added. The view models built are not held to those
  that changed: the runtime builds every view model of every window with each event.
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
  starts `AutoFetch` when the exploration says it is due (ADR 0157). The simulator ends a run of
  `Folder.Watch` by itself now and then, as `Watcher.run` ends one where it can't watch its folder
  (`src/exec/watcher.zig`), with `Git.Failed`, any other error an effect can end with, or none;
  the world implements no `ended`, as GitDesk's one error with data, `Git.TooOld`, is the core's.
  The app core has no `onSourceEnded`, so the model doesn't change, and the watcher stays off
  while the same working tree is open: the invariants are held while it is. `Fetch.Due` and
  `Clock.Minute` run by `uim.host.every`, whose runs the simulator never ends.
