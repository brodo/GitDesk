# A page of the history names the commit it continues

A page of the history is read beside the calls that change the repository
([ADR 0081](0081-a-call-that-only-reads-its-subject-takes-no-turn.md)). `Git.Log` asked for the
commits of `HEAD` after the first `offset`, so what it read depended on where `HEAD` was while it
ran. A status that started the history over set a flag, `page_abandoned`, that dropped a page
still loading, and the first step of the call set it again from whether the page's offset was the
number of commits loaded. What that left was a writer that moves `HEAD` and back within one call:
its status shows the history as it was, nothing starts over, and a page read while `HEAD` was
elsewhere is added to a history it does not continue. ADR 0081 described the fix among its
considered options and left it out; this takes it.

- **The request of a page names the commit it continues:** `HistoryPage {from, offset, limit}`,
  the request of `Op.LoadHistory` and of `Git.Log`. `from` is the sha of the newest commit loaded,
  which is `HEAD` as the status last said, and `offset` the number of commits loaded. A commit's
  history is the same whenever it is read, so the page is the same whatever `HEAD` is.
- **The first page is the status's.** The status reads it from `HEAD`, and `Op.LoadHistory` only
  continues a history that is loaded. A branch without a commit has none, so `history.loadMore` is
  not offered; a call made without commits loaded fails with `Input.Invalid` before any step.
- **A page is added if it continues the commits loaded when it arrives:** its `from` is the
  newest commit loaded, and its `offset` the number loaded. That holds whatever happened while it
  was read: a history that started over and came back to the same first page takes it, one that
  started over to another does not, and neither does one with more or fewer commits loaded.
- **`page_abandoned` and the rule of the first step go.** The check on arrival says what both said,
  from the page's own request: what a status changed meanwhile, and what the call found when it
  started. A page that is dropped is no longer a call that is dropped: its status is taken as
  for any read, and a failure of it is no notice
  ([ADR 0094](0094-a-read-that-is-not-wanted-ends-quietly.md)).
- **The executor reads `git log` and `git rev-list --count` of the sha,** after `--end-of-options`
  and before `--`; the status reads them of `HEAD`. The fake git of the simulation keeps the
  history of the commits that left its branch, so a page of one reads as git reads it.

## Considered options

- **Keeping `page_abandoned` beside the sha.** The flag drops a page whose history started over
  and came back, which the sha shows to be the one loaded.
- **Naming the oldest commit loaded,** and asking for what comes before it with no offset. It
  saves git counting from the newest, but `total` is counted of the newest, and the check on
  arrival would compare the oldest loaded, which a page added meanwhile changes as well.
- **Naming `HEAD` for the first page through `Git.Log`.** The status reads it already, with the
  count, and a page of `HEAD` is what this decision leaves.

## Consequences

- `src/types.zig` has `HistoryPage.from`; `src/app/requests.zig` names the newest commit loaded;
  `src/app/steps.zig`'s `historyLoaded` checks the page against the commits loaded;
  `src/exec/status.zig`'s `History.read` takes the commit to read from; `test/gitdesk_world.zig`
  keeps the commits that left a branch (`Repo.former`).
- `test/exec_test.zig` reads a page named by a sha while `HEAD` moves back, to another branch and
  detached, and gets the same page.
- In the app, a page loaded while a rebase, a reset or a checkout runs is added only to the
  history it continues, whichever way `HEAD` went meanwhile.
