# A read that is not wanted ends quietly

Three reads of the repository are shown only if they are still what the model wants when they
arrive: a page of the history if it continues the commits loaded
([ADR 0083](0083-a-page-of-the-history-names-the-commit-it-continues.md)), and a comparison and
the diff of a file if each is what was asked for last
([ADR 0086](0086-a-comparison-or-a-diff-is-shown-if-it-is-what-was-asked-for-last.md)). What
such a read brought is dropped otherwise, but its call ended as any call: a failure of it was a
notice ("Couldn't load the history: …") that stayed until a call of the same operation worked.
A page asked for before the history started over, or a diff of a file a switch away and back
deselected, showed a notice about something the view no longer shows and the user can't ask for
again as it was.

- **A read that is not wanted ends quietly.** When a call of `Op.LoadHistory`, `Op.LoadCompare`
  or `Op.LoadDiff` fails, the app core asks whether what it reads is still wanted, by the same
  test that drops its result (`steps.wanted`): the page continues the commits loaded, the
  comparison's branch is `compare_asked`, the diff is `Selection.asked`. If not, the failure
  sets no notice. The event carries no error either way: these calls are concurrent.
- **Its status is taken as any.** A read ends with the status of the repository, numbered when
  its read began; the app core keeps the newest whichever call brought it. The status says
  nothing of the page, the comparison or the diff, and is no less true for them being dropped.
- **Wanted is judged when the call ends.** A page wanted when it was asked for, whose history
  started over while it was read, fails quietly; one still wanted fails with a notice, as
  before. A failure in `prepare`, before the call has a request, is a notice as before.
- **A read that is not wanted and works still clears a notice of its operation,** as any call
  that works: its commands worked, and the notice was of an older call.

## Considered options

- **Keeping the notice, as for any read** (ADR 0083). The failure is true, but it is about a
  request that names a history, a comparison or a selection the model no longer has; the
  status read in the same call says whether the repository is readable.
- **Dropping the status of such a read too.** Its snapshot is numbered and kept only if it is
  the newest; dropping it would keep an older one.
- **The quiet end for the page alone.** The comparison and the diff are dropped on arrival by
  the same kind of test, and a notice about them after a switch away and back reads the same.

## Consequences

- `src/app/steps.zig` has `wanted`, which `historyLoaded`, `compared` and `diffLoaded` use to drop
  a result, and `src/app.zig`'s `failed` to set no notice.
- `test/journey_history.zig` fails a page after the history started over, quietly, and with its
  status taken, and a page still wanted, with a notice; it fails a comparison after a switch
  away and back. `test/journey_changes.zig` fails a diff after a switch away and back.
- `docs/architecture.md` §7.1 and §7.4 say so; ADR 0083 and ADR 0086 name it.
