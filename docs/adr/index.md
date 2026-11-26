# The ADRs 0001 to 0226

What each ADR of the numbers 0001 to 0226 said, for a commit message, a comment or a doc that
names one by its number. Their files are not in the repository; `git log -- docs/adr/` has
them. A number that is not listed had no file.

The choices among them that are hard to reverse are in ten ADRs:

- [ADR 0227](0227-gitdesk-is-a-zig-core-behind-a-c-abi-with-a-native-shell-per-platform.md):
  GitDesk is a Zig core behind a C ABI, with a native shell per platform
- [ADR 0228](0228-the-core-is-pure-and-executors-do-its-io.md): the core is pure, and executors
  do its IO
- [ADR 0229](0229-what-is-the-cores-and-what-is-a-shells.md): what is the core's and what is a
  shell's
- [ADR 0230](0230-the-ui-machine-and-its-format.md): the UI machine and its format
- [ADR 0231](0231-the-hooks-an-app-core-is-written-against.md): the hooks an app core is written
  against
- [ADR 0232](0232-the-c-abi-and-the-header.md): the C ABI and the header
- [ADR 0233](0233-the-log-of-a-session-and-its-replay.md): the log of a session and its replay
- [ADR 0234](0234-the-simulation-and-what-a-world-implements.md): the simulation and what a
  world implements
- [ADR 0235](0235-what-gitdesk-saves-on-disk.md): what GitDesk saves on disk
- [ADR 0236](0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md): a machine has
  windows, and a repository opens in a window of its own

An entry that names one of the ten had a part in it. Any other entry is a choice that is easy
to undo: the code and the docs say what holds of it today.

<a id="0001"></a>**ADR 0001: A Zig core behind a C ABI, with a native shell per platform.** All logic lives in one Zig
core with headless view models behind a small message-passing C ABI. Each platform gets a thin native shell:
Swift/AppKit, C#/WinUI 3, Vala/GTK. Issues come from the Zig library git-native-issuez. Part of [ADR
0227](0227-gitdesk-is-a-zig-core-behind-a-c-abi-with-a-native-shell-per-platform.md).

<a id="0002"></a>**ADR 0002: The UI is a declarative machine in GitDesk's own JSON format.** Navigation, availability,
forms and error routing are described in a declarative machine file in GitDesk's own format (views, view stack,
actions with availability rules, payloads, forms, back), which the core checks and runs; not coded in shells or core
code. Part of [ADR 0230](0230-the-ui-machine-and-its-format.md).

<a id="0003"></a>**ADR 0003: The core is pure; IO goes through injected executors, one effect at a time.** The runtime
and app core do no IO. Each step of an operation is one effect request that an injected executor runs. Git, file and
network executors are Zig; only platform effects (clipboard, URLs, file pickers) run in the shells. Part of [ADR
0228](0228-the-core-is-pure-and-executors-do-its-io.md).

<a id="0004"></a>**ADR 0004: State that logic reads lives in the core; shells keep only visual state.** The core owns
all state that a condition, route, operation, validator or test reads, or that survives a restart: navigation,
selection, form values, available actions. Shells keep only presentation state such as text being composed, scroll,
focus, hover and sizes. Part of [ADR 0229](0229-what-is-the-cores-and-what-is-a-shells.md).

<a id="0005"></a>**ADR 0005: Form rules live in core view models; the machine reads one validity flag per form step.**
Form validators run in the core and give an error and hint per field; the library derives `valid`, and the machine
only blocks submit until it is true. The operation behind a submit validates again and fails with `Form.Invalid`. Part
of [ADR 0229](0229-what-is-the-cores-and-what-is-a-shells.md).

<a id="0006"></a>**ADR 0006: One core thread with a mailbox; events reach the shells through a callback.** The runtime
is synchronous and single-threaded: one core thread handles every message from shells, executors, timers and the file
watcher in arrival order. Concurrency exists only in executors. Events reach shells through a callback, not as return
values. Part of [ADR 0232](0232-the-c-abi-and-the-header.md).

<a id="0007"></a>**ADR 0007: One foreground request at a time, background tasks beside it, versioned status
snapshots.** At most one user-started request is pending and blocks further actions. Machine-declared tasks such as
AutoFetch run as background requests; executors number each repository's status snapshots, and the core ignores older
ones and outcomes for a non-current repository.

<a id="0008"></a>**ADR 0008: The UI machine library stays inside GitDesk until a second project uses it.** The UI
machine runtime, format, checker and test harness stay a separate module in GitDesk's repository, with no git-specific
names and the format named `ui-machine/1`, and are not extracted until a second project uses them.

<a id="0009"></a>**ADR 0009: Views and operations declare the params they hold.** A view or operation takes only the
params it declares from an action's context (top view's params, action constants, payload); everything else is
dropped. The checker verifies every required param is supplied on every way leading to it. Part of [ADR
0230](0230-the-ui-machine-and-its-format.md).

<a id="0010"></a>**ADR 0010: Each operation declares whether the machine waits for it: blocking, detached or
concurrent.** Every operation in the machine declares a `mode`. Blocking makes the machine wait and its outcome
navigates; detached lets the user go on but keeps other blocking and detached operations out; concurrent runs beside
everything, never navigates, latest request wins. Part of [ADR 0230](0230-the-ui-machine-and-its-format.md).

<a id="0011"></a>**ADR 0011: Messages from the shell name the view stack revision they were sent for.** Every `Shown`
event carries a revision that changes when the view stack changes. The shell passes it back with each action, form
edit and list query, and the core refuses a message sent for an older revision. Part of [ADR
0232](0232-the-c-abi-and-the-header.md).

<a id="0012"></a>**ADR 0012: Invariants are stated in three places and checked by simulation.** A simulator sends
random messages to the core and checks invariants after each: generic ones built in, live-state ones as conditions in
the machine file, repository ones as code in the project's simulation. A failure is a reproducible seed with
replayable steps. Part of [ADR 0234](0234-the-simulation-and-what-a-world-implements.md).

<a id="0013"></a>**ADR 0013: Repositories are identified by path.** A repository is identified by its working tree's
path in the model, status snapshots and every param, payload and request. The shown name is the path's last part;
creating or cloning into a path holding one fails with `Repository.Exists`. Part of [ADR
0228](0228-the-core-is-pure-and-executors-do-its-io.md).

<a id="0014"></a>**ADR 0014: Views name what they require and are left when it is gone.** A view may declare
`requires`: a condition and where to go when it stops holding. The runtime checks the top view before showing it and
navigates by itself, never while a blocking request is awaited. Part of [ADR
0230](0230-the-ui-machine-and-its-format.md).

<a id="0015"></a>**ADR 0015: Requests name their subject and are tracked by id.** Every request carries a `subject`
named by the app core (in GitDesk the repository path), which the executor acts on. The app core tracks requests by id
and hears every request's end, including `Superseded`; writes to one subject run one at a time. Part of [ADR
0228](0228-the-core-is-pure-and-executors-do-its-io.md).

<a id="0016"></a>**ADR 0016: The host runs on `std.Io`; its mailbox never blocks a sender.** The uim host takes a
`std.Io`: the core thread, timers and each executor run as its tasks. The mailbox is the host's own unbounded
mutex-guarded queue, so senders never block; contract breaches give a `rejected` event, and out-of-memory fails the
host once. Part of [ADR 0232](0232-the-c-abi-and-the-header.md).

<a id="0017"></a>**ADR 0017: How a value crosses the C ABI.** Every typed value crosses the C ABI as the C struct of
its type, by copy, behind a `const void *` identified by an id; nothing crosses as text. `uim-gen` writes one header
per machine; the core works on plain Zig types and the ABI converts. Part of [ADR
0232](0232-the-c-abi-and-the-header.md).

<a id="0020"></a>**ADR 0020: The schema of an error's data is declared once per error name.** The machine declares the
data an error carries once per error name, in a top-level map, not per operation. The runtime checks the data when a
request fails, and a mismatch becomes `Internal`. Part of [ADR 0230](0230-the-ui-machine-and-its-format.md).

<a id="0025"></a>**ADR 0025: The typed core has one context struct, hooks typed by unions, and no dynamic values.** A
param or payload field name has one type machine-wide. `uim-gen` writes one `Context` and one `Payload` struct of
optional fields; app hooks take tagged unions over the generated enums; no `any` type exists, and maps cross the ABI
as key-value entries. Part of [ADR 0231](0231-the-hooks-an-app-core-is-written-against.md).

