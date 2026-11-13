# Every value that crosses the C ABI has a schema; the ones the core builds are checked in tests

Since [ADR 0024](0024-machine-types-are-written-in-ziggy-schema.md) these schemas are Ziggy types
and the compiler checks the values the core builds, so the checks in debug builds, tests and
simulations go away; values that come into the core are still checked for what a type can't
hold.

The machine file gets schemas for the values that still cross the C ABI as JSON text: a view's
`view_model` and its `lists` (the item of each list window `slice` returns), an operation's
`subject`, the data of each `notify` kind under a top-level `notifications`, and each form's
`fields`. They become structs like the other values with a schema (ADR 0019).

Values that come into the core (notify data, form fields) are always checked, like payloads.
Values the core builds itself (view models, list items, subjects) are checked in debug builds,
tests and simulations, not in release builds, because a view model is built for every `Shown`
event.

## Considered options

- **Check every value in release builds too.** Safer against an app-core bug, but it validates a
  whole view model on every event, and a wrong view model is a bug that tests and simulations
  catch.
- **Schemas only for view models and lists.** Those are what shells read most, but subjects,
  notify kinds and form fields would stay the last JSON text on the ABI.

## Consequences

- `app_notify` takes a kind the machine declares; an unknown kind is rejected.
- A release build trusts the app core for the shape of its view models.
- The shells parse no JSON for anything the machine describes.
