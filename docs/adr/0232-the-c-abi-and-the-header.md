# The C ABI and the header

How a core built on `uim` meets its shells: the threads of the host, how a message goes in and an
event comes out, how a value of the machine's types is laid out in C, what the generated header
holds, and what `<p>_destroy` promises. `<p>` is the prefix a project exports under, `gd` for
GitDesk. What a window adds to a message and to the shown event is
[ADR 0236](0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).

## Decision

### Threads

- **The runtime is synchronous, and one core thread owns it and the app core.** A call in flight is
  data in a table, not a suspended function, so nothing needs async, which Zig lacks. The core
  thread handles every message in arrival order, whether a shell, an executor or the run of a
  source sent it; concurrency exists only in the executors, so the model needs no lock.
- **The host runs on `std.Io`.** The core thread and each executor are tasks of the `Io` it is
  handed. Executors need an `Io` for files, processes and the network anyway, a test passes another
  in the same place, and a thread pool of the host's own would double the `Io`'s.
- **The mailbox never blocks a sender.** It is the host's own unbounded queue: a message function
  copies its data, links the message in and returns. A shell sends from its UI thread and from
  inside a callback, where waiting for the core thread is a deadlock, which a queue of a fixed
  size would allow. The allocator is therefore thread-safe, and a host that can't allocate fails.
- **Events reach a shell through a callback, on the core thread.** Progress, results of executors
  and posts of sources answer no call of the shell, so an event can't be a return value. A query
  such as `<p>_slice` waits for the core thread and is never made from inside a callback.
- **Requests leave the runtime one way:** a driver takes every effect a message started, in any
  mode, from `takeStarted` after the message. The message itself returns the event a shell sees:
  `shown`, `rejected`, `finished` or `failed`, a `shown` holding the blocking call in `running`
  while the machine waits. No event exists that a shell never sees, and a host asks once.

### Messages and events

- **Every function takes ids, not names.** A view, an operation, an effect, an error, an action, a
  form, a notification kind, a list, a task and a source are each named by their index in the
  machine, a constant of the header. A name costs a lookup per call and lets a shell misspell what
  the compiler can check. An id out of range refuses the message.
- **A message names the revision of the view stack it was sent for,** which each `shown` carries
  and which changes only as a view opens or closes; one for an older stack is refused as stale and
  dropped without a word to the user. The shell runs behind the core, and action names are shared
  between dialogs, so a second click would otherwise confirm the dialog the first one opened. A
  revision per event would refuse a click after every progress report.
- **A send names no view.** It is the revision, the action and the payload: the revision refuses a
  message for another stack, and an action has one payload type in the whole machine, so the
  action alone says what the payload points to. An edit names its form, a slice its list.
- **Every message function returns the number of its message, and every event names the message
  it answers.** The mailbox numbers a message as it queues it, so the numbers follow the order the
  core thread handles them, whoever sent each. An event's `answers` holds the number, which
  function sent it, the sender (the shell, an executor or a runner) and the id it was about. A
  message leads to one event or none. A shell that draws ignores it; one that waits for what its
  message led to, as a test does, has no other way to tell its events from a runner's. The runtime
  numbers nothing: its functions return their event, and a log
  ([ADR 0233](0233-the-log-of-a-session-and-its-replay.md)) holds no number.
- **A wrong call is answered with a `rejected` event,** with a reason of an enum: a queued message
  has no return value for an error. A message sent before `<p>_start` returns 0 and is dropped.
- **A shown event carries the model of every open view:** an entry per view of the stack, the
  bottom one first, with its id, kind, params and view model, built anew for each event. A view
  under a dialog, a popover or a menu stays on screen and shows what its entry says now; a shell
  keeps no model of an earlier event and asks the core for none. The form and the actions are the
  top view's. A shown event is a whole snapshot, so a shell that falls behind may drop all but
  the newest; it keeps every effect.
- **An entry of `running` carries the words and the latest progress of its call,** the same for
  every view, so no view model lists the calls. The progress is a `const void *` that the entry's
  effect types: `<p>_running` keeps one layout for every machine, which a pointer per effect
  would end.
