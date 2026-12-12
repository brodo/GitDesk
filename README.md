# GitDesk

GitDesk is a native desktop Git client for macOS, Windows and Linux, modelled on GitHub Desktop.
It is a client for plain git: it works with any remote git can reach, has no account and no
sign-in, and uses no hosting service's API
([ADR 0041](docs/adr/index.md#0041)). All of its logic lives in
one Zig core with headless view models, reached through a small message-passing C ABI. A thin
shell only draws views and reports what the user does:

- macOS: Swift with AppKit
- Windows and Linux: one shell in Zig, drawn with [dvui](https://github.com/david-vanderson/dvui)
  ([ADR 0290](docs/adr/0290-the-windows-and-the-linux-shell-are-one-shell-on-dvui.md))

Issues come from [git-native-issuez](https://github.com/EuroZig/git-native-issuez), a Zig library.

## How it works

The UI is described by a **UI machine**: Zig data, [src/machine.zig](src/machine.zig) with its
areas in [src/machine/](src/machine/), that
declares the views, the actions available in each, the operations they start, where results and
errors lead, and background tasks. The types of the values it describes are plain Zig types,
[src/types.zig](src/types.zig), a file each by role in [src/types/](src/types/). A runtime runs
that machine against GitDesk's app core, which holds the model of repositories and builds
requests, the steps of each operation, view models and form validators. An operation is steps
the app core orders, each asking for one effect: one git command, one read such as the status,
or one change of the saved state ([ADR 0060](docs/adr/index.md#0060)).
The app core is pure: git and the file system are executors injected into it, one per effect,
which run the `git` command line
([ADR 0042](docs/adr/index.md#0042)), and platform effects such as
the clipboard or a folder picker are handed to the shell.

The runtime, the machine format, its checks, the simulator, the core thread and the C ABI form a
reusable library, [uim](https://github.com/brodo/uim), a repository of its own, which GitDesk's
`build.zig.zon` fetches by URL and hash. It has no git-specific names; GitDesk is its first user.

- [docs/architecture.md](docs/architecture.md): How GitDesk uses the library, with a file for
  each area
- [uim's docs/architecture.md](https://github.com/brodo/uim/blob/main/docs/architecture.md): The
  library's architecture
- [uim's docs/ui-machine-format.md](https://github.com/brodo/uim/blob/main/docs/ui-machine-format.md):
  The machine format
- [docs/ux/ui-catalog.md](docs/ux/ui-catalog.md): GitHub Desktop's UI, the names GitDesk
  gives the parts it has, and the parts it leaves out
- [docs/ux/macos-conventions.md](docs/ux/macos-conventions.md): What Apple's guidelines say of
  the components the macOS shell draws, and what GitDesk does with each
- [docs/adr/](docs/adr/): The reasons behind the design, as architecture decision records

## State of the implementation

GitDesk runs on macOS: the onboarding, adding a local repository, its changed files, the diff
of a file, a commit and its undo, the history with the files and the diff of a commit,
branches, merging, rebasing and their conflicts, the stash, and fetch, pull and push. Its
core, a library with a C ABI that a shell links, is further along than the shell.

- **The UI machine** of GitDesk is complete for the UI the catalog names: 89 views, 153 operations,
  107 effects, 30 forms, three background tasks (`AutoFetch`, `ReadChanges` and `ReadHeadFiles`,
  which showing the area Issues starts beside the read of the issues) and three sources:
  `Fetch.Due`, an interval that starts `AutoFetch`; `Folder.Watch`, the executors' watcher of
  the working tree open, which starts `ReadChanges` once for a change from outside, a start
  while it reads running it once more
  ([ADR 0198](docs/adr/index.md#0198)); and
  `Clock.Minute`, which posts `minute` with the time as a working tree opens and each minute
  while it is open ([ADR 0157](docs/adr/index.md#0157),
  [ADR 0158](docs/adr/index.md#0158)). It
  compiles, so it
  passes the library's checks.
- **The uim library in Zig** is written and tested: the machine as Zig data and its checks at
  compile time, the runtime, the simulator, the host (the core thread with executors, shell
  effects, the runs of sources, each on a thread of its own, `uim.host.every` for an interval,
  and cancelling, a quit that runs the machine's quit operation first, whatever blocks, and
  can be withdrawn, and one that waits for the calls that run and says what it waits for) and
  the C ABI. At the close of a window and at a quit, each call stops: its `step` hears how each
  effect ended, and every effect it asks for after is told to stop as it is handed out
  ([ADR 0237](docs/adr/0237-a-call-of-a-window-that-closes-hears-how-its-effect-ended.md)).
  An action may cancel the calls of an operation in its window and go on to a target, offered
  only while one is there to cancel, as a Stop item of a menu or the Stop of "Stop syncing?"
  does; GitDesk's own machine names none
  ([ADR 0273](docs/adr/0273-an-action-cancels-the-calls-of-an-operation.md)).
  A dialog may open by a condition of the model alone, over whatever its window shows, as a
  document changed on disk asks what to do, and closes once the condition stops holding;
  GitDesk's own machine names none
  ([ADR 0274](docs/adr/0274-a-dialog-opens-over-the-window-when-the-model-says-so.md)).
  `uim-gen` writes a C header with a struct for
  every value that crosses the ABI, a C enum for each kind of id, and typed inline functions
  that read and send each value as its struct; a shell keeps each event until it releases it
  ([ADR 0046](docs/adr/index.md#0046)).
  The host numbers each message, a message function returns its number, and each event names
  the message it answers, with who sent it and what it was about
  ([ADR 0199](docs/adr/index.md#0199)).
  A tagged union crosses as a tag and a pointer per case, NULL but for the case the tag names
  ([ADR 0061](docs/adr/index.md#0061)),
  as GitDesk's diff area and the request to open something outside do.
  The app's words are in the core: the machine's texts, every word of an enum's or a union's
  case and every word of a form's field, such as its label, are constants of the header, and a
  view model carries the words with values in them
  ([ADR 0058](docs/adr/index.md#0058),
  [ADR 0263](docs/adr/0263-the-header-has-every-word-of-a-forms-field.md)).
  The library holds the envelope of a form, builds the store an app core keeps the values of
  its forms in, and the app core validates the fields
  ([ADR 0054](docs/adr/index.md#0054)). The core
  works on the machine's Zig types from the app core
  to the executors; a value crosses the ABI as the C struct of its type
  ([ADR 0017](docs/adr/index.md#0017),
  [ADR 0036](docs/adr/index.md#0036)). A hook
  of an app core is called for one operation, view, list or form with the types of that one
  ([ADR 0039](docs/adr/index.md#0039)), and a hook that
  only reads, such as `viewModel`, on a `*const` app core
  ([ADR 0062](docs/adr/index.md#0062)); a call carries
  its request and the action behind it, as one of the actions that can reach its operation,
  and `step` is handed each effect that ended and may refuse its result; what it finds on the
  way it keeps on the call, which the runtime frees when the call ends
  ([ADR 0063](docs/adr/index.md#0063)). In
  `step` the call always has its request, and reads as the call the other hooks get
  ([ADR 0067](docs/adr/index.md#0067)).
  The calls of one subject run one at a time, but for those of an operation that only reads
  it, which run beside the others
  ([ADR 0081](docs/adr/index.md#0081)). Each effect
  a call asks for has its number in the call, which a result, a failure and a progress report
  name with the call's id: one of a step the call has left is refused as stale and dropped by the
  host, and the simulator sends such reports and counts each effect so reported as a point
  ([ADR 0161](docs/adr/index.md#0161)). `send` in Zig
  takes the payload of its action
  ([ADR 0047](docs/adr/index.md#0047)),
  which has one payload type in the whole machine and reaches the app core in the case of its
  action ([ADR 0050](docs/adr/index.md#0050)).
  A machine has windows, each of a kind it names with its own views and calls, and the app's
  actions, which act in no window: the runtime, its log and the simulator, which sends to any
  window, holds its invariants per window and counts per kind a window opened, closed and
  reopened and a close that waited, run them, and so do the host and the C ABI, whose messages
  name their window by its id and whose shown event holds every window, the app's actions and
  the app's error with the model the app core words it with; the header reads a window of an
  event, the views of a window and the model of the app's error
  ([ADR 0216](docs/adr/index.md#0216)).
  GitDesk's machine has the windows `Repository`, one per repository open and one of none, the
  welcome and the blank slate, `Settings`, `About` and `KeyboardShortcuts`; the start opens the
  windows a quit saved,
  and the macOS shell draws a window for each window of the event
  ([ADR 0236](docs/adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md)).
- **GitDesk's Zig build** compiles the machine, writes `gitdesk.h`, and tests that the header
  agrees with the Zig types, and that the runtime, the C ABI and the simulator run the machine.
  A window's stack of views holds eight at most, which the machine declares: a test lists the
  stacks a window can hold, and the runtime and the simulator hold every session to it
  ([ADR 0240](docs/adr/0240-a-windows-stack-of-views-has-a-bound-the-machine-declares.md)).
  A test reads every file of `src/` and of the library's `src/` and checks that it keeps to its
  layer: what it imports and how much IO it does
  ([ADR 0059](docs/adr/index.md#0059)). Another reads the Swift files of the macOS shell with a
  tokenizer of Swift written in Zig, and checks that the shell words nothing of its own but the
  platform's words, builds no text, and does IO only in the files it names
  ([ADR 0229](docs/adr/0229-what-is-the-cores-and-what-is-a-shells.md)).

- **The app core** in Zig is written (`src/app.zig`, a file per area in `src/app/`): the model
  of repositories, a request builder and the steps of every operation (`src/app/steps.zig` orders them, from the command
  table of `src/app/steps/commands.zig`, and `src/app/steps/folds.zig` says what the model
  takes from each), a view model for every view
  and a validator for every form. It filters the changed files by a text and five options, and
  "include all" and the question before a commit go by what the filter hides
  ([ADR 0153](docs/adr/index.md#0153)). Where git asks for a username and a password, a
  passphrase, whether to trust a new host or anything else while a clone, a fetch, a pull, a
  push or a deletion on the remote runs, the call asks the person in a dialog over the window,
  with secret fields the core validates, hands the answer to git, and gives git up on Cancel; the
  sync of the issues after a fetch, a pull or a push goes on with the answers they took; a
  task's call asks nothing, and its git gets no helper
  ([ADR 0252](docs/adr/0252-git-asks-for-credentials-in-a-dialog.md)). It holds the options of
  the next commit, which their menu's model words and marks and the commit form counts
  ([ADR 0171](docs/adr/index.md#0171)). A diff has three layouts, Unified, Split and Words; in
  Words a changed line is a row once, as the new file has it, with the words removed and added
  marked in it, the removed words struck through over red and the added ones over green, a
  removed line break as "⏎" over red, not struck through, which the core compares from the hunks it holds, a
  word a run of letters, digits and `_`, a run of white space or any other character alone; a
  row's gutter picks its run of changed lines whole, and its text is selected, found and copied
  as drawn
  ([ADR 0289](docs/adr/0289-the-diff-compares-by-words.md)). The diff of an image, a PNG, JPEG,
  GIF, ICO, WebP, BMP or AVIF git takes as binary, shows the image, in the changes, the history
  and the stash: one added or deleted alone, one that changed 2-up, side by side with the width,
  the height and the size of each and the change of the size, by a swipe, one over the other or
  by their difference, as GitHub Desktop compares them; the way chosen holds for the next image
  and after a quit
  ([ADR 0302](docs/adr/0302-how-images-are-compared-is-kept-between-launches.md)). The commit
  form, its message, options and amend mode,
  is of the working tree it was written in: each repository and each worktree keeps its own
  while the app runs, which a switch back and a window that opens it show again, and two windows
  on one working tree show one. Amend mode ends once a status names another HEAD than the commit
  it amends, or a conflict waits, and the message stays. An empty commit form that no edit
  touched starts from the template git's `commit.template` names, its comments taken out, as
  `git commit` fills its editor with it, after a commit too; not in amend mode, nor while an
  operation waits. The button Templates under the description fills the message from Git's
  Template or from one of GitDesk's own, kept in the settings' pane Templates, where a new
  installation has Conventional Commits, and ⌘Z takes it
  back ([ADR 0292](docs/adr/0292-gitdesk-keeps-commit-templates-of-its-own.md)). A template
  marks what is the person's to fill in with placeholders written `<#name#>`, as Xcode writes
  them, git's template too: the core names each of the message and, after a pick, the first to
  select; the commit form and the settings' Message draw each as a pill with its name alone,
  selected whole by a click, replaced by what is typed and removed whole by Delete, and Tab and
  ⇧Tab step from one to the next across the summary and the description, as Xcode's do; a
  message with one left is not committed, the field that holds it saying "Fill in
  or remove type"; a saved starter whose text is still its angle brackets' is read as the
  starter
  ([ADR 0307](docs/adr/0307-a-placeholder-in-a-template-is-written-as-xcode-writes-one.md)). The summary
  and the description complete a word as it is typed, in a list under the caret that the core
  ranks: the issues after `#`, as GitHub Desktop does, the commits of the branch after `c:` and
  the changed files after `\`, as Tower does, and a line by the fields names those prefixes;
  after `#` and two letters of one, the closing words Tower completes, `Closes #`, `Fixes #` and
  `Resolves #`, come before the issues, and the issues follow once one is inserted. It
  words a commit's time, and when the repository was last fetched, by how long before the time
  the model keeps it was: the time the shell started the core at, which `minute` posts anew
  each minute; and a new repository's license names this year, of that time in the shell's
  time zone, which the person may type over
  ([ADR 0152](docs/adr/index.md#0152),
  [ADR 0158](docs/adr/index.md#0158),
  [ADR 0272](docs/adr/0272-the-shell-passes-the-time-and-a-new-license-names-this-year.md)). The model
  of each main view of a repository carries the rows of the sidebar, its areas, the one shown
  selected and the changes with their count, and the stash while there is one; `area.select`
  goes to the area its payload names, and stays on the one shown, History only while no branch
  is shown
  ([ADR 0213](docs/adr/index.md#0213)), and
  the local branches as a tree of folders split at each `/`, with their marks; `branch.show`
  shows a branch's history, read by its full ref, which offers its commits what leaves the current
  branch as it is, and `branch.checkoutSelected` checks out the branch of a row's menu or the one
  shown; and the remotes' branches, which the status lists, as a tree under each remote, marked
  by the remote's HEAD and by the local branch that tracks each, whose history
  `remoteBranch.show` shows, and whose checkout checks out the local branch that tracks it or
  makes one, in one `git switch --create --track`
  ([ADR 0215](docs/adr/index.md#0215)); a remote with no branch known has its row too, and
  `remote.add.open` adds one by a name and a URL, `origin` proposed where there is none, and a
  remote's menu renames it, edits its URL or removes it, asking first with the local branches
  that track it named, as a main view does, each by the remote its action carries
  (`remote.rename.open`, `remote.editUrl.open`, `remote.remove.open`), each followed by the
  status read again
  ([decisions](docs/decisions.md)),
  and the worktrees while the repository has more than one, whose row switches to its worktree
  and opens its menu, Switch to Worktree its first item
  ([ADR 0225](docs/adr/index.md#0225));
  History and Compare to Branch go back to the history of the branch checked out
  ([ADR 0222](docs/adr/index.md#0222)), over which Compare to Branch opens the list of the
  branches to compare with in the same press, from any area, its filter focused
  ([decisions](docs/decisions.md)).
  The issues and milestones a repository keeps are read as a window opens it, after its changes,
  and again by every refresh: the row Issues counts the open ones from the start, the open
  milestones are listed under the areas with how many of their issues are done, and one shows
  its issues alone; the list of the area Issues has a search, Open or Closed and a label, nests a
  sub-issue under its parent with how many of a parent's sub-issues are done, marks an issue
  an open one blocks, and says under it how many issues are not pushed to the remote; the
  toolbar's List | Board and View lay the issues out instead as a board, a column per workflow
  state and done work, each with its count and its cards in the person's order, the same filter
  picking them, a card selected by a click or the arrow keys showing its issue beside the board,
  and dragged to a place in its column or another, a line showing where it lands, done work
  closing it and a state opening it again, or moved by Move to, Move Up ⌥⌘↑ and Move Down ⌥⌘↓ of
  its menu and the menu Issue, in the list as on the board, and from the menu of the workflow
  state in the issue's detail; the board's columns are edited in the sheet Edit Columns, from a
  button over the board, a column header's menu and View: the workflow states renamed in place,
  added, removed and moved by a drag, a row's menu or ⌥⌘↑ and ⌥⌘↓, Save writing them to
  `.gitissuez` and moving the issues of a state renamed, a state removed that issues are in
  staying as a column only they name, and the command dimmed with its reason where git's config
  sets the states;
  and its detail shows
  the issue selected, its fields, and its description and comments read as they were written,
  each link of them opening its page in the browser, each issue, person, file and commit they
  refer to a chip that a click or the keyboard follows to the issue, the person's commits, the
  file or the commit, each issue it names a link that
  selects it, and the commits related to it: the one its Fixed-By names and those whose message
  names it, each a link that selects it in the History. New Issue opens a sheet of a title, a
  description, labels, a milestone, a parent and the issues that block it, which the core
  checks; the issue it writes, as git's identity names, is selected once the issues are read
  again; the detail's title and description are edited in place, the description, like New
  Issue's and a comment, as rich text that shows its headings, emphasis, lists, tasks, quotes,
  links and code as they look, set by a bar of format controls, the Format menu, ⌘B and ⌘I, and
  written back as Markdown with each paragraph not edited as it was, a table read into its cells
  and written back as it was where no cell, row or column changed, read and edited as a grid, its
  columns fitted to their content and aligned as written, a wide one scrolled sideways in place,
  its cells edited in place, Tab and Return moving through them, rows and columns added, deleted
  and aligned from the Format menu and a cell's context menu, a table inserted, and copied as rows
  of cells separated by tabs, text copied and pasted within the editor keeping its links, styles
  and, across paragraphs, their blocks, and what
  else it doesn't know as its source, its labels, milestone, parent and blockers changed as they are
  picked, a parent and a blocker found by typing some characters of a title or an id, the
  closest first, a comment written and the issue closed or reopened, where git-native-issuez
  would, each written and read again; a commit made in the commit form whose message says
  Closes, Fixes or Resolves right before an open issue's reference (`Closes #40`,
  `fixes: gh#40`) closes that issue once it is made, with it as its Fixed-By, and one that only
  mentions an issue closes nothing; New Issue's description, the description edited and the
  comment complete an issue after `#`, a commit after `c:` as the commit form does, any file of
  HEAD's tree or changed after `\`, the changed ones first, which the area Issues reads as it
  shows, the file's path as a code span, and a person after `@`, whom the issues and
  the history name, once whatever e-mails, names and noreply addresses they use, by their login
  on the default mirror's forge where `.gitissuez` or a noreply address gives one, else by name,
  a line by each naming those four prefixes; a description another edited since the
  edit began is not written over, and the detail shows it as it is now while the field keeps
  the text typed; a fetch, the background's too, a pull and a push sync the
  issues with their remote after them, and where that fails the fetch, the pull or the push is
  done and a notice says why the issues were not synced, until a sync goes through; Sync Issues
  merges the issues of the remote and pushes them, as `git issue sync` does, with the progress,
  the questions, the cancel and the errors of a fetch, and the list says how many issues
  git-native-issuez could not merge by itself, which `git issue` resolves
  ([ADR 0286](docs/adr/0286-issues-are-an-area-of-the-window.md)).
  The area Reflog reads the newest 500 entries of HEAD's reflog as it shows, and again after a
  refresh and after each call that can move HEAD while it was read; an entry selected keeps its
  selection while the reflog read again lists it; a branch made at an entry's commit starts at
  it, and a reset to an entry, as `git reset --keep` does, is refused by git where a change is in
  the way ([decisions](docs/decisions.md)).
  The area Files reads the tree of HEAD's commit, or of the commit it shows, whole, as
  `git ls-tree -r` lists it, each time it shows, and HEAD's again with its file selected after a
  call that moved HEAD from the commit it read: what it costs is a line of each file in memory
  and the rows made once as it arrives, which the shell reads in ranges; a file selected is read
  of that commit, its first 1 MiB, with `git cat-file`, a binary, a larger and an empty one each
  saying so, and its blame after it, with `git blame --porcelain`, so its lines show before their
  commits.
  A row of the list of repositories has no menu, and a repository picked from it whose folder is
  gone asks whether to remove it from the list
  ([ADR 0223](docs/adr/index.md#0223)). A field at the top of the list filters it by the name
  typed, the closest first, and Return opens the first one shown, as GitHub Desktop's does
  ([decisions](docs/decisions.md)). The settings' pane Repositories keeps the repositories in
  groups the person names, adds and removes, each repository moved between them by a pop-up
  button of its row or by a drag of the row onto a group; the list shows the groups as its
  sections under their names, those of no group last under Other, and ends with Edit Groups…,
  which opens the pane
  ([ADR 0296](docs/adr/0296-repositories-are-kept-in-groups-the-person-names.md)).
  New Repository… in the dialog that adds a repository opens the dialog that creates one in its
  place, with the path typed as its name and folder, as GitHub Desktop does. Where the folder
  the dialog that creates one names holds a repository GitDesk has in its list, it offers Open
  Repository, which opens it as Add opens a repository GitDesk knows; for such a path, the
  dialog that adds one titles its button Open Repository.
  The commit or the worktree a menu was opened on is in the params of the menu and of what it opens, which
  act on it whatever opened since
  ([ADR 0166](docs/adr/index.md#0166)),
  and the conditions of its actions read what the app core answers of that commit or worktree,
  found by its index
  ([ADR 0196](docs/adr/index.md#0196)). A
  request holds everything its steps need
  ([ADR 0040](docs/adr/index.md#0040)). Journey tests drive it through
  the runtime without a host and state the steps of each call, and the simulator explores it
  through `uim.Host` against a fake git that answers each effect on every `zig build test`, with
  four seeds at once, each round a session on a scheduler of the simulator's that goes on from
  the place where an earlier session reached something new, one in two heading by the machine's
  graph for what is not reached yet
  ([ADR 0282](docs/adr/0282-an-exploration-has-directed-rounds.md)), or from the end of a script that
  brings a session to a rare place by steps named by what they are, an effect held in flight
  past its end and a change from outside the fake git names among them (`test/scripts.zig`,
  [ADR 0264](docs/adr/0264-a-script-holds-an-effect-past-its-end.md)), and
  prefers what no round had reached; a script that can't take a step fails, naming it; it fails
  on a point of the machine that no round of any seed reached and no journey
  did either, as a counter of the library's on each journey's runtime counts them
  ([ADR 0180](docs/adr/index.md#0180)),
  and on a round that reaches a point the world's maker names as one no round can reach
  ([ADR 0205](docs/adr/index.md#0205)), and a violation names its round and the turns that run
  its session again to it
  ([ADR 0243](docs/adr/0243-the-simulation-runs-through-the-host-alone.md)).
  Once nothing is in flight, the world holds the core's status and what each window's main view
  draws of it, the branches, the changes, the stash, the history's title and every commit it loaded and the
  remote's ahead and behind, the rows of a diff and the files of the commits selected, to what
  the fake git holds, which keeps the text of its files and merges them as git does, stopping at
  a conflict where they conflict, and the diff settings to the saved state.
  Random sessions run through `uim.Host` too, with the fake git as the executor of an effect, or
  run by the session as the shell where its seed leaves the effect to it, check the same
  invariants and count the points they reach
  ([ADR 0243](docs/adr/0243-the-simulation-runs-through-the-host-alone.md)): each seed on a
  scheduler of the simulator's, where the host's
  tasks take an order the seed gives, so a seed that fails fails every time
  ([ADR 0241](docs/adr/0241-a-session-through-the-host-runs-on-a-scheduler-the-simulator-controls.md)),
  and one seed in eight on the host's threads as well, in the orders the threads take; a
  violation prints the session's history, which replays to it
  ([ADR 0201](docs/adr/index.md#0201)). Each such session, and one round in four of the
  exploration, is replayed through its message log on a fresh app core, a password as the log
  holds it, and a message whose check differs is a violation
  ([ADR 0249](docs/adr/0249-a-value-says-what-a-log-holds-of-it.md)).
  A session of a few hundred messages quits now and then, with calls in flight or none
  ([ADR 0202](docs/adr/index.md#0202)).
  Random sequences of effects hold the fake against real git, and fail on a difference the test
  doesn't name
  ([ADR 0159](docs/adr/index.md#0159)).
  The functions of the app core that change the model assert what they need and what they leave,
  of what its own code made, each assertion by the name of the fact it holds, and every test runs
  them: a call's steps, a window's model between two messages, the lines picked and the lists.
  The library's runtime and host assert theirs:
  the steps of a call, the slots, the ids, a window's stack and the order of the mailbox
  ([ADR 0242](docs/adr/0242-the-core-asserts-what-must-hold-where-it-holds.md)). A simulation
  that ends at an assertion names its session after the panic: its seed, the call that runs it
  again, and its messages or its history up to the one that failed.
- **The executors** (`src/exec/`) run real git, one effect each:
  the app's saved state with its settings, the identity and the branch a new repository starts
  on in git's global config, the status of
  a repository, the top of a working tree, a new repository with a `.gitignore` and a
  license, a clone, the settings of a repository (the remote's URL, the ignored files, its
  own identity), when a repository was last fetched, a file of the working tree, the diff of a
  file with
  its lines, expanded hunk by hunk, the pages of the history, the index, a commit of whole files and of
  picked lines, throwing changes away, whole or by the line, undoing a commit, the first of a
  branch too, fetch, pull and
  push with progress and cancelling, which with the askpass helper end with what git or ssh
  asks, a password, a passphrase or a new host, while git waits for the answer or is given up,
  for a call that can ask alone
  ([ADR 0252](docs/adr/0252-git-asks-for-credentials-in-a-dialog.md)), making,
  switching, renaming and deleting a branch, a switch that brings changes git refuses to carry
  stashing, switching and restoring them, as GitHub Desktop does, checking out a commit,
  merging, rebasing, cherry-picking, onto a branch the cherry-pick dialog makes for it too,
  resetting to a commit, reverting a commit, comparing branches, each branch to
  compare with counting the commits it is ahead and behind, as GitHub Desktop's list does, and the
  merge and rebase dialogs counting the commits they bring and offering no submit for a branch
  that brings none, those dialogs and the comparison saying beforehand how many files a merge
  would conflict in, read with `git merge-tree` and nothing written, reordering and
  squashing commits, a rebase, a reorder, a squash or a pull that rebases over changes, or a pull
  whose merge they are in the way of once it fetched, or a revert git refused over them, that
  stashes them first and restores them after
  ([ADR 0210](docs/adr/index.md#0210)), a rebase, a reorder and a squash that warn of the force
  push they will require where the upstream holds a commit they write again, and an amend where a
  remote holds HEAD, as GitHub Desktop does, each warning with its box "Do not show this message
  again", listing, adding and removing worktrees, stashing, restoring and dropping
  the stash of the current branch, which GitHub Desktop's marker names in its message and a new
  one overwrites once asked, which a renamed branch takes along and a restore that conflicts
  drops, and whose view gives way to the changes as soon as it goes, under a sheet too, where a
  Discard drops nothing, as GitHub Desktop's does
  ([ADR 0247](docs/adr/0247-a-stash-is-of-the-branch-it-was-made-on-as-github-desktop-marks-it.md)),
  a changed file stashed alone, or the files whose boxes are checked, the others left, and a file
  of the stash restored alone, the stash kept, from their menus and the Branch menu, as Tower does
  ([decisions](docs/decisions.md)), a changed file, or every file of its extension, tracked with
  Git LFS from its menu and the Branch menu, and untracked again, as Tower does, and a Git LFS
  that the search path lacks said in GitDesk's words
  ([decisions](docs/decisions.md)), the diff of a file stored with Git LFS saying so, with its
  sizes, in place of the lines of its pointer, a clone that stores files with Git LFS given its
  hooks and its files, as GitHub Desktop's Initialize Git LFS does, and Git LFS carried in the
  macOS app, which git runs where the person has none, its filters handed to git where git's
  config has none, so it works with no setup and in an app opened from the Finder
  ([ADR 0301](docs/adr/0301-git-lfs-is-shipped-with-the-app.md)),
  making and deleting a tag, a tag made in GitDesk waiting for the next push, which counts it on
  the remote's button, marks its commit and names it, and remembers it across a quit, as GitHub
  Desktop does
  ([ADR 0253](docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md)),
  exporting the files of a commit, a branch or a tag as a ZIP, as `git archive` writes it, and
  saving commits as a patch, as `git format-patch` writes them, each to a file picked in the
  platform's save panel, as Tower does,
  a changed file and a file of a commit opened in the diff tool the settings name, and a
  conflicted file merged in their merge tool, chosen among FileMerge, Kaleidoscope and Visual
  Studio Code where they are installed, which git starts, as Tower does
  ([decisions](docs/decisions.md)), or among the tools the person adds in the settings' sheet
  Custom Tools, each a name and the commands git runs for it, which GitDesk keeps and writes
  nothing of to git's config
  ([ADR 0297](docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md)),
  the changes included written to a patch file, and a patch file applied to the working tree, or
  as its commits where `git format-patch` wrote it, picked in the platform's save and open panels,
  from the Branch menu ([decisions](docs/decisions.md)),
  and resolving, continuing and giving up the conflicts
  these leave, but for a stash pop's, which are resolved and have nothing to abort, as in GitHub
  Desktop
  ([ADR 0248](docs/adr/0248-the-conflicts-a-stash-pop-left-are-resolved-and-not-aborted.md)).
  They run the source that watches the working tree that is open, with
  [nightwatch](https://github.com/neurocyte/nightwatch), and starts a read of a change made
  outside GitDesk, so it shows
  ([ADR 0136](docs/adr/index.md#0136),
  [ADR 0157](docs/adr/index.md#0157)).
  They read the issues a repository keeps under `refs/issues/`, as `git issue` writes them, and
  its milestones, with
  [git-native-issuez](https://github.com/EuroZig/git-native-issuez), newest first, as
  `git issue ls` lists them, each with the short id the library gives it and its ids on the forges
  the mirrors of `.gitissuez` name (`gh#40`), and write a new one or
  a change of one, a comment, a close and a reopen through the library, by git's identity, and
  sync them with the remote a fetch uses, asking through the askpass helper as a fetch does
  ([ADR 0286](docs/adr/0286-issues-are-an-area-of-the-window.md)).
  A status names why files are conflicted
  ([ADR 0071](docs/adr/index.md#0071)) and what each side
  did to each, modified, added or deleted, by which the conflicts dialog words its choices
  ([ADR 0167](docs/adr/index.md#0167)), with the branches the sides are named by, the one a
  rebase rebases, which the label over the changes names while it waits, "Rebasing topic", and
  the one local branch at the commit a merge brings
  ([ADR 0246](docs/adr/0246-the-sides-of-a-conflict-are-named-as-github-desktop-names-them.md)),
  how many conflicts the markers of each file both sides have mark, which the dialog's row says
  as GitHub Desktop does, "2 conflicts"; a file whose markers were all edited out is resolved,
  "No conflicts remaining", and Continue, or the commit of a merge, adds it as it is
  ([decisions](docs/decisions.md)), and
  while something waits the files resolved, whose conflict git still holds, which the dialog
  lists under the conflicted ones and makes conflicted again on undo, a file resolved outside
  GitDesk too
  ([ADR 0173](docs/adr/index.md#0173)); the list of changes marks a conflicted file
  "Conflicted" and one resolved "Resolved", which the filter shows whatever its options
  ([decisions](docs/decisions.md));
  it names a `git am` that stopped as such, and says when a rebase stopped at an `edit` step, which is continued
  once no file git tracks is changed, over an untracked file
  ([ADR 0168](docs/adr/index.md#0168),
  [ADR 0185](docs/adr/index.md#0185)).
  The conflicts dialog speaks of resolving only where a file was conflicted
  ([ADR 0188](docs/adr/index.md#0188)).
  A patch a `git am` stopped at that is not applied is said to be so, by its subject, and is
  skipped by an action of its own, not by continuing
  ([ADR 0177](docs/adr/index.md#0177)), and
  so is a commit a rebase that applies patches stopped at
  ([ADR 0181](docs/adr/index.md#0181)).
  A skip or a continue that goes past its step and stops at the next one has done what it was
  asked: no failure is shown, and the conflicts dialog stays with the next stop
  ([ADR 0187](docs/adr/index.md#0187)).
  While continuing is not offered, its button's help says why, by a reason of its condition
  that the app core words
  ([ADR 0178](docs/adr/index.md#0178)).
  A failure whose cause lasts is an error of its own, which they find by what is there and
  the app core words with what ends it: git that can't be started, a repository whose folder
  is gone or holds none, another git's lock of the index, and a command that talks to a remote
  and fails, which says which command failed with git's words as its cause, and which a fetch
  GitDesk starts by itself says once; a pull is a fetch and then a merge
  ([ADR 0165](docs/adr/index.md#0165)).
  They are tested against real git in temporary repositories.
- **The core as a library** (`src/core.zig`) exports the `gd_*` functions. `zig build` writes
  `libgitdesk.a`, a dynamic library and `gitdesk.h`. Tests drive it from the first start to a
  commit through the host, and to the changes of a real repository through the C functions.

- **The macOS shell** (`shells/macos`) is a Swift package with AppKit views, drawn with Liquid
  Glass on macOS 26 and later
  ([ADR 0087](docs/adr/index.md#0087)):
  the onboarding, the blank slate, shown while no repository is open, with a button that opens the
  list of the repositories kept, the changes view with the filter and its options and the file
  list, whose Space includes or leaves out the file selected, as GitHub Desktop's does, every
  mark, field and checkbox with words for VoiceOver, the kind of a file's change among them, the
  diff as a
  text view for each side, laid out as it scrolls, whose gutter includes and discards lines and
  hunks, unified or side by side
  with a removed line beside the added one that replaces it and the part of a line that changed
  marked, as GitHub Desktop pairs and marks them, every text diff, in the changes, the history
  and the stash, coloured by its file's language with GitHub Desktop's colours, light and dark
  and with Increase Contrast, with no setting: keywords, strings, comments, types, names and the
  like, the part of a line that changed in the text's colour over its tint; the lines of a file
  of a language not known, past its first 64 MiB, or past what 150 ms a side colours are drawn
  in one colour, a hunk far into a file coloured from some hundred lines above it
  ([ADR 0288](docs/adr/0288-the-diff-is-coloured-by-its-language.md)), a hunk's header with the controls that show the
  lines hidden above it and a row after the last hunk that shows those below it, as GitHub
  Desktop has them, characters selected, from part of a line to many lines, and copied without
  their signs, on one side in the split layout, by Edit's Copy and Select All and the menu of the
  diff's text, which shows the whole file and hides it again, found by the platform's find bar,
  ⌘F, ⌘G and ⇧⌘G, over the side that has the focus, whose match is selected as it closes, and the
  commit form with
  its hints and amend mode, which it says it is in and can leave, and the menu of the options of
  the next commit by the commit button, whose button counts those on
  ([ADR 0171](docs/adr/index.md#0171)), the
  history with its commits beside the graph of their branches and merges, which View › Show
  Commit Graph hides and Sort Commits by Date or by Topology orders, as Tower does, and which
  its search field, which Edit › Find › Find… ⌘F reaches, searches by a message's text or a sha's
  prefix, the whole history and not the pages loaded alone, read again from the new tip after a
  call that moves the branch, and which a drag reorders and
  squashes, the history of a file from its menu in the changes and in a commit, or File › Show
  File History, the commits that changed it, its renames followed, each with the file's diff,
  until Show All Commits, the history narrowed to one person's commits from a commit's menu, Show
  Commits by its author, under a bar that names them and with the search, until Show Everyone's
  Commits, a squash with the message its dialog edits, which starts as GitHub Desktop's from
  the commits squashed, a commit's message edited from its menu, which writes it and the
  commits after it again, the changes checked committed as a commit's fixup or squash from its
  menu, which Autosquash folds into it as Tower does, and the keys move: the arrows
  take the place of the commits a commit's menu moves, drawn as the table's drop line with their
  rows lifted under it, under a hint with its buttons, Return moves them there and Escape ends
  the move
  ([ADR 0184](docs/adr/index.md#0184)),
  cloning a repository, the details, files and
  diff of a commit, its description in a box that scrolls with a disclosure button that shows a
  long one whole, the links of its summary and description, where GitHub Desktop has them, an
  issue's number and a person of a remote on github.com and an address, which open in the
  browser, and, each drawn as a chip that a click or the keyboard follows, an issue of `git issue`
  by its id or its id on a forge (`gh#40`, `#40`), which selects it in the area Issues, and a
  person by their login (`@grace`), a commit by its sha and a file by its path, each one the
  window knows, which list the person's commits, select the commit in the History and show the
  file in the area Files, and the
  menus of a commit, of its files and of its diff's gutter, which is
  offered over the diff of one commit
  ([ADR 0190](docs/adr/index.md#0190)), the stashed
  changes, the worktrees with switching, adding and removing, a comparison of branches with a
  merge from it, picked from the list, with its filter, of the button "Compare" in the toolbar's
  center while the History is shown, the settings with the editor and the terminal chosen among
  those installed
  ([ADR 0207](docs/adr/index.md#0207)), and the diff and the merge tool, and the default branch
  name for new repositories, the signing of commits and tags with a GPG or an SSH key picked among
  those found, and the file of the allowed signers SSH signatures are checked with, for all
  repositories or in a repository's settings for one, and a commit's
  signature in the history's details, as git checks it ([decisions](docs/decisions.md)), a
  confirmation's box that turns its prompt off, the settings of a repository, a file
  with its folder apart from its name, an author's initials, the dialogs
  (confirmations, of which a destructive one has no default button, forms, the pick of a branch,
  conflicts, errors titled by what failed, each with the window's notice where it holds one of
  another failure, and git's questions: signing in, a key's passphrase
  and any other in secure text fields, and a new host to trust, asked through the askpass helper
  the app carries in `Contents/Helpers`, over a clone's progress as over a fetch's
  ([ADR 0252](docs/adr/0252-git-asks-for-credentials-in-a-dialog.md))), a window of three panes titled
  by the repository open: a sidebar of the repository's areas, Changes with the count of the
  changed files, History, Issues with the count of the open issues, Stashed Changes while the
  branch has a stash, Reflog and Files, which collapses in a narrow
  window and is hidden and shown by the toolbar's button, the View menu and ⌃⌘S, and whose
  areas, milestones, branches, remotes and worktrees have icons of GitDesk's own, the list and
  the detail
  ([ADR 0213](docs/adr/index.md#0213));
  the area Issues: under the areas the open milestones with how many of their issues are done,
  one showing its issues alone; a list under a search field, Open and Closed and the pop-up of
  the labels, each issue with its short id, its ids on the forges, its labels and "Blocked", a
  sub-issue under its
  parent, whose row opens and closes as a folder does and counts its sub-issues done; and the
  issue selected, its fields, the issues it names as links that select them, its description
  and its comments, drawn from their Markdown as the rich text editor draws them, with headings,
  emphasis, lists, tasks, quotes, code and links that open in the browser, as text that can be
  selected; New Issue in the toolbar, Repository › New
  Issue… ⌘I and under "No issues yet" open the sheet New Issue, its labels and milestone picked from
  menus, its parent and blockers found by typing in a popover of a search field over the closest
  matches, and new labels typed as tokens; the detail's title and description are edited in place
  with Edit, Cancel and Save, its labels and milestone picked from a menu at each field's end, its
  parent and blockers in the same popover, and a comment written under the comments beside Close
  Issue or Reopen Issue, the descriptions and the comment in the rich text editor under its bar of
  format controls, with the commit form's completion list
  under the caret; Sync Issues in the toolbar and the Repository menu, ⌘R, merges the remote's
  issues and pushes, a spinner in its place meanwhile, and lines under the list say how many
  issues are not pushed and how many could not be merged; Edit › Find › Search Issues ⌥⌘F goes
  to the list's search field
  ([ADR 0286](docs/adr/0286-issues-are-an-area-of-the-window.md));
  the area Reflog, View › Reflog ⌘5: where HEAD was, newest first, each entry with what moved
  HEAD there over its commit's short sha, summary and when, the entry selected with its commit's
  details, its changed files and the diff of the one picked, as the history shows a commit, and
  a menu that makes a branch at the entry's commit or resets the current branch to
  it, which asks first and keeps the changes, refusing where one is in the way, its items in the
  Commit menu too for the entry selected; View's items
  Show Issues in Sidebar, Show Milestones in Sidebar and Show Reflog in Sidebar, each checked
  while its part is shown, hide and show the Issues with their count and milestones, the
  milestones alone and the Reflog in every window, kept with the settings, and a window that
  shows a part hidden shows the Changes, or the History for the Reflog;
  the area Files, View › Files ⌘6: the files of the last commit as a tree of folders, and the
  file selected, its lines coloured by their language beside the commit that last changed each,
  who and when over its short sha and summary, a click there showing the commit in the history,
  its text selected and copied across lines and found in a find bar, and a menu of a file with
  Show File History; View Repository at Commit, in a commit's menu and
  the Commit menu, shows the area at that commit, with nothing checked out, under a bar that names
  it, until Show Current Files
  ([decisions](docs/decisions.md));
  under the areas, in groups that open and close by their headers, the local branches as a tree
  of folders that open and close, the one checked out with a checkmark for its symbol, with
  their marks, the default one and those not published among them
  ([ADR 0192](docs/adr/index.md#0192)), and "Fully merged" and "Stale" against the default
  branch, which Branch › Review Branches… lists to delete those picked, as Tower's Branches
  Review ([decisions](docs/decisions.md)), and "Behind parent" where the branch it is stacked
  on, not the default one, has commits it lacks: New Branch… stacks the new branch on the branch
  checked out, kept in git's config, Parent Branch of a row's menu and of the Branch menu changes
  it, a rename or a deletion in GitDesk keeps the stack, and Restack of a row's menu, of the bar
  over the history of a branch behind its parent and of the Branch menu brings the branch and
  those under it onto their parents, each with its own commits alone, in one rebase
  ([ADR 0299](docs/adr/0299-a-branch-is-stacked-on-its-parent.md)), and Branch › Git-Flow sets
  up git-flow in git-flow's own keys of git's config, as `git flow init` writes them, starts
  a feature, a bugfix, a release or a hotfix from its base, stacked on it, and finishes one, there
  and in the branch's menu: a feature or a bugfix merged into its base, fast-forwarded where it is
  one commit, a release or a hotfix merged into the production branch with a merge commit, tagged
  there with an annotated tag the sheet names, and the tag merged into the development branch,
  then the branch deleted, going on once a conflict that stopped it is committed
  ([ADR 0300](docs/adr/0300-branches-follow-a-workflow.md)),
  where a click shows a branch's history, titled by it, a double click checks it out, a right
  click opens its menu, commits dragged from the history onto a row are cherry-picked onto its
  branch, but for the row of the branch the history lists, where they stay
  ([decisions](docs/decisions.md)), and Branch › Check Out ⇧⌘K checks out the branch shown;
  over them the group Pinned, while the repository has a branch pinned by Pin of its row's menu,
  which lists those branches flat by their whole names, out of the tree, until Unpin; a rename
  in GitDesk keeps a pin, and the pins are kept for each repository across launches
  ([ADR 0293](docs/adr/0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md));
  then the remotes' branches, under a row of each remote that opens and closes, marked by the
  remote's HEAD and the local branch that tracks each, where a click shows a branch's history,
  a double click or Check Out of its menu checks out the local branch that tracks it or makes
  one, and Copy Branch Name copies `origin/<name>`
  ([ADR 0215](docs/adr/index.md#0215)); the group's button and Repository › Add Remote… add a
  remote, and a remote's menu has Fetch {remote}, which fetches it and shows its branches, Rename…,
  Edit URL… and Remove…, which Repository › Remotes has for each remote, dimmed while there is
  none, and Repository › Fetch All Remotes fetches every remote
  ([decisions](docs/decisions.md));
  under them the worktrees with their marks, where a double click or Switch to Worktree of a
  row's menu switches to one and the group's button adds one
  ([ADR 0225](docs/adr/index.md#0225)), and the main worktree's row opens the repository itself,
  of one listed through a link too
  ([ADR 0244](docs/adr/0244-the-main-worktree-is-named-as-the-list-names-it.md));
  under them the submodules of the working tree, each with its commit and whether it is at the
  one recorded, not initialized, or at another, where Update of a row's menu clones one or
  brings it back to the commit recorded, Remove… removes one, and a double click or Open in New
  Window opens one in a window of its own, the group's button and Repository › Add Submodule…
  adding one by its URL and its path; a clone, a pull and a checkout bring them along
  to the commits recorded, and a discard of a submodule's change brings it back, as GitHub
  Desktop does ([decisions](docs/decisions.md)); a
  toolbar of one section beside the sidebar's
  ([ADR 0219](docs/adr/index.md#0219)), whose items
  give way to the system's overflow menu as the window narrows: the
  repository open, on one line with a pull-down's chevron, which opens the list of repositories
  and after them its items that clone, create and add one, the diff settings and the remote's
  button, on one line with when the repository was last fetched beside its title, its help
  saying what GitHub Desktop's subtitle says ("Publish this branch to origin", "Hang on…"), and
  its menu ([ADR 0226](docs/adr/index.md#0226)); the
  branch the changes are on named over them; a menu bar with the
  menus File, Edit, View, Repository, Branch, Commit, Window and Help and GitHub Desktop's shortcuts,
  but for Open in Terminal, which has none, the
  platform's Services, Hide, Close, Delete, Find and Show/Hide Toolbar among them, with
  Repository › Push, which publishes a branch that is not published, and the Repository
  menu's items that copy the name and path of the repository open, open it in
  an editor, a terminal or the Finder, and give it an alias or remove its alias, and the Branch
  menu's that copies the current branch's name; the items of the context menus of a changed
  file, a file of a commit and a commit in File, Branch and Commit, acting on what is selected,
  which the core gives each, with the condition of the item's context menu
  ([ADR 0259](docs/adr/0259-the-menu-bar-acts-on-what-is-selected.md),
  [ADR 0267](docs/adr/0267-an-action-takes-what-the-app-core-gives-it.md)); an item of the menu
  bar and a control that are dimmed say why as their help, where the reason is not in sight:
  the remote's button, Push, Pull and Fetch, while a call of the remote runs too, Stash All
  Changes, New Branch…, Rename…, Delete…, Merge, Squash and Merge and Rebase, which need HEAD on a
  branch with a commit as GitHub Desktop's do, the commit, the
  comparison's merge and its branch field, and Commit's items; Help ›
  GitDesk Help and Report Issue…, which open the repository of GitDesk and its issues on the
  web in the default browser from any window and with none, a page that doesn't open said in an
  alert of the app, and Show Keyboard Shortcuts, a window of its own that lists, menu by menu,
  the items of the menu bar that have a key with their keys, read from the menu bar as it is
  made; the
  state of a blocking operation with its progress, and the calls that run beside the user,
  which can be cancelled. Each repository opens in a window of its own, a repository picked
  from the list in place of the one the window shows, one open elsewhere coming forward, and
  the settings and About are windows of their own, the settings a pane each for Integrations,
  Git, Prompts, Templates, GitDesk's commit templates, and Repositories, the groups of the
  repositories, under a toolbar, which open at the
  pane shown last and apply each change at once, with no Save and no Cancel
  ([ADR 0260](docs/adr/0260-the-settings-apply-a-change-at-once-in-a-pane-per-region.md)),
  About with the app's name and version and
  its release notes and third-party notices, each in a sheet; a close asks the core, which
  closes the window once its calls end, and the app stays with no window open
  ([ADR 0236](docs/adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md)). What
  a clone, a create or an add made opens in the window it was made in, the window of no
  repository among them
  ([ADR 0239](docs/adr/0239-a-window-takes-the-params-a-call-found.md)).
  Every way to quit asks the core, which takes it on every view whatever runs, the start
  among it, saves the windows open while every action waits, a window that still opens its
  repository by the one it opens, and then waits for the calls that
  run, a command that writes the repository run to its end, while the shell says what it waits
  for ([ADR 0200](docs/adr/index.md#0200),
  [ADR 0265](docs/adr/0265-a-quit-runs-the-machines-quit-operation-whatever-blocks.md)); each
  call reads nothing more, and records what it did,
  a clone whose git ended or a repository removed, before the window closes or the app ends
  ([ADR 0237](docs/adr/0237-a-call-of-a-window-that-closes-hears-how-its-effect-ended.md)); the
  next start opens the windows saved
  ([ADR 0235](docs/adr/0235-what-gitdesk-saves-on-disk.md)).
  One file
  bridges the core's callbacks to the main thread
  ([ADR 0045](docs/adr/index.md#0045)). It tells
  the core when the app becomes active, so a change made elsewhere shows, and records a
  session to a file on request. It draws the main view and the toolbar from the main view's
  entry of every event, so under a dialog, a menu or a popover they show what the model says
  now: the list of changed files follows an option of the filter while its popover is open
  ([ADR 0169](docs/adr/index.md#0169)). Their controls are enabled by what the main view's
  entry offers now, so Clear Filter can be pressed under the filter's options, and a click on
  one under a popover closes the popover and does what was clicked, in one click; a sheet stays
  open under a menu or a popover
  ([ADR 0279](docs/adr/0279-each-open-view-says-what-it-offers.md)).
- **The command line tool** `gitdesk` (`cli/gitdesk.zig`), which the app carries as
  `Contents/Helpers/gitdesk` and GitDesk › Install Command Line Tool… links as
  `/usr/local/bin/gitdesk`, asking for the administrator's password where macOS wants it:
  `gitdesk [<path>]`, `gitdesk history [<branch>]`, `gitdesk commit <revision>`,
  `gitdesk blame <file>` and `gitdesk clone <url>` hand the app a request with `open -a`, and the
  app brings the window of the repository forward, or opens it, switched to the worktree the
  folder is in, at the history of the branch, with the commit selected, or at the file in the
  area Files;
  a folder of no repository of the list opens Add Local Repository, and a folder dropped on the
  Dock's icon opens as `gitdesk <folder>` does
  ([ADR 0294](docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md)).

Not there yet:

- **The shells.** The dvui shell of Windows and Linux doesn't exist. The macOS shell draws every view
  of the machine and sends every action, as `zig build shell-report` counts them.

`git issue ls -l todo` lists what is to be done and `git issue ls -l gap` the gaps that are
known and no task ([git-native-issuez](https://github.com/EuroZig/git-native-issuez)),
[docs/manual-checks.md](docs/manual-checks.md) what a person checks by hand,
and [docs/limits.md](docs/limits.md) the limits that are accepted as they are.

## Repository layout

- `docs/`: GitDesk's architecture, ADRs and the UI catalog
- `src/`: GitDesk's machine, its types and its app core; `src/core.zig` is the core as a
  library with the C ABI, `src/exec/` its executors, and `src/syntax/` the tokeniser of
  TextMate grammars, on Oniguruma, which only the executors import, with the grammars the build
  ships ([ADR 0288](docs/adr/0288-the-diff-is-coloured-by-its-language.md))
- `askpass/`: The askpass helper, the program git and ssh start to ask the person through the
  executors ([ADR 0252](docs/adr/0252-git-asks-for-credentials-in-a-dialog.md))
- `cli/`: The command line tool `gitdesk`, which opens a repository in the app
  ([ADR 0294](docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md))
- `shells/macos/`: The macOS shell, a Swift package
- `third_party/`: nightwatch, with three patches
  ([ADR 0155](docs/adr/index.md#0155),
  [ADR 0245](docs/adr/0245-the-copy-of-nightwatch-asks-git-whether-the-tree-differs.md),
  [ADR 0291](docs/adr/0291-the-copy-of-nightwatch-takes-xcode-frameworks-from-codeberg.md)).
  git-native-issuez, Oniguruma, the grammars of languages (the package tm-grammars, Visual
  Studio Code's grammar of YAML and taplo's of TOML) and GitHub's linguist are packages
  `build.zig.zon` names by their URL and hash, and no copy. `THIRD_PARTY_NOTICES.md` names them
  with their licenses, the 204 grammars of tm-grammars each with the notice it carries, which
  `zig build notices` writes, and vscode-textmate, whose design the tokeniser follows, beside
  Zig's standard library and compiler-rt and what they ported from musl and LLVM, which the app
  holds too; the
  macOS app carries that file among its resources, and About shows it beside `RELEASE_NOTES.md`,
  an entry for each version, both of which the build hands the core
- `RELEASE_NOTES.md`: What each version brought, which About shows
- `tools/`: The replay of a recorded session, the program that asks git for the build a log
  names (`tools/build_name.zig`), the program that converts and packs the grammars the app
  ships, with the list of them and their sources, makes the table of the languages of files and
  writes the grammars' notices (`tools/grammars.zig`), and what runs vscode-textmate in node for
  the test of the tokeniser (`tools/syntax_reference.js`), the rules of GitDesk's layers, which
  the app
  core's test and the test of the layers read, the script that runs a suite in a slot and logs
  how long each waited and ran (`~/Library/Caches/GitDesk/slots.tsv`), the runner of the smoke
  test in the session of a second user (`tools/smoke-runner.sh`), the planter of faults in
  the app core and the scripts that run the tests on each, those that run a command on a
  rented server, and a remote over HTTP that asks for a password (`tools/http_remote.zig`),
  which the tests against git and the smoke test serve a repository with, the sample
  repositories (`tools/sample_repos/`), and the command of a driven session (`tools/drive.zig`)
- `bench/`: What the view models cost with a long history or many changed files, and what a read
  of the status costs against git with a long history loaded
- `results/`: The runs of the planted faults, each with a summary of those no test caught
- `test/`: Tests of GitDesk's machine and header, the journeys through its app core, its
  simulation with a fake git, and the fake git, the executors, the host and the C ABI against
  real git, and what git and ssh ask a program for credentials, and the executors asking
  through the askpass helper
- `build.zig`: Builds and tests GitDesk's Zig side
- `.github/workflows/`: The jobs of GitHub Actions: the daily simulation, and the smoke test on
  each push to `main`; `.github/actions/zig-packages` fetches Zig's packages for
  them, through a cache kept between runs

## Building and testing

It needs Zig 0.17.1, and `git` on the `PATH` for the tests that run it; without git they are
skipped. The tests give git a home of their own in a temporary folder, so they never read or
write your global git config. The tests of what ssh asks start an `sshd` of their own on a port
of the loopback, as you, with keys they make in that folder; they read nothing of `~/.ssh` and
use no agent, and are skipped where there is no `sshd`.

```bash
zig build test
```

At a milestone's end it is run on a server rented at Hetzner Cloud, from a Mac
(`tools/cloud-run.sh`), where it takes some 80 minutes. The library's suite is run in its own
checkout, a job of its repository runs it on each push to its `main`, and a change to it is
tried against GitDesk before it is pushed, with the checkout in place of the fetched commit:

```bash
zig build test-fast --fork=../uim
```

`zig build test-fast` runs the tests of the machine, the app core, its journeys, the layers and
the macOS shell's layer, the parsers of git's output beside the executors, the tokeniser of
grammars and `zig build test-syntax`, which compares it on the grammars the app ships with the
tokens of vscode-textmate in `test/syntax/`, the check that `THIRD_PARTY_NOTICES.md` holds the
grammars' notices, the scripts of the simulation, and the exploration with two seeds and a small
budget held to the invariants alone, in half a minute and with no git and no node. `zig build test-sim` runs the
simulation alone, in a slot as the suite is (`tools/slot.sh test zig build test-sim`), and
`zig build test-sim-daily` the exploration in `ReleaseSafe` with seeds of the day, which it says
first and `-Dseeds=…` runs again; a job of GitHub Actions runs it each day
(`.github/workflows/daily-simulation.yml`). `zig build test-git` runs the tests against git and the fake
git without the simulation, and `-Dtest-filter=<words>` keeps those whose names hold the words,
in a slot as the suite is (`tools/slot.sh test zig build test-git -Dtest-filter=…`).
`zig build probe` explores, and runs sessions through a host, for a fault `tools/mutate.zig`
planted in the app core (`tools/mutants-run.sh`). `zig build shell-report` prints which of the
machine's views the macOS shell doesn't draw and which of its actions it doesn't send, and
fails nothing.

### Running the app on macOS

It needs macOS 26 or later and Xcode's Swift toolchain with the SDK of macOS 27. GitDesk runs
with git 2.38 or newer, and its start says so where the git it finds is older
([ADR 0162](docs/adr/index.md#0162),
[ADR 0299](docs/adr/0299-a-branch-is-stacked-on-its-parent.md)).
One command builds the core and the shell and runs GitDesk:

```bash
zig build run
```

`zig build shell` builds it without running it, as `shells/macos/.build/GitDesk.app`, and
`zig build shell -Doptimize=ReleaseSafe` builds it as it ships: optimized, with Zig's safety
checks, so that a failed assertion of the core ends the app
([ADR 0242](docs/adr/0242-the-core-asserts-what-must-hold-where-it-holds.md)). A core without
them (`ReleaseFast`, `ReleaseSmall`) is not built.

One command builds it as it ships and installs it as `~/Applications/GitDesk.app`, in place of
the one there:

```bash
zig build install-app
```

`-p <folder>` installs no app: it names the folder of the core's library and header (below).

To try it without touching the state of an installed GitDesk or your global git config, give it
a folder for its state and a home of its own, where git keeps the global config:

```bash
mkdir -p /tmp/gitdesk/home
GITDESK_STATE_DIR=/tmp/gitdesk/state HOME=/tmp/gitdesk/home XDG_CONFIG_HOME=/tmp/gitdesk/home/.config \
  shells/macos/.build/GitDesk.app/Contents/MacOS/GitDesk
```

`zig build smoke` builds the app and runs `shells/macos/smoke.sh`, which runs the built app
without a person in 77 parts, each in sessions of its own on a repository and a state of its
own, in a temporary folder, with a PNG of each step: from the onboarding and a first commit,
through the diff, unified and side by side, its lines picked, its text selected and found, the
history, its reorder, squash and fixup commits, the words the commit form and an issue's text
complete, the branches,
the remotes' branches, the worktrees, a
comparison, the tags, a commit exported as a ZIP and saved as a patch, a `git am` and rebases
stopped at patches, a patch of the changes created and applied, the dialogs, the settings,
what the menus copy, the Help menu, the windows of the keyboard shortcuts and About, what
VoiceOver is told, a clone cancelled and the list of repositories, to git's questions through
the askpass helper of the bundle and a quit as the app starts. The head of the script says what
each part drives. `zig build smoke -- <part> …` runs the parts named alone, such as `split` or
`history`, and `shells/macos/smoke.sh --list` names them all.

It runs them in the session of a second user of the Mac, so the app takes no focus from you:
`gitdesk-smoke`, or the user `-Dsmoke-user=<name>` names. Make it once, a standard user, in
System Settings › Users & Groups, then stage its runner and install it:

```bash
zig build smoke-runner
```

prints the one command to run in that user's Terminal, logged in by fast user switching. Switch
back and leave it logged in: the parts run there, and their output, status and snapshots come
back here. Where it has no session, or the runner is not installed, `zig build smoke` fails at
once and says what to do. `zig build smoke -Dsmoke-display` runs the parts on your own display
instead, where the app takes the focus and needs the display awake.
A failure names the part, the command of `smoke.sh` that failed and the folder of the part, and
a failed session the command of its UI script and why, with a PNG of the window. A job of GitHub
Actions runs it on each push to `main` (`.github/workflows/smoke-test.yml`), on a Mac GitHub
hosts, a part at a time; its summary names each part that failed with the command that runs it
alone, and its artifact `smoke-test` holds the snapshots and the logs of each part.

When `GITDESK_RECORD` names a file, GitDesk records the session there, a line as each message
is done, so a session that crashes leaves every message but the last
([ADR 0080](docs/adr/index.md#0080),
[ADR 0160](docs/adr/index.md#0160)).
The log replays on the app core alone, without git, and the replay says where it ended, and
at which message it took another course than the session, if it did. Its first line names the
build it was recorded on, the commit with `+changes` where git listed a change, and the replay
names it beside its own: where the two differ, a message that took another course may have been
led so by a change between them, and the replay says to run it on the build of the log; where
they are the same, it is a fault
([ADR 0281](docs/adr/0281-a-log-names-the-build-it-was-recorded-on.md)). A log recorded on
another machine, whose names, types or tables differ, is refused:

```bash
zig build replay -- session.log
```

Other build steps:

- `zig build`: Writes the core for a shell to link: `zig-out/lib/libgitdesk.a`, the dynamic
  library beside it (`libgitdesk.dylib`, `libgitdesk.so` or `gitdesk.dll`),
  `zig-out/include/gitdesk.h`, and the askpass helper and the command line tool a shell ships,
  `zig-out/bin/gitdesk-askpass` and `zig-out/bin/gitdesk`;
  `zig build -p <folder>` installs them there instead, and `zig build shell -p <folder>` builds
  the macOS shell on the core there
- `zig build header`: Writes `zig-out/include/gitdesk.h` alone
- `zig build notices`: Writes the notices of the grammars the app ships, the last section of
  `THIRD_PARTY_NOTICES.md`, from those their packages carry
- `zig build syntax-reference -Dvscode-textmate`: Fetches vscode-textmate and vscode-oniguruma
  and runs them in node on the files of `test/syntax/`, whose tokens it writes beside them, for
  `zig build test-syntax` to compare the tokeniser with; it needs node, and is run after a
  change to the grammars or to the files
- `zig build bench`: Measures what the view models of the history, a commit's menu and the
  changes view cost with a long history or many changed files, and what a `shown` event costs
  with one window of a repository and with three (`bench/view_models_bench.zig`);
  `-Doptimize=ReleaseSafe` measures them as the app ships
- `zig build bench-status`: Measures what a read of the status costs against real git with 50,
  500 and 5 000 commits of the history loaded, and each command it runs, in a repository of
  10 000 commits it makes, or in the one `zig build bench-status -- <folder>` names, which it
  only reads (`bench/status_bench.zig`)
- `zig build sample-repos -- <dir>`: Builds five sample repositories anew in a folder outside
  every repository, the same commits and refs at each build, with five tasks for each in
  `<dir>/tasks/`, for someone who doesn't know GitDesk to work in it; `zig build sample-check --
  <dir>` says which tasks hold ([testing](docs/architecture-testing.md#sample-repositories)); a
  sample's name after `<dir>` builds or checks that one alone
- `zig build drive -- <sample> <dir>`: Starts the app on one sample repository in the second
  user's session, where `zig-out/bin/gitdesk-drive <dir> <command>` clicks, drags, scrolls, types
  and presses keys at points of a picture of its screen, one command at a time, and prints the
  next picture's path, until `gitdesk-drive <dir> end`, which checks the sample's tasks; `<dir>`
  keeps the pictures, the log of the commands and the check
  ([testing](docs/architecture-testing.md#shell-a-driven-session))

### Linking the core

A shell includes `gitdesk.h` and links one of the libraries. With a C compiler:

```bash
cc shell.c -Izig-out/include zig-out/lib/libgitdesk.a -o shell
```

```bash
cc shell.c -Izig-out/include -Lzig-out/lib -lgitdesk -Wl,-rpath,zig-out/lib -o shell
```

A shell creates the core with `gd_create`, whose `gd_settings` are all the core gets: the
folder of the app's state and the git program, both absolute paths, and in `gitEnvironment`
what git runs with, field by field: the search path, the home folder and the others, each from
a variable of the shell's environment (docs/architecture-core-abi.md has the table). The
core reads nothing of the process itself, and git gets only those variables and the ones
GitDesk sets. In `can` a shell names what it can do of what a shell may lack, cases of
`gd_ShellCan`, whose one case is a chooser of the program a folder opens with; GitDesk ships no
command-line tool, so no case is for one
([ADR 0258](docs/adr/0258-gitdesk-ships-no-command-line-tool.md)). The core offers no action
that needs a case the shell doesn't name
([ADR 0175](docs/adr/index.md#0175)),
and the macOS shell names the chooser of a program, an open panel of applications behind
Repository › Open With…. It names the folder `GITDESK_STATE_DIR` names, if it is set, else
`~/Library/Application Support/GitDesk`, and the first `git` on its `PATH`, else
`/usr/bin/git`. Where `gd_create` makes no core it returns `NULL` and says why in the
`gd_create_failure` a shell passes: a kind, which the shell words for a person, and a sentence
for its log ([ADR 0275](docs/adr/0275-the-librarys-create-says-why-it-made-no-core.md)). The
callbacks come with `gd_start`; a message sent before it is dropped.