<a id="0027"></a>**ADR 0027: Progress data has a type.** An operation names the type of its progress data with
`progress`; `uim-gen` writes a `Progress` union that the runtime's `progress` function and the `onProgress` hook take.
A report that doesn't match its type is `Rejected`. Part of [ADR
0231](0231-the-hooks-an-app-core-is-written-against.md).

<a id="0030"></a>**ADR 0030: The runtime and the host copy a value once.** Inside the core a request in flight owns
one copy of its action's context and payload, a popped view lives until the next message, a range is built in the
caller's arena, and an error's name and cause are copied once.

<a id="0031"></a>**ADR 0031: A payload is a union of the payload types.** The library's `Payload` is a tagged union
with one case per payload type (and `none`) instead of a struct of optional fields; the runtime checks the case
against the action, not field by field.

<a id="0032"></a>**ADR 0032: Requests leave the runtime one way.** Every request a message starts, in any mode, is
handed to the driver by `takeStarted`; the `requested` event is removed, so a message returns only `shown`,
`rejected`, `finished` or `failed`. Part of [ADR 0232](0232-the-c-abi-and-the-header.md).

<a id="0034"></a>**ADR 0034: The C ABI takes ids, not names.** `send`, `edit`, `notify` and `slice` take numeric ids
declared as header constants instead of strings, an id out of range refuses the message, and `send` names no view.
Part of [ADR 0232](0232-the-c-abi-and-the-header.md).

<a id="0036"></a>**ADR 0036: The machine is written in Zig, and the core gets simpler.** A machine is a Zig file of
tables checked at compile time, with Zig types, enum-literal names, a closed error enum and Zig-function conditions;
the Ziggy format, loader, type generator, condition language, maps, `drop`, machine invariants and the prototype are
removed. Part of [ADR 0230](0230-the-ui-machine-and-its-format.md).

<a id="0037"></a>**ADR 0037: The runtime aborts without memory, refuses a message one way, and builds nothing at run
time.** The runtime aborts when memory runs out, so hooks and message functions return no error unions; every refusal
is a `rejected` event with a reason enum (`APP_REJECTED_` constants); the machine's tables are complete at compile
time. Part of [ADR 0231](0231-the-hooks-an-app-core-is-written-against.md).

<a id="0038"></a>**ADR 0038: The app core checks what a type can't say.** The app core checks incoming values by field
name (non-empty `path`, `sha`, `branch`; numbers at least 1) and fails a bad payload with `Input.Invalid` and a bad
result with `Result.Invalid`.

<a id="0039"></a>**ADR 0039: A hook is called with the types of its case.** Each app-core hook takes its operation,
view, list, form or notification kind as a `comptime` parameter and gets the types of that case; the machine names one
subject type, and the runtime's `running` list is the only table of requests in flight. Part of [ADR
0231](0231-the-hooks-an-app-core-is-written-against.md).

<a id="0040"></a>**ADR 0040: An open request names its target.** The request of `Op.OpenExternal` and
`Op.OpenConflictExternally` is a tagged union with a case per target (file manager, editor, terminal, help, git
config); the request of `Op.RemoveRepository` names the repository that is current afterwards.

<a id="0041"></a>**ADR 0041: GitDesk is a client for plain git.** GitDesk works with any git remote using git alone:
no sign-in, pull requests or hosting-service API; authentication is left to git's credential helper or SSH agent, and
no value in the core holds a secret. Part of [ADR
0227](0227-gitdesk-is-a-zig-core-behind-a-c-abi-with-a-native-shell-per-platform.md).

<a id="0042"></a>**ADR 0042: Executors run the git command line, one repository at a time.** Executors run the user's
`git` as a child process and parse only machine-readable output; calls of one repository run one after another; the
app's saved state is one JSON file, `state.json`, in a folder the shell names. Part of [ADR
0228](0228-the-core-is-pure-and-executors-do-its-io.md).

<a id="0043"></a>**ADR 0043: A diff is hunks of lines, and a view lists rows.** `Op.LoadDiff` returns one file's diff
as hunks of typed lines, `ChangesView` lists it as flat rows (first 200 in the model, the rest by `slice`), and
expanding a hunk sends the lines to show in the request.

<a id="0044"></a>**ADR 0044: A shell asks for a fresh status with an action.** A shell reports that its window became
key by sending the action `window.activated`, which starts the concurrent `Op.RefreshStatus` that re-reads the status
and the diff shown; it is not a notification or an extra C function.

<a id="0045"></a>**ADR 0045: The macOS shell is a Swift package with one bridge.** The macOS shell is a Swift package
using AppKit without SwiftUI or storyboards; it links the static core library, reads the generated header through a
module map, and one file, `Bridge.swift`, is the only caller of the sending `gd_` functions. Part of [ADR
0227](0227-gitdesk-is-a-zig-core-behind-a-c-abi-with-a-native-shell-per-platform.md).

<a id="0046"></a>**ADR 0046: A shell owns its events and reads them through typed functions.** A shell owns each
event, effect and range until it calls a release function; ids are one C enum type per kind; the header has `static
inline` typed functions per view, form, action and operation; the library owns a form's envelope, declared once in
`forms`. Part of [ADR 0232](0232-the-c-abi-and-the-header.md).

<a id="0047"></a>**ADR 0047: A reducer gets its request, and an action has the types of its case.** A call carries the
request `prepare` made, `call.action` is a union of only the actions that can reach the operation, the reducer may
refuse a result as a failure, `Busy` is decided before `prepare`, and Zig `send` takes its action's payload type. Part
of [ADR 0231](0231-the-hooks-an-app-core-is-written-against.md).

<a id="0048"></a>**ADR 0048: A core gets settings, and a job needs no host.** The machine names a settings struct that
`<p>_create` takes as its only argument, callbacks come with `<p>_start`, GitDesk's `CoreSettings` hold state folder,
git program and git's environment, and an executor's job reaches the outside only through a small `Reporter`
interface. Part of [ADR 0228](0228-the-core-is-pure-and-executors-do-its-io.md).

<a id="0049"></a>**ADR 0049: A constant sets a param, a blocking request is found in `running`, and a core serves one
window.** An action's constant can no longer clear a param (a null constant does not compile), and the `shown` event
has no `busy` field: the blocking request is the entry of `running` whose mode is blocking, found by a `<p>_blocking`
helper.

<a id="0050"></a>**ADR 0050: An action has one payload type, and a call carries it with its action.** An action name
has one payload type in the whole machine, which the checks enforce; `call.action` is a union whose cases hold the
payloads and `call.payload` is removed; the header has exactly one `<p>_send_<action>` per action. Part of [ADR
0230](0230-the-ui-machine-and-its-format.md).

<a id="0051"></a>**ADR 0051: A core reads nothing of its process, and the host says its rules in types.** The core
links no libc and reads no global of its process; a message sent before `<p>_start` is dropped; the settings struct is
always `<p>_settings` in the header; `Executor.typed` serves one operation and `Host.routesOf` many, told apart by
type. Part of [ADR 0228](0228-the-core-is-pure-and-executors-do-its-io.md).

<a id="0052"></a>**ADR 0052: The simulator says where a value goes, and invents no result.** A simulator world must
implement a typed `execute` for every operation with a result type and `fail` for errors with data, `candidates` is
told the place a value goes, and the machine lists `core_errors` that no request may end with. Part of [ADR
0234](0234-the-simulation-and-what-a-world-implements.md).

