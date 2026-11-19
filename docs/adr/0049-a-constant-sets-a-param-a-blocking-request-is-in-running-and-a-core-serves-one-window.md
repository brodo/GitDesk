# A constant sets a param, a blocking request is found in `running`, and a core serves one window

Three things the library had or planned serve no app on it: a constant that clears a param, a
field of the `shown` event that repeats an entry of `running`, and several windows. The first
two go, even though another app might use them; how a core serves several windows is ADR 0216's.

- **A constant always sets a value.** An action's `params` set each named param of its context
  to a value, as the `params` of a way of a route do
  ([ADR 0132](0132-a-way-of-a-route-sets-constant-params.md)); none is null, and the checks
  refuse a null one. An action can't clear a param of
  its view. Two params that mean different things get different names, so scoping alone keeps a
  param out of a view that would read another meaning into it. In GitDesk's machine
  `CreateBranchDialog` holds the `startPoint` of the branch, which `commit.createBranch` takes as
  its payload, and `CherryPickDialog` the `sha` of the commit to pick, which a branch created
  from that dialog never sees.
- **A blocking request is found in `running`.** The `shown` event lists every request in flight
  with its mode; the one whose mode is blocking is the request the machine waits for. The event
  has no `busy` of its own. `Shown.blocking()` in Zig and `<p>_blocking(event)` in the header,
  a `static inline` like the other typed functions
  ([ADR 0046](0046-a-shell-owns-its-events-and-reads-them-through-typed-functions.md)), find it.
- **One core serves every window of the app.** A machine has windows, each with its own view
  stack, revision and blocking slot, and messages and events name the window
  ([ADR 0216](0216-a-machine-has-windows-each-with-its-own-views-and-calls.md)). A window's
  blocking call is the entry of `running` of that window whose mode is blocking, which
  `<p>_blocking(event, window)` finds.

This replaces, of [ADR 0036](0036-the-machine-is-written-in-zig-and-the-core-gets-simpler.md),
"Where a view must still not hand a param on, a constant of the action that is null clears it,
so clearing is a case of the action's `params` and needs no key of its own", and, for these
three, "nothing goes because GitDesk's machine doesn't use it". Of
[ADR 0032](0032-requests-leave-the-runtime-one-way.md) it replaces "`shown`, with `busy` set
while the machine waits for a blocking request": the request is in `running`.

## Considered options

- **Keep clearing for another app.** It is one more case in the checks, the compiler and the
  runtime, for a machine that names two meanings with one name. A different name says the same
  and keeps the meaning visible where the param is declared.
- **Map a param to another name on an action,** such as `sha` to `startPoint`. It saves the
  shell from passing the commit again as a payload, but it is a key on every action that needs
  it and a second way for a param to enter a context.
- **Keep `busy` beside `running`.** A reader saves a loop, but the event says one thing twice,
  and the two can disagree in a hand-built event. The helper saves the loop.
- **A core per window.** ADR 0216 refuses it: one list of documents, one set of settings, one
  saved state, one log and one quit are the app's.

## Consequences

- A machine with a null constant doesn't compile: the checks name the action and the constant.
- A shell's menu of a commit sends `commit.createBranch` with the commit's sha as `startPoint`.
- A shell that showed a busy state reads it from `running`, through the helper.
- An app with several windows runs one core, whose machine names its kinds of window (ADR 0216).
