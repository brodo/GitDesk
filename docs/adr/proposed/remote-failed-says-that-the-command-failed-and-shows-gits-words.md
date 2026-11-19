# `Remote.Failed` says that the command failed, and shows git's words as its cause

A command that talks to a remote and fails ends with `Remote.Failed`, known by the command and
not by git's words ([ADR 0165](../0165-a-failure-whose-cause-lasts-is-an-error-of-its-own.md)).
It is made in these places:

- `Run.talk` and `Run.failedTalking` (`src/exec/git.zig`) fail a command with
  `error.RemoteFailed`, which `Work.failureOf` (`src/exec/executors.zig`) makes
  `Remote.Failed` where the working tree is there. They run: the clone (`remote.clone`); the
  fetch, of `Git.Fetch` and of `Git.Pull` (`remote.fetchRemote`); the push, but for one the
  remote rejects, which is `Git.PushRejected` (`remote.push`); and the deletion on the remote
  of `Git.BranchDelete`, `git push --quiet <remote> --delete <ref>` (`branches.delete`).
- The fake git fails with it in `reachRemote` (`test/fake_git/causes.zig`), for a remote that
  can't be reached or refuses; in a push to a remote that is not there
  (`test/fake_git/commands.zig`); and in a deletion a remote declines.

It is worded in one place, `texts.lastingFailure` (`src/app/texts.zig`), from what
`lastingOf` (`src/app/steps.zig`) knows: "The remote origin can't be reached, or it refuses
access to you: git doesn't tell which. Check your connection and your access to it, then try
again. Until then, this fails each time.", then git's words. A fetch GitDesk starts by itself
shows it as a notice, "Couldn't fetch: …" (`texts.notice`), once while it fails the same way
(`App.fetchFailedAgain`).

The words claim what the command doesn't know. Tried by hand with git 2.54.0: a clone of a
folder that holds no repository fails with "fatal: repository 'nota' does not exist", exit
code 128; a deletion the remote declines (`receive.denyDeletes`) with "! [remote rejected]
gone (deletion prohibited)", exit code 1, the remote reached and access granted; a fetch of a
remote whose folder is gone with "does not appear to be a git repository". Each is worded as
a remote out of reach or refusing access, and as failing each time.

## Decision

- **`Remote.Failed` stays,** made where it is made now, and ends the same effects. The fetch
  GitDesk starts by itself still says it once.
- **Its words say what failed, and nothing of why:** the command, and the remote it talked to
  as far as the call knows it, then "Git said:" and git's words as the cause:
  - a fetch, and a pull's fetch: "Fetching from the remote origin failed."
  - a push, a force push and a publish: "Pushing feature to the remote origin failed."
  - a clone: "Cloning the remote at https://example.com/ada/engine.git failed."
  - a deletion on the remote: "Deleting feature on its remote failed."

  The remote is named as now: by the name the status gives the remote of the branch shown, by
  the URL of a clone, else "the remote". With no words of git: "… failed, and git said
  nothing of why."
- **`texts.Lasting` says which command,** a `RemoteCommand`, `fetch`, `push`, `clone` or
  `deletion`, and the branch, from the effect's request: `lastingOf` fills them for
  `Git.Fetch`, `Git.Pull`, `Git.Push`, `Git.Clone` and `Git.BranchDelete`.
- **Nothing says that it fails each time,** nor what to check: the cause is git's to say.

## Considered options

- **Tell the causes apart by git's words,** a missing repository, a refused deletion, a host
  that can't be resolved. ADR 0165 refuses it: the words are git's, ssh's, curl's and a
  credential helper's, of any version.
- **`Git.Failed` for every failure that is not a connection's.** Nothing tells which one it is
  but git's words, as above.
- **Tell a declined deletion by `git push --porcelain`,** whose `!` line marks a ref the remote
  refused, as `Git.PushRejected` is told. It is worth its own decision: a deletion refused is no
  push rejected for commits the branch lacks, and has no fetch to offer.
- **Keep both guesses in the words,** as now. A remote that answered and declined is called
  one that may not be there, and a typo in a clone's source is called a connection to check.

## Consequences

- To undo: a change of the words and of `texts.Lasting`. Not hard to undo: the C header, the
  logs, the settings a shell passes and the effects every world implements are as they are.
- `src/app/texts.zig`: `lastingFailure` words `Remote.Failed` by its command; its doc comment
  says so. `src/app/steps.zig`: `lastingOf` fills the command and the branch.
- `test/journey_lasting.zig` expects the new words for a fetch, a fetch GitDesk starts by
  itself and a clone; `src/app/texts.zig`'s tests for each command.
- ADR 0165 says that `Remote.Failed` is worded by its command, and links here;
  `docs/architecture.md` quotes the new words where it quotes the old; the entry "`Remote.Failed`
  is known by the command" of TODO.md keeps the deletion's remote not named, and loses the rest.

Unproven, and tried first: nothing this relies on is a behaviour of git beyond what
`test/exec_test.zig` holds now (a remote whose folder is gone fails each command as
`Remote.Failed`); a test there adds a clone of a folder that holds no repository and a deletion
the remote declines, each `Remote.Failed` with git's words as the cause.

Open for the user:

- Whether a declined deletion is told by `--porcelain` as a refusal of its own. Recommended: a
  decision of its own, later.
- The wording: "Fetching from the remote origin failed. Git said: …". Recommended as above.
