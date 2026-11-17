# The diff area says the changes load while a call reads them

A file the user selects is selected when the call that loads its diff starts, before its diff
arrives, so its row is highlighted at once
([ADR 0079](0079-prepare-only-reads-and-a-call-changes-the-model-in-its-first-step.md)); since
the call only reads the repository, it starts when it is made
([ADR 0081](0081-a-call-that-only-reads-its-subject-takes-no-turn.md)). Until the diff arrives,
the diff area of the changes, the history and the stash said `nothingSelected`, "Select a file
to see its changes", beside a row that is selected; so did the history while the files of the
commits selected were read. A view model could not tell a selection whose diff loads from one
whose call failed: `running` named the operation of each call, not what it was made for. A
reading hook now reads that
([ADR 0131](0131-a-reading-hook-reads-what-a-call-in-flight-was-made-with.md)).

- **`DiffArea` has a case `loading`:** "Loading the changes…", its text. A shell shows the text
  of a case that has no rows, so it draws the case with no code of its own.
- **The area of a view is `loading` while a call reads what is selected there and no diff of
  that view is shown:** an `Op.LoadDiff` in `running` whose request is the diff of the file
  selected in that view, or, in the history, of the commits selected while none of their files
  is. The view model reads the request of the call (`Running.call`), not a flag of the model.
- **Once the call ends, the area says what it said before:** the rows, why there are none, or,
  where the read failed, `nothingSelected` with the notice of the failure.

## Considered options

- **A flag in the model, set at the call's first step and cleared at its last.** The model
  would keep a second record of a call the runtime holds, and clear it on every way a call
  ends, a replaced one among them, which ADR 0039 ended with the table of calls.
- **Any `Op.LoadDiff` in flight, by its operation alone.** One selection serves the three
  views: a call that reads the diff of a file of a commit would say, in the changes view the
  user went back to, that the changes of the working tree load.
- **The name of the file in the words,** "Loading app.js…". The header over the rows names the
  file once its diff is shown; the text of a case doesn't change, and the row is highlighted.
- **Keep `nothingSelected` while a diff loads.** It tells the user to select what is selected.

## Consequences

- `src/types.zig`: `DiffArea.loading`, after the other cases, so their tags keep their numbers.
  `src/app/view_models.zig`: `diffArea` takes `running`, and `loadsSelected` reads the request
  of the call.
- The journeys of the changes and of the history check the area while a diff and the files of
  a commit load, after a read that failed and once the call ended.
- `docs/architecture.md` and `docs/ux/ui-catalog.md` list the case.
