# A log names the build it was recorded on

## What a person sees

Two people replay a recording of a session. One replays a log the macOS shell recorded,
`zig build replay -- session.log`, to see what a person did before something went wrong. The
other writes an app on the library and its simulation, and replays the history a failed session
of the simulator left in a file, as `zig-out/histories/history-<seed>.jsonl`, in a later process.

**What happens now.** A recording is checked against the app's machine before its first message:
one of a machine whose names, types or tables changed since is refused at once, with "was
recorded on another machine: the log's digest is …, this machine's …". A change of the code that
runs on the machine is not seen there: a condition, the app core, the library's runtime. Such a
recording replays from its start and stops at the first message that the change leads otherwise:

```text
differs: message 214, in the event it led to; the replay stopped there
```

or, for a history of the simulator, "replayed, the message of entry 214 led otherwise than in its
history, in its event: the replay takes another course from there". The same lines name a fault:
an app core that decides by something its messages don't carry. Nothing says which of the two it
is, and the person has to remember what changed since the recording was made.

One change stops most recordings the simulator made. When the app turns a message
down, it says why in a few words for the log, such as "the app has no action reload"; the check
of each message holds those words too. A change of that wording alone, in the library, stops a
replay at the first message turned down with words, and the simulator sends such messages on
purpose, now and then in every session.

**What GitHub Desktop and Tower do.** Neither records sessions. Three tools that record and replay
were looked up:

- **rr**, which records a program's run and replays it, refuses a recording made by another
  version of its own format: "Recorded trace … has an incompatible version …; expected … Did you
  record … with an older version of rr?" (its source, `src/TraceStream.cc`). The program itself is
  not named by a version: rr's wiki (Usage) says the recorded executable must not change before a
  replay, and `rr pack` copies the files a recording depends on into it.
- **Jest** writes `// Jest Snapshot v1` at the head of a snapshot file, and refuses a file of
  another version as "Outdated snapshot" or "Outdated Jest version" (the source of
  `jest-snapshot-utils`). A snapshot that differs after a change of the code is a failed test,
  which the person judges and updates; one no test reads any more is reported obsolete.
- **Bombadil** replays a recorded test with `--reproduce`. Its manual (Workflows) says that
  reproductions are not guaranteed, that it fails with an error where one diverges, and that the
  same options must be given. Whether a recording names the version of the app it ran, or of
  Bombadil, the manual does not say; that could not be found out.

None of them names the build of the program under test. rr keeps the program's files instead, and
Jest and Bombadil leave it to the person.

**What is recommended.**

1. **A recording names the build it was made on**, beside the machine: a short text the app's build
   hands in. For GitDesk, the commit it was built from, and that the files differed from it where
   they did.
2. **A replay of another build is not refused.** It says at its start that the builds differ, and
   where it stops, it names both: "recorded on build 69a82c9d, replayed on b97f7503: a change
   between them may lead this message otherwise; replay it on 69a82c9d". Where the builds are the
   same, the stop says that the app decided by something the recording does not hold, which is a
   fault. A recording made before this change names no build, and the replay says so.
3. **The check of a message leaves out the words of a refusal.** It holds that the message was
   turned down and why, by the reason, and not how the library words it for the log.

Why: a person who replays needs to know whether to look for a fault or to replay on the build the
recording came from, and only the build can say which. Refusing a recording of another build
would end every recording on every commit, though most replay to their end on the next one. The
words of a refusal are said to be "for logs, not for comparing" where they are declared, and the
check compares them.

**What it costs to undo.** The first line of a log, and the head of a history of the simulator,
gain a member. Recordings made before it read and replay as they do now. A tool from before it
refuses a recording made after it, as it refuses any line with a member it doesn't know: undone,
the member has to be read and left alone for good, or every recording made meanwhile reads as
none. The third point changes the check of every message that was turned down with words: a
recording made before it stops at the first such message, once, and is recorded again.

## Decision

1. **The first line of a log names the build:** `{"machine":"…","build":"…","settings":…}`, where
   the project's build hands in a text. The library names nothing of git and reads nothing of its
   process: the text comes from the build, at compile time. A project that hands in none writes
   no member, and its first line is as it is now.
2. **The head of a history the simulator keeps names it too,** as `build`, read as none where a
   history has no such member.
3. **A replay reads the member as optional.** A recording of the same machine and another build
   replays as one of the same build does, and the replay says, at its start and at a message whose
   check differs, which build it was recorded on and which replays it. One that names no build is
   said to name none. A recording of another machine is refused as now.
4. **The check of an event hashes a refusal without its `detail`.** The reason stays in the check.
5. **GitDesk hands in the commit its build is made from,** as `git rev-parse --short HEAD` gives it,
   with `+changes` where `git status --porcelain` lists a change. The replay tool prints it beside
   the settings.

## Consequences

