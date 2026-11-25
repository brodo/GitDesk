# 400 planted faults, 2026-11-24

Two runs of `tools/mutants-run.sh` on `main` at 9e0dcdc: `zig build test-fast` on each fault, and
the probe (`test/mutant_probe_test.zig`: the exploration of `zig build test`, seeds 2 to 5 at
100 000 messages a seed, and the 128 sessions through a host) on those it let through.

- `2026-11-24-115-mutants-*`: the 15 faults the run of 2026-11-22 missed whose lines are still
  there, 25 operator swaps, 25 swaps of calls and values and 50 drops.
- `2026-11-24-285-mutants-*`: 110 operator swaps, 75 swaps of calls and values and 100 drops, none
  of them sampled before. The probe of its survivors is in three parts: the disk filled during
  the first, and the second and third ran those it broke again.

A fault that doesn't compile is listed by `test-fast` as failed with a compile error; it is
counted apart here.

|                          | 115 | 285 | All |
|--------------------------|----:|----:|----:|
| Compiled                 | 102 | 254 | 356 |
| Caught by `test-fast`    |  77 | 195 | 272 |
| Caught by the probe      |   2 |   1 |   3 |
| Missed, noise            |  11 |  15 |  26 |
| Missed                   |  12 |  43 |  55 |

Of the 15 faults the run of 2026-11-22 missed, `test-fast` catches 11 now and the probe one more
(933); the other three are in test code.

Noise is a fault in a test, one that weakens an assertion or drops `app.consistent()`, a
compile-time condition no type takes apart (295), or `list.* = undefined` (1476). The mutator
plants in tests and assertions: it should leave them alone.

## The 55 missed

### One of something (25)

A count that is 0 or 1 is taken for another (`!= 0` to `> 1`, `== 0` to `<= 1`): neither the
journeys nor the world of the simulation hold one commit, one tag, one conflict, one branch, one
change or a name of one character often enough to tell.

| Fault | Where | What |
|------:|-------|------|
| 967 | src/app.zig:989 | `hidesEveryFile` with one change |
| 986 | src/app/check.zig:49 | an item of one character |
| 991 | src/app/dialogs.zig:53 | undo commit's summary with one commit |
| 997 | src/app/diffs.zig:111 | a hunk of one new line |
| 1009 | src/app/forms.zig:109 | the `; ` between items with one item |
| 1012 | src/app/forms.zig:127 | `..` in a name after one character |
| 1015 | src/app/forms.zig:219 | one branch, none free |
| 1017 | src/app/forms.zig:277 | a branch name of one character |
| 1018 | src/app/forms.zig:317 | a text of one character is empty |
| 1034 | src/app/lines.zig:279 | a hunk of one old line |
| 1061 | src/app/requests.zig:190 | undo with one commit |
| 1064 | src/app/requests.zig:254 | one commit loaded |
| 1066 | src/app/requests.zig:300 | one commit in all |
| 1069 | src/app/requests.zig:364 | a commit of one tag has none |
| 1077 | src/app/steps.zig:139 | a prompt off with one dialog on the stack |
| 1087 | src/app/steps.zig:403 | one conflict is none |
| 1096 | src/app/steps.zig:839 | a user name of one character |
| 1098 | src/app/steps.zig:844 | the same, the second place |
| 1107 | src/app/steps.zig:1064 | a description of one character |
| 1113 | src/app/steps.zig:1352 | an offset of one |
| 1139 | src/app/view_models.zig:461 | `hides_all` with one change |
| 1150 | src/app/view_models.zig:533 | one line picked |
| 1155 | src/app/view_models.zig:585 | one commit behind |
| 1156 | src/app/view_models.zig:594 | one branch to compare |
| 1070 | src/app/requests.zig:531 | a hunk of none is the second |

### Cleanup no one checks (13)

A statement that resets a part of the state is dropped, and nothing reads that part before it is
set again.

| Fault | Where | What is dropped |
|------:|-------|-----------------|
| 620 | src/app/steps.zig:246 | `all_loaded = false` |
| 1179 | src/app.zig:470 | `app.handed.clear()` |
| 1209 | src/app.zig:502 | `app.shared.deinit()`: a leak |
| 1218 | src/app.zig:595 | `app.clearComparison()` |
| 1318 | src/app.zig:1407 | `app.noteFailed(op, call.mode, err)` |
| 1333 | src/app.zig:1475 | `app.dropHiddenSelection()` |
| 1348 | src/app.zig:1532 | `app.history.branch_commits.clear()` |
| 1357 | src/app.zig:1561 | `app.selection.file_of = .working` |
| 1379 | src/app.zig:1598 | `app.selection.commit_files.clear()` |
| 1383 | src/app.zig:1602 | `app.clearComparison()` |
| 1387 | src/app.zig:1606 | `app.filter.options = .empty` |
| 1418 | src/app.zig:1905 | `app.shared.handoff.clear()` |
| 1820 | src/app/steps.zig:1227 | `app.untouch(.CommitMessageForm)` |

### A condition of one place (17)

| Fault | Where | What |
|------:|-------|------|
| 36 | src/app.zig:346 | `made` starts true |
| 69 | src/app.zig:680 | the history agrees when one part does |
| 663 | src/app/steps.zig:403 | an operation ended when one of three holds |
| 715 | src/app/steps.zig:669 | `setting_back` on another effect |
| 732 | src/app/steps.zig:783 | `status_read or held or failure` as `and` |
| 773 | src/app/steps.zig:1096 | the repositories restored |
| 980 | src/app.zig:1800 | a window without its repository stops the loop |
| 1023 | src/app/lines.zig:107 | a context line stops the loop |
| 1600 | src/app/lines.zig:107 | a context line is not skipped |
| 1058 | src/app/requests.zig:72 | `moveToTrash` is on by default |
| 1249 | src/app.zig:782 | the place past the loaded commits |
| 1256 | src/app.zig:828 | the files held partly, kept |
| 1538 | src/app/forms.zig:159 | the name's error |
| 1553 | src/app/forms.zig:200 | the return where the config is not local |
| 1569 | src/app/forms.zig:277 | "Choose a branch" |
| 1704 | src/app/steps.zig:168 | `ownFolderLast` |
| 1789 | src/app/steps.zig:1064 | the description of a repository |
