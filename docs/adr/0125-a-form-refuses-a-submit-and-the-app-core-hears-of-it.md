# A form refuses a submit, and the app core hears of it

An action with `valid_form` submits its view's form and is available only while the form is
valid. A submit sent while it is not was rejected as `form_not_valid`: nothing ran, and no hook
heard of it. The operation behind a submit checks the form again in `prepare`, and fails with
`Form.Invalid` where it is no longer valid
([ADR 0093](0093-a-confirmation-closes-when-the-form-under-it-is-no-longer-valid.md)); `prepare`
only reads ([ADR 0079](0079-prepare-only-reads-and-a-call-changes-the-model-in-its-first-step.md)),
and no other hook heard of that either. So an app core could not answer a refused submit, such
as by showing every error of its form once the user tried to send it, and a rejected message
has no `Shown` to draw what it would have shown.

- **A submit whose form is not valid is the form's to refuse, not rejected.** It is checked as
  every action is first: a stale one, one the machine is busy for, one whose `when` doesn't hold
  and one with a payload of another type are rejected as before. One that is kept out by its
  form alone runs nothing and keeps the current error; the runtime counts it on the form,
  calls the app core's `onRefused(comptime form)`, and answers with the top view shown again.
  The revision stays: the view stack didn't change.
- **The form counts the submits it refused,** as it counts its edits
  ([ADR 0053](0053-a-form-counts-every-edit-and-the-header-fails-an-effect-and-types-a-forms-fields.md)):
  `refused` of `Runtime(M).Form` and of `<p>_form`, the submits of that form in the session. A
  shell that keeps it knows a submit was refused, to draw attention to the form; a test and
  the simulator tell such a `Shown` from one of a submit that ran.
- **`onRefused` is an optional hook that changes the model,** as `edit` is: the runtime builds
  the live state and the form again after it. An app core without it changes nothing on a
  refused submit, and the `Shown` differs only in `refused`.
- **`applyError` hears of the error `prepare` returned.** It heard of the errors no hook of a
  call saw, `Busy` and `Superseded`; `prepare` sees its own error but can keep nothing of it.
  Now `applyError` hears of every error a call ends with that no `step` saw: `Busy`, the error
  of `prepare`, and `Superseded`. The error route follows after it, as for `Busy`.
- **The reason `form_not_valid` goes,** and the reasons after it move down by one:
  `wrong_payload` is 6, `unreadable` 11. The header's `<P>_REJECTED_FORM_NOT_VALID` goes.
- **The action is still not available** while its form is not valid: `actions` leaves it out,
  and a shell that greys a control by it still does. One that keeps it enabled, or sends it
  from a key, gets the form back.

## Considered options

- **Reject it as before, and call the hook.** A rejected message changes nothing, which a
  driver and the simulator rely on; and a `rejected` event carries no view, so what the hook
  changed would show only with the next message.
- **Reject it as before, and count it,** as a refused edit is counted, with `validate` handed
  the count. The shell would still draw nothing until another message, every `validate` of
  every app core would take one more argument, and the app core would compare counts to know
  what is new.
- **The runtime reveals the errors of quiet fields itself** after a refused submit. It would
  need the text of a quiet field, and would decide a rule of showing for every app; see
  [ADR 0124](0124-a-field-is-valid-quiet-or-shows-its-error.md).
- **The submit available while its form is not valid,** or while it shows no error, so that
  a click reveals the errors. It changes what `valid_form` means for every machine, and an app
  that offers no submit until the form is valid could not say so.
- **A hook of its own for `prepare`'s error,** or `onRefused` for it. The runtime doesn't know
  which errors of `prepare` are about a form, nor which form: behind a confirmation the call
  submits none. `applyError` is where the model hears of an error of a call, and the app core
  knows its operation.
- **Keep `form_not_valid` unused.** A reason no message is refused with is a reason a shell
  handles for nothing.

## Consequences

- `uim/src/runtime.zig`: `RejectedReason` has no `form_not_valid`; `Form` has `refused`; the
  runtime counts the refused submits of each form; `App.VTable` has `onRefused`; `prepare`'s
  error reaches `applyError`. `uim/src/abi.zig` and `uim/src/header.zig` add `refused` to
  `<p>_form`, after `edits`, and drop the reason.
- The simulator takes a submit the form refused, among the unavailable actions it sends, as a
  `Shown` of the same view and revision whose form counts one more refused submit.
- `uim/test/runtime_test.zig` checks the refusal, what is checked before it, and that
  `applyError` hears of `prepare`'s error; the test of `Busy` before `prepare` expects the
  failing call's own error too. `uim/test/host_test.zig` and `uim/test/typed_test.zig` check
  the layout and the count over the C ABI.
- An app core whose `applyError` folds every error it hears of now hears of `prepare`'s too.
- `uim/docs/ui-machine-format.md`, sections 3.1, 8 and 10, and `uim/docs/architecture.md`,
  sections 2 and 6.5, say how a form refuses a submit.
