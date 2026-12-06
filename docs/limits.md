# Known limits

What GitDesk does not do, and is not planned to: each is a limit the user accepted. A limit
is accepted where GitHub Desktop has it too; anything else that is known and not done is a task
or a gap among the issues of `git issue`.

## Operations

- **A merge, a rebase, a cherry-pick and a reset can't be cancelled.** Killed halfway, git
  would leave the repository between two states.
- **A full disk is worded as git's.** It ends an effect with `Git.Failed` and git's words, as
  any git that failed: nothing but those words tells it from another failure
  ([ADR 0165](adr/index.md#0165)).

## Remotes

- **GitDesk stores no password and no passphrase.** Where git or ssh asks and no credential
  helper and no SSH agent answers, a dialog asks, each time. The password that worked is told
  to the person's credential helper by git, which stores it if it stores any; a key's
  passphrase is kept only where the person's SSH config keeps it (`UseKeychain`,
  `AddKeysToAgent`). GitHub Desktop and Tower offer to store a passphrase
  ([ADR 0252](adr/0252-git-asks-for-credentials-in-a-dialog.md)).

## The status

- **A status read is up to fourteen git commands after every operation,** run in two rounds
  that each wait for their slowest command: nine or ten where the branch has no stash and no
  operation waits, as GitHub Desktop runs ten to twelve. A git older than 2.41 runs one more for
  each other branch.
- **A renamed file is a deleted and a new one** in the changes, so the filter's `new` and
  `deleted` hold for its two halves
  ([ADR 0153](adr/index.md#0153)).

## Branches

- **A remote's branch checked out where two remotes' fetch refspecs cover its ref** (`team` and
  `team/one`, which `git remote add` refuses and a config edited by hand can have): `git switch
  --create --track` fails with "ambiguous information for ref" and leaves the new branch made,
  with no upstream and not checked out
  ([ADR 0215](adr/index.md#0215)).

## Picked lines

- **A commit takes the lines as their diff was last read:** the patch fails if the last commit
  or the file's lines changed since
  ([ADR 0113](adr/index.md#0113)).
- **While white space is hidden, no line can be picked:** the lines shown are no patch of the
  file, and hiding white space or showing it again leaves out a file included in part.

## The app

- **GitDesk checks for no updates.** About has no Check for Updates, and nothing looks for a
  newer version: it is got where GitDesk was got. A check needs signed releases to check
  against, and signing the app is no task. GitHub Desktop and Tower check
  ([ADR 0254](adr/0254-gitdesk-checks-for-no-updates.md)).

## The macOS shell

- **Menu items have no symbols.**

## The tests

- **An answer that comes late for an effect every session asks for early is reached by few
  rounds of the exploration.** The simulator can send an answer for a step its call has left,
  such as a result after the step was cancelled, only for an effect it plays the shell for, and
  which effects those are is drawn once as a session begins. A round that goes on from a prefix
  can't add an effect the prefix asked for, as that would change the prefix's course, so only a
  round from nothing that draws the effect reaches it. The scripts of the simulation send such
  answers on purpose
  ([ADR 0276](adr/0276-a-refused-message-is-held-to-what-is-shown.md)).
- **The check of the layers sees three things not at all.** What a function does behind a
  function pointer or an `*anyopaque`, which is how the executors are injected; a value of a
  refused type that arrives through `anytype` and is used without a name, which is seen only
  where a project checks the instance by its type; and a private declaration whose type no
  public declaration reaches and no name in the source gives.
  uim's `test/layers_planted_test.zig` plants each.
- **The check of the Swift shell's layer reads tokens, and sees two things not at all.** A word
  of one letter, or a word written like a name, that a person reads where it ends up; and IO
  behind a closure or an object of another file. Whether a text is a model's and what a stored
  property is for are left to review (`test/swift_layer_test.zig`).
