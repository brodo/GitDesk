# The machine's types are written in Ziggy schema

The values a machine describes (state, params, payloads, view models, list items, requests,
subjects, results, error data, notification data and form fields) get their types from a
[Ziggy schema](https://ziggy-lang.io) file beside the machine file, not from JSON Schema embedded
in it. The machine names a type where it used to embed a schema, for example
`.payload = "MergeFields"`. This replaces the JSON Schema that
[ADR 0018](0018-the-machine-file-is-written-in-ziggy.md) kept.

The values that cross the C ABI as structs (ADR 0019) are already limited to objects of strings,
booleans, integers, numbers, string enums, nested objects, arrays and `$ref`s, and every schema of
GitDesk's machine fits that limit. Ziggy schema's types (`bytes`, `int`, `float`, `bool`, `[]T`,
`{:}T`, `?T`, closed structs, unions and named types) are that set, written natively. The
`$ref`s, `required` lists, `additionalProperties: false`, `["string", "null"]` and `.defs`
of the machine file go away, and doc comments replace `description`.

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

- **Keep JSON Schema.** It has the constraints, and the Python prototype and editors read it. The
  machine file keeps most of its boilerplate, and the generators keep carving a type subset out of
  a language that holds much more.
- **Ziggy schema inside the machine file.** It is its own language, not a Ziggy document, so it
  could only be embedded as strings, which `ziggy fmt` and the Ziggy language server don't read.

## Consequences

- The runtime validates JSON values against Ziggy types with its own validator; Ziggy's validates
  Ziggy documents only. It replaces the JSON Schema validator and is smaller.
- Every type has a name, including view models and their nested objects, so the C and Zig
  generators no longer invent names for inline objects.
- `?T` can't tell null from left out, on the JSON side too. The C ABI already reads both as left
  out.
- A union whose cases carry no payload is a string in JSON. Unions with payloads are rejected until
  a JSON form is chosen for them.
- `uim-gen --json` writes JSON Schema made from the types, for the Python prototype and for
  editors.
- The library depends on Ziggy's schema parser as well, at 0.3.0 and not yet stable.