<a id="0053"></a>**ADR 0053: A form counts every edit, and the header fails an effect and types a form's fields.** A
form's `edits` counts every edit the runtime received, refused ones too; the library exports `<p>_fail(core, id, step,
error, cause)` and a `<p>_resolve_<Op>` for every operation; each form's fields are a C enum with typed error and hint
readers. Part of [ADR 0232](0232-the-c-abi-and-the-header.md).

<a id="0054"></a>**ADR 0054: The library builds the store of an app core's forms.** `uim.FormStore(M)` holds the
values of every form of a machine with `get`, `set`, `open`, `close` and `edit`, starting each form from its fields
type's `initial`; it is a field of the app core, not of the runtime.

<a id="0055"></a>**ADR 0055: A machine needs a C layout only where the C ABI is built.** `uim.Compiled` no longer
requires a C layout for a machine's types; only `abi.Abi(Project)` and the header generator refuse a type C cannot
hold, so such a machine still runs on the runtime and in the simulator.

<a id="0056"></a>**ADR 0056: A core has no environment, and its settings name what it uses.** `<p>_create` takes only
the settings; GitDesk's settings name each thing the core uses field by field (state folder, absolute git path, and
git's variables such as search path, home, SSH agent socket), and git gets nothing else of the shell's environment.
Part of [ADR 0228](0228-the-core-is-pure-and-executors-do-its-io.md).

<a id="0057"></a>**ADR 0057: A send names no view, and the library says a view's form and builds a failure once.**
`<p>_send` and the typed sends take `(core, revision, action, payload)` with no `view_id`; the revision alone refuses
a stale message. Also adds `M.formOf(view)` and `OpError.of(err, cause)` to the library. Part of [ADR
0232](0232-the-c-abi-and-the-header.md).

<a id="0058"></a>**ADR 0058: The app's wording lives in the core, and the core formats it.** All app wording is
written in the core: constant texts are `<P>_TEXT_<name>` header constants, an enum's `text` becomes
`<p>_<Enum>_text`, texts with values are formatted by the core into view models, and a `doing` hook words each running
request. Shells keep only platform words. Part of [ADR 0229](0229-what-is-the-cores-and-what-is-a-shells.md).

<a id="0059"></a>**ADR 0059: 0059: A test checks the layers from the source.** The library gets
`uim.layers.Layering(Layer)`: a test lists every source file with its layer and rules (allowed imports, IO level,
process access), reads the tokens via `@embedFile`, and fails `zig build test` on a break.

<a id="0060"></a>**ADR 0060: An operation is steps the app core orders, and an executor runs one effect.** The machine
declares effects (one piece of IO each); an operation lists its effects and keeps a request; the app core's `step`
hook orders them one at a time; executors are typed per effect; calls of one subject run one at a time in the runtime.
Part of [ADR 0228](0228-the-core-is-pure-and-executors-do-its-io.md).

<a id="0061"></a>**ADR 0061: A tagged union crosses the C ABI as a tag and a pointer per case.** A Zig `union(enum)`
crosses the C ABI as a struct with a `<prefix>_<Union>_tag` enum and one pointer field per case with a value, NULL
unless the tag names it; a bad tag or NULL case going in is rejected. Part of [ADR
0232](0232-the-c-abi-and-the-header.md).

<a id="0062"></a>**ADR 0062: A hook that only reads gets a const app core.** The runtime calls the reading hooks
(`state`, `prepare`, `viewModel`, `validate`, `doing`, `slice`, `subject`) on a `*const` app core, and `App.of`
refuses at compile time a reading hook that takes a writable pointer. Part of [ADR
0231](0231-the-hooks-an-app-core-is-written-against.md).

<a id="0063"></a>**ADR 0063: A call keeps a value of the app core's between its steps.** An operation names a type in
`keeps`; the runtime holds a value of it on each call in the call's arena, `step` writes it through `call.kept`, other
hooks read it as const, and it never crosses the C ABI. Part of [ADR 0230](0230-the-ui-machine-and-its-format.md).

<a id="0064"></a>**ADR 0064: An entry of `running` carries its progress, and its words are built once.** Each entry of
the event's `running` carries its effect's latest progress data (`has_progress`, `progress`), read via typed
`<p>_progress_<Effect>` header functions; `doing` is built once per event; view models list no calls. Part of [ADR
0232](0232-the-c-abi-and-the-header.md).

<a id="0065"></a>**ADR 0065: A shell fails an effect with an error of the machine, and the core words it.** GitDesk's
machine names `Shell.Unsupported`, `Path.Missing` and `Shell.Refused`; a shell fails its own effect with one of these
ids via `gd_fail` plus the platform's own text, and the core words the failure sentence.

<a id="0066"></a>**ADR 0066: A form opens with the params of its view.** `FormStore(M).openFor(view, params)` opens a
view's form and sets each field that has the name of a view param to that param; mismatched types of one name are a
compile error.

<a id="0067"></a>**ADR 0067: The call of a step has its request, and reads as the call of the other hooks.**
`StepCall(op).request` is non-optional, `call.read()` gives the step's call as a `Call(op)`, and `M.requestOf(op,
step)` gives a step's request as one of all effects.

<a id="0068"></a>**ADR 0068: The header reads the progress of a call by its type too.** The header gets
`<p>_progress_as_<Type>(running)` for each progress type, so a shell reads progress of any effect reporting that type
without naming effects; the per-effect functions stay.

<a id="0069"></a>**ADR 0069: The simulator explores from the prefixes that reached something new.** The simulator
counts "points" built from the machine's tables, keeps the shortest step prefix that reached each, and `explore`
replays prefixes and continues at random; the runtime gets an optional `probe`; a project's test fails on any
unreached point it did not accept.

<a id="0070"></a>**ADR 0070: The start of a session carries the seed of its world.** `Step.start` holds a `u64` seed
for the world; a world gets it through an optional `begin(seed)` hook and may behave at random by that seed only; one
exploration round in `Budget.starts` begins from nothing with a new world seed. Part of [ADR
0233](0233-the-log-of-a-session-and-its-replay.md).

<a id="0071"></a>**ADR 0071: The status names why files are conflicted.** A status with conflicted files always names
an operation; `revert` (found by `REVERT_HEAD`) and `conflictsLeft` (unmerged paths with no git operation, e.g. a
conflicted stash pop, given up with `git reset --merge`) are added to `Operation`. Superseded by
[ADR 0248](0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md).

<a id="0072"></a>**ADR 0072: The runtime tells a recorder each message, and a log replays them.** The runtime has an
optional `recorder` told every input message and its outcome; `uim.MessageLog(M)` writes each as JSON in the machine's
types, and a reader replays the log on a fresh runtime without running any effect. Part of [ADR
0233](0233-the-log-of-a-session-and-its-replay.md).

<a id="0073"></a>**ADR 0073: 0073: The layers check follows names across files, and checks types.** The source check
also follows typed constants, `@field`, and names across listed files and modules, and `expectTypes` walks at compile
time what a layer's public declarations hold, take and return.

<a id="0074"></a>**ADR 0074: A shell turns recording on before start, and fetches the log as text.** `<p>_record(core,
on_line, ctx)`, called before `<p>_start`, turns recording on; the core hands the shell each JSON log line on the core
thread, valid only for the call, and the shell decides where it goes. Part of [ADR
0233](0233-the-log-of-a-session-and-its-replay.md).

<a id="0075"></a>**ADR 0075: A dialog carries its words in a model of its kind.** Confirmation dialogs share one view
model `ConfirmModel` (title, message, primary text, destructive, "don't show again"), form dialogs a
`FormDialogModel`, branch pickers a `BranchPickModel`; the core writes all their words.

<a id="0076"></a>**ADR 0076: A form labels its fields as an enum words its cases.** A form's fields type may declare
`label(field)`, labelling every field or none; the compiled machine has `M.labelOf`, and the header has
`<p>_<Form>_label(field)`.

<a id="0077"></a>**ADR 0077: A condition names the variables it reads.** A machine lists each condition with the
variables it reads (state paths, view, params, payload, error) and names a namespace `holds` with the functions; the
library builds the arguments, checks types and places, and rules out actions whose condition cannot hold in a view.
Part of [ADR 0230](0230-the-ui-machine-and-its-format.md).

<a id="0078"></a>**ADR 0078: The simulator keeps the prefixes that ended with new values.** During exploration the
simulator also keeps a prefix for each first-met combination of the few-valued state values and view that a condition
reads, weighted like any other prefix.

<a id="0079"></a>**ADR 0079: `prepare` only reads, and a call changes the model in its first step.** `prepare` becomes
a reading hook on a `*const` app core; whatever a call changes when it starts is done in its first `step`, which also
checks the request against the model as it then is.

<a id="0080"></a>**ADR 0080: The macOS shell records to a file, and a tool replays a log on the app core.** When
`GITDESK_RECORD` names a file, the macOS shell appends each log line to it; `zig build replay -- <log>` replays a log
on a fresh app core without running effects and reports refusals and differences.

<a id="0081"></a>**ADR 0081: A call that only reads its subject takes no turn.** An operation may say `reads = true`:
its calls neither wait for nor hold their subject's turn, running beside writers and other readers; only writers are
serialized. GitDesk marks its loads as readers and runs git with `GIT_OPTIONAL_LOCKS=0`. Part of [ADR
0230](0230-the-ui-machine-and-its-format.md).

<a id="0082"></a>**ADR 0082: A call that changes the repository reads the diff shown again.** Operations that can
change a working-tree or stash diff list `Git.Diff` after `Git.Status` and re-read the selected diff as last asked
for; diffs are numbered as asked, and an older-numbered one is dropped.

<a id="0083"></a>**ADR 0083: A page of the history names the commit it continues.** `HistoryPage` is `{from, offset,
limit}` with `from` the sha of the newest loaded commit; a page is added only if that commit and offset still match on
arrival, and the `page_abandoned` flag goes.

<a id="0084"></a>**ADR 0084: A comparison that is given up is a call that was replaced.** The `compare_abandoned` flag
is removed: clearing a comparison is itself a call of `Op.LoadCompare`, which replaces the loading one, so the older
call takes no step anyway.

<a id="0085"></a>**ADR 0085: Picking a tab of a comparison loads nothing.** A comparison result holds both the ahead
and behind commits; picking a tab is its own operation `Op.ShowCompareTab` that only sets the model's `tab` and
replaces no running `Op.LoadCompare`.

<a id="0086"></a>**ADR 0086: A comparison or a diff is shown if it is what was asked for last.** The model keeps the
comparison branch and the diff asked for last (`compare_asked`, `Selection.asked`); a loaded comparison or diff is
shown only if it matches, so reads from before a repository switch away and back are dropped.

<a id="0087"></a>**ADR 0087: The macOS shell is drawn with Liquid Glass and needs macOS 26.** The macOS shell uses
AppKit's Liquid Glass (`NSGlassEffectView` for floating chrome, none behind content), a unified toolbar over full-size
content, and refuses to build or run on systems older than macOS 26; macOS 27 API sits behind `#available`. Part of
[ADR 0227](0227-gitdesk-is-a-zig-core-behind-a-c-abi-with-a-native-shell-per-platform.md).

