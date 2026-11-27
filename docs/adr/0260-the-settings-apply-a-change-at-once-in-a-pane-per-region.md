# The settings apply a change at once, in a pane per region

Someone opens GitDesk › Settings…. The window's toolbar has three buttons, Integrations, Git and
Prompts, and the one of the pane shown is selected; the window is titled by that pane and is as
large as it. A click on another button shows that pane. Ticking "Force pushing" off turns the
confirmation off there and then; choosing another editor uses it from then on; typing a new
email changes git's global config once the field is left or Return is pressed. There is no Save
and no Cancel: the close button, ⌘W and Escape close the window. An email without an "@" says
"Not an email address" under the field and changes nothing. A change git or the disk refuses is
said at the foot of the pane, "Couldn't save the settings: …", and the field shows again what was
saved last. Opened again, even after a restart, the window shows the pane it showed last.

GitHub Desktop's preferences are a dialog with a tab per region down its side (Accounts,
Integrations, Copilot, Git, Appearance, Notifications, Prompts, Advanced, Accessibility) and
Save and Cancel at its foot: nothing is written before Save, which writes what changed in every
tab, and Cancel drops it (`app/src/ui/preferences/preferences.tsx` of `desktop/desktop`, `onSave`,
`onCancel`, `OkCancelButtonGroup`). It opens at the tab its caller names, else at Accounts
(`initialSelectedTab`), and keeps no tab between openings. Since one Save covers every tab, it
can't stop at a field that is not valid in a tab not shown, so it drops an empty default branch
without a word (the comment in `onSave`). Apple's guidelines give a settings window a toolbar of
panes that can't be customized and always marks the one shown, the window titled by the pane and
sized to it, opening at the pane viewed last; they say nothing of when a change applies
([Settings](https://developer.apple.com/design/human-interface-guidelines/settings)). The
settings of macOS's own apps apply each change as it is made, with no button that saves.

Decided by the user on 2026-11-26 and 2026-11-27 (issue 4bdaf8c): a pane per region, switched by
the window's toolbar; no Save and no Cancel, a change applies at once; a change that fails to
save is a notice in the pane, and the field goes back to its last saved value. It is otherwise
than GitHub Desktop, which has Save and Cancel ([decisions](../decisions.md)).

To undo: the panes are the core's state and a field of the saved settings, `pane`, which an
older GitDesk skips and a newer one reads; dropping them leaves the field in files on disk, which
is skipped. Save and Cancel back means an action and an operation that submit the form again, and
the shell's buttons; the actions that apply a field and show a pane go, in the machine, the
header and the shell.

## Decision

- **Which pane shows is the core's,** a navigation: `StateSettings.pane`, of `SettingsPane`
  (`integrations`, `git`, `prompts`). The view model of `AppSettingsDialog` says the panes in
  their order (`FormDialogModel.panes`), the one shown (`pane`), and titles the window by it. A
  shell draws the fields of the pane shown and a button per pane; `settings.pane.select` with
  the pane shows it.
- **The pane shown is saved with the settings,** as `settings.pane` of `state.json`
  ([ADR 0235](0235-what-gitdesk-saves-on-disk.md)), so the window opens at it after a restart. A
  file without it opens at Integrations. A pane this GitDesk doesn't know, one a newer GitDesk
  wrote, reads as Integrations, so a file of a newer version still starts (`SettingsPane`'s
  `jsonParse`).
- **Each control applies its field: `settings.apply` with the field.** The shell sends it after
  the edit of a checkbox, a pop-up button or a radio button, and when a text field is left or
  Return is pressed in it. The form stays the core's, checked as every form is
  ([ADR 0229](0229-what-is-the-cores-and-what-is-a-shells.md)); only a value that is valid is
  applied, and an invalid one keeps its error and writes nothing.
- **What is applied and not yet saved is held apart from what was saved.** `Op.ApplySetting`,
  which needs no IO, takes the field's value into what waits to be saved (`Shared.pending`), and
  leads to `Op.SaveSettings`, which writes the identity and the branch a new repository starts
  on that wait to git's global config, then the settings to the saved state, each as one step.
  Its request is what was saved with everything that waits over it, so a call that replaces one
  in flight, whose outcome no step hears, writes what that one would have written too; the
  writers of git's global config take their turns, and the saved state its `SavedState` turn.
  What each step wrote is what was saved, and once the call is done what waits and was written
  waits no more.
- **A failure says so in the pane and puts the form back:** the notice of the window, and every
  field shows what was saved, with nothing waiting.
- **The pane shown applies at once too:** `Op.ShowSettingsPane` shows it, with no IO, and saves
  it through `Op.SaveSettings`; a save that fails leaves the pane shown.
- ADR 0229 holds: the settings are the core's, read and changed as a form of the core. It
  didn't say when a change of the form is written; this ADR says so.

## Considered options

- **Save and Cancel, as GitHub Desktop has them.** The settings of macOS apply each change at
  once, and with panes a Save must speak for panes not shown: GitHub Desktop drops what is not
  valid there without a word.
- **A view per pane, switched by `.replace`.** The form would close and open with each pane, and
  the start of the window would route to the pane saved; one view with the pane in the model is
  less of the machine for the same.
- **A text field applied at each keystroke.** It writes git's config for every letter, and a
  half-typed email is not valid until it is done.
- **The request made from the form alone.** The form holds a text field's text before it is left,
  which a checkbox's change would then write.
- **The value folded in at the first step of the call that saves it.** A call that waits for its
  turn and is replaced takes no step, so its change would be lost.
- **The pane kept in the shell, as the platform's own state.** It is navigation, which the core
  owns, and a shell would save it once per platform.

## Consequences

- To undo: as above.
- A failure to write one field puts every field that waited back, not that one alone: the call
  wrote what waited as one.
- A change applied while another is written waits for it; where the window closes, or the app
  quits, before the change began, the runtime ends its call, and the change is not saved: the
  settings show what was saved when they open again. A write takes a moment, so this is a close
  within that moment.
- A confirmation's "Do not show this message again" changes the saved settings while the window
  may be open; its box in the pane shows it once the window opens again.
- The journeys of the settings drive `settings.apply` and `settings.pane.select`
  (`test/journey_dialogs.zig`, `test/journey_windows.zig`), and the smoke test's part `settings`
  snapshots each pane.
