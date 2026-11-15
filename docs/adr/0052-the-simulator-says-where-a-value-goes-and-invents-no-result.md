# The simulator says where a value goes, and invents no result

A world's `execute` answers an effect, not an operation
([ADR 0059](0059-an-operation-is-steps-the-app-core-orders-and-an-executor-runs-one-effect.md)).
The rest stands.

The simulator asks a world for the values a user could pick, runs requests through it and
fails them. In three places it guesses instead: it names a value by its field alone, it answers
a request with a blank result, and it fails a request with an error no executor raises.

- **`candidates` is told where the value goes.** Beside the name of the field it gets the
  place, `Simulation(M).Place`: the payload of an action, a field of a form, or the data of a
  progress report of an operation, each named with the machine's enum (`M.Action`, `M.Form`,
  `M.Operation`). A field of a struct inside one is named by its own name, in the same place. A
  world tells the `path` of a changed file from the `path` of a folder by the place, not by the
  view that happens to be shown. The data of a notification is the world's own, from `disturb`,
  so it is no place.
- **A world executes every operation that has a result type.** `execute` is typed per
  operation, `execute(arena, comptime op, job) !M.ResultOf(op)`, as the hooks of an app core
  are ([ADR 0039](0039-a-hook-is-called-with-the-types-of-its-case.md)). `job.request` is the
  request, and `job.fail(err, cause)` ends it with an error, as `Job.fail` of a host does. A
  world without `execute` doesn't compile for a machine with a result type; an operation
  without one needs no answer. No result is made up from the type.
- **A world builds the data of an error that carries data.** `fail(arena, comptime err,
  request) !?M.DataOf(err)` is called for the errors of `error_data` only (`M.DataError`), and
  required if there are any. It returns null if the executor could not fail the request with
  that error now, as without the repository whose status the data would carry; the simulator
  then doesn't fail it. An error without data needs nothing from the world: the simulator fails
  with the name and the cause "simulated".
- **A machine says which errors only its app core raises.** `core_errors` lists them, beside
  `other_errors`. With the runtime's `Busy` and `Superseded` they are the errors no request
  ends with: `M.reportable` is false for them. The runtime turns a failure a driver resolves a
  request with into `Internal` if its error is one of them, whether it comes from an executor of
  the host, from a shell over the C ABI or from the simulator, and the simulator never fails a
  request with one. `Cancelled` and `Internal` a request may end with. `Form.Invalid` is a core
  error, so the simulator no longer knows it by its text; GitDesk's `Input.Invalid` and
  `Result.Invalid`, which its `prepare` and `apply` raise, are core errors too.

## Considered options

- **Candidates by the view and the field.** The world already gets the event. It then repeats
  the machine: which view has which form and which action takes which payload.
- **Candidates by the type of the field.** A type per meaning (`RepoPath`, `FilePath`) would
  tell them apart and reach every struct, the header and the shells for the simulator's sake.
- **Keep blank defaults for a world that doesn't care.** A core that checks its results
  ([ADR 0038](0038-the-app-core-checks-what-a-type-cant-say.md)) refuses them, so every world of
  such a core writes both hooks anyway, and a forgotten operation shows up as a failed seed.
- **`execute` returns an outcome of the operation.** A union of the result and an error per
  operation; the job keeps the shape of the host's executors, which a world stands in for.
- **The world lists the errors of each operation.** It says the same thing per operation that
  the machine can say once.
- **Only the host checks what an executor reports.** A shell's resolve over the C ABI and the
  simulator would let a core error through, and the rule would have three places.

## Consequences

- GitDesk's world gives folders for the `path` of a form and the changed files for that of a
  payload, and has no substitute for an error it can't build: without a repository its `fail`
  returns null.
- A world that leaves out an operation with a result type doesn't compile.
- The library's test worlds have an `execute` for the operations with a result type and a
  `fail` for a machine with `error_data`.
