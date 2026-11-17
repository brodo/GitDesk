# Repositories are identified by path

A repository is identified by the path of its working tree, in the model, in status snapshots and
in every param, payload and request. The name shown in the UI is the last part of that path, so two
repositories may share a name, and creating or cloning into a path that already holds one is an
error (`Repository.Exists`).

A worktree is named the same way, by its folder. The list holds a repository by the path it was
added with, and the working tree open in it, its own folder or another of its worktrees, is what
the calls act on and the snapshots name
([ADR 0115](0115-a-worktree-is-the-working-tree-a-repository-has-open.md)).

## Considered options

- **Identify by name.** Two repositories with the same name could not be told apart: adding the
  second replaced the first, and snapshots of one were taken for the other.
