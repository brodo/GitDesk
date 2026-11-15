# How a value crosses the C ABI

Every value the machine has a type for crosses the C ABI as the C struct of its type, by copy,
and an event is a C struct too. Nothing crosses as text that a shell would parse. The core works
on plain Zig types and the ABI converts, once in each direction. This is one decision that was
made in five steps; [ADR 0036](0036-the-machine-is-written-in-zig-and-the-core-gets-simpler.md)
changed how ints and maps cross and where the structs come from.

- **Every value that crosses has a type in the machine:** the params and the view model of a
  view, the items of its lists, the payload of an action, the request, the subject and the
  result of an operation, the data of an error, the data of a notification and the fields of a
  form.
- **A value is passed in a `const void *`.** What it points to is fixed per view, list, action,
  operation, error name, notification kind and form. The id that travels with it says which:
  the `view_id` of a `shown` event, the `op_id` of an effect, and the ids a shell passes to
  `gd_send`, `gd_edit`, `gd_notify`, `gd_resolve` and `gd_slice`. The payload of `gd_send`
  is told by its action alone
  ([ADR 0050](0050-an-action-has-one-payload-type-and-a-call-carries-it-with-its-action.md)). The header's typed functions read and pass each as its struct
  ([ADR 0046](0046-a-shell-owns-its-events-and-reads-them-through-typed-functions.md)), so a
  shell doesn't cast one by its id.
- **One header per machine.** `uim-gen` writes it at build time: the functions, the event
  structs, an id type for every kind of id and a struct for every type a value of the ABI has.
  The exported functions are the same for every machine. The header is not checked in.
- **The core works on Zig structs, and the ABI converts them.** The state, params, payloads,
  requests, results and view models are plain Zig types: `[]const u8`, `[]const T` and `?T`. The
  `extern struct`s are only the ABI's. The functions that copy between the two are written
  once, in `uim.cabi`, generic over the Zig type; the C struct of a type is built from it at
  compile time.
- **How a type is laid out:**
  - a string is a `const char *`, UTF-8 that ends with a zero byte
  - an int is the C int of its width, a float a `float` or a `double`, a bool a `uint8_t`
  - an enum is a `uint32_t`, the number of its case
  - a list is a pointer and a count; its items are strings, numbers, bools, enums or structs,
    and a list of lists or of `?T` gets a struct of its own
  - `?T` has a `has_x` flag in front of the field
  - a tagged union is a tag and a pointer per case that holds a value
    ([ADR 0060](0060-a-tagged-union-crosses-the-c-abi-as-a-tag-and-a-pointer-per-case.md))
  - a struct that holds itself through `?*const T` has a pointer there, null when absent
  - an enum as a whole value is a pointer to its `uint32_t`
  - a struct without fields has nothing to pass, so its pointer is null; where another struct
    holds one, the C struct has one unused byte
- **Lifetime.** An event, an effect and a window belong to the shell until it releases them
  ([ADR 0046](0046-a-shell-owns-its-events-and-reads-them-through-typed-functions.md)). What a
  function is passed is copied before the function returns.
- **What can't be read is refused where it comes in.** A string that is null or not UTF-8, an
  array that is null though its count is not 0, an enum out of range and an id the machine
  doesn't have refuse the message with a `rejected` event that names the field, or fail the
  effect as `Internal`. What the core builds itself is checked by the compiler, since it is
  typed.
- **Names C can't take don't compile.** Two things that need the same C name, such as `a_len`
  beside a list `a`, and a field called as a word C reserves.

## Considered options

- **JSON text everywhere.** It needs no header generator, and every shell language has a
  parser. Each shell parses every event and writes a model for every payload, params and result
  by hand, and nothing tells it when the machine changes one.
- **A generic tree of tagged values.** It avoids parsing, but the shell still walks untyped data
  and looks properties up by name.
- **One exported function for each action with a payload.** The C compiler would check the
  payload's type. GitDesk's machine would add about 39 exports, and each machine would have its
  own set of functions. ADR 0046 has them as `static inline` functions of the header instead.
- **Events the shell frees.** ADR 0046 decides for them.
- **Events valid until the next event.** The callback runs on the core thread and the shell
  reads on its UI thread, so the next event could replace the buffer while it is read.
- **The `extern struct`s in the core.** Nothing is converted at the ABI, but the app core and
  the executors write `has_x` flags and pointer-and-count pairs.
- **Checking the values the core builds in release builds too.** With schemas this validated a
  whole view model on every event. With Zig types the compiler does it.
- **Lists of lists as a struct of a pointer and a count.** The shell would build a struct nobody
  named, and no machine needs it.
- **An enum as a whole value as the `uint32_t` itself, in place of the pointer.** One allocation
  less, but every other value is a pointer, and null would no longer mean nothing.
- **Copy functions written as text per struct.** More generator to keep right, and nothing the
  compiler can't derive from the type.

## Consequences

- A shell parses nothing the machine describes.
- A value crosses with one copy in each direction.
- The C compiler doesn't check what a `const void *` of the untyped functions points to. A
  shell that passes the wrong struct for an id there is caught only as far as the value then
  can't be read; the typed functions of ADR 0046 leave no `const void *` to the shell.
- A struct can't tell a `?T` that is null from one left out; there is one way to be absent.
- `gd_notify` takes a kind the machine declares; an unknown kind is rejected.
- The header declares every struct before it defines any, so a struct can point to one that
  comes later. Tests read it as a C compiler does and compare the size and the field offsets of
  every struct, and the constants, with the Zig side.
- The machine is compiled into the core; `gd_create` takes no machine.
