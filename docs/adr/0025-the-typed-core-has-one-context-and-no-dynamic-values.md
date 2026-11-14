# The typed core has one context struct, hooks typed by unions, and no dynamic values

The runtime is generic over the compiled machine
([ADR 0036](0036-the-machine-is-written-in-zig-and-the-core-gets-simpler.md)). This decides how
the values it carries are typed.

- **One type per name.** A param or payload field has the same type wherever its name appears in
  the machine, up to `?`. The checker refuses a machine where it doesn't.
- **Context.** `uim-gen` writes one `Context` struct with a `?T` field for every param and
  payload field name. An action's context is a `Context`; a view or an operation copies the
  fields it declares from it by name.
- **Payload.** `uim-gen` writes one `Payload` struct the same way, with a `?T` field for every
  payload field name. An action's payload is copied into it, and routes and conditions read
  `$.payload` from it. `$.payload.x` stays apart from `$.params.x`: a payload field that is left
  out doesn't read the param of the same name.
- **App hooks.** A hook that takes or returns a value of a type that differs by view, operation,
  form, list or notification kind takes or returns a tagged union over the generated enum, such as
  `ViewModel = union(View)` or `Result = union(Operation)`. A case without a type is `void`. The
  app core has one set of hooks, and the compiler checks every case.
- **No `any`.** The types file has no `any`; every value has a type. The live state publishes a
  form as `{valid, errors, hints}`: the machine reads only `valid`, and the values stay in the app
  core, which shows them through the view model.
- **Maps.** `{:}T` crosses the C ABI as a pointer and a count of `{key, value}` entries. With no
  `any` left, every value with a type crosses as a C struct, and JSON text leaves the ABI.
- **Copies.** `uim-gen` writes a copy function for each C struct. It copies a value passed in over
  the ABI into memory the core owns and checks what the type can't hold: an enum out of range, a
  `NULL` string and text that isn't UTF-8.

## Considered options

- **Read `$.payload` from the context.** No second struct, but an optional payload field left out
  would read the view's param of the same name.
- **One hook per name** (`viewModelChangesView`, found with `@hasDecl`). Each hook has its exact
  type, but the app core grows a declaration per view and operation, and a missing one falls back
  without a word.
- **Keep `any` as JSON text.** It is the last dynamic value, and GitDesk only used it for form
  values that the machine never reads.
- **One state struct per form**, with its values typed. Ziggy schema has no generics, so GitDesk
  would have 17 structs that differ only in `values`.
- **A generic copy by reflection.** Nothing per type in the generated file, but a second place
  that has to follow the layout rules of `gen_c.zig`, and harder to read.

## Consequences

- Two fields of the same name that mean different things need different names. GitDesk's
  `Op.Merge` holds `mergeFrom`, as `from` is a line number elsewhere, and its operations hold the
  unions their payloads have instead of `bytes`.
- The generated file grows by a copy function per C struct.
- A machine can't carry a value whose shape it doesn't know. Such a value needs a type first.
