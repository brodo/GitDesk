# A cancelled command may have done part of its work

A call reads the status after its command, and a read that fails is asked for once more and
then said
([ADR 0137](0137-a-status-read-that-fails-after-a-command-is-read-again-and-then-said.md)).
A cancelled call was left out of that, as one that has nothing to read. But a command that is
stopped may have done part of its work: a pull whose fetch ended, a merge that began
([ADR 0159](0159-the-fake-git-is-held-against-git-and-fails-as-git-does.md)). The call reads
the status after it; where that read is cancelled or fails too, the app keeps the status from
before the command and says nothing of it.

- **A cancelled command counts as one that happened.** The status read after it is the call's,
  as after a command that ended or failed.
- **A read that fails after it is said.** The model says the status of the working tree shown
  is unread, with the notice "Couldn't read the changes: …", as after any command.
- **The read is not asked for again.** The user stopped the call: one more read would keep it
  running. The call ends as `Cancelled`.
- **A call that ran no command reads nothing,** as it is: loading the app's state, a diff, and
  waiting for a change from outside.
- **A cancelled clone is as it was.** Its folder is not the working tree shown, and what it
  leaves there is removed.

## Considered options

- **Leave a cancelled call out, as ADR 0137 had it.** The status shown is from before a
  command that changed the repository, and nothing says so until the next read.
- **Read again after a cancel, as after a failure.** The user asked the call to stop, and a
  second read is one more thing to wait for or to cancel.
- **Make the read after a cancel one that can't be cancelled.** A status of a large repository
  takes seconds, behind a button that said the call would stop.
- **Read the status in a call of its own once the cancelled one is over.** The model would be
  old between the two, and a second call needs its own place in what is running.

## Consequences

- `commandHappened` in `src/app/steps.zig` holds for a cancelled command, and `stepFailed`
  reads again only where the command was not cancelled.
- A journey cancels a pull and then the read after it, and finds the status said to be unread.
- ADR 0137 says so where it says which reads are asked for again.
- The exploration of seed 6 found it: a pull cancelled twice, with a status read of another
  call dropped after it.
