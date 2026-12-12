# 4. Where state lives

Section 4 of [GitDesk's architecture](architecture.md).

Why: [ADR 0004](adr/index.md#0004); for forms,
[ADR 0005](adr/index.md#0005) and
[ADR 0046](adr/index.md#0046).

The library's rule, applied to GitDesk:

## Windows

- Which windows are open, and what each shows
  - Owner: the runtime, which holds each window's kind, params and stack of views; the app core
    keeps the model of each open window by its id (`App`, `src/app/windows.zig`; `Window`,
    `src/app.zig`), made at
    `onOpenWindow` and freed at `onCloseWindow`, and one model for what runs in no window, the
    start and a quit sent to the app. What is no window's is one `Shared` (`src/app/shared.zig`):
    the list of repositories, their
    aliases and the worktree each keeps open, the identity, the settings, how a diff is shown,
    the programs found and the time. The live state is two: the app's (`State`: the welcome, the
    list, a start that failed, what the shell can do and the settings), which the conditions read
    with `.state(…)`, and each window's (`WindowState`: its repository, selection, history and
    filter), read with `.window(…)`. Every kind, the settings and About too, has the state of a
    window, so a view shown in any reads it the same; theirs has no repository open
    ([ADR 0236](adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md))
  - Why: A repository opens in a window of its own, `Repository`, whose params are its path, or
    none for the welcome and the blank slate, and the settings and About are the windows
    `Settings` and `About`. A repository is open in one window at most: one picked from the list
    that another window shows brings that one forward (`Select.Route`, the projection
    `repositoryElsewhere`, by the windows' params). One picked otherwise opens in the window in
    place of its own: `Op.SwitchRepository` reads its status and saves it, then `.reopen` gives the
    window its params, and the window's start, `Op.OpenWindow`, takes the status the switch read
    (`Shared.handoff`). What a clone, a create or an add made opens in the window it was made in
    the same way: `.reopenWith` gives the window the params the hook `reopens` reads from what the
    call kept (`Kept.opens`), which no context holds
    ([ADR 0239](adr/0239-a-window-takes-the-params-a-call-found.md)). One GitDesk knows already
    opens as it is, as one picked from the list, with nothing handed over or saved again
    (`madeKnown`): open in another window, that window comes forward and the dialog it was made in
    closes (`notMade`). A window that opens a repository while a removal of it runs waits for the
    removal, as a call of its repository, and then opens one the list doesn't hold: it saves it
    first (`State.Open`), and the list holds it again. A linked worktree
    opens in its repository's window. A request from outside GitDesk, from the command line tool,
    the Dock or `open`, is an action of the app: `Op.OpenFromOutside` locates its folder
    (`Git.Locate`), and `.openWith` goes on in the window of the repository of the list it found,
    which comes forward or opens, else in a window of none, with `Arrive.Route`: first the
    working tree the folder is in, a linked worktree or the repository's own folder, where the
    window has another open (`Op.ArriveInWorktree`, which comes back to the route), then the
    history it asks for (`Op.Arrive`), or the dialog that adds or clones a repository. What the window is to
    show waits in `Shared.arrival` until it does; a window with a dialog open comes forward as it
    is ([ADR 0294](adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md),
    [ADR 0295](adr/0295-a-call-of-no-window-goes-on-in-the-window-it-found.md)). The model of a
    window reads only the calls of its window (`running` as the app core hands it on)

## Repository facts, the selection, the diff and the history

- Repository facts (status, branches, commits, stash, operation in progress)
  - Owner: core
  - Why: Conditions and operations read them
- Selection: the file, commits, compare branch
  - Owner: core
  - Why: Operations act on it. A file is selected when the call that loads its diff starts, not
    when the diff arrives, so its row is highlighted before the diff is read, and the diff area
    says the changes load: the view model finds the call in `running` whose request is the
    diff of the selection (`Running.call`,
    [ADR 0131](adr/index.md#0131),
    [ADR 0133](adr/index.md#0133)). A
    call that waits for another of its repository, such as a push, starts once that one ends.
    The history shows the details, the files and the diff of the commits selected while its list
    shows every one of them: a commit of the comparison's other tab, or one a merge took out of
    the tab, stays selected and shows nothing
    ([ADR 0144](adr/index.md#0144))
- The description of the one commit the history shows: whether it is expanded, and whether it is
  longer than its box collapsed
  - Owner: core (`Selection.description`, `src/app/selection.zig`); the measure is the shell's
  - Why: The button that shows it whole is offered, and worded, by the core: `CommitDetails.toggle`
    while it is expanded or longer than its box, with its help and its label, and
    `commitDescription.toggle` expands and collapses it. Only the shell can tell whether the text
    is longer than its box, at the width it draws it: it reports that with
    `commitDescription.measured`, offered while the details show a description, each time its
    measure differs from what the model says and once per commit and value, never while the
    description is expanded. Other commits selected collapse it and forget the measure, as GitHub
    Desktop's `SelectedCommits` resets `isExpanded`; the same commit selected again keeps both
    ([decisions](decisions.md))
- The text selected of the diff shown
  - Owner: core
  - Why: What a copy holds is the core's: the lines of one side in the split layout, without
    their signs and numbers, and the rows of Words as drawn, removed words included. A
    selection made in the layout Words names its rows, and holds only while diffs are shown so
    ([ADR 0289](adr/0289-the-diff-compares-by-words.md)). The shell reports what the mouse
    selects, and draws the part of each row the core says is selected. It is of the diff shown,
    and stays while a diff read again has the same text, as a refresh of the same file has
- What the rows of the diff shown are made of: `DiffView.rowsKey`
  - Owner: core, made in the view model of each event and kept nowhere
  - Why: A shell that holds the rows of a long diff reads them again only where they may have
    changed. The key is made of what the rows are made of: the diff held, its lines' colours
    among it, which a copy of the diff copies (`Held.set`), by how many times the
    selection's `diff` changed (`Held.changes`, which only `set` and `clear` change), the kind of
    file it is of, and what the rows say of it (`diffs.Marks`: the lines the next commit picks,
    whether lines toggle and hunks grow, the text selected, and whether diffs are shown in the
    layout Words, whose rows it names). No step bumps it; a step that
    changes what rows are made of changes the key with them. Rows read again the same may have
    another key. The journeys hold it after every event: where a window's diff keeps its key in
    the same view, its rows read whole are the same
- What the rows of the history's commits and of the sidebar are made of: `CommitList.rowsKey`
  and `Sidebar.rowsKey`
  - Owner: core, made in the view model of each event; the commits of each list the app core
    holds by a hash of what it holds (`CommitList.key`, set with the list)
  - Why: A shell that holds the rows of the history read past its first page, or the sidebar's
    rows, reads and draws them again only where they may have changed. The history's key is made
    of what `listed` makes the rows of: the commits listed and those of the history by their
    `CommitList.key`, the commits selected, whether the repository has a remote, the tags that
    wait for a push, whether a comparison or another branch is shown, whether the graph is drawn,
    and the model's time, by which an author's time is worded. The sidebar's is a hash of its
    rows, all but which area is selected. The journeys hold both after every event: where a
    window's history or sidebar keeps its key, every row, read whole, is the same
- The search of the history: the text of its field, the file whose history is shown and the
  person whose commits are, by their e-mail address
  - Owner: core, one per window (`HistoryModel.search`, `src/app/history.zig`), with the commits
    found so far, read by git a page at a time from the history listed as the search started
  - Why: The three hold together, and git finds the commits of each over the whole history,
    which the pages loaded don't hold (`HistoryPage.search`, `file`, `author`). One person's
    commits are asked for from any area (`history.author`, `Op.ShowAuthorHistory`), which shows
    HEAD's history from another; it ends a comparison, as a file's history does. The model names
    who over the list (`HistoryModel.authorFilter`) and counts their commits, and
    `history.author.clear` ends it, reading the text and the file's history again over every
    author's commits ([decisions](decisions.md))
- The graph of the history: the lane, the colour and the lines of each commit's row
  - Owner: core, laid out with each list the app core holds, when the list is set
    (`CommitList.graph`, `src/app/graph.zig`), from the commits' parents, which git's log reads
  - Why: A row is drawn alone, and a page read later goes on the lanes of the rows before it:
    laid out once for the whole list, each event costs nothing of it, and a range read by the
    shell carries its rows' graph as `listed` makes them
- The history's options: whether the graph is drawn, and the order of the commits
  - Owner: core, one for the app (`Shared.history_options`), saved under the key `history` of the
    saved state; the order each window's history was read in is the window's
    (`HistoryModel.order`, `branch_order`)
  - Why: An order picked reads the status of the window in it, and every other window takes it at
    its next read; a page or a status read in another order than the history holds is dropped,
    so the pages of a history are of one order

## Notices, errors and menus

- The notice: what a call that failed with no dialog to say so failed with
  - Owner: core, one per window (`Window.notice`, a `Failure`)
  - Why: A call that runs beside the user, a task's among them, opens no dialog: its failure is
    the window's notice (`t.Notice`), until a call of the same operation works, a status is read
    where it said none could be, or another working tree opens in the window, as everything a
    notice says is of the one open. A window of no working tree holds none: the welcome, the blank
    slate, the start that failed, a repository that is missing, About and Keyboard Shortcuts; the
    settings hold the notice of a change that failed to save, which their pane draws. The models
    of the views that draw it carry it: the changes, the history and the stash, and the dialogs.
    The main view draws it under a menu and a popover too, whose models carry none, so a failure
    while one is open shows beside it, and stays once it closes; a dialog draws it under its
    message, but for the error dialog whose
    error says what it does: the call failed for that alone, that the status after its command
    couldn't be read (`Failure.said`, the cause that call failed with), or its error's cause is
    the notice's. The dialog's view model reads the error the dialog holds
    ([ADR 0269](adr/0269-a-view-an-error-opens-holds-the-error.md))
- The error the error dialog shows: what failed and why
  - Owner: the machine, in the frame of the dialog, which an error route opened
  - Why: The view model words the title by the operation whose call failed and the message by
    the error's cause, and "Open in Terminal" is offered by a condition that reads it
    (`failedInGit`). The core keeps no copy: the dialog holds its error until it closes, so its
    message stays while a command an item of it started runs, after that action cleared the
    window's error ([ADR 0269](adr/0269-a-view-an-error-opens-holds-the-error.md))
- The app's error, which no window shows: what failed and why
  - Owner: the machine, in the app's slot, with the operation whose call failed, until an action
    of the app clears it
  - Why: The app core words its alert from it with each event that carries it
    (`App.appErrorModel`, `t.AppErrorModel`): the title by the operation, of those whose error
    can stay the app's, which is the help's alone (`texts.appErrorTitle`: "Couldn't Open the
    Page"), and the informative text by the cause. The core keeps no copy
    ([ADR 0270](adr/0270-the-apps-error-has-a-model-the-app-core-builds.md))
- What a menu was opened on: a commit, a worktree
  - Owner: the machine, in the params of the menu and of what it opens
  - Why: The model holds no commit and no worktree of a menu. The menu of a commit holds its
    `sha`, the menu of a worktree its `worktree`, and the dialogs and operations reached from
    them declare the same param, so each acts on the commit or the worktree of its own menu,
    whichever menu opened before and however the list changed since. The model of a menu reads
    the param, and the conditions of its actions read the projections of it, which the app core
    answers from the index of each list of commits and from the worktrees of the status:
    `commitPushed`, `commitTagged`, `commitIsHead` and `commitRewritable` of `sha`, and
    `worktreeRemovable` and `worktreeIsOpen` of `worktree`, the latter also of the worktree a
    route's context names. The menu requires its row by such a projection, `commitIsListed`, and
    the menu of a diff's gutter its rows by `diffIsOfPath`, `diffIsOfCommit` and `diffHasRow`
    ([ADR 0196](adr/index.md#0196))
    ([ADR 0166](adr/index.md#0166))
- What the menu bar acts on: the file and the one commit selected
  - Owner: core (the app core), in the selection of the window's model
  - Why: An item of the menu bar is an action of the main view that is given what is selected
    (`Window.given`), asked by the runtime where the item's condition reads it and as it is
    sent, which fills its context as a menu's param does; so the condition, the dialog and the
    operation of the item's context menu serve it, and the state keeps no copy of the selection
    ([ADR 0267](adr/0267-an-action-takes-what-the-app-core-gives-it.md))

## What is saved: settings, tags that wait and pinned branches

- Settings, the windows open at the last quit, the worktree each repository has open
  - Owner: core, in its saved state (`state.json`,
    [ADR 0235](adr/0235-what-gitdesk-saves-on-disk.md)). Every effect that reads or writes it
    takes the turn `SavedState`, and the store holds no lock. A quit saves the repositories open
    in windows, the one acted in last last (`Op.SaveWindows`, `State.Windows`), but while the
    start has not read the saved state (`Shared.loaded`) or after a start that failed; a window
    whose start still opens its repository (`Window.opening`) is saved by the one it opens, which
    that start records once it opens. The start opens them again (`.openEach`), those of the
    repositories the list holds; a file of the GitDesk of one window names its current repository,
    whose window opens. A shell holds no setting and sends none: the settings come
    with `State.Read`, the settings' window changes them as a form, each field applied at once,
    and a confirmation's box "Do not show this message again" turns its prompt off
    ([ADR 0119](adr/index.md#0119)). A field a step changed, in whichever window its call ran,
    the settings' window shows at once, and the fields it left keep what was typed in them
    (`App.shareSettings`). What a field applied waits to be saved in `Shared.pending`,
    apart from what was saved, until a call of `Op.SaveSettings` that wrote it is done; the pane
    of the settings shown is `Shared.pane`, saved as `settings.pane`
    ([ADR 0260](adr/0260-the-settings-apply-a-change-at-once-in-a-pane-per-region.md)).
    GitDesk's commit templates are saved as `settings.commitTemplates`, each a name and a text,
    which saved state without the key reads as the starter, `CommitTemplate.starter`;
    a list changed waits in `Shared.pending_templates`, and the template the pane Templates
    selects is `Shared.template`, whose name and text are the form's fields `templateName` and
    `templateText`; a pick of the commit form's menu Templates fills its message with git's
    template or one of these
    ([ADR 0292](adr/0292-gitdesk-keeps-commit-templates-of-its-own.md)). The store reads a
    template whose text is the starter's with angle brackets, unchanged, as the starter, whose
    placeholders are `<#name#>`. The placeholders of a text are no state: `forms.placeholders`
    finds them, in bytes, as each view model is made, the commit form's in `ChangesModel` and the
    Message's in the settings' `FormDialogModel`. What the last pick set is kept in
    `Window.template_pick`: while the form holds it, `ChangesModel.selectPlaceholder` names its
    first placeholder by the number of the pick, which a shell follows once; an edit that changes
    the message ends it. A message with a placeholder left is not valid, so `commit.submit` is not
    offered, and the field that holds the first says why
    ([ADR 0307](adr/0307-a-placeholder-in-a-template-is-written-as-xcode-writes-one.md)).
    The groups of the repositories are saved as `repositoryGroups`, each a name and the paths of
    its repositories, an empty group too, which saved state without the key reads as none, and
    the store reads with a repository in its first group alone and only those it keeps;
    `State.RepositoryGroups` writes them all, as a step of `Op.SaveSettings` where a change of
    them waits in `Shared.pending_groups`, and `State.Forget` takes a repository out of its
    group. They are `Shared.groups` as saved; the group the pane Repositories selects is
    `Shared.group`, whose name is the form's field `groupName`
    ([ADR 0296](adr/0296-repositories-are-kept-in-groups-the-person-names.md)).
    The diff and merge tools the person added are saved as `settings.customTools`, each an id the
    core makes, `custom-` and a number, a name, a diff command, a merge command and whether the
    merge command's exit code is trusted, which saved state without the key reads as none; the
    diff and the merge tool chosen name one by its id, as one found, and nothing of them is
    written to git's config. A list changed waits in `Shared.pending_tools`, and the tool the sheet
    Custom Tools selects is `Shared.custom_tool`, whose fields are the form `CustomToolsDialog`'s;
    a new tool takes no id the settings name, so one removed while chosen stays "Not found"
    ([ADR 0297](adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md)).
    Whether the sidebar lists the Issues, the group Milestones and the Reflog, which View's
    checked items show and hide (`SidebarSection`), is saved as `settings.showIssues`,
    `settings.showMilestones` and `settings.showReflog`, which saved state without a key reads
    as shown; what View shows now is `Shared.sections`, which the conditions read in the
    settings of the live state, and `Shared.sections_wait` while it waits to be saved by
    `Op.SaveSettings` ([decisions](decisions.md)).
    The diff settings are saved as `diff`, the layout Words as `unified` with `words: true`,
    which a GitDesk without Words reads as the unified layout, and the store reads back as Words
    ([ADR 0289](adr/0289-the-diff-compares-by-words.md)). The tab that compares the two versions
    of an image, `Shared.image_compare`, is saved with them as `diff.imageCompare`, which saved
    state without the key reads as `twoUp`; `Op.CompareImages` writes it with `State.ShowDiffs`,
    as `Op.SaveDiffSettings` writes the layout, and the model takes it once it is written
    ([ADR 0302](adr/0302-how-images-are-compared-is-kept-between-launches.md)).
    The editor and the terminal are among them, each a program by the shell's id and its name, or
    none for the default; which programs are installed is the shell's, which lists them each time
    the settings open
    ([ADR 0207](adr/index.md#0207))
  - Why: They survive restarts, and conditions read them
- The tags made in GitDesk that wait for the next push, of each repository of the list
  - Owner: core, in its saved state (`Saved.tagsToPush`), and in the model as `Shared.tags_to_push`
    ([ADR 0253](adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md))
  - Why: A push takes them, as GitHub Desktop's does, and they survive a quit. `Op.CreateTag`
    adds its tag and `Op.DeleteTag` takes its tags out, each with `State.TagsToPush` after its
    command; a push, a force push, a publish and the publish of the repository settings name them
    in `Git.Push` and save none once it succeeded, whichever remote it went to; a removal of the
    repository forgets them with it. The call reads them as it starts (`Kept.tags_waiting`,
    `Kept.tags_after`). Each status read is handed those of its repository and names those the
    repository lacks (`Status.goneTags`): deleted outside GitDesk, they leave the model at once
    and the file at its next write. The model counts the rest in `Status.unpushedTags`, which the
    remote's status, its button's count and help, and the history's mark of a commit with one of
    them read
- The local branches pinned to the top of the sidebar, of each repository of the list
  - Owner: core, in its saved state (`Saved.pinnedBranches`), and in the model as
    `Shared.pinned_branches`
    ([ADR 0293](adr/0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md))
  - Why: They survive a quit, in every window of the repository. `Op.PinBranch` and
    `Op.UnpinBranch`, Pin and Unpin of a branch's menu, each write them with
    `State.PinnedBranches`; `Op.RenameBranch` writes them after its command where the branch was
    pinned, its pin on the new name, and `Op.DeleteBranch` and `Op.DeleteBranches` without the
    branches deleted; a removal of the repository
    forgets them with it. The call reads them as it starts (`Kept.pins_after`). Each status read is
    handed those of its repository and names those the repository lacks (`Status.gonePinned`):
    deleted or renamed outside GitDesk, they leave the model at once and the file at its next
    write. The sidebar's group Pinned lists those the status has (`Sidebar.pinnedBranches`), and
    Branches the others

## Forms, what git asks and filters

- The values of a form
  - Owner: core (the app core), in a `uim.FormStore`. A form opens with the `initial` of its
    fields type (`src/types/forms.zig`) and the params of its view, each filling the field of its
    name (`openFor`,
    [ADR 0066](adr/index.md#0066)); the app core presets it
    from the model after, the Local Path of a clone, a new repository and a new worktree with the
    default folder of the person's home (`t.default_folder`, [decisions](decisions.md)), the year
    of a new repository's license with this year, of the model's time in the shell's time zone
    ([ADR 0272](adr/0272-the-shell-passes-the-time-and-a-new-license-names-this-year.md)), and sets it
    when a call is done: the summary after an undone commit or when amending starts. A path typed
    as `~` or from `~/` is read from that home where the form is checked and where its request is
    made (`forms.wholePath`, `forms.inFolder`); the field keeps what was typed.
    A dialog that opens another in its place with what its form holds, as the one that adds a
    repository opens the one that creates one with its path, does so by what the app core gives
    the action (`Window.given`), which fills the params of the dialog it opens, and those its
    fields ([ADR 0267](adr/0267-an-action-takes-what-the-app-core-gives-it.md)).
    The commit message outlives `ChangesView`, and is of the working tree open (below); another
    form is forgotten when its view closes
  - Why: Request builders and steps read them. Whether the form is valid, its errors, hints
    and edits are the library's: `validate` (`src/app/forms.zig`) is asked for them. The app
    core keeps which fields the user edited since the form opened or the core set it
    (`Window.touched`); a field that is empty and untouched is quiet, so the form is not valid and
    a shell shows nothing under it
    ([ADR 0101](adr/index.md#0101)). So is an untouched name of a rename that is the one it
    renames, as the dialog opens with it: "Enter a new name" shows once it is edited (`unchanged`).
    So is the branch of the merge or the rebase dialog that the
    status's counts say brings no commit, whose status line says so
    (`forms.quietBringsNothing`, [decisions](decisions.md)). A
    submit the form refused, by the runtime or as `prepare` checked it again, touches every
    field, so every error shows
    ([ADR 0126](adr/index.md#0126)). The form of a dialog that asks git's question, its password,
    passphrase or answer a `uim.Secret`, opens with what git named, the username where the URL
    has one, is read by the step that answers git while its dialog is still open, and closes with
    the dialog: one asked again opens empty
    ([ADR 0252](adr/0252-git-asks-for-credentials-in-a-dialog.md))
- What git asks, while it waits
  - Owner: the runtime, as the params of the dialog a call asks with and its entry in `running`
    (`asking`); the command that waits is the executors', by the id of the call
  - Why: Nothing of the model changes while git waits: the dialog's words are made from its
    params, and what a view under it shows of the call is its entry
    ([architecture-operations.md](architecture-operations.md), "git's questions")
- The filter of the changed files: a text and five options, `included`, `excluded`, `new`,
  `modified` and `deleted`, of the working tree open
  - Owner: core (`Window.filter`, `src/app/filter.zig`), not saved, and empty again when another
    working tree opens
  - Why: What it hides decides what "include all" acts on and whether a commit asks first
    ([ADR 0153](adr/index.md#0153)). A file shows when its path
    holds the text, whatever the case of its letters, and it passes both kinds of options,
    `included` and `excluded` one, `new`, `modified` and `deleted` the other: a kind none of whose
    options is on, or one of whose options that are on holds for it. A file included in part is
    included; a file conflicted or resolved, the kind its row says (`Window.kindSeen`), always
    shows, and is of none of `new`, `modified` and `deleted`, as GitHub Desktop's filter takes
    it. `ChangesModel.files` are the files that show, and
    `filesLabel` counts them against all; `includeAll` says how those are included, and
    `changes.includeAll.toggle` includes or leaves out those. A commit takes every file included,
    hidden or not, and asks first in `ConfirmCommitFilteredChangesDialog` while one is hidden
    (`filter.hidesIncluded` of the state). A file selected that the filter hides is selected no
    more. The text is the payload of `changes.filter`, which a shell sends with each keystroke and
    which is refused as stale for a view stack that is gone, as an edit is; `changesFilter.toggle`
    turns an option on or off and leaves `ChangesFilterPopover` open, whose model counts the files
    each option holds for without the filter; `changes.filter.clear` empties both, offered while
    the filter hides every file and, in the popover, while an option is on
- The filter of the list of repositories: a text
  - Owner: core (`Window.repository_filter`), not saved; it stays while the window is open, for
    the next time the list opens, as GitHub Desktop keeps it in memory
  - Why: `RepositoryListModel.sections` hold, in each group's section and in Other, the
    repositories whose name, the alias or the folder's, or whose folder's name it matches, the
    closest first, as `src/app/fuzzy.zig` ranks the issues a field finds
    ([decisions](decisions.md)); a section it leaves empty is none
    ([ADR 0296](adr/0296-repositories-are-kept-in-groups-the-person-names.md)). The text is the
    payload of `repositoryList.filter`, which a shell sends with each keystroke
    (`Op.FilterRepositories`)

## Issues, the commit form and the area shown

- The issues and milestones of the working tree open, what the list of the area Issues shows of
  them and the issue selected
  - Owner: core (`Window.issues`, a `t.Issues` as `Git.Issues` read it, and
    `Window.issues_area`, `src/app/issues.zig`), not saved, and gone when another working tree
    opens
  - Why: The sidebar counts the open issues and lists the open milestones from them, and the list
    and the detail are the core's ([ADR 0286](adr/0286-issues-are-an-area-of-the-window.md)).
    They are read as a window opens a working tree, after its status, and again by every
    refresh, last, the area shown or not (`Op.ReadIssues`, `Op.RefreshStatus`): the row counts
    them and the milestones are listed from the start. None are held until a read of them
    succeeded in the working tree open: its row has no count and no milestone is listed before,
    and the area reads them as it is shown. A read that fails keeps what was read before. The
    list shows the issues in the state Open or Closed,
    of the milestone the sidebar selected, with the label picked, by its name, which a read that
    moves its place keeps, and holding the search text; a milestone or a label the issues read
    hold none of filters nothing. A sub-issue's row follows its parent's where the list shows
    the parent; which parents are open, as folders, the shell keeps, as it keeps the sidebar's
    folders. The area lays the issues out as that list or as a board (`IssuesArea.layout`,
    `issues.layout`), a choice of the window kept while it is open, whatever working tree it
    opens, and not saved. The board, as git-native-issuez's terminal UI has it, has a column
    per workflow state, in their order, then done work (`IssuesModel.columns`), the same filter
    picking its cards, each column's in the person's order (`Issue.rank`); done work says it is
    hidden while the filter shows the open issues, and the workflow states that open work is
    while it shows the closed ones. `issue.move` names the card's issue, its column by its place
    and the card it lands before, and `Op.EditIssue` writes it as `IssueChange.move`, checked
    against the board read: a workflow state only an issue names (past `Issues.configuredStates`)
    takes no card of another column, done work none with an open sub-issue and the workflow
    states no done one under a closed issue, and a card that would land where it is writes
    nothing. While its call runs, the board shows the card where its request puts it, read from
    the calls in flight; once the write failed, the issues read again show it where it was. A
    move sent while another of the working tree runs is checked against the issues as read
    before that one is written. The detail of the issue selected, in the list as on the board,
    holds the board's columns it can be moved to (`IssueDetails.workflowStates`): the one it is
    in checked, with the moves in flight on the board, and each other the `issue.move` that puts
    it last there, none where it lands not, which its workflow state's pop-up and Issue › Move to
    send. The columns are customized as the workflow states the settings
    name, in the dialog `EditColumnsDialog` (`issues.columns.open`, `src/app/columns.zig`): its
    form `EditColumnsFields` holds the list, each row with the state it was as the dialog opened,
    null for one added, which tells a rename from a state removed and another added;
    `issues.columns.add`, `issues.columns.remove` and `issues.columns.move` change it
    (`Op.EditColumns`), and a shell renames a row with an edit of the list. A row is refused in
    the words the executor refuses the write in (`t.WorkflowRefusal`, a type of the machine both
    read), and the list as it opened is quiet. Save writes it with the renames
    (`Op.EditWorkflowStates`, `Git.EditWorkflowStates`) to `.gitissuez`, a file of the working
    tree, so the status is read after it, as after any command, and the issues after the status,
    whether the write failed or not; it is withheld where git's config sets the states (`canEditColumns`, of
    `IssuesLive.workflowSource`). The issue selected is held by its id, the filter showing it or not, so a link of
    the detail selects an issue the list hides, and so does the issue the sheet New Issue made,
    before the issues are read again. The sheet's form names a label the issues have by its
    place in their labels: a read while it is open moves each to the place of its name, and one
    no issue has any more becomes a new label of the form, by its name. Which texts of the issue
    selected are edited in place is the core's (`IssuesArea.editing`), and the text typed is the
    form `IssueForm`'s, its field null while it is not edited; another issue selected, the issue
    gone from a read, or the area shown again ends the edits. The description, the comment and
    the sheet's description are documents (`Document`, `src/types/documents.zig`), which the
    shell reports as the person edits: the description's starts as the core reads it from the
    Markdown, and Save, Comment and Create Issue write it as Markdown, a block as read as its
    source (`src/markdown/`,
    [ADR 0303](adr/0303-an-issues-text-is-a-document-read-from-markdown.md)). While the
    description is edited, the core keeps the text the document was read from
    (`IssuesArea.description_read`), which a save writes against, the count of its edits the
    person read (`IssuesArea.description_edits`), which a save expects, and whether a save failed
    as another edited it since; a document with nothing edited is read again then from the text
    as it is now. The documents of the detail's description and comments as they are read name
    what their runs refer to (`Run.reference`, `Run.refersTo`, `src/app/references.zig`), against
    what the window read, with no call of git: an issue of the issues read (`#40`, `gh#40`, its
    id), a person by a login of `Issues.logins` (`@grace`), by their e-mail address, a commit by 7
    to 40 characters of its sha that start one commit alone of the history loaded, the status's
    commits and those related to the issue selected, and a path as code whose whole text is a file
    of HEAD's tree as the window read it last, or a change of the status of a file HEAD has.
    What it knows none of is text. HEAD's files are the window's (`FilesArea.head`): a read of
    HEAD's tree by any call keeps them, the area Files' own, and the task `ReadHeadFiles`, which
    `Op.ShowIssues` starts beside the issues, reads them, quietly, where the window holds none of
    HEAD as it is now; a call
    that moves HEAD reads them again after its status as it reads the area's tree. Completion in an
    issue's text lists them after `\`, with the changed files (`src/app/completion.zig`); the
    commit form lists the changed files alone. A click sends `issue.select`, `history.author`,
    `issue.path.show` (`Op.ShowFiles` of HEAD with the file selected) or `issue.commit.select`,
    whose request checks the text still refers to it. The details of the commit the history
    shows name the same in its summary and description (`MessagePart.reference`, `refersTo`,
    `src/app/message.zig`), beside the addresses and the issues it links (`links.zig`), by the
    same rules against the same reads, but for the issues and the logins, which View's Show
    Issues hides, and a path, which is a whole word of the message, it being no Markdown: all of
    a file's path, after white space or an opening bracket or quote and before white space or
    the punctuation that closes a sentence or a bracket. The History reads no tree of its own:
    a path of a file the status doesn't list is named once the area Issues or the area Files
    read HEAD's files. A click sends `commit.link.issue`, `history.author`, `commit.link.path`
    (`Op.ShowFiles` as `issue.path.show`) or `commit.link.commit`, whose request checks the
    message names it. The document the form holds names
    nothing, and what is written back is the text as read. The two fields of `Run` are beside
    the document [ADR 0303](adr/0303-an-issues-text-is-a-document-read-from-markdown.md) decided,
    and nothing else rests on them. The comment typed is the form's
    `comment`, which another issue selected empties, and so is the text typed to find a parent or
    a blocker, `parentSearch` and `blockedBySearch`, of `IssueForm` and of the sheet's form; the
    core matches it against the issues a field can take and orders them (`IssuePicker`, the
    fuzzy match of `src/app/fuzzy.zig`). What Close Issue and Reopen Issue read of the
    issue selected, its state, an open issue under it and a closed one above it, is the window's
    live state (`WindowState.issues`, `issues.live`). How many issues are not pushed is read with
    them, against the remote a fetch of the current branch uses (`Issues.notPushed`), and the line
    under the list says it while the status names a remote; so is how many git-native-issuez
    could not merge by itself (`Issues.unmerged`), which a line under that says while there are
    any. A fetch, a pull or a push whose sync of the issues failed sets the window's notice
    (`Window.notice`, `issuesNotSynced`) and ends as done, and a sync that goes through ends that
    notice (`issuesSynced`); the remote whose last sync failed with `Remote.Failed`
    (`Window.sync_failed`) keeps the background's fetch from saying it again
- The options of the next commit: bypassing the hooks, a `Signed-off-by` trailer and an empty
  commit
  - Owner: core (`Window.commit_options`), of the working tree open (below), not saved
  - Why: A commit's request reads them
    ([ADR 0171](adr/index.md#0171)), and
    `canCommit` reads whether an empty commit is allowed. `commitOptions.toggle` turns one on or
    off and closes `CommitOptionsMenu`, whose model has an item for each, in the order of
    `CommitOption`, with its words and whether it is on; `ChangesModel.commitOptions` names those
    on in that order, and counts them while one is: "1 option"
- The branches the review of the branches picked
  - Owner: core (`Window.review_picks`), by name, not saved
  - Why: `Op.DeleteBranches` deletes those of them the review lists (`Window.reviewPicks`), and
    `reviewHasPicks` offers its Delete while one is. The review opens with the branches it lists
    that are fully merged picked, and `branchesReview.toggle` picks or leaves a branch it lists
    ([decisions](decisions.md))
- The commit form of each working tree: its message, which of its fields were edited, the options
  of its next commit and amend mode
  - Owner: core, as a `Draft` per working tree in `Shared.drafts` (`src/app/shared.zig`), kept
    while the app runs and not
    saved ([ADR 0235](adr/0235-what-gitdesk-saves-on-disk.md)). A window shows the draft of the
    working tree open in its `CommitMessageForm`, `commit_options` and `amends`, the sha of the
    commit amend mode amends (`src/app/drafts.zig`)
  - Why: Each working tree has its own HEAD and changes, so a message, the options and amend mode
    are written for one: the main worktree and each linked one have their own, as GitHub
    Desktop keeps them in the state of each repository and worktree. After each edit, refused
    submit and step of a window, what its form holds is the draft of its working tree
    (`App.shareDraft`), and every other window that shows that working tree, as a linked worktree
    added as a repository of its own shows it, takes it: one working tree has one form. A switch
    of repository or of worktree, and a window that opens one, shows the draft of the working
    tree opened, or an empty form (`Window.setCurrent`). The core sets the fields, as it empties
    them after a commit: a shell takes them once it has no edit the core has not had
    ([ADR 0238](adr/0238-an-edit-the-core-cant-read-counts-in-its-own-window.md)), and the
    edits it counted are not changed. An empty draft, no message, no option on and no amend
    mode, is none. A commit or an amend empties the message and ends amend mode of the working
    tree it was made in, also where its window closed while it ran; a worktree removed, and a
    repository removed from the list, take the drafts of their working trees with them. Amend
    mode amends HEAD as the status said when it began, and lasts while each status taken names
    that commit HEAD and no conflict waits (`Window.endAmendOffHead`, from `takeStatus`), as
    GitHub Desktop keeps `commitToAmend` ([decisions](decisions.md)): a commit, a checkout or a
    reset made outside GitDesk ends it, one made while the draft waited once its working tree is
    open again, and the message stays as it was. Begun while a conflict waits, it fills the
    message and doesn't start. An empty form that no edit touched starts from the commit template
    the status read (`Status.commitTemplate`, `Window.startFromTemplate`), as each status taken,
    a commit and amend mode left find it, not in amend mode nor while an operation waits, whose
    message git takes in its place: the core sets it, nothing of it is touched, and it is the
    draft from then on
- The area of the repository shown: the changes, the history, the issues, the stash, the reflog
  or the files
  - Owner: core, as the main view at the bottom of the stack: `ChangesView`, `HistoryView`,
    `IssuesView`, `StashView`, `ReflogView` or `FilesView`
  - Why: The sidebar lists the areas, and the model of each of the six main views carries its
    rows beside the toolbar, in its `chrome`, a `Chrome`
    ([ADR 0213](adr/index.md#0213)):
    `chrome.sidebar.areas`, Changes, History, Issues and Reflog each while View shows it
    (`chrome.sidebar.sections`, which checks its item), and Files, while a repository is open, and
    Stashed Changes before Reflog while the current branch has a stash (`repo.hasStash`), none
    while no
    repository is open, each an `Area` worded by `Area.text`, the one shown `selected`, Changes
    with the count of the changed files as its `badge` and Issues with the count of the open
    issues read. `area.select` goes to the area its payload `AreaChoice` names,
    global and offered while a repository is open, whichever area it names: `Area.Route` stays
    on the area shown, and shows another, and `StashView` requires a stash, so the stash's area
    without one shows the changes, under a sheet too, which stays. Issues shows every
    milestone's: `Op.ShowIssues`, whose `then` shows `IssuesView` as the call is made, and which
    reads the issues only where none were read
    ([ADR 0286](adr/0286-issues-are-an-area-of-the-window.md)). Under the branches,
    `chrome.sidebar.worktrees` lists the worktrees of the repository open, as `WorktreeItem`s in
    the status's order, while it has more than the one it was opened in; `worktree.select`, a
    double click, switches to one through `Worktree.Route`, which stays on the one open, and
    `worktree.contextMenu` opens `WorktreeContextMenu`, whose first item, `worktree.switch`, does
    too, withheld on the worktree open (`worktreeNotOpen`, of the projection `worktreeIsOpen`); both are global and
    offered while a repository is open
    ([ADR 0225](adr/index.md#0225))
- Expanded or collapsed sections
  - Owner: shell
  - Why: Nothing reads them; they move to the core as soon as a rule does
