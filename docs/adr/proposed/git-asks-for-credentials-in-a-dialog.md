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
2. **Where the typed secret goes** (below): through the machine as the library's secret text,
   which no log holds, as the user chose on 2026-11-25.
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
  is what the tests of everything else pass. A test of the dialogs runs git without its system
  config ([ADR 0250](../0250-a-setting-turns-gits-system-config-off.md)).
- **The question reaches the app core as progress of the effect in flight,** as a `Prompt`:
  `credentials` with the host and the username, `passphrase` with the key's path, or `host` with
  the host, the key's type and the fingerprint. The executor reads these from git's and ssh's
  question; ssh names no more than the first 100 characters of a key's path. One it can't read
  is `other` with the question's text, shown as it is with one field. The app core keeps the
  question from `on_progress`, and the dialog of the kind, with its words, opens over the view
  on top by that view's `requires`: the library opens no view from progress (issue 423cac9).
- **git asks for a username and then for a password, and the dialog asks for both at once:** the
  executor keeps the password for the second question of the same command and host.
- **A command a task started gets no helper.** `AutoFetch` fails as it does now.

### The secret

- **Password and Passphrase are fields of the dialog's form, of the library's secret text,**
  `?uim.Secret` ([ADR 0249](../0249-a-value-says-what-a-log-holds-of-it.md)).
  The log of a session, and every hash in it, holds of them only whether they were empty; the
  shell draws them with the field that hides what is typed. The username is a text like any
  other.
- **The core validates them:** Sign In and Unlock are withheld while the field is empty, with
  the core's words.
- **Sign In and Unlock ask for an effect, `Prompt.Answer`, with the call that waits and the
  secret,** which the executors hand to the helper of that call and overwrite. Trust answers
  "yes" by the same effect, and Cancel cancels the call.
- **[ADR 0227](../0227-gitdesk-is-a-zig-core-behind-a-c-abi-with-a-native-shell-per-platform.md)
  changes in two sentences.** "A remote that asks for credentials is answered by git's
  credential helper or SSH agent" becomes "…, and where neither answers, by the person in a
  dialog." "No request, result, view model or saved state holds a secret" becomes "No result,
  saved state or log holds a secret; a form and the request that answers git hold one until
  git has it." The machine still declares no error for authentication.
- **A replay asks nothing:** it runs no effect, and the log holds the progress that opened the
  dialog and the action that closed it.

### Ending

- **Cancel cancels the call,** as the Cancel of its progress does: the helper exits with 1 and
  git gives up.
- **A refusal is `Remote.Failed` with git's words,** as now. git tells the helper that stored a
  refused password to forget it, and the next try asks again. Telling a wrong password from
  another refusal is gap bc84047's.

## Tried

- **git and its credential helpers,**
  [test/credentials_test.zig](../../../test/credentials_test.zig), against git 2.54 with
  `GIT_TERMINAL_PROMPT=0`, through `git credential fill`, `approve` and `reject` and through
  `git ls-remote` against a remote over HTTP of the test's that answers 401:
  - A helper that knows the answer is asked (`get`), and the program `GIT_ASKPASS` names is not
    started.
  - Where no helper knows it, or there is none, git starts the program once with
    `Username for 'https://example.com': ` and once with
    `Password for 'https://ada@example.com': `, the username typed in the second question. A
    username the URL names is not asked for: `https://bob@example.com/r.git` asks
    `Password for 'https://bob@example.com': ` alone. The question names the scheme, the host
    and the port, and no path: `Username for 'http://127.0.0.1:8080': `.
  - After the remote took them, git tells each helper `store` with the protocol, the host, the
    username and the password typed; after it refused them, `erase` with the same, and fails
    with 128 and `fatal: Authentication failed for 'http://127.0.0.1:<port>/r.git/'`, having
    asked once for each.
  - A program that exits with 1 makes git give up at the first question, with 128 and
    `error: unable to read askpass response from '<program>'` followed by
    `fatal: could not read Username for 'https://example.com': terminal prompts disabled`, the
    second line being all git prints with no program.
