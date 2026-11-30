# A refused message is held to what is shown

## What a person sees

**No person at a screen sees a difference, now or after this.** The three gaps are about what the
simulator holds when the app is told something it must turn down: a click on a button that is
not there any more, or a report from the shell about a step of some work that has gone on. The
app turns each down and shows what it showed; the window does not move. Whether the simulator
checks that the window did not move changes nothing anyone sees in GitDesk, nor in a reader for
iPhone written on the same library.

Two other people see a difference.

- **Someone who writes a shell** sees none either way. A message the core turns down is answered
  with a refusal and no new picture, or, for a report that came late, with nothing; the shell
  keeps drawing the last picture. The checklist already says to drop a refusal for something
  that changed without a word, and the macOS shell does (`Windows.swift`). Nothing recommended
  here changes what a shell is handed, so nothing waits on it before the GTK shell or the reader
  are written.
- **Someone who reads a failed simulation** sees where a fault shows. Today, a fault in the
  library that let a refused message change the app (a view closed, a list emptied, a call
  dropped) is found later, if at all: by an invariant or the world's check after some later
  event, which then names the wrong message. With this, the session stops at the refused message
  itself, with "a message the runtime refused changed what is shown", and the first difference.
  And a report that comes late for a step of work, which the session now sends only in a narrow
  case, is sent wherever a shell could send it.

**Are the gaps worth an API change?** No. None of the fixes needs one, and the changes of the C
ABI that would bear on them help no shell. **Are they worth closing?** Two of them cheaply, in
the library's simulator and one new reading function of its runtime, which no shell calls; the
third mostly, by a fix of the simulator that follows what the host does since it was last
changed. Leaving all three as limits is a fair choice too, weighed below; it is not urgent
for any shell, since none would have to change if they were closed later.

## What a reference app does

GitHub Desktop and Tower are no libraries, and have no simulation. Neither applies.

## The gaps

- **929c19b, a report that is late reaches the runtime through a host only between two effects
  of the shell's.** The session reports late for a step it ran as the shell only while the call
  waits at a later step that is the shell's too, or for its turn. That was the host's rule when
  the gap was written: it refused any report of the shell's for a call whose effect an executor
  ran. Since commit 352fbed8 the host refuses only a report of the very step an executor runs,
  and hands every other to the runtime, which refuses one for a step the call has left as stale
  (`jobsStep` in `uim/src/host.zig`; the host test "a shell's late report of its own step, once
  an executor runs the next, is a race the host drops"). The session's rule (`lateFits` in
  `uim/src/sim.zig`) still says the old one. Left beside it: which effects the shell runs is
  drawn once per session, as a host's routes are made once.
- **6cf660c, a late report is held to its refusal, not to what is shown.** The host drops the
  refusal of a late report, so the session reads it where the runtime tells its recorder what
  the message led to, and holds there that the runtime took no second outcome of a step. It does
  not hold that nothing shown changed.
- **7ea2854, a message a correct shell would not send is held to its refusal, not to what is
  shown.** An action that is not offered, a stale revision, a payload of another type: the
  session holds that the refusal has the right reason, where no other event came between, and
  not that every window shows what it showed.

The simulation on one thread held both of the last two: it made a fresh picture after each such
message and compared it with the one before. It went with
[ADR 0243](../0243-the-simulation-runs-through-the-host-alone.md), and through a host a refusal
carries no picture.

## What is recommended

**The C ABI, the host, the header, the log and the worlds stay as they are. The session reads
the picture the runtime holds at every refusal, and holds it to the last one shown; and it
reports late wherever the host lets a late report through.**

1. **A refused message changes nothing shown.** Where the runtime tells its recorder that a
   message was refused, on the core thread, the session asks the runtime for the picture as it
   holds it now and holds it, value for value, to the last picture an event showed, which is
   still the runtime's newest: a refusal makes none. A difference is a violation: "a message the
   runtime refused changed what is shown: …", with the message and the first field that differs.
   It is held of every refusal, not only of the session's own misuses and late reports, and
   whatever came between: an event between makes a newer last picture, and a message handled with
   no event must change nothing either. A refused edit, and a message the core could not read,
   are the exception the runtime makes on purpose: each counts in its form's `edits`
   ([ADR 0238](../0238-an-edit-the-core-cant-read-counts-in-its-own-window.md)), which the check
   allows. Nothing is drawn from the seed, so every seed keeps its course.
2. **A report is late wherever the host lets it through.** The session reports late for a step it
   ran as the shell whenever the call waits at a later step, whoever runs it: an executor, the
   shell, or nobody yet, as the call waits for its turn or asks the person. A late report the
   host drops, because the call ended meanwhile, reaches nothing and is no violation, as now.
   This is a gap of the first kind, a rule of the session that the host no longer has, and is
   fixed in the step that builds the rest.
3. **What is left of 929c19b stays a gap, narrowed:** which effects the session runs as the shell
   is drawn as the session begins, so a report late for an effect is reached only in a session
   that runs it as the shell, and an exploration's turn can't aim at an effect a call of its
   prefix asked for before the turn's place. Its title becomes "A report late for an effect is
   sent only in a session that runs the effect as the shell".

Why: what a shell is handed is right as it is, and the checks the simulation lost with
[ADR 0243](../0243-the-simulation-runs-through-the-host-alone.md) come back where the runtime
already tells the session what each message led to, at the message that broke them. A picture
read there costs one per refusal, a small share of a session's messages.

Undoing it is cheap; under the project's rules it would be built as recommended, with no
proposal. It is written as one because the question it answers is whether the C ABI has to
change before the second shell, and the answer is that it does not.

## Considered options

