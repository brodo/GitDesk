# Events and values with a schema cross the C ABI as structs generated from the machine

Since [ADR 0024](0024-machine-types-are-written-in-ziggy-schema.md) the core works on the
generated types, not on JSON values, and every machine is compiled, so nothing is converted at
the ABI and no value crosses as JSON text; the rest stands.

An event reaches the shell as a C struct, not as JSON text. The values the machine has a schema
for (the params of a view, the payload of an action, the payload of an effect and its result)
cross as C structs too. `uim-gen` makes those structs of the schemas and writes one C header per
machine: the functions, the event structs, a constant for every view and operation, and the
structs. So a shell gets its types and constants from the header instead of parsing text and
writing its models by hand. This replaces the JSON text that
[ADR 0018](0018-the-machine-file-is-written-in-ziggy.md) left on the C ABI.

A value with a schema is passed in a `const void *`. The `view_id` of a `shown` event and the
`op_id` of an effect say which struct it points to, and the shell passes them back with `gd_send`
and `gd_resolve`. Inside the core nothing changes: the runtime, the app core and the executors
work on JSON values, and the structs are written and read at the ABI.

Lifetime and ownership are those of [ADR 0017](0017-strings-across-the-c-abi.md).

## Considered options

- **JSON text everywhere.** It needs no generator, and every shell language has a parser. Each
  shell parses every event and writes a model for every payload, params and result by hand, and
  nothing tells it when the machine changes one.
- **A generic tree of tagged values.** It needs no generator either and avoids parsing, but the
  shell still walks untyped data and looks properties up by name.
- **One exported function for each action with a payload.** The compiler would check the payload's
  type. GitDesk's machine would add about 39 exports, one per payload, and each machine would
  have its own set of functions. The ABI stays the same ten functions for every machine and the
  header small.
- **Ziggy text.** See [ADR 0018](0018-the-machine-file-is-written-in-ziggy.md): the shells have no
  parser for it.

## Consequences

- The library has a header generator and converts at the boundary: a value is written as a struct
  on its way out and read into a JSON value on its way in, where the runtime checks it against
  its schema as before.
- Only part of JSON Schema becomes a struct: objects of strings, booleans, integers, numbers,
  string enums, nested objects, arrays of those and `$ref`s to `$defs`. A schema that holds
  anything else crosses as JSON text as a whole, and `uim-gen` says so. Every schema of GitDesk's
  machine is inside that part.
- A property that is optional or nullable is a `has_x` flag and a field. For a property that is
  both, a struct can't tell null from left out; it is read as left out.
- The compiler doesn't check what a `const void *` points to. A shell that passes the wrong struct
  for a `view_id` or an `op_id` is caught only as far as the value then fails its schema.
- `gd_send` takes the `view_id`, because the same action name may have another payload in another
  view. An action sent for a view that isn't on top is rejected.
- The header is generated at build time and not checked in. Tests read it as a C compiler does and
  compare the size and field offsets of every struct, and the constants, with the Zig side.
- The view model, the items `gd_slice` returns, the subject of an effect, the fields of `gd_edit`
  and the data of `gd_notify` have schemas too ([ADR 0022](0022-every-value-crossing-the-abi-has-a-schema.md)),
  so they cross as structs like the others. `gd_slice` returns a window of items, and the list and
  the view say what they are; the notification kind and the form name say what `gd_notify` and
  `gd_edit` take.
- A machine that is loaded at run time rather than compiled has no structs, so its values with a
  schema cross as JSON text.
