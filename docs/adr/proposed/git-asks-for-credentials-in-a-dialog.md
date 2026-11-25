# git asks for credentials in a dialog

Someone clones, fetches, pulls or pushes with a remote that wants a password, and has no
credential helper that knows it and no SSH agent that holds the key. In a terminal git asks
there. In GitDesk nothing asks: the command fails, and the dialog or the notice says "Couldn't
fetch: …" with git's words, such as "could not read Username for 'https://example.com':
terminal prompts disabled". The same holds for an SSH key with a passphrase the agent doesn't
have, and for an SSH host seen for the first time.

GitHub Desktop, in `desktop/desktop` (branch `development`):

- **Answers in place of the person's helpers.** `withTrampolineEnv` in
  `app/src/lib/trampoline/trampoline-environment.ts` runs git with `credential.helper=` and
  `credential.helper=desktop`, so a configured helper such as the keychain's is not asked. Its
  own helper (`trampoline-credential-helper.ts`) shows a dialog with the remote's URL, a
  username and a password where it has none stored, and keeps the password in the system's
  keychain under "GitHub - <endpoint>" (`app/src/lib/auth.ts`, `token-store.ts`).
- **Asks for SSH in dialogs of its own.** `getSSHEnvironment` in `app/src/lib/ssh/ssh.ts` sets
  `SSH_ASKPASS`; `trampoline-askpass-handler.ts` shows a dialog for a host seen for the first
  time, with the host, its address, the key's type and its fingerprint, one for a key's
  passphrase and one for a user's password, the last two with an option to store what was typed.

Tower, in its help ("Connecting & Authenticating"):

- **Keeps the person's helpers and adds a program git asks through.** It "provides an Askpass
  program" named in `GIT_ASKPASS`, uses the keychain's helper with the system's git, and asks
  nothing where an SSH agent, the keychain or `.netrc` already answers.
- **Asks for a key's passphrase** and offers to store it in the keychain.

Recommended, as Tower does and the user chose on 2026-11-25: **GitDesk only adds the dialogs.**
git asks the person's credential helpers and SSH agent first, as it does in a terminal. Where
none answers, GitDesk shows a dialog over the window:

- **"Sign in to example.com"**, with Username, Password, Cancel and Sign In, for a remote over
  HTTPS. A username the URL names is filled in.
- **"Enter the passphrase for the key ~/.ssh/id_ed25519"**, with Passphrase, Cancel and Unlock.
- **"Trust example.com?"**, with the key's type and fingerprint as ssh prints them, Cancel and
  Trust, for a host seen for the first time.

Cancel ends the command as its own Cancel does. A password that is wrong ends it as now, with
git's words. GitDesk stores nothing: the person's credential helper is told the password that
worked, by git, and stores it if it stores any; a passphrase is asked for each time, unless the
person's SSH config keeps it (`UseKeychain`, `AddKeysToAgent`). A fetch the app starts by itself
asks nothing and fails as now, so no dialog appears unasked.

Why: [ADR 0228](../0228-the-core-is-pure-and-executors-do-its-io.md) runs the person's git
because it knows their helpers and SSH setup, and a remote that works in their terminal has to
work the same in GitDesk. A store of GitDesk's own is a second place a password lives, which
nothing but GitDesk reads or clears.

To undo: the dialogs and the helper program are removed, and one field leaves the settings every
shell passes; no saved state and no keychain entry is left behind, since GitDesk stored nothing.
A store of GitDesk's own, added later, is a new decision and not an undo.

## Choices in it

1. **No option to store a passphrase,** where GitHub Desktop and Tower have one. It is a limit
   to accept for `docs/limits.md`, or the option is built with a keychain entry of GitDesk's.
2. **Where the typed secret goes** (below): past the machine, so that no log holds it.
3. **Three dialogs, or the password alone.** All three come through one mechanism.

## Decision

### Asking

- **The executors run git with `GIT_ASKPASS` and `SSH_ASKPASS` naming a helper program, and
  `SSH_ASKPASS_REQUIRE=force`.** `GIT_TERMINAL_PROMPT=0` stays. The helper is a small program
  built with the core; git or ssh starts it with the question as its argument and reads the
  answer from its output.
- **The helper asks the executor that runs the command,** through a socket in the temporary
  folder whose path and a number made for this command are in its environment. A helper started
  by another command, or by another program, is refused.
