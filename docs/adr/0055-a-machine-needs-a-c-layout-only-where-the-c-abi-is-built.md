# A machine needs a C layout only where the C ABI is built

The runtime and the simulator run a machine on its Zig types and never lay one out in C. So the
C ABI and the header ask for a C layout, and a compiled machine doesn't.

- **`uim.Compiled` doesn't look at C.** It lists the types that cross (`M.crossing`) and doesn't
  import `cabi.zig`. A machine whose view model holds an `i128` or a hash map compiles and runs on
  `Runtime(M)` and in the simulator.
- **`abi.Abi(Project)` and the header refuse a type without a C layout.** Both call
  `cabi.requireLayouts(M.crossing)`, so a core that exports the ABI, and `uim-gen`, fail with
  the same compile error as before, which names the type: `C has no type for a i128`.
- **What lays a value out is the ABI's.** Which types C holds, and how, stays as
  [ADR 0017](0017-how-a-value-crosses-the-c-abi.md) says.

This replaces, of [ADR 0036](0036-the-machine-is-written-in-zig-and-the-core-gets-simpler.md),
"Any other type is a compile error" and "An int C has no such type for, such as `i128` or `u7`,
is a compile error": such a type is a compile error of the C ABI and of the header.

## Considered options

- **Keep the check in `uim.Compiled`.** Every machine would fail early and in one place, but a
  machine that is only tested on the runtime, or a core with another ABI, would have to have a
  C layout it never uses, and the layer below the ABI would depend on it.
- **A flag on the machine that asks for the check.** It is one more key, and the ABI asks
  anyway when it is built.

## Consequences

- A machine with a type that has no C layout fails where a core exports the ABI or its header
  is written, not where it is compiled: a project's journeys may pass while its core doesn't
  build.
- A test can't catch a compile error, so the library's tests show only that such a machine runs
  on the runtime and in the simulator.