<a id="0090"></a>**ADR 0090: Reordering and squashing commits is a rebase whose steps GitDesk writes.** Reorder and
squash run `git rebase --interactive --no-autostash`, with the step list handed to git through `GIT_SEQUENCE_EDITOR`
as a shell function reading an environment variable; conflicts wait as a rebase, and ranges holding a merge are
refused.

<a id="0091"></a>**ADR 0091: Commits are picked in the order of the history, and wait while some are left.** The
cherry-pick executor sorts the named commits oldest first by walking the history, and the status reports a cherry-pick
or revert as waiting while git's `sequencer/todo` has commits left; continue and abort run git's own sequencer
commands.

<a id="0092"></a>**ADR 0092: Continuing with nothing to commit skips the commit.** When a cherry-pick or revert
stopped and the index equals HEAD, `Git.Continue` runs `--skip` instead of `--continue`; the check comes before the
command, never as a retry after a failed continue.

<a id="0093"></a>**ADR 0093: A confirmation closes when the form under it is no longer valid.** `Form.Invalid` of
`Op.Rebase` and `Op.Commit` routes to `.back` instead of `.stay`, so a confirmation dialog closes and the form beneath
it shows the error on its field.

<a id="0094"></a>**ADR 0094: A read that is not wanted ends quietly.** A failed history page, comparison or diff load
sets no notice when its result would have been dropped anyway as no longer wanted; its repository status is still
taken.

<a id="0095"></a>**ADR 0095: An action counts as never sent while its route has a way not taken.** The simulator's
explorer keeps weighting and preferring an action as "never sent" while any case or `otherwise` of a route it leads to
is still unreached, using a compile-time `leads_to` table.

<a id="0096"></a>**ADR 0096: The toolbar is worded by the model of each main view.** `ChangesModel`, `HistoryModel`
and `StashModel` each carry the toolbar's data: repository, worktree, branch and a `RemoteButton` with action, title,
subtitle, counts, badge and busy state; the remote menu has its own `RemoteMenuModel`.

<a id="0097"></a>**ADR 0097: A commit of the history says whether it is selected and who wrote it.** `CommitInfo`
gains `selected`, `author`, `description` and a core-worded `byline` with an absolute date; `HistoryModel` gains the
selected commit's details, files and diff, and each diff is shown in the main view of its file's kind.

<a id="0098"></a>**ADR 0098: The app names its own menus.** The Repository and Branch menu names and the app's menu
items are texts of the machine (`GD_TEXT_*`), while the platform's standard menus stay worded by the shell; the items
map to the machine's global actions.

<a id="0100"></a>**ADR 0100: A squash merge waits as a merge until it is committed.** While git keeps `SQUASH_MSG`
with no other operation file, the status reports a waiting `merge`; continuing commits with git's message, giving up
runs `git reset --merge`, and a squash that brings nothing resets the index.

<a id="0101"></a>**ADR 0101: A field shows its error once it is touched or holds something.** The app core tracks
which form fields the user touched (`App.touched`) and makes an empty untouched field quiet: no error shown, form
still invalid, submit not offered.

<a id="0102"></a>**ADR 0102: A diff's actions belong to the view that shows it.** The state names the kind of file
whose diff is shown (`selection.diffOf`: working, commit or stash), diff conditions hold only in the matching main
view, the stash view expands nothing, and `DiffView.path` is never null.

<a id="0103"></a>**ADR 0103: A file row carries its folder and its name.** Every file row (`FileChange`,
`CommittedFile`, `ConflictedFile`, `DiffView`) carries `folder` (with trailing slash, null at top level) and `name`
beside `path`, and `ChangesModel` gets a worded file count `filesLabel`.

<a id="0104"></a>**ADR 0104: The toolbar words its help and the remote's menu.** Fixed toolbar tooltips are machine
texts, the remote button words its own tooltip in `RemoteButton.help`, and `RemoteButton.hasMenu` says whether the
remote menu's button is shown (only when a remote exists).

<a id="0105"></a>**ADR 0105: A commit's author has a name, an email and initials.** `CommitDetails` gains
`authorName`, `authorEmail` and `initials`, and history items gain `initials`, computed by the core as the first
letters of the name's first and last word.

<a id="0107"></a>**ADR 0107: No commit is offered while files are conflicted.** `commit.submit` is offered only while
no file is conflicted, the commit button keeps its title, and a commit call that starts or continues once a conflict
exists fails with `Git.Failed` before git is asked.

<a id="0108"></a>**ADR 0108: The core sends no reorder or squash git refuses.** A drag dropped on itself routes to
`.stay` with no call; `CommitInfo` gains `merge` and `rewritable`; a reorder or squash whose rewritten range holds a
loaded merge fails at its first step with an explaining error.

<a id="0109"></a>**ADR 0109: A rejected publish asks to fetch, as a rejected push does.** `Git.PushRejected` of
`Op.PublishBranch` routes to `PushRejectedDialog` like a rejected push, with a message of its own that suggests
fetching or renaming the branch.

<a id="0112"></a>**ADR 0112: The next commit includes lines of a file.** The app core keeps per-file line picks
(`App.partial`); files, hunks and rows report an `Inclusion` of all/some/none; toggle payloads name diff rows counted
from 1; picks survive a re-read diff by line kind, text and occurrence.

<a id="0113"></a>**ADR 0113: Picked lines are a patch the app core builds and git applies.** The app core builds a
patch of the picked lines; the effect `Git.Apply` stages it with `git apply --cached` or discards it with `git apply
--reverse`, from a file `GITDESK_PATCH` in the git folder. A failed commit resets the index.

<a id="0114"></a>**ADR 0114: The fake git counts the changed lines of a file.** The simulation's fake git keeps each
change's changed lines by number, shows them as one hunk, and applies or refuses a patch by those numbers, so the
simulation can commit and discard picked lines.

<a id="0115"></a>**ADR 0115: A worktree is the working tree a repository has open.** A linked worktree opens in place
inside its repository's window: the core makes it current, calls act on it, and `state.json` saves which worktree each
repository has open (`SavedState.worktrees`). The shell effect `Worktree.Open` is removed. Part of [ADR
0235](0235-what-gitdesk-saves-on-disk.md).

