# A shell owns its events and reads them through typed functions

An event was valid only during its callback, and a value in it was a `const void *` that the
shell cast by an id, so the macOS shell copied about 20 of the header's structs field by field.
A form was declared three times and its envelope was the app core's. Now a shell keeps each
event until it releases it, the header has a typed function for each place a `const void *`
was read or passed, and the library owns the envelope of a form.

- **An event is the shell's until it releases it.** The core builds each event, and each
  effect, in an allocation of its own (one arena) and hands it to the callback. The shell gives
  it back with `<p>_release_event` or `<p>_release_effect`, from any thread and at any time,
  also after `<p>_destroy`: an event holds nothing of the core. The range of a long list
  `<p>_slice` returns follows the same rule and is given back with `<p>_release_range`, which
  takes no core and replaces `<p>_free`; "window" is a window of the app's
  ([ADR 0216](0216-a-machine-has-windows-each-with-its-own-views-and-calls.md)). `<p>_destroy`
  doesn't free what the shell holds; a test's checking allocator reports an event that is never
  released as a leak.
- **The effect callback gets one struct,** `<p>_effect`: the request id, the id of the
  operation, the payload and the subject.
- **Ids are C enums, one type per kind.** `<p>_view_id`, `<p>_op_id`, `<p>_action_id`,
  `<p>_form_id`, `<p>_notification_id`, `<p>_list_id`, `<p>_task_id` and `<p>_error_id` are each
  a `typedef enum` of the constants of the kind, and every field and parameter that holds an id
  has its type. So do the enums of the machine's types and the library's own (`<p>_kind`,
  `<p>_message`, …). A kind without constants is a `uint32_t`, since C has no empty enum. C++
  refuses an id of another kind, Swift imports each as a type of its own whose constants it
  compares and hashes, and C compilers warn on a mix. A C enum is as wide as an `int` on the
  compilers the shells use, so the structs keep their layout.
- **The typed functions are `static inline` in the header,** over the functions every machine
  exports, which stay public: the exported symbols are the same for every machine. For the
  machine at hand the header has:
  - `<p>_shown_<View>(window)`: the view model of that view in a window of a `shown` event,
    `NULL` where it is not open there, and `<p>_shown_as_<Type>(window)` for every view whose
    model is of the type ([ADR 0130](0130-the-header-reads-a-view-model-by-its-type-too.md));
    `<p>_params_<View>(window)` for the params (ADR 0216);
  - `<p>_form_<Form>(window)`: the fields of the form of the window's top view, if it is that
    form;
  - `<p>_effect_<Op>(effect)` for the payload of an effect, and `<p>_effect_subject(effect)`;
  - `<p>_items_<list>(range)`: the items of a range of that list; a range names its list;
  - `<p>_send_<action>(core, window, revision[, payload])`, with the payload's struct, and no
    payload argument for an action without one: one send per action, since an action has one
    payload type in the whole machine
    ([ADR 0050](0050-an-action-has-one-payload-type-and-a-call-carries-it-with-its-action.md));
  - `<p>_edit_<Form>_<field>(core, window, revision, value)`: an edit of one field, which builds the
    struct of the form's fields with that one field present. It takes no view: an edit names
    its form, which the runtime looks for among the open views;
  - `<p>_resolve_<Op>(core, request_id, step[, result])`, under the step of the effect
    ([ADR 0161](0161-an-effect-asked-for-has-its-number-in-its-call.md)), with no result
    argument for an operation without a result type (ADR 0053), and
    `<p>_notify_<kind>(core, data)`;
  - `<p>_<kind>_name(id)` in place of the arrays of names.

  A character of a name that C can't take is `_`, and two functions that need one C name don't
  compile. The header's tests compile a shell in C99 and one in C++17 on it with every warning
  an error.
- **A form is declared once, in `forms`.** The machine names each form with the type of its
  fields, every one of them `?T`, and a view names a form of that list. The state has no
  `forms`.
- **The envelope of a form is the library's:** `valid`, an error and a hint per field, and the
  number of edits of the form the runtime has received. The app core has one hook for it,
  `validate(arena, comptime form) Checked(form)`, which returns the fields as the app core
  holds them and an error and a hint per field, by the field's name. The runtime calls it for
  the form of the top view when the view opens, after an edit, before an action with
  `valid_form`, and whenever the model may have changed since: it keeps the result until a
  hook that can change the model runs. A form is valid when every field is: none has an error
  or is quiet ([ADR 0124](0124-a-field-is-valid-quiet-or-shows-its-error.md)).
