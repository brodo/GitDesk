# 0073: The layers check follows names across files, and checks types

## Context

`uim.layers` ([ADR 0059](0059-a-test-checks-the-layers-from-the-source.md)) reads the names
each file uses and follows the constants of that one file. A name that leads to IO under
another spelling is not seen: `const Io: type = std.Io;`, `@field(std, "Io")`, a constant of
another file (`b.Dir`, where `b.zig` has `pub const Dir = std.Io.Dir;`), or a module that
re-exports it. A value of `std.Io` that reaches a pure layer as the field, parameter or return
type of a type named elsewhere is not seen either: its type is never named in the file.

## Decision

- **The source check follows names further.** A constant with a type (`const X: type = …`) and
  `@field(chain, "name")` with a string name are followed like `const X = …`. A chain that
  begins at a listed file, by `@import("b.zig")` or a constant of it, goes on through the
  constants of that file, and on through the files those name. A file listed with
  `File.ofModule(module, …)` is the root of that module, so a chain that begins at the module
  goes on through it. Each path a chain passes from a module counts: `lib.host.Host` is refused
  by a rule on `lib.host` when `lib`'s root file is listed too.
- **A check by type complements it.** `Layering(Layer).expectTypes(rule, namespaces)` walks at
  compile time what the public declarations of `namespaces` hold, take and return: fields,
  parameters, return types, constants and variables, through pointers, optionals, arrays, error
  unions and the fields of the types they reach. A type of `std` is known by the path its type
  name gives, when that path leads back to it, and is judged by the same rules as a name; it is
  not looked into. A type nested in a namespace is a namespace too. A project calls it with the
  rules it gives `expectNone`, for the namespaces of each layer. `expectTypesKnowing` knows the
  types of the modules a project names by their path too
  ([ADR 0129](0129-the-check-by-type-knows-the-modules-a-project-names.md)).

## Consequences

- An alias, a re-export from another listed file or module, and a type that holds IO under any
  name are caught.
- What neither check sees: a function body that reaches IO through a value whose type is never
  named (`anytype`, a generic function, a type that only a body makes), a constant whose value
  is an expression rather than a chain of names, a re-export from a module whose root file is
  not listed, a private declaration whose type no public declaration reaches (Zig shows a
  type's public declarations alone, ADR 0129), and IO behind a function pointer or an
  `*anyopaque`: the type of a pointer says what it is called with, not what the function does. A layer that may hold a `std.mem.Allocator`
  or an `std.Io.Writer` holds a function pointer, so function pointers can't be refused.
- A generic namespace says nothing until it is instantiated; a project checks its instances.
- A refused `std` type that a namespace reaches in more than one place is reported once.

## Considered options

- **Refuse function pointers and `*anyopaque` in a pure layer.** Refused: an allocator, a
  writer and a reader are made of them, and a pure layer uses all three.
- **Know a `std` type by its type name alone.** Refused: a type name is relative to its module,
  so a project's own `Io.Dir` would read as `std.Io.Dir`. The name is only trusted when the path
  it gives leads back to the same type.
- **Look into every type `std` declares under a refused path.** Refused: it analyses all of
  `std.Io`, and some of its declarations don't compile on every target.