<a id="0116"></a>**ADR 0116: A comparison lists its commits as the history does.** A branch comparison reads its ahead
and behind commits as full `CommitInfo`s with one `git log --left-right`, shows them in the history's own list, and
its model words the tabs, placeholder and merge button.

<a id="0117"></a>**ADR 0117: The worktree list is worded by its model, and offers what git does.** The status lists
the worktrees (`git worktree list --porcelain -z`), the worktree list gets a model with an item per worktree, only a
linked worktree that is not open can be removed, and the add dialog offers only branches no worktree has checked out.

<a id="0118"></a>**ADR 0118: The fake git's linked worktree is a repository its main one lists.** In the simulation's
fake git a linked worktree is a repository of its own with its own working tree, index and HEAD, sharing commits,
branches, tags, stashes and remotes with its main one.

<a id="0119"></a>**ADR 0119: The settings are the core's, and a confirmation turns its prompt off.** The app's
settings (which confirmations show, what a branch switch does with changes) live in the core's saved state
`state.json`, not in the shell; the `settings` notification and `gd_notify_settings` are gone. A confirmation's "Do
not show this message again" box turns its prompt off. Part of [ADR
0229](0229-what-is-the-cores-and-what-is-a-shells.md).

<a id="0120"></a>**ADR 0120: A new repository's .gitignore and license are templates of the core.** The Create
Repository dialog offers a few `.gitignore` and license templates compiled into the core (`src/app/templates.zig`),
nothing fetched; the license year is a field of the form because the core has no clock.

<a id="0121"></a>**ADR 0121: The repository settings start with what the repository has.** The repository settings
dialog reads the remote URL, `.gitignore` and local identity before it opens, saves only what changed, removes
`origin` when the URL is emptied, and publishes the branch when opened for a repository without a remote.

<a id="0122"></a>**ADR 0122: A removed repository goes to the trash through the shell.** Moving a removed repository's
folder to the trash is an effect the shell runs, `Folder.Trash`, routed to no executor; the shell also words the
checkbox (the core words it with [ADR 0256](0256-the-core-words-the-remove-dialogs-box.md)). A folder that does not move fails the call and the repository stays in the list. Part of [ADR
0229](0229-what-is-the-cores-and-what-is-a-shells.md).

<a id="0123"></a>**ADR 0123: A menu item that names a value is worded by a model.** The main views' models word the
Branch menu's "Update from main" item, and a commit with several tags gets a menu item per tag with the action
`tag.deleteOne`.

<a id="0124"></a>**ADR 0124: A field is valid, quiet or shows its error.** In `uim` a form field has one of three
states, valid, quiet (invalid with nothing to show yet) or error; `validate` returns a quiet flag per field beside
errors and hints. Over the C ABI a quiet field's error is NULL. Part of [ADR
0231](0231-the-hooks-an-app-core-is-written-against.md).

<a id="0125"></a>**ADR 0125: A form refuses a submit, and the app core hears of it.** In `uim` a submit whose form is
invalid is no longer rejected: the runtime counts it on the form (`refused` in `<p>_form`), calls the optional hook
`onRefused`, and shows the view again. The reason `form_not_valid` is removed, renumbering later ones; `applyError`
hears `prepare`'s error. Part of [ADR 0231](0231-the-hooks-an-app-core-is-written-against.md).

<a id="0126"></a>**ADR 0126: Every error of a form shows after a submit it refused.** In GitDesk an empty untouched
field is quiet, and a refused submit, or a `Form.Invalid` from `prepare`, marks every field of the form touched so all
its errors show until the form starts over.

<a id="0127"></a>**ADR 0127: The layers check names what does IO, and `std.time` does none.** `uim.layers`' pure rule
`Io.none` no longer refuses `std.time`, which reads no clock in Zig 0.17.1, and a project gets no way to allow a path
under a refused one.

<a id="0128"></a>**ADR 0128: A folder of one layer is read when the check runs.** `uim.layers` gets `readFolder`,
which reads every `.zig` file of a folder at test run time as files of one layer, with the build passing the path of
the source copy, so tests stop listing files one by one.

<a id="0129"></a>**ADR 0129: The check by type knows the modules a project names, and sees public declarations.**
`uim.layers` gets `typeViolationsKnowing` and `expectTypesKnowing`, which take named modules so a refused path of
another module is found by type, and privately imported namespaces are checked from a test inside the module.

<a id="0130"></a>**ADR 0130: The header reads a view model by its type too.** The generated C header gets a function
per view model type, `<p>_shown_as_<Type>(event)`, returning the model for any view of that type and NULL otherwise,
beside the per-view functions. The event's layout is unchanged. Part of [ADR 0232](0232-the-c-abi-and-the-header.md).

<a id="0131"></a>**ADR 0131: A reading hook reads what a call in flight was made with.** In `uim` the hooks `state`
and `viewModel` can read a call in flight through `Running.call(op)`: its action, payload, params, request and kept
value, read-only. Events carry no such record and none of it crosses the C ABI. Part of [ADR
0231](0231-the-hooks-an-app-core-is-written-against.md).

<a id="0132"></a>**ADR 0132: A way of a route sets constant params.** In the UI machine format a case of a route, and
its `otherwise` via `otherwise_params`, can set constant params that the runtime merges into the context of the way
taken; the compile-time param checks follow each way. Part of [ADR 0230](0230-the-ui-machine-and-its-format.md).

<a id="0133"></a>**ADR 0133: The diff area says the changes load while a call reads them.** The diff area gets a case
`loading`, "Loading the changes", shown while a diff-loading call in flight was made for the current selection and no
diff is shown yet.

<a id="0134"></a>**ADR 0134: The library checks routes in one pass, and raises the branch limit its own work needs.**
`uim`'s `routesOf` checks for an effect listed twice in one pass, library functions raise Zig's compile-time branch
quota themselves, and a large test machine with 200 effects is compiled as a test.

<a id="0135"></a>**ADR 0135: A replay says how each message ended.** `uim`'s log reader gets `replaying(rt)`, an
iterator that replays a log one message at a time and returns each message's index, input, event and failed check;
`replay` stays, and the event types get names.

<a id="0136"></a>**ADR 0136: The executors watch the working tree, and a task waits for a change.** Changes made
outside the app are detected by a file watcher in the executors, not the shells and not by polling, built on the
third-party Zig library nightwatch (MIT) with FSEvents on macOS; the executor settles events and owns all timing. Part
of [ADR 0228](0228-the-core-is-pure-and-executors-do-its-io.md).

<a id="0137"></a>**ADR 0137: A status read that fails after a command is read again, and then said.** A status read
that fails after a command ran is tried once more; a second failure ends the call with "It was done, but the changes
couldn't be read", marks the status unread, and the error dialog offers to read again.

<a id="0138"></a>**ADR 0138: The saved state names the working tree the core shows.** Operations that open a working
tree read its status first, then save it with `State.Open`, then change the model, so a failed read leaves the saved
state and model unchanged; a start saves what opened, and a removal saves once the next repository opened. Part of
[ADR 0235](0235-what-gitdesk-saves-on-disk.md).

<a id="0139"></a>**ADR 0139: A call the core has no words for runs unseen.** A running call whose `doing` text is
empty is not shown by a shell; which call is seen is decided by the core's wording, not by the shell naming
operations.

<a id="0140"></a>**ADR 0140: The smoke test is a build step apart from the tests.** `zig build smoke` builds the core
and macOS shell and runs the UI smoke script; it is not part of `zig build test` because it needs an awake display and
leaves folders in the Trash.

<a id="0141"></a>**ADR 0141: The gutter words its menu and its marks.** The diff gutter's context menu gets a model
that counts the lines a discard takes back ("Discard 3 Lines"), the hunk item is a fixed text, and each inclusion
mark's help text comes from its enum case.

<a id="0142"></a>**ADR 0142: A merge strategy says what it does with the branches.** Each item of the merge strategy
menu carries a description naming the two compared branches, worded by the app core, without commit counts; the button
ending a comparison has a help text.

<a id="0143"></a>**ADR 0143: The repository settings say whether their name and email apply.**
`FormDialogModel.identityEditable` tells a shell to draw the name and email fields of the repository settings
read-only while git's global config is picked; the fields keep their values and are validated only for a local config.

