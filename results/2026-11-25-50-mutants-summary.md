# The 55 missed of 2026-11-24, run again, 2026-11-25

`tools/mutants-run.sh` on `main` at f905d41, with the mutator of 5271368, on the places of the 55
faults that `2026-11-24-400-mutants-summary.md` names as missed.

`2026-11-25-50-mutants-places.txt` maps each fault of 2026-11-24 to its place now, by its file, its
change and its line's text. Five lines are gone: 663 and 1087 (an operation ended is now
`after.operation == null`), 732 and 1249 (now assertions) and 1179 (`handed.clear()` is now an
assertion). The map put 1820 on the `untouch` of `Op.BeginAmend` (1483), the nearest line of the same
text; 1820's own, that of `Op.StopAmend`, is 1486, run alone after and appended to the test-fast file.

| | Faults |
|---|---:|
| Run | 51 |
| Caught by `test-fast` | 42 |
| Caught by the probe | 0 |
| Missed | 9 |

## Missed

| Now | Then | Where | Why |
|---:|---:|---|---|
| 12 | 36 | src/app.zig `made` starts true | set false by every dialog that reads it before it reads it |
| 786 | 1009 | src/app/forms.zig:109 | once the first error is in, the text is never one character |
| 789 | 1012 | src/app/forms.zig:127 | the trim cuts a leading `.` run anyway |
| 825 | 1070 | src/app/requests.zig:531 | the action requires the hunk, so `orelse 0` never runs |
| 829 | 1077 | src/app/steps.zig:139 | a stack of one view is the main view, which has no prompt |
| 858 | 1113 | src/app/steps.zig:1356 | a page at offset 1 starts from a commit id, never a branch name |
| 1276 | 1600 | src/app/lines.zig:107 | nothing reads a context line's pick |
| 1370 | 1704 | src/app/steps.zig:168 | `ownFolderLast` only asserts |
| 1483 | (new) | src/app/steps.zig:1226 | the `untouch` of `Op.BeginAmend` dropped: not sampled before |

The first eight are in `docs/gaps.md` on `main` as faults no input can show. 1483 is new.
