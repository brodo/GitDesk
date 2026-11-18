# A shell fails an effect with an error of the machine, and the core words it

An effect without an executor is the shell's: opening a file in its program, showing a folder
in the file manager, copying to the clipboard. When the platform can't do it, the macOS shell
fails the effect as `Git.Failed` with a sentence of its own around the path. The app's wording
lives in the core
([ADR 0058](0058-the-apps-wording-lives-in-the-core-and-the-core-formats-it.md)), a shell
only draws views and reports what the user does, and nothing of git failed.

- **GitDesk's machine names what a platform can fail with,** among its errors, each without
  data:
  - `Shell.Unsupported`: the shell doesn't run this effect, one it said it can and fails, or
    one that needs nothing a shell may lack. An action whose effect needs what the shell
    didn't say it can is not offered
    ([ADR 0175](0175-a-shell-says-what-it-can-do-and-the-core-offers-nothing-it-cant.md));
  - `Path.Missing`: what the effect is to open or show is not there;
  - `Shell.Refused`: the platform was asked and didn't do it.
- **A shell passes the error's id** to `gd_fail`
  ([ADR 0053](0053-a-form-counts-every-edit-and-the-header-fails-an-effect-and-types-a-forms-fields.md)).
  Its `cause` holds what the platform itself said, as the platform words it, and is empty
  where it said nothing. A shell writes no sentence.
- **The core words the failure.** `step` is handed the failed effect, and fails the operation
  with the same error and a cause from `src/app/texts.zig`, where the texts with values in them
  are, made of the error, the effect and the request of the call, which holds the path:
  "Couldn't open …: it is not there any more." What the platform said follows it, if there is
  any.
- **The error dialog and a notice show the cause as they show git's.** The routes of the
  machine's errors stay as they are.

## Considered options

- **The sentence in the shell.** Three shells word one failure three times, and no journey
  reads it.
- **An error with data, the path.** The header has no typed fail, which ADR 0053 refused, and
  the call's request already holds the path the shell would send back.
- **One error, `Shell.Failed`, with an enum that says why.** The enum is data of the error, so
  it needs the typed fail too.
- **An error of the library for an effect nobody runs,** beside `Internal` and `Cancelled`.
  What an app says of it, and whether it is a failure at all, is the app's; the machine's own
  errors do it without a change to the library.
- **Keep `Git.Failed`.** `step` reads `Git.Failed` to decide what follows a command of git,
  such as reading the status a conflict left, which a clipboard that failed has none of.

## Consequences

- `Effects.swift` holds no English sentence: each failure is an error id, and for
  `Shell.Refused` the text the platform gave.
- A journey states the wording of each of the three, and the simulation fails a shell's effect
  with them as with any error of the machine.
- The name of the platform's file manager is in no cause: it is a word of the platform, and
  the core says what could not be opened.
- A shell for another platform fails the same effects with the same three errors.
- `docs/architecture.md` lists the three with the words that are the app's.
