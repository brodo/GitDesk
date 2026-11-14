# The machine is written in Zig, and the core gets simpler

The library has a compiler, a runtime, a host, a C ABI and a simulator. A review found a
compiler that parses what Zig can declare, parts that only the frozen prototype needs, and
machinery in the runtime and the host that costs more than what it guards against. This removes
them.

The library stays general purpose ([ADR 0008](0008-ui-machine-library-stays-in-gitdesk.md)):
nothing goes because GitDesk's machine doesn't use it.

- **The machine is Zig data.** A machine is a Zig file that declares the tables, checked when the
  core is compiled. Its types are Zig structs and enums, and a condition is a Zig function of
  what it may read. The Ziggy machine file, the Ziggy schema, the loader, the generator of Zig
  types and the condition language go. `uim-gen` only writes the C header, from the Zig types.
  A name in the machine is an enum literal, where it is defined and where it is used, a
  condition's too: `.when = .isOpen`. A name that isn't a Zig identifier is quoted
  (`.@"Op.Sync"`), and `.any` is the error route for every other error.
  The errors are a closed set as well: an executor and the app core fail an operation with a
  case of the enum `Error`, built from the runtime's own errors, `error_data`, the error routes
  and the machine's `other_errors`. Events and `resolve` carry the error's id.
  The `failed` event says why the machine broke with a reason, an enum of the library, not a
  name, and the `rejected` event says which message was refused with the kind of the message
  and the id of what it was about.
  The machine stays a declarative table of views, actions, routes and operations, as
  [ADR 0002](0002-own-ui-machine-format.md) decides; its syntax and its conditions change. This
  replaces ADRs 0018 (the machine file in Ziggy), 0021 (the generated Zig file of the
  executors), 0024 (the types file in Ziggy schema), 0033 and 0035 as a whole, and the generated
  file of what is now [ADR 0017](0017-how-a-value-crosses-the-c-abi.md). What stands of the
  first three: every value has a named type, the core works on those types and not on dynamic
  values, a machine is always compiled, and an executor is written on the types of its
  operation, so one that returns the wrong shape doesn't compile.
- **The prototype goes.** `prototype/`, `docs/ux/gitdesk-ui.json` and
  `uim/docs/ui-machine.schema.json` are deleted, and no document names the prototype. This
  replaces ADR 0029.
- **A type is a plain Zig type.** The library adds none of its own. What crosses the C ABI is
  a type the ABI can lay out: strings, ints, floats, bools, enums, structs, slices and `?T`, as
  [ADR 0017](0017-how-a-value-crosses-the-c-abi.md) lays them out. Any other type is a compile
  error.
- **An int keeps its width.** `i8`, `i16`, `i32` and `i64` and their unsigned kinds cross as
  the C type of the same width, `int32_t` for an `i32`, so a type can say that a number is
  never negative or fits in 32 bits. An int C has no such type for, such as `i128` or `u7`, is
  a compile error. This replaces "`int` is an `int64_t`" of what is now ADR 0017.
- **The library has no maps.** `{:}T` was a slice of entries with a mark, so that the types
  file could write it and a condition could read `$.labels.key`. An app that needs a map declares
  a struct of a key and a value and holds a slice of it, which is a list like any other. This
  replaces the maps of what is now ADR 0017 and of
  [ADR 0025](0025-the-typed-core-has-one-context-and-no-dynamic-values.md).
- **Constraints in doc comments go,** which closes the TODO of ADR 0024. The app core validates
  what a type can't say.
- **An action has no `drop`.** Two params that mean different things get different names, as
  ADR 0025 already asks of two types. Where a view must still not hand a param on, a constant
  of the action that is null clears it, so clearing is a case of the action's `params` and
  needs no key of its own. This removes a consequence of
  [ADR 0009](0009-views-and-operations-declare-their-params.md).
- **Invariants are stated in two places.** The machine has no `invariants`; a project checks its
  own in the `check` hook of its simulation's `World`, beside the simulator's generic ones. This
  changes [ADR 0012](0012-invariants-checked-by-simulation.md).
- **A hook fails only when memory runs out.** `prepare` still fails an operation by returning an
  error. No hook error becomes `Internal` or fails the machine.