<a id="0144"></a>**ADR 0144: The history shows the selection of the commits it lists.** While a comparison tab is
shown, the history's details, files and diff are empty unless every selected commit is in the listed tab; the
selection itself is kept, and `commitsLabel` counts what the list shows.

<a id="0146"></a>**ADR 0146: The diff of a file of a merge commit is against its first parent.** The diff of a file of
a single commit, merge commits included, is read with `git show --diff-merges=first-parent`, matching how the commit's
file list is read, instead of git's combined diff.

<a id="0147"></a>**ADR 0147: A commit is marked as not pushed only where there is a remote.** The app core sets
`CommitInfo.unpushed` (not pushed and the repository has a remote) and shells draw the arrow by it; `pushed` stays
exactly what git reports.

<a id="0148"></a>**ADR 0148: The remote of a branch is the one its config names.** A branch's remote is
`branch.<name>.remote`, else `origin`, else the first remote; the status reads it from git's config so it matches what
fetch, pull and push use. `pushRemote` and `pushDefault` are ignored.

<a id="0149"></a>**ADR 0149: A comparison is read again whenever a call can have changed its commits.** Every
operation that can move a branch's commits (commit, amend, pull, merge, rebase, cherry-pick, reset, refresh and
others) lists `Git.Compare` and reads the open comparison again after its status, whether or not the command failed.

<a id="0150"></a>**ADR 0150: No line is picked in a file whose lines are not UTF-8.** A diff flags `notUtf8` when the
parser replaced a byte of a line; such a file's lines can't be picked or discarded individually and it is included or
left out whole, like a binary file.

<a id="0152"></a>**ADR 0152: A time is worded by how long ago it was.** Commit times in the history are worded
relative to the last posted time ("3 hours ago", a date from seven days on), the remote's button says when
`FETCH_HEAD` was last written, and a minute tick refreshes the words.

<a id="0153"></a>**ADR 0153: The app core filters the changed files.** The changed-files filter (a text and five
options) lives in the app core, not the shell: options of one kind widen, kinds narrow, conflicted files always show,
a commit takes every included file even if hidden, and the filter is not saved.

<a id="0154"></a>**ADR 0154: A shell remembers where the user left its dividers.** Divider positions, the hidden
sidebar and window frames are kept by the shell in its platform's store (macOS user defaults), written when a drag
ends, never in the core's saved state, and not at all under a UI script.

<a id="0155"></a>**ADR 0155: nightwatch is a copy in the repository, with a patch.** The file watcher library
nightwatch is vendored in `third_party/nightwatch/` at a fixed commit with its license, carrying one patch to its
FSEvents backend that waits for running callbacks before freeing; every later change to the copy is listed there. Part
of [ADR 0228](0228-the-core-is-pure-and-executors-do-its-io.md).

<a id="0156"></a>**ADR 0156: The machine names its sources, and the host runs them.** A uim machine declares its
sources of unasked messages (name, kinds posted, tasks started, condition, request type); the runtime turns runs on
and off, the host runs them like effects, intervals are a built-in source, and unrouted sources are the shell's
through the C ABI. Part of [ADR 0230](0230-the-ui-machine-and-its-format.md).

<a id="0157"></a>**ADR 0157: The watcher and the tick are sources.** GitDesk's working-tree watcher is the source
`Folder.Watch`, which settles a change and starts the task `ReadChanges` (running `Op.RefreshStatus`), and the minute
tick is the source `Clock.Minute` run by `uim.host.every`.

<a id="0158"></a>**ADR 0158: A source posts the time, and a message carries none.** uim messages, hooks and log lines
carry no time; an interval source may post the time as `uim.Instant` (optionally at once when turned on), read from
the host's `Io`, and the app core keeps it in its model. Part of [ADR
0233](0233-the-log-of-a-session-and-its-replay.md).

<a id="0159"></a>**ADR 0159: The fake git is held against git, and fails as git does.** The simulation's in-memory
fake git is checked against real git by random effect sequences, refuses what git refuses, leaves partial results on
failure through a new optional world hook `left`, models lasting failure causes, and keeps history as a commit graph.

<a id="0160"></a>**ADR 0160: A log is handed out line by line, and says what it was recorded on.** A recorded log is
JSON lines: the first holds the machine's digest and the settings, each later one a message with a hash of what it led
to. The C ABI hands the shell each line through `<p>_record`, and a replay refuses another machine's log. Part of [ADR
0233](0233-the-log-of-a-session-and-its-replay.md).

<a id="0161"></a>**ADR 0161: An effect asked for has its number in its call.** Each effect a call asks for carries a
step number; results, failures and progress reports must name the call id and the step, and one for a step the call
has left is refused as `stale`. The header and the log carry the step. Part of [ADR
0233](0233-the-log-of-a-session-and-its-replay.md).

<a id="0162"></a>**ADR 0162: GitDesk names the oldest git it runs with, and checks it at start.** GitDesk requires git
2.36 or newer; the start first asks the effect `Git.Version`, the app core compares against its constant and ends the
start with `Git.TooOld` on `StartErrorView` if the git is older. Part of [ADR
0227](0227-gitdesk-is-a-zig-core-behind-a-c-abi-with-a-native-shell-per-platform.md).

<a id="0163"></a>**ADR 0163: Apache-2.0, GPL-3.0 and MPL-2.0 are offered as their official texts.** The new-repository
dialog offers Apache-2.0, GPL-3.0 and MPL-2.0 as byte-exact official texts embedded from `src/app/licenses/`, with no
names filled in, and asks for a year only for licenses that have a copyright line.

<a id="0164"></a>**ADR 0164: The toolbar names the repository, and opens the list of repositories.** The main views'
models carry the open repository's name, the toolbar gets a "Current Repository" button that toggles the repository
list, the View menu gets "Show Repository List", and the list marks the open repository.

<a id="0165"></a>**ADR 0165: A failure whose cause lasts is an error of its own.** Executors report four lasting
causes as their own errors (`Git.Missing`, `Repository.Locked`, `Repository.Missing`, `Remote.Failed`), found by
looking at the program, lock file and folder or by the command, never by parsing git's words; the app core words each.

<a id="0166"></a>**ADR 0166: What a menu was opened on is in its params, and nowhere else.** The commit or worktree a
context menu was opened on is carried only in view and operation params (`sha`, `worktree`); `Selection.commit` and
`Selection.worktree` are removed from the model, with no fallback.

<a id="0167"></a>**ADR 0167: The status says what each side did to a conflicted file.** `Status.conflicts` holds for
each conflicted file what ours and theirs did (modified, added, deleted), and the conflicts dialog words each choice
accordingly, such as "Delete the file, as  did".

<a id="0168"></a>**ADR 0168: Patches that stop are named as such, and a rebase stopped to edit says what it waits
for.** A stopped `git am` is its own `Operation.am` worded "applying patches" rather than a rebase, and
`Status.editing` marks a rebase stopped at an `edit` step, with a banner and continuing offered only once no tracked
file is changed.

<a id="0169"></a>**ADR 0169: A shown event carries the model of every open view.** A `Shown` event has an entry for
each open view, bottom to top, each with its kind, params and view model; the runtime builds every model with every
event, and a shell draws each view from its entry. Part of [ADR 0232](0232-the-c-abi-and-the-header.md).

<a id="0170"></a>**ADR 0170: An exploration records every change from outside, and asks a world only for what it
uses.** A world's `disturb` returns one of three cases (nothing, changed, changed with a notification), a change
without a notification is a recorded step, and a world needs the `fail` hook only where an executor can fail with an
error carrying data. Part of [ADR 0234](0234-the-simulation-and-what-a-world-implements.md).

<a id="0171"></a>**ADR 0171: The commit options are a menu whose model says what is on.** The commit options menu gets
a model, `CommitOptionsModel`, with an item per option (label, whether on), and `ChangesModel.commitOptions` lists the
options that are on with a label like "2 options".

<a id="0172"></a>**ADR 0172: The Repository menu gives the open repository its alias.** Global actions
`repository.alias.edit` and `repository.alias.remove` in the Repository menu edit or remove the open repository's
alias; the dialog starts with the current alias and is worded "Edit Alias"/"Create Alias" accordingly.

