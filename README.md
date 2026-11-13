# GitDesk

GitDesk is a native desktop Git client for macOS, Windows and Linux, modelled on GitHub Desktop.
All of its logic lives in one Zig core with headless view models, reached through a small
message-passing C ABI. Each platform gets a thin native shell that only draws views and reports
what the user does:

- macOS: Swift with AppKit
- Windows: C# with WinUI 3
- Linux: Vala with GTK

Issues come from [git-native-issuez](https://github.com/EuroZig/git-native-issuez), a Zig library.

## How it works

The UI is described by a **UI machine**: a file, [docs/ux/gitdesk-ui.ziggy](docs/ux/gitdesk-ui.ziggy),
that declares the views, the actions available in each, the operations they start, where results
and errors lead, background tasks and invariants. The types of the values it describes are in a
Ziggy schema beside it, [docs/ux/gitdesk-ui.ziggy-schema](docs/ux/gitdesk-ui.ziggy-schema). A runtime runs that machine against GitDesk's
app core, which holds the model of repositories and builds requests, reducers, view models and
form validators. The core is pure: git, the file system, the GitHub API and the clock are
executors injected into it, and platform effects such as the clipboard or a folder picker are
handed to the shell.

The runtime, the machine format, its checker, the simulator, the core thread and the C ABI form a
reusable library, [uim](uim/README.md). It has no git-specific names; GitDesk is its first user.

- [docs/architecture.md](docs/architecture.md): How GitDesk uses the library
- [uim/docs/architecture.md](uim/docs/architecture.md): The library's architecture
- [uim/docs/ui-machine-format.md](uim/docs/ui-machine-format.md): The machine file format
- [docs/ux/ui-catalog.md](docs/ux/ui-catalog.md): GitHub Desktop's UI, and the names GitDesk
  gives its parts
- [docs/adr/](docs/adr/): The reasons behind the design, as architecture decision records

## State of the implementation

GitDesk can't be run as an app yet. What exists is its design, an executable prototype of it,
and the Zig library the core will be built on.

- **The UI machine** of GitDesk is complete for the UI in the catalog: 62 views, 68 operations,
  17 forms, one background task (`AutoFetch`) and 5 invariants. Both checkers accept it.
- **The Python prototype** in [prototype/uim](prototype/uim/README.md) runs the machine with a
  Python app core against a fake git and a fake shell. It is the executable reference for the
  architecture and the format: app-core journeys, integration tests, concurrency and paging tests,
  and random simulation with invariants. `demo.py` lets you click through the UI in a terminal.
- **The uim library in Zig** is written and tested: the loader and checker, the runtime, the
  simulator, the host (the core thread with executors, shell effects, timers and cancelling) and
  the C ABI. `uim-gen` turns a machine and its types into Zig tables, a C header with a struct for
  every value that crosses the ABI, typed Zig interfaces for executors, and the machine's JSON
  form.
- **GitDesk's Zig build** compiles the machine, writes `gitdesk.h` and the executor types, and
  tests that they agree with each other and with the checked-in JSON.

Not there yet:

- **The Zig app core** and the **executors** (real git, files, GitHub API). Nothing exports the
  `gd_*` functions yet.
- **The shells.** None of the three exists.
- **Several windows** ([ADR 0023](docs/adr/0023-windows-share-one-core-with-a-view-stack-each.md))
  are decided but not implemented in the library.
- **A typed core** ([ADR 0024](docs/adr/0024-machine-types-are-written-in-ziggy-schema.md)). The
  machine's types are written in Ziggy schema and the C structs are made of them, but the runtime,
  the host and the executors still work on `std.json.Value` and check it against JSON Schema made
  from the types.

[TODO.md](TODO.md) lists everything that is known and not done, with the open questions.

## Repository layout

- `docs/`: GitDesk's architecture, ADRs and UX: the catalog, the machine file, its types and its
  JSON copy
- `uim/`: The UI machine library, a Zig package with its own docs and tests
- `prototype/uim/`: The Python prototype of the library and of GitDesk's app core
- `test/`: Tests of GitDesk's machine, header and executor types
- `build.zig`: Builds and tests GitDesk's Zig side

## Building and testing

It needs Zig 0.17.1 and, for the prototype, Python 3.9 or newer with only the standard library.

```bash
zig build test
```

```bash
cd uim; zig build test
```

```bash
python3 -m unittest discover -s prototype/uim -t prototype/uim
```

```bash
python3 prototype/uim/demo.py
```

Other build steps:

- `zig build header`: Writes `zig-out/include/gitdesk.h` and `gitdesk_types.zig`
- `zig build json`: Writes `docs/ux/gitdesk-ui.json` from the machine file, after every edit to it
- `zig build fmt`: Lays out the machine file with `ziggy fmt`
- `zig build gen`: Writes the machine as Zig source to `zig-out/src`
