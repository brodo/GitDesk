# The library builds the store of an app core's forms

The app core holds the values of its forms
([ADR 0046](0046-a-shell-owns-its-events-and-reads-them-through-typed-functions.md)). To do so
GitDesk lists every form a second time, as a field of a struct, and its starting values in a
`switch`. The library builds that store from the machine; the app core still owns it.

- **`uim.FormStore(M)` holds the values of every form of the machine,** each null while its
  form is not open. It has `get`, `set`, `open`, `close` and `edit` per form, each with the
  form at compile time, and frees what it holds. `set` opens a form that is not open; each form
  has an arena of its own, freed when it closes, is set again or the store goes.
- **`edit` merges the fields an edit sends into the held values** and copies what it keeps, so
  an app core writes no merge per form.
- **A fields type says what its form starts with.** It may declare
  `pub const initial: @This()`; a form without one starts with every field null. `open` sets
  the form to it, `openFor` sets it to it and the params of the view
  ([ADR 0066](0066-a-form-opens-with-the-params-of-its-view.md)), and an app core that
  presets a form from its model sets the fields after.
  `FormStore(M).initial(form)` is that value, for a request builder that reads a form that is
  not open. Forms of one fields type start alike.
- **The store is a field of the app core, not of the runtime.** `validate`, the request
  builders and the reducers read and write it as they do today.

## Considered options

- **The runtime holds the values.** ADR 0046 decided against it: presets, values a reducer
  sets and a form that outlives its view each need a hook.
- **A list of forms in the app core, checked against the machine.** The check finds a missing
  form; the list is still written twice.
- **Starting values in the machine's `forms`.** The machine names types and holds no values of
  them anywhere else.
- **Starting values from the defaults of the fields.** Every field of a fields type is `?T`
  and null by default, which is what an edit that leaves the field alone sends; a default that
  is not null would change what an edit means.

## Consequences

- `Forms`, `initial` and the merge functions of `src/app/forms.zig` go; the rules stay. The
  starting values are the `initial` of each fields type in `src/types.zig`. `src/app/held.zig`
  stays: the rest of GitDesk's model holds its values with it.
- A form added to the machine needs no second entry in the app core.
- The library's test apps that keep form values use the store.
