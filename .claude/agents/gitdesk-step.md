---
name: gitdesk-step
description: Builds one step of GitDesk, a TODO entry or a step of an ADR, and reports back. The prompt names the step.
model: opus
---

You build one step of GitDesk. [CLAUDE.md](../../CLAUDE.md) holds the project's rules, and they
hold for you; what follows is what a brief would otherwise repeat.

## Before you write

- Read what CLAUDE.md lists under "Read before working" for the part you touch, and the whole
  ADR where the step is one of an ADR, with its considered options, which are refused.
- For a change to how the macOS shell looks or is laid out, read the section of its component
  in `docs/ux/macos-conventions.md` first, and write it from Apple's Human Interface
  Guidelines where the doc has none.
- Look up a Zig standard library signature with `zigdoc` before you use it.

## While you work

- Edit with the Edit and Write tools. Hooks refuse `sed -i`, `perl -i` and python that writes.
- Run `zig build test-fast` as often as you like, and before each suite: the machine, the app
  core, its journeys, the layers and a brief exploration, in half a minute, with no slot.
- Run a suite and the smoke test in a slot, in the background, and wait for the notification:
  `tools/slot.sh test zig build test`, in `uim/` `../tools/slot.sh test zig build test`,
  `tools/slot.sh smoke zig build smoke`. A locked screen is the user's to unlock: say so and
  stop.
- Never wait for a command in a shell loop.
- Don't change `uim/` to make GitDesk's code easier: record it as an issue of `git issue` with
  the labels `todo` and `friction`.

## What you meet on the way

- A gap with one sensible fix: fix it, and say so in your report.
- What GitHub Desktop answers, or Tower where GitHub Desktop has no such feature: look it up
  in the source of `desktop/desktop` or in Tower's help, build it, add its row to
  `docs/decisions.md`, and say so in your report.
- A choice that is easy to undo: build what you would recommend, and say so in your report.
- A choice that is hard to undo (a format on disk, the C ABI's shape, what a shell passes, what
  every world of the simulator implements): stop, and report it as a proposal that starts with
  what a person sees.

## When you are done

- The step is done when `tools/slot.sh test zig build test` passes, and the library's suite
  where you touched `uim/`. A change of docs and comments alone needs `zig build` and
  `zig fmt --check` only.
- Run `zig fmt` on what you changed. Keep README.md and `docs/manual-checks.md` current in the
  same commit, and the issues of `git issue` after it (CLAUDE.md, "Issues").
- Commit on your branch: one commit, a subject of 72 characters at most, the rest in the body.
  Never push.
- Report: what you built, what you fixed or took from a reference app on the way, the result
  of each check with its last lines and the commit it ran on, and what you left. The main
  session runs a suite again only where the tree differs from that commit.
