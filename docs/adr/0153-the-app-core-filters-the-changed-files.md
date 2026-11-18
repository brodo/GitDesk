# The app core filters the changed files

The changes view has a field that filters its files and a popover with options, and a commit
that would take a file the filter hides asks first
([ADR 0093](0093-a-confirmation-closes-when-the-form-under-it-is-no-longer-valid.md)). What is
hidden decides what "include all" acts on and whether that dialog shows: a rule reads the
filter, so the filter is the app core's.

- **The filter is a text and five options**, of the working tree open: `included`, `excluded`,
  `new`, `modified` and `deleted`. It is not saved, and is empty again when another repository
  or working tree opens.
- **The text is in the path of a file**, anywhere in it, whatever the case of the letters.
- **Options of one kind widen, and the kinds narrow.** `included` and `excluded` are one kind,
  `new`, `modified` and `deleted` the other. A file passes a kind none of whose options is on,
  or one of whose options that are on holds for it; it shows when it passes both kinds and the
  text. A file included in part is included. An untracked file is new, a renamed one is
  modified.
- **A conflicted file always shows.** It is why what waits can't go on.
- **`ChangesModel.files` are the files that show.** `filesLabel` counts them against all, "3 of
  12 changed files", and all alone while none is hidden. `includeAll` says how the files that
  show are included, and `changes.includeAll.toggle` includes or leaves out those.
- **While no file shows and the filter holds something**, the model has a notice with the words
  for it and offers `changes.filter.clear`, which empties the text and turns every option off.
- **A file selected that the filter hides is selected no more**, and the diff shows none.
- **A commit takes every file included, hidden or not.** The app core knows whether one is
  hidden: `commit.submit` carries nothing, and `CommitSubmit` is gone. The dialog that asks
  lists nothing; clearing the filter shows the files.
- **The text is the param of `changes.filter`.** A view has one form, and the changes view's is
  the commit message; an action sent with the revision of the event it answers is refused when
  it is stale, as an edit of a form is.
- **`ChangesFilterPopover` has a model**: the five options in that order, each with its words,
  how many files of the working tree it holds for, counted without the filter, and whether it
  is on. The button under it that opens it, and the list of files, are drawn from the entry of
  the changes view in the same event, whose `filterOptionOn` says whether any option is on
  ([ADR 0169](0169-a-shown-event-carries-the-model-of-every-open-view.md)).
  `changesFilter.toggle` turns one on or off and leaves the popover open, and the list under it
  follows; `changes.filter.clear` is offered in it while an option is on.

## Considered options

- **The filter stays the shell's**, which tells the core whether a commit hides files. Every
  shell would filter, count and decide what "include all" means, and the core would trust what
  it is told about its own files.
- **Every option that is on must hold**, as GitHub Desktop has it. `new` and `modified` together
  show nothing, and so do `included` and `excluded`: two of the ten pairs can never match.
- **The counts of the options among the files that show.** An option would count what is left
  after the others, and an option that is off would say how few it would leave, not what it
  holds.
- **A commit takes the files that show only.** What is included would mean one thing with a
  filter and another without, and a commit could leave out a file whose box is ticked.
- **The popover closes when an option is toggled**, as GitHub Desktop's does. Two options take
  two trips.
- **A second form on the changes view for the text.** A view has one form
  (`uim/docs/ui-machine-format.md`); the text needs no validation, and the revision of an
  action does for it what the revision of an edit would.
- **A fuzzy match of the text.** Letters in order, anywhere, match more files than a reader of
  the list expects; it can come later without changing the model.

## Consequences

- `docs/architecture.md` (section 4) names the filter among what the core owns.
- The fake git needs nothing: the filter reads the status. The simulation toggles options and
  types texts as it sends any action.
- A shell draws the field, the button and the popover from the models, and filters nothing.
- A file that stops matching as it changes, such as one that is included by a click while
  `excluded` is on, leaves the list at once.
