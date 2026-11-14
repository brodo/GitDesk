# uim-gen writes the typed Zig interface of the executors

> [ADR 0036](0036-the-machine-is-written-in-zig-and-the-core-gets-simpler.md) replaces the
> generated Zig file: the types of the executors are the Zig types the machine names, and
> `uim-gen` writes only the C header. What stands is that an executor is written on the types of
> its operation, so one that returns the wrong shape doesn't compile.

Since [ADR 0024](0024-machine-types-are-written-in-ziggy-schema.md) the runtime, the app core and
the host work on the generated types too, so the adapter and its conversions go away; the
generated file stays.

`uim-gen` writes a Zig file from the machine at build time, as it writes the C header: a struct
for each operation's `request` and `result` and for each error's data, and an adapter that turns
a typed executor into an `Executor`. The adapter converts the job's `std.json.Value` payload into
the request struct and the returned result struct back into a value. The runtime, the app core
and the host keep working on `std.json.Value`.

## Considered options

- **Types built at comptime from the machine compiled into the core.** No build step, but it needs
  a schema reader that runs at comptime, and its errors point into library internals instead of a
  file the reader can open.

## Consequences

- An executor that returns the wrong shape no longer compiles, where it used to fail as
  `Internal` at run time. The runtime still checks restrictions a type can't hold, such as
  `minimum`.
- The generated file isn't checked in; the build writes it next to the header.
- Schemas outside the part that becomes a struct stay `std.json.Value` in Zig too.