<a id="0173"></a>**ADR 0173: The conflicts dialog lists the files resolved, and undoing is theirs.** The status lists
resolved files from git's resolve-undo (`Status.resolved`) while an operation waits; the conflicts dialog shows them
as rows offering `conflict.undo`, which runs `git update-index --unresolve` and `git checkout -m`.

<a id="0174"></a>**ADR 0174: A shell quits through the core, and a call that can't be cut short ends first.** Every
way to quit sends `app.quit`; the shell ends the app at the core's quit event by destroying the core, which cancels
safe calls and waits for git commands that rewrite the repository.

<a id="0175"></a>**ADR 0175: A shell says what it can do, and the core offers nothing it can't.** The settings a shell
starts the core with carry `can`, a set of `ShellCan` (`chooseProgram`; its case
`checkForUpdates` is gone with [ADR 0254](0254-gitdesk-checks-for-no-updates.md), `notify` with
[ADR 0257](0257-gitdesk-asks-for-no-permission-to-notify.md), and `installCLI` with
[ADR 0258](0258-gitdesk-ships-no-command-line-tool.md)); machine conditions offer the matching actions, and models omit their parts, only where the shell names the case. Part
of [ADR 0229](0229-what-is-the-cores-and-what-is-a-shells.md).

<a id="0177"></a>**ADR 0177: A patch that is not applied is skipped by its own action.** The status gains
`patchNotApplied` and `patch` while a `git am` waits with nothing in the index; continuing is not offered then, and a
separate action `operation.skip` runs `git am --skip`, with its own banner and dialog wording.

<a id="0178"></a>**ADR 0178: An action that is not offered says why, by a reason of its condition.** A condition may
declare `why`, an enum of reasons, and return `uim.Holds(Why)`; the `Shown` event lists `withheld` actions with reason
id and words from the app core's `whyNot` hook, exposed in the C ABI and checked by the simulator. Part of [ADR
0230](0230-the-ui-machine-and-its-format.md).

<a id="0179"></a>**ADR 0179: A cancelled command may have done part of its work.** A cancelled command counts as one
that happened: the call reads the status after it, a failed read is shown as "Couldn't read the changes" and is not
retried, and the call ends as `Cancelled`.

<a id="0180"></a>**ADR 0180: An exploration runs several seeds at once, and a point any of them reaches is reached.**
`explore` takes a list of seeds and an `Io`, runs each on its own thread, merges coverage so a point is reached if any
seed reached it, reports the first listed seed's violation, and every maker's `make` takes an allocator.

<a id="0181"></a>**ADR 0181: A rebase that applies patches skips a patch that is not applied by its own action.** A
rebase using the apply backend that stops with a patch not applied gets `Status.patchNotApplied`; continuing is not
offered, `operation.skip` runs `git rebase --skip`, and the wording names the commit.

<a id="0182"></a>**ADR 0182: A write of `FETCH_HEAD` is a change of the working tree open.** The watcher treats a
write of the open working tree's own `FETCH_HEAD` as a change that re-reads the status (updating the last-fetched
time); the `FETCH_HEAD` of other worktrees stays noise.

<a id="0183"></a>**ADR 0183: A machine's header is generated with the modules its build names.** `addMachineHeader` in
`uim/build.zig` takes a list of extra modules the machine imports, compiled for the host; GitDesk states its version
once in `build.zig.zon` and hands it to the machine, the header generator and `Info.plist`.

<a id="0184"></a>**ADR 0184: Commits are moved by the keyboard in the history, and the place is the core's.** "Reorder
Commit" starts a move inside the history instead of opening `ReorderMode`: the core holds the target place in
`HistoryModel.moving`, and `reorder.up`, `reorder.down`, `reorder.drop` and `reorder.cancel` move, apply or end it;
`ReorderMode` is removed.

<a id="0185"></a>**ADR 0185: Continuing at an edit stop goes on over an untracked file.** At a rebase's `edit` stop,
continuing is offered once no tracked file is changed (`repo.hasTrackedChanges`), so untracked files no longer
withhold it; the reason and banner say "changes to tracked files".

<a id="0186"></a>**ADR 0186: The status says of a new file whether git tracks it.** A status change has its own
`StatusKind` (`untracked`, `added`, `modified`, `deleted`) in type `Change`, while files of commits and stashes are
`ChangedFile` with the user-facing `ChangeKind`; `git add -N` files are `added`.

<a id="0187"></a>**ADR 0187: A skip or a continue that stops at the next step has succeeded.** `Git.Skip` and
`Git.Continue` read the operation's place before running; if git exits non-zero but the same operation waits at a
later step, the call succeeds, and a route keeps the conflicts dialog open only if something is left.

<a id="0188"></a>**ADR 0188: The conflicts dialog speaks of resolving only where a file was conflicted.**
`ConflictsModel.elsewhere` carries the "resolve with your tool of choice" line only while a file is conflicted, and
`summary` is null where no file was ever conflicted; the header constant `GD_TEXT_resolve_elsewhere` is removed.

<a id="0189"></a>**ADR 0189: "Close" is a text of the core.** "Close" and "This view is not built yet." become texts
of the machine (`GD_TEXT_close`, `GD_TEXT_view_not_built`) that the macOS shell reads; OK and Cancel stay the
platform's.

<a id="0190"></a>**ADR 0190: The menu of a commit's gutter is offered over the diff of one commit.**
`commitDiff.gutter.contextMenu` is offered only when the diff shown is of a single commit, via a new condition
`diffOfOneCommitShown` reading the live-state flag `Selection.diffOfOneCommit`.

<a id="0191"></a>**ADR 0191: With no repository open, the blank slate shows.** `App.Route` shows `NoRepositoriesView`
whenever no repository is open (not only when the list is empty); it offers the repository list to remove missing
ones, and repository-specific global actions require `app.repositoryOpen`.

<a id="0192"></a>**ADR 0192: The list of branches marks the default branch and one not published.** The core adds the
texts "Default" and "Not published" (`GD_TEXT_default_branch`, `GD_TEXT_not_published`); a shell shows them on branch
rows by the row's `isDefault` and `published` bools.

<a id="0193"></a>**ADR 0193: The create-repository dialog says whether the license picked names a year.**
`FormDialogModel.licenseNamesYear`, a `?bool` set for the create-repository dialog from the picked license, tells a
shell to show the year field only for licenses that name a year.

<a id="0194"></a>**ADR 0194: A changed file says how much of it is included once.** `FileChange.included` is removed;
`inclusion` (`all`, `some`, `none`) alone says how much of a file the next commit includes.

<a id="0195"></a>**ADR 0195: The check by type keeps the types it has seen in a table, and raises its own limit.** The
layers check's type walk uses a hash table of seen types, an explicit stack instead of recursion, lazily built place
names, and raises its own compile-time branch quota per place; the public functions are unchanged.

<a id="0196"></a>**ADR 0196: A condition reads a projection of the model that takes a param.** A machine declares
`projections`: named facts of the model that take one param and answer a bool or small enum; conditions read them as
variables, the app core answers through a `project` hook, and the runtime caches answers beside the live state. Part
of [ADR 0230](0230-the-ui-machine-and-its-format.md).

<a id="0197"></a>**ADR 0197: A module checks its private files by type from a test inside it.** A module checks its
private files by type from a test file its root imports in a `test` block; layer rules gain `test_imports`, and
GitDesk moves its rules into a `gitdesk_layers` module with the check in `src/app_types_test.zig`.

<a id="0198"></a>**ADR 0198: A task asked for while it runs runs once more after it ends, where it says so.** A task
in the uim machine format declares `while_running` (`.refused` or `.once_more`); a start of a `.once_more` task while
it runs is taken and runs it again when the call ends. A run never hears what became of its start. GitDesk's
`ReadChanges` uses it. Part of [ADR 0230](0230-the-ui-machine-and-its-format.md).

<a id="0199"></a>**ADR 0199: An event names the message it answers, and a message function returns its number.** The
host numbers each queued message; every message function (Zig and C) returns that number, and every event carries
`answers`: the number, which function sent it, the sender (shell, executor, runner) and its id. `app_rejected` loses
its message fields. Part of [ADR 0232](0232-the-c-abi-and-the-header.md).

<a id="0200"></a>**ADR 0200: A quit waits for the calls that run, and says what it waits for.** The quit action is
taken on every view; with calls in flight the runtime enters a quitting state, tells jobs to stop, takes each report,
and finishes when the last ends. `Shown.quitting` says so. Git commands that write are shielded from the kill and run
to their end. Part of [ADR 0236](0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).

