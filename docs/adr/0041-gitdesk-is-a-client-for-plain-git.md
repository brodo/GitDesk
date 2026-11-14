# GitDesk is a client for plain git

GitDesk is modelled on GitHub Desktop, whose UI mixes git with GitHub: an account, pull
requests, Copilot, pages of a repository on github.com. GitDesk takes the git part only.

GitDesk works with any remote git can reach, using git alone. It has no account, no sign-in and
no sign-out, and nothing that needs the API of a hosting service, an account there or a URL of
its website. The test for a feature is: does it work against any git remote with only git?

- **What GitDesk has of remotes** is what git has: cloning from a URL, fetch, pull, push, force
  push, publishing a branch (`git push -u`), the URL of the remote in the repository settings,
  ahead and behind, and the background fetch.
- **What it leaves out:** signing in, pull requests, Copilot, opening pages on GitHub, the list
  of an account's repositories in the clone dialog, and publishing a repository, which creates
  it on GitHub. [The UI catalog](../ux/ui-catalog.md), section 11, lists the parts.
- **A repository without a remote** gets one as a URL in `RepositorySettingsDialog`. The remote
  button and Push open that dialog while `remoteStatus` is `noRemote`; the branch is published
  afterwards.
- **Authentication is git's.** A remote that asks for credentials is answered by git's
  credential helper or SSH agent. A remote operation that fails for want of them fails with
  `Git.Failed` like any other, and no request, result, view model or state holds a secret.
- **The onboarding** is one step, `WelcomeConfigureGit`: the name and email of the git author.

## Considered options

- **Keep GitHub as an optional integration.** Signed out, GitDesk would work as it does now.
  But the account runs through the whole machine: an `Auth.Required` route on every remote
  operation, a sign-in step at the start, views that are empty without an account, and an
  executor for an API beside the one for git. All of it would be built, simulated and kept for
  one host.
- **Integrations for several hosts** behind one interface (GitHub, GitLab, Gitea). Pull requests,
  issues and permissions differ per host, so the interface would be the smallest part they
  share, and each host an executor of its own.
- **Open pages of the remote in the browser by guessing the URL** from the address of the
  remote. It needs no API, but the guess is a rule per hosting service, and wrong for a remote
  that is a path or an SSH alias.
- **A dialog of its own for adding a remote.** It would say why it opened. The repository
  settings already hold the URL of the remote, so no new view is needed.

## Consequences

- The executors are git, the file system and the clock. There is no API client and no token
  storage.
- A new feature that needs a hosting service is out, however small.
- The machine declares no error for authentication. The errors an executor reports are git's:
  `Git.Failed`, `Git.MergeConflict` and `Git.PushRejected`.
- What GitHub Desktop shows of a repository that only the API knows, such as whether it is
  private or a fork, GitDesk doesn't show.
