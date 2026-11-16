# A confirmation closes when the form under it is no longer valid

The operation behind a submit checks its form again as its request is built, and fails with
`Form.Invalid` if the form is no longer valid
([ADR 0005](0005-form-rules-in-core-view-models.md)). A submit that needs a valid form is checked
by the runtime and by the app core in the same message, against the same model, so the check
fails only where a message comes between them: a confirmation over the form. Rebasing a
published branch asks about the force push in `ConfirmRebaseForcePushDialog`, over
`RebaseDialog`, and a commit that leaves changes hidden by the filter asks in
`ConfirmCommitFilteredChangesDialog`, over the commit message of `ChangesView`. While the
confirmation is open, the base can be deleted, by a fetch or from outside, and the form edited.

`Op.Rebase` and `Op.Commit` routed `Form.Invalid` to `.stay`: the confirmation stayed, with the
error of the form under it, and went on naming a base that was gone. Its question no longer
applied, and the field the error is about showed it only once the confirmation was cancelled.

- **`Form.Invalid` of an operation that a confirmation leads to goes `.back`.** The confirmation
  closes, and the dialog or view under it shows the form with the error on its field, which the
  runtime validates again as its view is the top one. The event carries `Form.Invalid` and the
  errors in one line as its cause, as any failure of a call; git is asked for nothing.
- **Both operations are reached without the confirmation too,** from the form itself through a
  route: a rebase of a branch that is not published, a commit that hides nothing. There the
  submit needs a valid form and the check fails in no case, so `.back` is taken only from the
  confirmation. The commit's form belongs to the main view, which `.back` doesn't close.
- **The confirmation is not checked while it is open.** It names the base the form under it
  holds, gone or not. Whether the base still exists is a fact the form is checked against,
  which the confirmation's model doesn't read, and confirming it is when the base is used.

## Considered options

- **`.stay`, as before,** with the confirmation's message worded from the form as it is now. It
  would say that the base is gone in a dialog whose question is about a force push, and the
  user would still cancel it to pick another base.
- **A route that reads the view,** `.back` from the confirmation and `.stay` from the form. Its
  case for the form can't be taken, and would stay a point no round reaches.
- **The confirmation requires a valid form underneath** (`requires`), so it closes as soon as the
  base is gone. A condition reads the live state, not the facts a form is checked against, and
  the confirmation would vanish under the user while they read it.

## Consequences

- `src/machine.zig` routes `Form.Invalid` of `Op.Rebase` and of `Op.Commit` to `.back`.
- `test/journey_branches.zig` confirms a rebase over a base edited away and over one deleted
  while the warning is open: the warning closes, the rebase dialog shows the error on its
  branch field, and a valid base opens the warning again. `test/journey_changes.zig` empties the
  commit message under its confirmation.
- `docs/architecture.md` §2 says the confirmation closes.
