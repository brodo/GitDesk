# A command line tool opens a repository and its views in GitDesk

## What a person sees

**What happens now.** GitDesk is started from the Finder or the Dock, and a repository is opened
through its windows: the list of repositories, File › Add Local Repository…, Clone, New. A
terminal starts neither: there is no command, `open -a GitDesk .` starts the app or brings it
forward and opens nothing, and a folder dropped on the app's icon in the Dock is not taken.

**What GitHub Desktop and Tower do.**

- *GitHub Desktop* has GitHub Desktop › Install Command Line Tool…, which links
  `/usr/local/bin/github` to a script in the app, first without a password and then with the
  administrator's, and says the tool is installed. `github` opens the repository of the current
  folder, `github open <path>` (or `github <path>`) another one, and `github clone [-b branch]
  <url>` the clone dialog with the URL, `owner/name` meaning GitHub's. A folder that is in the
  list, or a subfolder of one, selects that repository; a worktree of one switches to it; any
  other folder opens the Add Repository dialog with the folder filled in, which offers to create
  a repository where there is none. It has no command for a view. A folder dropped on its Dock
  icon is opened the same way.
- *Tower* has Settings › Integration › Tower Command Line Tool › Install, which links
  `/usr/local/bin/gittower` to a program in the app, asking for the administrator's password
  where macOS needs it, and never replaces a file it did not make. `gittower .` or
  `gittower <path>` opens the repository of a folder or of a file in it, and offers to create one
  where there is none. With a command it opens a view: `history [branch|tag|file]`,
  `commit <revision>` (History with the commit selected), `blame <file>`, `working-copy`,
  `stashes`, `branches-review`, `pull-requests`, `settings`, `clone <url>`; `open <folder>`
  opens a folder named like a command, `-C <path>` names the repository, and `--help` and
  `--version` say what it is. A command that can't be done exits with a code other than 0 and
  says why.

## Decision

- GitDesk › **Install Command Line Tool…**, after Settings…, as GitHub Desktop places it, makes
  `/usr/local/bin/gitdesk` a link to the tool inside the app, and the folder where a Mac has none
  yet. It tries without a password first; where macOS needs one, the system's dialog asks for
  the administrator's. Then an alert says *The command line tool `gitdesk` is installed in
  /usr/local/bin.* A file there that is no link into a GitDesk app is not replaced: the alert
  says what is there. Moving the app breaks the link, and the item installs it again.
- In a terminal:

  | Command                        | What GitDesk shows                                         |
  | ------------------------------ | ---------------------------------------------------------- |
  | `gitdesk` or `gitdesk <path>`  | the repository of the folder, or of the file, in its window |
  | `gitdesk open <path>`          | the same, for a folder named like a command                |
  | `gitdesk history [<branch>]`   | its History, of the branch checked out or of the one named |
  | `gitdesk commit <revision>`    | its History with the commit selected                       |
  | `gitdesk clone <url>`          | the Clone dialog with the URL filled in                    |
  | `gitdesk -C <path> <command>`  | the command in the repository of that folder               |
  | `gitdesk --help`, `--version`  | prints the usage, or the version of the app it belongs to  |

  A file's blame is left out: GitDesk has no view of it yet. `gitdesk blame` is added with that
  view, in Tower's form.
- The repository's window comes to the front where it is open; otherwise the repository opens in
  a window of its own, as a document opened from outside does on macOS. A folder that is not in
  the list opens the Add Local Repository dialog with the folder filled in, as in GitHub
  Desktop, whose "create a repository" stays where there is none. A folder inside a repository
  opens that repository; a linked worktree of one in the list opens in that repository's window.
- A branch that doesn't exist, or a revision that names no commit, shows the window's error, as
  an action that failed does: *There is no branch "feature/x" in my-app.* A commit that is not
  in the history of the branch checked out is shown in the history of a local branch that holds
  it, and one that no local branch holds is the error *No branch holds the commit 1a2b3c4.*
- The tool exits with 0 once GitDesk has taken the request, which starts GitDesk where it is not
  running, and prints only what goes wrong before that: a command it doesn't know, a path that
  doesn't exist, an app it can't reach. What the repository holds is said in GitDesk's window,
  not in the terminal.
