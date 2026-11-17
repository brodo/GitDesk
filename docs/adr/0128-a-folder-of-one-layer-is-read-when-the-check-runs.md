# A folder of one layer is read when the check runs

The layers check reports an import of a file it has no layer for, and follows a name only
through the files it has the source of. A project that lists a module's root file
(`File.ofModule`) so that a path through the module is followed lists every file of the
module too, one line each: GitDesk's test repeated the library's list of files and broke when
the library added one. A folder of a project's own whose files are all of one layer is listed
file by file the same way. Each source comes from `@embedFile`, whose path is known at compile
time, so the list can't be found by the test itself.

- **`Layering(Layer).readFolder(arena, io, base, folder)` reads a folder when the test runs.**
  A `Folder` names where it is (`dir`, relative to `base`), the path the other files name it by
  (`path`), its layer, and the root file of a module if it holds one (`root`). It returns a
  `File` with its source for each `.zig` file in the folder and in the folders under it, in the
  order of their paths, which a project hands to `violations` or `expectNone` with the files it
  lists. A folder whose `root` is missing fails with `error.NoRootFile`.
- **The build gives the test the path of the copy of the sources.** The build copies the
  sources beside the test already, for `@embedFile`; it passes the copy's directory to the test
  with `Options.addOptionPathDirectory`. The copy is a generated directory, whose path changes
  with its contents, so the test runs again when a file changes, is added or is removed.
- **The check itself is unchanged:** a file read from a folder is a `File` like a listed one.

```zig
var dir = try std.Io.Dir.cwd().openDir(io, @import("layers_paths").sources, .{});
const lib = try check.readFolder(arena, io, dir, .{
    .dir = "uim",
    .path = "uim",
    .layer = .library,
    .root = .{ .module = "uim", .path = "root.zig" },
});
```

## Considered options

- **A folder rule without sources:** an import that resolves under a folder's path is of its
  layer, and a name that leads into a file not listed stops there. Refused: a name re-exported
  by a file of the folder would no longer be followed, and the check would see less than a
  list of files does.
- **The build writes a Zig file that embeds each file of a folder,** listed while the build
  is configured. Refused: Zig 0.17.1 configures a build in a process of its own, which can
  list only a folder of the sources (not one the build makes), and only one level of it per
  call that makes the configuration depend on it; each project would need a build helper of
  the library's for what a test can do with one call.
- **The library lists its own sources** (`uim.sources`, each file of `uim/src/` embedded).
  Refused: it serves only `uim`, and a project's other modules and its own folders would still
  be listed file by file.
- **Discover the files from the imports of a root at compile time**, each embedded as it is
  found. Refused: the check would tokenize every source of every module in the compiler's
  interpreter, with a branch quota to match, for what a test does at run time.

## Consequences

- A file added to a folder of one layer is checked without a line in the test. A file added to
  a folder no `Folder` covers still needs one; the library's test and GitDesk's read their whole
  source folder and fail on a file with no layer.
- The test does IO: it reads a folder with `std.testing.io`. The test is not a layer of the
  project's, and the library's `layers.zig` is of its `testing` layer, which may do any IO.
- A folder holds every file under it: GitDesk's folder of the library holds `uim-gen` too, so
  the library's layer in GitDesk's test may import the modules `uim` and `machine`.
