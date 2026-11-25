# A setting turns git's system config off

Someone runs GitDesk's tests, or its smoke test, on a Mac with Apple's git. Each test has a
home folder of its own with an empty git config, so that what the person has configured takes
no part. Apple's git reads one more config, which ships beside the program and says to use the
keychain for passwords. So a test of a remote that wants a password is answered from the
person's own keychain, or saves a test's password into it, and passes or fails by what is in
there. A test of a dialog of GitDesk's that asks for a password never sees the dialog on such a
Mac.

GitHub Desktop ships its own git, whose system config is its own, and has no such setting.
Tower runs the system's git with its system config. Neither answers this: it is a question of
GitDesk's tests, and no person who uses the app sees the setting.

The tests and the smoke test tell GitDesk to run git without its system config, and the app a
person starts says nothing and runs git with it. The system config is the one thing of the
machine a test runs on that a home folder of the test's own does not rule out.

To undo: the field leaves the settings, the header and each shell, and every log recorded with
it reads as nothing, since a log's first line holds the settings.

## Tried

With `/Applications/Xcode.app/Contents/Developer/usr/bin/git`, whose
`share/git-core/gitconfig` holds `credential.helper=osxkeychain`:

- `GIT_CONFIG_NOSYSTEM=1 git config --list` lists no `credential.helper`.
- `GIT_CONFIG_SYSTEM=/dev/null git config --list` still lists it: that variable moves
  `/etc/gitconfig` and not the config beside the program.

The test "git reads no system config with the settings of the sandbox, only the config in its
folder" of [test/exec_test.zig](../../test/exec_test.zig) holds it against the git the tests
find: a system config that `GIT_CONFIG_SYSTEM` names is read without the variable and not with
it, and git with the sandbox's settings lists no config from outside the sandbox.

## Decision

- **`GitEnvironment` has a field `noSystemConfig`, optional text, whose variable is
  `GIT_CONFIG_NOSYSTEM` on every platform.** It is a variable git runs with like the others of
  `CoreSettings.gitEnvironment` ([ADR 0228](0228-the-core-is-pure-and-executors-do-its-io.md)):
  null leaves it out, and the executors' table of variables names it, with no code of its own.
- **A shell copies it from its own environment, as it copies `XDG_CONFIG_HOME`.** The macOS
  shell reads `GIT_CONFIG_NOSYSTEM`; `shells/macos/smoke.sh` exports it as `1`, and
  `test/sandbox.zig` sets the field to `1`. An app started from the Finder has no such variable
  and passes null.
- **It is no setting of the app's.** The Settings window has none for it, and the core's saved
  state holds none: it is the process's alone
  ([ADR 0229](0229-what-is-the-cores-and-what-is-a-shells.md)).

## Considered options

- **A field that names the system config's file (`GIT_CONFIG_SYSTEM`).** It does not turn off
  the config of Apple's git (above).
- **`GIT_CONFIG_NOSYSTEM=1` among what the executors always set.** The app would then ignore a
  system config the person or their administrator wrote, and the credential helper Apple's git
  gets from it: a remote that works in a terminal would ask for a password in GitDesk.
- **A boolean of `CoreSettings`.** The executors would need code for one variable, where
  `gitEnvironment` already says which variables git runs with.
- **`-c credential.helper=` on every command of a test.** It rules out one key and not the next
  one a system config holds, and the app under the smoke test runs the commands, not the test.

## Consequences

- To undo: the field leaves `gd_settings`, the header and each shell, and a log recorded with it
  no longer replays.
- A person who starts the app from a terminal with `GIT_CONFIG_NOSYSTEM=1` set gets a git
  without its system config, as their git in that terminal does.
- Everything else the system config holds is off with it. Apple's names `init.defaultBranch`
  too, so the tests' and the smoke test's global config names the branch, and a repository
  GitDesk creates starts on the branch the global config names, else on `main`, whatever the
  system config says ([docs/decisions.md](../decisions.md)).
- A system config that differs is ruled out as the cause of the two tests that fail on Linux
  (gap 710d321).
