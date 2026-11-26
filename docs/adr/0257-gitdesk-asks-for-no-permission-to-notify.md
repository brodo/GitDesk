# GitDesk asks for no permission to notify

Someone opens GitDesk › Settings…. The window has the sections Integrations, Git and Prompts;
it has no Notifications and no Grant permission, and GitDesk never asks macOS for leave to show a
notification. GitDesk shows none: nothing it does ends in a notification of the system.

GitHub Desktop has a Notifications section in its settings, with "Enable notifications" and,
where the system has not decided yet, a link that asks for the permission
(`app/src/ui/preferences/notifications.tsx` of `desktop/desktop`). What it notifies about is all
of pull requests on GitHub: checks that failed, a review submitted and a comment on a pull
request, each an event of GitHub's that `app/src/lib/stores/notifications-store.ts` turns into a
notification (`handleChecksFailedEvent`, `handlePullRequestReviewSubmitEvent`,
`handlePullRequestCommentEvent`). GitDesk has no account on GitHub and no pull requests, so it has
none of these events.

Decided: GitDesk asks for no permission to notify while it shows no notification. The user
decided so on 2026-11-26: the action, its effect and the settings' section go until there is
something to notify about. A permission asked for nothing is a dialog of the system a person has
to answer for no use, and a section of the settings that changes nothing.

To undo: bring the effect back, with the action of the settings that runs it, its operation, the
section of the settings and the shell's side of the effect; a case is added again to what a
shell says it can do, which changes the settings a shell passes to the core, so every shell and
the header change with it.

## Decision

- **The settings have no section of notifications.** `SettingsSection` is `integrations`, `git`
  and `prompts`, and `FormDialogModel.sections` of `AppSettingsDialog` lists the three whatever
  the shell can do.
- **The machine has no action, operation or effect for the permission:** no
  `notifications.grantPermission`, no `Op.RequestNotificationPermission`, no
  `Notifications.RequestPermission`, and no condition `shellNotifies`.
- **What a shell says it can do has no case for notifications:** `ShellCan` is `installCLI` and
  `chooseProgram` (docs/adr/index.md#0175 for the rest of it), and `gd_ShellCan` in the header
  likewise.
- **A saved state that holds a field of notifications reads,** as a field GitDesk doesn't know
  is skipped (`src/exec/store.zig`, "a file without settings has the defaults, and one with some
  has the rest by default"). GitDesk never wrote one: the section held only the button.

## Considered options

- **Keep the permission, offered to a shell that names `notify`.** It was so, and the macOS shell
  named it not: the machine, the fake git, the journeys and the simulation carried an action, an
  operation and an effect no shell runs, for notifications nothing shows.
- **Ask for the permission at the first start.** It asks a person to decide on what GitDesk
  never does.
- **Notify of what GitDesk does now, such as a fetch that brought commits or a push that
  ended.** GitHub Desktop notifies of none of these, and choosing what is worth a notification is
  a decision of its own, to be made where it is wanted.

## Consequences

- To undo: as above; a shell, the header and the settings a shell passes change with it.
- The simulation has one effect fewer for its worlds to answer, and the coverage of the machine
  one action, operation and effect fewer.
- A replay log whose settings name `notify` among `can` names a case GitDesk doesn't know; no
  shell named it, so no log on disk does.
