# The library's create says why it made no core

## What a person sees

Someone opens an app built on the library, and the app can't start.

**What happens now.** The app can say that it could not start, and nothing more: not whether its
settings were wrong, whether the machine was out of memory, or whether the app itself is put
together wrongly. Someone who writes a shell sees the same: `NULL`, and a search for the reason
with a debugger.

**What GitHub Desktop and Tower do.** Both are no libraries. An app of macOS that can't start
says why in its alert where it knows, and writes the reason to the log that Console shows.

**What is recommended.** The app is told the reason: one of five kinds, and a sentence for the
log. The alert of a shell may then say "GitDesk's settings could not be read" where that is so,
and the sentence names which setting. Nothing a person does in a running app changes.

**What it costs to undo.** Every shell passes one more argument where it makes the core. To take
it back is a change to each shell and to the header they build against.

## Decision

- **`create` takes where to write the reason.** `app_create(settings, why)`: `why` points to a
  struct of the shell's, or is `NULL` for a shell that wants none. The core writes to it only
  where it returns `NULL`.
- **The reason is a kind and a sentence.** `uim_create_failure` holds `kind`, an enum, and
  `text`, 256 bytes that end with a zero, in the shell's memory: there is nothing to release and
  no core it would belong to. The kinds:
  - `settings`: the settings are `NULL` where the machine has some, or can't be read; the
    sentence is what the reader of the settings says, with the field's name;
  - `memory`: no memory;
  - `threads`: the core's thread could not be started;
  - `project`: the project's `create` failed; the sentence is the name of its error;
  - `routes`: the project lists an effect or a source twice; the sentence names it
    (`Options.twice`).
- **The Zig API is as it is.** `Host.create` and a project's `create` answer with their errors,
  as now. The C `create` is where they become a kind.

## Consequences

- To undo: the argument leaves `create`, the header and each shell, and a shell reads `NULL`
  alone.
- Every shell's call changes once: the macOS shell passes a struct, shows the kind's sentence in
  its alert and writes the text to its log.
- A new kind is a new case of the enum: a shell that does not know it shows its text.
- The log of a session, the simulator and the format of a machine are untouched.

## Considered options

- **`NULL` alone, as now.** Refused: the second shell would be written against a call that is
  known to change, and "settings can't be read" is the fault a new shell makes first.
- **A function that answers the last failure,** as `errno` does. Refused: it is a state of the
  process, or of the thread, beside a core that does not exist.
- **A callback that takes the sentence,** as `record` takes its lines. Refused: a callback for one
  value that is known when the call returns, and no kind a shell can word.
- **The sentence alone, with no kind.** Refused: the shell would show a person a sentence written
  for a log, or compare strings to word its own.
- **A text the core allocates, with a function to release it.** Refused: with no memory there is
  none to allocate, and a buffer of the shell's needs no release.

## Tried

Nothing the decision relies on is unproven: `cabi.readValue` hands `tryCreate` its `why` already
(`uim/src/abi.zig`), and `Options.twice` names what is listed twice (`uim/src/host.zig`).

## Relations

- Answers issue df3fa32; impacted by 8151b9e, which added the two errors of a route listed twice.
