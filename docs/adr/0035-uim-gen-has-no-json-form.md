# uim-gen has no JSON form

`uim-gen --json` wrote a machine as JSON, with a `$ref` where it names a type and the JSON Schema
of every type under `$defs`. The loader built that form first and read the machine from it, and
`zig build json` kept a copy of GitDesk's machine checked in for the Python prototype.
[ADR 0029](0029-the-python-prototype-is-frozen.md) kept the form and the build step for as long
as the prototype is there.

The JSON form goes now. This replaces that consequence of ADR 0029.

- **The loader reads the machine file.** Where the machine names a type, the loader looks the
  name up in the types file. Nothing in between holds a `$ref` or `$defs`, which closes what
  [ADR 0033](0033-the-compiler-has-its-own-form-of-a-machine.md) left open.
- **`uim-gen` writes Zig and the C header only.** `--json`, `--schema`, `addMachineJson` and
  `zig build json` go, and so does the JSON Schema that the compiler made of the types.
- **The prototype keeps the copy it has.** `docs/ux/gitdesk-ui.json` and
  `uim/docs/ui-machine.schema.json` stay as they are, because the frozen prototype reads them.
  Nothing writes or checks them, and they go with the prototype.

## Considered options

- **Keep the form until the prototype goes,** as ADR 0029 decided. The loader would keep working
  on a form that only a frozen tool reads.
- **Delete the two files too.** The prototype would no longer start, and GitDesk's app core
  exists only there until it is ported.

## Consequences

- The prototype's tests run against a copy of the machine that no longer follows the machine
  file.
- A constraint in a doc comment is a doc comment line like any other.
