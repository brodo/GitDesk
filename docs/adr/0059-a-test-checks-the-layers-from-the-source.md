# 0059: A test checks the layers from the source

## Context

The layers of uim/docs/architecture.md, section 1, are rules about code: the runtime and an app
core do no IO, the host runs threads and timers but none of an app's own IO, executors do the
IO, and no part of a core reads the process it runs in (ADR 0056). Until now only review kept
them. A file of the app core that imports an executor, or a runtime that reaches for
`std.Io.Dir`, compiles and passes every test.

## Decision

The library has `uim.layers.Layering(Layer)`. A project's test lists every file with its layer
and its source, read by `@embedFile`, and gives each layer its rules: which layers' files it may
import, which modules, how much IO it may do (`none`, `threads` or `any`), whether it may read
the process, and paths it may not use, such as `uim.abi` in an app core. The checker reads each
file's tokens, so comments and strings don't count, follows constants that name a module or a
path from one (`const Io = std.Io;`), and reports each break with its file and line. A file
that imports one without a layer breaks the rules too, so the list stays complete.

The build copies `src/` beside the test, since `@embedFile` reads only inside the test's own
directory. The library checks its own layers in `uim/test/layers_test.zig`, GitDesk its layers
in `test/layers_test.zig`.

## Consequences

- The rules of each layer are written in one place, as data, and break `zig build test`.
- The check reads names, not types. [ADR 0073](0073-the-layers-check-follows-names-across-files-and-checks-types.md)
  follows names across files and modules and adds a check by type beside it; IO done through a
  function pointer, or through a value whose type is never named, is still not seen.
- A new file needs a line in the test's list, unless it lies in a folder of one layer that the
  test reads when it runs ([ADR 0128](0128-a-folder-of-one-layer-is-read-when-the-check-runs.md)).

## Considered options

- **A build step that greps the sources.** Refused: it can't tell code from comments and
  strings, and lives outside the tests.
- **A check at compile time through `@typeInfo`, in place of reading the source.** Refused:
  types say nothing of what a function body calls. ADR 0073 adds one beside the source check,
  for what a type holds.
- **A checker of GitDesk's own, outside the library.** Refused: the layers are the library's,
  and every project built on it has an app core to keep pure.
