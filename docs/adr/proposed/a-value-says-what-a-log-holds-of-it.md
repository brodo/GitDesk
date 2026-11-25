# A value says what a log holds of it

Someone types a password into a field of an app built on the library, and later sends the log
of that session with a bug report. The log holds every message of the session with its data
([ADR 0233](../0233-the-log-of-a-session-and-its-replay.md)), so the password is in the report,
as text in the line of each key they typed. The check of each line also hashes the event with
the form's view model and the effects asked for, so the lines after it hold hashes of the
password, which are enough to try guesses against. An app can keep the password out of its log
only by keeping it out of the machine: in its shell, with a door to the executors of its own.

GitHub Desktop and Tower record no session that replays; neither answers this. GitDesk has no
such field today, and gets its first with the dialogs that ask for a password
([proposal](git-asks-for-credentials-in-a-dialog.md)).

Recommended: the library has a text that is secret, and a way for any type of a machine to say
what a log holds in its place. A password field is then a field of a form like any other: the
app's logic sees what was typed, its shell draws the field as one that hides its text, and the
log, and every hash in it, holds only whether the field was empty. A replay of that log takes
the course of the session, because nothing but "empty or not" may decide anything.

To undo: the type and the hook leave the library, and an app that used them moves its secrets
out of its machine. A log of a machine without them reads the same before and after.

## Decision

### What a log holds

- **A type of a machine that declares `pub fn logged(x: T) T` is logged as `logged(x)`.** The
  log writes that value wherever one of the type is in a message, in `reopened` and in the
  settings of the first line, and the check hashes that value wherever one is in the event, the
  effects asked for and the runs of sources. `logged` is a projection: `logged(logged(x))` is
  `logged(x)`. So a whole message's data, one field of it, or a value deep in a view model is
  redacted by its type, and nowhere by its place.
- **A replay reads `logged(x)` back as the value.** The session it replays is the one in which
  the person typed `logged(x)`. It takes the course of the recorded one where nothing the app
  core decides, shows or asks for depends on more of `x` than `logged(x)` keeps, and the check
  of the first message where something does differs: the type's author keeps in `logged` what
  may decide, and nothing else.
- **`jsonStringify` stays** for what is written another way and not left out: a value left out
  by it is still hashed whole.

### The secret text

- **`uim.Secret` is a text with `logged`: an empty one stays empty, any other is `"•"`.** It
  holds `text: []const u8`. Whether a password was typed can decide, as "Enter a password" under
  a field does; its length and its letters can't: a replay has the three bytes of `"•"` for
  every password.
- **A field of a form of type `?uim.Secret` is a secret field.** The header has it as the
  struct `<p>_Secret` with its text, where a text field is a `const char *`: a shell knows the
  field by that type and draws it with its platform's field that hides what is typed. A machine
  with a type of its own named `Secret` is refused when it is compiled. The form's view model
  carries the text as it carries any field's: what the shell shows is what the core holds.
- **The form store overwrites a secret's bytes before it frees them,** when the form closes or
  the field is set again. The other copies are not overwritten: those the runtime makes of a
  request and of the fields of an event, those the C ABI makes for the shell, a queued edit,
  and what an app core or an executor keeps.
- **The simulation types secrets as it types texts,** and a session it records replays on what
  `logged` kept: an exploration that replays its sessions finds an app core that decides by a
  secret's letters. The simulator's trace of a session writes each value as a log holds it.

## To try before this is decided

- A spike on a small machine in `uim/test/`: a form with a `?uim.Secret`, an action that asks
  for an effect with it, a log of the session with no byte of the secret in it, and a replay
  whose checks all agree; and a second app core that words an error by the secret's length,
  whose replay differs at that message.
- [uim/test/secret_spike_test.zig](../../../uim/test/secret_spike_test.zig) holds that spike: a
  session that types a password a letter at a time and signs in with it writes no two bytes of
  it to its log and replays with every check agreeing, and a core that words its error by the
  password's length replays otherwise at the first letter typed, in the event.

## Considered options

- **The secret stays in the shell,** which hands it to the executors by a function of the C ABI
  that is no message. Refused by the user on 2026-11-25: validation of the field is then the
  shell's, each shell writes the door, and each app that has a password writes it again.
- **A list of the fields to leave out, beside the log,** by path. A path is a string where the
  type knows; a value moved to another message is in the log again.
- **Leaving the value out, read back as its default.** An empty text and a typed one then replay
  alike, and a form that refuses an empty password takes another course in the replay.
- **A marker in the JSON, `{"redacted":…}`, in place of a value of the type.** The reader then
  knows a second shape for every type, where `logged(x)` is a value of the type the reader
  already reads.
- **A check that skips redacted values.** The check then says nothing of the parts of an event
  around a secret that the projection does keep.

## Consequences

- To undo: `uim.Secret` and `logged` are removed, and each app's secret fields with them.
- The format of a log is the one it has: a machine with no such type writes the same lines and
  the same hashes.
- A secret is in memory in the form store, in the event the shell gets and in the request of an
  effect, for as long as each lives. It is in no log and in no hash of one.
- A secret is kept out only as long as it is a `uim.Secret`. An app core that copies its text
  into a plain text of a view model or a request has it hashed whole in the log, and what an
  executor reports as the cause of a failure is written whole: an executor that could echo a
  secret there, as git echoes a URL with a password in it, leaves it out itself.
- A bug that shows only with one password does not replay from its log.
- `typed.hash` and the log's writer look for `logged` on each struct, union and enum they meet,
  at compile time.
