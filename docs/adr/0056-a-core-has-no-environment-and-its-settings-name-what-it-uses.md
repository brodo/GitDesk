# A core has no environment, and its settings name what it uses

A core is handed no environment as a whole. What it uses of the shell's environment is named,
field by field, in its settings, and the `Io` of a core holds none on any platform.

- **`<p>_create` takes the settings and nothing else.** The library knows no environment: the
  second argument of `<p>_create`, `readEnviron` and the map a project is created with go, and
  the core's `Io.Threaded` is created without one, so a child gets only the `environ_map` a
  project passes.
- **A project's settings have a field for each thing it uses.** GitDesk's hold the folder of
  the app's state and the git program, both required, and what git runs with
  (`gitEnvironment`): the search path on which git finds the programs it starts, the home
  folder, the user's name, the folder for temporary files, the socket of the SSH agent, the
  config home of XDG, and on Windows the user's folder, `APPDATA`, `LOCALAPPDATA`, the system
  root and `PROGRAMDATA`. Each of those is optional text. Its doc comment in `CoreSettings` and
  a table in docs/architecture.md say which variable of which platform a shell reads it from.
- **A field is the same variable on every platform it has one,** with two exceptions: the
  user's name is `USER` on macOS and Linux and `USERNAME` on Windows, and the folder for
  temporary files `TMPDIR` there and `TEMP` and `TMP` on Windows. A field of Windows only is
  ignored elsewhere, and a field that is unset leaves its variable out.
- **The folder of the app's state is always named by the shell,** which knows where its
  platform keeps the data of an app. The core works no folder out from `HOME`, `APPDATA` or
  `XDG_STATE_HOME`.
- **A child gets exactly what the settings name, and what GitDesk sets on purpose**
  ([ADR 0042](0042-executors-run-the-git-command-line.md)). Nothing else of the shell's
  environment reaches git.
- **The shell names the git program** by its absolute path, and the core starts that file. The
  core searches no path: it starts the file with `.exe = .{ .path = cwd }` of
  `std.process.spawn`, so the lookup of the standard library, which reads the search path of
  the process, is not used, and Windows needs no rule of its own. Each platform has its own
  place to look, and which git to run is a choice a user can be given.

## Considered options

- **The whole environment as an argument.** The core then holds variables
  it never uses and passes them on to git, the `Io` has to carry them to find a program, which
  it can't on Windows, and an entry that is not text or has no name needs a rule.
- **The whole environment, filtered by a list in the core.** A shell stays one line, and what
  the core uses is a list of names in an executor that no header shows.
- **A list of name and value pairs in the settings.** It needs no new field for a new variable,
  and says as little as the whole environment about what the core uses.
- **The core finds git on the search path of its settings.** One lookup serves three shells.
  The search path of an app started from the Finder or the Start menu is short and often
  lacks git, and the core would hold a search it needs for nothing else.

## Consequences

- A variable git or one of its helpers needs and the settings don't name doesn't reach it: a
  proxy, `GNUPGHOME`, an askpass program. Each gets a field when GitDesk supports it.
- A shell fills one field per variable, by hand, and a field it forgets is empty: git then runs
  without it and says what it misses.
- The tests through the C functions fill the settings and build no array of strings.
- A shell looks for git the way its platform does: the macOS shell names the first executable
  `git` in an absolute folder of its own `PATH`, else `/usr/bin/git`. An app started from the
  Finder has `/usr/bin` first on its `PATH`, so it gets `/usr/bin/git`; one started from a
  terminal gets the git the user runs there.
- A git program that is missing at the named path fails every git operation with one error,
  `GitNotFound`; a relative path, or a folder of the state that is relative, fails
  `gd_create`.
- `/usr/bin/git` on macOS, the shim of the Xcode tools, runs with none of the fields set. git
  needs the home folder, or the config home, to read and write the global config, and the
  search path for an alias or a hook that runs a program by its name.
- No field turns off the system config of git, so the tests and `smoke.sh` read it: they keep
  away from the user's global config with a home and a config home in a scratch folder.