- **ssh,** [test/ssh_askpass_test.zig](../../../test/ssh_askpass_test.zig), against OpenSSH 10.3
  (this Mac's `ssh -V`: `OpenSSH_10.3p1, LibreSSL 3.3.6`) started by git with no terminal and
  `SSH_ASKPASS_REQUIRE=force`, fetching from an `sshd` of the test's on the loopback:
  - A host seen for the first time is asked about in four lines:
    ```
    The authenticity of host '[127.0.0.1]:<port> ([127.0.0.1]:<port>)' can't be established.
    ED25519 key fingerprint is: SHA256:<fingerprint>
    This key is not known by any other names.
    Are you sure you want to continue connecting (yes/no/[fingerprint])? 
    ```
    The key's type and its fingerprint are read from the second line. `yes`, or the fingerprint,
    goes on, and ssh prints
    `Warning: Permanently added '[127.0.0.1]:<port>' (ED25519) to the list of known hosts.`; a
    program that exits with 1 fails the fetch with `Host key verification failed.`.
  - A key with a passphrase is asked about as `Enter passphrase for key '<path>': `, with the
    first 100 characters of the key's path and no more. A wrong passphrase is asked for again,
    three times in all, and then the fetch fails with
    `<user>@127.0.0.1: Permission denied (publickey).`; a program that exits with 1 fails it so
    at once.
  - ssh ends each of its lines with a carriage return and a newline; git adds
    `fatal: Could not read from remote repository.` and two lines more, and exits with 128.
  - `SSH_ASKPASS_REQUIRE` is in OpenSSH from 8.4. Without it, as an older ssh has it, ssh asks
    the program only where `DISPLAY` is set and it has no terminal: with no `DISPLAY` the fetch
    fails with `Host key verification failed.` or `Permission denied (publickey).` and the
    program is never started, and with `DISPLAY=:0` it is asked as above. This was tried by
    hand, on OpenSSH 10.3 with the variable unset; no shell's system has an older ssh to try.
- **A dialog from the progress of a call that runs,**
  [uim/test/question_spike_test.zig](../../../uim/test/question_spike_test.zig):
  - The app core keeps the question from `on_progress`, with the call. The library opens no
    view from progress: the dialog opens because the view on top `requires` that nothing is
    asked and names the dialog as where it goes otherwise. Over a view without that `requires`,
    such as another dialog, the question waits until that view closes (issue 423cac9).
  - The dialog's form has a `?uim.Secret` field. Its submit reaches the app core while the call
    runs, and asks, from a concurrent operation, for an effect that names the call and carries
    the secret.
  - The dialog `requires` that the question is asked, so the call's result, or its failure,
    closes it. No action cancels a call (issue 12d30b7): the dialog's Cancel asks for the effect
    with no secret, for the executor to refuse the question, and a shell's `cancel` of the call
    while the dialog is open ends the call as `Cancelled` and closes the dialog.
  - A call a task started is told by its `task`, and opens no dialog.
  - A session with a question answered records and replays with every check agreeing, its log
    holding the question and no part of the secret.

## Considered options

- **A credential helper of GitDesk's in place of the person's, with its own keychain entries,**
  as GitHub Desktop. Refused by the user on 2026-11-25: it ignores what the person set up, and
  GitDesk has no account whose token it would hand out.
- **The secret kept in the shell, and handed to the executors by a function of the C ABI that
  is no message.** Refused by the user on 2026-11-25: the core could not validate the field,
  and each shell would write the door.
- **The secret as a plain text of a form.** Every message is in the log with its data, and the
  check of each line hashes the effects asked for: the password would be in a bug report.
- **The shell answers the helper itself, and the core knows of no question.** The words of the
  dialogs, which question is which, and that a task's fetch asks nothing would be written once
  per shell ([ADR 0229](../0229-what-is-the-cores-and-what-is-a-shells.md)).
- **One dialog with git's question as its only words.** It asks twice for one sign-in, and
  shows ssh's seven lines on a new host as a label.

## Consequences

- To undo: the dialogs, the helper program, `Prompt.Answer` and `CoreSettings.askpass` are
  removed from the core, the header and each shell, and a log recorded with the setting no
  longer replays. Nothing is left on the person's disk or in their keychain.
- The helper is a program per platform, signed with the app (issues 49fdc3d, 9a2801c).
- A secret is in the core's memory from the first key typed until git has it.
- Every world of the simulation answers remote effects with a `Prompt` in some of its sessions.
- A person without a credential helper types the password at each command, and one whose SSH
  config keeps no passphrase types that each time.
