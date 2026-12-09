---
name: uim-change
description: >-
  The rules for a change to the UI machine library, uim (~/repos/uim), or to dvui
  (~/repos/dvui), and for running uim's suite. Load before reading or changing either
  checkout, and before GitDesk's build.zig.zon takes a new commit of uim.
---

# A change to uim or to dvui

## The library

The UI machine library, uim, is a repository of its own, https://github.com/brodo/uim, checked
out at `~/repos/uim`, with its own docs and tests. GitDesk depends on one of its commits by URL
and hash in `build.zig.zon`, as the dependency `uim`.

- **Read first:** `docs/architecture.md` and `docs/ui-machine-format.md` in `~/repos/uim`.
- **Its suite** is run in `~/repos/uim` through GitDesk's slot script, in the background:
  `/Users/brodo/repos/GitDesk/tools/slot.sh test zig build test`. It is the one run the
  library has, and its simulations take four cores.
- **A change to it** is made in `~/repos/uim`, committed there, and tried against GitDesk
  before it is pushed: `zig build <step> --fork=/Users/brodo/repos/uim` in GitDesk builds with
  the checkout in place of the fetched commit, as `zig build test-fast --fork=…` does. Then it
  is pushed, at a milestone's end or when the user asks, and GitDesk's `build.zig.zon` takes
  the new commit: its URL, and the hash `zig fetch <url>` prints.
- **A step that changes it** runs the library's suite and GitDesk's checks with
  `--fork=/Users/brodo/repos/uim`.
- **The fingerprint** in uim's `build.zig.zon` stays as it is: it names the package.
- **Its issues** are GitDesk's issues of `git issue`, with the label `uim`.
- **It is a general-purpose library.** It holds no git or GitDesk names. Never remove or narrow
  a feature because GitDesk's machine doesn't use it. Don't change it to make GitDesk's code
  easier: where the library gets in the way, record it as an issue with the label `friction`.
- **What an ADR relies on is spiked** on a small test machine in uim's `test/` where it is
  unproven (a compile-time technique, a library's behaviour): stop and report if it fails.
- **Its map** is drawn by `zam`, and a cycle within a file is one
  [uim's docs/architecture.md](https://github.com/brodo/uim/blob/main/docs/architecture.md),
  section 1, names:

```bash
zam ~/repos/uim --only src -o zig-out/map/uim.html --tangle-report=zig-out/map/uim-tangles.html
```

## dvui

The shell of Windows and Linux is drawn with [dvui](https://github.com/david-vanderson/dvui)
([ADR 0290](../../../docs/adr/0290-the-windows-and-the-linux-shell-are-one-shell-on-dvui.md)),
checked out at `~/repos/dvui`. What it lacks may be built there: a change is committed in the
checkout, tried against GitDesk, and offered to dvui as a pull request, which is opened only
when the user asks.
