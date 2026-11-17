# The header reads a view model by its type too

The header reads the view model of a shown event through `<p>_shown_<View>(event)`, a function
per view, and ties a view to the type of its model only by a comment of `<p>_view_id`
([ADR 0046](0046-a-shell-owns-its-events-and-reads-them-through-typed-functions.md)). Many views
share one type of view model: GitDesk's confirmations have a `ConfirmModel`, its dialogs with a
form a `FormDialogModel`, those that pick a branch a `BranchPickModel`
([ADR 0075](0075-a-dialog-carries-its-words-in-a-model-of-its-kind.md)). A shell that draws
every view of one type with one piece of code listed the function of each of those views, and a
view the machine adds with the type showed nothing until the shell listed it too. The header
reads the progress of a call by its type already
([ADR 0068](0068-the-header-reads-the-progress-of-a-call-by-its-type-too.md)).

- **The header has a function per type of view model:** `<p>_shown_as_<Type>(event)`, `static
  inline`, for each type a view of the machine names as its `view_model` and that passes
  something (not a struct without fields). `<Type>` is the name the type's struct has in the
  header, without the prefix.
- **It returns the view model as that type's struct** for a shown event of any view whose model
  is of the type, and NULL for an event of a view with another view model or none, for another
  event and for NULL.
- **The header generator lists the views.** The function compares the event's `view_id` with
  each view of the machine whose model is of the type, and its comment names them. A shell names
  no view, and a view the machine adds with the type is read without a change to a shell.
- **The functions per view stay.** `<p>_shown_<View>` reads the model of one view, for a shell
  that draws that view apart from the others of its type. A type one view has has its function
  too, as a progress type one effect reports does.
- **The names are checked with the others.** `shown_as_<Type>` is one of the names of the
  header, and two things that need one C name don't compile.
- **The event's layout stays.** `<p>_shown` has no field for the type: the function is a few
  lines of an inline function over `view_id`.

In GitDesk:

- The macOS shell's `Dialogs` keeps no list of views per kind of dialog: a sheet is a
  confirmation where `gd_shown_as_ConfirmModel`, `gd_shown_as_SwitchBranchModel` or
  `gd_shown_as_DeleteBranchModel` reads a model, a dialog with a form where
  `gd_shown_as_FormDialogModel` does, and one that picks a branch where
  `gd_shown_as_BranchPickModel` does. `FormSheet` and `BranchPickSheet` read their model with
  those functions and are handed no reader.

## Considered options

- **The functions per view alone.** A shell lists the views of a type, a fact of the machine,
  and nothing tells it when the list grows: what GitDesk's shell did.
- **An id of the type in the event,** a `view_model_type` of a `<p>_view_model_type_id` enum in
  `<p>_shown`. The struct of the event is the same for every machine, with fields of the
  library's own; it would grow a field for what `view_id` already says, a shell would compare
  the id and cast the `const void *` itself, which the typed functions are there to end
  ([ADR 0046](0046-a-shell-owns-its-events-and-reads-them-through-typed-functions.md)).
- **A function of the view's type,** `<p>_view_model_type(view_id)`, which a shell compares
  before it calls the function of one view. Two steps for what one function says, and the
  shell still names the view whose function it calls.
- **One function for every view, `<p>_shown_any`.** It returns a `const void *`, which is what
  the event's `view_model` already is.
- **`<p>_shown_<Type>`, without `as`.** A view and a type of one C name would need one function
  name, as ADR 0068 found of an effect and a progress type.
- **A function only for a type several views have.** A second view of the type would add the
  function, and a shell written for the first would not use it.
- **The function in Zig too,** on `Runtime(M).Shown`. A Zig driver switches over the union
  `M.ViewModel`, whose case is the view, and gets the model of its type there; no Zig caller
  lists views by hand.

## Consequences

- The header is longer by a function per type of view model: 18 for GitDesk, the longest of
  which compares 15 views.
- `uim/test/typed_machine.zig` has a view `Count` whose model is a `Tally`, beside three views
  whose model is a `Model`. `uim/test/typed_test.zig` reads a model by its type for each and
  NULL for the others, for another event and for NULL, and its shell describes every event by
  `t_shown_as_Model`; the shells in C99 and C++17 call both functions.
- `uim/docs/architecture.md` §6.5 lists `<p>_shown_as_<Type>` beside `<p>_shown_<View>`.
- `Sheets.swift` names a view only for the dialogs that have a kind of their own: the error,
  the about dialog and the conflicts.
