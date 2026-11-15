# An action has one payload type, and a call carries it with its action

An action of one name takes one payload type in the whole machine, as a param of one name has
one type. The payload then travels with the action, and nothing about it is left to a check at
run time but the value a shell sends through the C ABI.

- **One name, one payload type.** The checks refuse a machine in which two views declare an
  action of the same name with different payload types, or one with a payload and one without.
- **`call.action` is a union.** Its cases are the actions that reach the operation
  ([ADR 0047](0047-a-reducer-gets-its-request-and-an-action-has-the-types-of-its-case.md)), and
  each case holds the payload of its action, `void` for none. An app core reads the payload
  where it switches on the action. `call.payload` goes.
- **`M.PayloadOf(action)` is a plain type.** The union the library built for an action with
  several payload types goes, and with it a compile error that names
  `compile.UnionOf(compile.EnumOf(…))`.
- **The header has one send per action,** `<p>_send_<action>`. The sends per payload type,
  `<p>_send_<action>_<Type>`, go.
- **GitDesk's machine follows.** `dialog.submit` takes no payload. The three dialogs whose
  submit carries a choice (removing a repository, switching a branch, deleting a branch) and
  the second `commit.drag` each get an action of their own name: `repository.remove.submit`,
  `branch.switch.submit`, `branch.delete.submit` and `reorder.drag`.

This replaces, in ADR 0047, the union of an action with different payload types in different
views, and in [ADR 0046](0046-a-shell-owns-its-events-and-reads-them-through-typed-functions.md)
the one send per type of such an action.

## Considered options

- **A send per view and action,** `<p>_send_<View>_<action>`. The compiler then checks the
  payload against the view. The header has several hundred sends more, the Zig side keeps the
  union, and a shell that draws one button for many dialogs calls a different function in each.
- **Keep the union and name it.** Zig gives a type that is built no name. A check in `send`
  with a message of its own would name the action, for Zig callers only.
- **A typed `call.payload` beside the action.** It is a union over the payload types of the
  actions that reach the operation, and the app core switches twice over what is one fact.

## Consequences

- An app core's `else` over `call.payload` goes (`src/app/requests.zig`), and a payload it
  forgets doesn't compile.
- The runtime checks a payload from the C ABI against its action alone, not against the view,
  and `<p>_send` names no view
  ([ADR 0057](0057-a-send-names-no-view-and-the-library-says-a-views-form-and-builds-a-failure-once.md)).
- A shell picks a send by the control, not by the view that is shown.
- A machine needs more action names; the journeys and the simulator's world follow them.