<a id="0201"></a>**ADR 0201: A random session runs through the host, with the world on its threads.** The simulator
gains `simulateHosted`, random sessions through a real `Host` with the world's `execute` on the host's threads under
one lock, ended by a quit, reproduced by a recorded serial history (`replayHosted`). A world's `execute` reads only
the effect's request, subject and the world. Part of [ADR 0234](0234-the-simulation-and-what-a-world-implements.md).

<a id="0202"></a>**ADR 0202: A session through the host quits now and then.** A hosted simulator session chooses
`quit` once in `quit_weight` sends instead of as often as any other action, so sessions run a few hundred messages
instead of ending within a handful.

<a id="0203"></a>**ADR 0203: A driver has the calls in flight from the runtime, and an event hands none to a hook.**
`Entry.data()` and `Shown.calls()` are removed and `Running.made` is no longer optional, so only the runtime can hand
calls in flight to a hook; drivers read `Runtime.state()`, `answer` or the new `Runtime.running(a)`.

<a id="0204"></a>**ADR 0204: A source says how many runs it has, and an effect whether it ends its call.** A source
declares `runs` (`.one` default, or `.many`), which makes the app core's `sources` hook answer `?R` or `[]const R`; an
effect declares `ends_call`, after which the runtime ends the call with `Internal` if `step` asks for more. Both
remove simulator points no round can reach.

<a id="0205"></a>**ADR 0205: The ways of a route are tried, and a project names the points no round can reach.** The
library tries each route's cases at compile time and makes no coverage point for a way no place can take; a project's
simulator maker declares `never`, the points its app core keeps out, which an exploration treats as settled and
reports as a violation if reached.

<a id="0206"></a>**ADR 0206: Destroy turns off every run through the callback that turned it on.** `app_destroy`
passes every run of the shell's that is still on to `on_run` with `on` 0, on the core thread, before it returns; a
shell stops a run only when told and keeps no table of its own. No declaration changes, only the header's stated
contract. Part of [ADR 0232](0232-the-c-abi-and-the-header.md).

<a id="0207"></a>**ADR 0207: The settings name the editor and the terminal, and the shell lists those installed.** The
saved settings hold an editor and a terminal, each a shell-given program id with its name; a new shell effect
`External.Programs` lists those installed when the settings open, open requests carry the program's id, and a missing
program fails as `Program.Missing`. Part of [ADR 0229](0229-what-is-the-cores-and-what-is-a-shells.md).

<a id="0208"></a>**ADR 0208: An error route says that its error is not shown, and a cancel shows none.** An error
route in the machine format can be `quiet`, so the event it leads to carries no error and the one attached is cleared;
GitDesk's route for `Cancelled` is quiet, so a cancelled clone shows no empty error box.

<a id="0209"></a>**ADR 0209: The macOS shell draws the lists of the toolbar as popovers.** The macOS shell draws the
toolbar's lists of repositories and worktrees as popovers, with a row's context menu opening beside its row, all marks
shown and keyboard navigation, instead of AppKit menus.

<a id="0210"></a>**ADR 0210: A rebase over changes offers to stash them first.** A rebase, reorder or squash started
with a changed working tree opens a confirmation, then stashes, runs the rewrite and pops the stash; a rewrite that
stops at a conflict keeps the stash for the user to restore. `--autostash` is not used.

<a id="0211"></a>**ADR 0211: The simulator holds an `Internal` error by the call that ended with it.** The runtime
tells its probe the error a call ended with, and the simulator reports an `Internal` from that instead of from the
event's error, so a quiet error route cannot hide a bug.

<a id="0212"></a>**ADR 0212: A shell is told to stop an effect of its own where an executor is told to stop.** The
host tells the shell to stop one of its own effects through a new callback `on_effect_stop` (a fourth parameter of
`app_start`) at a cancel, a replacement, a failure, a waiting quit and destroy. The shell still resolves it while the
core lives; after `app_destroy` only release functions may be called. Part of [ADR
0229](0229-what-is-the-cores-and-what-is-a-shells.md).

<a id="0213"></a>**ADR 0213: The main window has a sidebar that navigates, and three panes.** The macOS window becomes
a sidebar listing the areas Changes, History and Stashed Changes, a content list and a detail; the core supplies the
rows in each main view's model and one action `area.select` replaces `view.changes`, `view.history` and `stash.show`.
Hiding the sidebar and widths are the shell's.

<a id="0214"></a>**ADR 0214: A name among many is found at compile time by a hash of its bytes.** The library's
compile-time lookups of action, view and C names use a hash table (`check.NameTable`, FNV-1a) instead of linear
searches, cutting compile time with byte-identical output.

<a id="0215"></a>**ADR 0215: The sidebar lists the branches as a tree, and selecting one shows its history.** The
sidebar gains "Branches" and "Remote Branches" as trees split at `/`, rows supplied flat by the core; a click shows
that branch's history without checking it out, a double click checks out, and a remote branch checks out or creates
its tracking branch. The toolbar's branch list goes.

<a id="0216"></a>**ADR 0216: A machine has windows, each with its own views and calls.** One uim core serves every
window of an app: the machine names window kinds with params and state, each window has its own view stack, revision
and blocking slot, targets open, reopen and close windows, `app` actions need no window, and effects may take named
turns. Messages, events, the log and the C ABI name the window. Part of [ADR
0236](0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).

<a id="0217"></a>**ADR 0217: Each repository opens in a window of its own.** GitDesk opens one window per repository
on one core, with window kinds `Repository`, `Settings` and `About`. `state.json` saves the open `windows` in place of
`current`; saved-state effects take a runtime turn instead of a mutex; closing the last window leaves the app running;
settings apply at once. Part of [ADR 0236](0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).

<a id="0218"></a>**ADR 0218: A stash push says whether it stashed, and a stash is restored where nothing was
rewritten.** `Git.StashPush` returns whether it made a stash, found by reading `refs/stash` before and after; the
following pop runs only if it did, and a rebase, reorder, squash or switch that fails without stopping restores the
stash.

<a id="0219"></a>**ADR 0219: The toolbar has one section beside the sidebar's.** The macOS toolbar drops its second
tracking separator: after the sidebar's toggle, all items form one section over the list and the detail, because
AppKit misplaced the separator with wide buttons.

<a id="0220"></a>**ADR 0220: A window with no view, the close that asks, and the steps of the windows.** A window with
no view and no blocking call fails the machine with `no_view`; the closing action is the one `global` action whose
`do` is `.close`, an asking close being another action; the log names the window from 0216's step 4. Part of [ADR
0236](0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).

<a id="0221"></a>**ADR 0221: What a busy window takes, and what a message to no window is.** `.openAt` skips its
target when the window's slot is blocked, `.reopen` is reachable only from an action or operation, `app` actions are
checked against no revision, a message to a closed window is `stale`, and a close waits for replaced calls too. Part
of [ADR 0236](0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).

<a id="0222"></a>**ADR 0222: An operation goes back to the history of the branch checked out.** A new effect-less
operation `Op.ShowHistory` clears the branch shown; `area.select` of History runs it while a branch is shown, and
`branch.compare` goes through it, so the comparison is offered again.

<a id="0223"></a>**ADR 0223: The list of repositories has no menu of its rows.** Rows of the repository list lose
their context menu; actions on a repository apply to the open one from the Repository menu, the macOS list stays a
menu, and a repository whose folder is gone asks whether to remove it.

<a id="0224"></a>**ADR 0224: What a place with no window reads, and what a reopen leaves.** A projection can be read
with no window, a `Busy` from a `.reopen` met while routing an error is not routed again, the shown event carries an
app error no window shows, and cancelling a call of a closing window is refused. Part of [ADR
0236](0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).

<a id="0225"></a>**ADR 0225: The sidebar lists the worktrees.** The sidebar gains a "Worktrees" group under the
branches, shown when the repository has more than one; a double click or the row's menu switches to a worktree, and
the toolbar's worktree button and foldout go.

<a id="0226"></a>**ADR 0226: The repository's button is at the toolbar's trailing edge.** The macOS toolbar has no
leading group: after the sidebar toggle comes a flexible space, then the repository's button, the diff settings and
the remote's button last.

