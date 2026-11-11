# Messages from the shell name the view stack revision they were sent for

Every `Shown` event carries a revision that changes whenever the view stack changes. The shell
passes it back with each action, form edit and list query, and the core refuses a message sent
for an older revision.

The shell and the core run on different threads ([ADR 0006](0006-one-core-thread-events-by-callback.md)),
so a click is queued while the core may already be showing something else. Action names such as
`dialog.submit` are shared by many dialogs. Without a revision, the second click of a double
click lands on whichever dialog the first click opened, and can confirm it.

## Considered options

- **A revision for every `Shown` event.** Progress reports and file-watcher updates arrive many
  times a second, and each would invalidate the clicks in flight.
- **Unique action names for every view.** The shared names are what lets one shell component
  serve every dialog, and a list query would still have no way to say which view it is for.
- **The shell disables its controls after a click until the next event.** Three shells would
  each have to get that right, and the core couldn't verify it.

## Consequences

- A stale message is dropped without telling the user. They act again on what they now see.
- Form edits go through the runtime, which also refuses an edit for a form no open view has.
- A click sent while only the data of the same views changed is still checked the usual way:
  the action must be available in the current state.
