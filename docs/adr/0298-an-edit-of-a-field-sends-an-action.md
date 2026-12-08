# An edit of a field sends an action

## What an app's author writes and what a shell sends

**What happened before.** An edit of a form's field changed the form's values and nothing else:
it was no action, and nothing navigated or started. An app whose form reads something as a
field is edited, such as a search field that searches the book open as it is typed into, or the
branch picker of GitDesk's merge and rebase dialogs, which reads what a merge of the branch
picked would do (`Op.PreviewMerge`), declared an action of the view beside the form, and the
shell sent it after the edit, with the value it sent the edit:

```zig
.{ .name = .FindPanel, .kind = .dialog, .form = .Find, .actions = &.{
    .{ .name = .@"find.text.edited", .do = .to(.@"Op.Find"), .payload = Query }, // struct { text: []const u8 }
    .{ .name = .@"find.close", .do = .back },
} },
```

```c
reader_edit_Find_text(core, window, revision, "whale");      // the edit
reader_send_find_text_edited(core, window, revision, query); // and the read, by the shell
```

Each shell sent the two, in that order, with one value. The machine couldn't say that the edit
starts the read: a shell that sent the edit alone read nothing, and no check, no simulation and no
log told, since the action was one the shell might send or not.

## Decision

The action says that an edit of a field of its view's form sends it, with `on_edit`, and the
shell sends the edit alone:

```zig
.{ .name = .FindPanel, .kind = .dialog, .form = .Find, .actions = &.{
    .{ .name = .@"find.text.edited", .on_edit = .text, .do = .to(.@"Op.Find"), .payload = Query },
    .{ .name = .@"find.close", .do = .back },
} },
```

```c
reader_edit_Find_text(core, window, revision, "whale"); // the edit; the runtime takes the action
```

- **The payload is the value edited.** The payload type is a struct of one field, of the name of
  the form's field and of the type it holds: `T` where the field is `?T`. The runtime fills it
  from the edit. Any other payload, none among them, doesn't compile, and the message names the
  struct it takes: `views.FindPanel.actions.find.text.edited.on_edit: its payload's text is
  ?[]const u8, the field holds []const u8`.
- **It is taken in the message of the edit.** An edit that is applied, and that carries the
  field, takes the action after the app core's `edit` hook merged it, as a send would take it
  then: its `when` is read, its context made of the window's params, the view's, what the app
  core gives it, its constants and the payload, and its `do` resolved. The event of the edit is
  the event of both, with the call in `running`. An edit that carries two such fields takes their
  actions in the order of the form's fields.
- **The view that takes it** is the one nearest the top of the window with the form, as the edit
  reaches the form there, wherever it is in the stack: nothing over it closes.
- **Where it isn't available, the edit stands.** Where its `when` doesn't hold, or a blocking call
  keeps the actions of the window out, the edit is applied and the action is not taken; the event
  is the edit's `Shown`, and nothing is `Rejected`. An edit the runtime refuses, stale, of a form
  no open view has, or to a window that closes, takes nothing, and while the app decides to quit
  an edit takes none.
- **A value a form opens with sends nothing.** A field set as the view opens, from a param
  (`openFor`) or a preset of the model, is no edit: a dialog that opens with a branch picked
  reads nothing until the person picks another. The action that opens the view can lead to the
  read with its `then` where an app wants it.
- **It doesn't navigate.** Its `do` is `.stay`, a concurrent operation whose `then` is `.stay`
  (the action's or the operation's), or a route whose ways are such: an edit leaves the view the
  person types into in front, and an edit that takes two actions takes them in one view. Any
  other `do` doesn't compile. An error of its call at once follows its route, as for any action.
- **The shell never sends it.** It is in no entry's `actions` or `withheld`, the header has no
  `send` of an action whose every view takes it `on_edit` (`M.sentByEditsAlone`), and a `send` of
  it is rejected as `not_available` with the detail "an edit of Find.text sends it".
  `valid_form` on it doesn't compile: it submits nothing. Nor does `on_edit` of a secret field
  (`?uim.Secret`): a log writes it `"•"`, and a replay would hand the call that.
- **What is in flight when the next edit comes** is the operation's mode's business, as for any
  action, and only a concurrent one is allowed: latest wins, of one subject. The call of the edit
  before is replaced, takes no step more, its effect in flight is told to stop
  (`Job.isCancelled`), and the app core hears `Superseded`. A search typed letter by letter
  searches for the last text; a reader of a book (`reads = true`, the book its subject) is
  replaced by the next read of that book alone. A call that should run to its end beside the next
  has a subject of its own.
