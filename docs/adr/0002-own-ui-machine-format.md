# The UI is a declarative machine in GitDesk's own JSON format

The JSON syntax of the machine file is replaced by
[ADR 0036](0036-the-machine-is-written-in-zig-and-the-core-gets-simpler.md); the format and its
concepts stand.

Navigation, availability, forms and error routing are described in a hand-edited file
([docs/ux/gitdesk-ui.ziggy](../ux/gitdesk-ui.ziggy)), which the core checks and runs. They are not
coded in the shells or in core code. The format is GitDesk's own because the concepts the UI needs
must be built in, not encoded as extra states. Those concepts are views and a view stack, actions
with availability rules, payloads, forms and "go back".

## Considered options

- **Amazon States Language.** This was tried first. About half of the resulting 279 states were
  plumbing: availability guards, a navigation memory, and error clearing. No existing ASL runtime
  fits a Zig core:
  - The Python ones don't execute `Catch` or `BooleanEquals`.
  - The AWS ones only run AWS resources.
- **SCXML.** It has statecharts with nesting and history, but its event data is untyped and its
  runtimes are C++ or Java.
- **XState.** It has typed events and a `can()` query, but the types exist only in TypeScript and
  the runtime is JavaScript.
- **An imperative `update` function in the style of Crux.** It would work, but rules in code lose
  the checkable, declarative description of navigation and availability.

## Consequences

GitDesk owns the format's spec, checker and runtime. To keep the language small, it reuses
existing notations where they fit:
- Conditions use ASL's choice-rule syntax.
- Payloads, live state, and requests and results use JSON Schema.
