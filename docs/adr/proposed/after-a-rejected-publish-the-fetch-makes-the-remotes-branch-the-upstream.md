# After a rejected publish, the fetch makes the remote's branch the upstream

`Op.PublishBranch` runs `Git.Push` with `PushKind.publish`, `git push --porcelain --progress
--follow-tags --set-upstream <remote> refs/heads/<branch>` (`src/exec/remote.zig`). Where the
remote has a branch of that name with commits this one lacks, it is rejected:
`Git.PushRejected` opens `PushRejectedDialog`, which says "The remote already has a branch
{branch}, with commits this one doesn't have. Fetch them, or rename this branch and publish it
under another name.", and whose primary button "Fetch" leads to `Op.Fetch`
([ADR 0109](../0109-a-rejected-publish-asks-to-fetch-as-a-rejected-push-does.md)). The fetch
brings `<remote>/<branch>`, but the branch still has no upstream: its `remoteStatus` stays
`unpublishedBranch`, the remote's button offers to publish again, and that is rejected again.

What git does was tried by hand with git 2.54.0, a branch `feature` pushed from one clone and
another `feature` with a commit of its own in a second:

- The publish is rejected, `[rejected] (non-fast-forward)` on a line that starts with `!`, and
  `--set-upstream` sets nothing.
- `git fetch --prune origin` brings `origin/feature`; the status has no `# branch.upstream`.
- `git branch --set-upstream-to=origin/feature feature` sets `branch.feature.remote` and
  `branch.feature.merge`, whether or not `feature` is checked out; the status then has
  `# branch.upstream origin/feature` and `# branch.ab +1 -1`.
- A pull, then a push, then goes through: the push is a fast-forward.
- Where the remote has no branch of the name, `--set-upstream-to` fails with exit code 128,
  "the requested upstream branch 'origin/…' does not exist", and changes nothing.

## Decision

- **After a rejected publish, the dialog's fetch makes the remote's branch the upstream.** Its
  primary button leads to `Op.FetchAndTrack` where the branch is not published, and to
  `Op.Fetch` otherwise, by a route on `branchUnpublished`. `Op.FetchAndTrack` runs `Git.Fetch`,
  then `Git.Track`, then `Git.Status`, for the current branch.
- **`Git.Track` is an effect of its own:** for `t.Branch`, it runs
  `git branch --set-upstream-to=<remote>/<branch> --end-of-options <branch>`, the remote being
  the one the fetch used (`remoteOf`). Where the remote has no branch of the name any more,
  which `git rev-parse --verify --quiet refs/remotes/<remote>/<branch>` tells, it sets nothing
  and succeeds: the branch stays unpublished, and publishing is offered again.
- **What the user sees:**
  1. *Publish* is rejected. The dialog says "The remote already has a branch feature, with
     commits this one doesn't have. Fetch them, and this branch will follow it: then pull,
     and push." Its button is "Fetch".
  2. The fetch runs, as any fetch shows its progress. Then the branch is published, ahead and
     behind its upstream: the remote's button offers *Pull*, with the counts the status reads.
  3. *Pull* merges, or rebases where `pull.rebase` says so, and can stop at a conflict as any
     pull. Then the branch is ahead, and the button offers *Push*.
  4. *Push* pushes as for any branch that follows its upstream.
- **The words of a rejected push stay:** "The remote has commits that main doesn't have. Fetch
  them, then push again."; its button runs `Op.Fetch`.

## Considered options

- **`git push --set-upstream` again after the fetch.** It is rejected again: the remote's
  branch has commits this one lacks whatever the config says.
- **Write the config, `branch.<name>.remote` and `branch.<name>.merge`, with `git config`.**
  Two writes that `--set-upstream-to` makes at once, and which it refuses where the remote's
  branch is not there.
- **A flag of `Git.Fetch`,** `track`. `Git.Fetch` is the fetch GitDesk starts by itself too,
  every few minutes; one request for two jobs.
- **Pull at once,** fetch, track and merge in one call. A merge the user didn't ask for, which
  can stop at a conflict behind a button that says "Fetch".
- **Make the upstream on the publish itself,** before the push. A branch whose push is then
  rejected would follow a remote branch it never pushed to, while it is only offered.

## Consequences

- To undo: hard. `Git.Track` is an effect every world of the simulator implements, and the
  machine gains an operation and a route; a log recorded before replays no more. Put to the
  user by itself.
- `src/machine.zig`: `Op.FetchAndTrack`, `Git.Track` and the route of `PushRejectedDialog`'s
  submit. `src/exec/remote.zig`: the executor of `Git.Track`; `src/exec/executors.zig` lists it.
- `src/app/texts.zig`: the message of a rejected publish, and the `doing` of `Git.Track`,
  "Following the remote's branch…"; `src/app/steps.zig` and `src/app/requests.zig` order the
  steps and make the request, the current branch.
- The fake git implements `Git.Track` as git does: it sets the upstream where the link tracks
  the branch, and nothing otherwise (`test/fake_git/commands.zig`).
- `test/journey_remote.zig`: a rejected publish fetches, then follows, then pulls and pushes.
- ADR 0109 says what the fetch does after a rejected publish, and links here; the entry "After a
  rejected publish and its fetch" leaves TODO.md.

Unproven, and tried first: a test in `test/exec_test.zig` that holds against git that a
rejected publish sets no upstream, that `--set-upstream-to` after the fetch makes the status
read the upstream and the counts, that a pull and a push then go through, and that it fails
where the remote has no branch of the name.

Open for the user:

- Whether the dialog of a rejected publish still names renaming the branch as the other way.
  Recommended: no, the button now leads somewhere; the rename stays in the Branch menu.
- After the fetch, the branch is diverged, and `remote.forcePush` is offered for it as for any
  diverged branch: a force push would overwrite the branch someone else pushed. Whether the
  force push is withheld until a pull has run. Recommended: no, as for any diverged branch.