- **The library runs a wait.** A read that should start only once the typing pauses waits in its
  first step: an effect whose request is `uim.Wait`, which the library's `uim.host.wait` runs,
  routed with `Executor.of(effect, uim.host.wait)` as `uim.host.every` runs an interval. It ends
  once the time has passed, or with `Cancelled` as soon as its job is told to stop, so the next
  edit replaces the call while it waits and the wait ends at once. An executor of an app's that
  waits does so with `job.sleep(duration)`, which a stop wakes. The time stays out of the
  runtime, and a log replays it: the wait's end is a line as any effect's.

**Why.** Everything an action has holds: its `when`, its context, `given`, its constants and its
`then` override work as they work for a send; `call.action` names the action with its payload,
which `prepare` and `subject` switch over as they did, so an app core that reads it changes
nothing; and the slot, latest wins and the checks of what an action could start apply as they
are. The machine says what an edit does: the checks hold the payload to the field, the simulator
explores the edit and finds the calls it makes, and a log of the edit replays the call. A shell
does less: it reports what the person did, the edit, and nothing it would have to know to follow
it with.

## Consequences

- To undo: moderate, and it grows with each app that uses it. Taking `on_edit` out again makes
  every machine that declares it fail to compile, GitDesk's among them, and each of their shells
  send the action again after the edit, on every platform. The log's format doesn't change: its
  line is the edit, and the action is derived from the machine; but a log recorded where an edit
  started a call replays otherwise on a library without it, at its first such edit, and the
  machine's digest changes with `on_edit`. The C ABI changes only by what it leaves out: no
  `send` for such an action. Nothing a shell passes changes, and the simulator's worlds implement
  nothing new: a world answers a wait as it answers any effect.
- The library: `uim.def.Action.on_edit`, its checks (section 9 of uim's format), the runtime's
  edit, the header, the simulator, which never offers such an action and holds that no event
  offers or withholds it, `uim.Wait`, `uim.host.wait`, `Job.sleep` and `check.waitEffect`.
  [The spike and the tests](https://github.com/brodo/uim/blob/main/test/on_edit_test.zig) try
  the check of the payload against the field's type on the compiled machine's types, and an edit
  typed while the read before waits replacing it, through the runtime and through a host.
- GitDesk: `dialog.branch.select` of `MergeDialog` and `RebaseDialog` takes `.on_edit = .branch`
  (`t.Branch` is `struct { branch: []const u8 }`, the field `?[]const u8`), and the macOS shell's
  `BranchPickSheet` sends the edit alone.

## Considered options

- **Declared on the form** (`forms`: `.{ .name = .Find, .type = FindFields, .on_edit = … }`): a
  form is not one view's; one opens without a view, or outlives it, and two views may name it.
  An action needs a view for its `when`, its params and its context. Refused.
- **Declared on the fields type**, as its labels are (`pub const on_edit` in `FindFields`): the
  type would name the machine's operations, and forms of one fields type would start the same
  reads; a label is a word, not what the machine does. Refused.
- **On the view, a field and a target with no action** (`.edits = &.{.{ .field = .text, .do =
  .to(.@"Op.Find") }}`): `call.action` would need a case that is no action, which every
  `prepare` and `subject` switches over, and the field would lack the `when`, `given`, constants
  and `then` an action has, or grow its own of each. Refused.
- **A wait in the format** (`.on_edit = .text, .after_ms = 250`): the runtime would hold the
  action back for a time, and a message carries no time: the driver would send a message of its
  own when the time is up, a new line of the log, and the simulator a new choice. The effect that
  waits does it with what there is. Refused.
- **The shell waits, and sends the edit once the typing pauses:** the core can't say it, each
  shell would wait otherwise, and the form's values would lag behind what the field shows, which
  `edits` counts against. Refused.
- **Any `do`, an edit that navigates** (an edit that opens a view of suggestions): the view the
  person types into would leave the front, and two such fields in one edit would take their
  actions in different views. Suggestions are the view model of the view with the field.
  Refused.
- **Blocking and detached operations:** the window would be busy while the person types, and
  the edits after it would take nothing. Refused.
- **The calls of the edits before run to their end** (`once_more`, as a task's): the result of a
  read of a text no longer in the field is of no use; an app that wants each to end gives each a
  subject of its own. Refused.
- **An edit that leaves the action out is rejected:** the person's text would be lost where a
  condition doesn't hold. Refused.
- **A form's opening takes the `on_edit` actions of the fields it opens with set:** an opening is
  an action already, which leads where its author says; a read at every opening would run where
  the author wanted none. Refused.
