# The UI machine and its format

A UI is described as a declarative machine in a format of the library's own, written as Zig data.
This ADR holds the concepts of that format which every machine, app core, shell and simulation
rests on, and why each is in the format. [uim/docs/ui-machine-format.md](../../uim/docs/ui-machine-format.md)
holds the detail.

## Decision

### The machine

- **Navigation, availability, forms and error routing are a declarative table** of views, actions,
  routes and operations, which the library checks and runs. They are coded neither in a shell nor
  in an app core. An imperative `update` function loses the description that can be checked.
- **The format is the library's own.** Views and a view stack, actions with availability rules,
  payloads, forms and "go back" are built in. Amazon States Language encodes them as extra states,
  about half of a machine being plumbing; SCXML has untyped event data; XState has its types only
  in TypeScript; and none has a runtime that fits a Zig core.
- **A machine is Zig data, checked when the core is compiled.** Its types are plain Zig structs and
  enums, a name is an enum literal where it is defined and where it is used, and the errors are a
  closed enum. A machine file in another language needs a loader, a types file and a condition
  language to parse what Zig can declare. What the compiler doesn't check (reachability, required
  params on every way, the rules of the modes) is checked on the tables at compile time, so a
  problem in a machine is a compile error. A tool not written in Zig reads the machine from the
  C header ([ADR 0232](0232-the-c-abi-and-the-header.md)).
- **The library has no types of its own and no maps.** A value that crosses the C ABI is a type the
  ABI can lay out, an int keeps its width, and a map is a slice of a struct with a key and a value.

### Params, payloads and errors

- **A view or an operation holds only the params it declares,** taken from an action's context: the
  top view's params, the action's constants and its payload. The checks prove that every required
  param is supplied on every way that leads to it. Params that every opened view inherits keep the
  context of a menu that closed long ago, and no check sees it. Two params that mean different
  things have different names: nothing drops or clears a param.
- **A way of a route sets constant params.** A case and the `otherwise` of a route add constants
  to the context, as an action does, so a param one way needs is not carried on every way of the
  action. Constants only: the checks then know what each way supplies. A value from the payload
  is a second name for one param, and a value from the state is a copy that goes stale.
- **An action of one name has one payload type in the whole machine,** as a param of one name has
  one type. The payload travels with the action: an app core reads it where it switches on the
  action that reached its operation, and the header has one send per action. A payload type per
  view makes a union no one can name and a send per view and action.
- **The data of an error is declared once per error name.** Error routes select by name, and one
  error is raised by many operations, so an error name means one shape of data in the whole
  machine. Declared per operation, the shape is repeated and two operations can disagree.

### Views and actions

- **A view names what it requires and where to go when that stops holding.** The runtime checks
  the top view before it shows it and navigates by itself. A view left open with nothing to do
  needs guards on each of its actions, and an executor that fails tells the user after a click.
- **A condition is a named Zig function, and the machine lists the variables it reads:** a value
  of the live state, the top view, a param, a projection, and in a route the context, the payload
  and the error. The library builds the arguments, checks that each place has what its conditions
  read, and tries a condition of few-valued variables at compile time: an action whose condition
  can't hold in a view is never available there and is no point of the simulation
  ([ADR 0234](0234-the-simulation-and-what-a-world-implements.md)). With positional arguments the
  library can't tell what a condition reads. The machine names the namespace of the functions and
  holds none: a function that takes a type of the compiled machine is a dependency loop.
- **A condition reads a projection of the model that takes a param.** A machine declares
  projections beside the live state, each with the param it takes and an answer of few values; the
  app core answers by a reading hook ([ADR 0231](0231-the-hooks-an-app-core-is-written-against.md)),
  and an answer stands as long as the live state does. A fact of one item of a list, such as "the
  commit this menu is on is pushed" in GitDesk, is then a fact, not a list in the live state that
  a condition searches, which can be neither tried at compile time nor weighed by the simulator. A
  shell and a log see nothing of a projection.
- **An action that is not offered says why, by a reason of its condition.** A condition may name
  an exhaustive enum of the ways it fails; its function then gives yes, or no with a reason. A
  shown event lists the actions withheld, each with its reason and the words the app core gives
  it by a hook; a shell shows the words and compares the id with nothing. A reason worded in a
  view model is the rule in two places, and a global action has no model. An action without
  reasons, one a call keeps out and a submit of a form that is not valid are absent from the event.

### Operations and calls

- **An operation declares its mode:** `blocking`, `detached` or `concurrent`. A blocking call makes
  its window wait and its outcome navigates; a detached call lets the user go on, keeps other
  blocking and detached operations out, and only its failure navigates, by opening a view on top;
  a concurrent call runs beside everything, never navigates, and its latest call wins. Whether an
  action is kept out is decided from the machine alone. With two modes, an operation such as a push
  in GitDesk either freezes navigation or needs a condition against every other operation. The slot
  is a window's ([ADR 0236](0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md)).
- **An operation says that it only reads its subject.** The calls of one subject take turns, one at
  a time; a reader neither waits for the turn nor holds it. The library guarantees the order of the
  writers and nothing of what a reader sees: the app makes its readers fit a half-done state. It is
  a choice per operation and independent of the mode: only the app knows whether two reads must see
  one state, and a mode says what the view does, not what the call does to its subject.
- **An operation names the type of what its calls keep between their steps.** The runtime holds the
  value on the call, in the call's arena, from its first step to its end; only the hook that orders
  the steps writes it, and it crosses no C ABI. A table in the app core by the call's id is a
  second table of calls, which must hear of every way a call ends.

### Messages from outside

- **A machine names its sources, and the host runs them.** A source declares the kinds of
  notification it posts, the tasks it starts, a condition and a type of request. The runtime turns
  a run on for each request the app core gives while the condition holds, and off when the request
  or the condition goes; the host runs a run as it runs an effect, and a source without a route is
  the shell's. A message names its run, and one of a run that is off is refused. An interval is a
  source: the host has no timers. A project handed a way to post owns lifetimes the core doesn't
  know, and an exploration can't tell when a notification can come.
- **A task says what a start while it runs does:** refused, or run once more when the call that
  runs ends, where the task's condition holds then. A run hears nothing of what became of its
  start. The runtime knows when the call ends; a runner that starts again on a timer fills the log
  ([ADR 0233](0233-the-log-of-a-session-and-its-replay.md)) with refused starts.

## Consequences

- To undo: any of these changes the public shape of `uim`: the declaration of every machine, the
  hooks of every app core that uses the concept, and the library's checks, runtime and simulator.
  The modes, the reasons, the sources and what a start of a running task does also change the
  events and the header, the digest of a machine and what a log replays to. Projections, what a
  call keeps and the constants of a way touch no header, log or world.
- The library owns the format's spec, checks and runtime, and a machine is readable only as Zig.
- A view or an operation that reads a param it doesn't declare gets nothing; the checks prove
  that a required param is present on every way.
- A detached operation's error routes only open views, since the view it started from may be gone,
  and a concurrent operation's failure opens none: the app core shows it.
- The UI changes views without a user action only on a view that says so with what it requires.
- A machine needs an action name per payload type, and a shell picks a send by its control, not by
  the view that is shown.