- `open -a GitDesk <folder>` and a folder dropped on the app's icon in the Dock open it as
  `gitdesk <folder>` does.

**Why.** The install is the one both apps have, in GitHub Desktop's place and with its words;
`/usr/local/bin` is on the path of every shell of a Mac from the start. The commands are Tower's
names, of which GitDesk takes those it has a view for, and GitHub Desktop's `clone`, which both
have; a script written for `gittower history` reads the same with `gitdesk`. The core says what a
folder holds and what a revision names, as it does for every other way in, so the tool runs no
git and decides nothing; Tower's exit codes for those are what that costs.

**What it costs to undo.** The commands and their arguments are what people script against:
a name changed or taken out breaks their scripts, and a command added later is free. The link in
`/usr/local/bin` stays on the Macs where it was made, pointing into the app; a GitDesk without
the tool leaves it dangling until the person removes it. The settings a shell passes get the
tool's path. The request from the tool to the app is GitDesk's own, between two programs of one
bundle, and changes with them.

## What macOS was tried for

A throwaway AppKit app, built with `swiftc` in the scratch space and registered with
`lsregister`, logged what its delegate received, on macOS 27.2:

- `open -a <app> <folder>`, while the app ran and at its start, reaches
  `application(_:open:)` with the folder as a `file://` URL, though the app declares no type of
  document.
- `open -a <app> <url>`, while it ran and at its start, reaches `application(_:open:)` with the
  URL as given, `x-…://commit?path=%2Ftmp&rev=HEAD~3`, also for a scheme no app claims: naming
  the app by its path sends it the URL whatever Launch Services binds the scheme to.
- At the start, `application(_:open:)` comes after `applicationWillFinishLaunching` and before
  `applicationDidFinishLaunching`, where GitDesk's shell makes its core.
- `open -a <app> <folder> --args …` to an app that runs drops the arguments: they reach a process
  only at its start.
- `open <url>` and `open -b <id> <url>` found no app for the app registered from the temporary
  folder, though `lsregister -dump` lists its scheme: a scheme's binding is Launch Services'
  choice, which `open -a` by path doesn't ask.

## The machine and the types

- **The tool** is a Zig program of its own, `cli/gitdesk.zig`, built by `build.zig` as the
  askpass helper is and copied by `shells/macos/build.sh` to `Contents/Helpers/gitdesk`. It
  parses its arguments, makes the path absolute against its working folder, writes the request
  as a URL, `x-gitdesk://open?path=<path>&show=history|commit&ref=<branch or revision>` or
  `x-gitdesk://clone?url=<url>`, percent-encoded, finds the app it belongs to from its own path
  with the link resolved (`std.process.executablePath`), and runs
  `/usr/bin/open -a <GitDesk.app> <url>`, whose exit code it takes.
- **The shell** implements `application(_:open:)`: a `file://` URL is sent as the app's action
  `app.openFolder` with the path (`t.Path`), any other URL as `app.openRequest` with its text
  (`t.OutsideRequest { url }`). What comes before the core is made waits in the delegate, and
  what comes while the start runs waits in the shell until the core's event offers
  `app.openRequest` and `app.openFolder`, and is sent then. The app's Info.plist claims no scheme (`CFBundleURLTypes`),
  so no other app or page sends it one, and declares folders a type of document it views
  (`CFBundleDocumentTypes` with `public.folder`, the role `Viewer`), so that the Dock takes one
  dropped on the icon. The menu item sends `commandLineTool.install`, a global action
  of the window in front, over which its dialog opens.
- **The core parses the request**: `app.openRequest` reads the URL (`src/app/`), and a URL it
  can't read is the app's error. `Op.OpenFromOutside` resolves the folder to its working tree
  (`git rev-parse --show-toplevel` in it, or in a file's folder) and, for `commit`, the
  revision to a commit (`git rev-parse --verify <rev>^{commit}`), with the local branches that
  hold it where the branch checked out doesn't (`git branch --contains`), or a branch to its ref,
  by a new call of the executors, `Git.Locate`. Its routes: the repository open in a window, to
  `Front.Route` and then the view; one of the list, `.open(.Repository)` with its path, then
  `area.select` with `history` and the branch's history or the commit selected (`commit.select`,
  loading pages of the history until the commit is in them); a folder that is no repository of
  the list, a window of no repository with `AddLocalRepositoryDialog` started at the folder.
  `app.openFolder` is `app.openRequest` with `show` left out. The core offers neither while
  the start runs: the shell holds what comes then, as above.
