# The hooks an app core is written against

This covers the public shape of `uim` towards an app core: how the values the runtime carries
are typed, what a hook is handed and may change, how the runtime fails and refuses, and how a
form says what is valid and refuses a submit. The machine and its format are
[ADR 0230](0230-the-ui-machine-and-its-format.md); what crosses to a shell is
[ADR 0232](0232-the-c-abi-and-the-header.md).

## Decision

### Every value has a type

- **The machine has no dynamic value.** There is no `any` and no JSON text: every param, payload,
  request, result, view model, item and notification has a type the machine names, and a value
  whose shape the machine doesn't know needs a type first. A last dynamic value would keep JSON
  code in the core and JSON text on the C ABI.
- **A param has one type per name, and a context is one struct.** `M.Context` has a `?T` field
  for every param name; a view or an operation copies the fields it declares from it by name.
  Two params that mean different things have different names. A payload stays apart from it, a
  union with a case per payload type: a payload field left out never reads the param of its name.
- **Progress data has a type, named by the effect that reports it.** `M.Progress` is a union over
  the effects; one that names no type reports progress without data. It comes in from an
  executor or a shell, so it is checked like a payload: data of another effect is rejected and
  reaches no hook. One type for the whole machine is refused: every other value is typed per case.
- **The machine names one subject type,** `M.Subject`, and an operation says whether its calls
  have one. An app whose operations act on different kinds of things gives the type a field for
  each; a type per operation made every hook wrap the same type in its case.

### A hook has the types of its case

- **There is one hook of each kind, called for one case known at compile time.** A hook about an
  operation, a view, a list, a form or a notification kind takes it as a `comptime` parameter
  and gets and returns the types the machine names for that case, such as `M.ViewModelOf(view)`.
  A value of another case doesn't compile, so the runtime checks no hook's case at run time. One
  hook per name, found with `@hasDecl`, is refused: a missing one falls back without a word.
- **The unions stay where a value is stored or comes in from outside.** The runtime, the host,
  the C ABI and the simulator hold `M.Request`, `M.Result`, `M.ViewModel` and the others, and
  what a driver hands in is checked against the case it is for.
- **A call carries what it was made with:** its request, which `prepare` made, its subject, its
  id, which grows with each call and so orders them, and the form its action submitted; and, as
  `step` gets it, whether it stops, its window closing or the app quitting
  ([ADR 0237](0237-a-call-of-a-window-that-closes-hears-how-its-effect-ended.md)). The
  reducer `step` reads the request instead of working it out again from the model, and may refuse
  a result by failing the operation with an error of the machine, which follows the error route.
- **`Call(op).action` names only the actions that can reach `op`,** each with its payload, and
  is optional where the operation also runs without one. An app core switches over it with no
  `else`, so an action that newly reaches an operation doesn't compile until it is handled.
- **`send` in Zig takes the action at compile time and the payload of that action;** `sendAny`
  takes the unions for a value that arrives at run time, and refuses a payload of another type.
- **`applyError` hears of every error a call ends with that no `step` saw:** `Busy`, which is
  decided before `prepare` so that `prepare` runs only for a call that is then made, the error
  `prepare` returned, `Superseded`, and `Cancelled` for a call that waited for its subject when
  its window closed or the app quit. The model hears of an error of a call in one place.

### The runtime is the one table of calls, and a reading hook changes nothing

- **The app core keeps no table of the calls in flight.** `state` and `viewModel` are handed
  `running`, the runtime's calls as data, and `Running.call(comptime op)` is the call as its own
  hooks get it, read-only: action, payload, params, request, subject, step and what it kept. A
  second table in every app core is one that can disagree with the runtime's.
- **An event holds no record of a call.** An entry of a `shown` event's `running` is data a
  driver copies whole and that outlives the call; a request never crosses the C ABI.
- **A hook that only reads gets a `*const` app core,** and `App.of` refuses at compile time one
  that takes a pointer it can write through. The reading hooks are those the runtime asks for
  what it shows or decides by, `state`, `prepare`, `viewModel`, `validate`, `doing`, `slice` and
  `subject` among them; what they allocate comes from the arena they are passed. The runtime
  builds the live state once per message and again only after a hook that changes the model, so
  a reading hook that wrote would leave the shell out of step and a seed would not replay. The
  compiler finds it in every build; the docs or the simulator would find it late or never.

### How the runtime fails and refuses

- **The runtime aborts when memory runs out,** as the host does. No hook and no message function
  returns an error union: a UI can't recover from it, and `OutOfMemory` costs a `!` on every hook
  an app core writes and code that keeps the runtime consistent halfway through a message.
- **A message is refused one way, with a `rejected` event.** The runtime has no error set, and
  every message function, `cancel` too, returns an event. A queued message has no return value,
  so Zig errors for a caller's mistakes only gave every driver two kinds of refusal.
- **`rejected` says why with `RejectedReason`, an enum of the library** that crosses the C ABI as
  a number; the text beside it is for logs. A shell and a test compare the reason, and a shell
  tells a stale click, which it drops, from a bug.
- **The runtime builds nothing at run time.** The tables of the compiled machine are complete at
  compile time and hold no lists of names: the machine's enums have them. Creating a runtime
  needs no way to fail and no second copy of a rule the checks already have.

### A form's fields and a refused submit

- **A field is valid, quiet or shows its error** (`FieldState`), and a form is valid when every
  field is. `validate` returns an error and a hint per field and a flag for each quiet one. A
  quiet field is not valid with nothing to show yet; without the state an app gives such a field
  an empty text, and every shell reads an empty error as none.
- **What crosses to a shell is what to show.** The error of a quiet field is null, as a valid
  one's, and the form keeps `valid`. When a field keeps quiet is the app core's rule, decided in
  `validate`: the library doesn't know when the app core sets a field from its model.
- **A submit kept out by its form alone is the form's to refuse, not rejected.** It is checked
  first as every action is; then it runs nothing, the form counts it in `refused`, the optional
  hook `onRefused(comptime form)` may change the model, and the top view is shown again at the
  same revision. A `rejected` event carries no view and changes nothing, so the app core could
  not answer a refused submit, such as by showing every error of the form.
- **The action stays unavailable while its form is not valid.** `valid_form` means the same for
  every machine; a shell that greys a control by it still does.

## Consequences

- To undo: every app core is rewritten hook by hook, since the signatures of its hooks, `Call(op)`
  and `Checked(form)` are these choices; an error set or `OutOfMemory` returns to every message
  function and its drivers, the host and the simulator; `RejectedReason` and `refused` change the
  header and so every shell; a dynamic value changes the format and brings JSON back to the C ABI.
- A hook is compiled once per case it is called for, and one that makes sense for some cases
  says so with a `switch` on its `comptime` parameter.
- `const` is shallow: a reading hook can still write through a pointer the app core holds. It
  can't cache what it worked out; a hook that changes the model keeps what is worth keeping.
- GitDesk's app core holds no table of requests, and every switch over `call.action` in it is
  exhaustive.
