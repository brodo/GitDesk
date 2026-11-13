# Strings cross the C ABI by copy: valid during the call, freed by their owner

Events are C structs, not JSON text, since
[ADR 0019](0019-events-and-values-with-a-schema-cross-the-c-abi-as-structs.md). The rule below
stands and covers them: a struct and everything it points to is valid during the call, and
copied by its receiver.

A string the core passes to a callback is valid only during the callback. A string a shell passes
to a function is copied before the function returns. Only `gd_slice` returns a string; it belongs
to the shell, which frees it with `gd_free`.

The core thread writes each event into one buffer that it reuses, so pushing an event allocates
nothing once the buffer has grown.

## Considered options

- **Events the shell frees.** Every shell hands the event to its UI thread and turns it into its
  own types, so it copies anyway. A second owner would add a free call that is easy
  to forget.
- **Events valid until the next event.** The callback runs on the core thread and the shell reads
  on its UI thread, so the next event could replace the buffer while it is read.

## Consequences

- A shell copies the event before its callback returns.
- The machine is compiled into the core; `gd_create` takes no machine file.
