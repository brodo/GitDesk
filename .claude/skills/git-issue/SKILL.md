---
name: git-issue
description: >-
  Work with GitDesk's issues of `git issue` (git-native-issuez), kept under refs/issues/. Use
  to find what is to be done or a known gap, to create an issue for a finding, to set where an
  issue's work stands, to relate issues (sub-issue, blocker, Relations), to put one in a
  milestone, and to close one after its commit. TRIGGER whenever a step starts, is handed to a
  sub-agent, waits for the user or is committed, and whenever a finding is left for later.
---

# The issues of `git issue`

What is to be done and the gaps that are known are issues of `git issue`, kept in the
repository under `refs/issues/`, and the milestones under `refs/milestones/`. There is no
TODO.md and no list of gaps in `docs/`. [CLAUDE.md](../../../CLAUDE.md) holds the rules; this
is how they are carried out.

An issue is named by its id or a unique prefix of it, as `git issue ls` prints it. A command
writes a commit to the issue's ref and touches neither the working tree nor the branch, so it
needs no commit of `main`. `git issue <command> -h` prints a command's options; `--help`
opens a pager, which fails here.

**Never `git issue push` or `git issue sync` unless the user asks.** Never `purge`.

## Find

| What | Command |
|---|---|
| what is to be done | `git issue ls -l todo` |
| the gaps that are known | `git issue ls -l gap` |
| one area, with labels and milestone | `git issue ls -l todo -f full`, then read the area's label |
| what is being built | `git issue ls --workflow in-progress` |
| what waits for the user | `git issue ls --workflow review` |
| sub-issues, progress, what blocks what | `git issue tree`, `git issue tree <id>` |
| one issue, with its updates | `git issue show <id>` (`--raw` for the text as written) |
| an issue by its words | `git issue search -i "<text>"` (add `-s open`: it searches closed ones too) |
| the milestones, in their order | `git issue milestone ls` |
| a milestone's issues | `git issue milestone show "<name>"` |
| issues with a broken parent or blocker | `git issue ls --problems` |

`ls` filters by one label, the last `-l` given; for two labels use `--json` and filter. A
milestone is named by its
exact name, such as `"13 Dependencies and the diff"`, or by a prefix of its id, not by its
number alone.

Search before you create: a finding may have its issue already, as a todo or as a gap.

## Create

```bash
git issue create -l todo -l core --milestone-id "<milestone>" \
  -m "<what is there>" \
  -m "What lacks: <what is to be built>" \
  -m "Relations:
- impacts: <id> <title>: <why>
- docs/adr/NNNN-slug.md: the ADR it rests on" \
  "<title>"
```

- **The title says what will hold once it is done,** as a sentence in the present: "The diff
  has a mode that compares by words". For a gap it says what falls short: "A sync of the
  issues after a fetch or a push gives up after ten minutes".
- **The description says what is there, and what lacks,** in that order. Each `-m` is a
  paragraph.
- **Labels:** `todo` or `gap`, and the label of its area: `core`, `executors`, `macos-shell`,
  `tui`, `uim`, `tests`. A todo may have one more:

  | Label | For |
  |---|---|
  | `fix` | what is broken |
  | `decided` | an ADR that is decided and not built; the issue names the ADR |
  | `worked-out` | a proposal worked out and built as recommended |
  | `conventions` | the macOS shell against its conventions |
  | `friction` | where the library got in the way (with `uim`) |

- **A todo is in a milestone:** `--milestone-id "<name>"`, the one it belongs to. A sub-issue
  has its parent's, with `--parent <id>` alone. A gap has none.
- **Sort the finding first** (CLAUDE.md, "Decisions"). A gap with one sensible fix is fixed in
  the step that found it and gets no issue. What only a person can check goes in
  `docs/manual-checks.md`, and a choice that is hard to undo is a proposal in
  `docs/adr/proposed/`.

## Relate

- **"a is a sub-issue of b":** `--parent <b>` on a, at `create` or with `git issue edit <a>`,
  for a part of b that is done by itself. `--no-parent` clears it.
- **"a blocks b":** `git issue edit <b> --blocked-by <a>`, where b can't be built before a.
  `--unblock <a>` removes it.
- **The description ends with its relations,** a list under "Relations:", each line with the
  reason after a colon:
  - `impacts: <id> <title>` and `impacted by: <id> <title>`, where one changes what the other
    has to do in either order. Write it on both issues.
  - the ADRs it rests on, by their path, and `conflict` where it can't be built as one stands
  - the gaps it touches, by id and title
  - `needs a decision`
  - its parent and its blockers, which are fields too, with the reason

To change a description, read it with `git issue show <id> --raw` and write the whole of it
again: `git issue edit <id> --description "<paragraph>" --description "<paragraph>" …`
replaces it.

## Where the work stands

| When | Command |
|---|---|
| the main session starts on it, or hands it to a sub-agent | `git issue edit <id> --workflow in-progress` |
| what was built waits for the user, as a shell change's snapshots do | `git issue edit <id> --workflow review` |
| the user sends it back | `git issue edit <id> --workflow in-progress` |
| it is closed | `git issue edit <id> --no-workflow` |

The main session sets the state. A sub-agent leaves it, and reports.

## Close

After the commit of what was built, never before:

```bash
git issue state <id> --close --fixed-by <sha>
```

```bash
git issue edit <id> --no-workflow
```

- `<sha>` is the commit on `main`, after a branch was rebased and fast-forwarded: a rebase
  changes it.
- Closing leaves the workflow state as it was, so the second command follows the first: only
  what waits is in `review`.
- An issue with open sub-issues stays open. One whose step built a part gets a comment,
  `git issue comment <id> -m "<what is built, in <sha>; what is left>"`, or its description
  rewritten to what lacks now.
- **A gap the user accepted** moves to `docs/limits.md`, in a commit, and is closed with
  `git issue state <id> --close --reason wontfix`. Only the user accepts a limit.
- A duplicate: `--close --reason duplicate`, with `-c "<the id of the other>"`.
- **A milestone is complete** when the full runs of CLAUDE.md pass and all its issues are
  closed: `git issue milestone complete "<name>"`.

## After a step

1. Close the issue of what is done, and clear its workflow state.
2. Create an issue for what you found and left: a todo for what is to be done, a gap for what
   is known and no task.
3. Bring the Relations of the issues it touched in line: an `impacts` that no longer holds, a
   blocker that is gone.

`git issue status` lists what is not pushed. Leave it so.
