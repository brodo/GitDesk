# What is the core's and what is a shell's

GitDesk has one core and a shell per platform
([ADR 0227](0227-gitdesk-is-a-zig-core-behind-a-c-abi-with-a-native-shell-per-platform.md)).
This ADR says on which side of the C ABI a thing lives: state, the rules of a form, the app's
wording, the settings, what a shell can do, and the effects that are a shell's to run.

## Decision

### State and rules

- **The core owns every state that logic reads.** Whatever a condition, a route, an operation,
  a validator or a test reads, and whatever survives a restart, is the core's: navigation,
  selection, the values of a form, which actions are available. A shell keeps only the state of
  its presentation (text being composed, scroll position, focus, hover, sizes) and draws the
  view models and the available actions an event carries. Rules in the shells are written once
  per platform, drift apart, and are tested only through slow UI tests.
- **The rules of a form run in the core, and the machine reads one flag.** Validators of the app
  core say an error per field, the library decides `valid` from them and sends the form to the
  shell, and the machine only gates a submit on it (`valid_form`,
  [ADR 0230](0230-the-ui-machine-and-its-format.md)). Rules such as git's format of a ref name,
  or "a branch of this name exists", need an expression language the machine's conditions don't
  have, and in the shells they are a copy per platform.
- **The operation behind a submit validates again,** and fails with `Form.Invalid`: the world
  can change while a dialog is open.

### Wording

- **What the app says is written in the core, and the core formats it.** It is the same on
  every platform, and a test of the core then sees what a user reads. A shell shows the text it
  is given, substitutes nothing and knows no plural. Refused: wording in each shell, a `switch`
  per platform that drifts apart; and templates in the header that a shell fills, where
  substitution, plurals and escaping are written per shell and nothing ties a template to its
  values.
- **A text reaches a shell in one of four ways.** One that never changes is a constant of the
  machine's `texts`, a string constant of the header, so no event copies it and a shell can show
  it before the first event. A case of an enum has its text by the enum's `text`, a function of
  the header. A text with values in it is built by a function of the app core and carried in a
  view model. What a call in flight is doing is the text of its entry in the event's `running`,
  from the app core's hook `doing` ([ADR 0231](0231-the-hooks-an-app-core-is-written-against.md)),
  so a shell's busy overlay reads no view model. How each crosses is in
  [ADR 0232](0232-the-c-abi-and-the-header.md).
- **A label is no property of an action or an operation.** A button, a menu item and a busy
  overlay say the same action differently; a view model or a named text says which.
- **The words of a platform stay in its shell:** the items of its standard menus, its standard
  buttons, what it calls its file manager, its settings and its trash, the labels of its own
  panels. The core words a failure of a shell's effect without them.
- **A second language is a locale in the settings,** by which the core's functions pick their
  words; a text a shell styles or links in part is a list of pieces of the view model, each with
  its kind. Neither moves wording into a shell.

### Settings

- **The app's settings are the core's.** They are part of the core's saved state
  ([ADR 0235](0235-what-gitdesk-saves-on-disk.md)), read at the start, and the Settings window
  reads and changes them as a form of the core. A shell holds none and sends none: the machine
  has no notification of settings. The machine's conditions read them, so settings in a shell
  are kept and saved once per platform, and a notification beside the saved state gives one
  value two owners.
- **What a shell passes when it creates the core is the platform's or the process's alone**
  ([ADR 0228](0228-the-core-is-pure-and-executors-do-its-io.md)), never a choice of the user's.
- **A change the core makes to a setting is a step of an operation.** A confirmation's "Do not
  show this message again" is state of the core, and the operation it submits turns the prompt
  off as its first step, so ticking and cancelling changes nothing.

### What a shell can do

- **A shell says what it can do in the settings it creates the core with:** `can`, a set of
  `ShellCan`, one case per thing a shell may lack (a feed of updates, a command-line tool, the
  system's notifications, a chooser of programs). A case it doesn't name is one it can't. It
  doesn't change while the shell runs, so it is a setting and no effect asked at the start.
- **The core offers nothing the shell can't.** A condition of the machine guards each action
  whose effect needs a case, and a model leaves out what belongs to it. A shell that hides
  controls itself leaves the event offering what nothing shows, and a test of the core still
  reaches it; taking the actions out of the machine makes it a machine of one shell.
- **`Shell.Unsupported` stays an error of the machine,** for a shell that named a case and fails
  it and for an effect that has no case. What every shell can do, opening a URL or a file, is no
  case.

### The effects a shell runs

- **An effect no executor routes is the shell's,** and it is one where the platform alone knows
  how: the clipboard, opening something outside the app, the trash, notifications, updates. The
  shell resolves it or fails it with an error of the machine, which the core words.
- **Moving a folder to the trash is a shell's effect,** `Folder.Trash`, asked for before the
  repository is forgotten, so a folder the platform refuses to move keeps its repository. Each
  platform keeps its trash its own way, with what it needs to put a folder back; an executor's
  `rename` loses that.
- **The settings name the editor and the terminal, and the shell lists those installed.** A
  program is an id the shell gives it, the platform's own, with the name a person reads; the
  core never reads into the id, keeps it, compares it and hands it back in the request to open.
  The shell answers the list through an effect, `External.Programs`, when the settings open:
  what is installed changes while the app runs, so it is no setting passed at creation, and an
  enum of programs in the core makes every program a change of the core and the header.
- **A program that is gone fails the request,** with `Program.Missing`; the shell opens nothing
  in its place, and the setting keeps what the user chose.
- **A shell is told to stop an effect of its own where an executor's job is told to stop:** its
  call is cancelled, replaced or ended by a failure, a quit waits, or the core is destroyed. It
  comes through a callback of its own with the call's id and the step, at most once per effect,
  and without a reason; a shell that passes none runs each effect to its end. The library's
  side, and what holds at `destroy`, is in [ADR 0232](0232-the-c-abi-and-the-header.md).
- **What stopping means is the shell's, and it still resolves the effect** while the core lives:
  with `Cancelled` where it stopped it, with its outcome otherwise. The host fails nothing for
  it: the effect may have done its work, a folder moved to the trash, and the call must hear so.

## Consequences

- To undo: moving state, rules, wording or settings into the shells means writing each once per
  shell, and changes the machine, the header and what the saved state holds. `can` is in the
  settings every shell passes and in the first line of every log
  ([ADR 0233](0233-the-log-of-a-session-and-its-replay.md)); the programs and the stop of an
  effect are in the header and in what every shell runs.
- Many small messages cross the C ABI, such as the edits of a form and selections, and each
  shell has an adapter from view models to its toolkit's observable models.
- A journey checks wording, since a text is a value of a view model or a constant of the
  machine.
- The simulation runs as a shell that can do every case, and answers a shell's effects from its
  world ([ADR 0234](0234-the-simulation-and-what-a-world-implements.md)).