- **The host copies a request for its job,** as [ADR 0016](0016-the-host-runs-on-std-io.md) had
  it. `retain` and `release` go. This replaces "a request is counted, not copied" of
  [ADR 0030](0030-the-runtime-and-the-host-copy-a-value-once.md).
- **The host aborts when memory runs out.** It reports no `OutOfMemory` event and keeps no state
  for it. This replaces that rule of ADR 0016.
- **Events carry ids, not names.** The header has a table of the names for each kind of id, for
  logging. This replaces "events keep the names beside the ids" of
  [ADR 0034](0034-the-c-abi-takes-ids-not-names.md).

Several windows stay planned ([ADR 0023](0023-windows-share-one-core-with-a-view-stack-each.md)).

## Considered options

- **Keep Ziggy and cut only the unused parts.** The machine stays readable without Zig and the
  checker keeps its `location: message` reports, but the loader, the types file and the
  condition language stay, about a quarter of the library, to parse what Zig can declare.
- **Types built at comptime from a machine in another language,** which ADR 0021 refused because
  it needs a schema reader that runs at comptime. With the types written in Zig there is nothing
  to read.
- **Keep the prototype until the app core is ported,** as ADR 0029 decided. Every document keeps
  describing two implementations, one of which no longer follows the format.
- **Invariants as Zig functions in the machine.** ADR 0012 kept them in the machine file so that
  whoever edits it sees them and the checker verifies their variables. The compiler now does the
  second, but they would stay a table the runtime carries for the simulator alone.
- **Form rules as conditions,** now that a condition is Zig.
  [ADR 0005](0005-form-rules-in-core-view-models.md) stands: a rule publishes errors and hints,
  not only a flag, and the operation behind a submit runs it again.
- **Two modes, blocking and background, with nothing sharing a slot.** ADR 0010 refused it, and
  GitDesk's machine shows why: only Fetch, one route and `AutoFetch` guard on `remoteStatus`.
  Without the slot, each of the operations that change a repository would need a `when` against
  every detached one. The three modes stay.
- **One payload type per action name,** so that `send` takes no view id. In GitDesk's machine
  `dialog.submit` is shared by 36 dialogs and carries five payload types, and `commit.drag` two.
  The shared name is what lets one shell component serve every dialog
  ([ADR 0011](0011-shell-messages-name-their-revision.md)), and
  [ADR 0031](0031-a-payload-is-a-union-of-the-payload-types.md) refused `union(Action)` for the
  same reason. `view_id` stays.
- **A caller that breaks the contract hits an assert.** A shell's mistake arrives as a queued
  message on the core thread, where an assert takes the app down. It stays a `rejected` event,
  as ADR 0016 decides.
- **Cut what GitDesk's machine doesn't need:** floats (one use), and a subject and a progress
  type per operation, where GitDesk names one of each. Another app may need them, and the
  library is meant for other apps.
- **`std.StringHashMap` as the map.** It is not plain data: it has no C layout, and nothing
  copies or compares it field by field.
- **Keep the out-of-memory protocol.** It needs a test that fails every allocation of the host in
  turn, for a failure an app with a UI can't recover from anyway. The runtime, which an app can
  drive without the host, still returns `OutOfMemory`.

## Consequences

- A problem in a machine is a compile error of Zig, not a path into a machine file.
- A tool that isn't written in Zig reads the machine from the C header only.
- The checks the compiler doesn't make (reachability, required params on every way, the rules
  for detached operations) run on the tables at compile time.
- What `uim-gen` wrote as text is built at compile time from the tables and the types: the enums
  of the names, `Context`, the unions over views and operations, and the C struct of each type.
  This has not been tried on Zig 0.17 yet.
- GitDesk's machine and its types are rewritten in Zig, and `docs/ux/ui-catalog.md` follows.
- GitDesk's app core is ported from `gitdesk_app.py` as git's history has it.
- The OOM tests of the compiler and the C ABI go; the runtime still returns `OutOfMemory`.
- ADRs 0018, 0021, 0024, 0029, 0033 and 0035 are deleted. What stands of the first three is said
  above; nothing of the others does.
- ADRs 0017, 0019, 0022, 0026 and 0028 decide one thing between them, how a value crosses the
  C ABI, and become one: [ADR 0017](0017-how-a-value-crosses-the-c-abi.md).
