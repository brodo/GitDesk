# An action takes what the app core gives it

## What a person sees

This is about a person who writes a machine and its app core against the library. The app's
user sees nothing of it, but where noted below.

A command acts on something: the note a context menu was opened on, the path typed into a
dialog. The library carries that to what the command opens by the command's context: the
params of the view it is sent in, the constants the machine writes beside it and the payload
the shell sends with it. A view or a command takes from the context the params it declares,
and the checks prove each required one there on every way to it. Two values that every desktop
app has are in none of the three: **what is selected**, which the app core keeps in its model,
and **what was typed into a form**, which the app core keeps in its store of forms.

**A menu bar item that acts on the selection, today.** The context menu of a note has Delete,
dimmed while the note is pinned; the menu bar has Note › Delete for the note selected, and so
do a toolbar button and a key. The author writes the command twice:

- **The state keeps a copy of each fact of the selection:** "a note is selected", "the note
  selected is pinned", beside the projection "this note is pinned" that the menu's condition
  reads, because a condition of the main view has no note to ask about.
- **A second condition per command** reads those copies, beside the one the menu reads, with
  the reasons of each written twice.
- **A route that warns first takes a second case,** "the note selected is shared", beside "this
  note is shared", for the same dialog.
- **The dialog and the command take the note as optional,** and the app core puts the selected
  one in where none came, in every place that reads it: the checks can no longer prove the note
  there, and a command that runs without one fails in the app core instead of not compiling.
- **A command whose menu item sends a payload is a second command in the menu bar,** which has
  nothing to send: the menu's Duplicate as… carries the note under the name the dialog takes,
  so the menu bar has a Duplicate as… of its own name, with a flag the app core reads.

**A dialog that opens another with what was typed, today.** Add Note asks for a file; its
"Create a new one instead" opens the dialog that creates a note in its place, with the file
typed so far as the new note's folder and name. The file is a value of the form of the first
dialog, which closes, and no params of the second. The author writes a command that does nothing
but copy the file into the app core, a field of the app core that holds it, and an `onOpen` of
the second dialog that takes it and clears it, which a test holds to having cleared it.

**What they would write.** The command says what the app core gives it, and the app core gives
it from its model when the command is sent:

```zig
.{ .name = .@"note.delete", .do = .to(.ConfirmDeleteDialog), .when = .canDelete, .given = Selected },
.{ .name = .@"note.create.open", .do = .replace(.CreateNoteDialog), .given = NewNote },
```

```zig
pub fn given(app: *const App, _: Allocator, comptime view: ?M.View, comptime action: M.Action, …) M.GivenOf(…) {
    return switch (action) {
        .@"note.delete" => .{ .id = app.selected },                // the note selected, or none
        .@"note.create.open" => app.newNoteFrom(app.forms.get(.AddNote)),  // folder and name
        else => comptime unreachable,
    };
}
```

What it is given goes into the command's context by its names, as a payload does, so the
dialog takes the note's `id`, the projection "this note is pinned" answers for the note selected,
the menu's condition says Delete of both, the route's one case warns of both, and the second
dialog's form opens with the folder and the name filled in, as a param fills the field of its
name. Nothing is copied into the state, nothing is written twice, and the note is required again
where a dialog needs one: the checks prove it there, from the menu by the menu's params, from
the menu bar because Delete is offered only where a note is given (below).

**What is recommended.**

1. **An action names the type of what the app core gives it, `given`,** a struct, where it
   stands: in a view, among the global actions or the app's. The app core answers by a reading
   hook, `given(view, action, window, params, running)`, typed per place, from its model and the
   top view's params; it is no message and no payload, and the shell sends nothing for it.
2. **What it is given fills the context by its names,** after the top view's params and beside
   the action's constants and its payload, none of which may name the same field: one value of
   one name per send. A view or an operation takes what it declares from there, as from the
   rest of the context, and a route reads it.
3. **The action's `when` reads it as the params of the top view are read:** `.param(.id)`, and
   every projection of `id`, read what the action is given where its type has `id`. So one
   condition says a command of a menu and of the menu bar, and a field that is null, nothing
   selected, gives its reason, "Select a note", where the function takes it as a `?T`.
4. **A param a condition proves there counts as supplied.** A required param of a view or an
   operation is supplied on a way where a field of what the action is given has it as a `T`, or
   as a `?T` where the action's `when` holds for no value with the param null: the library tries
   the condition at compile time with the param null and every value of the few-valued
   variables beside it, as it tries a condition already. The rule holds for a `?T` param of the
   top view too.
5. **The answer stands as long as the live state does,** asked once per action and message where
   the action's `when` reads it or the action is sent, and the answer the send's availability
   read is the one its context takes.

