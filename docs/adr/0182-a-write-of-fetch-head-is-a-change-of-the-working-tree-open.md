# A write of `FETCH_HEAD` is a change of the working tree open

The watcher takes what git writes beside a change that matters for no change, and `FETCH_HEAD`
is among it ([ADR 0136](0136-the-executors-watch-the-working-tree-and-a-task-waits-for-a-change.md)).
The status carries the time `FETCH_HEAD` was last written, and the remote's button words it
([ADR 0152](0152-a-time-is-worded-by-how-long-ago-it-was.md)), which says that a fetch made
outside GitDesk counts. A `git fetch` in a terminal that brings nothing new writes `FETCH_HEAD`
and no reference: the watcher starts nothing, and the button goes on saying the time of the
fetch before until something else reads the status.

`FETCH_HEAD` is a working tree's own: the one of a linked worktree is in its git folder
(`.git/worktrees/<name>/FETCH_HEAD`), which is inside the git folder the worktrees share, and
the watcher sees it under both
([`test/exec_test.zig`](../../test/exec_test.zig), "the status says when FETCH_HEAD was last
written").

- **A write of the `FETCH_HEAD` of the working tree open is a change.** In the git folder of
  that working tree, `FETCH_HEAD` is not noise; `ReadChanges` reads the status, and with it the
  time of the last fetch.
- **The `FETCH_HEAD` of another working tree is noise**: in the git folder the worktrees share,
  where that is not the working tree's own, `FETCH_HEAD` and `worktrees/<name>/FETCH_HEAD`; and
  in the working tree's own, when it is the shared one, `worktrees/<name>/FETCH_HEAD`. A fetch
  in another worktree that changes no reference changes nothing the status of this one shows.
  `noise` is given which git folder a path is in.
- **GitDesk's own fetches stay covered.** `Op.Fetch` and `Op.Pull` read the status after their
  commands, so a write of `FETCH_HEAD` their read began after starts nothing. One whose event
  reaches the watcher after that read began costs a read more, as a reference a fetch moves
  does. The status read writes nothing (`GIT_OPTIONAL_LOCKS=0`), so nothing loops.
- **A test against git** in `test/watch_test.zig`: a `git fetch` from outside that changes no
  reference starts `ReadChanges`, and the status read then has a newer `lastFetched`; one in a
  linked worktree starts nothing for the main one. This also tries that git writes
  `FETCH_HEAD` on a fetch with nothing new, in the main worktree and in a linked one
  ([`test/watch_test.zig`](../../test/watch_test.zig), "a fetch that brings nothing new writes
  FETCH_HEAD, in the main worktree and in a linked one").

## Considered options

- **Leave `FETCH_HEAD` noise**, as now. The button is stale after a fetch in a terminal with
  nothing new, until the next status read: an operation, `app.activated`, or a change. The
  next one usually comes when the user returns to the app, which `app.activated` reads.
- **Every `FETCH_HEAD` is a change**, whichever working tree's. A fetch in another worktree
  costs a status read that shows nothing new.
- **A lighter read of the time of the last fetch alone** on a write of `FETCH_HEAD`: a task,
  an operation and an effect of their own, for one `stat`. `Op.RefreshStatus` reads it with
  the rest, and a fetch from outside is rare.
- **The minute's tick reads the time of the last fetch.** `Clock.Minute` posts the time and
  starts no call ([ADR 0158](0158-a-source-posts-the-time-and-a-message-carries-none.md)); a
  read each minute is the polling ADR 0136 refused.

## Consequences

- To undo: put `FETCH_HEAD` back among the noise in `src/exec/watcher.zig` and drop its test;
  nothing else follows from it.
- ADR 0136 lists `FETCH_HEAD` as noise only for the other working trees; `docs/architecture.md`
  says so where it says what the watcher leaves out.
- A periodic fetch (`AutoFetch`, every five minutes) with nothing new may cost a status read
  more, when the event of its write reaches the watcher after the read of its call began
  (FSEvents batches events for up to 100 ms).
- A fetch from outside with nothing new costs a whole `Op.RefreshStatus`: the status, the diff
  shown and the comparison.
- The simulation is unchanged: `disturb` marks the repository changed whatever it did
  (`test/fake_git/outside.zig`), a fetch with nothing new among it, and the world starts
  `ReadChanges` for it.
