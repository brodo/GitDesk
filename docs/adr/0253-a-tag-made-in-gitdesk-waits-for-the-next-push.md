# A tag made in GitDesk waits for the next push

Someone picks Create Tag… on a commit of the history that is already on the remote. The tag is
made, and the remote's button in the toolbar still says Fetch: nothing says the tag is not on
the remote, and nothing offers to push it. It goes there only with the next push of new commits,
and only while the commit is on the branch that is pushed.

GitHub Desktop remembers the tags made in it until the next push. Its toolbar button says Push
while one waits, its count adds them to the commits ahead ("3↑" for two commits and a tag), the
page of a repository with no changes says "You have 1 local commit and 1 tag waiting to be
pushed", and the history marks a commit with such a tag as not pushed. The push names the tags
beside the branch, and every successful push forgets them all. A tag deleted in the app, or
found gone from the repository, is forgotten; so are a repository's tags when it is removed
from the app. A tag made on the command line is never counted. The list survives a quit: it is
kept on disk, per repository. Desktop never asks the remote which tags it lacks: its function
that would (`fetchTagsToPush`, `git push --follow-tags --dry-run --porcelain`) is called by its
tests alone. Tower has a push that takes tags along and no count of them.

Recommended: do as GitHub Desktop. A tag made in GitDesk counts on the remote's button, which
says Push, and in its help ("Push 1 commit and 1 tag to origin"), until a push of the repository
succeeds; the push names the tags it waits for. The tags waiting for a repository are kept in
GitDesk's saved state, so a quit keeps them as GitHub Desktop's does. No command asks the
remote: a snapshot stays as it is, and nothing waits for a password nobody is there to type.

To undo: the field of the saved state is dropped, and a file written with it reads in a GitDesk
without it, which skips a field it doesn't know (ADR 0235); the count, the help's words and the
tags of a push go back to the commits alone. No log changes its format, no setting a shell
passes changes, and no world of the simulator implements more than its own push and tag.

## Decision

- **`state.json` holds, per repository, the names of the tags made in GitDesk that no push has
  taken yet:** `Saved.tagsToPush`, a list of `{ repository, tags }` as `aliases` is, written
  when a tag is made, deleted, or a push of the repository succeeds. A repository that is
  removed leaves the list.
- **`Status.unpushedTags` is the count of those tags that the repository still has:** a status
  read is handed the waiting tags (`StatusRead.tags`) and names those the repository lacks
  (`Status.goneTags`), which the command that lists its refs finds, and the core counts the
  rest. A tag deleted outside GitDesk leaves the list at the next snapshot, as `refreshTags` of
  GitHub Desktop drops it, and the file at its next write. The executor of the status asks no
  remote.
- **The remote's button counts commits and tags together,** "3↑", and its help says what it
  pushes: "Push 2 commits and 1 tag to origin", "Push 1 tag to origin".
- **A push names the waiting tags after the branch** (`git push … origin main refs/tags/v1.0`), beside
  `--follow-tags`, which stays for the annotated tags of the pushed commits made outside
  GitDesk. A push that succeeds empties the list of its repository, whichever remote it went
  to, as `clearTagsToPush` in `performPushBranch` of GitHub Desktop does.
- **A commit of the history that holds a waiting tag is marked as not pushed,** as
  `getUnpushedTags` of `commit-list.tsx` marks it.

## Tried

`git push --follow-tags --dry-run --no-verify --porcelain -- origin main` on a repository whose
remote has `main` and none of its tags lists the annotated tag of the tip as `[new tag]` and
not the lightweight one; `git push --dry-run --porcelain origin main light` lists the
lightweight one, so a tag named on the push goes whichever its kind. The executors' test,
[test/exec_test.zig](../../test/exec_test.zig), "a push names the tags that wait for it,
whatever their kind and commit, and the status says which are gone", pushes so.

## Considered options

- **Ask the remote at every snapshot, with Desktop's `fetchTagsToPush`.** One more command that
  talks to the remote after every operation, which waits on the network, fails where the remote
  wants a password (no snapshot may ask the person, ADR 0251), and counts only annotated tags of
  the branch. GitHub Desktop has the function and calls it nowhere.
- **Ask the remote after a fetch, a push and a new tag only.** Fewer commands, the same
  failures, and a count that is stale after any other operation.
- **Keep the waiting tags in memory, and forget them at a quit.** Nothing on disk, and easy to
  undo; after a restart the button says Fetch again while the tag is still not on the remote,
  where GitHub Desktop still says Push.
- **Count every tag the remote lacks.** Only the remote knows which it lacks: this is the first
  option.

## Consequences

- To undo: as above; a GitDesk without the field reads a file that has it.
- A tag made outside GitDesk is not counted, and goes with a push only if it is annotated and on
  the pushed branch, as in GitHub Desktop it goes with none.
- A tag that waits and was pushed outside GitDesk counts until GitDesk's next push, which
  pushes it again with nothing to do.
- The fake git's status gives 0 tags, as the executor does, in place of the tags of HEAD's
  commits the remote lacks, which it counts today; the core's count is checked by journeys and
  by the simulation's sessions that make a tag and push.
- Gap bc84047 gets no new remote command.
