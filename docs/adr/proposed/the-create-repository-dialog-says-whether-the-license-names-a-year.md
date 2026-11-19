# The create-repository dialog says whether the license picked names a year

`CreateRepositoryDialog` offers six licenses, compiled into the core
([ADR 0120](../0120-a-new-repositorys-gitignore-and-license-are-templates-of-the-core.md),
[ADR 0163](../0163-apache-gpl-and-mpl-are-offered-as-their-official-texts.md)). MIT, ISC and
BSD 2-Clause name a year and a holder in a line of copyright, `License.namesHolder`
(`src/types.zig`); Apache-2.0, GPL-3.0 and MPL-2.0 are their official texts and name none. The
form's `year` is checked only where the license names one (`src/app/forms.zig`: "Enter the year
the license names" on `license`, "Not a year" on `year`). The dialog's model, a
`FormDialogModel` made in `src/app/dialogs.zig`, doesn't say which, and the header has no
function of `License` but its text, so the macOS shell (`FormFields.of` in `Forms.swift`) shows
the field "Year of the License" for every license, also for None.

- **The model says whether the license picked names a year:** `FormDialogModel.licenseNamesYear`,
  a `?bool`, set for `CreateRepositoryDialog` from the form's `license` as it is now, by
  `License.namesHolder`; null for every other dialog. It is made as `identityEditable` is for the
  repository settings, from the values of the form
  ([ADR 0143](../0143-the-repository-settings-say-whether-their-name-and-email-apply.md)).
- **A shell shows the year's field only while it is true.** The macOS shell hides the row of
  `year` while the model says false, and shows it again when a license that names a year is
  picked.
- **The form keeps what was typed** in the year while the field is hidden, and checks it only
  where the license names a year, as it does.

## Considered options

- **A function of the header,** `gd_License_namesYear(value)`, beside `gd_License_text`. The library
  exports a text of an enum's case
  ([ADR 0058](../0058-the-apps-wording-lives-in-the-core-and-the-core-formats-it.md)), and nothing
  else of an enum; a predicate of a case would be a feature of `uim` for one field of one dialog.
- **A form field that knows whether it applies,** a field of the form state that the library
  marks hidden. It is a general feature of forms, worth a decision of its own in `uim`; until
  then the model says it, as it says that the identity is editable.
- **The shell knows which licenses name a year.** It is the rule the core holds, and a fourth
  license would have to be added to each shell.
- **Show the field, disabled, where it doesn't apply.** It asks for a year and won't take one.

## Consequences

- To undo: hard. `gd_FormDialogModel` gains `licenseNamesYear` and `has_licenseNamesYear` in the
  C header, and the macOS shell reads them.
- `src/types.zig`: the field; `src/app/dialogs.zig`: `CreateRepositoryDialog` sets it from the form.
- `shells/macos/Sources/GitDesk/Forms.swift`: the row of `year` is shown by the model, read from
  the event as the rows of the identity read `identityEditable`; a row of `FormSheet` that hides
  is new. The smoke test picks MIT and finds the field, then Apache-2.0 and finds it gone.
- A journey finds `licenseNamesYear` false at the start (None), true for MIT, false for MPL-2.0.
- TODO.md's line on the year's field under "What the dialogs' models leave out" goes.

Open for the user:

- The name of the field, `licenseNamesYear`.
