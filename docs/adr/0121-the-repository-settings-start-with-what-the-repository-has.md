# The repository settings start with what the repository has

`RepositorySettingsDialog` has a tab for the remote, one for the ignored files and one for
git's config of the repository. Its form held the URL alone, which started blank: no status
carries the URL, a blank URL left the remote as it was, and the other tabs had nothing to show.
A repository without a remote opened it from the remote's button and Push, which didn't say
why, and its branch had to be published in a second step.

- **The settings are read before the dialog opens.** `repository.settings.open`, and the
  remote's button and Push without a remote, run `Op.LoadRepositorySettings`, whose one effect,
  `Git.RepositorySettings`, reads the URL of `origin` (`git config remote.origin.url`), what
  `.gitignore` at the top of the working tree holds, and the name and email of the
  repository's own config. It only reads, and its `then` is the dialog, whose form opens with
  what it read: the URL, the ignored files, and `gitConfig` `local` with that name and email,
  or `global` with the identity of git's global config.
- **A save writes what changed and nothing else.** `prepare` compares the form with what was
  read: `Git.SetRemote` for another URL, `File.Write` of `.gitignore` for other ignored files,
  `Git.SetLocalConfig` to set the repository's name and email, or to unset both when the global
  config is chosen again. Unchanged settings read the status alone.
- **A URL that is emptied removes `origin`** (`Git.RemoveRemote`, `git remote remove origin`),
  with what git keeps of its branches. The field says so while it is blank: "Saving removes
  the remote origin". The settings show the URL they read, so a field the user empties is meant.
- **Opened to give the repository a remote, the dialog says why and publishes the branch.**
  The remote's button and Push lead to it through their routes, whose case for a repository
  without a remote sets the param `publishBranch`
  ([ADR 0132](0132-a-way-of-a-route-sets-constant-params.md)), which the dialog holds. While the
  repository has no remote and the current branch is one the remote doesn't have, the dialog
  explains "This repository has no remote. Enter the URL of one, and main is published to it
  once you save." and its button is "Save and Publish Branch". The same call then publishes the
  branch with `Git.Push` once the URL is set, with its progress, and can be cancelled; a
  publish the remote rejects replaces the dialog with `PushRejectedDialog`
  ([ADR 0109](0109-a-rejected-publish-asks-to-fetch-as-a-rejected-push-does.md)).

## Considered options

- **The URL in every status.** One command more after every operation for a value one dialog
  shows; the ignored files and the local config would still need a read.
- **A blank URL leaves the remote.** With the URL shown, emptying it is the only way to say
  "no remote", and leaving it would make the field lie.
- **Publishing after the dialog closes, by a route.** A route reads no form and no result: it
  can't tell that the URL was saved, and a failure of the save would publish nothing anyway.
- **Publishing whenever the settings add a remote.** Opened from the menu, the user asked for a
  remote, not for a push.
- **A dialog of its own for the missing remote.** It would hold the same field and the same
  save.

## Consequences

- `RemoteFields` has `ignored`, `gitConfig`, `name` and `email`; `RepositorySettingsParams`
  has `publishBranch`, which the case `hasNoRemote` of `RemoteAction.Route` and of `Push.Route`
  sets, and no other call carries; `Op.SaveRepositorySettings` takes a
  `RepositorySettingsRequest`.
- `src/exec/remote.zig` reads the settings, removes `origin` and sets the local config.
- The local config is the repository's: a linked worktree shares it with the others.
- The `.gitignore` editor writes the file of the worktree that is open; it is a change to
  commit like any other.
