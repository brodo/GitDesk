# A module checks its private files by type from a test inside it

`Layering(Layer).typeViolationsKnowing` in `uim/src/layers.zig` walks the public declarations of
the namespaces it is handed ([ADR 0073](../0073-the-layers-check-follows-names-across-files-and-checks-types.md)).
Zig reflects public declarations alone, so a namespace that a module's root imports privately is
checked through its file: a project's test imports the file from the copy of its sources beside it
([ADR 0129](../0129-the-check-by-type-knows-the-modules-a-project-names.md)).

In GitDesk, `build.zig` copies `src/` beside `test/layers_test.zig`
(`layers_dir.addCopyDirectory(b.path("src"), "src", .{ .include_extensions = &.{ ".zig", ".txt" } })`),
the license texts with it, since the app core's files embed them. The test hands
`expectTypesKnowing` the module `gitdesk_app` and thirteen files of the copy, such as
`@import("src/app/steps.zig")`. Those files are files of the test's own module: the layers test
compiles the app core a second time, runs its tests there again, and checks a second instance of
its types, not the one the module `gitdesk_app` compiles.

Tried on Zig 0.17.1, in a scratch package of a library, a module `app` whose root imports
`app/steps.zig` privately, and two tests:

- **A test of another module**, beside the app's files, that imports `app` as a module and
  `app/steps.zig` by path doesn't compile: "files must belong to only one module", naming both
  imports. That is why the copy is there.
- **A file of the module**, `app_types_test.zig`, which the root imports from a `test`
  declaration, imports `app/steps.zig` by path and gets the instance the root compiles: the return
  type of a public function of the root, reached by reflection, is `==` to the type of the file it
  imports. The type names are relative to the module (`app`, `app.steps`, `app.steps.S`), as a
  path of the check by type expects. The tests of `steps.zig` ran once.
- **Reflection is the same there:** `@hasDecl(steps, "Hidden")` is false for a private
  declaration of the file, so the walk sees what it sees now: the public declarations of each file
  it is handed.
- **A build of the module that is not a test** holds nothing of the check: the static library of
  the module had its export alone. A file imported from a `test` declaration is compiled only in
  the module's test.

## Decision

In the library:

- **A module checks its own files by type, from a test inside it.** A file of the module, which
  its root imports from a `test` declaration, imports the module's files by path and hands them to
  `expectTypes` or `expectTypesKnowing`. It gets the instances the module compiles: nothing is
  compiled twice, and no file is made public. The doc comment of `uim/src/layers.zig` and
  `uim/docs/architecture.md`, section 5, give the pattern:

  ```zig
  // src/app.zig, the root of the module
  test {
      _ = @import("app_types_test.zig");
  }

  // src/app_types_test.zig, in a layer of its own
  const layers = @import("project_layers");
  test "the types of the app core hold no IO" {
      try layers.check.expectTypesKnowing(layers.rules.app, &layers.library, &.{
          @import("app.zig"),
          @import("app/steps.zig"),
      });
  }
  ```

- **The check by type takes namespaces, as it does.** No entry point takes a module's root and
  finds its files: reflection leads from the root to no private namespace, and only the source of
  the module can name one.
- **A layer says which layers its tests may import:** `Rules.test_imports: []const Layer`, empty
  by default. An `@import` of a file inside a `test` declaration, at any depth of its body, may
  import a file of a layer of `imports` or of `test_imports`; one anywhere else, of `imports`
  alone. The source check reads where each `test` declaration's body begins and ends from the
  tokens it reads now. What a test uses besides is judged as now, by the rules of its file's layer.
- **The check's file is a file of the module like any other.** The source check lists it with its
  layer, which may use the library's check and whatever holds the project's rules, and which the
  module's layer names in `test_imports`. A project's test that every file has its layer finds it.
- **The source check stays a test of its own,** of every layer of the project: it reads sources,
  not types, from `@embedFile` and `readFolder`
  ([ADR 0128](../0128-a-folder-of-one-layer-is-read-when-the-check-runs.md)), and needs no module
  of the project.
- **ADR 0129 is brought in line:** its bullet "A namespace that a module's root imports privately
  is checked through its file" says that it is checked from a test inside the module, and its
  consequence of a second instance goes.

In GitDesk:

- **The rules are a module of their own,** `gitdesk_layers`, from `test/layers.zig`: `Layer`,
  `check`, the rules of each layer and `library`, the modules the check by type knows. It imports
  `uim`. `test/layers_test.zig` and the app core's test import it.
- **`Layer` gains `checks`:** a test of a module that checks its files by type. Its rules import
  `.app`, the modules `uim`, `gitdesk_machine` and `gitdesk_layers`, do no IO, and refuse what the
  app's rules refuse but `uim.layers`. The app's rules have `.test_imports = &.{.checks}`.
