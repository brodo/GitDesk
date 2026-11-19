# A shell asks for a fresh status with an action

A shell tells the core that the app became active again by sending the global action
`app.activated`, which starts `Op.RefreshStatus`. The executors also watch the working tree
([ADR 0136](0136-the-executors-watch-the-working-tree-and-a-task-waits-for-a-change.md)).

- **`Op.RefreshStatus` is a concurrent operation with an executor.** Its subject is the current
  repository ([ADR 0060](0060-an-operation-is-steps-the-app-core-orders-and-an-executor-runs-one-effect.md)),
  which it only reads, so it starts beside a call of that repository that runs
  ([ADR 0081](0081-a-call-that-only-reads-its-subject-takes-no-turn.md)). It reads a status
  snapshot, which the app core takes like the status of any result.
- **It reads the diff that is shown again.** The request holds the request of the diff of the
  working tree that is shown, as it is shown, expanded or not. The executor reads it if its
  file is still a change. The app core drops the diff if another file was selected meanwhile,
  or if a newer request read the diff that is shown
  ([ADR 0047](0047-a-reducer-gets-its-request-and-an-action-has-the-types-of-its-case.md)).
- **It is an action of the views of a repository.** A dialog doesn't offer it, and a shell
  sends it only while the `shown` event lists it, like any action. A failure is a notice.
- **The window that becomes key sends it, as `window.activated`**
  ([ADR 0217](0217-each-repository-opens-in-a-window-of-its-own.md)): coming back to the app
  makes its front window key, and the other windows have their watchers.

## Considered options

- **`gd_notify` with the kind `status`.** A notification carries a `Status` into the app core;
  it is how a watcher inside the core reports what it read. A shell has no status to pass, and
  a notification can't start work: `onExternal` is a hook of the pure app core and returns
  nothing.
- **A notification kind `activated` without data.** The app core would learn of it and could
  still not run git. A task whose `when` reads a flag the notification sets would need a timer
  that polls.
- **A function `gd_refresh` beside the library's.** It would run the status executor and post
  the result as a `status` notification. It needs the host of the core, which a project is not
  handed, a thread of its own that `gd_destroy` knows nothing of, and a declaration the
  generated header doesn't have.
- **A task the shell starts.** A task never navigates and belongs to no view, which fits. The
  C ABI has no function that starts one: tasks are started by the host's timers.

## Consequences

- While a dialog is open, the action is not offered; the wait for changes from outside reads
  the status all the same (ADR 0136).
- The watcher of the executors reaches the core through a task, not a `status` notification:
  the C ABI hands a project no host to post one with.
