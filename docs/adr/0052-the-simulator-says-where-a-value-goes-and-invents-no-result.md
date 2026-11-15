# The simulator says where a value goes, and invents no result

The simulator asks a world for the values a user could pick, runs requests through it and
fails them. In three places it guesses instead: it names a value by its field alone, it answers
a request with a blank result, and it fails a request with an error no executor raises.

- **`candidates` is told where the value goes.** Beside the name of the field it gets the
  place: the payload of an action, the field of a form, or the data of a notification, each
  with its name as the machine's enum. A world tells the `path` of a changed file from the
  `path` of a folder by the place, not by the view that happens to be shown.
- **A world executes every operation that has a result type.** `execute` is typed per
  operation, `execute(arena, comptime op, request) !M.ResultOf(op)`, as the hooks of an app
  core are ([ADR 0039](0039-a-hook-is-called-with-the-types-of-its-case.md)). The default that
  answers with `typed.blank` goes; an operation without a result type needs no answer.
- **A world builds the data of an error that carries data.** `fail` is required for the errors
  of `error_data`. An error without data needs nothing from the world.
- **A machine says which errors only its app core raises.** `core_errors` lists them, beside
  `other_errors`. The simulator never fails a request with one, and the host turns one that an
  executor reports into `Internal`. `Form.Invalid` is one of them, so the simulator no longer
  knows it by its text.

## Considered options

- **Candidates by the view and the field.** The world already gets the event. It then repeats
  the machine: which view has which form and which action takes which payload.
- **Candidates by the type of the field.** A type per meaning (`RepoPath`, `FilePath`) would
  tell them apart and reach every struct, the header and the shells for the simulator's sake.
- **Keep blank defaults for a world that doesn't care.** A core that checks its results
  ([ADR 0038](0038-the-app-core-checks-what-a-type-cant-say.md)) refuses them, so every world of
  such a core writes both hooks anyway, and a forgotten operation shows up as a failed seed.
- **The world lists the errors of each operation.** It says the same thing per operation that
  the machine can say once.

## Consequences

- GitDesk's world drops the guess at `test/gitdesk_world.zig` that reads the shown view, and
  the place where it reports `Git.Failed` for `Result.Invalid`.
- A world that leaves out an operation with a result type doesn't compile.
- The library's test worlds get an `execute` for the operations they relied on the default for.
