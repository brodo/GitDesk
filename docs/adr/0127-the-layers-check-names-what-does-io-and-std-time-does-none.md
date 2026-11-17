# The layers check names what does IO, and `std.time` does none

`Io.none` of `uim.layers` refused `std.time` whole, the calendar of `std.time.epoch` with it,
though a pure layer may count days and seconds. In Zig 0.17.1, `std.time` holds the units
(`ns_per_s`, `s_per_day`, …) and `std.time.epoch`, its calendar of seconds since 1970; nothing in
it reads a clock or sleeps. The clock is `std.Io.Clock`, and a timestamp is read and a task put
to sleep through an `std.Io`: all under `std.Io`, which `Io.none` refuses.

- **The list of what `Io.none` refuses names namespaces that do IO,** for the Zig version the
  library builds with. `std.time` leaves it. `std.Io.Clock`, `std.Io.Timestamp` and the rest of
  `std.Io` but its `Writer` and `Reader` stay refused.
- **A project gets no way to allow a path under a refused one.** The rules of a layer only add
  refusals (`Rules.refused`).

## Considered options

- **A project allows a path under a refused one** (`Rules.allowed`, such as
  `std.time.epoch`). Refused: each project would write the same exceptions, and one could allow
  what does IO, such as `std.Io`, with the check agreeing. What is pure in `std` is the
  library's to know, once.
- **Refuse the clock functions of `std.time` by name** (`std.time.Instant`,
  `std.time.timestamp`, `std.time.sleep`). Refused: Zig 0.17.1 has none of them, so a file that
  names one doesn't compile, and the names would only describe older versions.

## Consequences

- A pure layer may use `std.time.s_per_day` and `std.time.epoch`. GitDesk's app core words a
  date with the units of `std.time`, and keeps its own `civil`: `std.time.epoch` counts unsigned
  seconds from 1970 in a year of 16 bits, and a date in the author's zone can fall before 1970
  ([ADR 0097](0097-a-commit-of-the-history-says-whether-it-is-selected-and-who-wrote-it.md)).
- When Zig moves IO into or out of a namespace, the list follows it, with a test of the change
  in `uim/src/layers.zig`.
