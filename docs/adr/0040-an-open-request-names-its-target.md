# An open request names its target

An executor is handed the request of an operation and its subject, the repository, and nothing
else: not the params of the call, its payload or the model. So a request holds the values an
operation is about, such as the name of the branch, the sha, the path the form's folder and name
make, and not "the current one". Two kinds of request need more than that rule.

- **A request to open something names it, and the executor knows where it is.** The request of
  `Op.OpenExternal` and `Op.OpenConflictExternally`, an `OpenRequest`, is a tagged union with a
  case per target, which holds the value that target needs
  ([ADR 0061](0061-a-tagged-union-crosses-the-c-abi-as-a-tag-and-a-pointer-per-case.md)):
  - `fileManager`, `defaultProgram` and `chooser` hold the absolute path of the repository or of
    a file in it; `editor` and `terminal` hold it with the id of the program the settings name,
    or none for the default
    ([ADR 0207](0207-the-settings-name-the-editor-and-the-terminal-and-the-shell-lists-those-installed.md)).
  - `help` holds the topic whose page or folder it opens, and `gitConfig`, the global git
    config file, holds the editor's id the same way. The request holds no URL and no path for
    them.

  The app core picks the target from the action that led to the operation.
- **The app core says which repository is current after one is removed.** The request of
  `Op.RemoveRepository` names the repository to forget and the one that is current afterwards,
  and the result carries the status of that one. The executor doesn't choose.

## Considered options

- **Put the address in the request.** The shell would get a URL or a path and nothing to look
  up. But the help pages, the folder of the logs and the place of the global git config are not
  in the model, and where they are depends on the platform. The app core would have to be told
  by the shell what it then tells the shell.
- **Pass the params of the call on as the request.** It is the least to write, but which of the
  actions of `Op.OpenExternal` was meant would be lost with the call, and a file would be named
  by its place in the repository, which the executor would have to join with the subject.
- **One operation per target.** The machine would grow by half a dozen operations that differ
  in a constant.
- **The executor picks the next repository.** It holds the list on disk, so it could. The rule
  would then live in every executor and in the fake git, and the app core would learn the choice
  only from the result.

## Consequences

- A new thing to open is a case of `OpenRequest` and a line in the request builder.
- A reducer reads what its request said from the call: which repository is current after a
  removal, and how a diff is shown after its settings are saved
  ([ADR 0047](0047-a-reducer-gets-its-request-and-an-action-has-the-types-of-its-case.md)).
