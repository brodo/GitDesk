# GitDesk is a Zig core behind a C ABI, with a native shell per platform

Superseded by [ADR 0290](0290-the-windows-and-the-linux-shell-are-one-shell-on-dvui.md) in the
toolkit of Windows and of Linux

What GitDesk is built from and what it runs on: the language of the core and the split between
core and shell, the toolkit of each platform, how the macOS shell is built and which macOS it
needs, what of git hosting GitDesk leaves out, and the oldest git it runs with.

## Decision

### The core and its shells

- **All logic lives in one Zig core with headless view models, reached through a small
  message-passing C ABI.** Every shell language can call C, so one core is shared by everything
  except the views. The shape of that ABI is [ADR 0232](0232-the-c-abi-and-the-header.md); what
  falls on which side of it is [ADR 0229](0229-what-is-the-cores-and-what-is-a-shells.md).
- **Each platform gets a thin shell in its native toolkit:** Swift with AppKit on macOS (not
  UIKit, Catalyst or SwiftUI), C# with WinUI 3 on Windows, Vala with GTK on Linux. A shell looks
  and behaves as an app of its system, which a toolkit shared across platforms does not give.
- **Issues come from git-native-issuez, a Zig library without a C ABI.** Only a core in Zig
  uses it without a wrapper, which is one reason the core is Zig.

### The macOS shell

- **The shell is the Swift package `shells/macos`: an AppKit app without a storyboard and
  without an Xcode project.** The app bundle is a folder with an `Info.plist` that the build
  writes; a project file is one no one reads, and nothing needs it.
- **It links the static library by its path and reads the generated header through a module
  map.** `CGitDesk` names `zig-out/include/gitdesk.h`, and the app is linked with
  `zig-out/lib/libgitdesk.a`; neither is checked in or copied. A copy of the header goes stale,
  since the header is generated from the machine, and a dynamic library has to be found at run
  time.
- **One file is the bridge.** `Bridge.swift` owns the `gd_core` and is the only caller of the
  `gd_` functions that send. The core's callbacks run on the core thread; the bridge hands each
  event or effect, in an object that owns it, to the main thread in the order it came, and of
  the `shown` events that wait it keeps only the newest, which is a complete snapshot. Views
  never meet the core's thread, and a burst of progress draws nothing nobody sees.
- **The app drives itself for a check.** With `GITDESK_UI_SCRIPT` set, the app clicks and types
  in its own process and writes its window as a PNG; the smoke test runs a session this way.
  XCUITest or an accessibility driver needs an Xcode project or the permission to control the
  computer. The script can't drive what another process draws, such as the folder picker.
- **The shell needs macOS 26 and is drawn with Liquid Glass, with no fallback.** It uses the
  AppKit API for glass as the SDK has it; API of macOS 27 is used behind `#available`. A fallback
  with `NSVisualEffectView` is a second look to keep and to test.
- **The deployment target is the system the shell is built on, and at least macOS 26.** The
  static core is built for the system it is built on, and a shell with an older target than its
  core links an object built for a newer system. `Package.swift` refuses to build on an older
  system, and the bundle's `LSMinimumSystemVersion` is the same system.

### Plain git

- **GitDesk is a client for plain git: no account, no sign-in, and nothing that needs the API,
  an account or a website URL of a hosting service.** The test for a feature is whether it
  works against any git remote with only git. An optional integration runs through the whole
  machine (a route for missing authentication on every remote operation, a sign-in step, an
  executor for an API) for one host; an interface over several hosts is the smallest part they
  share. So there are no pull requests, no list of an account's repositories, no publishing
  that creates a repository, and no page of a remote opened by guessing its URL.
- **Authentication is git's.** A remote that asks for credentials is answered by git's
  credential helper or SSH agent. No request, result, view model or saved state holds a secret,
  and the machine declares no error for authentication.
- **The executors are git, the file system and the clock**
  ([ADR 0228](0228-the-core-is-pure-and-executors-do-its-io.md)). There is no API client and no
  token storage.

### The oldest git

- **The oldest git GitDesk runs with is 2.36, the constant `oldest_git` of the app core.** The
  status reads `git worktree list --porcelain -z`, which git has from 2.36. Fallbacks for an
  older git are a second way through the status that no system a shell runs on needs: macOS 26
  has a newer git.
- **The start asks for git's version before anything else of git, and the app core compares.**
  The effect `Git.Version` reports the program and the three numbers of `git --version`; a
  version below the constant ends the start with the error `Git.TooOld`, which the core words.
  The number is a rule with a wording, so it is neither the executor's nor a shell's nor a
  setting, and without the check a user with an older git sees an app that opens nothing.
- **The check is of the start alone.** The program does not change while the app runs, so a
  status read later asks nothing more.

## Consequences

- To undo: another core language rewrites the core and `uim`; another toolkit rewrites that
  platform's shell. Supporting an older macOS means a second look without glass and a core built
  for an older target. A hosting integration adds an executor for an API, storage for a token,
  and authentication routes through the machine and every world of the simulation. An older git
  means a second way through each command of the status that needs a newer one.
- A feature that needs a hosting service is out, however small. What only a host's API knows of
  a repository, such as whether it is private or a fork, GitDesk doesn't show.
- An app built here runs on the system it is built on and newer.
- The window's PNG of the smoke test shows the shapes of glass views but not their material, so
  it is no proof of the look.
- A start costs one more git command, and the fake git of the simulation answers `Git.Version`,
  with "git is too old" as a state a session can start in
  ([ADR 0234](0234-the-simulation-and-what-a-world-implements.md)).
