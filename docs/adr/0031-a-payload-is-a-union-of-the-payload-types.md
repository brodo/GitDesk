# A payload is a union of the payload types

[ADR 0025](0025-the-typed-core-has-one-context-and-no-dynamic-values.md) has `uim-gen` write one
`Payload` struct with a `?T` field for every payload field name. The C ABI reads a payload as the
struct of its type and then spreads it over that struct, and the runtime checks field by field,
by name, what the type had already said: that nothing required is missing and nothing undeclared
is set. `Schema.properties` and `Schema.required` are in the tables for that check alone.

`uim-gen` writes `Payload` as a tagged union with one case per type that an action names as its
payload, and `none` for an action without one. This replaces the "Payload" point of ADR 0025.

- **The runtime checks the case.** A payload whose case isn't the type the action declares in the
  top view is rejected. Nothing is checked per field.
- **`$.payload.x` reads the case.** A route or a condition reads `x` of whichever case the
  payload is, and finds nothing in a case without it, as `$.params.x` does for a view
  ([ADR 0026](0026-the-core-works-on-zig-structs-and-the-abi-converts.md)).
- **The context stays a struct.** The fields of the payload's case are copied into the `Context`
  by name, as before.

## Considered options

- **`union(Action)`,** like `Request = union(Operation)`. An action name can carry another type
  in another view: in GitDesk's machine `dialog.submit` carries three and `commit.drag` two.
- **A case per view and action.** The case would say which action it is, but the union would have
  a case for every action of every view, most of them `void`.
- **Keep the struct.** No change to the app cores, but the typed value is taken apart and checked
  again on every `send`.

## Consequences

- `Schema` is the index of a type; `properties`, `required` and `payloadProblem` go.
- The C ABI builds the case from the struct it read, without spreading it.
- An app core that reads `call.payload` switches on its case.
- The simulator makes a payload by its type, not field by field.
