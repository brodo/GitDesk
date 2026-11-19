# An effect asked for has its number in its call

A call asks for effects one after the other, and a result or a progress report names the call
by its id. The runtime holds a progress report against the effect the call waits for, and a
result against nothing but the call. So what is reported late for an effect the call has left
is taken for the one it waits for now, where that is the same effect: a shell that resolves
twice ends the next step with the result of the last, and progress of the first read shows
on the second.

- **Each effect a call asks for has a number**, its step: 1 for the first, one more for each
  after it. The event that hands the effect out carries it, beside the id of the call.
- **A result, a failure and a progress report name the step**, with the id of the call. The
  runtime takes one of the step the call waits at.
- **One of a step the call has left is refused as `stale`**, the reason of an action or an
  edit sent for a revision that has passed: each is of what the core has moved on from. It is
  the race of a message for a call that has ended, and the host drops a result or a progress
  report so refused as that one, without an event. A step the call has not reached is an
  `unknown_request`.
- **A job carries its step.** What an executor returns and reports through its job is handed
  to the runtime under it, so an executor names no number.
- **The C ABI has it where it has the id of the call**: in the effect handed to the shell, and
  as an argument of the functions that resolve, fail and report progress, typed and untyped.
- **A cancel names the call**, as it does: it is of the call, whatever step it is at.
- **The log holds the step** of each result and progress report, and a replay is handed the
  same steps as the session was.
- **An exploration misuses it**: now and then it reports for a step a call has left, and a
  point of the coverage is each effect so reported.

## Considered options

- **Progress held against the effect only.** It tells one effect from another, and not the
  second asking of an effect from the first.
- **An id of its own for each effect asked for**, in place of the call's. A result would name
  one id and a cancel another, and an entry of the calls in flight would carry both.
- **The host drops what is late**, by what it knows of its jobs. It knows nothing of a shell's
  effect, and the runtime would still take what a driver without a host sends.
- **A stale message is an event the shell sees**, `rejected`. A shell would be told of a race
  it can't avoid, as it is not told of a result for a call that ended.
- **The call takes the result and remembers that it did**, refusing a second for that effect.
  The second result of a shell that resolves twice may come after the next asking.
- **A reason of its own for a step that was left.** A driver would tell two reasons apart that
  it answers alike, by dropping what it sent.

## Consequences

- To undo: hard. Every answer to an effect names its step, in Zig and in C: each executor,
  each shell, each world of the simulator and every recorded log would change with it.
- `resolve`, `progress` and the failure of an effect take a step in Zig and in C, and every
  driver changes: the hosts, the journeys, the simulator, the test shells and each shell.
- `uim/docs/architecture.md` says so in the sections on the messages, the wrong calls, the
  host's jobs and the C ABI, and the header's `<p>_effect` has `step`.
- A log without steps is refused.
- The reason `stale` covers a step that was left, under the number the header has for it.
- A point of an exploration's coverage is each effect reported late, but one that ends every
  call that asks for it (`ends_call`,
  [ADR 0204](0204-a-source-says-how-many-runs-it-has-and-an-effect-whether-it-ends-its-call.md)),
  which has no step a call leaves for a later one.
- In GitDesk the macOS shell hands back the step of the effect it was handed.
