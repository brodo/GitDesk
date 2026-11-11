# Repositories are identified by path

A repository is identified by the path of its working tree, in the model, in status snapshots and
in every param, payload and request. The name shown in the UI is the last part of that path, so two
repositories may share a name, and creating or cloning into a path that already holds one is an
error (`Repository.Exists`).

## Considered options

- **Identify by name.** Two repositories with the same name could not be told apart: adding the
  second replaced the first, and snapshots of one were taken for the other.
