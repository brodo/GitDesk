# The shell passes the time, and a new repository's license names this year

## What a person sees

Someone opens "Create a New Repository" and picks a license that names a year, such as MIT.

**What happens now.** The field "Year of the License" is empty, and Create Repository stays
disabled until a year is typed into it.

**What GitHub Desktop does.** Its dialog has no field for the year: the license it writes names
the current year of the person's own time zone (`new Date().getFullYear()` in
`app/src/ui/add-repository/create-repository.tsx` of `desktop/desktop`). Tower's help names no
license in its dialog for a new repository.

**What is recommended.** The field stays, and opens filled in with the current year, as the
person's clock and time zone have it. It can be typed over, for a project that began in another
year. Nothing else of the dialog changes.

**What it costs to undo.** Every shell passes two more settings when it starts the core. To take
them back is a change to each shell and to the header they build against.

## Decision

- **The shell passes when it started and its time zone.** `Settings` gains `started`, the
  milliseconds since 1970-01-01 00:00 UTC when the shell made the core, and `utcOffset`, the
  seconds its time zone was ahead of UTC then. The core reads no clock and no time zone of its
  process, as it reads nothing else of it.
- **The core's time is the newest it was told.** `Shared.now` starts as `started`, and each
  `minute` moves it on while a repository is open, as it does today. The times a view words are
  worded from it in every window, with a repository open or without.
- **The year is that time's, in the shell's time zone.** The form of the create-repository
  dialog opens with `year` set to the year of `now + utcOffset`. The field is validated as it
  is today.

## Consequences

- To undo: `started` and `utcOffset` leave `Settings`, `gitdesk.h` and each shell, and the year
  field opens empty.
- A log's first line holds the settings, so a log recorded without the two is not replayed.
- A GitDesk that is left open over New Year with no repository open fills in the year it was
  started in until a repository is opened, as no minute passes for it. The year is the person's
  to correct in the field.
- The time zone is the one at the start: a change of it while GitDesk runs moves the year by at
  most the hours of the change, around midnight of New Year alone.
- The macOS shell passes `Date().timeIntervalSince1970` and
  `TimeZone.current.secondsFromGMT()`.

## Considered options

- **A setting for the year alone.** Refused: it is wrong from the first New Year on, and the
  time serves what the core words before a repository is open.
- **An effect that asks the host for the time when the dialog opens.** Never stale, and it adds
  no setting. Refused: the time zone still has to come from the shell, and the form would open
  empty and fill in a moment later.
- **No field, as GitHub Desktop has none.** Refused: the year of a license is the year the work
  began, which the person may know better than the clock.
- **The field left empty,** as [ADR 0120](index.md#0120) had it because the core had no
  clock. Refused: the core is told the time now.