- To undo: the member leaves the first line and the head, and every reader goes on reading it and
  leaving it alone, or every recording made since is recorded again; the check of a refusal holds
  its `detail` again, and every recording made since with a refusal that has words stops at it.
  No function of the C ABI, no part of the header, no shell and no world of the simulator changes
  either way.
- A tool built before this decision refuses a recording made after it ("… holds no log of GitDesk:
  UnknownField").
- A recording made before the third point stops at its first refusal that has words, once.
- A change of the wording of a refusal changes no check: the replay tool and a violation still
  print the words of the build that replays.
- A build with uncommitted changes is named as its commit with `+changes`: two such builds look
  alike, and the replay says that the builds may differ. Every commit makes the core's build text
  change, which rebuilds the module that imports it, as any change of its sources does.
- An app on the library that hands in no build, such as a reader of books on the same library, has
  recordings as they are now, and replays that say that no build is named.

## Considered options

- **Leave the format as it is, and word the stop so that a person thinks of a changed build.**
  Refused: the replay can only say "a change of the code since, or a fault", which is what the
  person has to work out now; it is the wording the decision keeps for a recording that names no
  build.
- **A version of the library's runtime in the first line.** Refused: the library has no version
  but its commit, and a change of the app core or of a condition, far more frequent than one of
  the runtime, would still go unnamed. A number bumped by hand is forgotten.
- **Refuse a recording of another build, as rr refuses a trace of another format.** Refused: every
  commit would end every recording, also those the change does not touch, which is most of them;
  rr refuses its own format, not a change of the program.
- **The digest hashes the code of the conditions and of the app core.** Refused: Zig's reflection
  hands a function's type at compile time, not its body, so the digest can't see a change of code.
- **The library hashes its own binary, or its sources, as it runs.** Refused: the core reads
  nothing from its process, and a hash of its binary is IO. A build step that hashes the sources
  it compiles and hands that in is a choice of what the project's build hands in, which the
  decision leaves to the project; GitDesk's is the commit, as that is what a person checks out to
  replay on.
- **Keep the words of a refusal in the check.** Refused: they are declared as "for logs; it is not
  for comparing", and a change of them is no change of the course.
- **Hash the kind of a refusal's words in place of leaving them out.** Refused: the words have no
  kind beyond the reason, which the check holds already.

## In the code

- **The log** (`uim/src/message_log.zig`): `MessageLog(M).init` takes the build, `writeFirst`
  writes it where there is one, and `Reader` reads `build` as an optional member of the first line
  (`objectOf` with its name) and keeps it; `Replay` says nothing of it, and a driver reads it from
  the reader.
- **The C ABI** (`uim/src/abi.zig`): the log of `record` takes the project's `build`, an optional
  declaration of the type `exportAll` is handed, as `[]const u8`. The C ABI and the header are
  unchanged.
- **The simulator** (`uim/src/sim.zig`): `Head` gains `build: ?[]const u8 = null`, which a session
  that keeps its history is handed with its `Keep`; the violation of a replay that parts names the
  builds where the head names one.
- **The runtime** (`uim/src/runtime.zig`): `Rejected` declares `logged`, which leaves `detail`
  empty, and `typed.hash` hashes the check of an event as `logged` gives it. Where a log or a
  history writes a `Rejected`, it is read in the step that builds it whether the words must stay
  there.
- **GitDesk:** `build.zig` hands the commit to the core and to the simulation as an option;
  `src/core.zig` declares it on `Project`; `tools/replay.zig` prints it, and words the stop by it.
- **The docs:** `uim/docs/architecture.md`, section 5.2; `uim/docs/simulation.md`, section 6.

## Tried

Nothing was compiled for this decision. What it rests on was read in the library's code:

- a reader refuses a member of a line it does not know (`objectOf` in `uim/src/message_log.zig`)
  and takes a member with a default as missing (`valueOf`), so an optional member reads the
  recordings made before it, and a reader made before it refuses one made after it;
- the check of a message hashes each value as `logged` gives it (`typed.hash` in
  `uim/src/typed.zig`), so a `logged` of `Rejected` leaves its words out of every check, the
  simulator's own replays among them;
- the replay of a log (`Reader.replaying`), the replay tool and a replay of a kept history stop at
  the first message whose check differs, with the lines quoted above.

## Relations

- Answers the issue 26af0e9, "The digest names the machine, not the code that runs on it".
- Changes of [ADR 0233](0233-the-log-of-a-session-and-its-replay.md) what the first line holds,
  "The first line says what the session was recorded on: `M.digest` and the settings", and
  what the check of a message that was turned down holds. The rest of it stands.
- Rests on [ADR 0278](0278-the-digest-holds-the-depth-of-the-stack.md), what the digest holds,
  and on the history a session keeps in a file (`uim/src/kept.zig`).
