# A tagged union crosses the C ABI as a tag and a pointer per case

A value is often one of several things, each with its own data: the diff area shows rows, or
says why there are none. As an enum beside optional fields, the type allows what means
nothing, rows with the reason "binary file", and every shell has to know which fields go with
which case.

A Zig `union(enum)` is among the types that cross
([ADR 0017](0017-how-a-value-crosses-the-c-abi.md)). It may stand where an enum may: as the
field of a struct, as the item of a list, and as a whole value where the machine doesn't ask
for a struct.

```zig
pub const DiffArea = union(enum) {
    noChanges,
    lines: DiffRows,
    binary,
};
```

```c
typedef enum app_DiffArea_tag {
    APP_DiffArea_noChanges = 0, APP_DiffArea_lines = 1, APP_DiffArea_binary = 2,
} app_DiffArea_tag;
struct app_DiffArea {
    app_DiffArea_tag tag;
    const app_DiffRows *lines;  /* NULL unless tag is APP_DiffArea_lines */
};
```

- **The tag** is a C enum of the union's own, `<prefix>_<Union>_tag`, the index of the case,
  with a constant per case, like an enum's.
- **A case with a value** is a field of its name: a pointer to the value, `NULL` unless the tag
  names the case. A string is its `const char *`. A case without a value has no field.
- **It is how an event is laid out**: `app_event` has a `type` and a pointer per kind, of which
  the one the type names is set.
- **A union may hold itself** through a case, since a case is a pointer.
- **Out of the core** the value of the case is written into the arena of its event, effect or
  window, like everything they point to.
- **Into the core** a tag out of range, and a `NULL` pointer of the case the tag names, can't
  be read: the message is `rejected` as `unreadable`, or the effect fails as `Internal`. The
  pointers of the other cases are not read.
- **A union's `text`** is declared as an enum's is, and the header has `app_<Union>_text`,
  which takes the tag.
- **The simulator** makes a value of a union by choosing a case and making its value. A
  project's `World` is asked for a field of the case by its name, as for a field of a struct.
- **A union without a tag**, an `extern` or a `packed` one, has no C layout here and is a
  compile error of the C ABI and of the header
  ([ADR 0055](0055-a-machine-needs-a-c-layout-only-where-the-c-abi-is-built.md)).

## Considered options

- **An enum beside optional fields.** It needs nothing new. The type allows a value without
  meaning, the app core checks what the type could say
  ([ADR 0038](0038-the-app-core-checks-what-a-type-cant-say.md)), and a shell reads a field it
  shouldn't without anything telling it.
- **A C `union` held by value.** It is as large as its largest case, and no larger with more
  cases. C, C++ and Swift let a shell read the member of another case, which is another
  value's bytes and not a `NULL`; and a language that reads the ABI without the header has to
  rebuild the union's size and alignment.
- **A tag and one `const void *`.** A shell would cast it by the tag, which is what the typed
  functions are there to end
  ([ADR 0046](0046-a-shell-owns-its-events-and-reads-them-through-typed-functions.md)).
- **A typed function per case in place of the fields**, such as `app_DiffArea_lines(area)`.
  The fields already say it, and they are `NULL` for another case.
- **A struct per case and a union only in the header.** The core would still need one layout
  to write, and the shell one to read.

## Consequences

- A union is a pointer larger for every case that holds a value. A union of many such cases in
  a list of many items is better a list per case.
- A shell reads a case with one check for `NULL`, and reads no case the value is not.
- A shell that passes a union sets the tag and the pointer of its case, and may leave the
  others as they are.
- The tests that compare the header with the Zig side compare a union's tag, its constants and
  the offsets of its fields.
- GitDesk's `DiffArea` and its `diff` can be one value.
