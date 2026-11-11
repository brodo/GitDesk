# Views name what they require and are left when it is gone

A view can declare `requires`: a condition and where to go when it stops holding. The runtime
checks the top view before it shows it and navigates by itself, so `StashView` goes back to
`ChangesView` when the stash is dropped in a terminal.

## Considered options

- **Stay, with an empty state and guarded actions.** Nothing moves without a click, but the user
  is left on a view with nothing to do, and every such view needs its own guards.
- **Let the executor fail.** The user learns it from an error dialog after clicking.

## Consequences

- The UI can change views without a user action, but only on a view that says so in the machine file.
- Only the top view is checked, and nothing moves while a blocking request is awaited.
