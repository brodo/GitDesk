# A send names no view, and the library says a view's form and builds a failure once

Three things a caller of the library still passes or writes for nothing: a view id with every
send, the form of a view worked out from a table, and the code that turns an error into the
failure of a request, which exists twice.

- **`<p>_send` and every `<p>_send_<action>` take no `view_id`.** A send is
  `(core, revision, action, payload)`. The revision already refuses a message sent for another
  view stack ([ADR 0011](0011-shell-messages-name-their-revision.md)), and the action alone
  says what the payload points to
  ([ADR 0050](0050-an-action-has-one-payload-type-and-a-call-carries-it-with-its-action.md)).
  `Runtime.send`, `sendAny` and `Host.send` follow. This replaces "`view_id` of `send` says
  which view the shell rendered" of [ADR 0034](0034-the-c-abi-takes-ids-not-names.md).
- **`M.formOf(view)` is the form of a view,** an `?M.Form`, at compile time and at run time.
  An app core and a test read it instead of an index of the machine's tables.
- **`OpError.of(err, cause)` builds the failure of a request** from an `M.Error` or a case of
  `M.Failure`. `Job.fail` of the host and of the simulator both call it and keep nothing of
  their own but where they store the result.

## Considered options

- **Keep `view_id` as a second check.** It would catch a shell that sends for a view it didn't
  render. The runtime never compared it with the top view, so it caught nothing.
- **One `Job` for the host and the simulator.** A host's job has an `Io`, a reporter and a
  flag for cancelling, none of which a world has; the two share the failure and no more.
- **A form on `Shown` only.** The event already carries the form of the top view. `onOpen` and
  `onClose` are called for a view, with no event at hand.

## Consequences

- A shell remembers the revision of the event it rendered and no view for sending; the bridge
  of the macOS shell passes one argument less.
- The header's typed sends, the C99 and C++17 test shells and the tests through the C
  functions lose the argument. No other message names a view: `edit` names its form, `slice`
  its list and `notify` its kind, and the journeys and the simulator send through `Runtime`,
  whose `send` takes none.
- `formOf` in `src/app.zig` and its copies in the library's test apps go.
