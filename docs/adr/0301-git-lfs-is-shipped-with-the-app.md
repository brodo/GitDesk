# Git LFS is shipped with the app

## What a person sees

**What happened before.** GitDesk runs the git it finds on the search path it was started with,
else `/usr/bin/git`, and git runs Git LFS where the repository and git's config ask for it, as
`git-lfs` on that same search path. An app opened from the Finder or the Dock is started with the
system's search path alone, `/usr/bin:/bin:/usr/sbin:/sbin`, which holds neither Homebrew's
folder (`/opt/homebrew/bin`, `/usr/local/bin`) nor any other place Git LFS is installed to: so
on a Mac where Git LFS is installed and set up, GitDesk opened from the Finder found none. In a
repository with files stored with Git LFS, a clone stopped after it fetched, "Clone succeeded, but
checkout failed"; a commit of such a file failed; its diff showed nothing; and a push was refused
by the hook Git LFS installed. Each of these said, in GitDesk's words, that Git LFS is not
installed where GitDesk looks; Track with Git LFS in a changed file's menu said the same. It
worked only where GitDesk was started from a terminal whose search path holds `git-lfs`.

**What GitHub Desktop does.** It ships its own git, through the package dugite, and dugite's git
carries Git LFS on every platform, macOS among them (`desktop/dugite-native`, its README and
`dependencies.json`, which pins git-lfs v3.8.1 for darwin arm64 and amd64). At each start it
runs `git lfs install --skip-repo`, which writes Git LFS's filters into the person's global git
config (`installGlobalLFSFilters`, called by `performDeferredLaunchActions` of
`app/src/ui/app.tsx`). When a repository is added or cloned whose `.gitattributes` track files
with Git LFS (`git lfs track --json`), it asks, in the dialog "Initialize Git LFS", whether to
initialize it, which runs `git lfs install --force` in it and installs its hooks
(`_addRepositories` of `app/src/lib/stores/app-store.ts`, `app/src/ui/lfs/initialize-lfs.tsx`).

**What Tower does.** Its help, *Git LFS* (Mac), says Tower comes with built-in support for Git LFS,
which needs no installing. Its FAQ on Git LFS says that where the person picks a git of their own
in the settings, git-lfs must be installed beside that git.

## Decision

- The macOS app carries Git LFS, the release of the `git-lfs` project for arm64 and for x86_64
  made one program, in `Contents/Helpers/lfs/git-lfs`, with GitHub's signature of each. Its
  version is pinned by the build, which fetches the two release archives by their URLs and hashes,
  as Zig fetches a package, and checks that GitHub signed each program; nothing of it is kept in
  GitDesk's repository.
- The shell puts that folder at the end of the search path it passes the core, so a `git-lfs`
  the person installed, on the search path GitDesk was started with, is the one git runs, and the
  app's runs where there is none, as git finds any program of its own.
- Where git's config sets no filter of Git LFS, git is handed them as GitDesk hands git its other
  fixed config, through the environment of its commands (`filter.lfs.clean`, `filter.lfs.smudge`,
  `filter.lfs.process`, `filter.lfs.required`): a repository with Git LFS files works in GitDesk
  with no `git lfs install`, and GitDesk writes nothing into the person's global config, where
  GitHub Desktop writes it at each start.
- About › Third-Party Notices names Git LFS, its copyright and its MIT license, and the licenses
  of what its program is built from, as its release lists them.
- A new release of GitDesk takes each release of Git LFS that fixes a security issue.

Both reference apps ship it, and without it Git LFS doesn't work in GitDesk opened from the
Finder, the way a Mac app is opened, on a Mac where it is installed and works in the terminal.
Shipping it without git is enough: git runs any `git-<name>` it finds on the search path, and Git
LFS runs with any git from 2.0 on.

### The machine and the types

- Nothing of the machine changes: the core finds `git-lfs` on the search path the shell passes
  (`GitEnvironment.searchPath`), as it does without the app's copy, and fails a command that
  needs it, where none is there, with `Lfs.Missing`.
- `src/exec/git.zig`: `Git.handLfsFilters`, as the executors start, adds the filters of Git LFS
  to the config git is handed (`fixed_config`), where `git-lfs` is on the search path and a
  `git config --get filter.lfs.process` in no repository reads none; the variables are those
  `GIT_CONFIG_COUNT` already carries.
- `shells/macos/Sources/GitDesk/Bridge.swift`: `create` appends `Contents/Helpers/lfs` of the
  bundle to `PATH` where it holds an executable `git-lfs`.
- `build.zig`, `build.zig.zon`: two lazy dependencies, the release archives of git-lfs for
  darwin arm64 and amd64, unpacked, joined by `lipo` and copied into the bundle by
  `install-app` and the smoke test's app; `THIRD_PARTY_NOTICES.md` gets its section.
- No world of the simulation implements anything new.

## Consequences

- To undo: a change of the build, the bundle, the search path the shell passes and the notices;
  the people who came to rely on it then need a Git LFS of their own, on a search path that an
  app opened from the Finder doesn't have, so for them it works in the terminal and not in
  GitDesk again. Nothing is written to disk by it: no config and no file of a repository.
- The app grows by the size of the program, about 13 MB for each architecture, some 26 MB for
  both. Its notices grow by the licenses Git LFS lists.
- Each security release of Git LFS asks for a release of GitDesk, which checks for no updates
  ([ADR 0254](0254-gitdesk-checks-for-no-updates.md)), so a person keeps the version of their
  GitDesk until they update it.

## Considered options

- Looking for `git-lfs` in Homebrew's folders too: it works only for those who installed it with
  Homebrew, and still leaves a person without it with a repository whose clone stops half done.
- Writing Git LFS's filters into the person's global config at each start, as GitHub Desktop
  does: it changes the person's config, which GitDesk's fixed config makes needless.
