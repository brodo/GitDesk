# One foreground request at a time, background tasks beside it, versioned status snapshots

The foreground rule below is replaced by [ADR 0010](0010-operation-modes.md); tasks and
versioned snapshots stand.

A user action can have at most one request pending, and further actions are blocked until it
resolves. Tasks declared in the machine run as background requests beside it. `AutoFetch` is an
example; the core's timers start it. Background requests never navigate, and their errors appear
as notices, not dialogs. Results can arrive out of order, so executors number the status
snapshots of each repository and the core ignores a snapshot older than the one it holds. The
core also drops the outcome of a request that was made for another repository than the current
one, because the user may switch repositories while it runs.

## Considered options

- **Several foreground operations at once.** Users could start conflicting git operations, and it
  would be unclear where the machine navigates when each one finishes.
- **No background work.** Then there is no automatic fetch, and the remote status goes stale.