Why: the selection and what was typed are values of the model, which the app core keeps and
changes by itself, as a reload drops a note or a sync renames one. A command takes them when it
is sent, as it takes a payload when the shell sends it, so they are as fresh as a payload is and
the model keeps the one copy. The library gains one source of the context, and every rule that
holds of the context, the scoping of params, one type per name, the proof of required params,
holds of it.

Other apps want the same. Every desktop app has a menu bar, a toolbar and keys that act on the
selection, as the platform asks: Mail's Message › Move to… for the message selected, a file
manager's File › Rename… for the file selected, a photo editor's Image › Rotate for the photo
selected, each also in the item's context menu. A wizard hands what one step typed to the next,
which takes its place. A Save As whose name is taken asks "Replace …?" naming what was typed. A
search field opens its results for what was typed. AppKit's menu items ask whoever holds the
selection whether they can act, and that one acts on its own selection; the library's form of
it is a condition and a context that the app core's answer fills.

**What GitHub Desktop and Tower do there:** they decide nothing here, as this is the library's
format. The commands of GitDesk it serves are those of
[ADR 0259](0259-the-menu-bar-acts-on-what-is-selected.md), which GitHub Desktop has in its
context menus alone, and the dialog that creates a repository from the one that adds one, as
GitHub Desktop has it.

**What the app's user sees:** in GitDesk, nothing at once; the menus of a commit, of a changed
file and of a file of a commit say why an item is dimmed, as the menu bar's do, since one
condition with its reasons says both.

**What it costs to undo:** `given` goes from the format and the hook from the app core; a
machine that uses it moves the selection back into its state, its conditions back to two per
command and its dialogs back to optional params. No log, nothing a shell passes, no event and no
header changes either way; the digest of a machine takes in its given types, so a log of a
machine that gains one replays on its old digest only, as after any change of a machine.

## Considered options

- **The shell passes the selected value with the action, as its payload.** It changes what a
  shell passes, and puts in the shell a rule of what can be acted on, which the shell can't dim
  an item by without evaluating the condition itself
  ([ADR 0259](0259-the-menu-bar-acts-on-what-is-selected.md) refused it).
- **A projection falls back to a value the app core names where the param is absent.** It
  serves the conditions alone: the dialogs and the commands still take the value as optional and
  from the app core, and a command whose menu item sends a payload is still a second command.
- **A view's params the app core gives from its state, read anew with each message.** Every
  action of the view, the global ones among them, then carries the selection into whatever it
  opens, a dialog of another meaning of the name too, which ADR 0230 refuses of params that
  every view inherits; and a view's params change while it is open without a new revision, so a
  message sent for them is not refused as stale.
- **The selection as the main view's params, given anew by the action that selects.** Each
  click changes the revision, so the next click, sent for the view as it was drawn, is stale;
  and the app core changes the selection by itself, as a reload drops what was selected, which
  the params keep.
- **A selection the library holds per view, which the shell reports as it reports an edit.** It
  is a second copy of a value of the model that the app core changes by itself, and the library
  holds none of the app's state; a form's values are the app core's too, in its store.
- **A payload the app core fills, `.payload = T` with a mark.** A payload is what the shell
  sends, with one type per action name and one send in the header; filled in one place and sent
  in another, the send's pointer means two things, and a menu's item and the menu bar's are two
  commands again.
