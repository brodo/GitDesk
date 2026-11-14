# The Python prototype is frozen

The prototype in `prototype/uim` was the reference for the library and for GitDesk's app core
while the Zig side caught up. Since [ADR 0024](0024-machine-types-are-written-in-ziggy-schema.md)
every decision about the library was built twice, in Zig and in Python, and the Zig runtime, host
and simulator now cover what the prototype's library did.

The prototype is frozen as it is after
[ADR 0028](0028-every-type-has-a-c-struct.md). A later decision changes the Zig library only, and
the Zig library is the reference for the format.

## Considered options

- **Keep both in step.** The prototype would stay a second check of the format, at the cost of
  writing every change twice in a language the app doesn't ship.
- **Delete it now.** GitDesk's app core exists only there (`gitdesk_app.py`), so it stays to be
  read until the app core is ported to Zig.

## Consequences

- An ADR no longer names what the prototype does.
- `gitdesk_app.py` and its tests are what the Zig app core is ported from. They aren't changed to
  follow the library.
- The prototype's tests run against the checked-in JSON form of GitDesk's machine. Once the
  machine changes in a way the prototype can't read, they stop passing and aren't repaired.
- The JSON form and `zig build json` stay while the prototype is there, and go with it.
