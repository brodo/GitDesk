# The runtime aborts without memory, refuses a message one way, and builds nothing at run time

The runtime carries three things that only its own tests use: an `OutOfMemory` error through
every hook and every message, a second way to refuse a message, and a table it builds when it is
created from tables the compiler already has. They go. Nothing changes for a shell.

- **The runtime aborts when memory runs out,** as the host does. A message function returns an
  `Event`, not an `Error!Event`. A hook of the app core returns its value, not
  `Allocator.Error!` of it; the `slice` hook returns null for a list the view doesn't have.
  `Runtime.create` returns the runtime. This replaces "the runtime still returns `OutOfMemory`"
  and "a hook fails only when memory runs out" of
  [ADR 0036](0036-the-machine-is-written-in-zig-and-the-core-gets-simpler.md).
- **A message is refused with a `rejected` event, and only so.** The runtime has no error set.
  What it returned as `AlreadyStarted`, `NotRunning`, `UnknownRequest` and `NotCancellable` is a
  `rejected` event, which the host passes on as it is; the host's table of reasons goes.
  `slice` returns null for a list the top view doesn't have, as it does for a stale revision.
- **`rejected` says why with a reason, an enum of the library,** as `failed` does: not running,
  already started, stale, busy, no such action, not available, wrong payload, no open view has
  the form, unknown request, not cancellable, already running, and unreadable for a value the C
  ABI can't read. A submit whose form is not valid is refused by the form, and answered with
  the form ([ADR 0125](0125-a-form-refuses-a-submit-and-the-app-core-hears-of-it.md)). The
  text beside it stays, for logs: `app_rejected` is
  `{message, has_id, id, reason, detail}`. A shell and a test compare the reason, not the text.
- **`cancel` returns an event** like every other message: `rejected`, or the top view shown
  again with the request marked as cancelling. The host tells the executor of a request it
  holds a job for. The host no longer calls `refresh` after it.
- **The tables are complete at compile time.** For each view they hold the actions it accepts,
  a global one left out where the view has its own of that name, each with the view that
  declares it, its place there and whether it can start a blocking or detached operation before
  a view is shown. `Runtime.compile` and the runtime's own `machine` pointer go, and the
  function that follows targets to such an operation exists once, in the checks.
- **The tables hold no lists of names.** The enums of the compiled machine have them:
  `error_names`, `notification_names`, `action_names`, `form_names`, `payload_names` and
  `list_names` leave `Tables`, and the header and the messages of the runtime read `@tagName`
  and the fields of the enum.

A message returns an event while the machine waits with no view open too: a `shown` with no
window, its call in `running`
([ADR 0216](0216-a-machine-has-windows-each-with-its-own-views-and-calls.md)).

## Considered options

- **Keep `OutOfMemory` in the runtime,** since an app can drive it without the host. Only the
  tests and the simulator do. It costs an error union on every hook an app core writes, the
  code that keeps the runtime consistent when an allocation fails halfway through a message, and
  a test that fails every allocation in turn, for a failure an app with a UI can't recover from.
- **Hooks that may fail with an error of their own.** ADR 0036 already decided that no hook
  error fails the machine; `prepare` fails its operation by returning `fail`.
- **Zig errors for a caller's mistakes, events for a user's.** That is the split today. A queued
  message has no return value ([ADR 0016](0016-the-host-runs-on-std-io.md)), so the host turns
  the errors into `rejected` anyway, and every driver handles two kinds of refusal.
- **An assert for a caller's mistakes.** ADR 0036 refused it: a shell's mistake arrives as a
  queued message on the core thread.
- **A reason as text only.** The simulator and the tests then compare strings, and a shell
  can't tell a stale click, which it drops without a word, from a bug.
- **Drop an unknown request id without a word,** like a late one. A late id is an ordinary race;
  one the runtime never handed out is a bug of the driver, and worth an event.
- **Build the view's actions when the runtime is created.** It needs an allocator, a way to
  fail, and a second copy of a rule the checks already have.

## Consequences

- An app core's hooks have no `!` in their types, and allocate with the allocator they are
  given without `try`.
- `test/oom_test.zig` and `test/oom_machine.zig` go.
- `Error`, `gate`'s error, `reasonOf` and the `catch` of every runtime call in the host and the
  simulator go.
- `Rejected.reason` becomes an enum over the C ABI, a `uint32_t` with `APP_REJECTED_` constants;
  the header and the three shells follow.
- `refresh` stays for a driver that shows the top view again, such as the simulator.