- **A field of the top view's form into the context by its name, declared beside the action,**
  as `openFor` fills a field from a param the other way ([ADR 0066](index.md#0066)). It
  serves forms alone, and the value is often the app core's to shape, as a path is split into
  a folder and a name; the hook serves both, and the declaration can come later as a shorthand.
- **What the action is given as a variable of its own, `.given`, beside the params.** Two ways
  to read one value, and the menu's conditions and projections, which read a param, would not
  serve the menu bar.
- **A given that may be null as a whole, `?G`, the action not offered then.** Nothing could say
  why it is dimmed; a `?T` field, read by a condition with reasons, says it.

## Consequences

- **To undo:** as above; the machines and app cores that use it change, and nothing on disk or
  across the C ABI does.
- Supersedes nothing; it adds to [ADR 0230](0230-the-ui-machine-and-its-format.md), whose
  "A view or an operation holds only the params it declares, taken from an action's context: the
  top view's params, the action's constants and its payload" gains "and what the app core gives
  the action". ADR 0230 refuses a value of the state as a constant of a way of a route, as "a
  copy that goes stale"; what an action is given is read at its send, in the message that makes
  its context, as a payload is, and is no constant the checks read.
- A machine whose app core gives a value that its condition did not read the same way, a hook
  that answers by more than the model, is the app core's mistake: the hook is a reading hook,
  as `project` is, and its answer stands while the live state does.
- A log line holds no given value: a replay asks the app core again, which answers as the
  session's did, since it is a function of the model. The simulator makes no value of it: what
  is selected comes of what a session did.
- The trial that proves a param there serves every `?T` param a `when` reads, so a dialog that
  needs a note and a menu that holds it optional can require it where a condition says so.

## What changes, by name

The spike, which became [uim/test/given_test.zig](../../uim/test/given_test.zig), tried on
today's library, from outside it, what the design relies on in the compiler, with a table of
the places beside the machine where the format would hold them:

- **A hook typed per place, found from the ids an action is sent with,** by a loop over the
  places alone, compiles and runs for a view of 1101 actions, each given a value, with the
  compiler's default limit of branches in the test's code.
- **The type of a place is a lookup, made once per machine:** a search of the places at each
  place, and a function that builds the table anew at each place, exceeded 100 000 branches at
  1101 places; a declaration of a type, a table by view and action, did not. `M.GivenOf` is such
  a table.
- **What a place is given fills `M.Context` by its names,** and a dialog takes its required param
  from it.
- **A condition reads a param from what the action is given, and a projection of it,** with the
  machine's own function and the app core's `project`, and gives its reasons: the note pinned,
  none selected, a sync.
- **The trial proves a param there where a condition holds:** Delete, which gives a reason for a
  null id, proves it; Copy, which holds with none, doesn't; one that reads a string beside it is
  not tried.

**The format** ([ui-machine-format.md](../../uim/docs/ui-machine-format.md)):

- `def.Action.given: ?type`, a struct; section 3.1 says it, section 3.2 puts it in the context,
  after the top view's params, and section 6 says that `.param(.name)` and a projection in an
  action's `when` read its field of that name where it has one.
- Section 10 has the reading hook `given(view, action, window, params, running)`, which answers
  `M.GivenOf(view, action)`; `M.GivenOf` is `void` where the place is given nothing. The view is
  a `?M.View`, null for an action of the app, which acts in no window, with no params.

**The checks** (section 9): `given` is a struct, each field a param some view, operation or
payload declares, of its type up to `?`; no field has the name of a field of the action's
payload or of one of its constants; a required param is supplied by a field of `given` as a `T`,
or as a `?T` where the action's `when` proves it, as it is for a `?T` param of the top view; the
trial and `canHold` take the fields of `given` as params the place holds; `App.of` refuses an
app core without `given` for a machine with one.

**The runtime:** the context of a send, and the variables of its `when`, take the answer, kept
beside the live state per window and once for the app, as the answers of the projections are.

**The simulator:** `canHold`, the points of the actions and the inputs of an exploration take the
places' given types; it sends no new message and makes no value of a given type.

**The log, the header and the C ABI:** nothing changes; the digest takes in the given types.

**What GitDesk's machine and core would drop:**

- 5 window variables of `Selection`: `fileOf`, `fileHasExtension`, `commitIsHead`,
  `commitPushed` and `commitTagged`. `commits` and `commitsRewritable` stay for Reorder, which
  acts on several commits, unless it is given the commits and a projection of them takes their
  place.
- 8 conditions, each command's of the menu bar beside the menu's: `changedFileSelected`,
  `changedFileWithExtensionSelected` and `commitFileSelected`, as the menu's `hasPath` and
  `pathHasExtension` read the path given; `selectedCommitIsHead`, `selectedCommitIsNotHead`,
  `selectedCommitNotPushed`, `selectedCommitTagged` and `selectedCommitPushed`, which merge into
  the menu's `commitIsHead`, `commitNotPushed`, `commitIsNotHead`, `commitHasTag` and
  `commitPushed`: these take their reasons and read the sha as a `?T`. `oneCommitSelected` and
  `oneCommitOfCurrentSelected` stay, reading the sha given in place of the count of the commits
  selected, and stand in the menu too.
- 1 action, `commit.createBranchFromSelection`, as `commit.createBranch` is given its start
  point in the menu and in the menu bar and takes no payload; 1 operation, `Op.CarryPath`, with
  the app core's `carried` and the branch of `onOpen` that takes it; 1 case of `Amend.Route`.
- 2 params, the `ofSelection` of `MaybeStartPoint` and of `DiscardParams`, and the optional
  `sha` of the dialogs and operations that the selection reaches, which become required where
  a condition proves them; and about 20 places of the app core that read
  `p.sha orelse app.selectedCommit()` and its likes.
- It gains one hook, `given`, with a case per kind of value: the commit selected, the changed
  file selected, the file selected, the place a repository is created at.

Relations: issue 3b5a4d3 "A projection reads a value the app core picks where the top view has no
param" and issue b6cad84 "An action hands a form's value to the view it opens", which it answers
as one; ADR 0230, which it adds to; ADR 0259, whose workaround it removes, and whose refused
option, the library's projections reading the selection, it is not: the projections read params
as they do, and the library gains a source of the context that serves any app; ADR 0066, whose
`openFor` fills the second dialog's fields; ADR 0196, the projections.
