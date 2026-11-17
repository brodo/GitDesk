# `prepare` only reads, and a call changes the model in its first step

`prepare` makes a call's request from the model once, when the call is made
([ADR 0060](0060-an-operation-is-steps-the-app-core-orders-and-an-executor-runs-one-effect.md)).
A hook that only reads gets a `*const` app core
([ADR 0062](0062-a-hook-that-only-reads-gets-a-const-app-core.md)); `prepare` took `*T`, and
GitDesk's wrote the model in it: a file it loads the diff of was selected there, and the flags
that drop a page of the history or a comparison that is no longer wanted were cleared there.
So what made a request also changed what the request was made from, and asking for a request
was not free of consequences.

A call is made when it is sent, and takes its first step at once, unless a call of its
subject holds the turn: then it waits, and takes its first step once that one ends. Between
the two the model can change, by the steps of that call or by a notification. A call that only
reads its subject never waits
([ADR 0081](0081-a-call-that-only-reads-its-subject-takes-no-turn.md)).

- **`prepare` is a reading hook.** The runtime calls it on a `*const` app core, and `App.of`
  refuses one that takes `*T`, with ADR 0062's error:
  `App.prepare must take *const App: it only reads`. What it allocates comes from the arena it
  is handed, which is the call's.
- **What a call changes when it starts, its first step changes.** `step` with `last` null is
  the one place a call's start is told to the app core. For a call that waited, that is when
  its turn comes, not when it was sent.
- **A first step that follows a wait checks the request against the model as it is then.**
  The request still says what the call does; whether what it brings still fits the model is
  decided when the call starts, since its first effect runs after that.
- **The runtime builds the live state again after a hook that can change the model.**
  `prepare` is not one of them.

In GitDesk:

- `App.prepare`, `requests.build` and every request builder take `*const App`. So does
  `App.dropped`, which only reads.
- `started` in `app/steps.zig` is what a call changes when it starts. `Op.LoadDiff` selects its
  file, or its commits, there. A comparison changes nothing when it starts: no older call of it
  takes a step after a newer one, since the newer one replaces it
  ([ADR 0084](0084-a-comparison-that-is-given-up-is-a-call-that-was-replaced.md)). A page of the
  history changes nothing when it starts: it names the commit it continues, and is checked against
  the commits loaded when it arrives
  ([ADR 0083](0083-a-page-of-the-history-names-the-commit-it-continues.md)).

## Considered options

- **Keeping `prepare` a writing hook,** and saying in the docs which writes are welcome there.
  A write in `prepare` happens when the call is sent, though the call may start much later or
  never, when a newer call replaces it while it waits. It is what ADR 0062 rules out for the
  other hooks, for the same reason: a reader skips the docs.
- **A hook of its own for a call that is made,** beside `prepare`, which writes. It is the
  write in `prepare` under another name, with the same timing.
- **Clearing a flag that drops a page of the history in the first step,** as `prepare` cleared
  it. A history that starts over while the call waits sets the flag, and the first step would
  clear it: a page that continues the history as it was would be added to the new one, with a gap.
  Since ADR 0083 there is no such flag: a page names the commit it continues.
- **Keeping the selection a file shows at once in the view model,** made from the calls in
  flight, whose request a view model reads
  ([ADR 0131](0131-a-reading-hook-reads-what-a-call-in-flight-was-made-with.md)). The view
  model would say what the model doesn't: the conditions, the routes and the requests read the
  selection of the model.

## Consequences

- `prepare` is a function of the model and the call. It can be asked for a request without
  sending anything, and asking twice gives the same request.
- A call that waits for one of its subject changes nothing until its turn. A call replaced
  while it waits changes nothing at all. `Op.LoadDiff`, `Op.LoadHistory` and `Op.LoadCompare`
  only read the repository and wait for none (ADR 0081): a file selected during a push is
  highlighted at once.
- A page of the history is added when the history it continues is still the one loaded: the
  commit it names is the newest loaded, and its offset the number of commits loaded (ADR 0083).
- `const` is shallow, as ADR 0062 says: `prepare` can still write through a pointer the app
  core holds. The compiler rules out a write to the app core's own fields, not that one.
