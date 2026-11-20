# The settings say where the help is, and the core turns a topic into a place

## What a person sees

- **Now:** the Help menu has no item of GitDesk's. There is no guide, no page of the keyboard
  shortcuts, and no place to report an issue to.
- **GitHub Desktop:** its Help menu has Report Issue…, Contact GitHub Support…, Show User
  Guides and Show Keyboard Shortcuts, each of which opens a page on the web (on github.com and
  docs.github.com), and Show Logs in Finder, which shows the folder of the logs
  (`app/src/main-process/menu/build-default-menu.ts` of `desktop/desktop`).
- **Tower:** its help is pages on git-tower.com; no page found says what its Help menu opens.
- **Recommended:** Help › GitDesk Help, Keyboard Shortcuts and Report an Issue open pages
  that come with the app and need no network, since GitDesk has no website; Show Logs shows
  the folder of the logs. No item for support. An item whose page or folder the app doesn't
  have is not in the menu.
- **The other way,** as GitHub Desktop: the items open pages on the web. It needs a site of
  GitDesk's, and a place on the web where issues are reported.
- **To undo:** hard. Where the pages and the logs are is a setting every shell passes.

What is asked of the user: pages with the app, or a site; and where an issue is reported.

## In the code

The machine has `help.open`, a global action whose payload `t.HelpOpen` names a `HelpTopic`:
`reportIssue`, `contactSupport`, `userGuides`, `keyboardShortcuts` or `logs`. It leads to
`Op.OpenExternal`, whose request is `OpenRequest.help` with the topic and nothing else
([ADR 0040](../index.md#0040)). No page, URL or folder of GitDesk's
help exists, GitDesk has no website, and the core is told of none. A topic has no words for an
item of the Help menu. The macOS shell has no Help menu item of the app, and fails the request
as `Shell.Unsupported`: the action is offered and always ends in an error.

## Decision

- **GitDesk's help is pages shipped with the app.** They are HTML files, one per topic, in the
  folder `help/` of the repository, with no script and nothing fetched from elsewhere. A shell
  copies them into its bundle. The page of the keyboard shortcuts is each shell's, in
  `shells/<platform>/help/`, since the keys are the platform's and the shell's; the shell puts
  it beside the others under the same name.
- **The settings say where the pages are:** `CoreSettings.help`, a `?HelpPages`, a union of
  `folder`, the absolute folder the shell installed them in, and `web`, the address of a
  folder of them on the web, ending in `/`. A shell that ships the pages names the folder. One
  built to read them from a server names the address; GitDesk names none of its own, and the
  setting carries whatever address the shell is built with. A folder that is not absolute, or
  an address that doesn't end in `/`, fails `gd_create`, as a relative `stateDir` does
  ([ADR 0056](../index.md#0056)).
- **The core turns a topic into a place.** `HelpTopic.page` names the file of each topic:
  `user-guide.html`, `keyboard-shortcuts.html`, `report-an-issue.html`. The app core joins it
  to the setting, and the request of `help.open` is `OpenRequest.help`, a `HelpPage`: the topic
  and a `HelpPlace`, `file` with the absolute path, or `url` with the address. The shell opens
  a file with the default program of its type and an address in the browser, and holds no
  table of topics.
- **The topics are the pages:** `HelpTopic` is `userGuide`, `keyboardShortcuts` and
  `reportIssue`. GitDesk has no support beside its issues, so `contactSupport` goes. The page
  of an issue says where issues are reported and what a report needs; that is the page's text,
  not the core's.
- **The logs are not a topic:** `logs.show`, a global action of its own, shows the folder of
  the logs in the file manager, as `OpenRequest.fileManager` with its path. Where a log goes is
  the shell's
  ([ADR 0160](../index.md#0160)), so
  the settings name the folder: `CoreSettings.logs`, an absolute path or null.
- **What the settings don't name is not offered,** as
  [ADR 0175](../index.md#0175) has it
  for what a shell can't do: `help.open` while `help` is set, the condition `hasHelp`,
  and `logs.show` while `logs` is set, the condition `hasLogs`. The live state's `app` carries
  both, from the settings the app core is created with. A shell without the help names none,
  and draws the items as the event offers them. `Shell.Unsupported` is no answer to either.
- **The core words the Help menu's items:** `HelpTopic.text`, "GitDesk Help", "Keyboard
  Shortcuts" and "Report an Issue", and the text `show_logs`, "Show Logs". The Help menu is the
  platform's and so is its search field
  ([ADR 0098](../index.md#0098)); its items of the app are these, a pick
  sends `help.open` with the topic, or `logs.show`. The macOS shell's standard "GitDesk Help"
  item is the item of `userGuide`.
- **A page that is not there fails as a file that is not there:** `Path.Missing`, which the
  core words as the help it could not open, "Couldn't open the keyboard shortcuts: it is not
  there any more." An address the browser can't reach is the browser's to say.

## Considered options

- **The shell holds a table of topics,** a page or an address for each. A rule and a list in
  every shell, and the request would name a topic only the shell can turn into a place.
- **A URL base alone.** GitDesk has no site, and help that needs the network is no help when
  the network is what fails.
- **Pages alone, with no address.** A build that keeps its pages on a server, as a package of
  a distribution may, would have to ship them as files all the same.
- **Both, the folder first and the address where a page is missing.** A rule of which wins,
  for a case nobody builds.
- **The core holds the pages and hands them over as text,** a page in the request. The shell
  would write a file to open it, and the core would carry a site in its binary.
- **A help book of the platform,** Apple Help on macOS. Each platform's own format, written
  three times.
- **Keep `contactSupport`,** a page of its own. It would say what the page of an issue says.
- **The logs as a topic of the help,** with the folder in `HelpPages`. The folder of the logs
  is not a page, nor where the pages are, and a shell may keep logs and ship no help.
- **One key page for every shell,** with the keys of each platform. A shell sets its keys,
  and the page would be a table of three shells kept apart from them.

## Consequences

- To undo: hard. `CoreSettings` is what every shell passes, and it gains two fields; the pages
  are files every shell ships.
- `src/types.zig`: `CoreSettings` gains `help` and `logs`; `HelpPages`, `HelpPage` and
  `HelpPlace` are new; `HelpTopic` loses `contactSupport` and `logs`, `userGuides` is
  `userGuide`, and it gains `text` and `page`; `OpenRequest.help` holds a `HelpPage`. The header has them all.
- `src/core.zig` checks the two settings and creates the app core with them; the app core
  takes what it is created with, as ADR 0175 has it take `can`. The first line of a log holds
  them with the other settings.
- `src/machine.zig` gains `logs.show`, `hasHelp` and `hasLogs`; `src/app/requests.zig` builds
  the place; `src/app/texts.zig` words a failure to open a page by its topic; `src/texts.zig`
  has `show_logs`.
- `help/` holds the pages of the user guide and of reporting an issue, and
  `shells/macos/help/` the page of the macOS keys; the build of the macOS shell copies both
  into `Contents/Resources/help`. CLAUDE.md and README.md name the folder.
- The macOS shell passes the folder, draws the three items of the Help menu, and opens a
  `HelpPlace`. It keeps no folder of logs: it records only to the file `GITDESK_RECORD` names,
  so it names no `logs`, and "Show Logs" is not offered there.
- The journeys open each topic with the help set and find its path, and find neither action
  offered without it; the simulation runs with both set.
- ADR 0040 says that the request of the help holds its place; `docs/architecture.md` lists the
  settings and the cases of `OpenRequest`.
- In TODO.md the line of `help.open` under what a person can't reach goes, and an entry says
  that the macOS shell keeps no folder of logs.

Unproven, and spiked first: that `NSWorkspace` opens an HTML file of the bundle in the browser
as the default program of its type, and that the macOS Help menu takes the core's items in
place of its standard one while it keeps the search field.