- **Leave everything as it is, and accept the three as limits.** No shell would change, now or
  later: what is recommended touches no shell either. What it costs is the fault found late and
  named wrongly, for every app on the library; and a report late for an effect that a call leaves
  for an executor's step, which the session never sends, though the host lets it through and a
  shell's late report there is the race real shells meet. Both are closed for a function of the
  runtime and a check of the simulator, so accepting them buys little.
- **A refusal carries the picture** (`app_event.shown` set beside `rejected`). It changes the
  shape every shell reads ("the one `type` names is set"), and makes a picture per refusal for
  every shell, which draws the one it has. It helps the simulator alone, which can read the
  picture without it. It is hard to undo.
- **The host hands the shell the refusal of a late report** (`APP_REJECTED_STALE` for a
  `resolve` and a `progress`, now dropped). A refusal carries no picture, so it closes neither
  6cf660c nor 7ea2854, and each shell drops it, as the checklist says of every stale refusal.
  Should it be wanted one day, a shell that follows the checklist needs no change, so there is no
  reason to decide it before the second shell.
- **A message that shows the app again** (`refresh` on the host, queued by the session after each
  refused message, whose picture it compares with the last). Tried first in the spike, with a
  notification that changes nothing in its place: it works where no other event comes between.
  But it is a message more per refusal, which changes the course of every seed, and the event it
  answers needs a new `APP_MESSAGE_` constant in the header. Reading the picture where the runtime
  tells the recorder does the same without a message, at the refusal itself.
- **The runtime asserts that a refusal changed nothing.** It would compare a picture before and
  after every message in every app, as the simulator does in a session; and the runtime holds no
  picture of the time before a message to compare with.
- **The session also reports late for a step an executor ran.** The runtime would refuse it as
  stale, and the point of its effect would be reached; but no shell is ever handed that step, and
  the host never sends late for its own jobs, so the point would be reached by a message no app
  sends.
- **The host's routes change while it runs,** so a session could run an effect as the shell later
  in its course. It is a host for the simulator alone, and the race it would reach is reached by
  sessions that draw the effect as the shell's from their start.

## Consequences

- To undo: the check and the reading function are removed, and the session's rule for a late
  report goes back to needing the next step to be the shell's. No line of a log, no function of
  the C ABI, no part of the header and no world of the simulator changes either way; GitDesk's
  exploration takes the courses it takes now again.
- No shell changes: not the macOS shell, not a GTK shell or a reader to come.
- A session reports late more often, wherever an executor runs the next step, so its seeds take
  other courses: what the library's and GitDesk's tests measured on seeds (the sessions of
  `swarm_test.zig` that reach its deep view, the points of `hosted_points_test.zig`, the 9000
  rounds of GitDesk's exploration and its points left unreached) is measured again in the step.
  The picture check alone changes no course.
- A fault that lets a refused message change the app is named at that message, also for a
  refusal the host drops and for a message of an executor or a runner.
- The issues 6cf660c and 7ea2854 are closed by the step; 929c19b is narrowed to what the third
  point says.

## In the code

- **The runtime** (`uim/src/runtime.zig`): `picture(arena) *const Shown`, the picture as the
  runtime holds it, built in `arena` as `makeShown` builds it but without leaving the views whose
  `requires` no longer holds, and without failing: it changes nothing, and may be read between
  messages and where the recorder is told what a message led to. `makeShown` leaves those views
  and then builds its picture with it. Documented in `uim/docs/architecture.md`, section 5.2,
  beside the recorder.
- **The simulator** (`uim/src/sim.zig`): `ledHosted` holds every refused message to the picture,
  against the last one the runtime made (the counter's `last`, which a refusal leaves alive), but
  the count in its form of a refused edit and of a message the core could not read; on one
  thread, `replayHosted` holds the same. `lateFits` drops `s.shells[…]`: a step fits where the
  call waits at a later one. The aim of an
  exploration's last turn (`Known.shells`) plays the shell for the effect it aims a late report
  at, and no longer for the effects a call asked for right after it. `uim/docs/simulation.md`,
  section 1, says what is held of a message a correct shell would not send and of a late report.
- **The host, the C ABI, the header, the log, the worlds:** unchanged.
- **The macOS shell:** unchanged.

## Tried

[uim/test/refusals_spike_test.zig](../../../uim/test/refusals_spike_test.zig):

- on the runtime alone, a picture made right after an action that is not offered, a stale
  revision, a payload of another type, and a report late for the step its call left, is the last
  picture, value for value; one made with nothing between is too;
- through a host, a recorder reads the runtime's queries and the app core where the runtime tells
  it that a message was refused, on the core thread, and reads what the last shown event showed,
  at all four, the late report among them, which the host hands the shell no event of;
- the late report of the shell's step 1, while an executor runs step 2, reaches the runtime and
  is refused as stale (the recorder hears it), and the host hands no event of it;
- a change of the app core no message made, by an executor that writes its model, is seen at the
  refusal after it.

The spike reads the picture from the runtime's queries and the app core, since the runtime has
no reading function of the whole picture yet; the function proposed is `makeShown` without the
views leaving. That the host lets a late report through while an executor runs the next step is
in `uim/test/host_test.zig` too.

## Relations

- Answers the gaps 929c19b (narrowed), 6cf660c and 7ea2854.
- Rests on [ADR 0243](../0243-the-simulation-runs-through-the-host-alone.md) and
  [ADR 0241](../0241-a-session-through-the-host-runs-on-a-scheduler-the-simulator-controls.md);
  [ADR 0233](../0233-the-log-of-a-session-and-its-replay.md) for the recorder.
- Impacts nothing of the proposals
  [an action cancels the calls of an operation](an-action-cancels-the-calls-of-an-operation.md) and
  [a dialog opens over the window when the model
  says so](a-dialog-opens-over-the-window-when-the-model-says-so.md).
