# The header carries the doc comments of the machine's source

Someone writes a shell and reads the header. Above `struct gd_BranchRow` stands what the core's
source says of a row of branches, and above each of its fields what the source says of that
field: above `id`, that it is the row's full ref, `refs/heads/feature/login`, where the field
stood bare before. An enum has the comment of its type and of each case, and a word of a case,
such as `gd_Area_help`, the comment of its function. What the core's author wrote once for Zig
is what a shell's author reads in C, Swift and C++, with nothing written twice.

[ADR 0232](0232-the-c-abi-and-the-header.md) has the header written from the machine's Zig
types at build time, and Zig can't read a doc comment at compile time, so a struct and a field of
the header had none: only the comments the library writes itself, of what is the same for every
machine. ADR 0232 says nothing of the comments of the machine's own types. This ADR does.

To undo: `uim-gen` reads no source and the header writer writes no comment of it; the header
loses those comments and nothing else, and no shell reads a comment.

## Decision

- **`uim-gen` reads the doc comments from the source of the machine's module** as it runs at
  build time, and hands them to the header writer, `uim.header.writeDocumented`; `write` writes
  a header without them, for a test of the header. The build passes it the folder of the machine
  file and the library's `src/`, and `addMachineHeader` stays as it is.
- **What a comment documents is found by the name Zig gives it:** `@typeName` of a type is the
  path of its file below the folder of its module's root, with dots, then the declarations it is
  in (`types.Area` for `Area` of `types.zig`, `app.texts.Words` of `app/texts.zig`). `uim-gen`
  reads the files those names can be in, parses each with `std.zig.Ast`, and keys each doc comment
  by its name, a field's, a case's and a function's under its type's
  (`uim.docs`, [the spike](../../uim/test/type_names_spike_test.zig)).
- **The header writes a comment above** each struct, field, enum, case of an enum, case of a
  union and word of a case whose source has one, as `/* … */` with its lines; `*/`, `/*` and `??`
  in it are broken with a space so that the comment ends where it should and no trigraph is read.
  A type made by a function, such as a generic one, has a name in no file and no comment. The
  library's own types are read from its `src/` after the machine's folder.
- **A change of a comment alone writes the header again:** `uim-gen` writes a file of the
  dependencies it read, which the build hashes as it does its inputs. For GitDesk it reads two
  files, `src/types.zig` and the library's `src/def.zig`.

## Considered options

- **The comments as data beside each type, `pub const docs = .{ .published = "…" }`.** Every
  comment is written twice, once for Zig and once for the header, and the two drift: a field
  renamed in one keeps its stale words in the other, and nothing checks either.
- **The sources the compiler emits with its docs, `getEmittedDocs()`'s `sources.tar`.** It names
  every file of every module the generator compiles, and so is exact about which file a type is
  in, but it holds the standard library too, 45 MB written to the cache each time the machine
  changes, where `uim-gen` reads only the handful of files its types name.
- **Parsing the source at compile time, from an `@embedFile` of each file.** The machine would
  embed its own files to hand them over, and Zig's evaluator tokenizes thousands of lines far
  slower than the parser at run time.
- **No doc comments in the header.** The header is the one place a shell's author reads the
  types, and each field's meaning would be looked up in the Zig source.

## Consequences

- To undo: as above; the header loses the comments, and `uim-gen` and the build function their
  reading.
- It rests on how Zig names a type, which no document promises: the spike holds it, so a Zig
  whose names differ fails the library's suite instead of writing a header without comments.
- A type of another module the machine imports beside `uim`, such as a package of types of its
  own, has no comment in the header: `uim-gen` reads the machine's folder and the library's.
- A doc comment of the core is read by a shell's author: it is written of what a value means,
  and a name of the code in it is the Zig one.
