# The app core checks what a type can't say

The machine's types say what shape a value has, and the compiler and the C ABI check that. They
can't say that a path, a branch or a sha is not empty, that a line number or a page size is at
least 1, or that a list of shas holds one. Such a value would reach an executor as a git command
that means something else, or the model as a fact that is none.

The app core checks a value where it comes into the core (`src/app/check.zig`). The rules go by
the name of a field, which means the same wherever the types use it:

- `path`, `sha`, `branch`, `defaultBranch`, `repository`, `worktree`, `onto` and `login` are not
  empty where they are present.
- The items of `shas`, `branches`, `published`, `conflicts`, `repositories`, `tags`, `ahead` and
  `behind` are not empty, and `shas` holds at least one.
- `from`, `to`, `limit` and `number` are at least 1, and `from` is not greater than `to`.

What happens to a value that breaks a rule depends on where it comes from:

- **A payload, and the params of a call.** `prepare` fails the operation with the error
  `Input.Invalid`, which the machine declares, before any request is made. It is routed like any
  other error, so the user sees a dialog. A correct shell never sends such a payload.
- **A result.** `step` refuses the result of an effect
  ([ADR 0059](0059-an-operation-is-steps-the-app-core-orders-and-an-executor-runs-one-effect.md))
  with the error `Result.Invalid`, which the machine declares,
  and what was wrong: no status is taken and no further step runs, and the operation goes the way of
  a failure, to its error route or, for a concurrent request, to a notice
  ([ADR 0047](0047-a-reducer-gets-its-request-and-an-action-has-the-types-of-its-case.md)).
- **The data of an error.** Its status is not taken.
- **A notification.** It is ignored.
- **The fields of a form** are checked by the form's validator, which also says what is wrong
  ([ADR 0005](0005-form-rules-in-core-view-models.md)).

## Considered options

- **Types that can't hold the wrong value**, such as a `NonEmptyText`. Every value crosses the C
  ABI as the C struct of its type, where a string is a `const char *` whatever its Zig type is,
  so the check would still run at the border, in the library, and for one project's rules.
- **Check in the executors.** Each executor would repeat the rules, a payload would be refused
  only after a request was made, and nothing would check what an executor returns.
- **A rule per type instead of per field name.** It is more to write and to keep in step with
  the types, and a name that meant two things would already be a mistake in the machine.

## Consequences

- A field of the machine's types that is called `path` is a path that must not be empty; a new
  type gets the rules of its field names without a line of code.
- `Input.Invalid` and `Result.Invalid` are among the machine's `core_errors`: only the app core
  raises them ([ADR 0052](0052-the-simulator-says-where-a-value-goes-and-invents-no-result.md)).
