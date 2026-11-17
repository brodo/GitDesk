# A time is worded by how long ago it was

The history words the time of a commit as a date in the author's zone, and the remote's button
says nothing of when the repository was last fetched. The app core has the time a source
posts ([ADR 0158](0158-a-source-posts-the-time-and-a-message-carries-none.md)).

- **A commit's time is worded against `now`.** Less than a minute ago is "just now"; then
  minutes, hours and days, each counted down ("3 hours ago"); from seven days on, the date in
  the author's zone, as a commit of any age has it in the details. A time after `now` is "just
  now". The wording counts durations only, so it needs no time zone of the user's.
- **The details of a commit keep the date**, in the author's zone with its offset: the row says
  how old, the details say when.
- **The remote's button says when the repository was last fetched.** The status executor reads
  the time `FETCH_HEAD` was last written, and the status carries it; the app core words it as
  it words a commit's time, and "never" for a repository without that file. A fetch made
  outside GitDesk counts, and the time survives a restart.
- **A tick keeps the words fresh.** A source posts the time every minute while a working tree
  is open, which the app core takes to word its times again, and nothing else
  ([ADR 0157](0157-the-watcher-and-the-tick-are-sources.md)).
- **The model keeps the time the tick carries**, `now`, and a time is worded against it. The
  tick is posted at once when a working tree opens, so the first rows are worded by it. A
  journey posts the tick with the time it reads a worded time at.

## Considered options

- **The shell words the time** from a timestamp the model carries. Wording is the core's, and
  every shell would word it again.
- **The shell sends the tick** from a timer of its own. Every shell would build one; what it
  gains is that it could stop while its window is hidden, and a message a minute costs little.
- **No tick.** "5 minutes ago" would stay until something else happens, in an app left open.
- **The app core remembers when it fetched**, in the saved state. It misses a fetch made in a
  terminal, and says nothing after a repository is added.
- **Relative wording at any age** ("3 months ago"). Past a week the date says more, and the
  count would need months and years, whose lengths differ.
- **Yesterday, and the day of the week.** They need the user's time zone, which the core would
  have to be passed, and its changes.

## Consequences

- `CommitInfo` carries the time of the commit as a time, beside its date, and the status the
  time of the last fetch; the fake git has both.
- A test that compares the byline of a commit sets the time, or reads a commit old enough to
  show its date.
- The simulation moves the time, so the same history words differently from message to
  message: an invariant holds what a row shows against the time.
- With a clock set wrong, a new commit is "just now" until the clock passes it.
