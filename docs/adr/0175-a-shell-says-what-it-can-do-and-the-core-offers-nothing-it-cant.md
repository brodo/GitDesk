# A shell says what it can do, and the core offers nothing it can't

Some effects are a shell's to run and need something a shell may not have: a feed to check for
updates against, a command-line tool to install, the system's notifications, a chooser of the
program a folder opens with. A shell that lacks one fails the effect with `Shell.Unsupported`
([ADR 0065](0065-a-shell-fails-an-effect-with-an-error-of-the-machine-and-the-core-words-it.md)). The action is
offered all the same: "Check for Updates" in the about dialog always ends in an error dialog.

- **The settings a shell starts the core with say what it can do:** `can`, a set of
  `ShellCan`: `checkForUpdates`, `installCLI`, `notify`, `chooseProgram`. A shell names what it
  runs; a case it doesn't name is one it can't.
- **An action whose effect needs a case is offered while the shell can:** a condition of the
  machine for each, on `about.checkForUpdates`, `app.cli.install`,
  `notifications.grantPermission` and `repository.openWith`.
- **A model leaves out what belongs to a case the shell can't:** the settings dialog has no
  section of notifications, and the about dialog no line about updates.
- **`Shell.Unsupported` stays,** for a shell that named a case and fails it, and for an effect
  that has no case. Its wording says that this version of GitDesk can't do it.
- **Opening a web page and opening git's config in an editor are no cases:** every shell can
  open a URL and a file, and one that doesn't yet is not done.

## Considered options

- **Build the four in the macOS shell first.** Checking for updates needs a feed and a signed
  release, and the command-line tool doesn't exist: the actions would stay broken until then.
- **Take the actions out of the machine** until a shell runs them. The machine is one for
  every shell, and a second shell would bring some back.
- **The shell hides the controls it can't serve.** The event would offer what the shell
  doesn't show, and a test of the core would still reach it.
- **The core asks the shell with an effect at start,** `Shell.Capabilities`. What a shell can
  do doesn't change while it runs; it is a setting, as the paths it passes are.
- **A flag per effect, by the effect's name.** One effect serves several actions:
  `External.Open` opens a file, and with the chooser it needs more.

## Consequences

- To undo: hard once a second shell exists. The settings every shell passes and the first line
  of every log hold `can`, and each shell names its cases there.
- `gd_settings` gains `can`; the first line of a log holds it with the other settings
  ([ADR 0160](0160-a-log-is-handed-out-line-by-line-and-says-what-it-was-recorded-on.md)), so
  a replay runs with what the recording shell could do.
- The machine gains four conditions, and the simulation runs with every case on, so its points
  stay; a journey for each case checks that the action is not offered without it.
- The macOS shell names none of the four, and opens a URL and git's config.
- `docs/architecture.md` lists the cases where it lists the shell's effects.
- The lines of TODO.md on `about.checkForUpdates`, `app.cli.install`,
  `notifications.grantPermission` and the `chooser` change to what each needs built.
