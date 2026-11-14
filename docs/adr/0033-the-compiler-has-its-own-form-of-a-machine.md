# The compiler has its own form of a machine

`machine.Machine` was both what the compiler works on and the tables an app links. It held what
only the compiler reads: the doc comments of types, the fields of every type, and the trees of
the conditions, which the runtime runs as generated functions
([ADR 0026](0026-the-core-works-on-zig-structs-and-the-abi-converts.md)). It still lacked what
the compiler needs: the constants of an action are only in the machine's JSON form, so the
checker and the generator walk the tables and a `std.json.Value` side by side.

- **The compiler loads a machine into types of its own,** in `compiler/`. They hold everything
  the checker and the generators read: types with their docs, conditions, and an action's
  constants. The loader fills them, and the checker and the generators read nothing else.
- **The tables hold what the runtime indexes:** names, kinds, targets, modes, error routes, and
  for each value the index of its type. `uim-gen` writes them from the compiler's form.
- **The JSON form is something `uim-gen` writes,** not something it works on.

## Considered options

- **Compiler-only fields in the tables,** left empty in a generated file, as `TypeDef.doc` was.
  One set of types, but an app links fields that are never filled, and each new need of the
  compiler changes the library's tables.
- **Keep the docs and the constants beside the tables,** in maps by name. The tables stay small,
  but the compiler still reads two things that must agree.

## Consequences

- `machine.zig` loses `TypeDef.doc`, `Field.doc`, `Condition`, `Comparison` and `Test`, and the
  fields of the types unless the runtime, the C ABI or the simulator read them.
- The checker's tests build the compiler's form, not the tables.
- A change to what the compiler knows about a machine doesn't touch the module an app links.