- **The app core owns the values of a form.** It keeps them through `edit`, `onOpen` and
  `onClose`, opens a form with the params of its view
  ([ADR 0066](0066-a-form-opens-with-the-params-of-its-view.md)), presets it from the model,
  and sets the values in a reducer, as the commit message after an undo. The commit message
  outlives its view.
- **The form reaches the shell in the event.** A `shown` event carries the form of the top view
  as `<p>_form`: its id, `valid`, `edits`, `fields_len` errors and hints indexed by field
  (`NULL` for none; `<p>_<Form>_error` and `<p>_<Form>_hint` read them,
  [ADR 0053](0053-a-form-counts-every-edit-and-the-header-fails-an-effect-and-types-a-forms-fields.md))
  and the fields, which `<p>_form_<Form>` reads. `edits` counts every edit of the form the
  runtime received, refused ones too (ADR 0053). A text field compares `edits` with the edits
  it sent: an event with fewer is the echo of an older keystroke, one with as many holds what
  the core made of them, also a value the core set.
- **What of [ADR 0005](0005-form-rules-in-core-view-models.md) this replaces:** the core no
  longer publishes `$.forms.<FormId>` with `valid`, `errors`, `hints` and `values`; its
  `validate` hook returns the errors and hints, and the runtime decides `valid` and sends the
  form with the event. The rules stay in the core, the machine reads `valid` through
  `valid_form`, and the operation behind a submit validates again and fails with `Form.Invalid`.
- **What of [ADR 0017](0017-how-a-value-crosses-the-c-abi.md) this replaces:** its
  "Lifetime" (a callback's values are valid only during the callback; only `gd_slice` returns
  something, freed with `gd_free`; one buffer the core thread reuses), that a value is read by
  the id beside its `const void *`, that ids are anonymous constants with tables of names, and
  the consequences that a shell copies an event before its callback returns and that the C
  compiler doesn't check what a `const void *` points to. Its options "Events the shell frees"
  and "One exported function for each action with a payload" are decided otherwise here.
- **What of [ADR 0045](0045-the-macos-shell-is-a-swift-package-with-one-bridge.md) this
  replaces:** that each callback copies its event into Swift values before it returns, the
  option "Copying on the main thread", the echo of "Text fields that own their text", and the
  consequence that the values of an event are copied by hand. The Swift shell holds each event
  in a class that releases it in `deinit`, and its views read the C structs on the main thread.

## Considered options

- **Copy in the shell, as before.** Every shell would write a copy per struct it reads, and a
  wrong cast of a `const void *` would compile.
- **Events valid until the next event.** The callback runs on the core thread and the shell
  reads on its UI thread, so the next event could replace the memory while it is read.
- **Exported typed functions.** Each machine would export its own set of symbols, and the core
  library would grow with every action. `static inline` functions are compiled into the shell
  and need nothing of the core but the fixed functions.
- **Ids as structs of one `uint32_t`.** Distinct in C as well, but a struct constant can't be a
  `case` in C or C++, and Swift doesn't compare imported structs. Enums with a fixed underlying
  type (`enum : uint32_t`) are C23 and not every C compiler of the planned shells takes them.
- **The runtime owns the values of a form.** The app core would need a way to preset a form
  from its model, to set it from a reducer and to read it in a request builder and a reducer,
  and the runtime a rule for which form outlives its view. The app core already keeps them.
- **Errors and hints as one struct per form in the header.** That is what there was: a struct
  per form that differs only in its field names. Arrays indexed by field are one struct.
- **`validate` only after an edit.** A form would stay valid after the facts it is checked
  against changed, as when a branch of the same name appears while the dialog is open.

## Consequences

- The Swift shell has no struct of its own for a value of the core; what it still writes by
  hand is reading a `has_x` flag with its value, a pointer and a count, and a string.
- An event is freed by whoever releases it last, on any thread, so the allocator of a core must
  be thread-safe, as the host already needs.
- A forgotten release is a leak, not a crash; tests release every event and range they get.
- Machines whose forms had a non-optional field don't compile until the field is `?T`.
- The header is longer: GitDesk's has 363 small inline functions. A shell that wants the raw
  ABI still has the untyped functions and the `const void *` fields under them.
- A view model that held nothing but a form is the plain view model again: GitDesk's header
  lost 23 of its 122 structs.
