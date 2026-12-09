# GitDesk

A native Git client: one Zig core behind a C ABI, with a thin native shell per platform.
[README.md](README.md) says what exists; the issues of `git issue` list what is left (below).

## Layout

- `src/machine.zig`, `src/types.zig`: GitDesk's machine and its types, by role in `src/types/`
- `src/machine/`: the machine's conditions, and its views and operations by area
- `src/app.zig`, `src/app/`: the pure app core
- `src/exec/`: executors, which run the `git` command line
- `src/syntax/`: the tokeniser of TextMate grammars, on Oniguruma, which the executors alone import
- `src/core.zig`: the core as a library, exporting `gd_*`
- `askpass/`: the askpass helper, the program git and ssh start to ask the person
- `third_party/`: copies of what the executors depend on, each change to one in an ADR
- `shells/macos/`: the Swift and AppKit shell
- `test/`: journeys, the simulation, and tests against real git
- `tools/`: the slots, the layers' rules, the replay, the planted faults, the rented server,
  the grammars' converter
- `bench/`: what the view models cost; `results/`: the runs of the planted faults
- `docs/adr/`: decisions, numbered `NNNN-slug.md`
- `.github/workflows/`: the jobs of CI: `zig build test-sim-daily` each day, `zig build test`
  and the smoke test on each push to `main`; `.github/actions/`: the step they share, which
  keeps Zig's packages between runs

## The library

The UI machine library, uim, is a repository of its own, https://github.com/brodo/uim, checked
out at `~/repos/uim`, with its own docs and tests. GitDesk depends on one of its commits by URL
and hash in `build.zig.zon`, as the dependency `uim`.

- **Its suite** is run in `~/repos/uim` through GitDesk's slot script:
  `/Users/brodo/repos/GitDesk/tools/slot.sh test zig build test`.
- **A change to it** is made in `~/repos/uim`, committed there, and tried against GitDesk
  before it is pushed: `zig build <step> --fork=/Users/brodo/repos/uim` in GitDesk builds with
  the checkout in place of the fetched commit, as `zig build test-fast --fork=…` does. Then it
  is pushed, at a milestone's end or when the user asks (below), and GitDesk's `build.zig.zon`
  takes the new commit: its URL, and the hash `zig fetch <url>` prints.
- **The fingerprint** in uim's `build.zig.zon` stays as it is: it names the package.
- **Its issues** are GitDesk's issues of `git issue`, with the label `uim` (below).

## dvui

