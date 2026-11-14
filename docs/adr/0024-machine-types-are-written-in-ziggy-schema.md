# The machine's types are written in Ziggy schema, and the core works on them

> [ADR 0036](0036-the-machine-is-written-in-zig-and-the-core-gets-simpler.md) replaces the types
> file: a type is a plain Zig type, and the constraints that doc comments kept are gone. What
> stands is that every value has a named type, that the core works on those types and not on
> dynamic values, and that a machine is always compiled.

The values a machine describes (state, params, payloads, view models, list items, requests,
subjects, results, error data, notification data and form fields) get their types from a
[Ziggy schema](https://ziggy-lang.io) file beside the machine file, not from JSON Schema embedded
in it. The machine names a type where it used to embed a schema, for example
`.payload = "MergeFields"`. This replaces the JSON Schema that
[ADR 0018](0018-the-machine-file-is-written-in-ziggy.md) kept.

The values that cross the C ABI as structs ([ADR 0017](0017-how-a-value-crosses-the-c-abi.md)) are already limited to objects of strings,
booleans, integers, numbers, string enums, nested objects, arrays and `$ref`s, and every schema of
GitDesk's machine fits that limit. Ziggy schema's types (`bytes`, `int`, `float`, `bool`, `[]T`,
`{:}T`, `?T`, closed structs, unions and named types) are that set, written natively. The
`$ref`s, `required` lists, `additionalProperties: false`, `["string", "null"]` and `.defs`
of the machine file go away, and doc comments replace `description`.

A machine is always compiled; none is loaded at run time. So the core works on the Zig types
`uim-gen` writes from the types file, not on `std.json.Value`: the runtime is generic over the
generated machine, and the state, params, payloads, requests, results, view models and the rest
are Zig structs from the app core through the runtime to the executors. The C structs of the
header are the same `extern struct`s, so a value crosses the ABI without being converted. This
replaces the `std.json.Value` that the first C structs and ADR 0021 kept inside the core.

## TODO: constraints

Ziggy schema has no constraints. GitDesk's machine uses `minLength: 1` 88 times, `minimum: 0`
14 times, `minimum: 1` 4 times (line numbers, the number of a pull request, a page size),
`minItems: 1` 7 times (the `shas` of commit operations) and `const` once (the `from` param that
is always `"default"`). Where they go is not decided yet: checks in the app core, a uim
annotation on the field, or nowhere.

Until that is decided, the conversion keeps each constraint as a doc comment on its field, in one
fixed form, so that the next decision starts from a complete list:

```
struct Hunk {
    /// constraint: minLength 1
    path: bytes,
    /// constraint: minimum 0
    hunk: int,
}
```

A constraint on the items of an array says so: `/// constraint: items minLength 1`. A `const`
becomes a union with one case and also gets its comment. `grep -rn "constraint:"` lists every
place.

## Considered options

- **Keep JSON Schema.** It has the constraints, and editors read it. The
  machine file keeps most of its boilerplate, and the generators keep carving a type subset out of
  a language that holds much more.
- **Ziggy schema inside the machine file.** It is its own language, not a Ziggy document, so it
  could only be embedded as strings, which `ziggy fmt` and the Ziggy language server don't read.
- **Keep `std.json.Value` inside the core and validate it against the Ziggy types.** The runtime
  stays one non-generic type and could run a machine loaded at run time, which no app needs. It
  needs a validator for every type, conversions at the ABI and in every typed executor, and checks
  in debug builds for what the app core builds, all of which the compiler does instead.

## Consequences

- The compiler checks what the app core and the executors build. The debug-build checks of
  [ADR 0017](0017-how-a-value-crosses-the-c-abi.md) and the adapters of
  [ADR 0021](0021-uim-gen-writes-typed-zig-executor-interfaces.md) go away.
- The runtime checks only what a type can't hold: a value that comes in over the C ABI with an
  enum value out of range, a `NULL` string or text that isn't UTF-8.
- `uim-gen` turns conditions and invariants into Zig code over the typed state; it already checks
  the paths they read.
- The simulator makes random values from the types instead of from schemas.
- Every type has a name, including view models and their nested objects, so the generators no
  longer invent names for inline objects.
- A field of type `any` is the only dynamic value left. Where GitDesk's machine has an open object,
  such as a form's `values`, it becomes `{:}any` or a named struct.
- `?T` can't tell null from left out. The C ABI already reads both as left out.
- A union whose cases carry no payload is a C enum. Unions with payloads are rejected until a C
  layout is chosen for them.
- Tests generate their machines at build time instead of loading them from strings, and a machine
  file can no longer be run without a build.
- The runtime is generic over the machine, which costs compile time and binary size per machine.
- The library depends on Ziggy's schema parser as well, at 0.3.0 and not yet stable.
