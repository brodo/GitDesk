# A hunk far into a file is coloured from near it

## What a person sees

**What happened before.** A changed line past a file's first 1 MiB had no colours, and one far
down a long file had none where the 150 ms ran out on the way from the file's first line. A diff
of `src/codegen/x86_64/CodeGen.zig` of Zig, 11 MB and 193,451 lines, was drawn in one colour.

**What GitHub Desktop and Tower do.** GitHub Desktop colours a file's first 1 MiB
(`MaxHighlightContentLength`) from its first line, in a worker with no limit of time. Tower
colours a diff by its lines alone.

**What is decided.** A changed line is coloured wherever it stands in its file, up to 64 MiB. A
hunk near the file's top or near the hunk before it is coloured as exactly as a file read from
its first line. A hunk further down is coloured from a blank line some 200 lines above it, as if
nothing were left open there: where it starts inside a long comment or a string of many lines,
its lines take the colours of code. The user chose this on 2026-12-10.

## Decision

This replaces, in decision 1 of
[ADR 0288](0288-the-diff-is-coloured-by-its-language.md), the limit of 1 MiB and the start at the
file's first line. The rest of that ADR stands.

1. **Each side is read up to 64 MiB** (`syntax_limit` in `src/exec/diff_syntax.zig`). The line
   the limit cuts has no colours.
2. **The tokeniser goes through the runs of lines the hunks show, in order, on one budget per
   side** (`syntax_budget`, 150 ms). A run it doesn't reach has no colours.
3. **A run within `sync_reach`, 1,000 lines, of where the tokeniser is** (the file's top first,
   then the line after the run before) **is reached by tokenising the lines between.**
4. **A run further away starts anew** (`Lines.restart` in `src/syntax/tokenizer.zig`):
   `sync_lines`, 200 lines, above the run's first line, at the first blank line of that window,
   or at the window's top where it has none, with no rule left open.
5. **The file viewer is as it was:** it colours every line it shows from the first.

## Consequences

- To undo: `syntax_limit` back to 1 MiB and `sync_reach` to the largest number. Nothing is
  stored, and no format changes.
- A hunk that starts anew inside a construct of more than 200 lines is coloured as code, until
  the construct ends. A test of `src/exec/diff_syntax.zig` holds this.
- A side of 64 MiB is held in memory while its diff is made.

## What was tried

On `CodeGen.zig`, line 190,000 changed, a build in ReleaseSafe: tokenising takes 10 ms a side
with the grammar's compilation, the read 2.5 ms from the working tree and 29 ms through
`cat-file blob`, the check of UTF-8 0.3 ms, the whole `Git.Diff` 120 to 163 ms. The test "a line
far past a file's first MiB has colours, one past the time to colour it none" of
`test/exec_test.zig` runs it against git on 100,000 lines.

## Considered options

- **Keeping the tokeniser's state every N lines of a file, by its blob.** Exact colours at any
  depth, after a first pass over the whole file, which takes seconds for a file of this size, and
  a store to keep and to drop. Refused for what it adds, while the start near a hunk is wrong
  only inside a long construct.
- **A higher limit and budget alone.** Refused: from the first line, the 11 MB take far longer
  than a diff may wait.