- **The install** is an effect of the executors, `CommandLineTool.Install { tool, link }`: the
  link is `/usr/local/bin/gitdesk`, the tool the path the shell names in `gd_settings`, a new
  field `commandLineTool` (null where the app ships none, as in the tests). It makes the link
  with `symlink`; refused for want of the right, it runs
  `/usr/bin/osascript -e 'do shell script "…" with administrator privileges'`, which shows the
  system's dialog for the administrator's password. A file there that is not a link into a
  `GitDesk.app` is reported, not replaced. Its result is a dialog of the app's,
  `CommandLineToolInstalledDialog`, with the path or the reason.
- **The simulation's worlds** implement `Git.Locate` and `CommandLineTool.Install`: every world
  gets the two calls.

## Consequences

- To undo: the commands and arguments of `gitdesk` are an interface people's scripts call, which
  a change breaks; `gd_settings` loses `commandLineTool`, which every shell passes; every world of
  the simulator drops `Git.Locate` and `CommandLineTool.Install`; the links in `/usr/local/bin`
  stay on the Macs where they were made.
- The request of the tool is a URL only the app reads: its form changes with the tool, which is
  of the same bundle, so no two versions of them meet but where a link points at another copy of
  the app.
- A folder from the Dock or from `open -a` opens as one from the tool does.
- The tool says nothing of what the core found: a script learns whether the repository opened
  from the window, not from the exit code.
- The link points at the app where it was installed from: a build of `zig build run` installed
  from `shells/macos/.build` is what the tool starts until it is installed again from another.

## Considered options

- **`open -a GitDesk --args …`, as GitHub Desktop's tool starts a new instance with `-n` and
  arguments that the running one takes over.** Refused: macOS drops the arguments of an app that
  runs (tried above), and a second GitDesk process would need a channel of its own to the first,
  and would make a second core of one saved state until it handed over.
- **A URL scheme claimed in Info.plist, opened with `open x-gitdesk://…`.** Refused: any app or
  web page could then send GitDesk requests, which a page in a browser would use to open the Add
  dialog on a folder; Launch Services picks which copy of GitDesk takes the scheme, a build or
  the app installed, where naming the bundle reaches the app the tool belongs to. Claiming one
  for links from the web is a decision of its own, with GitHub Desktop's `x-github-client`.
- **An Apple Event of GitDesk's own class, with a reply.** Refused: the reply would let the tool
  exit with the core's answer, as Tower's does, but it waits on the core's start and its git, and
  is more of the shell's code than the URL that `application(_:open:)` takes.
- **A socket the app listens on.** Refused: a listener is IO the core would run all session, a
  tool that finds no app still has to start it, and the socket's file is one more on disk.
- **The tool runs git to check the folder and the revision, and exits with Tower's codes.**
  Refused: what a folder holds is the core's to say, through its executors; two readings of it
  could differ.
- **A script, as GitHub Desktop's `github.sh`.** Refused: percent-encoding a path and resolving
  the link in `sh` needs `perl` or `python`, which GitHub Desktop calls for it; a Zig program is
  built as the askpass helper is.
- **The link in `~/.local/bin` or `~/bin`, which needs no password.** Refused as the default:
  neither is on the path of a Mac's shell from the start. Tower's help gives it as the way for a
  person who is no administrator, by `ln -sfn` in the terminal, which works the same for
  GitDesk.
- **A file in `/etc/paths.d` naming `Contents/Helpers`.** Refused: it needs the password too,
  and reaches only shells started after it.
- **Opening the repository in the window in front, replacing the one there.** Refused: the
  person typed in a terminal and is looking at no window; the repository a window showed would
  go away unasked.
- **Tower's other commands** (`working-copy`, `stashes`, `settings`, `branches-review`,
  `pull-requests`, `--new-window`, `--new-tab`) and GitHub Desktop's `-b <branch>` of `clone`.
  Left out, not refused: each is a command added later without breaking a script; a repository
  opens in its own window already.
