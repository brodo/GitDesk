# A rejected publish asks to fetch, as a rejected push does

A publish pushes a branch that has no upstream and makes the remote's branch of the name its
upstream (`git push --set-upstream`). The remote rejects it when it has a branch of that name
with commits this one doesn't have: one that was kept when the branch was deleted or renamed
here, or one someone else pushed. The executor fails it with `Git.PushRejected`, as it fails a
rejected push. `Op.Push` routes that error to `PushRejectedDialog`, which offers to fetch;
`Op.PublishBranch` had no route for it, and the error dialog showed it as any failure.

- **`Git.PushRejected` of `Op.PublishBranch` goes to `PushRejectedDialog`,** as that of
  `Op.Push` does. Its primary button fetches the remote, `Op.Fetch` of the current branch.
- **The dialog words a publish apart from a push.** It reads whether the current branch is
  published in the status the failure left. A push: "The remote has commits that main doesn't
  have. Fetch them, then push again." A publish: "The remote already has a branch feature-y,
  with commits this one doesn't have. Fetch them, or rename this branch and publish it under
  another name." A fetch brings the remote's branch, but doesn't make it the upstream of this
  one, so publishing again is rejected again; renaming the branch is what GitDesk offers that
  publishes it.

## Considered options

- **A dialog of its own for a rejected publish.** Its title, its button and what the button
  does are those of the push's; only the message differs, and the model of a confirmation
  carries the message.
- **Params that say which operation failed.** The status already says whether the branch has an
  upstream, which is what makes the two different.
- **Leave it to the error dialog.** It shows git's words and offers nothing, while the remote's
  commits are one fetch away.
- **Offer a force push.** The force push is offered for a branch that has diverged from its
  upstream, which a branch that is not published has not; overwriting someone else's branch of
  the same name is no answer to a name that is taken.

## Consequences

- `Op.PublishBranch` in `src/machine.zig` routes `Git.PushRejected` to `PushRejectedDialog`;
  `texts.Asked.pushRejected` carries the branch and whether it is published.
- `test/journey_remote.zig` rejects a publish and checks the words of both cases.
- After the fetch, nothing GitDesk offers brings the remote's commits into the branch or makes
  the remote's branch its upstream.
