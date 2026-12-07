# The Windows and the Linux shell are one shell, drawn with dvui

Supersedes, of [ADR 0227](0227-gitdesk-is-a-zig-core-behind-a-c-abi-with-a-native-shell-per-platform.md),
the toolkit of Windows and of Linux.

## What a person sees

**What happens now.** GitDesk runs on macOS alone, as an AppKit app. On Windows and on Linux
there is no app. What is decided for them is a shell each in the system's own toolkit: C# with
WinUI 3 on Windows, Vala with GTK on Linux, each looking and behaving as an app of its system.

**What GitHub Desktop and Tower do.** GitHub Desktop is one Electron app: the same window, drawn
by the same code, on macOS and on Windows, with a title bar and menus of its own on Windows
(`app/src/ui/window/` in `desktop/desktop`). It ships none for Linux. Tower is an app of its own
on macOS and on Windows, and has none for Linux.

**What is recommended.** On Windows and on Linux GitDesk is one app drawn with
[dvui](https://github.com/david-vanderson/dvui), a GUI toolkit in Zig that draws its own
controls. A person there sees the same window on both systems: the same views, lists, dialogs
and menus the macOS app has, with dvui's controls and not the system's. What follows the system:

- the light or the dark appearance, which the window takes from the system;
- the keyboard shortcuts, Ctrl where macOS has Cmd, and each system's own for quit, settings
  and close;
- the dialog to pick a file or a folder, which is the system's;
- the screen reader, through AccessKit, as far as dvui hands its controls to it.

What a person on Windows or on Linux does not get: controls that look like the system's, a menu
bar in GNOME's or Windows 11's style, and text that is not written left to right. dvui draws
one glyph per code point from left to right, so a commit message or a file name in Arabic or
Hebrew, an emoji of several code points and a letter with a combining mark are drawn wrong.
The macOS app stays as it is, in AppKit.

**Why.** Two shells in two more languages (C#, Vala) and two more toolkits are each as much
work as the macOS shell, each with a conventions doc, a smoke test and a build of its own. One
shell in Zig is one such work for both systems, is built by `zig build` beside the core, runs
on macOS too, where it is developed and its smoke test runs beside the AppKit shell's, and
draws the same on every system, so a snapshot taken on one holds for the other.

**What it costs to undo.** A shell is thin: it draws views and reports. Replacing the dvui
shell on one system with a shell in that system's toolkit rewrites that shell alone, and
nothing of the core, the machine or the C ABI. The dvui shell stays for the other system.

## Decision

- **One shell, `shells/dvui`, in Zig, is GitDesk's shell on Windows and on Linux.** It is built
  for macOS too, for development and for its checks; the app that ships on macOS is the AppKit
  shell.
- **It reaches the core through the C ABI, as every shell does:** `gitdesk.h` and the static
  library, not the core's Zig modules. What is the core's and what is a shell's
  ([ADR 0229](0229-what-is-the-cores-and-what-is-a-shells.md)) holds for it unchanged, and
  the layers' rules keep it from importing `src/`.
- **Its backend is SDL3 on both systems.** SDL3 has dvui's IME and AccessKit on Windows and on
  Linux, and X11 and Wayland behind one backend.
- **dvui is a dependency of `build.zig.zon` by URL and hash, of one commit, and lazy,** so a
  build of the core or of the macOS shell does not fetch it. dvui's `main` needs Zig 0.17.0 and
  has no release for it.
- **What dvui lacks may be built in dvui.** It is checked out at `~/repos/dvui`; a change to it
  is made there, tried against GitDesk, and offered to dvui as a pull request. Until it is
  merged, GitDesk depends on the commit that has it.
- **Its conventions are one doc, `docs/ux/dvui-conventions.md`,** for both systems: what dvui's
  controls are used for which view, and what differs by system (shortcuts, the order of a
  dialog's buttons, where the settings and quit are). It rests on GNOME's and Windows' guidelines
  where they speak of behaviour, not of look.
- **It drives itself for a check as the macOS shell does:** a script of clicks and keys in its
  own process, and its window written as a PNG. `zig build shell-report` counts for it what it
  counts for the macOS shell.
- **A machine's window is an OS window.** `Repository`, the settings and About are windows of
  their own, as on macOS.

## What is tried first

What this relies on of dvui and of the compiler is tried in a spike, on macOS and on Linux,
before anything else of the shell is built. It shows that

- dvui's `main` builds with Zig 0.17.1 and SDL3 as a lazy dependency;
- it draws one view of the core through the C ABI and sends an action;
- two OS windows are open at once on one core, which dvui's docs do not state;
- a list of ten thousand rows scrolls drawing only the rows in view;
- a script clicks a control and the window is written as a PNG without a display server's help;
- `-Daccesskit` builds, and VoiceOver or Orca reads a button and a list row.

A point that fails is put to the user before anything else is built.

## Consequences

- To undo: a shell in a system's own toolkit for one system replaces the dvui shell there and
  rewrites that shell alone. Nothing in the core, the machine, the C ABI or the settings a shell
  passes changes with this decision, in either direction.
- The app on Windows and on Linux does not look like an app of its system. The rule "a shell
  follows its platform's conventions" holds there for behaviour, and for look only where dvui
  gives a choice.
- Text that is not left to right, grapheme clusters and combining marks are drawn wrong until
  dvui shapes text. It is a gap, and a limit only if the user accepts it: GitHub Desktop does
  not have it.
- Accessibility is what dvui hands to AccessKit: trees, drop-downs and split panes in part,
  no scrolling by the screen reader.
- The repository gets no further language and no further toolchain: no C#, no Vala, no .NET
  SDK, no GTK bindings. The dvui shell is built and checked on the Mac the core is built on.
- GitDesk follows dvui's `main` until dvui has a release for the Zig the repository uses; a Zig
  update waits for dvui as it waits for uim's other dependencies.
- The terminal shell (libvaxis) is not touched by this.

## Considered options

- **WinUI 3 in C# and GTK in Vala,** as ADR 0227 has it. An app of its system on each, at the
  cost of two more shells in two more languages, neither of which builds or is checked on the
  machine the core is developed on.
- **GTK on both.** One shell, and native on Linux alone; a GTK app on Windows is foreign there
  and brings its runtime.
- **dvui on Linux, WinUI 3 on Windows,** or the reverse. Halves the gain: still two shells.
- **dvui on macOS too.** The AppKit shell exists and is the app of its system; nothing is won.
- **The dvui shell imports the core's Zig modules.** Shorter than a C ABI, and it makes one
  shell that the header does not hold: what the ABI lacks would show only in the other shells.
- **dvui's DX11 backend on Windows.** A second backend to check, for nothing SDL3 lacks.
