# Progress data has a type

The type is an effect's, not an operation's
([ADR 0060](0060-an-operation-is-steps-the-app-core-orders-and-an-executor-runs-one-effect.md)).
The rest stands.

A request in flight reports progress with data, such as a phase and a percentage. The machine
declared no type for it, so it was the last value without one:
[ADR 0025](0025-the-typed-core-has-one-context-and-no-dynamic-values.md) leaves no dynamic values
in the core.

An operation names the type of its progress data with `progress`, like `request`, `result` and
`subject`. `uim-gen` writes `Progress = union(Operation)`, and the `progress` function of the
runtime and the `onProgress` hook take it. An operation without `progress` reports progress
without data.

The data comes into the core from an executor or a shell, so it is checked like a payload: a
report that doesn't match is `Rejected` and reaches no hook.

## Considered options

- **No data until a type is needed.** Nothing to add to the format, but GitDesk's clone already
  shows a phase and a percentage.
- **One progress type for the whole machine.** Simpler, but every operation would share one
  struct, and the format types every other value of an operation per operation.
- **Keep `std.json.Value` for progress only.** The one dynamic value would keep the JSON code in
  the core and JSON text on the C ABI.

## Consequences

- GitDesk's cancellable operations declare `progress: "Progress"`.
