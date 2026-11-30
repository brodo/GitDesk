# The digest holds the depth of the stack

## What a person sees

Someone who builds an app on the library records a session, then lowers the number of views a
window may stack, and replays the recording.

**What happens now.** The replay starts as if the recording fitted the app, and fails part of the
way through with "would be one more", at the message that opens the view that no longer fits.
Any other change to the app's machine is refused before the first message, with a sentence that
says the recording is of another machine.

**What GitHub Desktop and Tower do.** Neither records sessions.

**What is recommended.** The depth is part of what a recording is checked against, so that this
change is refused at the start as every other is.

**What it costs to undo.** The check is a number that every recording carries. Changing what it
is made of makes every recording that exists one "of another machine": none replays until it is
recorded again.

## Decision

- **`digest.of(M)` hashes `M.max_depth`** where the machine sets one other than the library's
  default of 8. A machine that leaves the default has the digest it has now.
- **GitDesk sets 7,** so its digest changes once, and the sessions recorded of it are recorded
  again.

## Consequences

- To undo: the line leaves the digest, and the recordings made since are recorded again.
- Recordings of a machine with the default depth stay valid.
- A change of the library's default would change no digest and bring the fault back for the
  machines that leave it: the default is then to be hashed for every machine, which is this
  decision made again without its exception.

## Considered options

- **Hash the depth for every machine.** Refused for now: it ends every recording of every app,
  for a fault only a machine that sets the depth can meet.
- **Leave the digest, and say in the docs that the depth is not in it.** Refused: the replay
  then fails late and with a sentence about the stack, where the cause is the recording.
- **Check the depth beside the digest, as a field of its own in the recording.** Refused: it is
  a change to the format of the log, which costs more to undo than a digest.
