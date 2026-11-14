# The machine file is written in Ziggy; JSON stays for schemas, runtime data and the C ABI

> [ADR 0036](0036-the-machine-is-written-in-zig-and-the-core-gets-simpler.md) replaces the Ziggy
> syntax: a machine is written in Zig, and the Ziggy loader is gone. What stands is that the
> machine has a syntax of its own with comments, apart from JSON, and that the format's concepts
> are those of [ADR 0002](0002-own-ui-machine-format.md).

On the C ABI, events and the values the machine has a schema for are C structs since
[ADR 0017](0017-how-a-value-crosses-the-c-abi.md), and the embedded
JSON Schemas are Ziggy schema types and runtime data is typed since
[ADR 0024](0024-machine-types-are-written-in-ziggy-schema.md); the rest stands.

A machine file is a [Ziggy](https://ziggy-lang.io) document. Objects whose keys the format defines
are structs, and maps keyed by names the machine chooses are dictionaries, so the two look
different in the file. Ziggy also has comments, trailing commas and multi-line strings, which a
hand-edited file of GitDesk's size uses. This replaces the JSON syntax of
[ADR 0002](0002-own-ui-machine-format.md); the format's concepts stay as they are.

The loader turns the Ziggy document into the JSON tree it walked before. The schemas embedded in
a machine are still JSON Schema, runtime data is still JSON values, and the C ABI still carries
JSON text.

## Considered options

- **Staying with JSON.** It needs no dependency and every tool reads it. It has no comments, no trailing commas and no multi-line strings, and a view looks the
  same as a map of views.
- **ZON.** Zig's standard library parses it, and it has comments. It has structs only: a name such
  as `dialog.submit` or `$ref` is written `.@"dialog.submit"`, and a key the format defines looks
  the same as a name the machine chooses.
- **Ziggy's schema language for the embedded schemas.** It has no `minimum`, `minLength` or
  `const`, which GitDesk's machine uses, and the runtime would need a new validator beside the
  JSON Schema one.
- **Ziggy on the C ABI.** The shells have no Ziggy parser; each of their languages has a JSON one.

## Consequences

- The library depends on the Ziggy package, which is at 0.3.0 and not yet stable.
- A struct key can't contain `$`, so the root's `$defs` is written `.defs`. `$ref`s still say
  `#/$defs/Name`.
- Ziggy 0.3.0's dynamic value doesn't say whether a struct or a dictionary was written, so the
  loader can't enforce the convention. It is kept by hand.
- The loader rejects what the JSON tree can't hold: enum literals, tagged unions, `nan` and `inf`.
  It also rejects a dictionary key with a backslash.