- **The shell names the helper in the settings:** `CoreSettings.askpass`, the absolute path of
  the program in the app's bundle, or null. With null git runs as now and nothing asks, which
  is what the tests of everything else pass.
- **The question reaches the app core as progress of the effect in flight,** as a `Prompt`:
  `credentials` with the host and the username, `passphrase` with the key's path, or `host` with
  the host, the key's type and the fingerprint. The executor reads these from git's and ssh's
  question; one it can't read is `other` with the question's text, shown as it is with one
  field. The app core opens the dialog of the kind, with its words.
- **git asks for a username and then for a password, and the dialog asks for both at once:** the
  executor keeps the password for the second question of the same command and host.
- **A command a task started gets no helper.** `AutoFetch` fails as it does now.

### The secret

- **A secret is no message.** A log holds every message with its data
  ([ADR 0233](../0233-the-log-of-a-session-and-its-replay.md)), and a log is what a bug report
  carries. So the dialog's Password and Passphrase are no fields of a form of the machine: the
  shell draws a secure field and keeps its text.
- **Sign In and Unlock are actions without the text; the shell hands the text to the core by
  `gd_answer_prompt(core, call, step, bytes, len)`,** which gives it to the executor that waits
  and to nothing else. The executor writes it to the helper and overwrites its copy. The
  username is a field of the form like any other, and Trust and Cancel are plain actions.
- **So [ADR 0227](../0227-gitdesk-is-a-zig-core-behind-a-c-abi-with-a-native-shell-per-platform.md)
  holds as written,** but for one sentence: no request, result, view model or saved state holds
  a secret, and the machine declares no error for authentication. "A remote that asks for
  credentials is answered by git's credential helper or SSH agent" becomes "…, and where neither
  answers, by the person in a dialog."
- **A replay asks nothing:** it runs no effect, and the log holds the progress that opened the
  dialog and the action that closed it.

### Ending

- **Cancel cancels the call,** as the Cancel of its progress does: the helper exits with 1 and
  git gives up.
- **A refusal is `Remote.Failed` with git's words,** as now. git tells the helper that stored a
  refused password to forget it, and the next try asks again. Telling a wrong password from
  another refusal is gap bc84047's.

## To try before this is decided

- That git asks `GIT_ASKPASS` only after every credential helper had no answer, and tells the
  helpers the password that worked: a test against git with a helper of the test's.
- That ssh, started by git with no terminal, asks `SSH_ASKPASS` for a passphrase and for a host
  seen for the first time under `SSH_ASKPASS_REQUIRE=force`, and what it does with the oldest
  OpenSSH a shell's system has: a test against a local `sshd`, or a manual check.
- That progress of a `detached` call can open a dialog over its window, and an action there
  reaches the app core while the call runs: a spike on a small machine in `uim/test/`. Where the
  library gets in the way, an issue with the label `friction`, and this proposal says how the
  dialog opens instead.

## Considered options

- **A credential helper of GitDesk's in place of the person's, with its own keychain entries,**
  as GitHub Desktop. Refused by the user on 2026-11-25: it ignores what the person set up, and
  GitDesk has no account whose token it would hand out.
- **The secret as a field of a form and the data of an action.** Every message is in the log
  with its data, and the check of each line hashes the effects asked for: the password would be
  in a bug report, or its hash. Leaving it out needs a type the library's log skips, and a
  format of the log that changes.
- **The shell answers the helper itself, and the core knows of no question.** The words of the
  dialogs, which question is which, and that a task's fetch asks nothing would be written once
  per shell ([ADR 0229](../0229-what-is-the-cores-and-what-is-a-shells.md)).
- **One dialog with git's question as its only words.** It asks twice for one sign-in, and
  shows ssh's seven lines on a new host as a label.

## Consequences

- To undo: the dialogs, the helper program, `gd_answer_prompt` and `CoreSettings.askpass` are
  removed from the core, the header and each shell, and a log recorded with the setting no
  longer replays. Nothing is left on the person's disk or in their keychain.
- A function of the C ABI is written by hand beside those made from the machine
  ([ADR 0232](../0232-the-c-abi-and-the-header.md)).
- The helper is a program per platform, signed with the app (issues 49fdc3d, 9a2801c).
- The core can't say that a password is empty: the shell holds its text. git refuses it.
- Every world of the simulation answers remote effects with a `Prompt` in some of its sessions.
- A person without a credential helper types the password at each command, and one whose SSH
  config keeps no passphrase types that each time.