- **The form of the top view is in the event, in the library's envelope:** whether it is valid,
  an error and a hint per field, and `edits`, the number of edits of the form the runtime
  received, refused ones too. A text field compares it with the edits it sent to tell the echo of
  an older keystroke, and pairs no refusal with an edit. The hook that fills it is in
  [ADR 0231](0231-the-hooks-an-app-core-is-written-against.md).

### Values

- **Every value that crosses has a type in the machine and crosses as the C struct of that type,
  by one copy each way.** Nothing crosses as text a shell parses, nor as a tree it walks by name:
  each shell would write a model of every value by hand, and nothing would tell it when the
  machine changes one. The core works on plain Zig types; `uim.cabi` builds the C struct of a type
  at compile time and converts, so no hook or executor writes a flag or a pointer with a count.
- **The layout is fixed:** a string is a `const char *` of UTF-8 that ends with a zero byte, an int
  the C int of its width, a bool a `uint8_t`, an enum a C enum of the index of its case, a list a
  pointer and a count, a `?T` a `has_x` flag before its field, a struct held by value.
- **A tagged union is a tag and a pointer per case that holds a value,** `NULL` unless the tag
  names the case; an event is laid out so too. A C `union` by value lets a shell read another
  case's bytes, and a tag with one `const void *` makes it cast. A union costs a pointer per case.
- **What can't be read is refused where it comes in:** a `NULL` or non-UTF-8 string, a `NULL`
  array with a count, an enum, a tag or an id out of range end in `rejected` as `unreadable`, or
  fail the effect as `Internal`. A type C has no layout for doesn't compile where the ABI is built.

### The header

- **One header per machine, generated at build time and not checked in.** It declares the
  functions, the event structs, an enum per kind of id and a struct per type that crosses. The
  machine is compiled into the core, so `<p>_create` takes the settings and no machine.
- **The exported symbols are the same for every machine; what is typed is `static inline` in the
  header.** Over each `const void *` the header has a function that reads or passes it as its
  struct: a view model and params by view, the fields of a form, an effect's payload, the items
  of a range, the progress of a call, a send per action, an edit per field, a resolve per effect,
  a notify per kind. A shell casts nothing by an id; exported typed functions would give each
  machine its own symbols.
- **An id is a plain C enum, one type per kind,** and so are the fields of a form. C++ refuses an
  id of another kind and Swift imports each as its own type. A struct of one `uint32_t` can't be
  a `case`, and an enum with a fixed underlying type is C23.
- **The header reads a view model, and a progress, by its type too:** `<p>_shown_as_<Type>` beside
  `<p>_shown_<View>`. The generator lists the views of a type, so a shell that draws every view of
  one type names none, and a view the machine adds is read without a change to the shell. The
  event's layout has no field for it.
- **The header fails an effect:** `<p>_fail` takes an error without data and `<p>_resolve_<Effect>`
  exists for an effect without a result, so a shell builds an outcome only for an error with data.

### Lifetime

- **An event, an effect and a range are the shell's until it releases them,** from any thread, also
  after `<p>_destroy`: each is one allocation that holds nothing of the core. The callback runs on
  the core thread and the shell reads on its UI thread, so memory valid only for the callback, or
  until the next event, would make every shell copy each struct by hand. What an event points to
  lives as long as the event; what a function is passed is copied before it returns.
- **`<p>_destroy` turns off every run that is on, through the callback that turned it on.** Every
  run a shell is told is on it is told once is off, by a message, at a quit or a failure, or at
  destroy, unless it ended the run itself; no callback runs after destroy returns. A shell keeps
  no table of its runs, which it would have to fill from the core thread while its own waits.
  Such an off answers no message and leads to no event.

## Consequences

- To undo: any of these changes the generated header or what its comments promise, and with it
  every shell, the C99 and C++17 test shells and every test that drives the C functions. The
  shape of the shown event is also hashed by a log's checks, so changing it ends every recorded
  log at its first message. The threading rules are what each shell's bridge is written to.
- A shell parses nothing, writes no struct of its own for a value of the core, and holds no state
  of the core but the events it has not released. A forgotten release is a leak, not a crash.
- A message costs a view model per open view, and an event is larger by each call's progress.
