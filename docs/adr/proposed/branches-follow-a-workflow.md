# Branches follow a workflow

## What a person sees

**What happens now.** A team that works by git-flow makes each branch by hand: New Branch… on
`develop`, the name typed as `feature/login`; at its end, Merge into Current Branch… on `develop`
and Delete… of the branch. A release or a hotfix is four steps by hand: merge into `main`, tag,
merge back into `develop`, delete, each a chance to forget one. A repository set up with
`git flow init` in a terminal looks to GitDesk like any other.

**What GitHub Desktop does.** Nothing of it: its search of `desktop/desktop` finds no git-flow,
no workflow and no prefix of a branch's name.

**What Tower does.** Two things (Help, *Workflows Overview*, *Custom Git-Flow*, *Working with
Topic Branches*, *Configuring your Custom Workflows Branches*, and *Git-Flow* under Integration,
Mac):

- **Workflows of its own,** from the "Workflows" button: templates for git-flow, GitHub Flow and
  GitLab Flow, one Tower detects from the branches, or one made from scratch, in the dialog
  "Branch Workflow Configuration": base branches (`main`, `develop`, `staging`) each with a
  parent, and kinds of topic branches each with a prefix (`feature/`, `bugfix/`, `hotfix/`), a
  parent, a starting point and how it is merged ("Merge, Rebase and Merge, or Squash and Merge",
  "Always create merge commit", "Create tag when merging upstream"). The menu of the button starts
  a branch of a kind, "Start Feature", and finishes one, "Finish Feature", in the branch's menu
  too: it switches to the parent, merges by the kind's strategy and can delete the branch. A
  banner says when a branch is behind its parent, and "Update Branch" merges the parent in. Its
  git-flow template is "a fully working replacement for the traditional Git-Flow branching
  model", with no git-flow tool installed. The help says nothing of where a workflow is kept.
- **git-flow's own tool,** "Enable Git-Flow" in the settings of the repository and the dialog
  "Configure Git-Flow", which adds "a couple of configuration directives" to `.git/config`, not
  shared with the team; the toolbar's "Git-Flow" button and items such as Git-Flow Finish Feature
  "login" run git-flow AVH, whose actions don't go on once a conflict stops them.

git-flow AVH keeps its setup in git's config, and other tools that know git-flow read it
(`git-flow-init` and `gitflow-common` of `petervanderdoes/gitflow-avh`): `gitflow.branch.master`
and `gitflow.branch.develop`, the prefixes `gitflow.prefix.feature`, `.bugfix`, `.release`,
`.hotfix`, `.support` and `.versiontag`, and, as it starts a branch,
`gitflow.branch.<branch>.base`, which `finish` merges into (`develop` where it is unset) and then
removes. A feature's finish merges with `--no-ff` but where the feature is one commit, then
deletes the branch; a release's and a hotfix's merge into `master` with `--no-ff`, tag it with an
annotated tag named by the version tag's prefix and the version, merge the tag back into
`develop`, and delete the branch.

**What is recommended.** git-flow, the workflow with kinds of branches people know and tools
share, done by GitDesk's own commands, as Tower's template is, and kept in git-flow's own keys,
so a repository set up by `git flow init`, by Tower or by another client that writes them is
git-flow in GitDesk at once, and the other way round:

- **Branch › Git-Flow,** a submenu. While the repository has no git-flow keys: **Set Up
  Git-Flow…**, a sheet with Production branch (`main`, or `master` where that is the branch),
  Development branch (`develop`), and the prefixes Feature (`feature/`), Bugfix (`bugfix/`),
  Release (`release/`), Hotfix (`hotfix/`) and Version tag (empty), git-flow's defaults; Set Up
  writes them and makes `develop` from the production branch where it is missing.
- **Once set up:** **Start Feature…**, **Start Bugfix…**, **Start Release…** and **Start
  Hotfix…**, each a sheet with the name, or the version for a release and a hotfix, after its
  prefix shown as text, "feature/" "login"; Start makes the branch from `develop`, or from the
  production branch for a hotfix, keeps that as its base as git-flow does, and checks it out,
  bringing the changes along as New Branch… does. Then **Finish Feature "login"** for the branch
  checked out where its name has a prefix of the four, a sheet that says what it does: "Merges
  feature/login into develop and deletes it." with a box Delete the branch, on; a release's and a
  hotfix's sheet also has the tag's name, "v1.4", and its message. Last, **Edit Git-Flow…**, the
  sheet of the setup.
- **The menu of a branch's row** has Finish Feature "login" too, for a branch of a kind, as
  Tower's has it.
- **A finish that stops on a conflict** is the merge that waits, as GitDesk shows it now; once
  it is committed, Finish again goes on from the step it stopped at, as each step is skipped that
  is done: the branch merged, the tag there.

GitHub Flow needs nothing of it: a branch made from `main` with New Branch…, pushed, and merged
by its pull request is what GitDesk does now. GitLab Flow's branches of environments and a
workflow made from scratch need a configuration of GitDesk's own that no other tool reads; they
are refused for now (below).

**Where the workflow is kept.** In git-flow's keys in `.git/config` of the repository: git-flow's
format, read by git-flow AVH and the clients that know git-flow, and not GitDesk's. GitDesk
keeps nothing of it in its saved state.

**What it costs to undo.** Little of the data: the keys are git-flow's, written as git-flow
writes them, so a GitDesk without the feature leaves a repository as `git flow init` would, and
its branches as `git flow feature start` would. What is undone is the code: the submenu and its
sheets, and the fake git of every world of the simulation, which learns git-flow's keys, a merge
with `--no-ff` and an annotated tag where it lacks them.

