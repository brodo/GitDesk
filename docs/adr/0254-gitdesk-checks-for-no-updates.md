# GitDesk checks for no updates

Someone opens GitDesk › About GitDesk. The window shows the version and a Close button; it has
no Check for Updates, and GitDesk never looks for a newer version by itself. A newer version is
got where GitDesk was got, and replaces the app by hand.

GitHub Desktop checks: its About dialog has Check for Updates, and while it runs it checks in the
background at its start and every four hours (`UpdateCheckInterval` of `app/src/ui/app.tsx`),
against a feed of its signed releases that Squirrel downloads and installs, with "Quit and
Install Update" once one is ready (`app/src/ui/about/about.tsx`, `app/src/ui/lib/update-store.ts`).
It checks for none on Linux, and none in a build of development, whose About dialog says it
"will not receive any updates". Tower checks too: the Tower menu has the command, and the
settings have an Updates tab with a stable and a beta channel
([Tower's help, beta updates](https://www.git-tower.com/help/guides/faq-and-tips/faq/beta-updates/mac)).

Decided: GitDesk checks for no updates. A check needs releases to check against, published and
signed so that what it installs can be trusted, and signing the app is no task: the user decided
on 2026-11-26 to remove the check. GitDesk is, in this respect, as GitHub Desktop's build of
development is.

To undo: the action of About, its operation and its effect come back, with the shell's side of
the effect and a feed of signed releases to check against; a case is added again to what a
shell says it can do, which changes the settings a shell passes to the core, so every shell
and the header change with it.

## Decision

- **The About window offers Close alone.** Its model, `AboutModel`, holds its notice and
  nothing of a check; its title and the version are texts of the machine.
- **The machine has no action, operation or effect for a check:** no `about.checkForUpdates`,
  no `Op.CheckForUpdates`, no `Updates.Check`, and no condition `shellChecksForUpdates`.
- **What a shell says it can do has no case for updates:** `ShellCan` is `installCLI`, `notify`
  and `chooseProgram` (docs/adr/index.md#0175 for the rest of it), and `gd_ShellCan` in the
  header likewise.

## Considered options

- **Keep the check, offered to a shell that names `checkForUpdates`.** It was so, and the macOS
  shell named it not: the machine, the fake git, the journeys and the simulation carried an
  operation and an effect no shell runs, and the simulation's world answered a check of nothing.
- **Check a feed of unsigned releases.** An update installed from it can't be told from one that
  was tampered with, and macOS's Gatekeeper refuses an unsigned app downloaded from the web.
- **Open the page of the releases from About.** It needs a page of releases to open, which there
  is none of while nothing is released.

## Consequences

- To undo: as above; a shell, the header and the settings a shell passes change with it.
- A person learns of a new version only where they got GitDesk. GitHub Desktop has no such limit
  ([docs/limits.md](../limits.md)).
- The simulation has one effect fewer for its worlds to answer, and the coverage of the machine
  one action, operation and effect fewer.
