# The schema of an error's data is declared once per error name

The machine file declares the data an error carries in a top-level map from error name to JSON
Schema, for example `Git.MergeConflict` with the files in conflict. Error routes already select
by name, and one error such as `Auth.Required` is raised by many operations, so the name is where
its schema belongs. The runtime checks an error's data when the request fails, as it checks a
result, and the data crosses the C ABI as a struct like any other value with a schema.

## Considered options

- **Per operation (`raises = { name: schema }`).** It would also say which errors an operation can
  raise, but the schema of `Auth.Required` would be repeated on every operation that needs a
  sign-in, and two operations could give one name two shapes.

## Consequences

- An error name means one shape of data in the whole machine.
- Data that doesn't match its schema is an executor bug: the failure becomes `Internal`.
- An error without a declared schema keeps untyped data, which crosses as JSON text.