The shell of Windows and Linux is drawn with [dvui](https://github.com/david-vanderson/dvui)
([ADR 0290](docs/adr/0290-the-windows-and-the-linux-shell-are-one-shell-on-dvui.md)), checked
out at `~/repos/dvui`. What it lacks may be built there: a change is committed in the checkout,
tried against GitDesk, and offered to dvui as a pull request, which is opened only when the
user asks.

## Issues

What is to be done and the gaps that are known are issues of `git issue`
([git-native-issuez](https://github.com/EuroZig/git-native-issuez)), kept in the repository
under `refs/issues/`. There is no TODO.md and no list of gaps in `docs/`.

The skill `git-issue` holds the commands and the form of a title and a description. Load it
before you read, create or change an issue.

- **An issue has `todo` or `gap`, and the label of its area:** `core`, `executors`,
  `macos-shell`, `tui`, `uim`, `tests`. A todo may have one more: `fix` for what is broken,
  `decided` for an ADR that is decided and not built, `worked-out` for a proposal worked out
  and built as recommended, `conventions` for the macOS shell against its conventions,
  `friction` for where the library got in the way. An issue that waits for a choice of the
  user has `needs-decision`, until the choice is made.
- **A todo is in a milestone, and the open milestones are done in this order:** The full
  runs in CI, Missing features, Loose ends, UI tweaks, Linux, Terminal, Windows. A milestone's
  name holds no number: a new one is put in its place in this line. A gap has none.
- **A milestone starts with its decisions:** the main session puts the issues of it that have
  `needs-decision` to the user, all at once, before its first step.
- **A milestone ends with a pass over the open gaps,** before its runs of CI: each becomes a
  todo, is put to the user as a limit, or stays, with the reason in a comment where it is not
  plain.
- **Its relations name the ADRs it rests on,** by their path, and `conflict` where it can't be
  built as one stands.
- **An issue says where its work stands,** in its workflow state: the main session sets
  `in-progress` when it starts on it or hands it to a sub-agent, and `review` when what was
  built waits for the user, with a comment that says what the user is to look at. A session
  that starts lists the issues in `review`, each with that comment.
- **An issue that is done is closed after its commit,** with the commit that fixes it, and
  its workflow state cleared. A gap that is accepted moves to `docs/limits.md` and is closed
  as `wontfix`.
- Never `git issue push` or `git issue sync` unless asked.

## Read before working

- On the library: `docs/architecture.md` and `docs/ui-machine-format.md` in `~/repos/uim`
- On GitDesk's core: `src/machine.zig`, `src/types.zig`, and `docs/architecture.md`, which is
  short and names the file of each area. Read the file of the area you touch, not all of them:
  - the steps of an operation and the app core: `docs/architecture-message-cycle.md`,
    `docs/architecture-operations.md`, `docs/architecture-state.md`
  - `src/exec/`: `docs/architecture-executors.md`
  - `src/core.zig` and the C ABI: `docs/architecture-core-abi.md`
  - `test/`: `docs/architecture-testing.md`, and for the simulation
    `docs/architecture-simulation.md`
- On a shell: uim's `docs/architecture.md` section 6 (events and the C ABI),
  `docs/architecture-macos-shell.md`, and `zig-out/include/gitdesk.h` after `zig build`
- A brief for a sub-agent names the files of its area
- On an ADR to implement: the whole ADR, including "Considered options", which are refused

## Commands

Zig 0.17.1. A step is done when its checks pass on this Mac, and a milestone when the runs of
CI for its commit of `main` do.

**A step** runs `zig build test-fast`: the tests of the machine, the app core, its journeys,
the layers, the executors' parsers and a brief exploration in half a minute, with no slot and
no git. It runs no full suite and not the whole smoke test. Beside it:

- a step that changes an executor runs the tests against real git of what it changed
  (`test/exec_test.zig`), those whose names hold the words of the filter, in a slot:
  `tools/slot.sh test zig build test-git -Dtest-filter=<words>`;
- a step that changes what the shell draws or reports runs an end-to-end test of that feature
  alone: `tools/slot.sh smoke zig build smoke -- <part> …`, the parts of
  `shells/macos/smoke.sh` that drive it, not the whole script. `shells/macos/smoke.sh --list`
  names the parts ([docs/architecture-testing.md](docs/architecture-testing.md)), and a new
  feature gets a part of its own. It runs in the session of the second user, `gitdesk-smoke`,
  logged in by fast user switching, and takes no focus; where that user has no session or its
  runner is not installed it fails at once and says what the user is to do (`zig build
  smoke-runner` stages the runner and prints the command that installs it). `-Dsmoke-display`
  runs it on this display instead, for a person who asks for it and for CI;
- a step that changes uim runs the library's suite in `~/repos/uim`, the one run the library
  has, and GitDesk's checks with `--fork=/Users/brodo/repos/uim` (above).

**A milestone** ends on the runs of CI, all green, for the commit of `main` with every step of
it merged. The main session pushes `main` unasked, after uim's `main` where the milestone
changed uim, and the push starts GitDesk's "Full suite" (`zig build test`, some 90 minutes) and
"Smoke test" (every part, some 40), and uim's "Suite" (some 10). `gh run list --commit <sha>`
names them; each is watched in the background with `gtimeout 3h gh run watch <id> --exit-status`,
never in a shell loop or on a schedule, and read with `gh run view <id>`, whose summary names
the seeds or the parts that failed; a failing run's artifact is downloaded into the scratch
space with `gh run download <id>`. A run that GitHub cancels because no runner took the job
("The job was not acquired by Runner") is no failure of the code: it is rerun with
`gh run rerun <id>`. What the runs find is fixed before the milestone is marked complete.
`zig build test` and `zig build smoke` stay for a person to run on a Mac.

`zig build header` writes `gitdesk.h`; `zig build run` builds the core and the macOS shell and
runs the app; `zig build install-app` builds it as it ships and installs it as
`~/Applications/GitDesk.app`; `shells/macos/smoke.sh` is the shell's smoke test. Run `zig fmt` on what you
changed. There is no lint step. Keep lines within 120 characters, and put `comptime` and
`Allocator` parameters first.

`zig build shell-report` prints the views the macOS shell doesn't draw and the actions it
doesn't send; it fails nothing.

`zig build notices` writes the grammars' section of `THIRD_PARTY_NOTICES.md`, which
`zig build test-fast` checks; it is run after a change to the grammars that are shipped.
`zig build syntax-reference -Dvscode-textmate` writes the tokens of `test/syntax/` the tokeniser
is compared with, by `vscode-textmate` in node; it is run after a change to a sample there.

`zam` draws the map of what depends on what, and reports the tangles, for the core and for the
library. A change that adds a file or moves a declaration between files runs it: no tangle
between files is accepted, and a cycle within a file is one its area's doc names
([docs/architecture-executors.md](docs/architecture-executors.md),
[uim's docs/architecture.md](https://github.com/brodo/uim/blob/main/docs/architecture.md),
section 1).

```bash
mkdir -p zig-out/map
```

```bash
zam . --only src -o zig-out/map/core.html --tangle-report=zig-out/map/core-tangles.html
```

```bash
zam ~/repos/uim --only src -o zig-out/map/uim.html --tangle-report=zig-out/map/uim-tangles.html
```

The hooks of `.claude/settings.json` hold some of this: a suite or the smoke test outside a
slot or in a slot of the other kind, a run that holds a simulation while the machine is on
battery, which waits for the charger, an edit by `sed`, `perl`, `ruby`, `awk` or python, and a
shell loop that waits are refused, and a line over 120 characters that can be broken is named
after an edit.
`.claude/hooks/guard-bash.test.sh` holds what the first hook refuses and lets through, and is run
after a change to it.

## Rules

- **Work on `main`.** It is the only branch that lasts. Two steps that touch different parts
  may each be built on a short-lived branch in a worktree of its own: each is rebased onto
  `main`, checked again there, fast-forwarded into `main` one at a time, and deleted with its
  worktree. Only one of them runs parts of the smoke test at a time, and at most two run the
  tests against git or uim's suite at once: uim's simulations take four cores. `tools/slot.sh`
  holds that for every worktree: a suite and the smoke test are run through it, by the main
  session and by every sub-agent, and wait there for a slot (below).
- **What can be built side by side is started unasked.** When the main session hands a step
  to a sub-agent, it starts the other issues of the milestone that nothing blocks, that wait
  for no decision and that touch different parts, each in a worktree of its own, and names
  them to the user.
- **Commit when a step is done and its checks above pass**, without waiting to be asked. One
  commit per step, and per step of an ADR that has steps. A commit of docs and
  comments alone needs no test run: `zig build` and `zig fmt --check` where it touches a code
  file. Its subject is 72 characters at most and says what changed; what else there is to say
  is its body. Push only at a milestone's end (above) or when asked, and no branch for the runs
  of CI. A push cancels the runs in progress on `main`: one that isn't a milestone's end waits
  for a run whose result is wanted, unless the user says otherwise.
- **A session that starts runs `git worktree list`** and tells the user of a worktree whose
  branch is in `main`, or that no agent works in.
- **`uim` is a general-purpose library.** It holds no git or GitDesk names. Never remove or
  narrow a feature because GitDesk's machine doesn't use it. Don't change uim to make
  GitDesk's code easier: where the library gets in the way, record it as an issue with the
  label `friction`.
- **The core is pure.** All IO goes through injected executors. The core reads nothing from its
  process (no environment, no libc globals): the shell passes in what it needs through its
  settings.
- **A shell only draws views and reports what the user does.** Logic, wording and validation
  belong in the core.
- **A shell follows its platform's conventions.** A change to how the macOS shell looks or is
  laid out is checked against [docs/ux/macos-conventions.md](docs/ux/macos-conventions.md)
  before it is built: the section of its component, which is written first, from Apple's
  Human Interface Guidelines, where the doc has none. Where they leave a choice, it is a
  proposal. The window's snapshots of the parts of the smoke test it runs are looked at before
  such a change is merged. They are shown to the user first where the layout or the look
  changes: a new view, a new component, a control that moves. A change of wording, or a control
  added to a dialog that exists, is merged once its checks pass, and named to the user in a line.
- **No strings where an enum or an id fits.**
- **Docs describe the present.** No history, no "no longer", no comparison with what was
  dropped, in docs, READMEs and code comments. A decision goes in an ADR, and the doc links it.
  When a decision changes, write a new ADR, give the older one the line "Superseded by
  [ADR NNNN](…)" under its title and nothing else, and bring the docs in line.
- **Keep README.md and the issues current** with the change: README.md in its commit, and
  after it the issue of what is done closed and an issue made for what you found and left. A
  todo is for what is to be done; a gap that is known and no task is an issue with the label
  `gap`, what only a person can check goes in
  [docs/manual-checks.md](docs/manual-checks.md), a finding that needs a
  choice that is hard to undo is a proposal in `docs/adr/proposed/`, and a sentence on what was
  built belongs in the docs.
- **`docs/limits.md` holds the limits the user accepted,** and nothing else goes there. A limit
  is put to the user, who accepts it where GitHub Desktop has it too.

## Decisions

- **A finding is sorted before anything is put to the user,** into one of three:
  1. *A gap with one sensible fix:* the machine offers what can't work, a model lacks what its
     view draws. It is fixed in the step that found it and named in that commit.
  2. *What a reference app answers.* GitDesk does what GitHub Desktop does, and what Tower
     does where GitHub Desktop has no such feature. It is looked up, not remembered: in the
     source of `desktop/desktop`, in Tower's help. It is built, with a row in
     [docs/decisions.md](docs/decisions.md).
  3. *A choice:* the two differ where GitHub Desktop has none of it, GitDesk would do
     otherwise than they do, or it is hard to undo.
- **A choice that is easy to undo is built as recommended** and named in its commit. It has no
  ADR and no proposal.
- **A choice that is hard to undo is proposed and waits:** a file in `docs/adr/proposed/`,
  named by its slug, with no number. When the user accepts it, it gets the next number and
  moves to `docs/adr/`.
- **A proposal starts with what a person sees,** in the words of the app's screen and with no
  name of the code: what happens now, what GitHub Desktop and Tower do there, what is
  recommended and why, and what it costs to undo. The machine's and the types' names come
  after that. A proposal that can't be said so is a gap of the first kind.
- **A session that starts puts the proposals that wait to the user first,** the oldest first,
  before it proposes another.
- **[docs/adr/index.md](docs/adr/index.md) says what each ADR from 0001 to 0226 said,** for a
  commit message or a comment that names one. The numbers go on from the highest in `docs/adr/`.
- **An ADR says what it costs to undo,** as the first of its consequences: "To undo: …". One
  that changes the format of a log, the settings a shell passes or what every
  world of the simulator implements is hard to undo. Such a proposal is put to the user by
  itself, and is built only after the user has read it and said yes to it.
- **What an ADR relies on is tried before it is decided,** where that is what git or the
  compiler does: a test against git, or a spike on a small machine in uim's `test/`. The ADR
  links the test.
- **A decision found while building is a new ADR.** An ADR is edited where a fact in it was
  wrong; a choice it did not make, or one that changes, is sorted as above. A sub-agent
  reports what it fixed and what it took from a reference app, and stops on a choice that is
  hard to undo.
- **An ADR does not say whether it is built.** An issue with the label `decided` names each ADR
  that is decided and not built.

## How to work here

- Edit files with the Edit and Write tools, not with `python3` or `sed` scripts in the shell.
  Read with Read, and find symbols with the LSP (zls) or Grep, not `sed -n`.
- Look up a Zig standard library signature with `zigdoc` before using it; 0.17 differs from
  what you remember.
- For an ADR or an issue of some size, keep the main session as the orchestrator: hand
  the implementation to the sub-agent `gitdesk-step` (`.claude/agents/gitdesk-step.md`), which
  carries the rules a brief would repeat, with the ADR or the issue as its brief, then check
  its diff. Run `zig build test-fast` and `zig fmt --check` on what it changed, and again after
  a rebase onto a `main` that moved; the full suite and the whole smoke test are the runs of CI
  at the milestone's end.
- A sub-agent runs on Opus 5.5 (`model: "opus"` in the Agent call), whatever the main session
  runs on.
- If something an ADR relies on is unproven (a compile-time technique, a library's behaviour),
  spike it on a small test machine in uim's `test/` first, and stop and report if it fails.
- Never wait for a command in a shell loop (`until … do sleep`, `while pgrep …`): a loop that
  waits for a line that is never printed, or matches its own command line, runs for hours. Run
  a command that takes long in the background and wait for its notification, or in the
  foreground with a timeout.
- Run a suite, the smoke test and an end-to-end test of one feature in a slot, never bare:
  `tools/slot.sh test zig build test-git -Dtest-filter=<words>`, in `~/repos/uim`
  `/Users/brodo/repos/GitDesk/tools/slot.sh test zig build test`, and
  `tools/slot.sh smoke …` for what drives the app, such as
  `tools/slot.sh smoke zig build smoke -- split`, which runs it in the second user's session.
  The script waits where no slot is free, so run it in the background and wait for its
  notification. A smoke test that fails at once, saying the second user has no session or its
  runner is not installed (`zig build` names the status, 67 or 78), waits for the user: say so
  and stop; don't run it on the display instead unasked. For a run on this display,
  `-Dsmoke-display`, the slot wakes the display, ends a screen saver and keeps the display
  awake. Never judge whether the screen is locked yourself: `loginwindow` in front and
  `CGSSessionScreenIsLocked` are true under a screen saver too. Run the command through the
  slot: only its exit code 69 means the screen is locked, which is the user's to unlock: say so
  and wait.
- Commands the user runs are for nushell: `;` between commands, not `&&`.
