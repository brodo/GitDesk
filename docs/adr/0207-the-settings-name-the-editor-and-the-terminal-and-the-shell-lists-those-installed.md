# The settings name the editor and the terminal, and the shell lists those installed

Six actions open something in an editor or a terminal: `repository.openInEditor`,
`file.openInEditor` and `git.config.edit`; `repository.openInTerminal`, `error.openInTerminal`
and `conflict.openCommandLine`. Each ends in the shell's effect `External.Open`, whose request
names its target and what to open
([ADR 0040](0040-an-open-request-names-its-target.md); `OpenRequest` in `src/types.zig`,
`openedBy` in `src/app/requests.zig`). Which program that is, the request doesn't say: the macOS
shell opens the default program for plain text as the editor and Terminal.app as the terminal
(`shells/macos/Sources/GitDesk/Effects.swift`), by its own choice, which TODO.md lists among
the rules the shell holds. A person who works in another editor or terminal can't say so.

The app's settings are the core's: `SavedState.settings` holds them, `AppSettingsDialog` reads
and changes them as a form, and a shell holds none
([ADR 0119](0119-the-settings-are-the-cores-and-a-confirmation-turns-its-prompt-off.md)).
Which editors and terminals are installed is the platform's to know, and changes while the app
runs.

## Decision

- **The settings name an editor and a terminal:** `StateSettings.editor` and `.terminal`, each
  the id of a program or none. None is the default, as a first start has it: the program the
  system opens plain text with, and the system's terminal.
- **A program is known by an id the shell gives it,** with the name a person reads: a
  `Program { id, name }`. The id is the platform's own, such as a bundle identifier on macOS,
  and the core never reads into it: it keeps the id chosen, hands it back in a request, and
  compares it with those listed.
- **The shell lists the programs installed, when the settings open.** A new effect of the
  shell's, `External.Programs`, answers the editors and the terminals it can open a folder
  with. `app.settings.open` leads to an operation that reads them before the dialog opens, as
  the repository settings read what the repository has
  ([ADR 0121](0121-the-repository-settings-start-with-what-the-repository-has.md)). Which
  programs a platform knows as editors and terminals, and how it finds those installed, is the
  shell's: it is what the platform knows.
- **The settings dialog has a section "Integrations"** with two choices, "External editor" and
  "Terminal": each lists "Default" and the programs the shell found, by name. A program the
  settings name that the shell didn't find is listed too, by the name kept with it, marked as
  not found, so that opening the settings changes nothing a person didn't change.
  `StateSettings` keeps the name beside the id for that.
- **An open request says which program.** The cases `editor` and `terminal` of `OpenRequest`
  carry what to open and the program's id, or none for the default; `gitConfig` carries the
  editor's. The core fills it from the settings as the call starts.
- **A program that is gone fails the request** with an error of its own, `Program.Missing`,
  which the core words with the program's name and what to do: choose another in the settings.
  The shell opens nothing in its place.
- **A shell that lists none** answers two empty lists: the dialog then shows "Default" alone,
  and the requests carry no program.
- **A read that fails opens the settings all the same,** with no program found: where
  `External.Programs` fails, with any error but a cancel, the operation ends as done and the
  dialog opens, each choice showing "Default", and a program the settings name listed and
  chosen with no mark, since nothing says it is gone. No error is shown, and the settings keep
  the program they name until another is chosen.
- **The settings are a window of their own, and a choice applies at once**
  ([ADR 0217](0217-each-repository-opens-in-a-window-of-its-own.md)): the operation that reads
  the programs is the start of the Settings window, and a choice of a popup is saved on its
  change, with no Save.

## Considered options

- **The shell passes the programs in the settings it creates the core with** (`gd_settings`).
  It is what is the platform's
  ([ADR 0056](0056-a-core-has-no-environment-and-its-settings-name-what-it-uses.md)), but it
  is read once: a terminal installed while GitDesk runs shows after a restart only, and every
  start pays for a search few sessions need.
- **The core knows the editors and terminals of each platform,** as an enum per platform, and
  the shell says which of them it found. No ids of the shell's; but every program is then a
  change to the core and the header, for knowledge of one platform, and a program the core
  doesn't know can't be chosen.
- **The shell keeps the choice,** in the platform's own preferences, and draws its controls
  itself. A setting no saved state holds, drawn outside the form of the settings, and decided
  again in every shell.
- **A program by its path and its arguments,** typed in. It covers what no list has; how the
  folder is put into the arguments is a small language of its own. It can follow in an ADR of
  its own, as a third kind of choice beside "Default" and the list.
- **The default named,** the list showing "Terminal" or "TextEdit" in place of "Default". The
  shell would name what the system opens plain text with, which changes outside GitDesk; a
  saved choice of "Default" would then name another program than the one shown when it was
  made.
- **Falling back to the default where the program is gone.** A person who chose an editor gets
  another without a word, and the setting keeps naming one that is not there.
- **A built-in terminal.** GitDesk runs git for a person; a terminal of its own is a second
  product.

## Consequences

- To undo: the two settings, the section, the effect and `Program.Missing` go, and the cases of
  `OpenRequest` carry what to open alone. It changes the C header (the request's cases, a new
  effect and its result, a section of the settings, an error) and what every shell runs: hard
  to undo, and so put to the user by itself. A `state.json` that holds the two settings is read
  by a GitDesk without them, which skips what it doesn't know (ADR 0119).
- `src/types.zig`: `Program`, `StateSettings.editor` and `.terminal`, the cases of
  `OpenRequest`, the fields of `AppSettingsFields`, `SettingsSection.integrations`.
  `src/machine.zig`: the effect `External.Programs`, the operation that reads it before
  `AppSettingsDialog`, the error `Program.Missing`. `src/app/`: the requests filled from the
  settings, the form's choices and their words, the error's wording. `src/texts.zig`: "Default",
  and the mark of a program not found; "Integrations" is the text of
  `SettingsSection.integrations`, and "External editor" and "Terminal" are the labels of the
  fields, in `src/types.zig`, where a section's title and a field's label are declared.
- The fake of the tests answers `External.Programs` with programs of its own and fails an open
  with `Program.Missing` now and then; the simulation's points change with the new operation,
  effect and error. The journeys choose a program, open with it, and meet one that is gone.
- `shells/macos`: `Effects.swift` lists the editors and terminals it knows and finds installed,
  opens with the program a request names, and fails with `Program.Missing` where it is gone;
  the settings sheet draws the section from the model. `shells/macos/smoke.sh` reads the
  section's choices, and opens nothing with them: the effect reaches outside the app.
- `docs/architecture.md` and `docs/ux/ui-catalog.md` say it; ADR 0040 is brought in line where
  it lists the cases of an open request. TODO.md's "Rules the shell holds" loses the sentence on
  the editor and the terminal.
