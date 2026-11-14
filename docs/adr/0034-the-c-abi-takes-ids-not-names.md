# The C ABI takes ids, not names

A shell named a view and an operation by its id, a `uint32_t` constant of the header, but an
action, a form, a notification kind and a list by a string. The core looked each string up,
copied it for the label of a rejection, and had a rejection for a name the machine doesn't have.

- **Every function takes ids.** `send` takes the id of the action, `edit` that of the form,
  `notify` that of the kind and `slice` that of the list. The header declares the constants, as
  it does for views, operations and errors. An id out of range refuses the message.
- **Events keep the names beside the ids.** `Shown` and the effect callback pass both, so a shell
  can log without a table. `actions` of a `Shown` is a list of ids.
- **`view_id` of `send` only says what the payload points to.** An action's payload type can
  differ by view ([ADR 0031](0031-a-payload-is-a-union-of-the-payload-types.md)), and the payload
  is read on the caller's thread, which doesn't know the top view. The host doesn't compare it
  with the top view: `revision` already refuses a message sent for another view stack, and the
  runtime refuses a payload of another type than the action's.

## Considered options

- **Names everywhere.** Easier to read in a debugger, but each call pays a lookup and the shell
  can misspell what the header could have checked.
- **The id of the payload's type in place of `view_id`.** It says exactly what is passed, but the
  shell would name a type it otherwise never names.

## Consequences

- `Host.sendFrom` and the view of a `send` message go; `Host.send` is the only way in.
- A misspelled action no longer compiles in a shell that uses the constants.
- A shell written against the names changes every call of `send`, `edit`, `notify` and `slice`.
