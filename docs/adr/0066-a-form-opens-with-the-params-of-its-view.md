# A form opens with the params of its view

A dialog opens with what it is about: the branch to rename, the path of the repository to add.
The view names it as a param and the form as a field, and the app core's `onOpen` copies the
one into the other, in a loop over the fields that any app core with such dialogs writes
again. The library builds the store of the forms
([ADR 0054](0054-the-library-builds-the-store-of-an-app-cores-forms.md)) and knows both types.

- **`FormStore(M).openFor(comptime view, params)` opens the form of `view`** with the
  `initial` of its fields type, and then sets every field that has the name of a param of the
  view to that param. `params` is `M.ViewParamsOf(view)`. For a view without a form it does
  nothing.
- **A param of type `T` or `?T` sets a field of type `?T`.** A param that is null leaves the
  field as `initial` has it.
- **A param and a field of one name and different types don't compile.** The error names the
  view, the form and the field.
- **`open(form)` stays,** for a form no view opens and for one that outlives its view.
- **What the model knows is set after,** with `edit`, as ADR 0054 says. The store is still a
  field of the app core, and `onOpen` is still where a form opens.

## Considered options

- **The loop in the app core.** It reads the fields of two types the library made, and is the
  same in every app core.
- **The runtime opens the form.** The app core owns the values of its forms
  ([ADR 0046](0046-a-shell-owns-its-events-and-reads-them-through-typed-functions.md)), and a
  form that outlives its view is not opened by it.
- **The machine says which param fills which field.** One more list to write for what the two
  names already say.
- **A param of another type than its field is skipped.** A field renamed or retyped on one
  side would stop being filled, and nothing would say so.

## Consequences

- `App.onOpen` in `src/app.zig` calls `app.forms.openFor(view, params)` and has no loop.
- A view of GitDesk whose param has the name of a field of its form and another type is given
  the field's type, or another name.
- The library's test apps open a form with `openFor` where their views have params.
- `uim/docs/architecture.md` says of the store that a form opens with the params of its view.