## The machine and the types

- **What git's status says.** `t.Status.gitFlow: ?t.GitFlow`, `GitFlow = { production,
  development, prefixes: GitFlowPrefixes, bases: []const BranchBase }`, `GitFlowPrefixes = {
  feature, bugfix, release, hotfix, versionTag }`, read by `git config --null --get-regexp
  '^gitflow\.'` with the config the status reads now (`branch_config.zig`); null while
  `gitflow.branch.master`, `gitflow.branch.develop` and a prefix are not all set, as git-flow AVH
  says a repository is set up (`gitflow_is_initialized`). `t.GitFlowKind = enum { feature,
  bugfix, release, hotfix }`, and the kind of a branch, by its prefix, is the app core's.
- **The views.** `GitFlowSetupDialog`, a form; `GitFlowStartDialog` with the kind
  (`t.GitFlowKind`); `GitFlowFinishDialog` with the branch and its kind, whose model words what
  the finish does. The actions `gitflow.setup.open`, `gitflow.start.open` with the kind,
  `gitflow.finish.open` of `Chrome` and of `BranchContextMenu`, `.when = .gitFlowSetUp` and
  `.gitFlowBranch`.
- **The operations.** `Op.SetUpGitFlow` with `Git.SetUpGitFlow` (the keys, and `develop` made where
  missing); `Op.StartGitFlowBranch` with `Git.StartGitFlowBranch` (`git switch -c` from the base,
  then `gitflow.branch.<branch>.base`); `Op.FinishGitFlowBranch` with `Git.FinishGitFlowBranch`,
  `t.GitFlowFinish = { branch, kind, base, production, development, tag: ?TagRequest, delete:
  bool }`, whose executor runs the steps git-flow AVH runs, each skipped where done, and stops on
  a conflict as `Git.Merge` stops. `Op.RenameBranch` renames `gitflow.branch.<branch>` with it, as
  `git flow feature rename` does; `Op.DeleteBranch` removes it.
- **The simulation's worlds** implement git-flow's keys in the fake git's config, a merge with
  `--no-ff` and an annotated tag where they lack them, and the explorer offers the new actions.
- **The shell:** the submenu Git-Flow in Branch and Finish in a branch's menu (`Menus.swift`),
  the three sheets (`Sheets.swift`); a part `git-flow` of the smoke test.
- **With stacked branches**
  ([proposal](a-branch-is-stacked-on-its-parent.md)), where it is decided: a branch started by
  Git-Flow gets its base as its parent too, and shows "Behind parent" where its base is
  `develop`, which is not the default branch.

## Steps

Each a commit, with what is shown to the person:

1. **Set up and start.** The status reads git-flow's keys; Branch › Git-Flow with Set Up
   Git-Flow…, Edit Git-Flow… and the four Start items, and their sheets. Shown: the submenu before
   and after the setup, and the sheet of Start Feature….
2. **Finish a feature and a bugfix.** The merge into the base, the branch deleted, in Branch ›
   Git-Flow and in the menu of a branch's row. Shown: the sheet of Finish Feature.
3. **Finish a release and a hotfix.** The merge into the production branch, the tag, the merge
   back into `develop`. Shown: the sheet with the tag's name and message.

## Consequences

- To undo: the data is git-flow's own and stays useful to its tools; what is undone is the
  submenu, its sheets, its executors and what every world of the simulation learned of git-flow.
- No setting the shell passes changes, and GitDesk's saved state keeps nothing new.
- GitDesk runs no git-flow tool: a repository needs none installed, and a finish stopped by a
  conflict goes on in GitDesk.

## Considered options

- **Tower's workflows of its own: templates for GitHub Flow and GitLab Flow, and one made from
  scratch** with base branches, kinds, prefixes, parents and merge strategies. Refused for now:
  each needs a configuration GitDesk defines, a format on disk that no other tool reads, kept
  either in git's config, in GitDesk's saved state or in a file of the repository shared with
  the team; it can be proposed by itself once git-flow is there and someone asks for more. GitHub
  Flow needs no configuration at all.
- **Running git-flow AVH,** as Tower's integration does. Refused: it needs the tool installed,
  which a Mac doesn't have, and its actions don't go on after a conflict; GitDesk runs git's
  commands as it runs every other.
- **The workflow in GitDesk's saved state.** Refused: a repository set up by `git flow init` would
  not be git-flow in GitDesk, and one set up in GitDesk not in the terminal.
- **A file of the workflow in the repository,** shared with the team as it is committed.
  Refused: git-flow's tools don't read it, and it is a format of GitDesk's own.
- **A button of the toolbar, "Git-Flow",** as Tower has. Refused: the toolbar holds what every
  repository uses (Fetch, Push, the branch); the submenu is in the menu bar, where every command
  is, and the branch's menu has the finish.
- **Support branches,** `git flow support start`. Refused for now: they are made from a tag and
  never finished, and New Branch… from a tag's commit makes one.
- **Update Branch, Tower's merge of the parent into a branch behind it.** Left to the proposal of
  stacked branches, whose Restack brings a branch onto its parent, and to Update from main.

## Questions for the user

- Whether GitDesk's workflows are git-flow alone, in git-flow's keys (recommended), or Tower's
  configurable workflows, which need a format of GitDesk's own.
- Whether Finish of a feature merges as git-flow AVH does, a fast-forward where the feature is
  one commit (recommended), or always with a merge commit.
