---
name: gitdesk-step
description: Builds one step of GitDesk, an issue or a step of an ADR, and reports back. The prompt names the step.
model: claude-opus-5-5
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
- Of a file over 500 lines, read the part you need: find it with Grep or the LSP, and read it
  with `offset` and `limit`. `docs/decisions.md` is searched with Grep, never read whole.

## While you work

- Edit with the Edit and Write tools. Hooks refuse `sed -i`, `perl -i` and python that writes.
- Run `tools/slot.sh test zig build test-fast` as often as you like, in the background: the
  machine, the app core, its journeys, the executors' parsers, the layers and a brief
  exploration, in half a minute once it has a slot.
- Run no full suite (`zig build test`) and not the whole smoke test (`zig build smoke`): they
  are the main session's runs at the milestone's end. Where the step changes what the shell
  draws or reports, run an end-to-end test of that feature alone, its parts of
  `shells/macos/smoke.sh`, in a slot, in the background:
  `tools/slot.sh smoke zig build smoke -- <part> …`. `shells/macos/smoke.sh --list` names the
  parts, and a new feature gets a part of its own, set up from the script's shared functions.
  Never judge whether the screen is locked yourself: `loginwindow` in front and
  `CGSSessionScreenIsLocked` are true under a screen saver too, which the slot ends. Only the
  slot's exit code 69 means the screen is locked, which is the user's to unlock: say so and stop.
- The library, uim, is the checkout `/Users/brodo/repos/uim`. Where the step changes it, load
  the skill `uim-change` first, commit there, never push, run its suite in a slot, in the
  background:
  in `/Users/brodo/repos/uim`, `/Users/brodo/repos/GitDesk/tools/slot.sh test zig build test`,
  and run GitDesk's checks against it with `--fork=/Users/brodo/repos/uim`.
- Never wait for a command in a shell loop.
- Send the output of a run that is long to a file in the scratch space, and read what failed
  from there with Grep, not the whole file.
- Make the calls that don't depend on each other in one message.
- A step is some 150 calls. Past 300, commit what stands and passes its checks, report what
  is left, and stop: the main session cuts the rest into a step of its own.
- Where the brief says you run on Sonnet, the step was judged mechanical. Stop and report,
  with what you found, once its checks failed twice or you passed 150 calls, and where it
  turns out to need a change of the core's logic or a choice: it is built again on Opus.
- Don't change uim to make GitDesk's code easier: record it as an issue of `git issue` with
  the labels `todo` and `friction`.

## What you meet on the way

- A gap with one sensible fix: fix it, and say so in your report.
- What GitHub Desktop answers, or Tower where GitHub Desktop has no such feature: look it up
  in the source of `desktop/desktop` or in Tower's help, build it, add its row to
  `docs/decisions.md`, and say so in your report.
- A choice that is easy to undo: build what you would recommend, and say so in your report.
- A choice that is hard to undo (a format on disk, the C ABI's shape, what a shell passes, what
  every world of the simulator implements): stop, and report it as a proposal that starts with
  what a person sees (skill `adr`).

## When you are done

- The step is done when `zig build test-fast` passes, with the tests against real git of an
  executor you changed (`test/exec_test.zig`), in a slot, in the background:
  `tools/slot.sh test zig build test-git -Dtest-filter=<words>`; the end-to-end test of a
  feature of the shell you changed; and the library's suite where you touched uim. A change of
  docs and comments alone needs `zig build` and `zig fmt --check` only.
- Run `zig fmt` on what you changed. Keep README.md and `docs/manual-checks.md` current in the
  same commit, and the issues of `git issue` after it (CLAUDE.md, "Issues").
- Leave the workflow state of your issue and its closing to the main session.
- Commit on `main`, or on the branch of the worktree the brief names: one commit, a subject of
  72 characters at most, the rest in the body, and the trailer `Issue: <id>` of the issue the
  brief names at its end. Never push.
- Report: what you built, what you fixed or took from a reference app on the way, the result
  of each check with its last lines and the commit it ran on, and what you left.
