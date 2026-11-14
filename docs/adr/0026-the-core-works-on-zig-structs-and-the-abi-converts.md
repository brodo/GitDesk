# The core works on Zig structs, and the C ABI converts them

[ADR 0024](0024-machine-types-are-written-in-ziggy-schema.md) makes the core work on the types
`uim-gen` writes and says the C structs of the header are those types. This decides which Zig
types the core uses and how the generated code reads them.

- **Zig structs in the core.** The state, params, payloads, requests, results, view models and
  the rest are plain Zig structs: `[]const u8`, `[]const T` and `?T`, as `uim-gen` writes them for
  the executors today. The `extern struct`s of the header are only the ABI's. The copy functions
  of [ADR 0025](0025-the-typed-core-has-one-context-and-no-dynamic-values.md) turn a C struct
  into a Zig struct, and `uim-gen` writes the functions that turn a Zig struct into a C struct in
  the buffers of an event. This replaces ADR 0024's "the C structs of the header are the same
  `extern struct`s, so a value crosses the ABI without being converted".
- **One generated file.** `uim-gen` writes the machine's tables, its enums, its Zig types, its C
  structs, `Context`, `Payload`, the hook unions and its conditions into one Zig file. The
  executors use the same types.
- **Conditions as code.** `uim-gen` writes every condition of the machine as a Zig function over
  the typed state. A path is resolved when the code is written. A step through a `?T` that is
  null makes a comparison false, as a missing variable does. A comparison on a value of another
  type is `false`.
- **`IsNull` on `?T`.** A `?T` can't tell null from left out. `IsNull: true` holds when the path
  up to the last field exists and that field is null; a missing parent makes it false.
- **Frame params.** An open view holds its declared params struct, a case of `ViewParams =
  union(View)`. A condition that reads `$.params.x` where the view isn't known, as in a global
  action's `when`, reads `x` of whichever view is on top, and finds nothing in a view that
  doesn't declare it.
- **One type per list name.** The items of a list have the same type wherever its name appears,
  so `Items` is a union over the list names. The checker refuses a machine where they differ.
- **No machine is loaded at run time.** The loader, the checker and the generators are the
  compiler of `uim-gen`. The module an app links has the tables, the runtime, the host, the C ABI
  and the simulator, and neither the loader nor a Ziggy parser.

## Considered options

- **The `extern struct`s in the core.** Nothing is converted at the ABI, but the app core and the
  executors write `has_x` flags and pointer-and-count pairs, and a `{:}T` is an array of entries.
- **A `Context` per open view** instead of its params struct. Conditions read it without a switch,
  but the hooks get a struct with every param name in it instead of the view's.
- **`IsNull` as `Not IsPresent`.** Simpler, but a path whose parent is missing would hold, which
  goes against "a comparison on a missing variable is false".

## Consequences

- A value crosses the ABI with one copy in each direction. Events reuse their buffers as before.
- A machine can only be run after a build. The tests of the runtime, the host and the simulator
  generate their machines at build time; the tests of the checker still read strings.
- The JSON form and its JSON Schema stay for the Python prototype.
