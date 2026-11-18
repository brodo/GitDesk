# A machine's header is generated with the modules its build names

`addMachineHeader` compiles the machine from its file, for the host, with `uim` as the only
module it can import (`uim/build.zig`). A machine that imports anything else, a module of
build options among them, compiles in its project and not in the generator. GitDesk's version
is a text of its machine, the About dialog's, and is stated again in `build.zig.zon` and in
the macOS shell's `Info.plist`: the build can't hand it to the machine.

- **`addMachineHeader` takes the modules the machine imports beside `uim`,** a list of names
  and modules, and the generator's machine imports them. A list of none is the machine of
  `uim` and the files beside it.
- **A module so named is compiled for the host,** where the generator runs: one that holds
  values of the build, as a module of options does, is of no target.
- **GitDesk's version is stated in `build.zig.zon`.** The build hands it to the machine in a
  module of options, to the core and to the header's generator alike, and to the build of the
  macOS shell, which writes it into `Info.plist`. The About dialog shows it as it is stated,
  "Version 0.1.0".

## Considered options

- **A parameter for the version.** The library would know one value of one project; the next
  value a build hands a machine would need another.
- **The generator takes the project's module of the machine.** That module is built for the
  project's target and imports the project's `uim`; the generator runs on the host.
- **A file the build writes into `src/`,** checked in. A second statement of the version that
  a build keeps in line, and stale where someone commits without building.
- **A link in `src/` to `build.zig.zon`.** A checkout without symbolic links doesn't build.
- **Keep the constant, and a test that it is the package's version.** Stated twice, and a
  release changes two files.

## Consequences

- To undo: the parameter goes from `addMachineHeader` and from each project's one call of it,
  and GitDesk's version is a constant of `src/texts.zig` and a key of `Info.plist` again. No
  header's shape, log or shell's settings change.
- `uim/build.zig`: `addMachineHeader` and `headerOf` take the imports; `uim/docs/` says so
  where it shows the call, and a test of the library generates the header of a machine that
  imports a module of options.
- GitDesk's `build.zig` reads `build.zig.zon`'s version, makes the module and names it for the
  core's machine and for the header; `src/texts.zig` words `about_version` from it;
  `shells/macos/build.sh` takes the version and writes `CFBundleShortVersionString`, which
  leaves the `Info.plist` checked in.
- The journeys expect "Version 0.1.0"; `docs/architecture.md` says where the version is
  stated; TODO.md's line that it is stated three times goes.