- **`src/app_types_test.zig`,** of the layer `checks`, checks the namespaces of the app core in
  one `expectTypesKnowing`: `app.zig` and each file of `src/app/`, the private ones among them.
  `src/app.zig` imports it from its `test` declaration, beside its other files.
- **`test/layers_test.zig` keeps the source check** and the check by type of the machine, whose
  namespaces its root makes public. It no longer imports `gitdesk_app` or a file of the copy, and
  `files` lists `app_types_test.zig` with its layer.
- **`build.zig`:** the module `app` imports `gitdesk_layers`, which only its test reaches, and the
  source check keeps every file of the layer `app` from it, since the app's rules don't name it.
  The copy holds the `.zig` files alone, read as source. The layers test no longer imports
  `gitdesk_app`.

## Considered options

- **An entry point that takes the root type of the module under test,** and checks the files it
  imports. Reflection lists a type's public declarations alone, even to its own file
  ([ADR 0129](../0129-the-check-by-type-knows-the-modules-a-project-names.md)), and a type says
  nothing of the files its file imports.
- **A build helper in `uim/build.zig`,** as `addMachineHeader` is one, that makes the test. The
  check has to be named from a file of the module, which no step of a build can add; what is left
  for a helper is an import of the module, a line of the project's build.
- **The check as the root of a test of its own beside the module.** A file belongs to one module of
  a compilation, so the test can't import the module and its files both (the first spike).
- **The root makes its private namespaces public,** for every build or under `builtin.is_test`
  alone. ADR 0129 refused it: a project changes its API for a test, and in a test every module
  sees the declaration.
- **The module's layer imports the check's layer** (`.imports = &.{ .app, .checks }`), with no
  `test_imports`. Every file of the layer could import the check and use what it imports, and the
  rules would no longer say that only a test does.
- **The copy stays, and its tests are filtered out.** The app core is still compiled twice, and
  the check walks a second instance of its types.
- **The whole layers test inside the app core's module.** The app core's test would read the
  sources of every layer at run time, the executors' and the library's, and the shape of the
  module would follow the project's check.

## Consequences

- To undo: `Rules.test_imports` goes, the app core's root no longer imports its check, and
  GitDesk's layers test imports the files of the copy again. No header, log, setting of a shell or
  world of the simulator changes: not hard to undo.
- `uim/src/layers.zig`: `Rules.test_imports`; `scan` marks an import inside a `test` declaration;
  `checkImport` judges it by both lists; the doc comment gives the pattern.
  `uim/test/layers_test.zig` or the tests of `uim/src/layers.zig`: an import of a layer of
  `test_imports` breaks nothing inside a test, at any depth of its body, and breaks the layer
  outside one, in a `comptime` block or in a function named `test` too.
- `uim/docs/architecture.md`, section 5, says that a module's private files are checked from a
  test inside it, and no longer that the copy is imported.
- What the check by type sees is the same: the public declarations of the files a project names.
  A file the list leaves out is not walked, and a private declaration whose type no public one
  reaches says nothing, as before.
- The app core's test compiles `uim.layers` and its walk of the app core, which the layers test
  compiled; the layers test compiles neither the app core nor its tests.
- TODO.md's entry "The layers test compiles the app core a second time" goes.

Open for the user:

- `Rules.test_imports` in the library, or the app's layer importing the layer `checks`, the fifth
  considered option, with no change to `uim/`. I recommend `test_imports`: the rules say what is
  true, and a test that imports a helper its layer may not is common to any project.
- `test_imports` names layers, not modules: the root imports a file. A list of modules for tests
  can come when a project needs one.
- GitDesk's rules in a module `gitdesk_layers` at `test/layers.zig`. I recommend it: the source
  check and the check by type read the same rules, and neither copies the other's.
- The module `app` imports `gitdesk_layers` for every build, or its test runs on a module of its
  own with the root `src/app.zig` and the extra import. I recommend the import on `app`: an import
  that no file names is not compiled, and the source check keeps the app's files from it.
- The check's place and name, `src/app_types_test.zig` in the layer `checks`: outside `src/app/`,
  whose files are all of the layer `app`.
- The copy stays, for the source check alone. Reading `src/` and the library's `src/` in place,
  through `readFolder` and paths the build passes, would let it go: a change of its own.

Unproven, and tried first: the spikes above, on a scratch package of three files. The build is to
show that GitDesk's app core passes its check by type from `src/app_types_test.zig` with the
walk's limit as it is then (in one walk once ADR 0195 is built, in two before it), with the same
types reported for a file that holds IO; that `zig build test` no longer runs the tests of
`src/app/` twice; and that the scan tells an import inside a `test` declaration from one outside
it, in the cases above.
