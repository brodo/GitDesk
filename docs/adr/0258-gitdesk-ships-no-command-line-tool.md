# GitDesk ships no command-line tool

Someone opens the GitDesk menu. It has About GitDesk, Settings…, the Hide items and Quit
GitDesk; it has no Install Command Line Tool…, and no command of GitDesk's is put on the search
path. A repository is opened from the app itself: its list of repositories, Add Local
Repository… or Clone Repository….

GitHub Desktop ships `github`, a script in its bundle, and its app menu has "Install Command Line
Tool…" (`install-cli` in `app/src/main-process/menu/build-default-menu.ts` of `desktop/desktop`),
which links `/usr/local/bin/github` to the script, asking for an administrator's leave where the
folder isn't the user's to write (`installCLI` in `app/src/ui/lib/install-cli.ts`), and then says
"Command Line Tool Installed" with the path (`app/src/ui/cli-installed/cli-installed.tsx`). The
tool opens the current folder or a path in the app, or clones a URL
(`app/src/cli/main.ts`: `github`, `github open [path]`, `github clone [-b branch] <url>`). GitDesk
leaves all of it out: the menu item, the link and its dialog, and the tool.

Decided: GitDesk ships no command-line tool. The user decided so on 2026-11-26: the action, its
operation, its effect and the case of what a shell can do go. A menu item that installs a tool
GitDesk doesn't have would offer what can't work.

To undo: bring the effect back, with the action of the menu that runs it and its operation, and
build the tool, which a shell ships and links; a case is added again to what a shell says it can
do, which changes the settings a shell passes to the core, so every shell and the header change
with it.

## Decision

- **The menu bar has no Install Command Line Tool….** The machine has no action, operation or
  effect for it: no `app.cli.install`, no `Op.InstallCLI`, no `CLI.Install`, no condition
  `shellInstallsCLI`, and no error title or words of a failed install.
- **What a shell says it can do has no case for a command-line tool:** `ShellCan` is
  `chooseProgram` alone (docs/adr/index.md#0175 for the rest of it), and `gd_ShellCan` in the
  header likewise, whose one case is 0. `can` stays a set of `ShellCan`: a case for what a shell
  may lack is added to it, and its shape is what a shell passes.
- **No saved state names it:** the store keeps nothing of what a shell can do, which comes with
  the settings at each start.

## Considered options

- **Build the tool, as GitHub Desktop ships `github`: `gitdesk <path>` opens that repository in
  the app.** The user weighed it on 2026-11-26 and decided against it: it is a program of its own
  to ship, link with leave to write to `/usr/local/bin`, and keep in step with the app.
- **Keep the action, offered to a shell that names `installCLI`.** It was so, and no shell named
  it: the machine, the fake git, the journeys and the simulation carried an action, an operation
  and an effect no shell runs, for a tool that doesn't exist.

## Consequences

- To undo: as above; a shell, the header and the settings a shell passes change with it.
- The simulation has one effect fewer for its worlds to answer, and the coverage of the machine
  one action, operation and effect fewer.
- A replay log whose settings name `installCLI` among `can` was recorded on another machine: the
  machine's digest covers its actions, operations, effects and the cases of `ShellCan`, so a
  replay refuses such a log before it reads the settings. The macOS shell never named the case.
