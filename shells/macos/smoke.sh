#!/bin/bash
# Runs GitDesk without a person, in parts, each one or more sessions of the built app:
#
#   first-session        the onboarding, the blank slate's buttons and the clone dialog one opens,
#                        adding a repository, including all files and none, the filter of the
#                        changed files by a text and by an option, the diff of a changed file with
#                        a line wider than the view, lines of it selected and copied, the menu of
#                        its text and the whole file it shows and hides again, the hint of a long
#                        summary, and a commit with a description of two lines, ended by Quit from
#                        the menu bar while the clone dialog is open; the session is recorded
#   lines                lines picked in the diff's gutter by a click, a hunk's header and a drag,
#                        and committed; a line discarded from the gutter's menu
#   commit-options       an empty commit allowed in the menu of the commit options, and made; the
#                        session is recorded
#   commit-template      the commit form started from the template git's commit.template names,
#                        its comments taken out, a commit made from it, and the form started from
#                        it again
#   commit-templates     GitDesk's commit templates: two added and named in the settings' pane
#                        Templates and one removed, the menu of the button Templates under the
#                        description with git's template first, a pick that replaces the message
#                        and ⌘Z that brings it back, and Edit Templates…
#   placeholders         a template's placeholders drawn as pills in the settings' Message, light
#                        and dark; a pick that selects the first in the summary, Tab to the second
#                        in the description and ⇧Tab back, the first typed over, Tab to the
#                        second, typed over, ⌘Z that brings it back, and the commit of the message
#                        typed
#   split               a diff side by side, as the saved state says, a removed line beside the
#                        added one and a run of more removed lines than added, light and dark, a
#                        line of the new side left out from its gutter, and lines of the new side
#                        selected and copied
#   hunk-controls        the controls of hunks' headers and the row after the last hunk, side by
#                        side and unified, light and dark, a short gap shown whole and a hunk
#                        grown down
#   diff-settings        the diff settings: side by side, and hiding white space
#   under-popovers       the changes under a popover: Clear Filter pressed under the filter's
#                        options once they hide every file, a click on the options' button that
#                        closes them, and one click on the commit button under the diff
#                        settings, which closes them and commits
#   text-selection       part of a line of the diff's text selected and copied, a word, the
#                        characters from the middle of one line to the middle of another, a click
#                        that selects nothing; side by side, part of a line of the new side, and a
#                        drag that stays in the side it starts in
#   find                 the find bar of the diff's text: a word found by typing, the next and the
#                        previous match, and Escape, which selects the match as the core's
#                        selection; side by side, over the side that has the focus alone, light
#                        and dark
#   diff-colors          a diff of a Python file coloured by its language: keywords, strings and
#                        comments on removed, added and context lines, and the part of a line that
#                        differs in the text's colour, unified and side by side, light and dark,
#                        and in the history
#   words                a diff by words, chosen in the diff settings: the words removed and added
#                        in a changed line and a removed line break, unstruck, light and dark, text
#                        selected and copied as drawn, the gutter's menu and a click that leave out
#                        a whole change, committed, and Unified chosen again
#   images               the diff of an image that changed, side by side with its sizes, light and
#                        dark, by a swipe, one over the other and by their difference; of an image
#                        added; and of one of a commit in the history
#   history           the history's pages, a merge marked, a selected commit and the way back;
#                        the window titled by the repository, wide and 800 points wide, the
#                        sidebar and the toolbar hidden and shown, and the app, Edit, View,
#                        Branch and Repository menus, the last with its keys
#   history-search     the history's search field: reached by Edit › Find › Find…, a message's
#                        text found past the first page, a prefix of a sha, a text nothing holds,
#                        and Escape that lists the history again
#   history-author       the history narrowed to one person's commits from a commit's menu, its
#                        bar, light and dark, with a search, a text none of theirs holds, and
#                        everyone's again by the bar's button and by View's item
#   history-graph        the graph beside the history's commits, a branch merged and another, by
#                        date and by topology, light and dark, View's options checked as they are,
#                        the graph hidden and shown, and the options kept for the next session
#   file-history        a changed file's history from its menu, its rename followed, a commit
#                        with the file's diff under its old name, searched, Show All Commits,
#                        and a file of a commit's history from the File menu, light and dark
#   commit-links        the links of a commit's message, light and dark: an issue's number of a
#                        remote on github.com, a person and an address, which the UI script
#                        answers in place of a browser, as opened and as refused, and the id of
#                        an issue of `git issue`, which selects it in the area Issues
#   history-references   the issue, the person, the file and the commit a commit's summary and
#                        description refer to drawn as chips, light and dark, with their help, and
#                        what the window knows none of as text; each chip clicked to its view, the
#                        commit's reached by Tab and followed by Return, a line copied with its
#                        chips as their words, and a paragraph that wraps in a narrow window
#   issue-commits        the commits related to an issue in its detail, light and dark: the one
#                        its Fixed-By names, marked, and one whose message names it, each selected
#                        in the history by a click, the second past the first page by a search
#   reflog               the reflog: a commit undone listed and selected with its files and a
#                        file's diff, its menu, a branch made at it, the branch reset to another
#                        entry by Commit › Reset to Entry… once that is confirmed, the Commit
#                        menu's items dimmed with no entry selected, and the Reflog hidden by
#                        View's checked item and shown again
#   files               the area Files: the tree of the last commit, a folder opened, a file's
#                        lines coloured beside the commits that last changed them, light and dark,
#                        two lines selected by a drag and copied, found in the find bar over them,
#                        a binary file's sentence, and
#                        the menu of a file, whose Show File History shows its history
#   blame                a file of a repository named from outside, as `gitdesk blame` names it,
#                        shown in the area Files, and a click in its gutter, which shows the
#                        commit selected in the history
#   files-at-commit      View Repository at Commit from a commit's menu: its files and a file's
#                        lines and blame as they were there, under the bar that names the commit,
#                        light and dark, and Show Current Files, with nothing checked out
#   branches             the sidebar's branches in folders, their marks, their group closed and
#                        opened, a branch's history, and checkouts by a double click, the row's
#                        menu, ⇧⌘K and the Branch menu
#   pinned               a branch pinned from its row's menu to the group Pinned over Branches,
#                        light and dark, its history, its pin kept across a launch and through a
#                        rename, and Unpin
#   stacked              New Branch… stacking the new branch on the one checked out, in git's
#                        config, the mark Behind parent, light and dark, and the stack kept
#                        through a rename
#   parent-branch        Parent Branch of a branch's menu and of the Branch menu: its choices,
#                        the parent checked, and a pick kept in git's config
#   restack              the bar of a branch behind its parent, light and dark, its Restack with
#                        the changes stashed, and Restack of a branch's menu, which checks out
#                        the branch checked out again
#   git-flow             Branch › Git-Flow before and after Set Up Git-Flow…, its sheet with
#                        git-flow's defaults, and Start Feature…, its sheet with the prefix
#                        before the name, which starts the branch from develop
#   git-flow-finish      Branch › Git-Flow's Finish Feature "login"… of the branch checked out,
#                        its sheet, which merges it into develop and deletes it, and Finish of a
#                        branch's menu, the box Delete the branch off
#   git-flow-release     Finish Release "1.4"…, its sheet with the tag v1.4 and a message, which
#                        merges it into main, tags it and merges the tag into develop
#   review-branches     the marks Fully merged and Stale, light and dark; Branch › Review
#                        Branches… with the merged branch picked, the warning of a branch not
#                        fully merged, nothing picked, both deleted, and a review that lists none
#   worktrees            a linked worktree in the sidebar, its group closed and opened, switching
#                        to it and back, and one added by the group's button and removed
#   submodules           the sidebar's submodules with their commits and states, light and dark,
#                        their group closed and opened; Update of a row's menu, and a double
#                        click that opens one in a window of its own
#   submodule-changes    Add Submodule from the group's button, its path checked, and Remove…
#                        of a row's menu with its confirmation
#   issues               the issues `git issue` wrote: the sidebar's count and milestones, the
#                        list with a parent closed and opened, a blocked sub-issue and the links of
#                        its detail, light and dark, the parent's fields, description and comment,
#                        a label, a milestone, the closed ones, a search that matches nothing,
#                        View › Issues by its key; an issue written in the sheet New Issue, its
#                        empty title refused, its title and description edited in place and
#                        cancelled, a label, the milestone and a blocker picked, a comment, a
#                        close and a reopen, the close a parent with an open sub-issue can't
#                        have, a description another changed meanwhile, each read back with
#                        `git issue`; the line of the issues not pushed to a local remote, Sync
#                        Issues read back from a second clone, and a title changed in both that
#                        can't be merged; and a repository with none, light and dark
#   hidden-issues        View's checked items of the sidebar's parts: the Issues hidden over a
#                        milestone's issues, with their count and milestones, the sidebar light
#                        and dark, View › Issues dimmed, kept across a launch and shown again,
#                        and the milestones hidden alone
#   issue-board          the issues as a board, from the toolbar's List | Board and from View: its
#                        columns and their counts against `git issue ls`, a column only an issue
#                        names, the cards' marks, a card selected beside its detail, the arrow keys,
#                        the search, a label and Closed picking the cards; many cards, a column
#                        that scrolls and more columns than fit, a narrow window, light and dark;
#                        a card dragged within its column, to another, to done work and back,
#                        against `git issue ls --sort rank`, drops refused without a line, the
#                        line of a drag held, Move to from a card's menu and Move Up and Move
#                        Down from the menu Issue and its key
#   issue-workflow       the workflow state of the issue the list has selected: the detail's pop-up,
#                        its state checked, light and dark, closed and open, a pick read back with
#                        `git issue ls`, and Issue › Move to for it
#   issue-columns       the sheet Edit Columns, from the board's button, a column header's menu
#                        and View: a column added, a refused name with Save dimmed, a state renamed
#                        whose issue moves, rows moved by a drag, a key and a row's menu, a state
#                        with an issue removed and its note, a name edited by the keyboard alone,
#                        Tab into it, Return ending it and Return again saving, each Save against
#                        .gitissuez and `git
#                        issue ls`, Cancel writing nothing, and the command dimmed with its reason
#                        where git's config sets the states; light and dark
#   sidebar-size        the sidebar at the system's small and large sizes, its icons with it
#   compare              the current branch compared with another in the history, picked from the
#                        list of the toolbar's button shown with the History alone, at the
#                        window's least width too, the list's filter, Escape and Return, the
#                        counts of the branches to compare with, its tabs, the strategies of the
#                        merge, the merge, and the comparison ended from the list; Branch ›
#                        Compare to Branch, given in the Changes, showing the History and opening
#                        the list over it in one press with the focus in its filter, which takes
#                        what is typed, and Return picking a branch
#   compare-overflow     the toolbar's button of the comparison given way to the overflow menu
#                        beside a long repository's name in a narrow window, and back as it widens;
#                        Compare to Branch there leaving the list closed
#   merge-preview        what the merge and the rebase dialogs and the comparison foresee before a
#                        merge: the files that would conflict, a clean merge, and unrelated
#                        histories, whose merge is not offered
#   settings            a confirmation turned off by its box and on again in the settings, whose
#                        panes, light and dark, change at once the editor, what a branch switch
#                        does and the default branch name for new repositories in git's global
#                        config, an email that is none not written, a change that fails to save,
#                        and the settings kept with the pane shown last
#   new-repository       the Repository menu's items, File › Clone Repository… cancelled, the
#                        dialogs that create and add a repository opening a known one, the path
#                        carried from the one that adds to the one that creates, and a repository
#                        created with a .gitignore and a license and removed to the Trash of a
#                        disk image of its own
#   repository-settings  publishing without a remote, the remote's URL, the ignored files and a
#                        local identity
#   signing              the settings' pane Git signing commits with an SSH key of ~/.ssh picked,
#                        light and dark, git's global config written; a commit signed, its signature
#                        good in the history's details, light and dark; the repository settings
#                        turning signing off in a local config
#   tags                one of a commit's two tags deleted from its menu, the cherry-pick dialog's
#                        new branch, and amend mode entered after the warning of a force push,
#                        its box ticked, and left
#   exports              a commit's, a tag's and a branch's files exported as a ZIP and a commit
#                        saved as a patch, each to a file the UI script picks in the save panel,
#                        and the panel cancelled
#   reorder              a drag of a commit held over the history's gaps and moves by the keys to
#                        the same gaps, light and dark and in another accent color, and a move
#                        that stashes first
#   squash               commits dropped on a commit, the message the squash dialog starts with,
#                        edited, and the squash with it over a stash
#   edit-message         an older commit's message edited from its menu over a stash, and HEAD's
#                        amended
#   fixup                the changes committed as the fixup and the squash of older commits from a
#                        commit's menu, Autosquash withheld until then, and the menu bar's
#                        Autosquash folding them in
#   completion           the list under the commit form's caret of the issues after `#`, the
#                        changed files after `\` and the commits after `c:`, closed and inserted by
#                        the keys, and the line that names those prefixes; a closing word after `#`,
#                        then the issue, which the commit closes
#   issue-completion    the list under the caret of an issue's comment, its description edited
#                        and New Issue's description, of the issues after `#`, the commits after
#                        `c:` and the files after `\`, changed or not, a path inserted in the description
#                        as a code span and saved so, and of a person after `@`, by name or by the
#                        login a `[person]` of `.gitissuez` gives, and the line by each that names
#                        the four, `@` a person's
#   issue-rich-text      an issue's description read and edited as rich text, light and dark: each
#                        block it knows drawn as it looks, HTML as its source and a table as its
#                        cells, a link read opened, a word made bold by ⌘B and saved, its paragraph
#                        alone written anew and read bold, the table byte for byte as it was; the
#                        paragraph style's pop-up titled in an item, a code block, a heading, a
#                        quote and over two styles; an
#                        edit after ⌘I cancelled, and `#` completed within an item of a list; a
#                        comment with a bold word and a list, read so under another,
#                        its field's placeholder and Tab in it, and New Issue's description with a
#                        heading and a task, reached by Tab and created by ⌘Return
#   issue-table          a table of an issue's description read as a grid, light and dark: its
#                        cells in a table view with their runs, a link of a cell opened, a table
#                        wider than the page scrolled sideways and a scroll down over one passed
#                        to the page, a selection through a table copied as rows of cells separated
#                        by tabs, a narrow window, and no table view left after an edit takes the
#                        tables away
#   issue-table-edit     a table of an issue's description edited in its grid, light and dark: a
#                        table nobody touched saved byte for byte after a paragraph was edited, and
#                        read and edited at the same widths; a cell edited, the paragraph style's
#                        pop-up Body and dimmed in it, Tab through the cells
#                        and a row added after the last, a column added from a cell's context menu
#                        and deleted there, a column centred from the Format menu, one line pasted into a
#                        cell, undo across the text and a cell, Delete that selects a table and
#                        deletes it, and Insert Table with Return and ⇧Return in its cells; the
#                        tables written anew as the core writes an edited table
#   issue-references     the issues, the person, the file and the commit an issue's description
#                        refers to drawn as chips, light and dark, in a heading, a paragraph, a list,
#                        a quote and a table's cell, and what it doesn't know as text; each chip
#                        clicked to its view and back, the commit's reached by Tab and followed by
#                        Return, and a selection over chips copied as their words
#   patches      a `git am` stopped at patches that are not applied, skipped, and given
#                        up; one with `--3way` continued to the next patch's conflict; a rebase's
#                        `edit` stop; a stash restored over a conflict; and a rebase that applies
#                        patches stopped at commits not applied, skipped and given up, at a white
#                        space error, and at a file in the way that is not tracked
#   dialogs              the menu bar's shortcuts, the settings and About, the sidebar following
#                        git, a merge stopped on a conflict, the conflicts of its file counted
#                        as its markers are edited out, a side taken and undone, giving it
#                        up, the merge and the rebase of a branch that brings nothing, undoing a
#                        commit, a file's menu, a new branch by ⇧⌘N, deleting a branch, and
#                        publishing to a slow remote, cancelled while it runs
#   conflict-marks       the marks of the list of changes while a merge waits: two files
#                        conflicted, one resolved by a side taken and the other by its markers
#                        edited out
#   remote              the remote's button, menu and last fetch, a published branch rebased
#                        after the warning of a force push, its box ticked, a commit's details,
#                        files and diff, a tag made that waits for the next push, the sha and
#                        tag copied from the diff's gutter, the stash made, overwritten and
#                        restored, and a file in a folder
#   stash-files          a changed file stashed alone from its menu and from Branch › Stash File,
#                        over the branch's stash, and a file of the stash restored from its menu
#                        and from Branch › Restore File, the stash kept, and refused once changed;
#                        the files checked stashed from a changed file's menu, the others left
#   lfs                  a changed file's extension tracked with Git LFS from its menu and
#                        untracked again, Branch's items named for the file selected; with the
#                        system's search path alone, a file tracked and committed as a pointer by
#                        the app's own Git LFS, and its diff of the two sizes
#   diff-tools           a diff and a merge tool chosen in the settings among those installed, a
#                        changed file opened in the diff tool from its menu and from File, and a
#                        conflicted file merged in the merge tool, which the window waits for
#   custom-tools         a tool added in the sheet Custom Tools of the settings, named and given
#                        commands, chosen in the pop-up and a changed file opened in it
#   remote-branches      the remote's branches in the sidebar: marks, a fetch, a branch's history
#                        and menu, its commit dropped on a local branch, and checkouts, one of
#                        which git refuses
#   remotes              a remote added by the button of the sidebar's group, fetched, renamed and
#                        its URL edited from its menu, fetched again by Repository › Fetch All
#                        Remotes, and origin removed, naming the branches that track it
#   patch-files          Branch › Create Patch… writing the changes included to the file the UI
#                        script picks in the save panel, and Apply Patch… applying it from the file
#                        picked in the open panel, refused once applied, cancelled, and a commit's
#                        patch applied as the commit
#   copying             what the menus copy, the menus File, Branch and Commit with nothing
#                        selected and acting on what is, the help of controls, of items of the
#                        menu bar withheld and of a merge stopped on conflicts, ⌘T, ⇧⌘O and ⌘⌫,
#                        and Update from main by the menu and ⇧⌘U
#   open-with            Repository › Open With…: the program chooser cancelled, two open at once,
#                        and answered by the UI script with an application of the part's folder,
#                        which opens it
#   command-line         GitDesk › Install Command Line Tool…, linking the tool of the bundle in a
#                        folder of the part's, its alert, the tool's --version, and what the system
#                        hands the app: a commit selected in the history, the history in a
#                        linked worktree, which the window switches to, and a folder in no
#                        repository, which opens Add Local Repository with it
#   help                the Help menu: GitDesk Help and Report Issue…, whose pages of the web the
#                        UI script answers in place of a browser, as opened and as refused, from
#                        a repository's window, the settings and no window
#   shortcuts            Help › Show Keyboard Shortcuts: the window that lists the menus' items
#                        with their keys, light and dark, closed by Escape and ⌘W, and opened with
#                        no window; the keys of the issues, ⌘I, ⌘R and ⌥⌘F
#   behind               GitDesk behind another app's window, with a completion's list open: changes
#                        of the working tree read, and a window opened by an action that came while
#                        the other app was active, leave every window of GitDesk behind it
#   about              About from the welcome: the app's name and version, the release notes and
#                        the third-party notices over it, light and dark, and Escape closing it
#   notices              the notice of a status that can't be read, between a file's path and its
#                        diff, unified and side by side, light and dark, over the find bar, under
#                        the filter's popover and a file's menu as it comes, and left out of an
#                        error dialog whose cause is its own
#   clone-cancel         a clone a hook holds, cancelled from the overlay, and a move to the Trash
#                        the system refuses
#   accessibility        what VoiceOver is told of the marks, fields and checkboxes: the kinds of
#                        the changed files and of a commit's files, the boxes that include them,
#                        the arrow of a commit not pushed, the checkmark of the branch checked
#                        out and the toolbar's symbols; Space including and leaving out the file
#                        selected; and a merge dialog whose branch picked is deleted, with the
#                        branch's error in red under the list
#   repositories         two repositories more: the filter with a selection and a commit of a file
#                        it hides, the toolbar's repository button, light and dark, and its list
#                        with the items that add a repository, switching between them from it, and
#                        an alias given and removed
#   repository-groups    the settings' pane Repositories, light and dark: two groups made and named,
#                        a name taken refused, repositories moved in and out by their pop-ups and
#                        by a drag onto a group, held for a snapshot, a group removed; the list of
#                        repositories in sections under the groups' names and Other, the filter
#                        over them, Edit Groups…, and the groups read again after a restart
#   git-asks            git's questions through the askpass helper of the bundle, over HTTP and
#                        ssh, answered and cancelled, in a recorded session that holds none of
#                        what was typed into a secure field
#   quit-at-start        ⌘Q twice while the start reads git's version: the app ends, having saved
#                        no windows over those saved
#   drive                a driven session (below) given a person's commands by gitdesk-drive, by
#                        points of its pictures alone: with TextEdit in front, a row of the
#                        sidebar clicked; the menu Branch opened, then View, by their titles, and
#                        an item of View picked; a branch's context menu opened, Rename… picked
#                        from it, a name typed and Return pressed, read back from git; the branch
#                        double-clicked, which checks it out
#
#   smoke.sh --list                      the names of the parts, in the order of a whole run
#   smoke.sh <http-remote>                every part, in that order, on this display
#   smoke.sh <http-remote> <part> ...     the parts named, in the order named, on this display
#   smoke.sh --in <folder> <http-remote> [<part> ...]
#                                         so, with the run in the empty folder named
#   smoke.sh --runner <folder> <http-remote> [<part> ...]
#                                         so, in the session of another user, by the runner the
#                                         folder holds (below)
#   smoke.sh [--in <folder> | --runner <folder>] <http-remote> --drive <sample> [<dir>]
#                                         a driven session in place of the parts (below)
#
# The programs gitdesk-drive and gitdesk-sample-repos are beside <http-remote>, as `zig build`
# puts them.
#
# A driven session (Sources/GitDesk/Drive.swift, tools/drive.zig) is the app on the sample
# repository named, which gitdesk-sample-repos builds in the run, with the onboarding finished
# and the repository added: it takes the commands of `gitdesk-drive <dir> …` one at a time and
# answers each with a picture of the screen, until `end` or until none came for 10 minutes; then
# gitdesk-sample-repos checks the sample's tasks. <dir>, an absolute path outside every
# repository, empty or not there, gets the pictures, in order, the log of the commands, the run
# as run/, the check as check.txt, and `ended`, which holds the script's status, as it ends.
# `zig build drive -- <sample> <dir>` runs it in the session of the second user, as the parts
# run, and holds the smoke slot for as long as it runs.
#
# On this display the app takes the focus from whoever works at the Mac, and a key typed meanwhile
# fails a part. So `zig build smoke` hands the run to a second user logged in by fast user
# switching, `gitdesk-smoke` or the one `-Dsmoke-user` names, and `zig build smoke
# -Dsmoke-display` runs it here, as the job of CI does, whose runner has no second user. The
# runner is tools/smoke-runner.sh, a LaunchAgent of that user, which `zig build smoke-runner`
# stages in /Users/Shared/GitDesk/<user>, the folder named after the user, and that user installs
# once. This script hands it the app, http-remote, itself and what it reads of the repository in a
# job of the folder's jobs/, and a ticket in its queue/, which launchd starts the runner on; prints
# the run's output as it comes, from the job's pipe `output`; and moves the run, which the runner
# makes in the job, into a folder of this user's, which the output names in place of the job's.
# The job's pipe `cancel`, open here for as long as this script runs, ends the run where it ends.
# It fails at once, with one line that says what to do, where the run can't go there:
#   67  there is no such user, or it has no session: not logged in since the Mac started
#   78  the runner is not installed, or is not the one staged last
#   76  the runner did not take the job in 30 seconds
#   70  the runner ended without the run's status
#   124 the run took longer than 7 minutes a part, or a driven session longer than 3 hours, and
#       was ended
#
# Each part is a function `part_<name>`, dashes as underscores, and starts from nothing: a folder
# of its own in the run's, with a repository, a state and a home of its own, where git, the app's
# and that of this script, finds its global config, with no system config. It builds what it
# needs with the functions below (numbers_repo, open_repo and the others), and starts the app on
# it, so it passes alone and in any order; a whole run is each part alone, one after the other.
# A part runs in a subshell, which ends with it. A new part is written so, and named in `parts`.
#
# The script drives the app with its UI script (Sources/GitDesk/UIScript.swift) and leaves PNGs of
# each step in the folder it prints, by the same names whichever parts run: `snapshot <name>`
# leaves the window as <name>.png and what is over it as <name>.sheet.png, <name>.menu.png and
# the like. It leaves the logs of the sessions it records there too, session.log and asking.log
# (`zig build replay -- <folder>/session.log` replays one). Copies land on the user's clipboard.
#
# Build first: `zig build shell`. Its argument is the program that serves a remote over HTTP
# that asks for a password, `tools/http_remote.zig`, which `zig build smoke` builds and hands it,
# with what follows `--`: `zig build smoke -- history`.
set -e
parts="first-session lines commit-options commit-template commit-templates placeholders split hunk-controls
diff-settings
under-popovers text-selection find diff-colors words images history history-search history-author history-graph
file-history
commit-links history-references
issue-commits reflog files blame files-at-commit branches branch-folders pinned stacked
parent-branch restack git-flow git-flow-finish git-flow-release
review-branches worktrees submodules submodule-changes issues hidden-issues issue-board issue-workflow issue-columns
sidebar-size compare compare-overflow merge-preview settings new-repository repository-settings signing
tags exports reorder squash edit-message fixup completion
issue-completion issue-rich-text issue-table issue-table-edit issue-references
patches dialogs conflict-marks remote stash-files lfs
diff-tools custom-tools remote-branches remotes remotes-menu patch-files copying
open-with command-line help shortcuts behind about notices clone-cancel accessibility repositories repository-groups
git-asks quit-at-start drive"
samples="pantry trailmap ledger kitchen-notes kettle"
usage() {
    echo "usage: smoke.sh --list | smoke.sh [--in <folder> | --runner <folder>] <http-remote>" \
        "[part ... | --drive <sample> [<dir>]]; the parts:" $parts "; the samples:" $samples >&2
    exit 64
}
if [ "${1:-}" = --list ]; then
    printf '%s\n' $parts
    exit 0
fi
run= runner=
case ${1:-} in
--in) [ $# -ge 2 ] || usage; run=$2; shift 2 ;;
--runner) [ $# -ge 2 ] || usage; runner=$2; shift 2 ;;
esac
[ $# -ge 1 ] || usage
app="$(cd "$(dirname "$0")" && pwd)/.build/GitDesk.app/Contents/MacOS/GitDesk"
# The bundle carries the third-party notices among its resources, as the repository has them,
# whichever parts run.
notices="$(dirname "$app")/../Resources/THIRD_PARTY_NOTICES.md"
cmp -s "$notices" "$(dirname "$0")/../../THIRD_PARTY_NOTICES.md" ||
    { echo "smoke: the bundle has no THIRD_PARTY_NOTICES.md, or another than the repository's" >&2; exit 1; }
# GitDesk's version, as build.zig.zon states it, which About shows.
version="$(sed -n 's/^    \.version = "\(.*\)",$/\1/p' "$(dirname "$0")/../../build.zig.zon")"
remote="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
shift
# The programs of a driven session, beside the remote's.
drive_client="$(dirname "$remote")/gitdesk-drive"
sample_repos="$(dirname "$remote")/gitdesk-sample-repos"
# A driven session: the sample, and the folder of its pictures, which the run in the second
# user's session has none of.
drive= drive_dir=
if [ "${1:-}" = --drive ]; then
    [ $# -ge 2 ] && [ $# -le 3 ] || usage
    drive=$2 drive_dir=${3:-}
    case " $samples " in *" $drive "*) ;; *) echo "smoke: no sample $drive" >&2 && usage ;; esac
    if [ -n "$drive_dir" ]; then
        case $drive_dir in /*) ;; *) echo "smoke: $drive_dir is not an absolute path" >&2 && exit 64 ;; esac
        mkdir -p "$drive_dir"
        if [ -n "$(ls -A "$drive_dir")" ]; then
            echo "smoke: $drive_dir is not empty: name a folder of its own for the session" >&2
            exit 64
        fi
        if top="$(git -C "$drive_dir" rev-parse --show-toplevel 2> /dev/null)"; then
            echo "smoke: $drive_dir is in the repository $top: name a folder outside it" >&2
            exit 64
        fi
    fi
    set --
fi
chosen="${*:-$parts}"
[ -z "$drive" ] || chosen=
for part in $chosen; do
    case " $(echo $parts) " in *" $part "*) ;; *) echo "smoke: no part $part" >&2 && usage ;; esac
done

# ---- the run in another user's session, by its runner (at the top) ----
if [ -n "$runner" ]; then
    user="$(basename "$runner")"
    instead="or run the parts on this display: zig build smoke -Dsmoke-display"
    if ! id -u "$user" > /dev/null 2>&1; then
        echo "smoke: there is no user $user: make it, a standard user, in System Settings › Users &" \
            "Groups, and run zig build smoke-runner; $instead" >&2
        exit 67
    fi
    if [ "$(stat -f %Su "$runner/installed.plist" 2>/dev/null)" != "$user" ] ||
        ! cmp -s "$runner/installed.plist" "$runner/runner.plist"; then
        echo "smoke: the runner in $user's session is not installed, or not the one staged last: run" \
            "zig build smoke-runner, which says how; $instead" >&2
        exit 78
    fi
    if ! pgrep -qx -U "$user" Dock; then
        echo "smoke: $user has no session: log in as $user by fast user switching, and switch back;" \
            "$instead" >&2
        exit 67
    fi
    # The job: the app, the remote and the programs beside it, this script and what it reads of the
    # repository, the parts or the driven session.
    job="$(mktemp -d "$runner/jobs/XXXXXX")"
    chmod 775 "$job"
    if [ -n "$drive" ]; then
        # The client of a driven session finds its folder in the job by this.
        [ -n "$drive_dir" ] || { echo "smoke: a driven session in $user's session needs a <dir>" >&2; exit 64; }
        back="$drive_dir/run"
        echo "$job/run/drive" > "$drive_dir/session"
    else
        back="$(cd "$(mktemp -d)" && pwd -P)"
    fi
    why="$(mktemp)"
    reader= watch=
    # What is left of the job and the wait at the end, however it comes; a driven session's folder
    # says it ended, with the status.
    leave() {
        status=$?
        [ -z "$reader" ] || kill "$reader" 2> /dev/null || true
        [ -z "$watch" ] || kill -- "-$watch" 2> /dev/null || true
        rm -rf "$job" "$why" 2> /dev/null || true
        if [ -n "$drive" ]; then
            rm -f "$drive_dir/session"
            [ ! -f "$back/drive/check.txt" ] || cp "$back/drive/check.txt" "$drive_dir/check.txt"
            echo "$status" > "$drive_dir/ended"
        fi
    }
    trap leave EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    trap 'exit 129' HUP
    mkdir -p "$job/tree/shells/macos/.build"
    cp -cR "$(cd "$(dirname "$app")/../.." && pwd)" "$job/tree/shells/macos/.build/GitDesk.app"
    cp "$0" "$job/tree/shells/macos/smoke.sh"
    cp "$(dirname "$0")/../../THIRD_PARTY_NOTICES.md" "$(dirname "$0")/../../build.zig.zon" "$job/tree/"
    cp "$remote" "$job/tree/http-remote"
    cp "$drive_client" "$sample_repos" "$job/tree/"
    if [ -n "$drive" ]; then echo --drive "$drive" > "$job/parts"; else echo $chosen > "$job/parts"; fi
    [ -z "${GITDESK_UI_TRACE:-}" ] || : > "$job/trace"
    mkfifo -m 660 "$job/output" "$job/cancel"
    # Open while this script runs: its end, however it comes, ends the run.
    exec 3<> "$job/cancel"
    # The output as it comes, the job's run named as the folder it is moved into. The watch below
    # may end it while it waits to open the pipe, which says nothing then.
    sed -l "s|$job/run|$back|g" 2> /dev/null < "$job/output" 3>&- &
    reader=$!
    # The wait's bounds: the job taken in 30 seconds, and the run ended in 7 minutes a part, as
    # the job of CI ends a part, or a driven session in 3 hours. The watch is a process group of
    # its own, which ends whole.
    bound=$((420 * $(echo $chosen | wc -w)))
    [ -z "$drive" ] || bound=10800
    set -m
    (
        sleep 30
        [ -e "$job/taken" ] || { echo untaken > "$why"; kill "$reader"; exit; }
        sleep "$bound"
        echo late > "$why"
        kill "$reader"
    ) > /dev/null 2>&1 3>&- &
    watch=$!
    set +m
    : > "$runner/queue/$(basename "$job")"
    if [ -n "$drive" ]; then
        echo "drive: the session on $drive starts in $user's session; give it commands with" \
            "zig-out/bin/gitdesk-drive $drive_dir <command>, which waits for it, and end it with" \
            "zig-out/bin/gitdesk-drive $drive_dir end; gitdesk-drive alone names the commands"
    fi
    wait "$reader" || true
    case $(cat "$why") in
    untaken)
        rm -f "$runner/queue/$(basename "$job")"
        echo "smoke: the runner in $user's session did not take the job in 30 seconds: its log is" \
            "$runner/runner.log" >&2
        exit 76
        ;;
    late)
        echo "smoke: the run in $user's session took longer than $bound seconds, and was ended" >&2
        exit 124
        ;;
    esac
    if ! status="$(cat "$job/status" 2>/dev/null)"; then
        echo "smoke: the runner in $user's session ended without the run's status: its log is" \
            "$runner/runner.log" >&2
        exit 70
    fi
    if [ -d "$job/run" ]; then
        [ -n "$drive" ] || rmdir "$back"
        mv "$job/run" "$back"
    fi
    exit "$status"
fi

out="$(cd "${run:-$(mktemp -d)}" && pwd -P)"

# The folder of a part, $tmp, in the run's: the repository, the state of the app and a home of
# its own, where git, the app's and that of this script, finds its global config. git reads no
# system config, such as the credential helper beside Apple's git (ADR 0250); the global config
# names the branch a repository this script makes starts on, as the tests' does.
begin() {
    tmp="$out/$1"
    # What a run of the part that was disturbed left stays beside it, under the number of that run.
    [ "$attempt" -eq 1 ] || [ ! -d "$tmp" ] || mv "$tmp" "$tmp.disturbed-$((attempt - 1))"
    mkdir "$tmp" "$tmp/state" "$tmp/repo" "$tmp/home"
    export GITDESK_STATE_DIR="$tmp/state" HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/home/.config"
    export GIT_CONFIG_NOSYSTEM=1
    printf '[init]\n\tdefaultBranch = main\n' > "$tmp/home/.gitconfig"
    cd "$tmp/repo"
}

# The identity the onboarding of the first session writes into the global config.
identity() {
    git config --global user.name "Ada Lovelace"
    git config --global user.email ada@example.com
}

# The repository the first session leaves: numbers.txt, with 200 spelled in the last commit, and
# new.txt, of 400 lines, not tracked. The identity is that of the onboarding.
numbers_repo() {
    identity
    git init -q -b main .
    seq 1 400 > numbers.txt
    git add numbers.txt
    git commit -q -m "Add numbers"
    sed -i '' "s/^200\$/$(printf 'two hundred %.0s' $(seq 1 40))/" numbers.txt
    git commit -qam "Spell a number"
    seq 1 400 > new.txt
}

# numbers_repo, with lines.txt of 1 to 30, committed, and committed again without line 5.
lines_repo() {
    numbers_repo
    seq 1 30 > lines.txt
    git add lines.txt
    git commit -qm "Add lines"
    seq 1 30 | sed '5d' > lines.txt
    git commit -qam "Remove five"
}

# lines_repo, with more commits than a page of the history holds over a merge, $merge: the newest
# is "Commit 60".
history_repo() {
    lines_repo
    git commit -q --allow-empty -m "Nothing changed"
    git checkout -q -b side
    git commit -q --allow-empty -m "Side"
    git checkout -q main
    git merge -q --no-ff -m "Merge side" side
    git branch -q -d side
    merge="$(git rev-parse HEAD)"
    for i in $(seq 1 60); do git commit -q --allow-empty -m "Commit $i"; done
}

# numbers_repo, with moved.txt committed on main as "Main moves", $main, and tagged v1; the
# branch feature over it, which commits new.txt and is checked out; both pushed to the bare
# repository $tmp/remote.git, origin, which they track, whose default branch is main; and two
# changes: moved.txt changed, and docs/notes.txt not tracked.
published_repo() {
    numbers_repo
    echo moved > moved.txt
    git add moved.txt
    git commit -qm "Main moves"
    git tag v1
    main="$(git rev-parse HEAD)"
    git checkout -q -b feature
    git add new.txt
    git commit -qm "Add new"
    git init -q --bare "$tmp/remote.git"
    git remote add origin "$tmp/remote.git"
    git push -q -u origin main feature
    # The remote's default branch, which a fetch in the app would have read.
    git remote set-head origin main > /dev/null
    echo more >> moved.txt
    mkdir docs
    echo notes > docs/notes.txt
}

# A session of the app that runs the UI script $tmp/script, with the arguments given to the app.
# The variables set before it at a call reach the app: `GITDESK_RECORD="$out/a.log" session`.
# A session that runs longer than $hung seconds, which none does, hangs where its UI script would
# have failed: `hung` ends it, and leaves what shows why in the part's folder.
hung=300
session() {
    # This shell, the app's parent, which a part's subshell is: the parent of the sh that takes the
    # place of the command substitution's subshell (the bash of macOS has no $BASHPID).
    shell=$(exec sh -c 'echo $PPID')
    hung "$shell" &
    watch=$!
    # A session that fails ends the part, and the watch with it.
    trap 'kill "$watch" 2> /dev/null || true' EXIT
    GITDESK_UI_SCRIPT="$tmp/script" "$app" "$@"
    trap - EXIT
    kill "$watch" 2> /dev/null || true
    wait "$watch" 2> /dev/null || true
}

# After $hung seconds, the app the shell $1 runs, if it still runs: what is in front, the app's
# processes and those it started, as hung.log, the stacks of its threads, as hung.sample.log, and
# the screen, as hung-screen.png, each in the part's folder; then the app is ended, with the
# processes it started.
hung() {
    trap 'kill "$sleeping" 2> /dev/null; exit 0' TERM
    sleep "$hung" &
    sleeping=$!
    wait "$sleeping"
    pid="$(pgrep -P "$1" -x GitDesk)" || exit 0
    started() { for child in $(pgrep -P "$1"); do echo "$child"; started "$child"; done; }
    {
        echo "in front: $(lsappinfo info -only name "$(lsappinfo front)")"
        ps -o pid=,ppid=,stat=,etime=,command= -p "$(echo "$pid" $(started "$pid") | tr ' ' ,)"
    } > "$tmp/hung.log" 2>&1
    sample "$pid" 3 -file "$tmp/hung.sample.log" > /dev/null 2>&1 || true
    screencapture -x "$tmp/hung-screen.png" || true
    echo "smoke: $part: a session ran for $hung s, and was ended; $tmp/hung.log says what ran" >&2
    kill -9 "$pid" $(started "$pid")
}

# A session that finishes the onboarding, from the global config, and adds the repository of
# the part, or the one at the path $1: the app starts on it from then on.
open_repo() {
    cat > "$tmp/script" <<SCRIPT
expect welcome.name Ada Lovelace
click welcome.finish
wait blank.addLocal
click blank.addLocal
type field:path ${1:-$tmp/repo}
wait dialog.submit
click dialog.submit
gone dialog.title
wait changes.filesLabel
quit
SCRIPT
    session
}

# The saved state shows diffs side by side, or unified.
layout() {
    case $1 in split) was=unified ;; unified) was=split ;; esac
    sed -i '' "s/\"$was\"/\"$1\"/" "$tmp/state/state.json"
    grep -q "\"$1\"" "$tmp/state/state.json"
}

# The lines of a UI script that take a snapshot of the window light, $1, and dark, $2, and leave
# it light. A script has it as `$(light_and_dark $out/a-light $out/b-dark)`.
light_and_dark() {
    echo appearance light
    echo "snapshot $1"
    echo appearance dark
    echo "snapshot $2"
    echo appearance light
}

# A command that fails says which part it is of and what it is, as the script has it (the shell
# gives no line in a function), and where the folder of the part is; one of a command
# substitution, whose status the part tests itself, says nothing. A session that fails ends the
# app with exit code 1, after the UI script printed the command and why, and left the window as
# script.failed.png beside the script it ran, in the part's folder; an app the system killed ends
# with 137, and a session that failed after another app was made active with $disturbed.
failed() {
    [ "$BASH_SUBSHELL" -gt 1 ] ||
        echo "smoke: $part: \`$2\` failed with exit code $1; the part is in $tmp" >&2
}

# ---- the first session ----
part_first_session() {
begin first-session
git init -q -b main .
seq 1 400 > numbers.txt
git add .
git -c user.name=Test -c user.email=test@example.com commit -q -m "Add numbers"
# A line longer than the diff is wide.
sed -i '' "s/^200\$/$(printf 'two hundred %.0s' $(seq 1 40))/" numbers.txt
seq 1 400 > new.txt

cat > "$tmp/script" <<SCRIPT
wait welcome.name
type welcome.name Ada Lovelace
type welcome.email ada@example.com
wait welcome.finish
snapshot $out/1-welcome
click welcome.finish
wait blank.addLocal
expect blank.create New Repository
expect blank.clone Clone Repository
wait blank.settings
wait blank.about
wait blank.quit
snapshot $out/1a-blank
# With no repository, Branch › Update from Default Branch shows, disabled.
menubartitle menubar.branch.updateFromDefault Update from Default Branch
menubardisabled menubar.branch.updateFromDefault
click blank.clone
expect dialog.title Clone a Repository
wait field:source
click dialog.cancel
gone dialog.title
click blank.addLocal
wait field:path
expect dialog.title Add Local Repository
expect dialog.createRepository New Repository
type field:path $tmp/repo
wait dialog.submit
snapshot $out/2-add
click dialog.submit
rows changes.files 2
is changes.filesLabel 2 changed files
expect file:numbers.txt numbers.txt
expect diff.placeholder Select a file to see its changes
state changes.includeAll on
click changes.includeAll
state changes.includeAll off
expect commit.submit Commit to main
click changes.includeAll
state changes.includeAll on
type changes.filter NUMB
rows changes.files 1
is changes.filesLabel 1 of 2 changed files
type changes.filter nothing holds this
rows changes.files 0
expect changes.filterHidesAll None of the 2 changed files matches the filter
click changes.filter.clear
rows changes.files 2
is changes.filesLabel 2 changed files
type changes.filter NUMB
rows changes.files 1
click changes.filter
key escape
rows changes.files 2
click changes.filterOptions
wait filter:2
expect filter:2 New files (1)
click filter:2
state filter:2 on
wait changesFilter.clear
# The list under the popover follows the option while the popover is open.
rows changes.files 1
expect file:new.txt new.txt
snapshot $out/3-filter
closepopover
rows changes.files 1
expect file:new.txt new.txt
click changes.filterOptions
wait changesFilter.clear
click changesFilter.clear
state filter:2 off
rows changes.files 2
closepopover
rows changes.files 2
snapshot $out/3-changes
click file:numbers.txt
# The header of the first hunk grows it up, and the row after it grows it down.
rows diff.lines 10
wider diff.lines
wait expand.up:0
help expand.up:0 Expand up
wait expand.down:0
help expand.down:0 Expand down
snapshot $out/3-diff
click expand.down:0
rows diff.lines 30
# The text of the diff: a drag from the start of 199 to the end of -200 selects the two lines, and
# ⌘C copies them without the sign (onto the user's clipboard).
textdrag diff.lines 3 4:99
textselected diff.lines 3
textselected diff.lines 4
textunselected diff.lines 5
run printf nothing | pbcopy
key cmd+c
pasteboard 199\n200
# The menu of the text: Copy, Select All, and Expand Whole File, which shows the file whole; View
# › Collapse Expanded Lines hides again what it showed.
righttext diff.lines 6
item menu.copy
item menu.selectAll
item menu.expandWholeFile Expand Whole File
menu 4
snapshot $out/3b-text-menu
closemenu
# The row after the last hunk is no text: a right click on it opens no menu (none open: -1). It is
# the last row, which a window no taller than a display of 768 points shows only scrolled to.
scroll diff.lines 29
righttext diff.lines 29
menu -1
righttext diff.lines 6
item menu.expandWholeFile Expand Whole File
pick menu.expandWholeFile
rows diff.lines 402
menubar menubar.diff.collapseExpanded
rows diff.lines 10
# A new file is shown whole: its hunk grows no way.
click file:new.txt
rows diff.lines 401
gone expand.up:0
gone expand.down:0
scroll diff.lines 400
snapshot $out/4-long-diff
click include:new.txt
state changes.includeAll mixed
type commit.summary This summary is a good deal longer than git would like it
expect commit.hint Summary is longer than 50 characters
snapshot $out/4a-hint
type commit.summary Spell a number
gone commit.hint
type commit.description Two hundred is words now.\nIt was a number.
expect commit.description It was a number.
expect commit.submit Commit 1 file to main
click commit.submit
expect commit.last Committed: Spell a number
rows changes.files 1
snapshot $out/5-committed
menubar menubar.repository.clone.open
expect dialog.title Clone a Repository
menubar menubar.app.quit
wait the.app.did.not.end.at.the.quit
SCRIPT
GITDESK_RECORD="$out/session.log" session

# The session was recorded, a line as each message was done: the machine and the build it was
# recorded on, the commit's short hash with `+changes` where the checkout had changes
# (docs/adr/0281-a-log-names-the-build-it-was-recorded-on.md), then `start`. Quit from the menu
# bar while a dialog was open, which the core took, ended it: the shell sent it to the app, with
# no window, and the core saved the windows open before it ended.
test -s "$out/session.log"
head -1 "$out/session.log" |
    grep -q '^{"machine":"[0-9a-f]\{16\}","build":"[0-9a-f]\{7,\}\(+changes\)\{0,1\}","settings":{'
sed -n 2p "$out/session.log" | grep -q '^{"message":{"start":{}},"check":{'
grep -q '^{"message":{"send":{"window":null,"action":"app.quit"' "$out/session.log"
tail -1 "$out/session.log" | grep -q '"result":{"State.Windows":{}}'
test "$(git log -1 --format='%an <%ae> %s')" = "Ada Lovelace <ada@example.com> Spell a number"
test "$(git log -1 --format=%b)" = "$(printf 'Two hundred is words now.\nIt was a number.')"
test "$(git status --porcelain)" = "?? new.txt"
# The onboarding wrote the identity into the global config in the home of the test.
grep -q "name = Ada Lovelace" "$tmp/home/.gitconfig"
}

# ---- lines of a file ----
part_lines() {
begin lines
numbers_repo
open_repo
# A file with a changed line in each of two hunks. Rows of the diff, from 0: the header of the
# first hunk, 3 lines of context, -5, +five, 3 lines of context; the header of the second hunk,
# 3 lines of context, -25, +twenty-five, 3 lines of context.
seq 1 30 > lines.txt
git add lines.txt
git commit -qm "Add lines"
sed -i '' 's/^5$/five/; s/^25$/twenty-five/' lines.txt
changed="$(cat lines.txt)"
cat > "$tmp/script" <<SCRIPT
rows changes.files 2
click include:new.txt
state include:new.txt off
click file:lines.txt
# The rows of the hunks, and the row after the last, under which lines 29 and 30 are hidden.
rows diff.lines 19
mark diff.lines 0 on
mark diff.lines 1 none
mark diff.lines 4 on
mark diff.lines 5 on
# A click leaves the added line of the first hunk out: the hunk and the file are included in part.
gutter diff.lines 5
mark diff.lines 5 off
mark diff.lines 4 on
mark diff.lines 0 mixed
markhelp diff.lines 5 Left out of the next commit
markhelp diff.lines 0 Partly included in the next commit
state include:lines.txt mixed
state changes.includeAll mixed
# A click on the header of the second hunk leaves it out, a drag over its lines picks them, and
# a click on the header, now included whole, leaves it out again.
gutter diff.lines 9
mark diff.lines 9 off
mark diff.lines 13 off
mark diff.lines 14 off
drag diff.lines 13 14
mark diff.lines 13 on
mark diff.lines 14 on
mark diff.lines 9 on
snapshot $out/5a-lines
gutter diff.lines 9
mark diff.lines 9 off
mark diff.lines 14 off
mark diff.lines 4 on
state include:lines.txt mixed
type commit.summary Remove five
expect commit.submit Commit 1 file to main
click commit.submit
expect commit.last Committed: Remove five
state include:lines.txt on
snapshot $out/5b-lines-committed
quit
SCRIPT
session
# The commit holds the removed line of the first hunk, and nothing else; the rest is still a change.
test "$(git show HEAD:lines.txt)" = "$(seq 1 30 | sed '5d')"
test "$(git show --name-only --format= HEAD)" = "lines.txt"
test "$(cat lines.txt)" = "$changed"
test "$(git status --porcelain)" = "$(printf ' M lines.txt\n?? new.txt')"

# A line discarded from the gutter's menu: the added line of the first hunk, row 4 now, after a
# confirmation.
cat > "$tmp/script" <<SCRIPT
rows changes.files 2
click file:lines.txt
rows diff.lines 18
mark diff.lines 4 on
rightgutter diff.lines 4
item menu.discardLines Discard Line
item menu.discardHunk Discard Hunk
pick menu.discardLines
expect dialog.title Discard Changes
snapshot $out/5c-discard-line
click dialog.submit
gone dialog.title
rows diff.lines 10
quit
SCRIPT
session
test "$(cat lines.txt)" = "$(seq 1 30 | sed '5d; s/^25$/twenty-five/')"
git checkout -q -- lines.txt
test "$(git status --porcelain)" = "?? new.txt"
}

# ---- the options of the next commit ----
part_commit_options() {
begin commit-options
numbers_repo
open_repo
# The options of the next commit: their menu by the commit button, an empty commit allowed in it,
# marked there and counted on the button, and the commit made with nothing included.
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
click include:new.txt
state include:new.txt off
type commit.summary Nothing changed
disabled commit.submit
wait commit.options
help commit.options Options of the next commit
click commit.options
menu 3
item commitOption:0 Bypass Commit Hooks
item commitOption:1 Add Signed-off-by
item commitOption:2 Allow Empty Commit
pick commitOption:2
is commit.options 1 option
wait commit.submit
click commit.options
checked commitOption:2
snapshot $out/5d-commit-options
closemenu
is commit.options 1 option
click commit.submit
expect commit.last Committed: Nothing changed
is commit.options 1 option
quit
SCRIPT
# Recorded, so that a run where the click on new.txt's box left it on shows whether the toggle
# reached the core.
GITDESK_RECORD="$out/commit-options.log" session
test "$(git log -1 --format=%s)" = "Nothing changed"
test -z "$(git show --name-only --format= HEAD)"
test "$(git status --porcelain)" = "?? new.txt"
}

# ---- the commit template ----
part_commit_template() {
begin commit-template
numbers_repo
printf '# A summary of fifty characters\nAdd: \n\n# Why it changed\nWhy:\n' > "$tmp/home/.gitmessage"
git config --global commit.template '~/.gitmessage'
open_repo
# The form starts from the template, its comments taken out; a commit made from it empties the
# form, which starts from the template again.
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
is commit.summary Add:
is commit.description Why:
snapshot $out/5e-commit-template
type commit.summary Add: new.txt
wait commit.submit
click commit.submit
expect commit.last Committed: Add: new.txt
is commit.summary Add:
is commit.description Why:
quit
SCRIPT
session
test "$(git log -1 --format=%B)" = "$(printf 'Add: new.txt\n\nWhy:')"
}

# ---- GitDesk's commit templates ----
part_commit_templates() {
begin commit-templates
numbers_repo
printf '# A summary of fifty characters\nAdd: \n' > "$tmp/home/.gitmessage"
git config --global commit.template '~/.gitmessage'
open_repo
# The settings' pane Templates: a new installation has the starter, selected, with the Message's
# help under it; + adds a template, selected, whose name and message apply once left; − removes
# the one selected (ADR 0292).
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
is commit.summary Add:
key cmd+,
toolbar settings.pane.templates
keytitle Templates
toolbarselected settings.pane.templates
rows settings.templates 1
expect field:templateName Conventional Commits
expect field:templateText <#type#>(<#optional scope#>): <#description#>
expect field:templateText.hint The first line is the summary.
expect field:templateText.hint Type <#name#> for what is yours to replace.
$(light_and_dark $out/5f-settings-templates $out/5g-settings-templates-dark)
click settings.template.remove
rows settings.templates 0
disabled settings.template.remove
holds grep -Eq '"commitTemplates": ?\[\]' $tmp/state/state.json
click settings.template.add
rows settings.templates 1
expect field:templateName New Template
type field:templateName Fix
leave field:templateName
type field:templateText fix: \n\n# What broke\nBroke:
leave field:templateText
holds grep -Eq '"name": ?"Fix"' $tmp/state/state.json
click settings.template.add
rows settings.templates 2
type field:templateName Docs
leave field:templateName
click settings.template.add
rows settings.templates 3
click settings.template.remove
rows settings.templates 2
select settings.template:0
expect field:templateName Fix
expect field:templateText Broke:
snapshot $out/5f2-settings-templates-added
key cmd+w
gone field:templateName
# The button Templates under the description: git's template first, then GitDesk's by name, and
# Edit Templates…; a pick replaces the message, which ⌘Z brings back.
type commit.summary Mine
help commit.templates Fill the message from a template
click commit.templates
menu 5
item commitTemplate:0 Git's Template
item commitTemplate:1 Fix
item commitTemplate:2 Docs
item commitTemplates.edit Edit Templates…
snapshot $out/5h-commit-templates-menu
pick commitTemplate:1
is commit.summary fix:
is commit.description Broke:
snapshot $out/5i-commit-template-picked
key cmd+z
is commit.summary Mine
is commit.description
click commit.templates
pick commitTemplates.edit
keytitle Templates
toolbarselected settings.pane.templates
rows settings.templates 2
quit
SCRIPT
session
grep -Eq '"name": ?"Docs"' "$tmp/state/state.json"
}

# ---- the placeholders of a template ----
part_placeholders() {
begin placeholders
numbers_repo
open_repo
# A template whose placeholders, <#name#>, the settings' Message draws as pills; a pick selects the
# first, in the summary; Tab selects the second, in the description, and ⇧Tab the first again,
# which is typed over; Tab selects the second, typed over too, and ⌘Z brings it back (ADR 0307).
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
key cmd+,
toolbar settings.pane.templates
rows settings.templates 1
click settings.template.remove
rows settings.templates 0
click settings.template.add
rows settings.templates 1
type field:templateName Fix
leave field:templateName
type field:templateText fix: <#what broke#>\n\n<#why#>
expect field:templateText <#why#>
leave field:templateText
holds grep -q 'what broke' $tmp/state/state.json
$(light_and_dark $out/5j-placeholders-settings $out/5k-placeholders-settings-dark)
key cmd+w
gone field:templateName
click commit.templates
item commitTemplate:0 Fix
pick commitTemplate:0
is commit.summary fix: <#what broke#>
is commit.description <#why#>
focused commit.summary
disabled commit.submit
$(light_and_dark $out/5l-placeholder-selected $out/5m-placeholder-selected-dark)
key tab
focused commit.description
snapshot $out/5l2-placeholder-tabbed
key shift+tab
focused commit.summary
key p
key a
key r
key s
key e
key r
is commit.summary fix: parser
snapshot $out/5n-placeholder-typed
key tab
focused commit.description
key c
key r
key a
key s
key h
is commit.description crash
key cmd+z
is commit.description <#why#>
snapshot $out/5o-placeholder-undone
key cmd+shift+z
is commit.description crash
wait commit.submit
click commit.submit
expect commit.last Committed: fix: parser
quit
SCRIPT
session
test "$(git log -1 --format=%B)" = "$(printf 'fix: parser\n\ncrash')"
}

# ---- a diff side by side ----
part_split() {
begin split
lines_repo
open_repo
# A session with the diffs side by side as the saved state says. One hunk of lines.txt, which has
# no line 5 since its last commit, with two runs: 4 replaced by "four", a removed line beside an
# added one, and 12 to 14 by one line, the two removed lines left beside nothing. Its rows, from
# 0: the header, 1 to 3, -4 beside +four, 6 to 11, -12 beside +twelve to fourteen, -13, -14, 15
# to 17.
layout split
{ seq 1 3; echo four; seq 6 11; echo "twelve to fourteen"; seq 15 30; } > lines.txt
cat > "$tmp/script" <<SCRIPT
rows changes.files 2
click file:lines.txt
rows diff.lines 18
wait diff.right
# The hunk starts at the first line: its header has no control, and the row after it grows it
# down, as in the unified layout.
wait expand.down:0
gone expand.up:0
mark diff.lines 0 on
mark diff.lines 1 none
mark diff.lines 4 on
mark diff.lines 4r on
mark diff.lines 11 on
mark diff.lines 11r on
mark diff.lines 12 on
mark diff.lines 12r none
# A click in the gutter of the new side leaves "+four" out, and "-4" beside it stays included.
gutter diff.lines 4r
mark diff.lines 4r off
mark diff.lines 4 on
mark diff.lines 0 mixed
markhelp diff.lines 4r Left out of the next commit
state include:lines.txt mixed
$(light_and_dark $out/6a-split-pairs-light $out/6b-split-pairs-dark)
gutter diff.lines 4r
mark diff.lines 4r on
mark diff.lines 0 on
# A drag over the text of the new side, from the start of "+twelve to fourteen" to the end of 15,
# selects its lines on that side alone, over the rows where it has none; ⌘C copies them.
textdrag diff.lines 11r 14r:99
textselected diff.lines 11r
textselected diff.lines 14r
textunselected diff.lines 11
textunselected diff.lines 14
run printf nothing | pbcopy
key cmd+c
pasteboard twelve to fourteen\n15
snapshot $out/6c-split-text
# Select All from the menu of the new side's text selects that side's lines: the copy has "four"
# after 3, and no 4.
righttext diff.lines 4r
item menu.selectAll
snapshot $out/6d-split-text-menu
pick menu.selectAll
textselected diff.lines 1r
textunselected diff.lines 4
run printf nothing | pbcopy
key cmd+c
pasteboard 3\nfour\n6
click file:new.txt
rows diff.lines 401
wait diff.right
snapshot $out/6-split
quit
SCRIPT
session
git checkout -q -- lines.txt
test "$(git status --porcelain)" = "?? new.txt"
}

# ---- the controls of the hunks' headers ----
part_hunk_controls() {
begin hunk-controls
numbers_repo
open_repo
layout split
# The controls of the hunks' headers, side by side and then unified, light and dark. Three hunks
# of numbers.txt, of 27 to 33, 57 to 63 and 72 to 78: the first's header grows it up; 23 lines
# are hidden between it and the second, whose header grows the first down and the second up; 8
# between the second and the third, whose header shows them all; and the row after the third
# grows it down. A hunk is a header and 8 rows side by side, or 9 unified.
sed -i '' -e 's/^30$/thirty/' -e 's/^60$/sixty/' -e 's/^75$/seventy-five/' numbers.txt
cat > "$tmp/script" <<SCRIPT
rows changes.files 2
click file:numbers.txt
rows diff.lines 25
wait diff.right
wait expand.up:0
wait expand.down:0
wait expand.up:1
wait expand.all:2
wait expand.down:2
gone expand.all:1
gone expand.up:2
help expand.all:2 Expand all
$(light_and_dark $out/6c-hunk-controls-split-light $out/6d-hunk-controls-split-dark)
# Expand all shows the 8 lines, and the second hunk and the third are one, of 57 to 78.
click expand.all:2
rows diff.lines 32
gone expand.all:2
wait expand.up:1
scroll diff.lines 31
wait expand.down:1
quit
SCRIPT
session
layout unified
cat > "$tmp/script" <<SCRIPT
rows changes.files 2
click file:numbers.txt
rows diff.lines 28
wait expand.up:0
wait expand.down:0
wait expand.up:1
wait expand.all:2
wait expand.down:2
$(light_and_dark $out/6e-hunk-controls-unified-light $out/6f-hunk-controls-unified-dark)
# The first hunk grows down by 20 lines, to 53: three lines are hidden above the second, which
# one control shows now.
click expand.down:0
rows diff.lines 48
wait expand.all:1
gone expand.up:1
quit
SCRIPT
session
git checkout -q -- numbers.txt
test "$(git status --porcelain)" = "?? new.txt"
}

# ---- the diff settings ----
part_diff_settings() {
begin diff-settings
numbers_repo
open_repo
# The diff settings: side by side, and hiding white space.
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
click file:new.txt
rows diff.lines 401
gone diff.right
click diff.settings
wait diffSettings.hideWhitespace
label diffSettings.layouts Diff display
click layout:1
wait diff.right
click diffSettings.hideWhitespace
state diffSettings.hideWhitespace on
snapshot $out/15-settings
closepopover
gone diffSettings.hideWhitespace
quit
SCRIPT
session
grep -q '"split"' "$tmp/state/state.json"
}

# ---- what is under a popover ----
part_under_popovers() {
begin under-popovers
numbers_repo
open_repo
# The changes under a popover draw what they offer now, and a click on them under it closes the
# popover and does what was clicked (ADR 0279): Clear Filter under the filter's options once they
# hide every file, and one click on the commit button under the diff settings.
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
click changes.filterOptions
wait filter:1
click filter:1
state filter:1 on
rows changes.files 0
expect changes.filterHidesAll The changed file doesn't match the filter
wait changes.filter.clear
snapshot $out/16-clear-under-options
click changes.filter.clear
rows changes.files 1
gone changesFilter.clear
# A click on the button of the options, which they are open under, closes them.
click changes.filterOptions
wait filter:1
click changes.filterOptions
gone filter:1
rows changes.files 1
type commit.summary Add new
click file:new.txt
rows diff.lines 401
click diff.settings
wait diffSettings.hideWhitespace
snapshot $out/16a-commit-under-settings
click commit.submit
expect commit.last Committed: Add new
gone diffSettings.hideWhitespace
quit
SCRIPT
session
test "$(git log -1 --format=%s)" = "Add new"
test -z "$(git status --porcelain)"
}

# ---- selecting part of the diff's text ----
part_text_selection() {
begin text-selection
lines_repo
open_repo
# The diff of numbers.txt, 50 spelled, unified. Its rows, from 0: the header, 47 to 49, -50,
# "+fifty and then some", 51 to 53, and the row after the hunk.
sed -i '' 's/^50$/fifty and then some/' numbers.txt
{ seq 1 3; echo four; seq 6 11; echo "twelve to fourteen"; seq 15 30; } > lines.txt
cat > "$tmp/script" <<SCRIPT
rows changes.files 3
click file:numbers.txt
rows diff.lines 10
# A drag from the middle of a line to the middle of it selects those characters, and ⌘C copies
# them (onto the user's clipboard).
textdrag diff.lines 5:6 5:14
textselection and then
textselected diff.lines 5
textunselected diff.lines 4
run printf nothing | pbcopy
key cmd+c
pasteboard and then
snapshot $out/16-text-part
# A double click selects a word.
textword diff.lines 3:1
textselection 49
run printf nothing | pbcopy
key cmd+c
pasteboard 49
# A drag from the middle of one line to the middle of another selects the characters between,
# the lines between whole, and the copy has no sign.
textdrag diff.lines 2:1 4:1
textselection 8\n49\n5
textselected diff.lines 2
textselected diff.lines 3
textselected diff.lines 4
textunselected diff.lines 1
textunselected diff.lines 5
run printf nothing | pbcopy
menubar menubar.edit.copy
pasteboard 8\n49\n5
snapshot $out/16a-text-lines
# A click puts the insertion point in the text, which selects nothing: Copy is disabled.
text diff.lines 6:1
textselection
textunselected diff.lines 3
menubardisabled menubar.edit.copy
quit
SCRIPT
session

# Side by side: a selection stays in the side it starts in. Rows of lines.txt, from 0: the header,
# 1 to 3, -4 beside +four, 6 to 11, -12 beside +twelve to fourteen, -13, -14, 15 to 17.
layout split
cat > "$tmp/script" <<SCRIPT
rows changes.files 3
click file:lines.txt
rows diff.lines 18
wait diff.right
textdrag diff.lines 11r:2 11r:9
textselection elve to
textselected diff.lines 11r
textunselected diff.lines 11
run printf nothing | pbcopy
key cmd+c
pasteboard elve to
snapshot $out/16b-text-split-part
# A drag that goes over to the other side stays in the side it starts in.
textdrag diff.lines 4r:1 6:1
textselected diff.lines 4r
textselected diff.lines 6r
textunselected diff.lines 4
textunselected diff.lines 6
run printf nothing | pbcopy
key cmd+c
pasteboard our\n6
quit
SCRIPT
session
git checkout -q -- numbers.txt lines.txt
test "$(git status --porcelain)" = "?? new.txt"
}

# ---- finding in the diff's text ----
part_find() {
begin find
lines_repo
open_repo
# The diff of lines.txt, unified, in which "four" is twice. Its rows, from 0: the header, 1 to 3,
# -4, +four, 6 to 11, -12, -13, -14, "+twelve to fourteen", 15 to 17, and the row after the hunk.
{ seq 1 3; echo four; seq 6 11; echo "twelve to fourteen"; seq 15 30; } > lines.txt
cat > "$tmp/script" <<SCRIPT
rows changes.files 2
wait file:lines.txt
click file:lines.txt
rows diff.lines 20
findbar diff.lines none
# With the list of the changes in focus, Find… has nothing to act on.
menubardisabled menubar.edit.find
# A click gives the text the focus; ⌘F opens the find bar over it, in the diff's pane; typing
# shows the matches and marks the first "four", and ⌘G the next, in "twelve to fourteen".
text diff.lines 1
key cmd+f
findbar diff.lines old
findtype four
key cmd+g
$(light_and_dark $out/16c-find-unified-light $out/16d-find-unified-dark)
# Escape closes the bar, gives the focus back to the text and selects the match marked, which the
# core holds: Copy copies it, as the core words it.
run printf nothing | pbcopy
key escape
findbar diff.lines none
focused diff.text
textselected diff.lines 15
textunselected diff.lines 5
textselection four
key cmd+c
pasteboard four
# ⌘F again, and ⇧⌘G marks the match before the selection, which Escape selects.
key cmd+f
findbar diff.lines old
key cmd+shift+g
key escape
findbar diff.lines none
textselected diff.lines 5
textunselected diff.lines 15
quit
SCRIPT
session

# Side by side, the bar searches the side that has the focus and stands over it alone, the rows of
# the other side level with it. Rows, from 0: the header, 1 to 3, -4 beside +four, 6 to 11, -12
# beside "+twelve to fourteen", -13, -14, 15 to 17.
layout split
cat > "$tmp/script" <<SCRIPT
rows changes.files 2
wait file:lines.txt
click file:lines.txt
rows diff.lines 18
wait diff.right
text diff.lines 1r
key cmd+f
findbar diff.lines new
findtype four
key cmd+g
$(light_and_dark $out/16e-find-split-light $out/16f-find-split-dark)
run printf nothing | pbcopy
key escape
findbar diff.lines none
focused diff.right
textselected diff.lines 11r
textunselected diff.lines 4r
textunselected diff.lines 11
key cmd+c
pasteboard four
# A click into the old side and ⌘F search that side.
text diff.lines 1
key cmd+f
findbar diff.lines old
key escape
findbar diff.lines none
quit
SCRIPT
session
git checkout -q -- lines.txt
test "$(git status --porcelain)" = "?? new.txt"
}

# ---- the colours of a diff's language ----
part_diff_colors() {
begin diff-colors
identity
git init -q -b main .
# greet.py, whose third line says "Hi" in the first commit, "Hello" in the second, $said, and "Hi"
# again in the working tree: a keyword, a string and a comment on a removed, an added and a line
# of context, and the part that differs inside a string.
greet() {
    printf '# Greets a person.\ndef greet(name):\n    return "%s, " + name  # by name\n\n\n' "$1"
    printf 'def leave(name):\n    return "Bye, " + name  # by name\n'
}
greet Hi > greet.py
git add greet.py
git commit -qm "Add greet.py"
greet Hello > greet.py
git commit -qam "Say hello"
said="$(git rev-parse HEAD)"
greet Hi > greet.py
open_repo
# Unified, the rows of the changes from 0: the header, the comment, "def greet", -Hello, +Hi, two
# empty lines, "def leave", and the row after the hunk. The part that differs, "ello" of -Hello
# and "i" of +Hi from character 13, after the "H" at 12, is the text's colour over its tint; the
# string around it is a string's.
cat > "$tmp/script" <<SCRIPT
appearance light
rows changes.files 1
click file:greet.py
rows diff.lines 9
textcolor diff.lines 1:0 comment
textcolor diff.lines 1:0 #6a737d
textcolor diff.lines 2:0 keyword
textcolor diff.lines 2:3 text
textcolor diff.lines 2:4 function
textcolor diff.lines 3:4 keyword
textcolor diff.lines 3:4 #d73a49
textcolor diff.lines 3:11 string
textcolor diff.lines 3:12 string
textcolor diff.lines 3:13 text
textcolor diff.lines 3:17 string
textcolor diff.lines 3:29 comment
textcolor diff.lines 4:4 keyword
textcolor diff.lines 4:11 string
textcolor diff.lines 4:13 text
textcolor diff.lines 4:14 string
textcolor diff.lines 4:26 comment
textcolor diff.lines 7:0 keyword
snapshot $out/41a-diff-colors-unified-light
appearance dark
textcolor diff.lines 1:0 #959da5
textcolor diff.lines 3:4 #f97583
textcolor diff.lines 4:11 #ffab70
textcolor diff.lines 4:13 text
snapshot $out/41b-diff-colors-unified-dark
appearance light
# The diff of the commit that said "Hello", in the history: -Hi and +Hello.
select sidebar.history
click commit:$said
click commitFile:greet.py
rows diff.lines 9
textcolor diff.lines 3:4 keyword
textcolor diff.lines 3:13 text
textcolor diff.lines 3:26 comment
textcolor diff.lines 4:11 string
textcolor diff.lines 4:13 text
textcolor diff.lines 4:29 comment
textcolor diff.lines 7:4 function
snapshot $out/41e-diff-colors-history
quit
SCRIPT
session

# Side by side, the rows from 0: the header, the comment, "def greet", -Hello beside +Hi, two
# empty lines, "def leave", and the row after the hunk.
layout split
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
click file:greet.py
rows diff.lines 8
wait diff.right
textcolor diff.lines 1:0 comment
textcolor diff.lines 1r:0 comment
textcolor diff.lines 2r:4 function
textcolor diff.lines 3:4 keyword
textcolor diff.lines 3:11 string
textcolor diff.lines 3:13 text
textcolor diff.lines 3:29 comment
textcolor diff.lines 3r:4 keyword
textcolor diff.lines 3r:11 string
textcolor diff.lines 3r:13 text
textcolor diff.lines 3r:26 comment
textcolor diff.lines 6:0 keyword
textcolor diff.lines 6r:4 function
snapshot $out/41c-diff-colors-split-light
appearance dark
textcolor diff.lines 3r:4 #f97583
textcolor diff.lines 3r:26 #959da5
snapshot $out/41d-diff-colors-split-dark
appearance light
quit
SCRIPT
session
test "$(git status --porcelain)" = " M greet.py"
}

# ---- a diff by words ----
part_words() {
begin words
identity
git init -q -b main .
printf 'the quick brown fox\njumps\nalpha beta\ngamma delta\none\n' > words.txt
git add words.txt
git commit -qm "Add words"
printf 'the slow brown fox\njumps\nalpha beta gamma delta\none\n' > words.txt
open_repo
# Words, chosen in the diff settings. Its rows from 0: the header; "the quickslow brown fox", quick
# removed and slow added; jumps; "alpha beta⏎ gamma delta", the line break removed, over red
# unstruck in the diff's own font, and a space added, which stands for the three lines of its
# change; and one.
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
click file:words.txt
rows diff.lines 8
click diff.settings
wait layout:2
click layout:2
closepopover
gone layout:2
rows diff.lines 5
textmark diff.lines 1:0 none
textmark diff.lines 1:4 removed
textmark diff.lines 1:8 removed
textmark diff.lines 1:9 added
textmark diff.lines 1:12 added
textmark diff.lines 1:13 none
textcolor diff.lines 1:4 text
textmark diff.lines 2:0 none
textmark diff.lines 3:9 none
textmark diff.lines 3:10 linebreak
textmark diff.lines 3:11 added
textmark diff.lines 3:12 none
mark diff.lines 0 on
mark diff.lines 1 on
mark diff.lines 2 none
mark diff.lines 3 on
$(light_and_dark $out/42a-words-light $out/42b-words-dark)
# A drag over part of a row selects its text as drawn, the removed words too, and ⌘C copies it.
textdrag diff.lines 1:4 1:13
textselection quickslow
textselected diff.lines 1
textunselected diff.lines 2
run printf nothing | pbcopy
key cmd+c
pasteboard quickslow
# From one row to another, the rows between whole.
textdrag diff.lines 1:14 3:5
textselected diff.lines 2
run printf nothing | pbcopy
menubar menubar.edit.copy
pasteboard brown fox\njumps\nalpha
# The removed line break is copied as drawn.
textdrag diff.lines 3:6 3:17
run printf nothing | pbcopy
key cmd+c
pasteboard beta⏎ gamma
# The gutter's menu of the joined line names the three lines of its change.
rightgutter diff.lines 3
item menu.discardLines Discard 3 Lines
closemenu
# A click in its gutter leaves its whole change out: the file is included in part.
gutter diff.lines 3
mark diff.lines 3 off
mark diff.lines 1 on
mark diff.lines 0 mixed
state include:words.txt mixed
snapshot $out/42c-words-left-out
type commit.summary Take the fox
click commit.submit
expect commit.last Committed: Take the fox
click file:words.txt
rows diff.lines 5
# Unified again: the change left out is two lines removed and one added.
click diff.settings
wait layout:0
click layout:0
closepopover
gone layout:0
rows diff.lines 7
quit
SCRIPT
session
# The commit holds the first change, and none of the lines of the second.
test "$(git show HEAD:words.txt)" = "$(printf 'the slow brown fox\njumps\nalpha beta\ngamma delta\none')"
test "$(git status --porcelain)" = " M words.txt"
grep -q '"unified"' "$tmp/state/state.json"
}

# ---- the diff of an image ----
part_images() {
begin images
identity
git init -q -b main .
# Icons of the system as PNGs of 128 pixels a side, and as a GIF of 48 by 64.
icons=/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources
icon() { sips -s format "$1" -z "$2" "$3" "$icons/$4.icns" --out "$5" > /dev/null; }
icon png 128 128 GenericFolderIcon logo.png
git add logo.png
git commit -qm "Add the logo"
icon png 128 128 ApplicationsFolderIcon logo.png
git commit -qam "Change the logo"
changed="$(git rev-parse HEAD)"
icon png 128 128 DocumentsFolderIcon logo.png
icon gif 64 48 GenericDocumentIcon new.gif
open_repo
# The logo changed: side by side at first, each version under its title with its size, and the
# change of the size under both; then by a swipe, one over the other, and by their difference,
# without the sizes. An image added shows alone, with its size, and no way to compare.
cat > "$tmp/script" <<SCRIPT
rows changes.files 2
click file:logo.png
wait diff.image.compare
segment diff.image.compare 2-up
is diff.image.previous.title Deleted
is diff.image.current.title Added
expect diff.image.previous.caption W: 128px | H: 128px | Size:
expect diff.image.current.caption W: 128px | H: 128px | Size:
expect diff.image.sizeChange Diff:
label diff.image.current Added
gone diff.image.slider
$(light_and_dark $out/43a-images-2-up-light $out/43b-images-2-up-dark)
choose diff.image.compare Swipe
segment diff.image.compare Swipe
wait diff.image.slider
wait diff.image.overlaid
gone diff.image.previous.caption
gone diff.image.sizeChange
snapshot $out/43c-images-swipe
choose diff.image.compare Onion Skin
segment diff.image.compare Onion Skin
wait diff.image.slider
snapshot $out/43d-images-onion-skin
choose diff.image.compare Difference
segment diff.image.compare Difference
gone diff.image.slider
snapshot $out/43e-images-difference
choose diff.image.compare 2-up
wait diff.image.sizeChange
click file:new.gif
is diff.image.current.title Added
expect diff.image.current.caption W: 48px | H: 64px | Size:
gone diff.image.compare
gone diff.image.previous
snapshot $out/43f-images-added
wait sidebar.history
select sidebar.history
click commit:$changed
click commitFile:logo.png
wait diff.image.compare
expect diff.image.previous.caption W: 128px | H: 128px
snapshot $out/43g-images-history
quit
SCRIPT
session
}

# ---- the history ----
part_history() {
begin history
history_repo
open_repo
# A session on more commits than a page holds, a merge among them: switch to the history, load
# the next page, find the merge marked, select a commit, and switch back to the changes.
total="$(git rev-list --count HEAD)"
cat > "$tmp/script" <<SCRIPT
wait sidebar.history
select sidebar.history
rows history.commits 50
expect commit:$(git rev-parse HEAD) Commit 60
gone merge:$(git rev-parse HEAD)
scroll history.commits 49
rows history.commits $total
scroll history.commits $((total - 1))
expect commit:$(git rev-list --max-parents=0 HEAD) Add numbers
expect commit:$merge Merge side
wait merge:$merge
help merge:$merge A merge commit
snapshot $out/7-merge
scroll history.commits 0
click commit:$(git rev-parse HEAD~1)
selected history.commits 1
idle
selected history.commits 1
snapshot $out/7-history
wait sidebar.changes
select sidebar.changes
wait changes.filesLabel
wait sidebar.history
snapshot $out/8-changes-again
# The window is titled by the repository. Its snapshots, looked at before a change of its layout:
# in a wide window and in one of 800 points, in the changes and in the history, with the sidebar
# shown and hidden. View › Hide Sidebar and Show Sidebar say what they do; below the width of the
# three panes the sidebar collapses, and showing it makes the window as wide as the three.
title repo
gone sidebar.stash
snapshot $out/8a-window-changes-1100
menubartitle menubar.view.sidebar Hide Sidebar
menubar menubar.view.sidebar
gone sidebar.changes
menubartitle menubar.view.sidebar Show Sidebar
snapshot $out/8b-window-changes-1100-hidden
menubar menubar.view.sidebar
wait sidebar.history
select sidebar.history
wait history.commits
snapshot $out/8c-window-history-1100
key ctrl+cmd+s
gone sidebar.history
snapshot $out/8d-window-history-1100-hidden
key ctrl+cmd+s
wait sidebar.history
width 800
gone sidebar.history
menubartitle menubar.view.sidebar Show Sidebar
snapshot $out/8e-window-history-800-hidden
menubar menubar.view.sidebar
wait sidebar.history
snapshot $out/8f-window-history-800-shown
width 800
gone sidebar.history
key cmd+1
wait changes.filesLabel
snapshot $out/8g-window-changes-800-hidden
menubar menubar.view.sidebar
wait sidebar.changes
$(light_and_dark $out/8h-window-changes-800-shown-light $out/8h-window-changes-800-shown-dark)
width 1100
wait sidebar.changes
# View › Hide Toolbar and Show Toolbar say what they do, and ⌥⌘T does the same.
menubartitle menubar.view.toolbar Hide Toolbar
menubar menubar.view.toolbar
menubartitle menubar.view.toolbar Show Toolbar
snapshot $out/8k-window-changes-1100-no-toolbar
key alt+cmd+t
menubartitle menubar.view.toolbar Hide Toolbar
# The menus of the menu bar, looked at before a change of them: the app menu with Services and
# the items that hide apps, Edit with Delete and Find, View with the toolbar's item, and Branch
# with Update from main.
menubarmenu GitDesk
item menubar.app.services Services
item menubar.app.hide Hide GitDesk
item menubar.app.hideOthers Hide Others
item menubar.app.showAll Show All
snapshot $out/8l-menubar-app
closemenu
menubarmenu Edit
item menubar.edit.delete Delete
item menubar.edit.findMenu Find
snapshot $out/8m-menubar-edit
closemenu
menubarmenu View
item menubar.view.toolbar Hide Toolbar
item menubar.view.sidebar Hide Sidebar
snapshot $out/8n-menubar-view
closemenu
menubarmenu Branch
item menubar.branch.updateFromDefault Update from main
snapshot $out/8o-menubar-branch
closemenu
# The Repository menu, whose Push and Pull have GitHub Desktop's keys, Print's and Page Setup's in
# Apple's table, which GitDesk doesn't have, and whose Open in Terminal has none.
menubarkey menubar.remote.push cmd+p
menubarkey menubar.remote.pull shift+cmd+p
menubarkey menubar.repository.openInTerminal none
menubarmenu Repository
item menubar.remote.push Push
item menubar.repository.openInTerminal Open in Terminal
snapshot $out/8p-menubar-repository
closemenu
quit
SCRIPT
session
# A commit whose description is longer than its box has the disclosure button beside it, which
# shows it whole and collapses it again; one whose description fits has none, and selecting
# another commit collapses the description, as GitHub Desktop's expander does.
git commit -q --allow-empty -m "Explain the numbers" -m "$(seq -f 'Line %g of why the numbers are spelled.' 1 30)"
git commit -q --allow-empty -m "Short note" -m "One line."
cat > "$tmp/script" <<SCRIPT
wait sidebar.history
select sidebar.history
click commit:$(git rev-parse HEAD~1)
expect history.description Line 30 of why
wait history.descriptionToggle
state history.descriptionToggle off
help history.descriptionToggle Expand
label history.descriptionToggle Expand commit description
$(light_and_dark $out/7a-description-collapsed-light $out/7a-description-collapsed-dark)
click history.descriptionToggle
state history.descriptionToggle on
help history.descriptionToggle Collapse
label history.descriptionToggle Collapse commit description
$(light_and_dark $out/7b-description-expanded-light $out/7b-description-expanded-dark)
click commit:$(git rev-parse HEAD)
expect history.description One line.
gone history.descriptionToggle
snapshot $out/7c-description-short
click commit:$(git rev-parse HEAD~1)
wait history.descriptionToggle
state history.descriptionToggle off
click history.descriptionToggle
state history.descriptionToggle on
click history.descriptionToggle
state history.descriptionToggle off
quit
SCRIPT
session
}

# ---- the search of the history ----
part_history_search() {
begin history-search
history_repo
open_repo
# The history searched by the text of a message, whatever the case of its letters, finds commits
# past its first page; a prefix of a sha finds its commit; a text that nothing holds says so, and
# Escape lists the history again.
total="$(git rev-list --count HEAD)"
fifth="$(git rev-parse HEAD~55)"
cat > "$tmp/script" <<SCRIPT
wait sidebar.history
select sidebar.history
rows history.commits 50
# Edit › Find › Find… ⌘F, where no text of a diff has the focus, goes to the search field.
click commit:$(git rev-parse HEAD)
key cmd+f
focused history.search
type history.search add
rows history.commits 2
expect history.count 2 commits found
expect commit:$(git rev-list --max-parents=0 HEAD) Add numbers
click commit:$(git rev-list --max-parents=0 HEAD)
selected history.commits 1
snapshot $out/history-search-1-message
type history.search $(echo "$fifth" | cut -c1-8 | tr a-f A-F)
rows history.commits 1
expect commit:$fifth Commit 5
expect history.count 1 commit found
type history.search nothing holds this
rows history.commits 0
expect history.count No commits found
snapshot $out/history-search-2-none
click history.search
key escape
rows history.commits 50
expect history.count $total commits
snapshot $out/history-search-3-cleared
quit
SCRIPT
session
}

# ---- one person's commits in the history ----
part_history_author() {
begin history-author
history_repo
# Three commits of Grace Hopper's among Ada Lovelace's, the newest Ada's.
grace() { GIT_AUTHOR_NAME="Grace Hopper" GIT_AUTHOR_EMAIL=grace@example.com git commit -q --allow-empty -m "$1"; }
grace "Fix the compiler"
git commit -q --allow-empty -m "Commit 61"
grace "Add a debugger"
grace "Fix a moth"
git commit -q --allow-empty -m "Commit 62"
moth="$(git rev-parse HEAD~1)"
total="$(git rev-list --count HEAD)"
open_repo
# A commit's menu lists its author's commits alone, under a bar that names them, the count theirs;
# the search finds among them, a text none of theirs holds says so, and the bar's button and View's
# item list everyone's again.
cat > "$tmp/script" <<SCRIPT
wait sidebar.history
select sidebar.history
rows history.commits 50
gone history.authorFilter
menubardisabled menubar.history.author.clear
rightclick commit:$moth
item menu.authorCommits Show Commits by Grace Hopper
snapshot $out/history-author-1-menu
pick menu.authorCommits
expect history.authorFilter Commits by Grace Hopper
rows history.commits 3
expect history.count 3 commits by Grace Hopper
expect commit:$moth Fix a moth
click commit:$moth
selected history.commits 1
$(light_and_dark $out/history-author-2-light $out/history-author-2-dark)
# Her commit's menu has no item of hers while the list holds her commits.
rightclick commit:$moth
item menu.copySha
noitem menu.authorCommits
closemenu
type history.search fix
rows history.commits 2
expect history.count 2 commits by Grace Hopper
expect history.authorFilter Commits by Grace Hopper
type history.search nothing holds this
rows history.commits 0
expect history.count No commits by Grace Hopper
snapshot $out/history-author-3-none
click history.author.clear
gone history.authorFilter
expect history.count No commits found
click history.search
key escape
rows history.commits 50
expect history.count $total commits
rightclick commit:$moth
pick menu.authorCommits
rows history.commits 3
menubar menubar.history.author.clear
gone history.authorFilter
rows history.commits 50
expect history.count $total commits
menubardisabled menubar.history.author.clear
quit
SCRIPT
session
}

# ---- the graph of the history ----
part_history_graph() {
begin history-graph
numbers_repo
# A branch, feature, made beside main and merged into it, then topic, merged too: each commit an
# hour after the one before, so the order by date puts main's commits between feature's.
at=$(( $(date +%s) + 60 ))
dated() {
    GIT_AUTHOR_DATE="@$at +0000" GIT_COMMITTER_DATE="@$at +0000" "$@"
    at=$((at + 3600))
}
git checkout -q -b feature
dated git commit -q --allow-empty -m "Start the feature"
git checkout -q main
dated git commit -q --allow-empty -m "Fix a typo"
git checkout -q feature
dated git commit -q --allow-empty -m "Finish the feature"
git checkout -q main
dated git commit -q --allow-empty -m "Update the docs"
dated git merge -q --no-ff -m "Merge feature" feature
merge="$(git rev-parse HEAD)"
git checkout -q -b topic
dated git commit -q --allow-empty -m "Try an idea"
git checkout -q main
dated git commit -q --allow-empty -m "Release 1.0"
dated git merge -q --no-ff -m "Merge topic" topic
open_repo
# The graph beside the commits, with View's options checked as they are: by date, then by
# topology, light and dark; then hidden, and shown again.
cat > "$tmp/script" <<SCRIPT
wait sidebar.history
select sidebar.history
rows history.commits 10
wait graph:$merge
expect commit:$merge Merge feature
menubarmenu View
item menubar.history.graph.toggle Show Commit Graph
checked menubar.history.graph.toggle
checked menubar.history.order.set.date
item menubar.history.order.set.topology Sort Commits by Topology
snapshot $out/history-graph-1-menu
closemenu
$(light_and_dark $out/history-graph-2-date-light $out/history-graph-2-date-dark)
menubar menubar.history.order.set.topology
menubarmenu View
checked menubar.history.order.set.topology
closemenu
rows history.commits 10
$(light_and_dark $out/history-graph-3-topology-light $out/history-graph-3-topology-dark)
menubar menubar.history.graph.toggle
gone graph:$merge
expect commit:$merge Merge feature
snapshot $out/history-graph-4-hidden
menubar menubar.history.graph.toggle
wait graph:$merge
menubar menubar.history.order.set.date
menubarmenu View
checked menubar.history.order.set.date
closemenu
quit
SCRIPT
session
# The options are kept: the next session lists the history by date with the graph.
cat > "$tmp/script" <<SCRIPT
wait sidebar.history
select sidebar.history
rows history.commits 10
menubarmenu View
checked menubar.history.graph.toggle
checked menubar.history.order.set.date
closemenu
quit
SCRIPT
session
}

# ---- the links of a commit's message ----
part_commit_links() {
begin commit-links
numbers_repo
# origin is on github.com, which a fetch reaches as a bare repository of the part's folder.
git init -q --bare "$tmp/remote.git"
git config --global url."$tmp/remote.git".insteadOf https://github.com/ada/engine.git
git remote add origin https://github.com/ada/engine.git
issue="$(git issue create -l todo "Links in a message" | sed -n 's/^Created issue //p')"
short="$(printf %.7s "$issue")"
git commit -q --allow-empty -m "Fix the list (#12)" -m "Builds $short. Thanks @grace!
See https://example.com/notes"
first="$(git rev-parse HEAD)"
# Two issues on the forge of the only mirror of .gitissuez, whose alias is gh: 40 and 41 there, as
# a mirror records an issue it exported, by an update of its Provider-ID alone.
printf '[mirror "github"]\n    url = github:ada/engine\n    alias = gh\n' > .gitissuez
git add .gitissuez
on_forge() {
  made="$(git issue create "$1" | sed -n 's/^Created issue //p')"
  ref="$(git for-each-ref --format='%(refname)' "refs/issues/$made*")"
  record="$(git commit-tree "$ref^{tree}" -p "$ref" -m "Record export to GitHub #$2" \
    -m "Provider-ID: github:ada/engine#$2")"
  git update-ref "$ref" "$record"
  echo "$made"
}
forty="$(on_forge "On the forge" 40)"
forty_one="$(on_forge "Numbered there too" 41)"
git commit -q -m "Close gh#40 and #41" -m "See #40."
open_repo
# The summary's issue of github.com, the description's person and address open in the browser,
# which the script answers in place of one, once as refused; the id of an issue of `git issue`
# selects it in the area Issues, and so do its ids on the forge, `#41` of the default mirror's on
# github.com too, the row and the detail showing them.
cat > "$tmp/script" <<SCRIPT
wait sidebar.history
select sidebar.history
click commit:$first
expect history.summary Fix the list (#12)
expect history.description See https://example.com/notes
$(light_and_dark $out/commit-links-1-light $out/commit-links-1-dark)
link history.summary #12
browser https://github.com/ada/engine/issues/12
link history.description @grace
browser https://github.com/grace
link history.description https://example.com/notes
browserrefuses https://example.com/notes No browser is set.
expect dialog.title Couldn't Open the Link
expect error.cause No browser is set.
snapshot $out/commit-links-2-refused
click dialog.submit
gone dialog.title
link history.description $short
rowselected issue:$issue
expect issue.title Links in a message
snapshot $out/commit-links-3-issue
select sidebar.history
click commit:$(git rev-parse HEAD)
expect history.summary Close gh#40 and #41
link history.summary gh#40
rowselected issue:$forty
expect issue.title On the forge
expect issue.forgeIds gh#40
expect issue:$forty.forgeIds gh#40
snapshot $out/commit-links-4-forge
select sidebar.history
click commit:$(git rev-parse HEAD)
link history.summary #41
rowselected issue:$forty_one
expect issue.title Numbered there too
select sidebar.history
click commit:$(git rev-parse HEAD)
link history.description #40
rowselected issue:$forty
quit
SCRIPT
session
}

part_history_references() {
begin history-references
numbers_repo
# Ada, the author of everything, has a login on the mirror's forge by a `[person]`.
printf '[mirror "github"]\n    url = github:ada/engine\n' > .gitissuez
printf '[person "ada"]\n    name = Ada Lovelace\n    email = ada@example.com\n    github = ada-l\n' >> .gitissuez
git add .gitissuez
git commit -q -m "Add the mirror"
spelled="$(git rev-parse HEAD~1)"
short="$(printf %.7s "$spelled")"
issue="$(git issue create -l todo "Spell the numbers" | sed -n 's/^Created issue //p')"
ishort="$(printf %.7s "$issue")"
# numbers.txt modified: a change of the status, which the core knows without the area Files.
echo 401 >> numbers.txt
# A summary that refers to the issue and the file; a description that refers to Ada, the file and
# the commit, and again to the commit at the end of a paragraph long enough to wrap; and to what
# the window knows none of.
git commit -q --allow-empty -m "Fix #$ishort in numbers.txt" -m "Ada @ada-l changed numbers.txt in $short.

The words of this sentence go on for long enough that the line breaks well before its end, \
which is where it refers to the commit once more, $short

Unknown: #fffffff, @nobody, gone.txt and fffffff."
cited="$(git rev-parse HEAD)"
open_repo
# The issues are read first, whose logins name Ada. Each reference the core knows is a chip, its
# help what the core says of it, and what it knows none of text. The summary's chip of the issue
# selects it in the area Issues, its chip of the file shows it in the area Files; the
# description's chip of Ada shows her commits, its commit's selects that commit; Tab from the
# words before the file's chip selects it, and the commit's next, which Return follows. A drag
# over the first line copies the chips as their words.
cat > "$tmp/script" <<SCRIPT
rows changes.files 2
select sidebar.issues
wait issue:$issue
select sidebar.history
click commit:$cited
expect history.summary Fix #$ishort in numbers.txt
chips history.summary #$ishort numbers.txt
chips history.description @ada-l numbers.txt $short $short
expect history.description Unknown: #fffffff, @nobody, gone.txt and fffffff.
chiphelp history.summary #$ishort Spell the numbers
chiphelp history.summary numbers.txt numbers.txt
chiphelp history.description @ada-l ada@example.com
chiphelp history.description $short Spell a number
$(light_and_dark $out/history-references-1-light $out/history-references-1-dark)
link history.summary #$ishort
rowselected issue:$issue
expect issue.title Spell the numbers
select sidebar.history
click commit:$cited
expect history.summary Fix #$ishort in numbers.txt
link history.summary numbers.txt
wait files.name
expect files.name numbers.txt
select sidebar.history
click commit:$cited
expect history.summary Fix #$ishort in numbers.txt
link history.description @ada-l
expect history.authorFilter Commits by Ada Lovelace
select commit:$cited
expect history.summary Fix #$ishort in numbers.txt
link history.description $short
rowselected commit:$spelled
expect history.summary Spell a number
select commit:$cited
expect history.summary Fix #$ishort in numbers.txt
textfind history.description changed
key tab
key tab
key return
rowselected commit:$spelled
expect history.summary Spell a number
select commit:$cited
expect history.summary Fix #$ishort in numbers.txt
linedrag history.description 1 1
key cmd+c
pasteboard Ada @ada-l changed numbers.txt in $short.
width 760
snapshot $out/history-references-2-narrow
quit
SCRIPT
session
}

# ---- the reflog ----
part_reflog() {
begin reflog
numbers_repo
open_repo
# A commit undone, which no branch holds: the reflog lists it, a branch is made at it, and the
# branch is reset to another entry once that is confirmed.
spelled="$(git rev-parse HEAD)"
# No change, so the new branch is checked out without asking what to do with one.
rm new.txt
printf 'parse\nthe numbers\n' > parser.txt
git add parser.txt
git commit -q -m "Fix the parser"
lost="$(git rev-parse HEAD)"
git reset -q --hard HEAD~1
cat > "$tmp/script" <<SCRIPT
wait sidebar.reflog
select sidebar.reflog
wait reflog.entries
rows reflog.entries 4
expect reflog.count 4 entries
expect entry:0 reset: moving to HEAD~1
expect entry:1 commit: Fix the parser
expect reflog.placeholder No entry selected
snapshot $out/reflog-1-list
# The Commit menu has the items of an entry's menu, dimmed while no entry is selected.
menubardisabled menubar.reflog.createBranch
menubarhelp menubar.reflog.reset Select an entry of the reflog
click entry:1
selected reflog.entries 1
expect history.summary Fix the parser
expect reflog.moved commit: Fix the parser
# The files of the entry's commit, and the diff of the one picked, as the history shows them.
rows reflog.files 1
is reflog.filesLabel 1 changed file
click commitFile:parser.txt
rows diff.lines 3
expect diff.name:parser.txt parser.txt
snapshot $out/reflog-2-entry
rightclick entry:1
item menu.reflogCreateBranch Create Branch from Entry…
item menu.reflogReset Reset to Entry…
snapshot $out/reflog-3-menu
pick menu.reflogCreateBranch
wait field:name
type field:name parser
wait dialog.submit
click dialog.submit
gone dialog.title
holds test "\$(git rev-parse parser)" = $lost
rows reflog.entries 5
# Commit › Reset to Entry… resets to the entry selected, as the entry's menu does.
click entry:3
selected reflog.entries 1
menubarmenu Commit
item menubar.reflog.createBranch Create Branch from Entry…
item menubar.reflog.reset Reset to Entry…
snapshot $out/reflog-3b-commit-menu
closemenu
menubar menubar.reflog.reset
expect dialog.title Reset to Entry
expect dialog.submit Reset
snapshot $out/reflog-4-reset
click dialog.submit
gone dialog.title
holds test "\$(git rev-parse parser)" = $spelled
rows reflog.entries 6
# View › Show Reflog in Sidebar, checked, hides the Reflog: the sidebar lists it no more, View ›
# Reflog is dimmed, and the window shows the History; chosen again, the row is back.
menubarmenu View
checked menubar.sidebar.reflog.toggle
item menubar.sidebar.reflog.toggle Show Reflog in Sidebar
closemenu
menubar menubar.sidebar.reflog.toggle
gone sidebar.reflog
wait history.commits
holds grep -Eq '"showReflog": ?false' $tmp/state/state.json
menubardisabled menubar.area.select.reflog
menubarmenu View
unchecked menubar.sidebar.reflog.toggle
checked menubar.sidebar.issues.toggle
snapshot $out/reflog-5-view-menu
closemenu
snapshot $out/reflog-6-hidden
menubar menubar.sidebar.reflog.toggle
wait sidebar.reflog
holds grep -Eq '"showReflog": ?true' $tmp/state/state.json
menubar menubar.area.select.reflog
wait reflog.entries
quit
SCRIPT
session
}

# ---- the files of the last commit ----
part_files() {
begin files
lines_repo
mkdir -p src/lib
printf 'const one = 1;\nfunction two() {\n  return "two";\n}\n' > src/app.js
printf 'export const x = 1;\n' > src/lib/util.ts
printf 'a\000b\n' > logo.bin
git add src logo.bin
git commit -qm "Add the app"
open_repo
# HEAD's files: src closed over lines.txt, logo.bin and numbers.txt; new.txt, not committed, is
# none of them. src opened holds lib before app.js; a file selected shows its lines beside the
# commits that last changed them.
cat > "$tmp/script" <<SCRIPT
wait sidebar.files
select sidebar.files
wait files.tree
expect files.count 5 files
rows files.tree 4
expect files.placeholder Select a file to see its lines
snapshot $out/files-1-tree
select treeFile:src
rows files.tree 6
select treeFile:src/app.js
expect files.name app.js
expect files.folder src/
textline files.lines 2 function two() {
wait blame:1
expect blame:1 Ada Lovelace
expect blame:2 Add the app
help blame:3 Add the app
$(light_and_dark $out/files-2-file $out/files-2a-file-dark)
# A drag from the first line to the end of the second selects across them, beside their gutter;
# Copy copies the two lines.
run printf nothing | pbcopy
linedrag files.lines 1 2
key cmd+c
pasteboard const one = 1;\nfunction two() {
snapshot $out/files-2b-selection
# Edit › Find… opens the find bar over the lines, which finds as a person types.
menubar menubar.edit.find
findtype two
snapshot $out/files-2c-find
key escape
select treeFile:logo.bin
expect files.placeholder This is a binary file
snapshot $out/files-3-binary
rightclick treeFile:src/app.js
item menu.copyPath Copy File Path
item menu.fileHistory Show File History
snapshot $out/files-4-menu
pick menu.fileHistory
expect history.fileHistory History of src/app.js
rows history.commits 1
key cmd+6
wait files.tree
quit
SCRIPT
session
}

# ---- the blame of a file named from outside GitDesk ----
part_blame() {
begin blame
lines_repo
open_repo
# What `gitdesk blame lines.txt` hands the app: the file selected in the area Files, its lines
# beside the commit that last changed them, "Add lines" for each, as "Remove five" took a line out
# and changed none; a click in the gutter of the first shows that commit selected in the history.
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
handed x-gitdesk://open?path=$tmp/repo/lines.txt&show=blame
wait files.lines
expect files.name lines.txt
textline files.lines 5 6
wait blame:1
expect blame:2 Add lines
help blame:3 Add lines
snapshot $out/blame-1-file
click blame:1
wait history.commits
expect history.summary Add lines
snapshot $out/blame-2-commit
quit
SCRIPT
session
}

# ---- the files of a commit, with nothing checked out ----
part_files_at_commit() {
begin files-at-commit
lines_repo
added="$(git rev-parse HEAD~1)"
short="$(git rev-parse --short=7 HEAD~1)"
open_repo
# A commit's menu shows the files as they were at it: lines.txt with its line 5, which the commit
# after it removed, beside the commit of each line, under a bar that names the commit; Show
# Current Files shows HEAD's again, the file still selected. Nothing is checked out.
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
select sidebar.history
wait history.count
rightclick commit:$added
item menu.viewFiles View Repository at Commit
snapshot $out/files-at-commit-1-menu
pick menu.viewFiles
wait files.tree
expect files.atCommit Files of $short Add lines
expect files.end Show Current Files
select treeFile:lines.txt
textline files.lines 5 5
wait blame:1
expect blame:2 Add lines
$(light_and_dark $out/files-at-commit-2-file $out/files-at-commit-2a-file-dark)
click files.end
gone files.atCommit
expect files.name lines.txt
textline files.lines 5 6
snapshot $out/files-at-commit-3-current
quit
SCRIPT
session
test "$(git rev-parse HEAD)" != "$added"
test "$(git symbolic-ref --short HEAD)" = main
}

# ---- the history of a file ----
part_file_history() {
begin file-history
lines_repo
# lines.txt renamed to counted.txt, changed in a commit, and changed again in the working tree.
git mv lines.txt counted.txt
git commit -qm "Rename lines"
seq 1 31 | sed '5d' > counted.txt
git commit -qam "Count to 31"
added="$(git rev-parse HEAD~3)"
newest="$(git rev-parse HEAD)"
echo 32 >> counted.txt
open_repo
# A changed file's menu shows its history: the commits that changed it, the rename followed, and
# one selected shows the file's diff under the name it had there; the search field searches them,
# and Show All Commits lists every commit again. A file of a commit shows it from the menu bar.
cat > "$tmp/script" <<SCRIPT
rows changes.files 2
rightclick file:counted.txt
item menu.fileHistory Show File History
pick menu.fileHistory
expect history.fileHistory History of counted.txt
rows history.commits 4
expect history.count 4 commits
expect commit:$added Add lines
click commit:$added
expect diff.name:lines.txt lines.txt
gone history.filesLabel
snapshot $out/file-history-1-renamed
type history.search remove
rows history.commits 1
expect history.count 1 commit found
click history.search
key escape
rows history.commits 4
click fileHistory.end
gone history.fileHistory
rows history.commits 6
click commit:$newest
click commitFile:counted.txt
menubar menubar.file.history
expect history.fileHistory History of counted.txt
rows history.commits 4
$(light_and_dark $out/file-history-2-light $out/file-history-2-dark)
quit
SCRIPT
session
}

# ---- the commits related to an issue ----
part_issue_commits() {
begin issue-commits
numbers_repo
created() { sed -n 's/^Created issue //p'; }
issue="$(git issue create -l todo "Related commits" | created)"
other="$(git issue create "Nothing names it" | created)"
short="$(printf %.7s "$issue")"
git commit -q --allow-empty -m "Start on $short"
named="$(git rev-parse HEAD)"
# More commits after it than a page of the history holds: the commits loaded first don't hold it.
for n in $(seq 1 55); do git commit -q --allow-empty -m "Commit $n"; done
git commit -q --allow-empty -m "Draw the commits of an issue"
fix="$(git rev-parse HEAD)"
git issue close "$issue" --fixed-by "$(printf %.7s "$fix")" > /dev/null
open_repo
# The detail of the closed issue lists the commit it was closed with, marked, and the one whose
# message names it by its id; a click on each selects it in the history: the newest among the
# commits loaded, the older one by a search of the history by its sha. An issue that nothing
# names has no such section.
cat > "$tmp/script" <<SCRIPT
wait sidebar.issues
select sidebar.issues
choose issues.state Closed
segment issues.state Closed
select issue:$issue
rowselected issue:$issue
expect issue.commits.label Commits
expect issue.commit:$fix Draw the commits of an issue
expect issue.commit:$fix.fixes Fixed by
expect issue.commit:$named Start on $short
expect issue.commit:$named.author Ada Lovelace
$(light_and_dark $out/issue-commits-1-light $out/issue-commits-1-dark)
click issue.commit:$fix
wait history.summary
expect history.summary Draw the commits of an issue
rowselected commit:$fix
is history.search
snapshot $out/issue-commits-2-loaded
select sidebar.issues
rowselected issue:$issue
click issue.commit:$named
expect history.summary Start on $short
is history.search $named
expect history.count 1 commit found
rowselected commit:$named
snapshot $out/issue-commits-3-searched
select sidebar.issues
choose issues.state Open
segment issues.state Open
select issue:$other
expect issue.title Nothing names it
gone issue.commits.label
quit
SCRIPT
session
}

# ---- the branches of the sidebar ----
part_branches() {
begin branches
history_repo
open_repo
# Branches with slashes, in folders of the tree: the folders start closed and open by a click,
# the branch checked out is marked, a row's marks give way in a narrow sidebar, and selecting a
# branch shows its history, titled by it, until History is selected again. The changed file comes
# along each checkout: by a double click, by
# the row's menu, by ⇧⌘K and by Branch › Check Out, the last back to main.
git branch -q feature/a HEAD~2
git branch -q feature/b/c HEAD~1
git branch -q release-next HEAD~3
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
expect sidebar.branches Branches
wait sidebar.refs/heads/main.current
gone sidebar.refs/heads/main.symbol
wait sidebar.refs/heads/release-next.symbol
gone sidebar.refs/heads/release-next.current
# The group closes and opens by its header's disclosure control, light and dark.
appearance light
snapshot $out/8q-sidebar-open-light
appearance dark
snapshot $out/8q-sidebar-open-dark
disclose sidebar.branches
gone sidebar.refs/heads/main
wait sidebar.branches
snapshot $out/8r-sidebar-closed-dark
appearance light
snapshot $out/8r-sidebar-closed-light
disclose sidebar.branches
wait sidebar.refs/heads/main.current
# A row shows its marks while the sidebar has room for the whole name beside them, and none at
# the sidebar's least width, where the name comes first; its help names it all the same.
sidebarwidth 280
wait sidebar.refs/heads/main.notPublished
expect sidebar.refs/heads/main.default Default
expect sidebar.refs/heads/main.notPublished Not published
help sidebar.refs/heads/main main
wait sidebar.refs/heads/release-next.notPublished
sidebarwidth 180
gone sidebar.refs/heads/release-next.notPublished
wait sidebar.refs/heads/release-next
help sidebar.refs/heads/release-next release-next
sidebarwidth 280
wait sidebar.refs/heads/release-next.notPublished
sidebarwidth 200
wait sidebar.refs/heads/feature/
gone sidebar.refs/heads/feature/a
click sidebar.refs/heads/feature/
wait sidebar.refs/heads/feature/a
wait sidebar.refs/heads/feature/b/
gone sidebar.refs/heads/feature/b/c
click sidebar.refs/heads/feature/b/
wait sidebar.refs/heads/feature/b/c
help sidebar.refs/heads/feature/b/c feature/b/c
gone sidebar.refs/heads/feature/a.current
gone sidebar.refs/heads/feature/a.default
rowunselected sidebar.refs/heads/feature/
# Selecting a branch shows its history, and leaves the checkout as it is.
click sidebar.refs/heads/feature/a
rowselected sidebar.refs/heads/feature/a
rowunselected sidebar.changes
expect history.title feature/a
expect commit:$(git rev-parse feature/a) Commit 58
gone commit:$(git rev-parse HEAD)
wait sidebar.refs/heads/main.current
menubartitle menubar.branch.checkoutSelected Check Out feature/a
snapshot $out/8i-window-history-branch-1100
select sidebar.history
rowselected sidebar.history
rowunselected sidebar.refs/heads/feature/a
expect history.title main
expect commit:$(git rev-parse HEAD) Commit 60
menubartitle menubar.branch.checkoutSelected Check Out Branch
select sidebar.changes
wait changes.filesLabel
snapshot $out/8j-window-changes-branches-1100
# A double click checks a branch out.
doubleclick sidebar.refs/heads/feature/a
expect dialog.title Switch Branch
click choice:1
click dialog.submit
gone dialog.title
wait sidebar.refs/heads/feature/a.current
gone sidebar.refs/heads/main.current
expect history.title feature/a
# The row's menu checks its branch out; the default branch's has no Delete….
rightclick sidebar.refs/heads/main
item menu.checkOut Check Out
item menu.checkoutInWorktree
item menu.renameBranch Rename
item menu.copyBranchName Copy Branch Name
item menu.pinBranch Pin
item menu.parentBranch Parent Branch
menu 8
pick menu.checkOut
expect dialog.title Switch Branch
click choice:1
click dialog.submit
gone dialog.title
wait sidebar.refs/heads/main.current
select sidebar.changes
expect changes.branchLabel Branch: main
rightclick sidebar.refs/heads/feature/b/c
item menu.deleteBranch Delete
menu 10
closemenu
# Branch › Check Out by its key checks out the branch shown, which stays selected.
click sidebar.refs/heads/feature/b/c
expect history.title feature/b/c
menubartitle menubar.branch.checkoutSelected Check Out feature/b/c
key cmd+shift+k
expect dialog.title Switch Branch
click choice:1
click dialog.submit
gone dialog.title
wait sidebar.refs/heads/feature/b/c.current
rowselected sidebar.refs/heads/feature/b/c
expect history.title feature/b/c
click sidebar.refs/heads/main
expect history.title main
menubar menubar.branch.checkoutSelected
expect dialog.title Switch Branch
click choice:1
click dialog.submit
gone dialog.title
wait sidebar.refs/heads/main.current
rowselected sidebar.refs/heads/main
quit
SCRIPT
session
test "$(git branch --show-current)" = "main"
test "$(git status --porcelain)" = "?? new.txt"
git branch -q -D feature/a feature/b/c release-next
}

# ---- a folder of branches that opens by its triangle ----
part_branch_folders() {
begin branch-folders
published_repo
open_repo
# A folder opened by its triangle draws its rows each in its own place at once: its branch under
# it, and the branches and the remote after it, each a row further down, not over another.
git branch -q export/pdf HEAD~1
cat > "$tmp/script" <<SCRIPT
wait sidebar.refs/heads/feature.current
wait sidebar.refs/remotes/origin/
wait sidebar.refs/heads/export/
gone sidebar.refs/heads/export/pdf
disclose sidebar.refs/heads/export/
wait sidebar.refs/heads/export/pdf
snapshot $out/8s-sidebar-folder-opened
disclose sidebar.refs/heads/export/
gone sidebar.refs/heads/export/pdf
snapshot $out/8s-sidebar-folder-closed
quit
SCRIPT
session
}

# ---- a branch pinned to the top of the sidebar ----
part_pinned() {
begin pinned
history_repo
open_repo
# A branch deep in its folder is pinned from its row's menu: the group Pinned shows over Branches
# with the branch by its whole name, its folder, left empty, goes, and a click on its row shows its
# history. The pin is kept across a launch and follows a rename in GitDesk; Unpin puts the branch
# back in its folder, and the group goes.
git branch -q release/2026-12 HEAD~2
git branch -q feature/a HEAD~1
cat > "$tmp/script" <<SCRIPT
wait sidebar.refs/heads/main.current
gone sidebar.pinned
click sidebar.refs/heads/release/
wait sidebar.refs/heads/release/2026-12
rightclick sidebar.refs/heads/release/2026-12
item menu.copyBranchName Copy Branch Name
item menu.pinBranch Pin
menu 10
snapshot $out/31a-branch-menu-pin
pick menu.pinBranch
expect sidebar.pinned Pinned
wait sidebar.refs/heads/release/2026-12
gone sidebar.refs/heads/release/
help sidebar.refs/heads/release/2026-12 release/2026-12
click sidebar.refs/heads/release/2026-12
rowselected sidebar.refs/heads/release/2026-12
expect history.title release/2026-12
$(light_and_dark $out/31b-pinned-light $out/31b-pinned-dark)
quit
SCRIPT
session
grep -q '"release/2026-12"' "$tmp/state/state.json"
cat > "$tmp/script" <<SCRIPT
expect sidebar.pinned Pinned
wait sidebar.refs/heads/release/2026-12
gone sidebar.refs/heads/release/
rightclick sidebar.refs/heads/release/2026-12
item menu.unpinBranch Unpin
menu 10
snapshot $out/31c-branch-menu-unpin
pick menu.renameBranch
expect dialog.title Rename
type field:name release/2027-01
click dialog.submit
gone dialog.title
wait sidebar.refs/heads/release/2027-01
gone sidebar.refs/heads/release/2026-12
expect sidebar.pinned Pinned
rightclick sidebar.refs/heads/release/2027-01
pick menu.unpinBranch
gone sidebar.pinned
wait sidebar.refs/heads/release/
quit
SCRIPT
session
test "$(git branch --list 'release/*')" = "  release/2027-01"
! grep -q '"release/' "$tmp/state/state.json"
}

# ---- a branch stacked on the branch it is made from ----
part_stacked() {
begin stacked
history_repo
git checkout -q -b feature/api
git config branch.feature/api.gitdeskParent main
git commit -q --allow-empty -m "Api"
open_repo
# New Branch… on feature/api says the new branch is stacked on it, and git's config keeps it.
# Commits on feature/api mark feature/ui "Behind parent"; feature/api, stacked on main, the
# default branch, has no mark. A rename of feature/api in GitDesk keeps the stack.
cat > "$tmp/script" <<SCRIPT
wait sidebar.refs/heads/feature/api.current
menubar menubar.branch.new.open
expect dialog.title Create a Branch
expect dialog.explanation checked out branch (feature/api), and stacked on it.
type field:name feature/ui
snapshot $out/60a-new-branch-stacked
click dialog.submit
expect dialog.title Switch Branch
click dialog.submit
wait sidebar.refs/heads/feature/ui.current
gone sidebar.refs/heads/feature/ui.behindParent
quit
SCRIPT
session
test "$(git config branch.feature/ui.gitdeskParent)" = "feature/api"
test "$(git config branch.feature/ui.gitdeskBase)" = "$(git rev-parse feature/api)"
git checkout -q feature/api
git commit -q --allow-empty -m "Review fixes"
git checkout -q feature/ui
cat > "$tmp/script" <<SCRIPT
wait sidebar.refs/heads/feature/ui.current
sidebarwidth 320
expect sidebar.refs/heads/feature/ui.behindParent Behind parent
gone sidebar.refs/heads/feature/api.behindParent
$(light_and_dark $out/60b-behind-parent-light $out/60b-behind-parent-dark)
rightclick sidebar.refs/heads/feature/api
pick menu.renameBranch
expect dialog.title Rename
type field:name feature/server
click dialog.submit
gone dialog.title
wait sidebar.refs/heads/feature/server
expect sidebar.refs/heads/feature/ui.behindParent Behind parent
quit
SCRIPT
session
test "$(git config branch.feature/ui.gitdeskParent)" = "feature/server"
test "$(git config branch.feature/server.gitdeskParent)" = "main"
}

# ---- Parent Branch, of a branch's menu and of the Branch menu ----
part_parent_branch() {
begin parent-branch
history_repo
git branch feature/api
git config branch.feature/api.gitdeskParent main
git branch feature/ui feature/api
git config branch.feature/ui.gitdeskParent feature/api
git checkout -q feature/ui
open_repo
# The submenu of feature/api offers None and main, checked, and not feature/ui, which is stacked
# on it; a pick stacks feature/ui on main. Branch › Parent Branch, for feature/ui checked out,
# stacks it on feature/api again, then on none.
cat > "$tmp/script" <<SCRIPT
wait sidebar.refs/heads/feature/ui.current
rightclick sidebar.refs/heads/feature/api
item menu.parentBranch Parent Branch
checked menu.parentBranch:main
unchecked menu.parentBranch:
snapshot $out/61a-parent-branch-menu
closemenu
rightclick sidebar.refs/heads/feature/ui
checked menu.parentBranch:feature/api
pick menu.parentBranch:main
holds test "\$(git config branch.feature/ui.gitdeskParent)" = main
menubarmenu Branch
item menubar.branch.parent Parent Branch
snapshot $out/61b-parent-branch-menubar
closemenu
menubartitle menubar.branch.parent.set.feature/api feature/api
menubar menubar.branch.parent.set.feature/api
holds test "\$(git config branch.feature/ui.gitdeskParent)" = feature/api
menubar menubar.branch.parent.set.
holds ! git config branch.feature/ui.gitdeskParent
quit
SCRIPT
session
}

# ---- Restack, of the bar of the history, of a branch's menu and of the Branch menu ----
part_restack() {
begin restack
lines_repo
git checkout -q -b feature/api
echo api > api.txt
git add api.txt
git commit -qm "Api"
git config branch.feature/api.gitdeskParent main
git config branch.feature/api.gitdeskBase "$(git rev-parse main)"
git checkout -q -b feature/ui
echo ui > ui.txt
git add ui.txt
git commit -qm "Ui"
git config branch.feature/ui.gitdeskParent feature/api
git config branch.feature/ui.gitdeskBase "$(git rev-parse feature/api)"
git checkout -q feature/api
echo fix > fix.txt
git add fix.txt
git commit -qm "Review fixes"
git checkout -q feature/ui
echo notes > notes.txt
open_repo
# The history of feature/ui says it is behind feature/api; its Restack stashes the changes first,
# brings it onto feature/api, and the bar and the mark go. Branch › Restack is dimmed then.
cat > "$tmp/script" <<SCRIPT
wait sidebar.refs/heads/feature/ui.current
select sidebar.history
expect history.behindParent feature/ui is 1 commit behind its parent feature/api.
$(light_and_dark $out/62a-restack-bar-light $out/62a-restack-bar-dark)
click history.restack
expect dialog.title Stash Changes and Restack
snapshot $out/62b-restack-stash
click dialog.submit
gone dialog.title
gone history.behindParent
gone sidebar.refs/heads/feature/ui.behindParent
menubardisabled menubar.branch.restack
quit
SCRIPT
session
test "$(git rev-list --count feature/api..feature/ui)" = 1
git merge-base --is-ancestor feature/api feature/ui
test "$(git config branch.feature/ui.gitdeskBase)" = "$(git rev-parse feature/api)"
test "$(git branch --show-current)" = feature/ui
test -f notes.txt
# Once main moves on, feature/api's menu restacks it onto main, and feature/ui is checked out
# again; feature/ui, which feature/api left behind, is marked so.
git checkout -q main
echo main > main.txt
git add main.txt
git commit -qm "Main moves"
git checkout -q feature/ui
cat > "$tmp/script" <<SCRIPT
wait sidebar.refs/heads/feature/ui.current
sidebarwidth 320
rightclick sidebar.refs/heads/feature/api
item menu.restack Restack
snapshot $out/62c-restack-menu
pick menu.restack
expect dialog.title Stash Changes and Restack
click dialog.submit
gone dialog.title
holds git merge-base --is-ancestor main feature/api
expect sidebar.refs/heads/feature/ui.behindParent Behind parent
quit
SCRIPT
session
test "$(git branch --show-current)" = feature/ui
test "$(git rev-list --count main..feature/api)" = 2
test "$(git config branch.feature/api.gitdeskBase)" = "$(git rev-parse main)"
test -f notes.txt
}

# ---- git-flow: Branch › Git-Flow, its setup and a branch started ----
part_git_flow() {
begin git-flow
lines_repo
open_repo
# Before the setup only Set Up Git-Flow… is offered; its sheet proposes git-flow's defaults, and
# makes develop. Then Start Feature… starts feature/login from develop, which is checked out,
# with the base in git-flow's key.
cat > "$tmp/script" <<SCRIPT
wait sidebar.refs/heads/main.current
menubardisabled menubar.gitflow.edit.open
menubardisabled menubar.gitflow.start.open.feature
menubarmenu Git-Flow
item menubar.gitflow.setup.open Set Up Git-Flow
snapshot $out/63a-git-flow-menu-before
closemenu
menubar menubar.gitflow.setup.open
expect dialog.title Set Up Git-Flow
is field:production main
is field:development develop
is field:feature feature/
snapshot $out/63b-git-flow-setup
click dialog.submit
gone dialog.title
wait sidebar.refs/heads/develop
holds test "\$(git config gitflow.branch.develop)" = develop
menubardisabled menubar.gitflow.setup.open
menubarmenu Git-Flow
item menubar.gitflow.start.open.feature Start Feature
snapshot $out/63c-git-flow-menu-after
closemenu
menubar menubar.gitflow.start.open.feature
expect dialog.title Start Feature
is field:name.prefix feature/
type field:name login
expect dialog.explanation feature/login will be made from develop, stacked on it, and checked out.
snapshot $out/63d-git-flow-start-feature
click dialog.submit
expect dialog.title Switch Branch
click dialog.submit
wait sidebar.refs/heads/feature/login.current
quit
SCRIPT
session
test "$(git config gitflow.branch.master)" = main
test "$(git config gitflow.prefix.feature)" = feature/
test "$(git config gitflow.branch.feature/login.base)" = develop
test "$(git config branch.feature/login.gitdeskParent)" = develop
test "$(git rev-parse feature/login)" = "$(git rev-parse develop)"
}

# ---- git-flow: a feature finished, of Branch › Git-Flow and of a branch's menu ----
part_git_flow_finish() {
begin git-flow-finish
lines_repo
git branch develop
git config gitflow.branch.master main
git config gitflow.branch.develop develop
git config gitflow.prefix.feature feature/
git checkout -q -b feature/api develop
git config gitflow.branch.feature/api.base develop
echo api > api.txt
git add api.txt
git commit -qm "Api"
git checkout -q -b feature/login develop
git config gitflow.branch.feature/login.base develop
echo login > login.txt
git add login.txt
git commit -qm "Log in"
echo again >> login.txt
git commit -qam "Log in again"
login=$(git rev-parse feature/login)
open_repo
# Branch › Git-Flow names the feature checked out; its sheet says what Finish does, which merges
# its two commits into develop with a merge commit and deletes it. feature/api's menu has its
# Finish too; the box off, it is kept.
cat > "$tmp/script" <<SCRIPT
wait sidebar.refs/heads/feature/login.current
menubarmenu Git-Flow
item menubar.gitflow.finish.open Finish Feature “login”…
snapshot $out/64a-git-flow-finish-menu
closemenu
menubar menubar.gitflow.finish.open
expect dialog.title Finish Feature “login”
expect dialog.message Merges feature/login into develop and deletes it.
gone field:tagName
snapshot $out/64b-git-flow-finish-feature
click dialog.submit
gone dialog.title
wait sidebar.refs/heads/develop.current
gone sidebar.refs/heads/feature/login
menubardisabled menubar.gitflow.finish.open
rightclick sidebar.refs/heads/feature/api
item menu.gitFlowFinish Finish Feature “api”…
snapshot $out/64c-git-flow-finish-branch-menu
pick menu.gitFlowFinish
expect dialog.title Finish Feature “api”
click field:deleteBranch
expect dialog.message Merges feature/api into develop.
click dialog.submit
gone dialog.title
holds git merge-base --is-ancestor feature/api develop
quit
SCRIPT
session
# login's two commits merged with a merge commit; api's one, which develop had moved past since,
# merged after it with another.
test "$(git rev-parse develop^1^2)" = "$login"
test "$(git rev-parse develop^2)" = "$(git rev-parse feature/api)"
test -z "$(git branch --list feature/login)"
test -z "$(git config --get-regexp '^gitflow\.branch\.feature/login\.' || true)"
test "$(git config gitflow.branch.feature/api.base)" = develop
}

# ---- git-flow: a release finished, tagged, and its tag merged into develop ----
part_git_flow_release() {
begin git-flow-release
lines_repo
git branch develop
git config gitflow.branch.master main
git config gitflow.branch.develop develop
git config gitflow.prefix.release release/
git config gitflow.prefix.versiontag v
git checkout -q -b release/1.4 develop
git config gitflow.branch.release/1.4.base develop
echo 1.4 > version.txt
git add version.txt
git commit -qm "Bump the version"
release=$(git rev-parse release/1.4)
open_repo
# Branch › Git-Flow names the release checked out; its sheet proposes the tag v1.4, by the version
# tag's prefix, and takes a message. Finish merges it into main with a merge commit, tags main, and
# merges the tag into develop, which it leaves checked out, and deletes the branch.
cat > "$tmp/script" <<SCRIPT
wait sidebar.refs/heads/release/1.4.current
menubar menubar.gitflow.finish.open
expect dialog.title Finish Release “1.4”
expect dialog.message Merges release/1.4 into main and tags it, merges the tag into develop, and deletes the branch.
is field:tagName v1.4
type field:tagMessage The fourth
snapshot $out/65a-git-flow-finish-release
click dialog.submit
gone dialog.title
wait sidebar.refs/heads/develop.current
gone sidebar.refs/heads/release/1.4
quit
SCRIPT
session
test "$(git rev-parse main^2)" = "$release"
test "$(git cat-file -t v1.4)" = tag
test "$(git tag --list --format='%(contents:subject)' v1.4)" = "The fourth"
test "$(git rev-parse develop^2)" = "$(git rev-parse main)"
test "$(git log -1 --format=%s develop)" = "Merge tag 'v1.4' into develop"
test -z "$(git branch --list release/1.4)"
}

# ---- the branches marked fully merged or stale, and their review ----
part_review_branches() {
begin review-branches
history_repo
open_repo
# done is fully merged into main at another tip; old has a commit main lacks, made in 2020, and
# is stale; fresh has one made now. The sidebar marks the first two. Branch › Review Branches…
# lists them, done picked; picking old warns of the commits it loses and makes the button no
# default one; nothing picked dims it. Both are deleted, and a second review lists none.
git branch -q done HEAD~3
git checkout -q -b old HEAD~5
GIT_COMMITTER_DATE="2020-01-01T12:00:00" GIT_AUTHOR_DATE="2020-01-01T12:00:00" \
    git commit -q --allow-empty -m "Old"
git checkout -q -b fresh main
git commit -q --allow-empty -m "Fresh"
git checkout -q main
cat > "$tmp/script" <<SCRIPT
wait sidebar.refs/heads/main.current
sidebarwidth 320
expect sidebar.refs/heads/done.merged Fully merged
gone sidebar.refs/heads/done.stale
expect sidebar.refs/heads/old.stale Stale
gone sidebar.refs/heads/old.merged
wait sidebar.refs/heads/fresh
gone sidebar.refs/heads/fresh.merged
gone sidebar.refs/heads/fresh.stale
gone sidebar.refs/heads/main.merged
$(light_and_dark $out/32a-marks-light $out/32a-marks-dark)
menubartitle menubar.branch.review.open Review Branches…
menubar menubar.branch.review.open
expect dialog.title Review Branches
wait review.branch:done
wait review.branch:old
gone review.branch:fresh
gone review.branch:main
state review.branch:done on
state review.branch:old off
expect review.merged:done Fully merged
expect review.stale:old Stale
expect review.lastCommit:old Last commit
gone dialog.warning
is dialog.submit Delete 1 Branch
snapshot $out/32b-review
click review.branch:old
state review.branch:old on
expect dialog.warning old is not fully merged into main
is dialog.submit Delete 2 Branches
$(light_and_dark $out/32c-review-unmerged-light $out/32c-review-unmerged-dark)
click review.branch:done
click review.branch:old
state review.branch:done off
state review.branch:old off
disabled dialog.submit
click review.branch:done
click review.branch:old
is dialog.submit Delete 2 Branches
click dialog.submit
gone dialog.title
gone sidebar.refs/heads/done
gone sidebar.refs/heads/old
wait sidebar.refs/heads/fresh
menubar menubar.branch.review.open
expect dialog.title Review Branches
expect review.empty No branch is fully merged into main, and none is stale.
disabled dialog.submit
snapshot $out/32d-review-empty
click dialog.cancel
gone dialog.title
quit
SCRIPT
session
test "$(git branch --format='%(refname:short)' | tr '\n' ' ')" = "fresh main "
}

# ---- worktrees ----
part_worktrees() {
begin worktrees
numbers_repo
open_repo
# A linked worktree made with git, on a branch of its own with a file of its own: the sidebar's
# group lists the worktrees, the one open marked, a double click switches to one and its menu back,
# its menu offers neither the switch nor the removal while it is open, and the group's button adds
# another on a branch the dialog offers, which its menu then removes.
git branch -q review
git branch -q spare
git worktree add -q "$tmp/review" review
echo reviewed > "$tmp/review/review.txt"
# The dialog's Local Path starts at the default folder of the part's own home, which it keeps.
spare="$tmp/home/Documents/GitDesk/spare-tree"
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
expect sidebar.worktrees Worktrees
wait sidebar.worktrees.new
help sidebar.worktrees.new New Worktree
wait sidebar.worktree:$tmp/repo.current
wait sidebar.worktree:$tmp/review
gone sidebar.worktree:$tmp/review.current
# The group closes and opens by its header's disclosure control; its button stays in the header.
disclose sidebar.worktrees
gone sidebar.worktree:$tmp/review
wait sidebar.worktrees.new
snapshot $out/9c-worktrees-closed
disclose sidebar.worktrees
wait sidebar.worktree:$tmp/review
help sidebar.worktree:$tmp/review $tmp/review
# A row shows what its worktree has checked out while the sidebar has room for it.
sidebarwidth 280
expect sidebar.worktree:$tmp/repo.checkedOut main
expect sidebar.worktree:$tmp/review.checkedOut review
gone sidebar.worktree:$tmp/review.locked
gone sidebar.worktree:$tmp/review.missing
sidebarwidth 200
# A click selects no worktree: the area shown stays selected.
click sidebar.worktree:$tmp/review
rowunselected sidebar.worktree:$tmp/review
rowselected sidebar.changes
gone sidebar.worktree:$tmp/review.current
# The menu of the worktree open offers neither switching to it nor removing it.
rightclick sidebar.worktree:$tmp/repo
item menu.showInFinder
menu 1
closemenu
# A double click switches to a worktree.
doubleclick sidebar.worktree:$tmp/review
wait sidebar.worktree:$tmp/review.current
gone sidebar.worktree:$tmp/repo.current
wait sidebar.refs/heads/review.current
expect changes.branchLabel Branch: review
rows changes.files 1
wait file:review.txt
snapshot $out/9a-worktree
rightclick sidebar.worktree:$tmp/review
item menu.showInFinder
menu 1
closemenu
click sidebar.worktrees.new
expect dialog.title Add Worktree
options field:branch 1
type field:name spare-tree
expect field:path $tmp/home/Documents/GitDesk
choose field:branch spare
expect field:branch spare
wait dialog.submit
snapshot $out/9b-add-worktree
click dialog.submit
gone dialog.title
run test "\$(git -C $spare branch --show-current)" = spare
wait sidebar.worktree:$spare
rightclick sidebar.worktree:$spare
item menu.switchWorktree Switch to Worktree
item menu.removeWorktree Remove
item menu.showInFinder
menu 4
pick menu.removeWorktree
expect dialog.title Remove Worktree
snapshot $out/9c-remove-worktree
click dialog.submit
gone dialog.title
gone sidebar.worktree:$spare
# Switch to Worktree, first in the menu of a worktree not open, goes back.
rightclick sidebar.worktree:$tmp/repo
item menu.switchWorktree Switch to Worktree
item menu.showInFinder
menu 3
pick menu.switchWorktree
wait sidebar.worktree:$tmp/repo.current
gone sidebar.worktree:$tmp/review.current
wait sidebar.refs/heads/main.current
expect changes.branchLabel Branch: main
rows changes.files 1
wait file:new.txt
quit
SCRIPT
session
test ! -e "$spare"
test "$(git worktree list --porcelain | grep -c '^worktree ')" = 2
git worktree remove --force "$tmp/review"
git branch -q -D review spare
}

# ---- submodules ----
part_submodules() {
begin submodules
numbers_repo
# Two submodules of one repository, added with git: libs/core cloned and moved to another commit
# than the one recorded, vendor/ui recorded and not initialized. The sidebar's group lists them
# with their commits and where each stands.
git init -q -b main "$tmp/core"
git -C "$tmp/core" commit -q --allow-empty -m "Core one"
one="$(git -C "$tmp/core" rev-parse --short=7 HEAD)"
git -C "$tmp/core" commit -q --allow-empty -m "Core two"
two="$(git -C "$tmp/core" rev-parse --short=7 HEAD)"
git -c protocol.file.allow=always submodule add -q "$tmp/core" libs/core
git -c protocol.file.allow=always submodule add -q "$tmp/core" vendor/ui
git commit -q -m "Add submodules"
git -C libs/core switch -q --detach "$one"
git submodule deinit -q -f vendor/ui
# The app's git clones from a folder, as Update does.
git config --global protocol.file.allow always
open_repo
cat > "$tmp/script" <<SCRIPT
expect sidebar.submodules Submodules
wait sidebar.submodule:libs/core
wait sidebar.submodule:vendor/ui
help sidebar.submodule:libs/core $tmp/repo/libs/core
sidebarwidth 280
expect sidebar.submodule:libs/core.commit $one
expect sidebar.submodule:libs/core.newCommits New commits
expect sidebar.submodule:vendor/ui.commit $two
expect sidebar.submodule:vendor/ui.notInitialized Not initialized
$(light_and_dark $out/9d-submodules-light $out/9d-submodules-dark)
sidebarwidth 200
# A click selects no submodule: the area shown stays selected.
click sidebar.submodule:libs/core
rowunselected sidebar.submodule:libs/core
rowselected sidebar.changes
# The group closes and opens by its header's disclosure control.
disclose sidebar.submodules
gone sidebar.submodule:libs/core
disclose sidebar.submodules
wait sidebar.submodule:libs/core
# The menu of one not initialized offers no window; Update clones it at the commit recorded.
rightclick sidebar.submodule:vendor/ui
item menu.updateSubmodule Update
item menu.removeSubmodule Remove…
gone menu.openSubmodule
menu 3
pick menu.updateSubmodule
gone sidebar.submodule:vendor/ui.notInitialized
expect sidebar.submodule:vendor/ui.commit $two
# The menu of one initialized opens it too; a double click opens it in a window of its own.
rightclick sidebar.submodule:libs/core
item menu.openSubmodule Open in New Window
item menu.updateSubmodule Update
menu 5
snapshot $out/9e-submodule-menu
closemenu
doubleclick sidebar.submodule:libs/core
expect toolbar.repository core
quit
SCRIPT
session
test -e vendor/ui/.git
}

# ---- a submodule added and removed ----
part_submodule_changes() {
begin submodule-changes
numbers_repo
# One submodule, libs/core, and a repository to add as a second.
git init -q -b main "$tmp/core"
git -C "$tmp/core" commit -q --allow-empty -m "Core one"
git -c protocol.file.allow=always submodule add -q "$tmp/core" libs/core
git commit -q -m "Add core"
git config --global protocol.file.allow always
open_repo
cat > "$tmp/script" <<SCRIPT
wait sidebar.submodule:libs/core
help sidebar.submodules.new Add Submodule…
# The group's button asks for the URL and the path, a path where no submodule is.
click sidebar.submodules.new
expect dialog.title Add Submodule
type field:url $tmp/core
type field:path libs/core
expect field:path.error A submodule is there already
type field:path vendor/core
wait dialog.submit
snapshot $out/9f-add-submodule
click dialog.submit
gone dialog.title
wait sidebar.submodule:vendor/core
run test -e $tmp/repo/vendor/core/.git
# Remove… of its menu asks first.
rightclick sidebar.submodule:vendor/core
item menu.removeSubmodule Remove…
menu 5
pick menu.removeSubmodule
expect dialog.title Remove Submodule
snapshot $out/9g-remove-submodule
click dialog.submit
gone dialog.title
gone sidebar.submodule:vendor/core
wait sidebar.submodule:libs/core
quit
SCRIPT
session
test ! -e vendor/core/.git
git diff --cached --quiet -- vendor/core
}

# ---- the issues ----
part_issues() {
begin issues
numbers_repo
# Issues written by `git issue`: two milestones; in the first a parent in progress with a
# description of a paragraph, a heading and a list, a comment and three sub-issues, one closed and
# one blocked by another; in the second an issue of its own. The newest is listed first.
git issue milestone create "1 Reading" > /dev/null
git issue milestone create "2 Writing" > /dev/null
created() { sed -n 's/^Created issue //p'; }
parent="$(git issue create -l todo -l core --milestone-id "1 Reading" --workflow in-progress \
    -m "The area Issues reads what the repository keeps." -m "## Done when" \
    -m "- the list shows every issue
- the detail shows the one selected" \
    "Read the issues" | created)"
git issue comment "$parent" -m "The list comes first." > /dev/null
sidebar="$(git issue create -l todo --parent "$parent" "Draw the sidebar's milestones" | created)"
list="$(git issue create -l todo --parent "$parent" "Draw the list" | created)"
detail="$(git issue create -l todo -l core --parent "$parent" --blocked-by "$list" "Draw the detail" | created)"
git issue close "$sidebar" > /dev/null
writing="$(git issue create -l gap --milestone-id "2 Writing" "Write an issue from the app" | created)"
# A milestone's row is named by its whole id.
milestone_id() { git issue milestone show "$1" --json | sed -n '1,3s/^  "id": "\(.*\)",$/\1/p'; }
reading_id="$(milestone_id "1 Reading")"
writing_id="$(milestone_id "2 Writing")"
test -n "$reading_id" && test -n "$writing_id"
open_repo
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
# The row Issues counts the open issues; the group Milestones lists the open milestones, each with
# how many of its issues are done.
help sidebar.issues Show the issues the repository keeps
is sidebar.issues.badge 4
expect sidebar.milestones Milestones
is sidebar.milestone:$reading_id.badge 1/3
is sidebar.milestone:$writing_id.badge 0/1
select sidebar.issues
rowselected sidebar.issues
is issues.title Issues
expect issues.count 4 open issues
segment issues.state Open
is issues.label All Labels
options issues.label 4
expect issue.placeholder No issue selected
# A parent starts closed, with how many of its sub-issues are done; its triangle opens it.
rows issues.list 2
is issue:$parent.progress 1/3
gone issue:$list
disclose issue:$parent
rows issues.list 4
wait issue:$list
gone issue:$sidebar
# A sub-issue blocked by an open one is marked; its detail names the issue that blocks it as a
# link, which selects it.
expect issue:$detail.blocked Blocked
expect issue:$detail.label:core core
select issue:$detail
rowselected issue:$detail
expect issue.title Draw the detail
expect issue.state Open
expect issue.workflow backlog
expect issue.author Ada Lovelace
expect issue.parent:$parent Read the issues
expect issue.blockedBy:$list Draw the list
$(light_and_dark $out/issues-1-selected $out/issues-1-selected-dark)
click issue.blockedBy:$list
rowselected issue:$list
expect issue.title Draw the list
expect issue.blocks:$detail Draw the detail
# The parent: its fields, its description, read as it was written, the heading's marks gone and
# the list's items after their bullets, and its comment.
click issue.parent:$parent
rowselected issue:$parent
expect issue.title Read the issues
expect issue.workflow in-progress
expect issue.milestone 1 Reading
expect issue.label:todo todo
expect issue.description The area Issues reads what the repository keeps.
richstyle issue.description paragraph,plain The area Issues
richstyle issue.description heading2,boldfont Done when
richstyle issue.description item,bullet,depth1 the list shows every issue
richstyle issue.description item,bullet,depth1 the detail shows the one selected
textline issue.description 2 Done when
expect issue.comment:0.author Ada Lovelace
expect issue.comment:0.text The list comes first.
$(light_and_dark $out/issues-2-parent-open $out/issues-2-parent-open-dark)
disclose issue:$parent
rows issues.list 2
snapshot $out/issues-3-parent-closed
disclose issue:$parent
rows issues.list 4
# The label's menu: the issues with a label alone, then every label.
choose issues.label gap
rows issues.list 1
wait issue:$writing
choose issues.label All Labels
is issues.label All Labels
# The parent stays open.
rows issues.list 4
# A milestone shows its issues alone, its row selected in place of the area's.
select sidebar.milestone:$writing_id
rowselected sidebar.milestone:$writing_id
rowunselected sidebar.issues
is issues.title 2 Writing
rows issues.list 1
snapshot $out/issues-4-milestone
select sidebar.issues
is issues.title Issues
rows issues.list 4
# Closed: the issues that are done, a sub-issue whose parent is open at the top.
choose issues.state Closed
segment issues.state Closed
rows issues.list 1
wait issue:$sidebar
expect issues.count 1 closed issue
snapshot $out/issues-5-closed
choose issues.state Open
rows issues.list 4
# A search that matches nothing says so; Escape clears it.
type issues.search nothing holds this
rows issues.list 0
expect issues.empty No issue matches the filter
snapshot $out/issues-6-search-none
type issues.search detail
rows issues.list 1
wait issue:$detail
click issues.search
key escape
rows issues.list 4
# View › Issues by its key, beside Changes, History and Stashed Changes.
menubar menubar.area.select.changes
rows changes.files 1
menubarkey menubar.area.select.issues cmd+3
key cmd+3
is issues.title Issues
quit
SCRIPT
session
# The issues written from the app. New Issue in the toolbar: the sheet, empty, its title refused
# while it is empty, then filled with a label it has and a new one, a milestone, a parent and a
# blocker.
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
gone toolbar.newIssue
select sidebar.issues
rows issues.list 2
# Sync Issues is withheld while the repository has no remote, and says why; no line of what is
# not pushed stands under the list.
disabled toolbar.syncIssues
help toolbar.syncIssues The repository has no remote
gone issues.notPushed
click toolbar.newIssue
expect dialog.title New Issue
is dialog.submit Create Issue
disabled dialog.submit
is field:labels None
is field:milestone None
is field:parent None
is field:blockedBy None
$(light_and_dark $out/issues-8-new-empty $out/issues-8-new-empty-dark)
type field:title x
type field:title
expect field:title.error Required
disabled dialog.submit
$(light_and_dark $out/issues-9-new-error $out/issues-9-new-error-dark)
type field:title Write the sheet
gone field:title.error
type field:description It holds a title and the fields.
options field:labels 3
choose field:labels core
is field:labels core
type field:newLabels sheet
choose field:milestone 2 Writing
is field:milestone 2 Writing
# Parent and Blocked by are found by typing: the popover's search field takes the focus, and its
# list holds None and the issues that can be the parent, then those that match what is typed, the
# closest first, or says that none does.
click field:parent
focused field:parent.search
rows field:parent.matches 5
wait field:parent.match.none.checked
type field:parent.search dra
rows field:parent.matches 2
wait field:parent.match:$detail
wait field:parent.match:$list
$(light_and_dark $out/issue-pick-1-sheet-parent $out/issue-pick-1-sheet-parent-dark)
type field:parent.search zzz
rows field:parent.matches 0
expect field:parent.empty No issue matches
$(light_and_dark $out/issue-pick-2-sheet-none $out/issue-pick-2-sheet-none-dark)
# Characters apart in their order; Return picks the closest, and closes the popover.
type field:parent.search rdiss
rows field:parent.matches 1
key return
gone field:parent.search
is field:parent Read the issues
# A blocker picked is checked, and the popover stays open for another; Escape closes it, not the
# sheet.
click field:blockedBy
focused field:blockedBy.search
type field:blockedBy.search list
rows field:blockedBy.matches 1
click field:blockedBy.match:$list
wait field:blockedBy.match:$list.checked
is field:blockedBy Draw the list
$(light_and_dark $out/issue-pick-3-sheet-blocker $out/issue-pick-3-sheet-blocker-dark)
key escape
gone field:blockedBy.search
expect dialog.title New Issue
$(light_and_dark $out/issues-10-new-filled $out/issues-10-new-filled-dark)
click dialog.submit
gone dialog.title
# The issue made is selected, as the sheet filled it.
expect issue.title Write the sheet
expect issue.label:core core
expect issue.label:sheet sheet
expect issue.milestone 2 Writing
expect issue.parent:$parent Read the issues
expect issue.blockedBy:$list Draw the list
# The title edited in place: refused while empty, cancelled, and saved.
click issue.title.edit
focused issue.title.field
is issue.title.field Write the sheet
type issue.title.field
expect issue.title.error Required
disabled issue.title.save
type issue.title.field Something else
click issue.title.cancel
gone issue.title.field
expect issue.title Write the sheet
click issue.title.edit
type issue.title.field Write the New Issue sheet
$(light_and_dark $out/issues-11-title-edited $out/issues-11-title-edited-dark)
click issue.title.save
gone issue.title.field
expect issue.title Write the New Issue sheet
holds git -C $tmp/repo issue ls -f oneline | grep -q "Write the New Issue sheet"
# The description edited in place, and saved.
click issue.description.edit
is issue.description.field It holds a title and the fields.
type issue.description.field It holds a title, a description and the fields.\nEach is picked from a menu.
$(light_and_dark $out/issues-12-description-edited $out/issues-12-description-edited-dark)
click issue.description.save
gone issue.description.field
expect issue.description Each is picked from a menu.
# The fields picked in the detail, each written as it is picked: a label, the milestone and a
# blocker; the menu of the labels open, those of the issue checked.
popupmenu issue.labels.pick
checked issue.labels.pick:core
checked issue.labels.pick:sheet
snapshot $out/issues-13-picker
closemenu
choose issue.labels.pick todo
expect issue.label:todo todo
choose issue.milestone.pick 1 Reading
expect issue.milestone 1 Reading
# The parent and the blockers are found by typing, as in the sheet: the parent's picker checks the
# one it has, and Escape closes it; a blocker picked is written, and its picker stays open.
click issue.parent.pick
focused issue.parent.search
rows issue.parent.matches 5
wait issue.parent.match:$parent.checked
key escape
gone issue.parent.search
click issue.blockedBy.pick
focused issue.blockedBy.search
type issue.blockedBy.search detail
rows issue.blockedBy.matches 1
click issue.blockedBy.match:$detail
expect issue.blockedBy:$detail Draw the detail
wait issue.blockedBy.match:$detail.checked
focused issue.blockedBy.search
$(light_and_dark $out/issue-pick-4-detail-blocker $out/issue-pick-4-detail-blocker-dark)
closepicker
gone issue.blockedBy.search
# A comment: the field, Comment, and the field empty again once it is written.
disabled issue.comment
type issue.comment.field The sheet is drawn.
$(light_and_dark $out/issues-14-comment $out/issues-14-comment-dark)
click issue.comment
expect issue.comment:0.text The sheet is drawn.
is issue.comment.field
# Close Issue, then Reopen Issue.
click issue.close
expect issue.state Closed
wait issue.reopen
holds git -C $tmp/repo issue ls -s closed -f oneline | grep -q "Write the New Issue sheet"
$(light_and_dark $out/issues-15-closed $out/issues-15-closed-dark)
click issue.reopen
expect issue.state Open
wait issue.close
holds git -C $tmp/repo issue ls -f oneline | grep -q "Write the New Issue sheet"
# A parent with an open sub-issue can't be closed: Close Issue says why.
click issue.parent:$parent
expect issue.title Read the issues
disabled issue.close
help issue.close A sub-issue is open
$(light_and_dark $out/issues-16-close-disabled $out/issues-16-close-disabled-dark)
# A description another changed while it was edited: the save fails, the detail says so over the
# field, which keeps the text typed, and a save then writes it over.
select issue:$writing
rowselected issue:$writing
click issue.description.edit
type issue.description.field Written in the app.
run git -C $tmp/repo issue edit $writing --description "Written from outside." > /dev/null
click issue.description.save
expect dialog.title Couldn't Change the Issue
click dialog.submit
gone dialog.title
expect issue.description.changed The description changed since you began editing it.
expect issue.description Written from outside.
is issue.description.field Written in the app.
$(light_and_dark $out/issues-17-description-changed $out/issues-17-description-changed-dark)
click issue.description.save
gone issue.description.field
expect issue.description Written in the app.
# New Issue… of the menu bar opens the sheet too; Cancel closes it.
menubar menubar.issue.new.open
expect dialog.title New Issue
click dialog.cancel
gone dialog.title
idle
quit
SCRIPT
session
# What the app wrote, as git-native-issuez reads it.
new="$(git issue ls -f oneline | sed -n 's/^\([^ ]*\) .*Write the New Issue sheet$/\1/p')"
test -n "$new"
written="$(git issue show "$new" --raw --color never)"
for said in "Labels:.*core" "Labels:.*sheet" "Labels:.*todo" "Milestone: *1 Reading" "Parent: *$parent" \
    "$list" "$detail" "Each is picked from a menu." "The sheet is drawn."; do
    grep -q "$said" <<< "$written" || { echo "issue $new lacks $said:"; echo "$written"; exit 1; }
done
git issue show "$writing" --raw --color never | grep -q "Written in the app."
# A remote that has none of the issues: the line under the list says how many are not pushed, and
# Sync Issues pushes them, which a second clone reads back.
git init -q --bare "$tmp/remote.git"
git remote add origin "$tmp/remote.git"
git push -q -u origin main
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
select sidebar.issues
expect issues.notPushed issues not pushed
gone issues.unmerged
wait toolbar.syncIssues
help toolbar.syncIssues Merge the issues of the remote, and push yours to it
$(light_and_dark $out/issues-18-not-pushed $out/issues-18-not-pushed-dark)
click toolbar.syncIssues
gone issues.notPushed
wait toolbar.syncIssues
idle
$(light_and_dark $out/issues-19-synced $out/issues-19-synced-dark)
quit
SCRIPT
session
git clone -q "$tmp/remote.git" "$tmp/other"
git -C "$tmp/other" issue sync origin > /dev/null
git -C "$tmp/other" issue ls -f oneline | grep -q "Write the New Issue sheet"
git -C "$tmp/other" issue show "$writing" --raw --color never | grep -q "Written in the app."
# The same title changed here and in the other clone, which pushed first: the sync can't merge it
# by itself, and the line under the list says so.
git -C "$tmp/other" issue edit "$writing" -t "Write it from the other clone" > /dev/null
git -C "$tmp/other" issue sync origin > /dev/null
git issue edit "$writing" -t "Write it from here" > /dev/null
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
select sidebar.issues
expect issues.notPushed issue not pushed
menubar menubar.issues.sync
expect issues.unmerged 1 issue could not be merged by itself: resolve it with git issue
$(light_and_dark $out/issues-20-unmerged $out/issues-20-unmerged-dark)
quit
SCRIPT
session
git remote remove origin
# A repository with no issues: no count, no milestones, an empty list, and "No issues yet".
for ref in $(git for-each-ref --format='%(refname)' refs/issues refs/milestones); do git update-ref -d "$ref"; done
test -z "$(git for-each-ref refs/issues refs/milestones)"
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
select sidebar.issues
is issues.title Issues
expect issue.placeholder No issues yet
rows issues.list 0
gone sidebar.issues.badge
gone sidebar.milestones
is issue.new New Issue…
$(light_and_dark $out/issues-7-none $out/issues-7-none-dark)
click issue.new
expect dialog.title New Issue
click dialog.cancel
gone dialog.title
quit
SCRIPT
session
}

# ---- the Issues and the milestones hidden by View ----
part_hidden_issues() {
begin hidden-issues
numbers_repo
git issue milestone create "1 Reading" > /dev/null
git issue create --milestone-id "1 Reading" "Read the issues" > /dev/null
reading_id="$(git issue milestone show "1 Reading" --json | sed -n '1,3s/^  "id": "\(.*\)",$/\1/p')"
test -n "$reading_id"
open_repo
# View's items of the sidebar's parts are checked while each is shown. Show Issues in Sidebar,
# chosen over a milestone's issues, takes the row Issues, its count and the milestones out of the
# sidebar, and the window shows the Changes; View › Issues and Show Milestones in Sidebar are
# dimmed, and the setting is kept across a launch.
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
is sidebar.issues.badge 1
select sidebar.milestone:$reading_id
is issues.title 1 Reading
menubarmenu View
item menubar.sidebar.issues.toggle Show Issues in Sidebar
item menubar.sidebar.milestones.toggle Show Milestones in Sidebar
item menubar.sidebar.reflog.toggle Show Reflog in Sidebar
checked menubar.sidebar.issues.toggle
checked menubar.sidebar.milestones.toggle
checked menubar.sidebar.reflog.toggle
snapshot $out/hidden-issues-1-view-menu
closemenu
menubar menubar.sidebar.issues.toggle
gone sidebar.issues
gone sidebar.milestones
rows changes.files 1
holds grep -Eq '"showIssues": ?false' $tmp/state/state.json
menubardisabled menubar.area.select.issues
menubardisabled menubar.sidebar.milestones.toggle
menubarmenu View
unchecked menubar.sidebar.issues.toggle
checked menubar.sidebar.milestones.toggle
snapshot $out/hidden-issues-2-view-menu
closemenu
$(light_and_dark $out/hidden-issues-3-sidebar-light $out/hidden-issues-3-sidebar-dark)
quit
SCRIPT
session
# Launched again, they stay hidden; shown again, the row and its milestones are back. The
# milestones hidden alone leave the row Issues.
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
gone sidebar.issues
gone sidebar.milestones
menubar menubar.sidebar.issues.toggle
wait sidebar.issues
is sidebar.issues.badge 1
wait sidebar.milestone:$reading_id
holds grep -Eq '"showIssues": ?true' $tmp/state/state.json
menubar menubar.sidebar.milestones.toggle
gone sidebar.milestones
wait sidebar.issues
holds grep -Eq '"showMilestones": ?false' $tmp/state/state.json
menubarmenu View
checked menubar.sidebar.issues.toggle
unchecked menubar.sidebar.milestones.toggle
closemenu
snapshot $out/hidden-issues-4-milestones-hidden
menubar menubar.sidebar.milestones.toggle
wait sidebar.milestone:$reading_id
quit
SCRIPT
session
}

# ---- the issues as a board ----
part_issue_board() {
begin issue-board
numbers_repo
# An issue in each of git-native-issuez's workflow states but review, one in a state only it names,
# a parent assigned to Ada with a sub-issue, one blocked, and one closed.
created() { sed -n 's/^Created issue //p'; }
parent="$(git issue create -l core -a ada@example.com --workflow in-progress "Read the issues" | created)"
board="$(git issue create -l todo --parent "$parent" "Draw the board" | created)"
cards="$(git issue create --workflow ready --blocked-by "$board" "Draw the cards" | created)"
# A state git's config names no more: only the issue names it.
git config issue.workflowStates "backlog,ready,in-progress,review,waiting"
waiting="$(git issue create --workflow waiting "Wait for the forge" | created)"
git config --unset issue.workflowStates
test -n "$waiting"
old="$(git issue create "Read the old issues" | created)"
git issue close "$old" > /dev/null
# How many cards a column of a workflow state has, as `git issue ls` lists its open issues.
in_state() { git issue ls --workflow "$1" -f oneline | wc -l | tr -d ' '; }
test "$(in_state backlog)" = 1 && test "$(in_state in-progress)" = 1 && test "$(in_state review)" = 0
open_repo
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
gone issues.layout
select sidebar.issues
rows issues.list 3
segment issues.layout List
gone issues.board
# The toolbar's Board: a column per workflow state, the one only an issue names, then done work.
choose issues.layout Board
segment issues.layout Board
wait issues.board
gone issues.list
is column:backlog.count $(in_state backlog)
is column:ready.count $(in_state ready)
is column:in-progress.count $(in_state in-progress)
is column:review.count $(in_state review)
is column:waiting.count 1
is column:Done.count 0
expect column:review.empty No issues
expect column:Done.empty Done work is hidden
expect issues.count 4 open issues
# A card: its title, its marks and how many of its sub-issues are done, as a row has them.
expect card:$board.title Draw the board
expect card:$board.label:todo todo
expect card:$cards.blocked Blocked
expect card:$parent.label:core core
is card:$parent.progress 0/1
expect card:$parent.assignees @ada
label card:$board Draw the board
gone issue.title
$(light_and_dark $out/issue-board-1-few $out/issue-board-1-few-dark)
# A card clicked is selected, its detail beside the board.
click card:$board
axselected card:$board
expect issue.title Draw the board
$(light_and_dark $out/issue-board-2-selected $out/issue-board-2-selected-dark)
# The arrow keys: to the next column with cards, and back.
key right
axselected card:$cards
axunselected card:$board
expect issue.title Draw the cards
key left
axselected card:$board
expect issue.title Draw the board
# Past review, which has no card, to the column only an issue names, which the board scrolls to.
key right
key right
axselected card:$parent
key right
axselected card:$waiting
expect issue.title Wait for the forge
$(light_and_dark $out/issue-board-3-scrolled $out/issue-board-3-scrolled-dark)
key left
axselected card:$parent
key left
key left
axselected card:$board
# The search, a label and Closed pick the cards as they pick the rows.
type issues.search cards
wait card:$cards
gone card:$board
is column:backlog.count 0
expect column:backlog.empty No issues
click issues.search
key escape
wait card:$board
choose issues.label core
wait card:$parent
gone card:$board
choose issues.label All Labels
wait card:$board
choose issues.state Closed
wait card:$old
is column:Done.count 1
expect column:backlog.empty Open work is hidden
snapshot $out/issue-board-4-closed
choose issues.state Open
wait card:$board
# View's items: the layout shown checked; Show as List goes back to the list, Show as Board to the
# board.
menubarmenu View
checked menubar.issues.layout.board
unchecked menubar.issues.layout.list
snapshot $out/issue-board-5-view-menu
closemenu
menubar menubar.issues.layout.list
segment issues.layout List
wait issues.list
gone issues.board
# The issue selected on the board is selected in the list, its parent opened.
rows issues.list 4
rowselected issue:$board
menubar menubar.issues.layout.board
segment issues.layout Board
wait card:$board
# A narrow window: the sidebar gives way, the board keeps a column beside the detail.
width 800
wait card:$board
$(light_and_dark $out/issue-board-6-narrow $out/issue-board-6-narrow-dark)
quit
SCRIPT
session
# A card moved: dragged within its column, to another, to done work, which closes it, and back,
# which opens it again, each against the order of `git issue ls --sort rank`; a drop where it can't
# land shows no line and moves nothing. Then Move to from a card's menu, and Move Up by its key.
second="$(git issue create "Sketch the columns" | created)"
order="git issue ls --sort rank -f oneline"
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
width 1400
select sidebar.issues
choose issues.layout Board
wait card:$second
is column:backlog.count 2
holds test "\$($order --workflow backlog | cut -d' ' -f1 | xargs)" = "$board $second"
# Its own place, a column only an issue names, and done work for a parent whose sub-issue is open
# take no drop, and show no line.
nocarddrop card:$second column:backlog 1
nocarddrop card:$second column:backlog 2
nocarddrop card:$second column:waiting 0
nocarddrop card:$parent column:Done 0
gone column:Done.drop
gone column:backlog.drop
# A drag held over the first gap of its column shows the line there.
cardover card:$second column:backlog 0
wait column:backlog.drop
$(light_and_dark $out/issue-board-9-drag $out/issue-board-9-drag-dark)
dragend
gone column:backlog.drop
carddrop card:$second column:backlog 0
holds test "\$($order --workflow backlog | cut -d' ' -f1 | xargs)" = "$second $board"
carddrop card:$second column:review 0
is column:review.count 1
holds test "\$($order --workflow review | cut -d' ' -f1 | xargs)" = "$second"
holds test "\$($order --workflow in-progress | cut -d' ' -f1 | xargs)" = "$parent"
# To done work: the issue closes, and the filter of the open issues hides it.
carddrop card:$second column:Done 0
gone card:$second
holds sh -c "git issue ls -s closed -f oneline | grep -q '^$second '"
choose issues.state Closed
wait card:$second
# Back to a workflow state: it opens again, last there.
carddrop card:$second column:backlog 0
gone card:$second
holds test "\$($order --workflow backlog | cut -d' ' -f1 | xargs)" = "$board $second"
choose issues.state Open
wait card:$second
# A card's menu: Move to, its column checked; Move Up and Move Down within it.
rightclick card:$cards
item issue.move.to
checked issue.move.to.ready
unchecked issue.move.to.backlog
# Alone in its column, it has no Move Up or Move Down.
menu 1
snapshot $out/issue-board-10-card-menu
pick issue.move.to.backlog
holds test "\$($order --workflow backlog | cut -d' ' -f1 | xargs)" = "$board $second $cards"
is column:ready.count 0
# The menu Issue, for the card selected: Move Up by its key.
click card:$cards
axselected card:$cards
menubarkey menubar.issue.move.up alt+cmd+up
menubarkey menubar.issue.move.down alt+cmd+down
menubardisabled menubar.issue.move.down
key alt+cmd+up
holds test "\$($order --workflow backlog | cut -d' ' -f1 | xargs)" = "$board $cards $second"
axselected card:$cards
menubarmenu Issue
item menubar.issue.move.to
item menubar.issue.move.up Move Up
snapshot $out/issue-board-11-issue-menu
closemenu
menubar menubar.issue.move.down
holds test "\$($order --workflow backlog | cut -d' ' -f1 | xargs)" = "$board $second $cards"
quit
SCRIPT
session
# Many cards: more than a column shows, and more columns than the window has room for.
for i in $(seq 1 14); do git issue create "Card $i of the backlog" > /dev/null; done
git config issue.workflowStates "backlog,ready,in-progress,review,testing,staging"
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
select sidebar.issues
choose issues.layout Board
wait card:$board
is column:backlog.count $(in_state backlog)
is column:testing.count 0
wait column:staging
taller column:backlog.cards
wider issues.board.columns
$(light_and_dark $out/issue-board-7-many $out/issue-board-7-many-dark)
click card:$board
axselected card:$board
expect issue.title Draw the board
$(light_and_dark $out/issue-board-8-many-selected $out/issue-board-8-many-selected-dark)
quit
SCRIPT
session
}

# ---- the workflow state of the issue the list has selected ----
part_issue_workflow() {
begin issue-workflow
numbers_repo
# A parent with an open sub-issue, in backlog: done work takes it not.
created() { sed -n 's/^Created issue //p'; }
parent="$(git issue create "Read the issues" | created)"
git issue create --parent "$parent" "Draw the list" > /dev/null
in_state() { git issue ls --workflow "$1" -f oneline | grep -q "^$parent "; }
in_state backlog
open_repo
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
select sidebar.issues
segment issues.layout List
wait issue:$parent
select issue:$parent
rowselected issue:$parent
expect issue.title Read the issues
expect issue.workflow backlog
$(light_and_dark $out/issue-workflow-1-header $out/issue-workflow-1-header-dark)
# The header's pop-up: the state it is in checked, done work dimmed.
popupmenu issue.workflow.pick
checked issue.workflow.pick:backlog
unchecked issue.workflow.pick:in-progress
snapshot $out/issue-workflow-2-open
closemenu
appearance dark
popupmenu issue.workflow.pick
snapshot $out/issue-workflow-2-open-dark
closemenu
appearance light
choose issue.workflow.pick in-progress
expect issue.workflow in-progress
holds sh -c "git issue ls --workflow in-progress -f oneline | grep -q '^$parent '"
# Issue › Move to, for the issue the list has selected: its state checked, another picked.
menubarmenu Issue
item menubar.issue.move.to
checked menubar.issue.move.to.in-progress
pick menubar.issue.move.to.review
expect issue.workflow review
holds sh -c "git issue ls --workflow review -f oneline | grep -q '^$parent '"
quit
SCRIPT
session
}

# ---- the board's columns edited ----
part_issue_columns() {
begin issue-columns
numbers_repo
# An issue in ready and one in review, of git-native-issuez's workflow states; no .gitissuez.
created() { sed -n 's/^Created issue //p'; }
ready="$(git issue create --workflow ready "Draw the cards" | created)"
review="$(git issue create --workflow review "Review the board" | created)"
test -n "$review" && test ! -e .gitissuez
# The workflow states .gitissuez names, as git-native-issuez reads them.
states="git -C $tmp/repo config -f .gitissuez issue.workflowStates"
open_repo
# The board's button opens the sheet; + adds a row whose name is edited, and Cancel writes nothing.
# A column header's menu and View › Edit Columns… open it too. A state added, refused while its
# name is no workflow state's, one renamed, whose issue moves with it, and a row moved by a drag,
# by ⌥⌘↓ and by its menu's Move Up; Save writes .gitissuez.
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
select sidebar.issues
choose issues.layout Board
wait column:review
label issues.columns.open Edit Columns
help issues.columns.open Edit Columns…
snapshot $out/issue-columns-1-board
click issues.columns.open
expect dialog.title Edit Columns
is dialog.submit Save
rows columns.list 4
is columns.name:0 backlog
is columns.name:1 ready
is columns.name:2 in-progress
is columns.name:3 review
disabled dialog.submit
disabled columns.remove
gone columns.note
gone columns.error
$(light_and_dark $out/issue-columns-2-sheet $out/issue-columns-2-sheet-dark)
click columns.add
rows columns.list 5
is columns.name:4 new-state
rowselected columns.name:4
focused columns.name:4
click dialog.cancel
gone dialog.title
holds test ! -e $tmp/repo/.gitissuez
rightclick column:ready.header
item issues.columns.open Edit Columns
pick issues.columns.open
expect dialog.title Edit Columns
rows columns.list 4
click dialog.cancel
gone dialog.title
menubar menubar.issues.columns.open
expect dialog.title Edit Columns
click columns.add
rows columns.list 5
focused columns.name:4
type columns.name:4 Testing
wait columns.refused:4
expect columns.error Testing is not a workflow state
disabled dialog.submit
$(light_and_dark $out/issue-columns-3-refused $out/issue-columns-3-refused-dark)
type columns.name:4 testing
gone columns.refused:4
gone columns.error
leave columns.name:4
type columns.name:3 in-review
leave columns.name:3
is columns.name:3 in-review
drop columns.name:4 0
is columns.name:0 testing
rowselected columns.name:0
nodrop columns.name:0 1
key alt+cmd+down
is columns.name:1 testing
rowselected columns.name:1
rightclick columns.row:1
item columns.move.down
pick columns.move.up
is columns.name:0 testing
is columns.name:1 backlog
click dialog.submit
gone dialog.title
holds test "\$($states)" = testing,backlog,ready,in-progress,in-review
holds sh -c "git -C $tmp/repo issue ls --workflow in-review -f oneline | grep -q '^$review '"
wait column:in-review
wait column:testing
gone column:review
is column:in-review.count 1
quit
SCRIPT
session
test "$($states)" = testing,backlog,ready,in-progress,in-review
test "$(git issue ls --workflow review -f oneline | wc -l | tr -d ' ')" = 0
# A state removed that an issue is in: the note says so; once saved its column stays, only the
# issue naming it.
cat > "$tmp/script" <<SCRIPT
rows changes.files 2
select sidebar.issues
choose issues.layout Board
wait column:testing
click issues.columns.open
expect dialog.title Edit Columns
rows columns.list 5
click columns.name:2
rowselected columns.name:2
is columns.name:2 ready
click columns.remove
rows columns.list 4
is columns.name:2 in-progress
rowselected columns.name:2
expect columns.note 1 issue is in ready, which Save removes
$(light_and_dark $out/issue-columns-4-note $out/issue-columns-4-note-dark)
# By the keyboard alone: Tab from the list edits the name of the row selected; Return ends the
# edit, the sheet staying open with the name taken; Return again saves.
click columns.name:0
rowselected columns.name:0
unfocused columns.name:0
key tab
focused columns.name:0
type columns.name:0 qa
key return
unfocused columns.name:0
expect dialog.title Edit Columns
is columns.name:0 qa
holds test "\$($states)" = testing,backlog,ready,in-progress,in-review
key return
gone dialog.title
holds test "\$($states)" = qa,backlog,in-progress,in-review
wait column:ready
is column:ready.count 1
wheel issues.board 1200 0
scrolled issues.board.columns x
snapshot $out/issue-columns-5-removed
quit
SCRIPT
session
test "$($states)" = qa,backlog,in-progress,in-review
# Where git's config sets the states, which override .gitissuez, the command is dimmed and says why.
git config issue.workflowStates "backlog,ready,in-progress,review"
cat > "$tmp/script" <<SCRIPT
rows changes.files 2
select sidebar.issues
choose issues.layout Board
wait column:review
disabled issues.columns.open
help issues.columns.open git's config sets issue.workflowStates
menubarhelp menubar.issues.columns.open git's config sets issue.workflowStates
rightclick column:backlog.header
item issues.columns.open Edit Columns
snapshot $out/issue-columns-6-overridden
closemenu
quit
SCRIPT
session
test "$($states)" = qa,backlog,in-progress,in-review
}

# ---- the sidebar's size ----
part_sidebar_size() {
begin sidebar-size
numbers_repo
open_repo
# The sidebar at the sizes people choose in the system's settings, small and large, which the app
# is told as the system tells it, by the default NSTableViewDefaultSizeMode: the rows, their text
# and their icons, GitDesk's own among them, are drawn at that size.
git branch -q review
git worktree add -q "$tmp/review" review
for size in 1:9d-sidebar-small 3:9e-sidebar-large; do
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
wait sidebar.refs/heads/review.symbol
wait sidebar.worktree:$tmp/review
snapshot $out/${size#*:}
quit
SCRIPT
session -NSTableViewDefaultSizeMode "${size%%:*}"
done
git worktree remove --force "$tmp/review"
git branch -q -D review
}

# ---- comparing branches ----
part_compare() {
begin compare
numbers_repo
open_repo
# A branch with two commits main hasn't, and main with one the branch hasn't: the history compares
# them, each tab lists its commits, a commit of the comparison shows its details, the menu of the
# strategies picks one, and the merge button brings the branch in.
git checkout -q -b topic
echo topic > topic.txt
git add topic.txt
git commit -qm "Topic one"
git commit -q --allow-empty -m "Topic two"
topic="$(git rev-parse HEAD)"
git checkout -q main
git commit -q --allow-empty -m "Main only"
alone="$(git rev-parse HEAD)"
git branch -q feature
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
gone sidebar.worktrees
# The button that compares is an item of the toolbar while the History is shown, and in no other
# area; the search field alone heads the history's list.
gone toolbar.compare
snapshot $out/9d-compare-toolbar-changes
# Branch › Compare to Branch, given in the Changes, shows the History and opens the list over it in
# one press, its filter focused; Escape closes the list and leaves the History.
menubar menubar.branch.compare
focused compareList.filter
menu 3
wait toolbar.compare
snapshot $out/9d-compare-list-command
key escape
menu -1
is toolbar.compare Compare
select sidebar.history
wait toolbar.compare
is toolbar.compare Compare
label toolbar.compare Compare to Branch
help toolbar.compare Compare to Branch
height toolbar.compare toolbar.repository
snapshot $out/9d-compare-toolbar
# Its list has the filter at its top, with the focus, over a row per branch to compare with, whose
# badge counts the commits it has that main hasn't, and main has that it hasn't.
click toolbar.compare
focused compareList.filter
menu 3
item compareBranch:feature 0↓ 0↑
item compareBranch:topic 2↓ 1↑
unchecked compareBranch:topic
snapshot $out/9d-compare-list
# Its text keeps the branches whose name it matches, and one that matches none says so; Escape
# closes the list, and Return picks the first branch shown.
type compareList.filter zzz
menu 2
item compareList.noneFound Sorry, I can't find that branch
snapshot $out/9d-compare-list-none
type compareList.filter top
menu 2
item compareBranch:topic
snapshot $out/9d-compare-list-filtered
key escape
menu -1
gone compare.behind
gone compare.merge
click toolbar.compare
focused compareList.filter
menu 2
key return
menu -1
# The button's title names the branch compared; one that fits keeps the command as its help.
is toolbar.compare Compare: topic
help toolbar.compare Compare to Branch
expect compare.behind Behind (2)
expect compare.ahead Ahead (1)
state compare.behind on
rows history.commits 2
expect commit:$topic Topic two
expect compare.merge Create a merge commit
expect compare.mergeStatus This will merge 2 commits from topic into main
click commit:$topic
expect history.summary Topic two
expect history.author Ada Lovelace
snapshot $out/9d-compare
# At the window's least width, its sidebar collapsed, the button stays beside a short repository's
# name.
width 800
gone sidebar.history
wait toolbar.compare
is toolbar.compare Compare: topic
snapshot $out/9d-compare-toolbar-800
width 1100
click compare.ahead
state compare.ahead on
rows history.commits 1
expect commit:$alone Main only
click compare.strategy
menu 3
checked strategy:0
item strategy:1 Squash and merge
item strategy:1 The commits of topic are combined into one commit on main
pick strategy:1
expect compare.merge Squash and merge
click compare.strategy
pick strategy:0
expect compare.merge Create a merge commit
click compare.behind
state compare.behind on
rows history.commits 2
expect history.summary Topic two
click compare.merge
expect compare.behind Behind (0)
expect compare.empty Your branch is up to date with the compared branch (topic)
rows history.commits 0
# The commit selected before the merge is no longer in the tab: its details are gone.
gone history.summary
snapshot $out/9e-merged
# The list keeps its text, checks the branch compared, and ends the comparison.
click toolbar.compare
menu 4
is compareList.filter top
checked compareBranch:topic
pick compareList.end
gone compare.behind
wait history.count
is toolbar.compare Compare
# From the Changes, the command's list takes what is typed into its focused filter, and Return
# picks the first branch shown.
select sidebar.changes
gone toolbar.compare
menubar menubar.branch.compare
focused compareList.filter
type compareList.filter feat
menu 2
item compareBranch:feature
snapshot $out/9d-compare-list-command-filtered
key return
menu -1
is toolbar.compare Compare: feature
wait compare.behind
quit
SCRIPT
session
git merge-base --is-ancestor topic main
test "$(git log -1 --format=%p main | wc -w | tr -d ' ')" = 2
git branch -q -d topic
}

# ---- the button of the comparison in the toolbar's overflow menu ----
part_compare_overflow() {
begin compare-overflow
# A repository whose name fills the repository's button, a branch compared whose name fills the
# button of the comparison, cut in its middle, and a remote's button that says when it fetched and
# counts a commit to push: as the window narrows the button of the comparison gives way to the
# overflow menu first, while the repository and the remote's button stay; it comes back as the
# window widens.
long="$tmp/the-repository-with-a-long-name"
mkdir "$long"
cd "$long"
numbers_repo
branch=topic/a-branch-whose-name-is-long-to-compare
git branch -q "$branch"
# A remote fetched from, which the branch is ahead of: the remote's button says when it fetched
# and counts the commit to push.
git init -q --bare "$tmp/remote.git"
git remote add origin "$tmp/remote.git"
git push -q -u origin main
git fetch -q
git commit -q --allow-empty -m "Not pushed"
cat > "$tmp/script" <<SCRIPT
expect welcome.name Ada Lovelace
click welcome.finish
wait blank.addLocal
click blank.addLocal
type field:path $long
wait dialog.submit
click dialog.submit
gone dialog.title
wait changes.filesLabel
select sidebar.history
wait toolbar.compare
click toolbar.compare
pick compareBranch:$branch
# The title is cut in its middle, its start and its end kept, and whole in the button's help.
expect toolbar.compare Compare: top
expect toolbar.compare …
expect toolbar.compare to-compare
help toolbar.compare Compare: $branch
wait toolbar.remote.badge
snapshot $out/9d-compare-toolbar-long-branch
width 800
gone sidebar.history
snapshot $out/9d-compare-toolbar-narrow
gone toolbar.compare
wait toolbar.repository
wait toolbar.remote
# There Compare to Branch leaves the list closed, and is offered again: the History stays as it is,
# with its comparison.
menubar menubar.branch.compare
menubar menubar.branch.compare
menu -1
wait compare.behind
snapshot $out/9d-compare-command-overflow
width 1100
wait toolbar.compare
help toolbar.compare Compare: $branch
snapshot $out/9d-compare-toolbar-long-name
quit
SCRIPT
session
}

# ---- what a merge foresees ----
part_merge_preview() {
begin merge-preview
numbers_repo
open_repo
# A branch whose changes conflict with main's in two files, one that merges cleanly, and one of
# a history of its own.
seq 1 20 > words.txt
git add words.txt
git commit -qm "Add words"
git checkout -q -b other
sed -i '' 's/^1$/one/' numbers.txt words.txt
git commit -qam "One"
git checkout -q -b clean main
echo clean > clean.txt
git add clean.txt
git commit -qm "Clean"
alone="$(printf '100644 blob %s\talone.txt\n' "$(echo alone | git hash-object -w --stdin)" | git mktree)"
git branch -q stranger "$(git commit-tree "$alone" -m Alone)"
git checkout -q main
sed -i '' 's/^1$/uno/' numbers.txt words.txt
git commit -qam "Uno"
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
# The merge dialog reads what a merge would do before it is started: the files that would
# conflict, a merge that is clean, and histories it can't merge, whose merge it doesn't offer.
send branch.merge.open
expect dialog.title Merge into main
click branch:other
expect dialog.status There will be 2 conflicted files when merging other into main
wait dialog.submit
snapshot $out/9f-merge-conflicts
click branch:clean
expect dialog.status This will merge 1 commit from clean into main
snapshot $out/9f-merge-clean
click branch:stranger
expect dialog.status Unable to merge unrelated histories in this repository
disabled dialog.submit
snapshot $out/9f-merge-unrelated
click dialog.cancel
gone dialog.title
# The rebase dialog foresees the same conflicts, as likely.
send branch.rebase.open
expect dialog.title Rebase main
click branch:other
expect dialog.status There will likely be 2 conflicted files when rebasing main onto other
snapshot $out/9f-rebase-conflicts
click dialog.cancel
gone dialog.title
# The comparison says it above its merge button.
select sidebar.history
wait toolbar.compare
click toolbar.compare
pick compareBranch:other
expect compare.behind Behind (1)
expect compare.mergeStatus There will be 2 conflicted files when merging other into main
snapshot $out/9f-compare-conflicts
click toolbar.compare
pick compareBranch:clean
expect compare.mergeStatus This will merge 1 commit from clean into main
quit
SCRIPT
session
# Nothing was written: main and its files are as they were.
test "$(git log -1 --format=%s main)" = Uno
test -z "$(git status --porcelain --untracked-files=no)"
}

# ---- the settings and a confirmation's box ----
part_settings() {
begin settings
numbers_repo
open_repo
# Discarding a file's changes asks; with "Do not show this message again" ticked, it asks no more,
# and the state keeps that. The settings turn the prompt on again, and change what a branch switch
# does with the changes.
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
run echo changed >> $tmp/repo/numbers.txt
activate
rows changes.files 2
rightclick file:numbers.txt
pick menu.discard
expect dialog.title Discard Changes
expect dialog.dontShowAgain Do not show this message again
state dialog.dontShowAgain off
click dialog.dontShowAgain
state dialog.dontShowAgain on
snapshot $out/14a-dont-show-again
click dialog.submit
rows changes.files 1
gone dialog.title
run grep -Eq '"discardingChanges": ?false' $tmp/state/state.json
run echo changed >> $tmp/repo/numbers.txt
activate
rows changes.files 2
rightclick file:numbers.txt
pick menu.discard
rows changes.files 1
gone dialog.title
# The settings: a pane each for Integrations, Git, Prompts, Templates and Repositories, switched by
# the toolbar,
# which marks the one shown and titles the window; a first start shows Integrations. Each change
# applies at once, a text field's once it is left, and nothing saves or cancels (ADR 0260).
appearance light
key cmd+,
keytitle Integrations
toolbarselected settings.pane.integrations
gone dialog.submit
gone dialog.cancel
# The editor and the terminal: the default, and the programs installed, TextEdit and Terminal among
# them on every Mac. Nothing is opened with them.
expect field:editor Default
expect field:terminal Default
option field:editor TextEdit
option field:terminal Terminal
gone field:name
snapshot $out/14b-settings-integrations
choose field:editor TextEdit
holds grep -q '"com.apple.TextEdit"' $tmp/state/state.json
toolbar settings.pane.git
keytitle Git
toolbarselected settings.pane.git
gone field:editor
expect field:name Ada Lovelace
# The branch a new repository starts on, as git's global config names it; a name git doesn't take
# is saved as one it does, once the field is left.
expect field:defaultBranch main
type field:defaultBranch my trunk
expect field:defaultBranch.hint Will be saved as my-trunk
run test "\$(git config --global init.defaultBranch)" = main
leave field:defaultBranch
expect field:defaultBranch my-trunk
holds test "\$(git config --global init.defaultBranch)" = my-trunk
# An email that is none says so once left, and is not written.
type field:email ada
leave field:email
expect field:email.error Not an email address
run test "\$(git config --global user.email)" = ada@example.com
type field:email ada@example.com
leave field:email
gone field:email.error
# The button that opens git's global config in the editor, which is not clicked.
expect settings.editGitConfig Edit Your Global Git Config File…
snapshot $out/14c-settings-git
toolbar settings.pane.prompts
keytitle Prompts
toolbarselected settings.pane.prompts
expect settings.confirmations Show a confirmation dialog before
expect field:discardingChanges Discarding changes
state field:discardingChanges off
state field:removingRepositories on
state field:branchSwitchBehavior:0 on
click field:discardingChanges
state field:discardingChanges on
holds grep -Eq '"discardingChanges": ?true' $tmp/state/state.json
click field:branchSwitchBehavior:1
state field:branchSwitchBehavior:1 on
state field:branchSwitchBehavior:0 off
holds grep -Eq '"branchSwitchBehavior": ?"bring"' $tmp/state/state.json
$(light_and_dark $out/14d-settings-prompts $out/14e-settings-prompts-dark)
# A change that fails to save, the state's folder not writable: the pane says so in its red bar,
# naming the file, light and dark, and the box shows what was saved.
run chmod 500 $tmp/state
click field:undoCommit
expect settings.notice Couldn't save the settings: $tmp/state/state.json can't be written
expect settings.notice can't be written, as GitDesk may not write in its folder
state field:undoCommit on
$(light_and_dark $out/14f-settings-not-saved $out/14g-settings-not-saved-dark)
run chmod 700 $tmp/state
click field:undoCommit
state field:undoCommit off
gone settings.notice
click field:undoCommit
state field:undoCommit on
key cmd+w
gone settings.confirmations
run echo changed >> $tmp/repo/numbers.txt
activate
rows changes.files 2
rightclick file:numbers.txt
pick menu.discard
expect dialog.title Discard Changes
state dialog.dontShowAgain off
click dialog.cancel
gone dialog.title
quit
SCRIPT
session
git checkout -q -- numbers.txt
# The next start keeps the settings and opens them at the pane shown last, and reads the branch a
# new repository starts on from git's global config; the branch switch asks again.
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
key cmd+,
keytitle Prompts
toolbarselected settings.pane.prompts
state field:branchSwitchBehavior:1 on
state field:discardingChanges on
click field:branchSwitchBehavior:0
state field:branchSwitchBehavior:0 on
toolbar settings.pane.git
keytitle Git
expect field:defaultBranch my-trunk
key cmd+w
gone field:defaultBranch
quit
SCRIPT
session
grep -Eq '"branchSwitchBehavior": ?"ask"' "$tmp/state/state.json"
grep -Eq '"pane": ?"git"' "$tmp/state/state.json"
}

# ---- a new repository, and removing it to the Trash ----
part_new_repository() {
begin new-repository
numbers_repo
open_repo
# A repository made with a .gitignore and a license, on a disk image of the test's own, which is
# then removed and moved to the Trash. A folder of a volume goes to that volume's Trash, which goes
# with the image: the run leaves nothing in the Trash of the user. The volume's name is random, as
# macOS names a second volume of the same name otherwise.
hdiutil create -quiet -size 32m -fs APFS \
  -volname "gitdesk-smoke-$(od -An -N4 -tx4 /dev/urandom | tr -d ' \n')" "$tmp/trash.dmg"
volume="$(diskutil image attach --mountOptions nobrowse "$tmp/trash.dmg" |
  awk -F'\t' '$NF ~ /^\/Volumes\// {print $NF}')"
test -d "$volume"
# A run that fails leaves the image detached.
trap 'failed $? "$BASH_COMMAND"; hdiutil detach -quiet -force "$volume"' ERR
trash=gitdesk-smoke-trash
# This year, as the shell passes the core its clock and time zone.
year="$(date +%Y)"
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
# File › Clone Repository… opens its dialog. The Repository menu has the items of the repository
# open: those that copy its name and path are chosen, those that open it elsewhere are not.
menubartitle menubar.repository.clone.open Clone Repository
menubar menubar.repository.clone.open
expect dialog.title Clone a Repository
click dialog.cancel
gone dialog.title
menubartitle menubar.repository.openInTerminal Open in Terminal
menubartitle menubar.repository.showInFinder Show in Finder
menubartitle menubar.repository.openInEditor Open in Editor
menubartitle menubar.repository.copyName Copy Repository Name
menubartitle menubar.repository.copyPath Copy Repository Path
run printf nothing | pbcopy
menubar menubar.repository.copyPath
holds test "\$(pbpaste)" = $tmp/repo
run printf nothing | pbcopy
menubar menubar.repository.copyName
holds test "\$(pbpaste)" = repo
menubartitle menubar.repository.create.open New Repository
# Where the folder holds a repository GitDesk knows, the dialog that creates one offers to open
# it, and opens it here.
key cmd+n
expect dialog.title Create a New Repository
gone dialog.openRepository
type field:name repo
type field:path $tmp
expect field:name.error already holds a repository
expect dialog.openRepository Open Repository
snapshot $out/14c-create-known
click dialog.openRepository
gone dialog.title
rows changes.files 1
# Made in a new window, of no repository, the new repository opens there.
menubar menubar.window.new
wait blank.addLocal
# Add only opens a repository GitDesk knows, and says so; New Repository… carries the path typed
# over as a name and a folder.
click blank.addLocal
type field:path $tmp/repo
expect dialog.submit Open Repository
snapshot $out/14c-add-known
type field:path $volume/$trash
expect dialog.submit Add Repository
click dialog.createRepository
expect dialog.title Create a New Repository
expect field:name $trash
expect field:path $volume
gone dialog.openRepository
type field:name $trash
type field:path $volume
options field:gitIgnore 6
choose field:gitIgnore Zig
expect field:gitIgnore Zig
# The year's field is there while the license picked names a year, opens with this year, and
# keeps what was typed over it while it is hidden.
gone field:year
choose field:license MIT License
expect field:license MIT License
wait field:year
expect field:year $year
gone field:license.error
type field:year 2019
choose field:license Apache License 2.0
gone field:year
choose field:license MIT License
expect field:year 2019
gone field:license.error
wait dialog.submit
snapshot $out/14c-create
click dialog.submit
gone dialog.title
rows changes.files 0
wait sidebar.refs/heads/main.current
expect changes.branchLabel Branch: main
run grep -qx zig-out/ $volume/$trash/.gitignore
run grep -q 'MIT License' $volume/$trash/LICENSE
run grep -q '2019 Ada Lovelace' $volume/$trash/LICENSE
run git -C $volume/$trash ls-files --error-unmatch .gitignore LICENSE > /dev/null
run test "\$(git -C $volume/$trash rev-list --count HEAD)" = 1
run test -z "\$(git -C $volume/$trash status --porcelain)"
# The first commit is undone as the others are: the branch has no commit then, its files are to be
# committed again, and the message is back in the form, which commits them again.
wait commit.undo
click commit.undo
expect dialog.title Undo Commit
click dialog.submit
gone dialog.title
rows changes.files 2
expect commit.summary Initial commit
gone commit.undo
expect changes.branchLabel Branch: main
run test "\$(git -C $volume/$trash symbolic-ref HEAD)" = refs/heads/main
run test -z "\$(git -C $volume/$trash rev-parse --verify --quiet HEAD)"
snapshot $out/14c-undo-first
click commit.submit
rows changes.files 0
run test "\$(git -C $volume/$trash rev-list --count HEAD)" = 1
menubar menubar.repository.remove.open
expect dialog.title Remove
expect dialog.box Also move this repository to the Trash
expect dialog.dontShowAgain Do not show this message again
click dialog.box
state dialog.box on
snapshot $out/14d-remove
click dialog.submit
gone dialog.title
run test ! -e $volume/$trash
# The window of the repository removed shows none.
wait blank.addLocal
quit
SCRIPT
session
test ! -e "$volume/$trash"
hdiutil detach -quiet "$volume"
trap 'failed $? "$BASH_COMMAND"' ERR
rm "$tmp/trash.dmg"
test "$(git status --porcelain)" = "?? new.txt"
}

# ---- the repository settings ----
part_repository_settings() {
begin repository-settings
numbers_repo
open_repo
# Without a remote, the remote's button opens them to publish the branch; with one, they show its
# URL, write the ignored files to .gitignore and set the repository's own identity.
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
click toolbar.remote
expect dialog.title Repository Settings
expect dialog.explanation This repository has no remote
expect dialog.submit Save and Publish Branch
snapshot $out/14e-publish
click dialog.cancel
gone dialog.title
run git -C $tmp/repo remote add origin $tmp/elsewhere.git
activate
menubar menubar.repository.settings.open
expect dialog.title Repository Settings
expect field:remoteUrl $tmp/elsewhere.git
expect dialog.submit Save
state field:gitConfig:0 on
# The name and the email are the global config's, read-only, until a local config is picked.
disabled field:name
disabled field:email
type field:ignored *.log
click field:gitConfig:1
state field:gitConfig:1 on
wait field:name
type field:name Local Name
type field:email local@example.com
wait dialog.submit
snapshot $out/14f-repository-settings
click dialog.submit
gone dialog.title
rows changes.files 2
quit
SCRIPT
session
test "$(cat .gitignore)" = "*.log"
test "$(git config --local user.name)" = "Local Name"
test "$(git config --local user.email)" = "local@example.com"
test "$(git remote get-url origin)" = "$tmp/elsewhere.git"
rm .gitignore
git config --local --unset user.name
git config --local --unset user.email
git remote remove origin
}

# ---- signing (docs/decisions.md) ----
part_signing() {
begin signing
numbers_repo
# A key of SSH in the part's home, with no passphrase, and a file of the allowed signers that names
# it; no agent of the person's is asked for keys, nor any gpg of theirs.
unset SSH_AUTH_SOCK
mkdir -p "$tmp/home/.ssh"
ssh-keygen -q -t ed25519 -N "" -C ada@example.com -f "$tmp/home/.ssh/id_ed25519"
echo "ada@example.com $(cut -d' ' -f1,2 "$tmp/home/.ssh/id_ed25519.pub")" > "$tmp/home/.ssh/allowed_signers"
open_repo
# The pane Git signs commits with the key picked, and checks SSH signatures with the file of the
# allowed signers typed: the box, the pop-up and the field left write git's global config at once.
# A commit made then is signed, and the history's details say its signature is good.
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
key cmd+,
toolbar settings.pane.git
keytitle Git
state field:signCommits off
state field:signTags off
expect field:signingKey None
option field:signingKey ada@example.com
click field:signCommits
state field:signCommits on
holds test "\$(git config --global commit.gpgSign)" = true
choose field:signingKey ada@example.com
holds test "\$(git config --global gpg.format)" = ssh
holds test "\$(git config --global user.signingKey)" = $tmp/home/.ssh/id_ed25519.pub
expect field:allowedSigners.hint Lists the SSH keys git checks a signature with
expect field:allowedSigners.choose Choose…
type field:allowedSigners $tmp/home/.ssh/allowed_signers
leave field:allowedSigners
holds test "\$(git config --global gpg.ssh.allowedSignersFile)" = $tmp/home/.ssh/allowed_signers
$(light_and_dark $out/30a-signing-settings $out/30b-signing-settings-dark)
key cmd+w
gone field:signCommits
quit
SCRIPT
session
# A commit made with the config the settings wrote is signed.
git commit -q --allow-empty -m Signed
git cat-file commit HEAD | grep -q "BEGIN SSH SIGNATURE"
cat > "$tmp/script" <<SCRIPT
wait sidebar.history
select sidebar.history
expect commit:$(git rev-parse HEAD) Signed
click commit:$(git rev-parse HEAD)
expect history.signature Good signature
expect history.signer ada@example.com · SSH key SHA256:
$(light_and_dark $out/30c-signed-commit $out/30d-signed-commit-dark)
# The repository's own config signs nothing: a local config picked, the box cleared.
menubar menubar.repository.settings.open
expect dialog.title Repository Settings
state field:gitConfig:0 on
state field:signCommits on
disabled field:signCommits
disabled field:allowedSigners
expect field:allowedSigners $tmp/home/.ssh/allowed_signers
click field:gitConfig:1
state field:gitConfig:1 on
click field:signCommits
state field:signCommits off
snapshot $out/30e-signing-repository-settings
click dialog.submit
gone dialog.title
quit
SCRIPT
session
test "$(git config --local commit.gpgSign)" = false
test "$(git config --local --get user.signingKey)" = "$tmp/home/.ssh/id_ed25519.pub"
test "$(git config --local --get gpg.ssh.allowedSignersFile)" = "$tmp/home/.ssh/allowed_signers"
}

# ---- a commit with two tags ----
part_tags() {
begin tags
numbers_repo
open_repo
# Its menu deletes one of them; the Branch menu words the update from the default branch. The
# cherry-pick dialog offers a new branch, and amend mode is entered from the commit's menu and left.
git commit -q --allow-empty -m "Over the merge"
git tag v0.1
git tag v0.2
head="$(git rev-parse HEAD)"
# main is on a remote, which holds HEAD: amending it warns of the force push first.
git init -q --bare "$tmp/remote.git"
git remote add origin "$tmp/remote.git"
git push -q -u origin main
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
menubartitle menubar.branch.updateFromDefault Update from main
select sidebar.history
wait history.count
rightclick commit:$head
item menu.deleteTag Delete Tags v0.1 and v0.2
item menu.deleteTag:v0.1 Delete Tag v0.1
item menu.deleteTag:v0.2 Delete Tag v0.2
pick menu.deleteTag:v0.2
expect dialog.message v0.2
snapshot $out/14g-delete-tag
send dialog.submit
gone dialog.title
rightclick commit:$head
item menu.deleteTag Delete Tag v0.1
closemenu
# Cherry-picking offers a new branch; reordering shows its mode, which leads back to the history.
rightclick commit:$head
pick menu.cherryPick
wait dialog.newBranch
expect dialog.newBranch New Branch
snapshot $out/14h-cherry-pick
click dialog.cancel
gone dialog.title
# Amending the last commit, which the upstream holds: the warning of the force push first, whose
# box ticked turns Settings › Prompts › Force pushing off; then the form says what it amends, and
# amend mode is left.
rightclick commit:$head
pick menu.amend
expect dialog.title Amend Will Require Force Push
expect dialog.submit Begin Amend
expect dialog.dontShowAgain Do not show this message again
state dialog.dontShowAgain off
click dialog.dontShowAgain
state dialog.dontShowAgain on
snapshot $out/14j-amend-force-push
click dialog.submit
gone dialog.title
run grep -Eq '"forcePushing": ?false' $tmp/state/state.json
expect commit.amending Amending: Over the merge
expect amend.stop Cancel Amend
expect commit.submit Amend last commit
expect commit.summary Over the merge
snapshot $out/14j-amend
click amend.stop
gone amend.stop
gone commit.amending
expect commit.submit Commit
wait changes.filesLabel
quit
SCRIPT
session
test "$(git tag -l)" = "v0.1"
git tag -d v0.1 > /dev/null
}

# ---- a commit, a tag and a branch written to files the save panel picks ----
part_exports() {
begin exports
numbers_repo
open_repo
# The commit's menu exports its files and its tag's as a ZIP and saves its patch, the branch's menu
# its files, each to the file the UI script picks in the save panel in place of a person, which
# proposes a name of the repository's folder and the short SHA or the ref; a cancel writes nothing.
git tag v1.0
git branch topic HEAD~1
head="$(git rev-parse HEAD)"
short="$(git rev-parse --short=7 HEAD)"
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
select sidebar.history
wait history.count
rightclick commit:$head
item menu.exportZip Export as ZIP…
item menu.savePatch Save as Patch…
item menu.exportZip:v1.0 Export v1.0 as ZIP…
snapshot $out/14k-export-menu
pick menu.exportZip
snapshot $out/14l-export-save-panel
save repo-$short.zip $tmp/commit.zip
holds test -s $tmp/commit.zip
rightclick commit:$head
pick menu.savePatch
save repo-$short.patch cancel
gone dialog.title
run test ! -e $tmp/commit.patch
rightclick commit:$head
pick menu.savePatch
save repo-$short.patch $tmp/commit.patch
holds test -s $tmp/commit.patch
rightclick commit:$head
pick menu.exportZip:v1.0
save repo-v1.0.zip $tmp/tag.zip
holds test -s $tmp/tag.zip
rightclick sidebar.refs/heads/topic
item menu.exportZip Export as ZIP…
pick menu.exportZip
save repo-topic.zip $tmp/branch.zip
holds test -s $tmp/branch.zip
quit
SCRIPT
session
# Each ZIP holds the files of its commit; the patch is the commit's, as git format-patch writes it.
for zip in commit:HEAD tag:v1.0 branch:topic; do
    test "$(unzip -Z1 "$tmp/${zip%%:*}.zip")" = "$(git ls-tree -r --name-only "${zip#*:}")"
    unzip -p "$tmp/${zip%%:*}.zip" numbers.txt | cmp - <(git show "${zip#*:}:numbers.txt")
done
grep -q '^Subject: \[PATCH\] Spell a number$' "$tmp/commit.patch"
}

# ---- commits moved by the keyboard ----
part_reorder() {
begin reorder
numbers_repo
git checkout -q -b topic
git commit -q --allow-empty -m "Topic one"
git checkout -q main
git commit -q --allow-empty -m "Main only"
git merge -q --no-ff -m "Merge branch 'topic'" topic
git branch -q -d topic
git commit -q --allow-empty -m "Over the merge"
open_repo
# HEAD is a commit over two over the merge of the comparison: the three can be written again. A
# drag of the newest held over the gaps the keys take it to, as the table draws its own line, and
# the move by the keys at the same places: the line copied and the rows carried, at the newest end,
# between two rows and under the last row that can be written again, light and dark; then two
# commits moved, under the last, with the badge that counts them. The snapshots 14i-drop-line-*
# and 14i-move-* are compared side by side (docs/manual-checks.md). Then the oldest one's menu starts a move, its hint
# over the list, which Escape ends; started again, the up arrow takes the place over the newer
# ones, at the newest end, and Return asks to stash the untracked new.txt first. Confirmed, the
# commit moves there, as git's log says, and new.txt is back with no stash left
# (docs/adr/index.md#0210).
git commit -q --allow-empty -m "Middle"
git commit -q --allow-empty -m "Newest"
over="$(git rev-parse HEAD~2)"
newest="$(git rev-parse HEAD)"
looks() {
	cat <<LOOKS
click commit:$newest
selected history.commits 1
dragover commit:$newest 0
snapshot $out/14i-drop-line-newest-end-$1
dragend
dragover commit:$newest 2
snapshot $out/14i-drop-line-between-$1
dragend
dragover commit:$newest 3
snapshot $out/14i-drop-line-under-last-$1
dragend
rightclick commit:$newest
pick menu.reorder
wait reorder.carried
snapshot $out/14i-move-newest-end-$1
key down
key down
snapshot $out/14i-move-between-$1
key down
snapshot $out/14i-move-under-last-$1
key escape
gone reorder.hint
LOOKS
}
cat > "$tmp/script" <<SCRIPT
select sidebar.history
wait history.count
appearance light
$(looks light)
appearance dark
$(looks dark)
appearance light
click commit:$newest
key shift+down
selected history.commits 2
rightclick commit:$newest
pick menu.reorder
expect reorder.hint Moving 2 commits
key down
key down
key down
snapshot $out/14i-move-two-under-last-light
key escape
gone reorder.hint
click commit:$over
selected history.commits 1
rightclick commit:$over
item menu.reorder Reorder Commit
pick menu.reorder
expect reorder.hint Moving: Over the merge
expect reorder.drop Move Here
expect reorder.cancel Cancel
wait reorder.place
key escape
gone reorder.hint
rightclick commit:$over
pick menu.reorder
wait reorder.hint
key up
key up
snapshot $out/14i-move
key return
expect dialog.title Stash Changes and Reorder
snapshot $out/14i-stash-before-reorder
click dialog.submit
gone dialog.title
gone commit:$over
gone reorder.hint
quit
SCRIPT
session
test "$(git log -3 --format=%s)" = "$(printf 'Over the merge\nNewest\nMiddle')"
# The line follows the accent color, as the table's does: the newest but one, now under the top
# commit, between two rows, held there as a drag and moved there by the keys, in orange, which the
# argument gives the app alone.
newest="$(git rev-parse HEAD~1)"
cat > "$tmp/script" <<SCRIPT
select sidebar.history
wait history.count
click commit:$newest
selected history.commits 1
dragover commit:$newest 2
snapshot $out/14i-drop-line-between-orange
dragend
rightclick commit:$newest
pick menu.reorder
wait reorder.carried
key down
snapshot $out/14i-move-between-orange
key escape
gone reorder.hint
quit
SCRIPT
session -AppleAccentColor 1
test "$(git status --porcelain)" = "?? new.txt"
test -z "$(git stash list)"
}

# ---- a squash and its message ----
part_squash() {
begin squash
numbers_repo
git commit -q --allow-empty -m "Count to ten" -m "So that the numbers start small."
git commit -q --allow-empty -m "Count to twenty" -m "Co-authored-by: Bo <bo@example.com>"
git commit -q --allow-empty -m "Count to thirty"
open_repo
# The two newest commits, selected and dropped on "Count to ten": the dialog asks for the message
# of the three, GitHub Desktop's, which starts with the summary of the commit dropped on, then its
# description and the others' messages, the co-author last. Cancelled, nothing changes; dropped
# again, the message is edited, a line that starts with # too, and the squash asks to stash the
# untracked new.txt first. Confirmed, git's log has the one commit with the message typed, and
# new.txt is back with no stash left.
onto="$(git rev-parse HEAD~2)"
newest="$(git rev-parse HEAD)"
cat > "$tmp/script" <<SCRIPT
select sidebar.history
wait history.count
click commit:$newest
key shift+down
selected history.commits 2
drop commit:$newest commit:$onto
expect dialog.title Squash 3 Commits
expect dialog.submit Squash 3 Commits
expect field:summary Count to ten
expect field:description So that the numbers start small.
expect field:description Count to twenty
expect field:description Co-authored-by: Bo <bo@example.com>
run test "\$(git -C $tmp/repo log -1 --format=%s)" = "Count to thirty"
snapshot $out/14o-squash-message
click dialog.cancel
gone dialog.title
drop commit:$newest commit:$onto
expect field:summary Count to ten
type field:summary
disabled dialog.submit
expect field:summary.error Required
type field:summary Count to thirty
type field:description #7 asked for it.\nIn tens.
snapshot $out/14o-squash-edited
click dialog.submit
expect dialog.title Stash Changes and Squash
click dialog.submit
gone dialog.title
gone commit:$newest
quit
SCRIPT
session
test "$(git log -2 --format=%s)" = "$(printf 'Count to thirty\nSpell a number')"
test "$(git log -1 --format=%b)" = "$(printf '#7 asked for it.\nIn tens.')"
test "$(git status --porcelain)" = "?? new.txt"
test -z "$(git stash list)"
}

# ---- a commit's message edited ----
part_edit_message() {
begin edit-message
numbers_repo
git commit -q --allow-empty -m "Count ot ten" -m "So that the numbers start small."
git commit -q --allow-empty -m "Count to twenty"
open_repo
# The menu of the older commit edits its message: the dialog opens with it, can't be saved without
# a summary, and saved asks to stash the untracked new.txt first; confirmed, git's log has the
# message typed, the commit after it written again, and new.txt is back with no stash left. HEAD's
# message is amended over new.txt, with no question.
older="$(git rev-parse HEAD~1)"
cat > "$tmp/script" <<SCRIPT
select sidebar.history
wait history.count
click commit:$older
selected history.commits 1
rightclick commit:$older
item menu.editMessage Edit Commit Message…
pick menu.editMessage
expect dialog.title Edit Commit Message
expect dialog.submit Save Message
expect field:summary Count ot ten
expect field:description So that the numbers start small.
snapshot $out/14p-edit-message
type field:summary
disabled dialog.submit
type field:summary Count to ten
type field:description So that the numbers start small.\nIn tens.
click dialog.submit
expect dialog.title Stash Changes and Edit Message
click dialog.submit
gone dialog.title
gone commit:$older
quit
SCRIPT
session
test "$(git log -3 --format=%s)" = "$(printf 'Count to twenty\nCount to ten\nSpell a number')"
test "$(git log -1 --skip=1 --format=%b)" = "$(printf 'So that the numbers start small.\nIn tens.')"
test "$(git status --porcelain)" = "?? new.txt"
test -z "$(git stash list)"
head="$(git rev-parse HEAD)"
cat > "$tmp/script" <<SCRIPT
select sidebar.history
wait history.count
click commit:$head
selected history.commits 1
rightclick commit:$head
pick menu.editMessage
expect field:summary Count to twenty
type field:summary Count to twenty-five
click dialog.submit
gone dialog.title
gone commit:$head
quit
SCRIPT
session
test "$(git log -2 --format=%s)" = "$(printf 'Count to twenty-five\nCount to ten')"
test "$(git status --porcelain)" = "?? new.txt"
}

# ---- fixup and squash commits, and an autosquash ----
part_fixup() {
begin fixup
numbers_repo
git commit -q --allow-empty -m "Count to ten"
open_repo
# The menu of "Spell a number" commits the untracked new.txt as its fixup, the summary typed in the
# form kept; the menu bar's Autosquash says why it waits until then, and the commit's menu leaves
# it out. Then ten.txt, made between the
# sessions, is committed as the squash of "Count to ten" with the summary typed, which the form
# clears, and the menu bar's
# Autosquash folds both in: git's log has the three commits, the fixup's message gone, the squash's
# words after "Count to ten".
older="$(git rev-parse HEAD~1)"
newest="$(git rev-parse HEAD)"
cat > "$tmp/script" <<SCRIPT
type commit.summary Count to eleven
select sidebar.history
wait history.count
click commit:$newest
menubarhelp menubar.history.autosquash The branch has no fixup or squash commit to fold in
rightclick commit:$older
item menu.createFixup Create Fixup Commit
item menu.createSquash Create Squash Commit
pick menu.createFixup
expect history.count 4
select sidebar.changes
is commit.summary Count to eleven
quit
SCRIPT
session
test "$(git log -1 --format=%B)" = "fixup! Spell a number"
test "$(git show --format= --name-only HEAD)" = "new.txt"
test -z "$(git status --porcelain)"
echo ten > ten.txt
cat > "$tmp/script" <<SCRIPT
type commit.summary Count to eleven
select sidebar.history
wait history.count
rightclick commit:$newest
item menu.autosquash Autosquash
snapshot $out/14q-fixup-menu
pick menu.createSquash
expect history.count 5
select sidebar.changes
is commit.summary
select sidebar.history
click commit:$newest
menubar menubar.history.autosquash
expect history.count 3
quit
SCRIPT
session
test "$(git log --format=%s)" = "$(printf 'Count to ten\nSpell a number\nAdd numbers')"
test "$(git log -1 --format=%B | sed '/^$/d')" = "$(printf 'Count to ten\nCount to eleven')"
test "$(git show --format= --name-only HEAD)" = "ten.txt"
test "$(git show --format= --name-only HEAD~1)" = "$(printf 'new.txt\nnumbers.txt')"
test -z "$(git status --porcelain)"
}

# ---- a word completed in the commit form ----
part_completion() {
begin completion
numbers_repo
issue="$(git issue create -l todo "Spell every number" | sed -n 's/^Created issue //p')"
short="$(printf %.7s "$issue")"
older="$(git rev-parse --short=7 HEAD~1)"
open_repo
# The summary lists the issues after `#`, which ← closes, a caret moved without typing, and Escape
# too, and the changed files after `\`, the
# only one selected, which Return inserts with a space after it. The description lists the commits
# after `c:`, the newest first, ↓ selects the older and Tab inserts it; Return inserts the issue
# by `#` and its short id, as it has no number. git's log has the message with what was inserted.
# A line under the description names the three prefixes, its tooltip and its label in a sentence.
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
is commit.completionHelp.key:0 #
is commit.completionHelp.word:1 commit
is commit.completionHelp.key:2 \\
is commit.completionHelp.word:2 file
gone commit.completionHelp.key:3
help commit.completionHelp Type # to complete an issue, #cl, #fi or #re a closing word, c: a commit or \\ a
label commit.completionHelp Type # to complete an issue, #cl, #fi or #re a closing word, c: a commit or \\ a
$(light_and_dark $out/14q-completion-help $out/14q-completion-help-dark)
click commit.summary
type commit.summary Count #spell
rows completion.list 1
snapshot $out/14r-completion-issues
key left
gone completion.list
type commit.summary Count #spel
rows completion.list 1
key escape
gone completion.list
type commit.summary Count in \ne
rows completion.list 1
snapshot $out/14s-completion-files
key return
gone completion.list
click commit.description
type commit.description Over c:
rows completion.list 2
snapshot $out/14t-completion-commits
key down
key tab
gone completion.list
type commit.description Over $older #spell
rows completion.list 1
key return
gone completion.list
click commit.submit
rows changes.files 0
quit
SCRIPT
session
test "$(git log -1 --format=%s)" = "Count in new.txt"
test "$(git log -1 --format=%b | sed '/^$/d')" = "Over $older #$short"
test "$(git show --format= --name-only HEAD)" = "new.txt"
# A `#` and two letters of a closing word list the word first, its symbol a closed issue's, which
# Return inserts with its `#` and no space; the issues list at once, and Return inserts the issue.
# The commit closes the issue, with it as its Fixed-By.
echo eleven > eleven.txt
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
click commit.summary
type commit.summary Count #cl
rows completion.list 1
snapshot $out/14u-completion-keyword
key return
is commit.summary Count Closes #
rows completion.list 1
snapshot $out/14v-completion-keyword-issues
key return
gone completion.list
expect commit.summary Count Closes #$short
click commit.submit
rows changes.files 0
quit
SCRIPT
session
test "$(git log -1 --format=%s | sed 's/ *$//')" = "Count Closes #$short"
git issue show "$issue" | grep -q "^Issue $short \[closed\]"
git issue show "$issue" | grep -q "^Fixed-By: $(git rev-parse HEAD)$"
}

# ---- a word completed in an issue's text ----
part_issue_completion() {
begin issue-completion
numbers_repo
issue="$(git issue create -l todo -m "Every number in words." "Spell every number" | sed -n 's/^Created issue //p')"
short="$(printf %.7s "$issue")"
# Ada, the author of everything, has a login on the mirror's forge by a `[person]`; Bob, the author
# of the last commit, has none.
printf '[mirror "github"]\n    url = github:ada/engine\n' > .gitissuez
printf '[person "ada"]\n    name = Ada Lovelace\n    email = ada@example.com\n    github = ada-l\n' >> .gitissuez
git add .gitissuez
git commit -q --author "Bob Builder <bob@example.com>" -m "Add the mirror"
older="$(git rev-parse --short=7 HEAD~1)"
open_repo
# The comment field, the description edited in the detail and New Issue's description each list
# the issues after `#`, which Return inserts by `#` and the short id, and the commits after `c:`,
# the newest first, ↓ selects the older and Tab inserts it, and the files after `\`, changed or of
# HEAD's tree, as numbers.txt, which Return inserts as a code span, in the description saved byte
# for byte. Escape closes the list,
# not the edit or the sheet, and ⌘Return writes the comment and saves the description while no list
# shows. A line by each field names the four prefixes, `@` a person's last. `@` lists the people by
# name, Return inserting `@` and the login where the mirror's forge knows one, else the name; an
# address as `a@b.c` lists none.
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
select sidebar.issues
rows issues.list 1
select issue:$issue
expect issue.title Spell every number
is issue.comment.completionHelp.key:1 c:
is issue.comment.completionHelp.word:1 commit
is issue.comment.completionHelp.key:2 \\
is issue.comment.completionHelp.word:2 file
is issue.comment.completionHelp.key:3 @
is issue.comment.completionHelp.word:3 person
gone issue.comment.completionHelp.key:4
label issue.comment.completionHelp Type # to complete an issue, c: a commit, \\ a file or @ a person
help issue.comment.completionHelp Type # to complete an issue, c: a commit, \\ a file or @ a person
$(light_and_dark $out/issue-completion-0-comment-help $out/issue-completion-0-comment-help-dark)
click issue.comment.field
type issue.comment.field See #spell
rows completion.list 1
snapshot $out/issue-completion-1-comment
key return
gone completion.list
expect issue.comment.field See #$short
type issue.comment.field See #$short after c:
rows completion.list 3
key down
key tab
gone completion.list
expect issue.comment.field after $older
type issue.comment.field See #spel
rows completion.list 1
type issue.comment.field See \\w
rows completion.list 1
key escape
gone completion.list
type issue.comment.field See \\umb
rows completion.list 1
key return
gone completion.list
richstyle issue.comment.field code numbers.txt
expect issue.comment.field See numbers.txt
type issue.comment.field See #$short after $older, @bob
rows completion.list 1
snapshot $out/issue-completion-1-comment-person
key return
gone completion.list
expect issue.comment.field See #$short after $older, Bob Builder
type issue.comment.field See #$short after $older, Bob Builder and @ada
rows completion.list 1
key return
gone completion.list
expect issue.comment.field See #$short after $older, Bob Builder and @ada-l
type issue.comment.field See #$short after $older, Bob Builder and @ada-l or a@b.c
gone completion.list
key cmd+return
# Written from rich text, as the description below, the address typed as text is escaped in the
# Markdown stored, and read as it was typed.
expect issue.comment:0.text See #$short after $older, Bob Builder and @ada-l or a@b.c
is issue.comment.field
click issue.description.edit
focused issue.description.field
is issue.description.completionHelp.key:1 c:
is issue.description.completionHelp.key:2 \\
is issue.description.completionHelp.key:3 @
gone issue.description.completionHelp.key:4
snapshot $out/issue-completion-2-description-help
type issue.description.field Words #spell
rows completion.list 1
snapshot $out/issue-completion-2-description
key escape
gone completion.list
focused issue.description.field
type issue.description.field Words #spel
rows completion.list 1
key return
gone completion.list
expect issue.description.field Words #$short
type issue.description.field Words #$short after c:
rows completion.list 3
key down
key tab
gone completion.list
expect issue.description.field after $older
type issue.description.field Words #spe
rows completion.list 1
type issue.description.field Words \\w
rows completion.list 1
key escape
gone completion.list
type issue.description.field Words #$short after $older by @bob
rows completion.list 1
snapshot $out/issue-completion-2-description-person
key return
gone completion.list
expect issue.description.field Words #$short after $older by Bob Builder
type issue.description.field Words #$short after $older by Bob Builder, @ada
rows completion.list 1
key return
gone completion.list
type issue.description.field Words #$short after $older by Bob Builder, @ada-l or a@b.c in \\w.t
rows completion.list 1
snapshot $out/issue-completion-2-description-file
key return
gone completion.list
richstyle issue.description.field code new.txt
expect issue.description.field Words #$short after $older by Bob Builder, @ada-l or a@b.c in new.txt
key cmd+return
gone issue.description.field
# Written from rich text, the address typed as text is escaped in the Markdown stored, so no forge
# links it, and read as it was typed; the path is a code span.
expect issue.description Words #$short after $older by Bob Builder, @ada-l or a@b.c in new.txt
click toolbar.newIssue
expect dialog.title New Issue
is field:description.completionHelp.key:1 c:
is field:description.completionHelp.key:2 \\
is field:description.completionHelp.key:3 @
gone field:description.completionHelp.key:4
snapshot $out/issue-completion-3-new-help
type field:title Say the numbers
click field:description
type field:description Like #spell
rows completion.list 1
snapshot $out/issue-completion-3-new
key escape
gone completion.list
expect dialog.title New Issue
type field:description Like #spel
rows completion.list 1
key return
gone completion.list
expect field:description Like #$short
type field:description Like #$short after c:
rows completion.list 3
key down
key tab
gone completion.list
expect field:description after $older
type field:description Like #spe
rows completion.list 1
type field:description Like \\w
rows completion.list 1
key escape
gone completion.list
type field:description Like #$short after $older by @bob
rows completion.list 1
snapshot $out/issue-completion-3-new-person
key return
gone completion.list
expect field:description Like #$short after $older by Bob Builder
type field:description Like #$short after $older by Bob Builder, @ada
rows completion.list 1
key return
gone completion.list
type field:description Like #$short after $older by Bob Builder, @ada-l or a@b.c
gone completion.list
click dialog.submit
gone dialog.title
quit
SCRIPT
session
git issue show "$issue" --raw | grep -qF "See #$short after $older, Bob Builder and @ada-l or a\\@b.c"
git issue show "$issue" --raw | grep -qF "Words #$short after $older by Bob Builder, @ada-l or a\\@b.c in \`new.txt\`"
new="$(git issue ls -f oneline | sed -n 's/^\([0-9a-f]*\) .*Say the numbers.*/\1/p')"
test -n "$new"
git issue show "$new" --raw | grep -qF "Like #$short after $older by Bob Builder, @ada-l or a\\@b.c"
}

# ---- an issue's description edited as rich text ----
part_issue_rich_text() {
begin issue-rich-text
numbers_repo
other="$(git issue create -l todo "Spell every number" | sed -n 's/^Created issue //p')"
short="$(printf %.7s "$other")"
# A description of each block the editor knows and of one it doesn't, HTML, in spellings the
# editor doesn't write: `_a_`, `*` bullets, a fence of tildes and a table whose pipes line up.
before='# Plan

The work is _italic_ and has [a link](https://example.com/a).

Make this word strong.

* First point
  * Nested point
  * [ ] A task to do
* Second point

~~~zig
const x = 1;
~~~

<!-- an HTML note -->

| Fruit  | Count |
|:-------|------:|
| apples |    12 |'
after="${before/Make this word strong./Make this **word** strong.

[a link](https://example.com/a)}"
issue="$(git issue create -l todo -m "$before" "Write the plan" | sed -n 's/^Created issue //p')"
# The other issue's thread starts with a comment of a list and a quote.
git issue comment "$other" -m 'A *first* look:

1. count
2. spell

> Then `done`.' > /dev/null
open_repo
# The editor shows each block as it looks, the marks gone: the heading large and bold, italic and
# the link in their paragraph, the list's items at their depths with a task, the code block and the
# HTML's source in the monospaced font, and the table's cells, the header's bold, a grid where the
# text is read and where it is edited. The bar's pop-up of the paragraph style names Body in an item
# of a list and in the code block, Heading 1 in the heading, and a dash over both. ⌘B makes the word
# selected bold, which Save writes as `**word**` in its paragraph alone: every other block, the
# table too, stays as it was read, byte for byte. The link copied and pasted in a paragraph of its own
# keeps its address. An edit
# cancelled after ⌘I writes nothing, a paragraph made a quote is Body in the pop-up, and `#`
# completes an issue within an item of the list.
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
select sidebar.issues
select issue:$issue
expect issue.title Write the plan
expect issue.description Make this word strong.
textline issue.description 1 Plan
richstyle issue.description heading1,boldfont Plan
richstyle issue.description paragraph,italic,italicfont italic
richstyle issue.description paragraph,link a link
richstyle issue.description item,bullet,depth2 Nested point
richstyle issue.description item,task,depth2 A task to do
richstyle issue.description codeblock,mono const x = 1;
richstyle issue.description opaque,mono <!-- an HTML note -->
richstyle issue.description cell,intable,boldfont Fruit
richstyle issue.description cell,intable,plain apples
$(light_and_dark $out/issue-rich-text-1-read $out/issue-rich-text-1-read-dark)
# A link read opens its page in the browser, which the script answers in place of one.
link issue.description a link
browser https://example.com/a
click issue.description.edit
focused issue.description.field
textline issue.description.field 1 Plan
textline issue.description.field 2 The work is italic and has a link.
richstyle issue.description.field heading1,boldfont Plan
richstyle issue.description.field paragraph,italic,italicfont italic
richstyle issue.description.field paragraph,link a link
richstyle issue.description.field paragraph,plain Make this
richstyle issue.description.field item,bullet,depth1 First point
richstyle issue.description.field item,bullet,depth2 Nested point
richstyle issue.description.field item,task,depth2 A task to do
richstyle issue.description.field codeblock,mono const x = 1;
richstyle issue.description.field opaque,mono <!-- an HTML note -->
richstyle issue.description.field cell,boldfont Count
richstyle issue.description.field cell,plain 12
help issue.description.field.format.kind Paragraph Style
label issue.description.field.format Format
$(light_and_dark $out/issue-rich-text-2-editor $out/issue-rich-text-2-editor-dark)
textfind issue.description.field Nested point
is issue.description.field.format.kind Body
textfind issue.description.field A task
is issue.description.field.format.kind Body
textfind issue.description.field const x
is issue.description.field.format.kind Body
textfind issue.description.field Plan
is issue.description.field.format.kind Heading 1
textfind issue.description.field Plan\nThe work
is issue.description.field.format.kind —
textfind issue.description.field word
snapshot $out/issue-rich-text-3-selection
menubarkey menubar.format.bold cmd+b
key cmd+b
richstyle issue.description.field bold,boldfont word
richstyle issue.description.field plain strong.
snapshot $out/issue-rich-text-4-bold
textafter issue.description.field 12
snapshot $out/issue-rich-text-5-table
textfind issue.description.field a link
key cmd+c
pasteboard a link
textafter issue.description.field strong.
key return
textline issue.description.field 4
key cmd+v
textline issue.description.field 4 a link
click issue.description.save
gone issue.description.field
expect issue.description Make this
# Read after Save as it was written: the word bold, the HTML its source, the table a grid.
richstyle issue.description bold,boldfont word
richstyle issue.description plain strong.
richstyle issue.description opaque,mono <!-- an HTML note -->
richstyle issue.description cell,intable,plain apples
$(light_and_dark $out/issue-rich-text-5b-saved $out/issue-rich-text-5b-saved-dark)
holds git -C $tmp/repo issue show $issue --raw | grep -qF 'Make this **word** strong.'
click issue.description.edit
focused issue.description.field
textfind issue.description.field Second point
key cmd+i
richstyle issue.description.field italic,italicfont Second point
gone dialog.title
textafter issue.description.field A task to do
key return
textline issue.description.field 8
typeat issue.description.field Another task
richstyle issue.description.field item,task,depth2 Another task
key return
textline issue.description.field 9
key return
richstyle issue.description.field paragraph \nSecond point
typeat issue.description.field Out of the list
richstyle issue.description.field paragraph Out of the list
menubar menubar.format.numberedList
richstyle issue.description.field item,number,depth1 Out of the list
key tab
richstyle issue.description.field item,number,depth2 Out of the list
snapshot $out/issue-rich-text-6-lists
textfind issue.description.field Make this
menubar menubar.format.quote
richstyle issue.description.field quote Make this
is issue.description.field.format.kind Body
textfind issue.description.field Second
typeat issue.description.field #spell
rows completion.list 1
key return
gone completion.list
expect issue.description.field #$short
richstyle issue.description.field item,bullet,depth1 #$short
click issue.description.cancel
gone issue.description.field
quit
SCRIPT
session
raw="$(git issue show "$issue" --raw)"
case "$raw" in *"$after"*) ;; *) echo "the description is not as expected:"; echo "$raw"; false ;; esac
test "$(grep -oF '[a link](https://example.com/a)' <<< "$raw" | wc -l | tr -d ' ')" = 2
# A comment and New Issue's description are the same editor under the same bar. The comment field,
# empty, shows its placeholder and dims Comment; a word made bold and a list of two items, Tab
# nesting an item and ⇧Tab taking it back, are written as Markdown by ⌘Return, and the field is
# empty again. In New Issue, Tab takes the focus from the title to the description and out of its
# body text; a heading and a task are written, and ⌘Return creates the issue, after which ⌘I is New
# Issue…'s again.
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
select sidebar.issues
select issue:$other
expect issue.title Spell every number
is issue.comment.field.placeholder Add a comment
label issue.comment.field Comment
disabled issue.comment
wait issue.comment.field.format
$(light_and_dark $out/issue-rich-text-7-comment-empty $out/issue-rich-text-7-comment-empty-dark)
click issue.comment.field
focused issue.comment.field
typeat issue.comment.field Some bold.
gone issue.comment.field.placeholder
textfind issue.comment.field bold
key cmd+b
richstyle issue.comment.field bold,boldfont bold
textafter issue.comment.field bold.
key return
textline issue.comment.field 2
menubar menubar.format.bulletedList
typeat issue.comment.field one
key return
textline issue.comment.field 3
typeat issue.comment.field two
richstyle issue.comment.field item,bullet,depth1 two
key tab
richstyle issue.comment.field item,bullet,depth2 two
focused issue.comment.field
key shift+tab
richstyle issue.comment.field item,bullet,depth1 two
wait issue.comment
$(light_and_dark $out/issue-rich-text-8-comment-written $out/issue-rich-text-8-comment-written-dark)
key cmd+return
# The comment is read as it was written, under the one before it: the word bold, the list's items
# after their bullets.
expect issue.comment:1.text Some bold.
richstyle issue.comment:1.text bold,boldfont bold
richstyle issue.comment:1.text item,bullet,depth1 one
richstyle issue.comment:1.text item,bullet,depth1 two
richstyle issue.comment:0.text italic,italicfont first
richstyle issue.comment:0.text item,number,depth1 spell
richstyle issue.comment:0.text quote,code,mono done
holds git -C $tmp/repo issue show $other --raw | grep -qF 'Some **bold**.'
is issue.comment.field
is issue.comment.field.placeholder Add a comment
disabled issue.comment
$(light_and_dark $out/issue-rich-text-9-comment-shown $out/issue-rich-text-9-comment-shown-dark)
click toolbar.newIssue
expect dialog.title New Issue
focused field:title
type field:title Say every number
key tab
focused field:description
is field:description
wait field:description.format
key tab
unfocused field:description
key shift+tab
focused field:description
menubar menubar.format.heading1
is field:description.format.kind Heading 1
typeat field:description Steps
richstyle field:description heading1,boldfont Steps
key return
textline field:description 2
is field:description.format.kind Body
menubar menubar.format.checklist
typeat field:description Count to ten
richstyle field:description item,task,depth1 Count to ten
menubarkey menubar.format.italic cmd+i
$(light_and_dark $out/issue-rich-text-10-new-issue $out/issue-rich-text-10-new-issue-dark)
key cmd+return
gone dialog.title
expect issue.title Say every number
menubarkey menubar.issue.new.open cmd+i
quit
SCRIPT
session
# The comment is the message `Some **bold**.\n\n- one\n- two`: its first paragraph the subject, and the
# list its text after the blank line, which `--raw` leaves out.
comment="$(git issue show "$other" --json)"
for said in '"subject": "Some **bold**."' '"text": "- one\n- two"'; do
    grep -qF "$said" <<< "$comment" || { echo "the comment lacks $said:"; echo "$comment"; exit 1; }
done
new="$(git issue ls -f oneline | sed -n 's/^\([0-9a-f]*\) .*Say every number.*/\1/p')"
test -n "$new"
raw="$(git issue show "$new" --raw)"
want="$(printf '# Steps\n\n- [ ] Count to ten')"
case "$raw" in *"$want"*) ;; *) echo "the new issue's description is not as expected:"; echo "$raw"; false ;; esac
}

# ---- a table of an issue's text, read as a grid ----
part_issue_table() {
begin issue-table
numbers_repo
# A description of two tables: one whose columns are aligned, with a bold cell, a link in a cell and
# a note long enough to wrap, and one of words too long to fit the page, which scrolls sideways;
# and enough paragraphs after them that the page scrolls.
long='Incomprehensibilities'
description="The fruit counted, read as a grid:

| Fruit | Count | Notes |
|:------|------:|:-----:|
| **apples** | 12 | from [the orchard](https://example.com/orchard) |
| pears | 7 | a long note whose words wrap within their column where the page is narrow |

After the table, a paragraph.

| one | two | three | four | five | six |
|---|---|---|---|---|---|
| $long | $long | $long | $long | $long | the end |
$(for i in $(seq 1 30); do printf '\nA paragraph after the tables, %s.\n' "$i"; done)"
issue="$(git issue create -l todo -m "$description" "Count the fruit" | sed -n 's/^Created issue //p')"
open_repo
# The description is read with each table a grid: its cells in a table view, the header's bold, the
# bold and the link of a cell's runs; a link of a cell opens its page. The wide table is wider than
# it shows and a scroll sideways over it scrolls it, while a scroll down over the other scrolls the
# page. A drag from the paragraph before the first table to the one after it selects the table whole,
# which Copy puts as its rows of cells separated by tabs. A narrow window narrows the columns. The
# description edited to one without a table leaves no table view.
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
select sidebar.issues
select issue:$issue
expect issue.title Count the fruit
wait issue.description.table:0
wait issue.description.table:1
richstyle issue.description cell,intable,boldfont Fruit
richstyle issue.description cell,intable,bold,boldfont apples
richstyle issue.description cell,intable,link the orchard
richstyle issue.description cell,intable,plain pears
richstyle issue.description paragraph,plain After the table
$(light_and_dark $out/issue-table-1-read $out/issue-table-1-read-dark)
link issue.description the orchard
browser https://example.com/orchard
wider issue.description.table:1
wheel issue.description.table:1 400 0
scrolled issue.description.table:1 x
snapshot $out/issue-table-2-wide-scrolled
linedrag issue.description 1 3
snapshot $out/issue-table-3-selected
key cmd+c
pasteboard Fruit\tCount\tNotes\napples\t12\tfrom the orchard\npears\t7\t
pasteboard grid:\nFruit
wheel issue.description.table:0 0 200
scrolled issue.description.table:0 y
wheel issue.description.table:0 0 -2000
width 760
snapshot $out/issue-table-4-narrow
click issue.description.edit
focused issue.description.field
type issue.description.field Nothing to count.
click issue.description.save
gone issue.description.field
expect issue.description Nothing to count.
gone issue.description.table:0
gone issue.description.table:1
quit
SCRIPT
session
}

# ---- a table of an issue's text, edited in its grid ----
part_issue_table_edit() {
begin issue-table-edit
numbers_repo
# A description of two tables, the second's pipes lined up as no writer of the core lines them.
description='Before the tables.

| Fruit | Count |
|:------|------:|
| apples | 12 |
| pears | 7 |

Between the tables.

| Kept   | As   |
|--------|------|
| it     | was  |

After the tables.'
issue="$(git issue create -l todo -m "$description" "Edit the fruit" | sed -n 's/^Created issue //p')"
open_repo
# A paragraph edited and saved leaves both tables as they were read, byte for byte.
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
select sidebar.issues
select issue:$issue
expect issue.title Edit the fruit
wait issue.description.table:1
click issue.description.edit
focused issue.description.field
wait issue.description.field.table:1.cell:1.1
textafter issue.description.field Before the tables
typeat issue.description.field , counted
textline issue.description.field 1 Before the tables, counted.
click issue.description.save
gone issue.description.field
expect issue.description Before the tables, counted.
quit
SCRIPT
session
raw="$(git issue show "$issue" --raw)"
want="$(printf '%s' "$description" | sed 's/^Before the tables\.$/Before the tables, counted./')"
case "$raw" in *"$want"*) ;; *) echo "the tables were not kept byte for byte:"; echo "$raw"; false ;; esac
# The table is read and edited at the same widths and heights. A cell is edited, the bar's pop-up of
# the paragraph style Body and dimmed in it; Tab goes through the cells, each selected, and adds a
# row after the last; a column added from a cell's context menu, then deleted there; the first
# column centred from the Format menu; a text of two lines pasted into a cell as one. One undo goes
# back through the text and a cell, and a table's command; redo does it again. Delete at the start
# of the paragraph after a table selects it, and again deletes it, which undo takes back. Insert
# Table at the end puts a table whose first cell has the focus: Tab to the next cell, Return down a
# row, ⇧Tab back, ⇧Return a line broken within the cell, and Return out of the last row to a
# paragraph after it. Each key's effect is waited for before the next key.
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
select sidebar.issues
select issue:$issue
expect issue.title Edit the fruit
wait issue.description.table:0.cell:2.1
gridmark issue.description.table:0 fruit
click issue.description.edit
focused issue.description.field
wait issue.description.field.table:0.cell:2.1
gridsame issue.description.field.table:0 fruit
textfind issue.description.field apples
focused issue.description.field.table:0.cell:1.0
typeat issue.description.field.table:0.cell:1.0 apples and plums
is issue.description.field.table:0.cell:1.0 apples and plums
richstyle issue.description.field cell,intable,plain apples and plums
is issue.description.field.format.kind Body
disabled issue.description.field.format.kind
$(light_and_dark $out/issue-table-edit-1-cell $out/issue-table-edit-1-cell-dark)
key tab
focused issue.description.field.table:0.cell:1.1
key tab
focused issue.description.field.table:0.cell:2.0
key tab
focused issue.description.field.table:0.cell:2.1
key tab
focused issue.description.field.table:0.cell:3.0
typeat issue.description.field.table:0.cell:3.0 figs
key tab
focused issue.description.field.table:0.cell:3.1
typeat issue.description.field.table:0.cell:3.1 3
rightclick issue.description.field.table:0.cell:3.1
item menu.table.addRowAbove Add Row Above
item menu.table.addColumnAfter Add Column After
item menu.table.deleteColumn Delete Column
snapshot $out/issue-table-edit-2-menu
pick menu.table.addColumnAfter
focused issue.description.field.table:0.cell:3.2
typeat issue.description.field.table:0.cell:3.2 ripe
textfind issue.description.field and plums
menubarkey menubar.format.bold cmd+b
key cmd+b
richstyle issue.description.field intable,bold,boldfont and plums
menubar menubar.format.table.alignCenter
richstyle issue.description.field intable,bold,boldfont and plums
$(light_and_dark $out/issue-table-edit-3-added $out/issue-table-edit-3-added-dark)
textafter issue.description.field.table:0.cell:3.2 ripe
rightclick issue.description.field.table:0.cell:3.2
pick menu.table.deleteColumn
gone issue.description.field.table:0.cell:0.2
focused issue.description.field.table:0.cell:3.1
copytext from\nthe orchard
textafter issue.description.field.table:0.cell:2.0 pears
key cmd+v
is issue.description.field.table:0.cell:2.0 pearsfrom the orchard
textafter issue.description.field Between the tables
typeat issue.description.field , still
textline issue.description.field 3 Between the tables, still.
key cmd+z
textline issue.description.field 3 Between the tables.
key cmd+z
is issue.description.field.table:0.cell:2.0 pears
key cmd+z
wait issue.description.field.table:0.cell:0.2
key cmd+shift+z
gone issue.description.field.table:0.cell:0.2
textfind issue.description.field After the tables
key left
key delete
tableselected issue.description.field.table:1
key delete
gone issue.description.field.table:1
key cmd+z
wait issue.description.field.table:1
textafter issue.description.field After the tables.
menubar menubar.format.table.insert
focused issue.description.field.table:2.cell:0.0
typeat issue.description.field.table:2.cell:0.0 Name
key tab
focused issue.description.field.table:2.cell:0.1
typeat issue.description.field.table:2.cell:0.1 Value
key return
focused issue.description.field.table:2.cell:1.1
typeat issue.description.field.table:2.cell:1.1 42
key shift+tab
focused issue.description.field.table:2.cell:1.0
typeat issue.description.field.table:2.cell:1.0 a
key shift+return
textline issue.description.field.table:2.cell:1.0 2
typeat issue.description.field.table:2.cell:1.0 b
key return
focused issue.description.field
typeat issue.description.field The end.
$(light_and_dark $out/issue-table-edit-4-inserted $out/issue-table-edit-4-inserted-dark)
key cmd+return
gone issue.description.field
expect issue.description The end.
wait issue.description.table:2
quit
SCRIPT
session
raw="$(git issue show "$issue" --raw)"
want="$(printf '%s\n' 'Before the tables, counted.' '' '| Fruit | Count |' '| :---: | ---: |' \
    '| apples **and plums** | 12 |' '| pears | 7 |' '| figs | 3 |' '' 'Between the tables.' '' \
    '| Kept   | As   |' '|--------|------|' '| it     | was  |' '' 'After the tables.' '' '| Name | Value |' \
    '| --- | --- |' '| a<br>b | 42 |' '' 'The end.')"
case "$raw" in *"$want"*) ;; *) echo "the description is not as expected:"; echo "$raw"; false ;; esac
}

# ---- the references of an issue's text, drawn as chips ----
part_issue_references() {
begin issue-references
numbers_repo
created() { sed -n 's/^Created issue //p'; }
# Ada, the author of everything, has a login on the mirror's forge by a `[person]`.
printf '[mirror "github"]\n    url = github:ada/engine\n' > .gitissuez
printf '[person "ada"]\n    name = Ada Lovelace\n    email = ada@example.com\n    github = ada-l\n' >> .gitissuez
git add .gitissuez
git commit -q -m "Add the mirror"
spelled="$(git rev-parse HEAD~1)"
short="$(printf %.7s "$spelled")"
# numbers.txt modified: a change of the status, which the core knows without the area Files.
echo 401 >> numbers.txt
other="$(git issue create -l todo "Spell the numbers" | created)"
othershort="$(printf %.7s "$other")"
# A description that refers to the other issue in its heading and at the end of a paragraph long
# enough to wrap, to the commit, to the file in a paragraph, a list and a quote, and to Ada in a
# table's cell; and to what the window knows none of.
description="# Follows #$othershort

Ada changed "'`numbers.txt`'" in $short, and the words of this sentence go on for long enough that \
the line breaks well before its end, which refers to #$othershort

- In a list: "'`numbers.txt`'"

> In a quote: $short

Unknown: #fffffff, @nobody, "'`gone.txt`'" and fffffff.

| Who | What |
|---|---|
| @ada-l | "'`numbers.txt`'" |"
issue="$(git issue create -l todo -m "$description" "Refer to what is known" | created)"
open_repo
# The history is read first, which holds the commit. Each reference the core knows is a chip, what it
# knows none of text. The heading's chip selects the other issue; the file's shows it in the area
# Files; Tab from the words before the file's chip selects it, and the commit's next, which Return
# follows to the history; the cell's chip of Ada shows her commits. A drag over the heading and the
# paragraph copies the chips as their words.
cat > "$tmp/script" <<SCRIPT
rows changes.files 2
select sidebar.history
rows history.commits 3
select sidebar.issues
select issue:$issue
expect issue.title Refer to what is known
wait issue.description.table:0
richstyle issue.description heading1 Follows
richstyle issue.description paragraph,plain Ada changed
richstyle issue.description paragraph,plain Unknown: #fffffff, @nobody,
richstyle issue.description paragraph,code gone.txt
richstyle issue.description paragraph,plain and fffffff.
richstyle issue.description cell,intable,plain Who
$(light_and_dark $out/issue-references-1-read $out/issue-references-1-read-dark)
link issue.description #$othershort
expect issue.title Spell the numbers
select issue:$issue
expect issue.title Refer to what is known
link issue.description numbers.txt
wait files.name
expect files.name numbers.txt
select sidebar.issues
expect issue.title Refer to what is known
textfind issue.description Ada changed
key tab
key tab
key return
wait history.summary
expect history.summary Spell a number
rowselected commit:$spelled
select sidebar.issues
expect issue.title Refer to what is known
link issue.description @ada-l
expect history.authorFilter Commits by Ada Lovelace
select sidebar.issues
expect issue.title Refer to what is known
linedrag issue.description 1 2
snapshot $out/issue-references-3-selected
key cmd+c
pasteboard Follows #$othershort\nAda changed numbers.txt in $short,
width 760
snapshot $out/issue-references-2-narrow
quit
SCRIPT
session
}

# ---- a patch that is not applied, and an edit stop ----
part_patches() {
begin patches
numbers_repo
open_repo
# Three patches made from commits of a branch, the first two of which main's changes of the same
# lines keep from applying: `git am` stops at the first with nothing applied. The banner and the
# conflicts dialog say so, the dialog offers no continue, and skipping it stops at the second,
# which they then name; skipping that applies the third, which ends the `git am`.
before="$(git rev-parse HEAD)"
git checkout -q -b patched
sed -i '' 's/^3$/three/' numbers.txt
git commit -qam "Spell three"
sed -i '' 's/^100$/one hundred/' numbers.txt
git commit -qam "Spell one hundred"
sed -i '' 's/^300$/three hundred/' numbers.txt
git commit -qam "Spell three hundred"
git format-patch -q -3 -o "$tmp/patches"
git checkout -q main
git branch -q -D patched
sed -i '' 's/^3$/tres/; s/^100$/cien/' numbers.txt
git commit -qam "Tres"
git am -q "$tmp/patches"/*.patch > /dev/null 2>&1 || true
test -f .git/rebase-apply/applying
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
expect changes.banner The patch “Spell three” is not applied: skip it, or abort applying patches
click banner.conflicts
expect dialog.title Patch Not Applied
expect dialog.message None of the changes of “Spell three” are in main
expect conflicts.abort Abort Applying Patches
expect conflicts.skip Skip Patch
gone dialog.submit
gone conflicts.elsewhere
snapshot $out/14k-patch-not-applied
click conflicts.skip
# The next patch doesn't apply either: the skip is done, with no failure, the dialog stays, and it
# and the banner name that patch (ADR 0187).
expect dialog.message None of the changes of “Spell one hundred” are in main
expect dialog.title Patch Not Applied
expect changes.banner The patch “Spell one hundred” is not applied: skip it, or abort applying patches
gone dialog.error
gone dialog.submit
snapshot $out/14k-next-patch-not-applied
run test "\$(cat $tmp/repo/.git/rebase-apply/next)" = 2
click conflicts.skip
gone changes.banner
gone dialog.title
run test ! -e $tmp/repo/.git/rebase-apply
quit
SCRIPT
session
test "$(git log -2 --format=%s)" = "$(printf 'Spell three hundred\nTres')"
test "$(git status --porcelain)" = "?? new.txt"
# A rebase stopped at an `edit` step with a change in the working tree: continuing is withheld,
# and the continue button's help says why.
GIT_SEQUENCE_EDITOR="sed -i '' 1s/^pick/edit/" git rebase -q -i HEAD~1 2> /dev/null
test -f .git/rebase-merge/amend
echo edited >> numbers.txt
cat > "$tmp/script" <<SCRIPT
rows changes.files 2
expect changes.banner The rebase stopped so that you can change a commit
click banner.conflicts
expect dialog.title Resolve conflicts before Rebase
expect dialog.submit Continue Rebase
disabled dialog.submit
help dialog.submit Commit or discard your changes to tracked files to continue the rebase
# No file was conflicted: the dialog says nothing of resolving.
gone dialog.message
gone conflicts.elsewhere
snapshot $out/14l-edit-stop
click dialog.cancel
gone dialog.title
quit
SCRIPT
session
git checkout -q -- numbers.txt
git rebase --abort
git reset -q --hard "$before"
test "$(git status --porcelain)" = "?? new.txt"
# A restore of the stash that conflicts drops the stash and shows the changes, with no dialog, as
# GitHub Desktop does: the banner names the file left conflicted and opens the dialog, which has
# neither Abort nor Continue (ADR 0248); the file resolved, nothing is left.
sed -i '' 's/^3$/drei/' numbers.txt
git stash push -q -m '!!GitHub_Desktop<main>'
sed -i '' 's/^3$/trois/' numbers.txt
git commit -qam "Trois"
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
select sidebar.stash
expect stash.title Stashed Changes
click stash.restore
is changes.banner 1 conflicted file left
gone dialog.title
gone sidebar.stash
snapshot $out/14n-stash-restored-with-conflicts
click banner.conflicts
expect dialog.title Resolve conflicts
wait conflict.incoming:numbers.txt
gone conflicts.abort
gone dialog.submit
click conflict.incoming:numbers.txt
gone conflict.incoming:numbers.txt
click dialog.cancel
gone dialog.title
gone changes.banner
quit
SCRIPT
session
test -z "$(git stash list)"
grep -q '^drei$' numbers.txt
git reset -q --hard "$before"
test "$(git status --porcelain)" = "?? new.txt"
# A rebase that applies patches, stopped at a commit it can't apply with no file conflicted: the
# commit makes numbers.txt executable, and main deleted it. The banner and the dialog name the
# commit, and the dialog offers no continue. Skipping it stops at the next commit, which makes
# the file not executable again and can't be applied either: the skip is done, with no failure,
# and the dialog names that commit (ADR 0187). Skipping that one applies the last, which ends the
# rebase as `git rebase --skip` does.
git checkout -q -b executable
git update-index --chmod=+x -- numbers.txt
git commit -qm "Make numbers executable"
git checkout -q -- numbers.txt
git update-index --chmod=-x -- numbers.txt
git commit -qm "Make numbers not executable"
git checkout -q -- numbers.txt
echo e > e.txt
git add e.txt
git commit -qm "Add e"
git checkout -q main
git rm -q numbers.txt
git commit -qm "Delete numbers"
git checkout -q executable
git rebase -q --apply main > /dev/null 2>&1 || true
test -d .git/rebase-apply
test ! -f .git/rebase-apply/applying
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
expect changes.banner The commit “Make numbers executable” is not applied: skip it, or abort the rebase
click banner.conflicts
expect dialog.title Commit Not Applied
expect dialog.message None of the changes of “Make numbers executable” are in the base
expect conflicts.abort Abort Rebase
expect conflicts.skip Skip Commit
gone dialog.submit
gone conflicts.elsewhere
snapshot $out/14m-commit-not-applied
click conflicts.skip
expect dialog.message None of the changes of “Make numbers not executable” are in the base
expect dialog.title Commit Not Applied
expect changes.banner The commit “Make numbers not executable” is not applied: skip it, or abort the rebase
gone dialog.error
gone dialog.submit
snapshot $out/14m-next-commit-not-applied
run test "\$(cat $tmp/repo/.git/rebase-apply/next)" = 2
click conflicts.skip
gone changes.banner
gone dialog.title
run test ! -e $tmp/repo/.git/rebase-apply
quit
SCRIPT
session
test "$(git branch --show-current)" = "executable"
test "$(git log --format=%s main..HEAD)" = "Add e"
test "$(git rev-parse HEAD~1)" = "$(git rev-parse main)"
test "$(git status --porcelain)" = "?? new.txt"
git checkout -q main
git branch -q -D executable
git reset -q --hard "$before"
test "$(git status --porcelain)" = "?? new.txt"
# A `git am` given up at a patch that is not applied: the abort asks first, and leaves main where
# the `git am` began.
sed -i '' 's/^3$/tres/; s/^100$/cien/' numbers.txt
git commit -qam "Tres"
tres="$(git rev-parse HEAD)"
git am -q "$tmp/patches"/*.patch > /dev/null 2>&1 || true
test -f .git/rebase-apply/applying
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
click banner.conflicts
expect dialog.title Patch Not Applied
click conflicts.abort
expect dialog.title Abort Applying Patches
click dialog.submit
gone changes.banner
gone dialog.title
run test ! -e $tmp/repo/.git/rebase-apply
quit
SCRIPT
session
test "$(git rev-parse HEAD)" = "$tres"
test "$(git status --porcelain)" = "?? new.txt"
git reset -q --hard "$before"
# A `git am --3way` of two patches, each of a file main changed too, stops at the conflict of the
# first: the patch's side taken, which is its whole file, and the series continued, it stops at
# the conflict of the second, in the other file, which the banner and the dialog then hold
# (ADR 0187); that one resolved and continued, the series ends.
printf 'a\nb\nc\n' > words.txt
git add words.txt
git commit -qm "Add words"
git checkout -q -b series
sed -i '' 's/^3$/three/' numbers.txt
git commit -qam "Spell three"
sed -i '' 's/^b$/bee/' words.txt
git commit -qam "Spell b"
git format-patch -q -2 -o "$tmp/series"
git checkout -q main
git branch -q -D series
sed -i '' 's/^3$/tres/' numbers.txt
sed -i '' 's/^b$/be/' words.txt
git commit -qam "Tres y be"
git am -q --3way "$tmp/series"/*.patch > /dev/null 2>&1 || true
test -f .git/rebase-apply/applying
cat > "$tmp/script" <<SCRIPT
rows changes.files 2
expect changes.banner Resolve 1 conflicted file to continue applying patches
click banner.conflicts
expect dialog.title Resolve conflicts before Applying Patches
wait conflict.incoming:numbers.txt
click conflict.incoming:numbers.txt
gone conflict.incoming:numbers.txt
expect dialog.submit Continue Applying Patches
click dialog.submit
wait conflict.incoming:words.txt
expect changes.banner Resolve 1 conflicted file to continue applying patches
gone dialog.error
run test "\$(cat $tmp/repo/.git/rebase-apply/next)" = 2
snapshot $out/14k-next-patch-conflicted
click conflict.incoming:words.txt
gone conflict.incoming:words.txt
click dialog.submit
gone changes.banner
gone dialog.title
run test ! -e $tmp/repo/.git/rebase-apply
quit
SCRIPT
session
test "$(git log -3 --format=%s)" = "$(printf 'Spell b\nSpell three\nTres y be')"
test "$(sed -n 3p numbers.txt)$(sed -n 2p words.txt)" = "threebee"
test "$(git status --porcelain)" = "?? new.txt"
git reset -q --hard "$before"
# A rebase that applies patches given up at a commit that is not applied: the abort asks first,
# and leaves the branch where the rebase began.
git checkout -q -b executable
git update-index --chmod=+x -- numbers.txt
git commit -qm "Make numbers executable"
git checkout -q -- numbers.txt
began="$(git rev-parse HEAD)"
git checkout -q main
git rm -q numbers.txt
git commit -qm "Delete numbers"
git checkout -q executable
git rebase -q --apply main > /dev/null 2>&1 || true
test -d .git/rebase-apply
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
click banner.conflicts
expect dialog.title Commit Not Applied
click conflicts.abort
expect dialog.title Abort Rebase
click dialog.submit
gone changes.banner
gone dialog.title
run test ! -e $tmp/repo/.git/rebase-apply
quit
SCRIPT
session
test "$(git branch --show-current)" = "executable"
test "$(git rev-parse HEAD)" = "$began"
test "$(git status --porcelain)" = "?? new.txt"
git checkout -q main
git branch -q -D executable
git reset -q --hard "$before"
# A rebase that applies patches and takes a white space error for a failure
# (`--whitespace=error`) stops at a commit that adds a line with a trailing space, with nothing
# conflicted: skipping it ends the rebase, the branch then main's.
git checkout -q -b spaced
sed -i '' 's/^3$/three /' numbers.txt
git commit -qam "Spell three with a space"
git checkout -q main
echo z > z.txt
git add z.txt
git commit -qm "Add z"
git checkout -q spaced
git rebase -q --apply --whitespace=error main > /dev/null 2>&1 || true
test -d .git/rebase-apply
test -z "$(git diff --name-only --diff-filter=U)"
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
expect changes.banner The commit “Spell three with a space” is not applied: skip it, or abort the rebase
click banner.conflicts
expect dialog.title Commit Not Applied
expect dialog.message None of the changes of “Spell three with a space” are in the base
gone dialog.submit
click conflicts.skip
gone changes.banner
gone dialog.title
run test ! -e $tmp/repo/.git/rebase-apply
quit
SCRIPT
session
test "$(git branch --show-current)" = "spaced"
test "$(git rev-parse HEAD)" = "$(git rev-parse main)"
test "$(git status --porcelain)" = "?? new.txt"
git checkout -q main
git branch -q -D spaced
git reset -q --hard "$before"
# A rebase that applies patches whose next commit adds a file that is in the way, not tracked:
# the first commit's conflict is resolved to its side and continued in a terminal, and the rebase
# stops at the commit that adds x.txt, not applied. Skipping it drops the commit and keeps the
# file.
git checkout -q -b adds
sed -i '' 's/^3$/three/' numbers.txt
git commit -qam "Spell three"
echo x > x.txt
git add x.txt
git commit -qm "Add x"
git checkout -q main
sed -i '' 's/^3$/tres/' numbers.txt
git commit -qam "Tres"
git checkout -q adds
git rebase -q --apply main > /dev/null 2>&1 || true
echo mine > x.txt
git checkout -q --theirs -- numbers.txt
git add numbers.txt
git rebase --continue > /dev/null 2>&1 || true
test -d .git/rebase-apply
test "$(cat .git/rebase-apply/next)" = 2
cat > "$tmp/script" <<SCRIPT
rows changes.files 2
expect changes.banner The commit “Add x” is not applied: skip it, or abort the rebase
click banner.conflicts
expect dialog.title Commit Not Applied
expect dialog.message None of the changes of “Add x” are in the base
gone dialog.submit
snapshot $out/14m-file-in-the-way
click conflicts.skip
gone changes.banner
gone dialog.title
run test ! -e $tmp/repo/.git/rebase-apply
quit
SCRIPT
session
test "$(git branch --show-current)" = "adds"
test "$(git log --format=%s main..HEAD)" = "Spell three"
test "$(cat x.txt)" = "mine"
test "$(git status --porcelain)" = "$(printf '?? new.txt\n?? x.txt')"
rm x.txt
git checkout -q main
git branch -q -D adds
git reset -q --hard "$before"
test "$(git status --porcelain)" = "?? new.txt"
# A rebase stopped at a conflict whose markers are edited out in an editor: the file is resolved
# with no side taken, the banner says all are, and Continue adds it as it is and ends the rebase,
# as GitHub Desktop's continue stages it.
git checkout -q -b spelled
sed -i '' 's/^3$/three/' numbers.txt
git commit -qam "Spell three"
git checkout -q main
sed -i '' 's/^3$/tres/' numbers.txt
git commit -qam "Tres"
git checkout -q spelled
git rebase -q main > /dev/null 2>&1 || true
test -d .git/rebase-merge
cat > "$tmp/script" <<SCRIPT
rows changes.files 2
# HEAD is detached while the rebase waits: the label names the branch it rebases.
expect changes.branchLabel Rebasing spelled
expect changes.banner Resolve 1 conflicted file to continue the rebase
click banner.conflicts
expect dialog.title Resolve conflicts before Rebase
wait conflict.head:numbers.txt
disabled dialog.submit
click dialog.cancel
gone dialog.title
run sed -i '' -e '/^<<<<<<< /,/^=======$/d' -e '/^>>>>>>> /d' $tmp/repo/numbers.txt
activate
expect changes.banner All conflicts are resolved: continue the rebase
click banner.conflicts
wait resolved:numbers.txt
expect resolved.state:numbers.txt No conflicts remaining
gone resolved.undo:numbers.txt
gone conflict.head:numbers.txt
wait dialog.submit
snapshot $out/14o-resolved-by-hand
click dialog.submit
gone dialog.title
gone changes.banner
run test ! -e $tmp/repo/.git/rebase-merge
quit
SCRIPT
session
test "$(git branch --show-current)" = "spelled"
test "$(git log -1 --format=%s)" = "Spell three"
test "$(git rev-parse HEAD~1)" = "$(git rev-parse main)"
test "$(git show HEAD:numbers.txt | sed -n 3p)" = "three"
test "$(git status --porcelain)" = "?? new.txt"
git checkout -q main
git branch -q -D spelled
git reset -q --hard "$before"
test "$(git status --porcelain)" = "?? new.txt"
}

# ---- dialogs, menus, the toolbar and activity ----
part_dialogs() {
begin dialogs
numbers_repo
open_repo
# A branch whose changes of two lines conflict with main's, for a merge that stops.
git checkout -q -b other
sed -i '' 's/^1$/one/; s/^300$/three hundred/' numbers.txt
git commit -qam "One"
git checkout -q main
sed -i '' 's/^1$/uno/; s/^300$/trescientos/' numbers.txt
git commit -qam "Uno"
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
# The menu bar's shortcuts: the history, the changes, the settings and the about dialog.
key cmd+2
wait history.commits
key cmd+1
wait changes.files
key cmd+,
keytitle Integrations
expect field:editor Default
snapshot $out/9-settings
key cmd+w
gone field:editor
send app.about.open
expect about.name GitDesk
expect about.version Version $version
snapshot $out/9-about
key cmd+w
gone about.name
# The sidebar and the changes follow the repository: a branch git switches to is marked and
# named in them, and so is the one it switches back to.
run git -C $tmp/repo checkout -q -b aside
wait sidebar.refs/heads/aside.current
expect changes.branchLabel Branch: aside
snapshot $out/9-sidebar
run git -C $tmp/repo checkout -q main && git -C $tmp/repo branch -q -D aside
wait sidebar.refs/heads/main.current
gone sidebar.refs/heads/aside
expect changes.branchLabel Branch: main
# Without a remote, the remote's button asks for one, and has no menu.
help sidebar.history Show the history
help toolbar.remote Add the URL of a remote
gone toolbar.remoteMenu
click toolbar.remote
expect dialog.title Repository Settings
wait field:remoteUrl
click dialog.cancel
gone dialog.title
# A merge that stops on a conflict, its dialog, the banner, and giving it up, which asks first.
send branch.merge.open
expect dialog.title Merge into main
click branch:other
expect dialog.status There will be 1 conflicted file when merging other into main
snapshot $out/10-merge
click dialog.submit
expect dialog.title Resolve conflicts before Merge
wait conflict:numbers.txt
expect conflict.sides:numbers.txt Modified on main and on other
is conflict.marked:numbers.txt 2 conflicts
# The count is at the trailing end of the name's line, however the row's buttons lay it out.
trailing conflict.marked:numbers.txt conflict.heading:numbers.txt
expect conflict.head:numbers.txt Use the modified file from main
expect conflict.incoming:numbers.txt Use the modified file from other
expect conflicts.elsewhere Resolve the files with your tool of choice
# Continuing is withheld while the file is conflicted, and its button's help says why.
help dialog.submit Resolve 1 conflicted file first
wait conflict.openDefault:numbers.txt
wait conflict.reveal:numbers.txt
snapshot $out/11-conflicts
# The markers of the first conflict edited out, then all of them: the row counts what is left, as
# GitHub Desktop does. The first conflict is lines 1 to 5: its markers, main's line and other's.
run sed -i '' -e '1d;3,5d' $tmp/repo/numbers.txt
activate
is conflict.marked:numbers.txt 1 conflict
trailing conflict.marked:numbers.txt conflict.heading:numbers.txt
snapshot $out/11c-conflicts-one-left
# With none left the file is resolved, as GitHub Desktop has it: a resolved row with no undo, and
# continuing is offered.
run sed -i '' -e '/^<<<<<<< /d' -e '/^=======$/,/^>>>>>>> /d' $tmp/repo/numbers.txt
activate
wait resolved:numbers.txt
expect resolved.state:numbers.txt No conflicts remaining
gone resolved.undo:numbers.txt
gone conflict.head:numbers.txt
expect dialog.message All conflicted files have been resolved
gone conflicts.elsewhere
wait dialog.submit
snapshot $out/11d-conflicts-none-left
# The markers written back, as git checks the file out with them: it is conflicted again.
run git -C $tmp/repo checkout -q -m -- numbers.txt
activate
wait conflict.head:numbers.txt
is conflict.marked:numbers.txt 2 conflicts
gone resolved:numbers.txt
disabled dialog.submit
# A side taken: the file is a row of its own under the conflicted ones, whose undo makes it
# conflicted again.
click conflict.head:numbers.txt
wait resolved:numbers.txt
expect resolved.state:numbers.txt Resolved
expect resolved.undo:numbers.txt Undo
gone conflict.head:numbers.txt
expect dialog.message All conflicted files have been resolved
gone conflicts.elsewhere
snapshot $out/11b-resolved
click resolved.undo:numbers.txt
wait conflict.head:numbers.txt
expect conflict.sides:numbers.txt Modified on main and on other
is conflict.marked:numbers.txt 2 conflicts
trailing conflict.marked:numbers.txt conflict.heading:numbers.txt
gone resolved:numbers.txt
click dialog.cancel
expect changes.banner Resolve 1 conflicted file to continue the merge
snapshot $out/12-banner
click banner.conflicts
wait conflicts.abort
click conflicts.abort
expect dialog.title Abort Merge
click dialog.submit
gone changes.banner
gone dialog.title
# A branch that deleted the file main changed: its row says so, and words that side by it.
run git -C $tmp/repo checkout -q -b gone main~1 && git -C $tmp/repo rm -q numbers.txt
run git -C $tmp/repo -c user.name=Test -c user.email=t@example.com commit -qm "Delete numbers"
run git -C $tmp/repo checkout -q main
wait sidebar.refs/heads/main.current
send branch.merge.open
expect dialog.title Merge into main
click branch:gone
click dialog.submit
expect dialog.title Resolve conflicts before Merge
expect conflict.sides:numbers.txt Modified on main, deleted on gone
expect conflict.head:numbers.txt Use the modified file from main
expect conflict.incoming:numbers.txt Delete the file, as gone did
# A side deleted the file: it has no markers to count.
gone conflict.marked:numbers.txt
snapshot $out/11a-conflict-deleted
# The side that deleted the file taken, and undone: the conflict is made again.
click conflict.incoming:numbers.txt
wait resolved.undo:numbers.txt
click resolved.undo:numbers.txt
wait conflict.incoming:numbers.txt
expect conflict.sides:numbers.txt Modified on main, deleted on gone
click conflicts.abort
expect dialog.title Abort Merge
click dialog.submit
gone changes.banner
gone dialog.title
run git -C $tmp/repo branch -q -D gone
# A branch main has every commit of: the merge and the rebase dialogs say main is up to date with
# it, and their primary buttons are off; a branch that brings commits turns them on again.
run git -C $tmp/repo branch -q older main~1
wait sidebar.refs/heads/older
send branch.merge.open
expect dialog.title Merge into main
click branch:older
expect dialog.status main is already up to date with older
disabled dialog.submit
snapshot $out/10a-merge-up-to-date
click branch:other
wait dialog.submit
click dialog.cancel
gone dialog.title
send branch.rebase.open
expect dialog.title Rebase main
click branch:older
expect dialog.status main is already up to date with older
disabled dialog.submit
snapshot $out/10b-rebase-up-to-date
click branch:other
wait dialog.submit
click dialog.cancel
gone dialog.title
run git -C $tmp/repo branch -q -D older
# A commit and its undo, which asks first.
rows changes.files 1
type commit.summary Add new
click commit.submit
rows changes.files 0
wait commit.undo
click commit.undo
expect dialog.title Undo Commit
snapshot $out/13-undo
click dialog.cancel
gone dialog.title
click commit.undo
expect dialog.title Undo Commit
click dialog.submit
rows changes.files 1
expect commit.summary Add new
# The menu of a file: discarding asks first.
rightclick file:new.txt
pick menu.discard
expect dialog.title Discard Changes
snapshot $out/14-discard
# No button of a destructive confirmation is the default: Return discards nothing.
key return
expect dialog.title Discard Changes
click dialog.cancel
gone dialog.title
# Without a remote, the default branch has its mark, and no branch is published.
sidebarwidth 280
expect sidebar.refs/heads/main.default Default
expect sidebar.refs/heads/main.notPublished Not published
sidebarwidth 200
# The Branch menu merges into the current branch, and makes a new branch by ⇧⌘N; the changes come
# along.
menubartitle menubar.branch.merge.open Merge into Current Branch
menubartitle menubar.branch.new.open New Branch
key cmd+shift+n
expect dialog.title Create a Branch
type field:name feature
snapshot $out/16-branch
click dialog.submit
expect dialog.title Switch Branch
label dialog.choices What would you like to do with them?
snapshot $out/17-switch
click choice:1
click dialog.submit
wait sidebar.refs/heads/feature.current
expect changes.branchLabel Branch: feature
# Deleting the branch asks first.
send branch.delete.open
expect dialog.title Delete Branch
snapshot $out/18-delete
click dialog.cancel
gone dialog.title
# A remote that takes its time: publishing the branch runs beside the user, and is cancelled.
run git -C $tmp/repo config protocol.ext.allow always && git -C $tmp/repo remote add origin 'ext::sleep 5'
activate
click toolbar.remote
wait activity.cancel
expect activity.doing Publishing
# The remote's button says which call runs, and its help to hang on.
expect toolbar.remote Publishing branch
help toolbar.remote Hang on
snapshot $out/19-activity
click activity.cancel
gone activity
quit
SCRIPT
session
test "$(git branch --show-current)" = "feature"
test -z "$(git status --porcelain --untracked-files=no | grep -v '^A  new.txt$')"
}

# ---- the marks of conflicted and resolved files in the list of changes ----
part_conflict_marks() {
begin conflict-marks
numbers_repo
open_repo
# A merge stopped on two conflicted files, letters.txt and numbers.txt, waits as the app starts.
seq 1 20 > letters.txt
git add letters.txt
git commit -qm "Add letters"
git checkout -q -b other
sed -i '' 's/^1$/one/' numbers.txt letters.txt
git commit -qam "One"
git checkout -q main
sed -i '' 's/^1$/uno/' numbers.txt letters.txt
git commit -qam "Uno"
git merge -q other > /dev/null 2>&1 || true
test -f .git/MERGE_HEAD
cat > "$tmp/script" <<SCRIPT
rows changes.files 3
expect changes.banner Resolve 2 conflicted files to continue the merge
# A conflicted file is marked so, as GitHub Desktop marks it, in words beside its symbol.
label file.kind:letters.txt Conflicted
help file.kind:letters.txt Conflicted
label file.kind:numbers.txt Conflicted
label file.kind:new.txt New
# The side of other taken for letters.txt: it is resolved, and numbers.txt conflicted still.
click banner.conflicts
expect dialog.title Resolve conflicts before Merge
click conflict.incoming:letters.txt
wait resolved:letters.txt
click dialog.cancel
gone dialog.title
label file.kind:letters.txt Resolved
help file.kind:letters.txt Resolved
label file.kind:numbers.txt Conflicted
snapshot $out/11e-conflicted-and-resolved
# The markers of numbers.txt edited out: it is resolved by hand, and marked so too.
run sed -i '' -e '/^<<<<<<< /d' -e '/^=======$/,/^>>>>>>> /d' $tmp/repo/numbers.txt
activate
label file.kind:numbers.txt Resolved
label file.kind:letters.txt Resolved
expect changes.banner All conflicts are resolved: continue the merge
quit
SCRIPT
session
git merge --abort
test "$(git status --porcelain)" = "?? new.txt"
}

# ---- the remote, the menus Repository and Branch, a commit and the stash ----
part_remote() {
begin remote
numbers_repo
open_repo
# The branch feature, which adds new.txt, is published to a remote on the disk, and main moves
# on, for a rebase that rewrites what was pushed.
git checkout -q -b feature
git add new.txt
git commit -qm "Add new"
git init -q --bare "$tmp/remote.git"
git remote add origin "$tmp/remote.git"
git push -q -u origin main feature
git checkout -q main
echo moved > moved.txt
git add moved.txt
git commit -qm "Main moves"
git checkout -q feature
main="$(git rev-parse main)"
cat > "$tmp/script" <<SCRIPT
rows changes.files 0
# The remote's button, its menu, and the label of the last fetch: the repository has none yet.
expect toolbar.remote Fetch
expect toolbar.remote.fetched Never fetched
help toolbar.remote Fetch the latest changes from origin
help toolbar.remoteMenu More actions of the remote
snapshot $out/20-remote
click toolbar.remoteMenu
menu 1
pick menu.fetch
expect toolbar.remote.fetched Last fetched just now
# A branch's own menu, from its row; the default branch, published, has its mark and no other.
sidebarwidth 280
expect sidebar.refs/heads/main.default Default
gone sidebar.refs/heads/main.notPublished
sidebarwidth 200
# Check Out and Check Out in New Worktree…, Rename…, Copy Branch Name, Pin, Parent Branch and Export
# as ZIP…: no Delete… for the default branch.
rightclick sidebar.refs/heads/main
menu 8
item menu.checkOut Check Out
item menu.renameBranch Rename
closemenu
# Branch › Rebase Current Branch, by its shortcut: the upstream holds "Add new", which the rebase
# writes again, so it asks first, with the box that turns Settings › Prompts › Force pushing off.
key cmd+shift+e
expect dialog.title Rebase feature
click branch:main
wait dialog.submit
snapshot $out/21-rebase
click dialog.submit
expect dialog.title Rebase Will Require Force Push
expect dialog.submit Begin Rebase
expect dialog.dontShowAgain Do not show this message again
state dialog.dontShowAgain off
click dialog.dontShowAgain
state dialog.dontShowAgain on
snapshot $out/22-force-push
click dialog.submit
gone dialog.title
run grep -Eq '"forcePushing": ?false' $tmp/state/state.json
# The branch and its remote diverged: the badge counts both, and the menu offers a force push.
wait toolbar.remote.badge
snapshot $out/23-diverged
click toolbar.remoteMenu
menu 2
closemenu
# The history: a commit selected, with its details, its files and the diff of one.
select sidebar.history
expect history.title feature
wait history.count
click commit:$main
expect history.summary Main moves
expect history.sha $(printf %.7s "$main")
expect history.author Ada Lovelace
expect history.email ada@example.com
expect history.initials AL
expect initials:$main AL
rows history.files 1
is history.filesLabel 1 changed file
click commitFile:moved.txt
rows diff.lines 2
expect diff.name:moved.txt moved.txt
snapshot $out/24-commit
# A committed file's menu: copying its path, opening it and showing its history.
rightclick commitFile:moved.txt
menu 7
item menu.copyRelativePath
item menu.openInEditor
item menu.fileHistory Show File History
closemenu
# The menu of the gutter of the commit's diff copies the commit's sha (onto the user's clipboard).
run printf nothing | pbcopy
rightgutter diff.lines 1
menu 1
item menu.copySha Copy SHA
pick menu.copySha
holds test "\$(pbpaste)" = $main
# A commit's menu: a tag of the commit, which its menu then deletes.
rightclick commit:$main
pick menu.createTag
expect dialog.title Create a Tag
type field:name v1
click dialog.submit
gone dialog.title
wait tag:v1
# The tag waits for the next push: the remote's badge counts it with the commits ahead, beside
# the one behind (docs/adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md).
is toolbar.remote.badge 3↑ 1↓
snapshot $out/24a-tag-waits
rightclick commit:$main
item menu.deleteTag
closemenu
# The menu of the gutter of the commit's diff copies its tag too.
click commitFile:moved.txt
rows diff.lines 2
run printf nothing | pbcopy
rightgutter diff.lines 1
menu 2
item menu.copyTag Copy Tag
pick menu.copyTag
holds test "\$(pbpaste)" = v1
# Branch › Stash All Changes, View › Stashed Changes by its shortcut and the sidebar's row, which
# shows while there is a stash, and restoring them; the badge of Changes counts the changed files.
run echo more >> $tmp/repo/moved.txt
activate
menubar menubar.area.select.changes
rows changes.files 1
is sidebar.changes.badge 1
gone sidebar.stash
menubar menubar.changes.stashAll
rows changes.files 0
gone sidebar.changes.badge
wait sidebar.stash
help sidebar.stash Show the changes stashed on the current branch
key cmd+4
expect stash.title Stashed Changes
select sidebar.changes
rows changes.files 0
select sidebar.stash
expect stash.title Stashed Changes
rows stash.files 1
click stashFile:moved.txt
rows diff.lines 3
snapshot $out/25-stash
# Stashing again, where the branch has a stash, asks to overwrite it; the new stash takes its place
# (docs/adr/0247-a-stash-is-of-the-branch-it-was-made-on-as-github-desktop-marks-it.md).
select sidebar.changes
run echo again >> $tmp/repo/moved.txt
activate
rows changes.files 1
menubar menubar.changes.stashAll
expect dialog.title Overwrite Stash?
expect dialog.submit Overwrite
snapshot $out/25b-overwrite-stash
click dialog.submit
gone dialog.title
rows changes.files 0
# A switch over a change says under "Leave my changes…" that the branch's stash is overwritten, and
# not under the other choice; cancelled, nothing changes.
run echo note > $tmp/repo/note.txt
activate
rows changes.files 1
doubleclick sidebar.refs/heads/main
expect dialog.title Switch Branch
expect dialog.warning Your current stash will be overwritten by creating a new stash
snapshot $out/25c-switch-over-stash
click choice:1
gone dialog.warning
click choice:0
wait dialog.warning
click dialog.cancel
gone dialog.title
run rm $tmp/repo/note.txt
activate
select sidebar.changes
rows changes.files 0
select sidebar.stash
rows stash.files 1
click stash.restore
rows changes.files 1
gone sidebar.stash
# A file in a folder: the folder and the name apart.
run mkdir $tmp/repo/docs && echo notes > $tmp/repo/docs/notes.txt
activate
rows changes.files 2
expect file.folder:docs/notes.txt docs/
expect file:docs/notes.txt notes.txt
click file:docs/notes.txt
expect diff.name.folder:docs/notes.txt docs/
snapshot $out/26-folder
quit
SCRIPT
session
git merge-base --is-ancestor main feature
test "$(git tag -l)" = "v1"
test -z "$(git stash list)"
test "$(git status --porcelain)" = "$(printf ' M moved.txt\n?? docs/')"
}

# ---- a file stashed alone, and a file of the stash restored ----
part_stash_files() {
begin stash-files
numbers_repo
echo more >> numbers.txt
open_repo
# A changed file's menu stashes the untracked new.txt alone, numbers.txt left; Branch › Stash File
# then stashes numbers.txt, selected, in place of the branch's stash once asked. The stash's file's
# menu and Branch › Restore File bring numbers.txt back and keep the stash, and again git refuses
# it, the file changed there, in an error dialog with git's words (docs/decisions.md).
cat > "$tmp/script" <<SCRIPT
rows changes.files 2
rightclick file:new.txt
item menu.stashFile Stash File
snapshot $out/25d-stash-file-menu
pick menu.stashFile
rows changes.files 1
wait sidebar.stash
holds test "\$(git -C $tmp/repo stash show --include-untracked --name-only)" = new.txt
click file:numbers.txt
menubar menubar.changes.file.stash
expect dialog.title Overwrite Stash?
click dialog.submit
gone dialog.title
rows changes.files 0
select sidebar.stash
expect stash.title Stashed Changes
rows stash.files 1
rightclick stashFile:numbers.txt
item menu.restoreFile Restore File
snapshot $out/25e-restore-file-menu
pick menu.restoreFile
wait sidebar.changes.badge
is sidebar.changes.badge 1
expect stash.title Stashed Changes
snapshot $out/25f-file-restored
click stashFile:numbers.txt
menubar menubar.stashFile.restore
expect dialog.title Couldn't Restore the File
expect error.cause patch does not apply
snapshot $out/25g-restore-refused
click dialog.submit
gone dialog.title
expect stash.title Stashed Changes
quit
SCRIPT
session
test "$(git stash list | wc -l | tr -d ' ')" = 1
test "$(git stash show --include-untracked --name-only)" = numbers.txt
test "$(git status --porcelain)" = " M numbers.txt"
# Branch › Stash Checked Files is dimmed while every box is checked. With numbers.txt unchecked, a
# changed file's menu has it beside Stash File, and it stashes a.txt and b.txt, which git doesn't
# track, in place of the branch's stash once asked, numbers.txt left.
echo a > a.txt
echo b > b.txt
cat > "$tmp/script" <<SCRIPT
rows changes.files 3
menubardisabled menubar.changes.stashChecked
click include:numbers.txt
state include:numbers.txt off
rightclick file:a.txt
item menu.stashChecked Stash Checked Files
snapshot $out/25h-stash-checked-menu
pick menu.stashChecked
expect dialog.title Overwrite Stash?
click dialog.submit
gone dialog.title
rows changes.files 1
holds test "\$(git -C $tmp/repo stash show --include-untracked --name-only | tr '\n' ' ')" = "a.txt b.txt "
snapshot $out/25i-checked-stashed
quit
SCRIPT
session
test "$(git stash list | wc -l | tr -d ' ')" = 1
test "$(git status --porcelain)" = " M numbers.txt"
}

# ---- Git LFS ----
part_lfs() {
begin lfs
numbers_repo
printf 'one\0two\n' > cover.psd
open_repo
# A changed file's menu tracks every *.psd with Git LFS, in a home whose git's config has none of
# its filters; Branch names the item for the file selected as its menu does, Untrack once
# .gitattributes tracks it, and the menu untracks it again (docs/decisions.md).
cat > "$tmp/script" <<SCRIPT
rows changes.files 2
rightclick file:cover.psd
item menu.lfs Track with Git LFS
item menu.lfsExtension Track All *.psd Files with Git LFS
snapshot $out/44a-lfs-menu
pick menu.lfsExtension
rows changes.files 3
holds test "\$(cat $tmp/repo/.gitattributes)" = "*.psd filter=lfs diff=lfs merge=lfs -text"
click file:cover.psd
menubartitle menubar.changes.file.lfsExtension Untrack All *.psd Files from Git LFS
menubarmenu Branch
item menubar.changes.file.lfs Track with Git LFS
snapshot $out/44b-lfs-menubar
closemenu
rightclick file:cover.psd
item menu.lfsExtension Untrack All *.psd Files from Git LFS
pick menu.lfsExtension
holds test -z "\$(cat $tmp/repo/.gitattributes)"
quit
SCRIPT
session
# The repository got Git LFS's hooks; its filters are handed to git, and written into no config.
test -f .git/hooks/pre-push
test -z "$(git config --get filter.lfs.process)"
# Opened with the system's search path alone, as from the Finder, GitDesk runs the Git LFS it
# carries (docs/adr/0301-git-lfs-is-shipped-with-the-app.md): the menu tracks the file, and its
# commit stores it with Git LFS.
cat > "$tmp/script" <<SCRIPT
rightclick file:cover.psd
pick menu.lfs
rows changes.files 3
holds test "\$(cat $tmp/repo/.gitattributes)" = "cover.psd filter=lfs diff=lfs merge=lfs -text"
type commit.summary Add the cover
click commit.submit
expect commit.last Committed: Add the cover
snapshot $out/44c-lfs-committed
quit
SCRIPT
(export PATH=/usr/bin:/bin:/usr/sbin:/sbin; session)
test "$(git cat-file -p HEAD:cover.psd | head -n 1)" = "version https://git-lfs.github.com/spec/v1"
# Changed, its diff says it is stored with Git LFS, with the old size and the new one, in place of
# the lines of its pointer.
printf 'one\0two\0three\n' > cover.psd
cat > "$tmp/script" <<SCRIPT
click file:cover.psd
expect diff.placeholder This file is stored with Git LFS
expect diff.placeholder Size: 8 B → 14 B
snapshot $out/44d-lfs-diff
quit
SCRIPT
(export PATH=/usr/bin:/bin:/usr/sbin:/sbin; session)
}

# ---- the diff and merge tools ----
part_diff_tools() {
begin diff-tools
numbers_repo
echo more >> numbers.txt
# c.txt conflicted by a merge of other, which changed it as main did.
echo base > c.txt
git add c.txt
git commit -qm "Add c"
git checkout -qb other
echo other > c.txt
git commit -qam "Other c"
git checkout -q main
echo main > c.txt
git commit -qam "Main c"
git merge -q other > /dev/null 2>&1 || true
test "$(git diff --name-only --diff-filter=U)" = c.txt
# A Visual Studio Code of the part's own, first on the search path, which notes what git hands it.
# As a merge tool it waits for the script to close it, and saves the file merged.
mkdir "$tmp/bin"
cat > "$tmp/bin/code" <<CODE
#!/bin/sh
echo "\$*" >> "$tmp/code.log"
if [ "\$2" = --merge ]; then
    touch "$tmp/merging"
    while [ ! -f "$tmp/close" ]; do sleep 0.1; done
    echo merged > "\$6"
fi
CODE
chmod +x "$tmp/bin/code"
export PATH="$tmp/bin:$PATH"
open_repo
# The settings' Integrations list the tools installed after None, and name the tool chosen. A
# changed file's menu and File › Open File in Diff Tool hand git the change, which starts the tool
# beside the app; the conflicts dialog's Open in Merge Tool… waits while the tool is open, and git
# adds the file it saved (docs/decisions.md).
cat > "$tmp/script" <<SCRIPT
rows changes.files 3
appearance light
key cmd+,
keytitle Integrations
expect field:diffTool None
expect field:mergeTool None
option field:diffTool Visual Studio Code
option field:mergeTool Visual Studio Code
choose field:diffTool Visual Studio Code
choose field:mergeTool Visual Studio Code
holds grep -q '"vscode"' $tmp/state/state.json
snapshot $out/26a-settings-tools
key cmd+w
wait changes.filesLabel
rightclick file:numbers.txt
item menu.openInDiffTool Open in Diff Tool
snapshot $out/26b-diff-tool-menu
pick menu.openInDiffTool
holds grep -qs -- '--wait --diff .*numbers.txt' $tmp/code.log
click file:new.txt
menubartitle menubar.file.openInDiffTool Open File in Diff Tool
menubar menubar.file.openInDiffTool
holds grep -qs -- '--wait --diff /dev/null new.txt' $tmp/code.log
click banner.conflicts
expect dialog.title Resolve conflicts before Merge
expect conflict.mergeTool:c.txt Open in Merge Tool…
snapshot $out/26c-conflicts-merge-tool
click conflict.mergeTool:c.txt
holds test -f $tmp/merging
snapshot $out/26d-waiting-for-merge-tool
run touch $tmp/close
wait resolved:c.txt
expect resolved.state:c.txt Resolved
snapshot $out/26e-merged
quit
SCRIPT
session
test "$(cat c.txt)" = merged
test -z "$(git diff --name-only --diff-filter=U)"
}

# ---- the changes written to a patch, and a patch applied ----
part_patch_files() {
begin patch-files
numbers_repo
# A commit of one line, saved as git format-patch writes it and taken back, for Apply Patch… to make
# again.
echo one >> numbers.txt
git commit -qam "Add one"
git format-patch -q --stdout -1 > "$tmp/commit.patch"
git reset -q --hard HEAD~1
echo more >> numbers.txt
open_repo
# Branch › Create Patch… writes the changes included, new.txt left out, to the file the UI script
# picks in the save panel, named by the repository's folder. Once git takes them back, Branch ›
# Apply Patch… applies the patch of the file the UI script picks in the open panel to the working
# tree; applied again, git refuses it in an error dialog with its words, and a cancel does nothing.
# The commit's patch is applied as the commit (docs/decisions.md).
cat > "$tmp/script" <<SCRIPT
rows changes.files 2
click include:new.txt
state include:new.txt off
menubarmenu Branch
item menubar.changes.createPatch Create Patch…
item menubar.changes.applyPatch Apply Patch…
snapshot $out/25h-patch-branch-menu
closemenu
menubar menubar.changes.createPatch
snapshot $out/25i-create-patch-save-panel
save repo-changes.patch $tmp/changes.patch
holds test -s $tmp/changes.patch
run git -C $tmp/repo checkout -- numbers.txt
rows changes.files 1
menubar menubar.changes.applyPatch
snapshot $out/25j-apply-patch-open-panel
openfile Apply-Patch $tmp/changes.patch
rows changes.files 2
menubar menubar.changes.applyPatch
openfile Apply-Patch $tmp/changes.patch
expect dialog.title Couldn't Apply the Patch
expect error.cause patch does not apply
snapshot $out/25k-apply-patch-refused
click dialog.submit
gone dialog.title
menubar menubar.changes.applyPatch
openfile Apply-Patch cancel
run git -C $tmp/repo checkout -- numbers.txt
rows changes.files 1
menubar menubar.changes.applyPatch
openfile Apply-Patch $tmp/commit.patch
holds test "\$(git -C $tmp/repo log -1 --format=%s)" = "Add one"
quit
SCRIPT
session
! grep -q new.txt "$tmp/changes.patch"
grep -q '^+more$' "$tmp/changes.patch"
test "$(git log -1 --format=%s)" = "Add one"
test "$(git status --porcelain)" = "?? new.txt"
}

# ---- the tools the person adds ----
part_custom_tools() {
begin custom-tools
numbers_repo
echo more >> numbers.txt
# A program of the person's own, in a folder whose name has a space, which notes what its
# command hands it.
mkdir "$tmp/my tools"
cat > "$tmp/my tools/compare" <<COMPARE
#!/bin/sh
echo "\$*" >> "$tmp/compare.log"
COMPARE
chmod +x "$tmp/my tools/compare"
open_repo
# Integrations' Custom Tools… opens the sheet of the tools the person adds: + adds one, whose
# name and commands are typed in its fields; Done closes it, and the pop-ups list the tool after
# those found. The command goes to git as written, which starts it beside the app on a changed
# file (docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md).
cat > "$tmp/script" <<SCRIPT
rows changes.files 2
appearance light
key cmd+,
keytitle Integrations
expect settings.customTools.open Custom Tools…
snapshot $out/27a-custom-tools-button
click settings.customTools.open
expect dialog.title Custom Tools
expect dialog.submit Done
rows settings.customTools 0
disabled settings.customTool.remove
disabled field:name
click settings.customTool.add
rows settings.customTools 1
expect field:name New Tool
type field:name My Compare
leave field:name
holds grep -Eq '"name": ?"My Compare"' $tmp/state/state.json
type field:diff "$tmp/my tools/compare" --title "mine & yours" "\$LOCAL" "\$REMOTE"
leave field:diff
type field:merge "$tmp/my tools/compare" "\$MERGED"
leave field:merge
click field:trustsExitCode
holds grep -Eq '"trustsExitCode": ?true' $tmp/state/state.json
$(light_and_dark $out/27b-custom-tools-sheet $out/27c-custom-tools-sheet-dark)
click dialog.submit
gone dialog.title
option field:diffTool My Compare
option field:mergeTool My Compare
choose field:diffTool My Compare
expect field:diffTool My Compare
holds grep -Eq '"id": ?"custom-1"' $tmp/state/state.json
popupmenu field:diffTool
snapshot $out/27d-custom-tool-in-popup
closemenu
key cmd+w
wait changes.filesLabel
rightclick file:numbers.txt
pick menu.openInDiffTool
holds grep -qs -- '--title mine & yours .*numbers.txt' $tmp/compare.log
quit
SCRIPT
session
}

# ---- the remote's branches of the sidebar ----
part_remote_branches() {
begin remote-branches
published_repo
open_repo
# The remote's branches under its row: their marks, a branch pushed from another clone and
# fetched, its history, its menu, and its commit dropped on a local branch, which picks it there;
# then checkouts by a double click, of a branch a local one tracks and of one none does, which
# makes one, and by the menu; and a local branch of the remote's name that tracks nothing, which
# git refuses to make again. The changes wait in a stash meanwhile.
git stash push -q -u -m smoke-remote-branches
git branch -q pick main
git branch -q lonely main
git clone -q "$tmp/remote.git" "$tmp/other"
echo remote > "$tmp/other/remote-topic.txt"
git -C "$tmp/other" add remote-topic.txt
git -C "$tmp/other" commit -qm "Add topic"
git -C "$tmp/other" push -q origin HEAD:refs/heads/topic/x HEAD~1:refs/heads/lonely
topic="$(git -C "$tmp/other" rev-parse HEAD)"
cat > "$tmp/script" <<SCRIPT
rows changes.files 0
expect sidebar.remoteBranches Remote Branches
wait sidebar.refs/remotes/origin/
gone sidebar.refs/remotes/origin/main
click sidebar.refs/remotes/origin/
wait sidebar.refs/remotes/origin/main
rowunselected sidebar.refs/remotes/origin/
sidebarwidth 280
expect sidebar.refs/remotes/origin/main.default Default
expect sidebar.refs/remotes/origin/main.trackedBy Tracked by main
expect sidebar.refs/remotes/origin/feature.trackedBy Tracked by feature
help sidebar.refs/remotes/origin/feature feature
gone sidebar.refs/remotes/origin/topic/
# A fetch brings the branches pushed from the other clone, in a folder of their own.
click toolbar.remoteMenu
pick menu.fetch
wait sidebar.refs/remotes/origin/topic/
wait sidebar.refs/remotes/origin/lonely
gone sidebar.refs/remotes/origin/lonely.trackedBy
click sidebar.refs/remotes/origin/topic/
wait sidebar.refs/remotes/origin/topic/x
gone sidebar.refs/remotes/origin/topic/x.trackedBy
# Selecting a remote's branch shows its history, and leaves the checkout as it is.
click sidebar.refs/remotes/origin/topic/x
rowselected sidebar.refs/remotes/origin/topic/x
expect history.title origin/topic/x
expect commit:$topic Add topic
wait sidebar.refs/heads/feature.current
menubartitle menubar.branch.checkoutSelected Check Out origin/topic/x
snapshot $out/26a-remote-branches
# Its menu checks it out and copies its name, the remote's before it.
rightclick sidebar.refs/remotes/origin/topic/x
item menu.checkOut Check Out
item menu.copyBranchName Copy Branch Name
menu 3
snapshot $out/26b-remote-branch-menu
run printf nothing | pbcopy
pick menu.copyBranchName
holds test "\$(pbpaste)" = origin/topic/x
# Its commit dropped on a local branch's row is picked onto that branch, which git checks out
# for it; a remote's branch takes no drop.
click commit:$topic
nodrop commit:$topic sidebar.refs/remotes/origin/main
drop commit:$topic sidebar.refs/heads/pick
wait sidebar.refs/heads/pick.current
run test "\$(git -C $tmp/repo log -1 --format=%s pick)" = "Add topic"
click sidebar.refs/heads/pick
expect history.title pick
wait history.count
snapshot $out/26c-dropped-on-branch
# A double click on a branch a local one tracks checks that one out.
doubleclick sidebar.refs/remotes/origin/feature
wait sidebar.refs/heads/feature.current
# On one no local branch tracks, it makes one of its name that tracks it.
doubleclick sidebar.refs/remotes/origin/topic/x
wait sidebar.refs/heads/topic/x.current
expect sidebar.refs/remotes/origin/topic/x.trackedBy Tracked by topic/x
# The menu's Check Out of the default branch checks main out.
rightclick sidebar.refs/remotes/origin/main
pick menu.checkOut
wait sidebar.refs/heads/main.current
# A local branch of the name that tracks nothing: git refuses, in its words, and nothing changes.
doubleclick sidebar.refs/remotes/origin/lonely
expect dialog.title Couldn't Switch Branch
expect error.cause already exists
expect dialog.submit Close
snapshot $out/26d-remote-branch-refused
click dialog.submit
gone dialog.title
wait sidebar.refs/heads/main.current
quit
SCRIPT
session
test "$(git branch --show-current)" = "main"
test "$(git rev-parse --abbrev-ref topic/x@{upstream})" = "origin/topic/x"
test "$(git log -1 --format=%s pick)" = "Add topic"
test -z "$(git rev-parse --abbrev-ref lonely@{upstream} 2>/dev/null)"
git checkout -q feature
git stash pop -q
git branch -q -D pick lonely topic/x
git push -q origin --delete topic/x lonely
rm -rf "$tmp/other"
test "$(git status --porcelain)" = "$(printf ' M moved.txt\n?? docs/')"
}

# ---- the remotes: added, renamed, their URLs edited and removed ----
part_remotes() {
begin remotes
published_repo
open_repo
# A remote added by the button of the group's header shows with no branch known, as nothing is
# fetched; its menu fetches it, which shows its branch, renames it and edits its URL; Repository ›
# Fetch All Remotes fetches it again, with a branch made there since; origin, which main and
# feature track, is removed after a confirmation that names them, and they are left with no
# upstream.
git init -q --bare "$tmp/fork.git"
git -C "$tmp/repo" push -q "$tmp/fork.git" main:side
cat > "$tmp/script" <<SCRIPT
expect sidebar.remoteBranches Remote Branches
wait sidebar.refs/remotes/origin/
help sidebar.remoteBranches.new Add Remote
click sidebar.remoteBranches.new
expect dialog.title Add Remote
type field:name origin
expect field:name.error A remote named origin already exists
type field:name up stream
expect field:name.hint Will be added as up-stream
type field:url $tmp/fork.git
snapshot $out/27a-add-remote
click dialog.submit
gone dialog.title
wait sidebar.refs/remotes/up-stream/
run test "\$(git -C $tmp/repo remote get-url up-stream)" = "$tmp/fork.git"
rightclick sidebar.refs/remotes/up-stream/
item menu.fetchRemote Fetch up-stream
item menu.renameRemote Rename
item menu.editRemoteUrl Edit URL
item menu.removeRemote Remove
menu 6
snapshot $out/27b-remote-menu
pick menu.fetchRemote
wait toolbar.remote
click sidebar.refs/remotes/up-stream/
wait sidebar.refs/remotes/up-stream/side
snapshot $out/27e-remote-fetched
rightclick sidebar.refs/remotes/up-stream/
pick menu.renameRemote
expect dialog.title Rename Remote
is field:name up-stream
type field:name fork
click dialog.submit
gone dialog.title
wait sidebar.refs/remotes/fork/
gone sidebar.refs/remotes/up-stream/
menubartitle menubar.remote.fetchAll Fetch All Remotes
menubarkey menubar.remote.fetchAll none
run git -C $tmp/fork.git branch late side
menubar menubar.remote.fetchAll
wait toolbar.remote
click sidebar.refs/remotes/fork/
wait sidebar.refs/remotes/fork/late
wait sidebar.refs/remotes/fork/side
rightclick sidebar.refs/remotes/fork/
pick menu.editRemoteUrl
expect dialog.title Edit Remote URL
is field:url $tmp/fork.git
type field:url $tmp/remote.git
snapshot $out/27c-edit-remote-url
click dialog.submit
gone dialog.title
run test "\$(git -C $tmp/repo remote get-url fork)" = "$tmp/remote.git"
rightclick sidebar.refs/remotes/origin/
pick menu.removeRemote
expect dialog.title Remove Remote
expect dialog.message The branches feature and main, which track it, are left with no upstream.
snapshot $out/27d-remove-remote
click dialog.submit
gone dialog.title
gone sidebar.refs/remotes/origin/
wait sidebar.refs/remotes/fork/
quit
SCRIPT
session
test "$(git remote)" = "fork"
test -z "$(git rev-parse --abbrev-ref main@{upstream} 2>/dev/null)"
test -z "$(git rev-parse --abbrev-ref feature@{upstream} 2>/dev/null)"
}

# ---- Repository › Remotes: a remote renamed, its URL edited and removed from the menu bar ----
part_remotes_menu() {
begin remotes-menu
published_repo
git init -q --bare "$tmp/fork.git"
git remote add up-stream "$tmp/fork.git"
open_repo
# Remotes, after Add Remote…, has an item for each remote, whose submenu renames it, edits its URL
# and removes it; with no remote left, it is dimmed.
cat > "$tmp/script" <<SCRIPT
wait sidebar.refs/remotes/up-stream/
menubarmenu Repository
item menubar.remote.add.open Add Remote
item menubar.repository.remotes Remotes
closemenu
menubarmenu Remotes
item menubar.remotes.origin origin
item menubar.remotes.up-stream up-stream
menu 2
snapshot $out/remotes-menu-1-remotes
closemenu
menubarmenu up-stream
item menubar.remote.rename.open.up-stream Rename
item menubar.remote.editUrl.open.up-stream Edit URL
item menubar.remote.remove.open.up-stream Remove
menu 4
snapshot $out/remotes-menu-2-remote
closemenu
menubar menubar.remote.rename.open.up-stream
expect dialog.title Rename Remote
is field:name up-stream
type field:name fork
click dialog.submit
gone dialog.title
wait sidebar.refs/remotes/fork/
gone sidebar.refs/remotes/up-stream/
menubar menubar.remote.editUrl.open.fork
expect dialog.title Edit Remote URL
is field:url $tmp/fork.git
type field:url $tmp/remote.git
click dialog.submit
gone dialog.title
holds test "\$(git -C $tmp/repo remote get-url fork)" = "$tmp/remote.git"
menubar menubar.remote.remove.open.fork
expect dialog.title Remove Remote
click dialog.submit
gone dialog.title
gone sidebar.refs/remotes/fork/
menubar menubar.remote.remove.open.origin
expect dialog.title Remove Remote
click dialog.submit
gone dialog.title
gone sidebar.refs/remotes/origin/
menubardisabled menubar.repository.remotes
quit
SCRIPT
session
test -z "$(git remote)"
}

# ---- copying, Update from main, the shortcuts and the help ----
part_copying() {
begin copying
published_repo
open_repo
# Main moves on twice: the second commit is held back, and set as main during the session. Two
# files of the branch that a branch `clash` changes otherwise, for a merge that stops on two
# conflicts. The menus copy onto the user's clipboard, which pbpaste reads.
git worktree add -q "$tmp/upstream" main
echo one > "$tmp/upstream/upstream.txt"
git -C "$tmp/upstream" add upstream.txt
git -C "$tmp/upstream" commit -qm "Upstream one"
up1="$(git -C "$tmp/upstream" rev-parse HEAD)"
echo two >> "$tmp/upstream/upstream.txt"
git -C "$tmp/upstream" commit -qam "Upstream two"
up2="$(git -C "$tmp/upstream" rev-parse HEAD)"
git -C "$tmp/upstream" reset -q --hard "$up1"
git worktree remove "$tmp/upstream"
echo a > clash-a.txt
echo b > clash-b.txt
git add clash-a.txt clash-b.txt
git commit -qm "Add clash files"
git checkout -q -b clash
echo theirs > clash-a.txt
echo theirs > clash-b.txt
git commit -qm "Theirs" clash-a.txt clash-b.txt
git checkout -q feature
echo ours > clash-a.txt
echo ours > clash-b.txt
git commit -qm "Ours" clash-a.txt clash-b.txt
cat > "$tmp/script" <<SCRIPT
rows changes.files 2
help sidebar.changes Show the changes of the working tree
help sidebar.refs/heads/main main
help changes.filterOptions Show only some kinds of changed files
# The items of the menu bar that act on a file selected are disabled while none is; that which
# ignores its extension names none (docs/adr/0259-the-menu-bar-acts-on-what-is-selected.md).
menubardisabled menubar.file.copyPath
menubardisabled menubar.changes.file.discard
menubartitle menubar.changes.file.ignoreExtension Ignore All Files of Its Extension
menubarmenu File
item menubar.file.openInEditor Open File in Editor
snapshot $out/31a-menubar-file-none
closemenu
menubarmenu Branch
item menubar.changes.file.discard Discard Changes
snapshot $out/31b-menubar-branch-none
closemenu
# A changed file's menu copies its path and its path in the working tree.
run printf nothing | pbcopy
rightclick file:docs/notes.txt
item menu.copyPath Copy File Path
item menu.copyRelativePath Copy Relative File Path
pick menu.copyPath
holds test "\$(pbpaste)" = $tmp/repo/docs/notes.txt
run printf nothing | pbcopy
rightclick file:docs/notes.txt
pick menu.copyRelativePath
holds test "\$(pbpaste)" = docs/notes.txt
click file:docs/notes.txt
help diff.settings Change how diffs are shown
# File and Branch act on the file selected: File › Copy Relative File Path copies its path.
menubartitle menubar.changes.file.ignoreExtension Ignore All *.txt Files
run printf nothing | pbcopy
menubar menubar.file.copyRelativePath
holds test "\$(pbpaste)" = docs/notes.txt
menubarmenu File
item menubar.file.reveal Reveal File in Finder
snapshot $out/31c-menubar-file
closemenu
menubarmenu Branch
item menubar.changes.file.ignore Ignore File
snapshot $out/31d-menubar-branch
closemenu
# A branch's menu, from its row, copies its name.
run printf nothing | pbcopy
rightclick sidebar.refs/heads/main
item menu.copyBranchName Copy Branch Name
pick menu.copyBranchName
holds test "\$(pbpaste)" = main
# Branch › Copy Branch Name, the item of the row's menu in the menu bar, copies the current
# branch's.
menubartitle menubar.branch.copyName Copy Branch Name
run printf nothing | pbcopy
menubar menubar.branch.copyName
holds test "\$(pbpaste)" = feature
# The shortcuts of the list of repositories and of the clone dialog.
key cmd+t
checked repository:$tmp/repo
closemenu
key cmd+shift+o
expect dialog.title Clone a Repository
click dialog.cancel
gone dialog.title
# Remove… by its shortcut, from the list of files. While the summary is being typed the key is the
# text field's, as the system has it, and opens no dialog.
click file:docs/notes.txt
key cmd+delete
expect dialog.title Remove
click dialog.cancel
gone dialog.title
click commit.summary
focused commit.summary
key cmd+delete
gone dialog.title
# Branch › Update from main, from the menu bar and then by its shortcut.
menubartitle menubar.branch.updateFromDefault Update from main
menubar menubar.branch.updateFromDefault
# The sidebar is disabled while the merge runs.
wait sidebar.history
select sidebar.history
expect commit:$up1 Upstream one
run git -C $tmp/repo update-ref refs/heads/main $up2
activate
key cmd+shift+u
expect commit:$up2 Upstream two
# The menu Commit, its items disabled while no commit is selected, each saying why as its help.
menubardisabled menubar.commit.copySha
menubarhelp menubar.commit.copySha Select one commit
menubarhelp menubar.commit.reorder Select the commits to reorder
menubarmenu Commit
item menubar.commit.copySha Copy SHA
snapshot $out/31e-menubar-commit-none
closemenu
# A commit's menu in its three groups, looked at before a change of them: what writes a branch
# with the commit, what makes a branch or a tag of it, and copying; from a row near the top, so
# the whole menu shows.
rightclick commit:$up2
item menu.copySha Copy SHA
snapshot $out/30a-commit-menu
closemenu
# A commit's menu copies its sha and its tag; a committed file's menu copies its paths. Its item
# that opens the dialog of a new branch ends with an ellipsis.
run printf nothing | pbcopy
rightclick commit:$main
item menu.createBranch Create Branch from Commit…
item menu.copySha Copy SHA
pick menu.copySha
holds test "\$(pbpaste)" = $main
run printf nothing | pbcopy
rightclick commit:$main
item menu.copyTag Copy Tag
pick menu.copyTag
holds test "\$(pbpaste)" = v1
click commit:$main
rows history.files 1
# The menu Commit acts on the commit selected, and names its tag; File on its file selected.
menubartitle menubar.tag.delete Delete Tag v1
menubarhelp menubar.commit.amend Only the latest commit of the branch can be amended
run printf nothing | pbcopy
menubar menubar.commit.copySha
holds test "\$(pbpaste)" = $main
menubarmenu Commit
item menubar.commit.copyTag Copy Tag
snapshot $out/31f-menubar-commit
closemenu
click commitFile:moved.txt
run printf nothing | pbcopy
menubar menubar.file.copyRelativePath
holds test "\$(pbpaste)" = moved.txt
run printf nothing | pbcopy
rightclick commitFile:moved.txt
pick menu.copyPath
holds test "\$(pbpaste)" = $tmp/repo/moved.txt
run printf nothing | pbcopy
rightclick commitFile:moved.txt
pick menu.copyRelativePath
holds test "\$(pbpaste)" = moved.txt
# A merge that stops on two conflicts: continuing is withheld, and its help counts the files.
select sidebar.changes
run git -C $tmp/repo merge -q clash > /dev/null 2>&1 || true
activate
expect changes.banner Resolve 2 conflicted files to continue the merge
# The commit is withheld too, and its button says why.
help commit.submit Resolve 2 conflicted files first
# The banner's button and View › View Conflicts… open a dialog, and end with an ellipsis.
expect banner.conflicts View Conflicts…
menubartitle menubar.conflicts.view View Conflicts…
snapshot $out/30b-conflicts-banner
click banner.conflicts
expect dialog.title Resolve conflicts before Merge
help dialog.submit Resolve 2 conflicted files first
click conflict.head:clash-a.txt
wait resolved:clash-a.txt
help dialog.submit Resolve 1 conflicted file first
snapshot $out/30-withheld
click conflicts.abort
expect dialog.title Abort Merge
send dialog.submit
gone changes.banner
gone dialog.title
quit
SCRIPT
session
git merge-base --is-ancestor "$up2" feature
test "$(git rev-list --merges --count "$main"..feature)" = 2
test "$(git status --porcelain)" = "$(printf ' M moved.txt\n?? docs/')"
git branch -q -D clash
}

# ---- the repository's folder opened with a program the person picks ----
part_open_with() {
begin open-with
numbers_repo
open_repo
# The application the chooser is answered with: one of the part's folder, whose program says it
# ran by a file beside it; LaunchServices hands it the folder by an event, not in its arguments.
opener="$tmp/Opener.app"
mkdir -p "$opener/Contents/MacOS"
cat > "$opener/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>opener</string>
<key>CFBundleIdentifier</key><string>local.gitdesk.smoke.opener.$(od -An -N4 -tx4 /dev/urandom | tr -d ' \n')</string>
<key>CFBundleName</key><string>Opener</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST
printf '#!/bin/sh\ntouch "%s"\n' "$tmp/opened" > "$opener/Contents/MacOS/opener"
chmod +x "$opener/Contents/MacOS/opener"
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
trap 'failed $? "$BASH_COMMAND"; "$lsregister" -u "$opener" 2> /dev/null || true' ERR
# Repository › Open With… opens the chooser, whose Cancel opens nothing and shows no error; its
# answer opens the folder with the application chosen. Asked in a second window, of another
# repository, while the first window's is open, a second chooser opens beside the first, a sheet
# of its window, and each is answered: the first cancelled, the second with the application.
# ⌥⇧⌘A opens it too.
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
menubartitle menubar.repository.openWith Open With…
menubarmenu Repository
item menubar.repository.openWith Open With…
snapshot $out/38-open-with-menu
closemenu
menubar menubar.repository.openWith
snapshot $out/38a-open-with-chooser
chooser cancel
gone dialog.title
rows changes.files 1
run test ! -e $tmp/opened
key cmd+alt+shift+a
snapshot $out/38a1-open-with-by-key
run git init -q $tmp/other
menubar menubar.window.new
wait blank.addLocal
click blank.addLocal
type field:path $tmp/other
wait dialog.submit
click dialog.submit
gone dialog.title
expect toolbar.repository other
menubar menubar.repository.openWith
snapshot $out/38a2-open-with-two-choosers
chooser cancel
run test ! -e $tmp/opened
chooser $opener
gone dialog.title
expect toolbar.repository other
# The program runs once LaunchServices has started it.
holds test -e $tmp/opened
quit
SCRIPT
session
"$lsregister" -u "$opener" 2> /dev/null || true
}

# ---- the command line tool ----
part_command_line() {
begin command-line
history_repo
open_repo
mkdir "$tmp/elsewhere"
git branch -q review
git worktree add -q "$tmp/review" review
# GitDesk › Install Command Line Tool… links the tool of the bundle where the settings say, a
# folder of the part's in place of /usr/local/bin, and an alert says where it is. What the system
# hands the app, as `open -a` and the tool hand it, the UI script hands it: the history with a
# commit selected, in the repository's window; the history in a linked worktree, which the window
# switches to; and a folder in no repository, which opens Add Local Repository with the folder in a
# window of its own.
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
menubarmenu GitDesk
item menubar.commandLineTool.install Install Command Line Tool…
snapshot $out/38g-command-line-menu
closemenu
menubar menubar.commandLineTool.install
expect dialog.title Command Line Tool Installed
expect dialog.message The command line tool “gitdesk” is installed in $tmp/bin.
snapshot $out/38h-command-line-installed
key return
gone dialog.title
holds test "\$(readlink $tmp/bin/gitdesk)" = "${app%/MacOS/GitDesk}/Helpers/gitdesk"
run $tmp/bin/gitdesk --version | grep -q "^gitdesk $version\$"
handed x-gitdesk://open?path=$tmp/repo&show=commit&ref=HEAD~1
wait sidebar.history
selected history.commits 1
snapshot $out/38i-command-line-commit
handed x-gitdesk://open?path=$tmp/review&show=history
wait sidebar.worktree:$tmp/review.current
wait sidebar.refs/heads/review.current
handed $tmp/elsewhere
expect field:path $tmp/elsewhere
snapshot $out/38j-command-line-add
quit
SCRIPT
GITDESK_COMMAND_LINE_LINK="$tmp/bin/gitdesk" session
}

# ---- the Help menu, whose pages of the web the UI script answers ----
part_help() {
begin help
numbers_repo
open_repo
# GitDesk Help first, then Report Issue… after a separator. Each asks to open the page of the web
# the core names, which no browser opens under the script: the script answers it as opened, and as
# refused by the system, which the core words in an alert of the app, a sheet of the window in
# front, else a window of its own, titled by what failed with the cause under it. The help is the
# app's: offered with the settings in front and with no window open.
failed="Couldn't open https://github.com/brodo/GitDesk/issues: the system didn't do it. No browser is set."
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
menubartitle menubar.help.open.userGuides GitDesk Help
menubartitle menubar.help.open.reportIssue Report Issue…
menubarmenu Help
item menubar.help.open.userGuides GitDesk Help
item menubar.app.keyboardShortcuts.open Show Keyboard Shortcuts
item menubar.help.open.reportIssue Report Issue…
snapshot $out/38b-help-menu
closemenu
menubar menubar.help.open.userGuides
browser https://github.com/brodo/GitDesk
rows changes.files 1
menubar menubar.help.open.reportIssue
browserrefuses https://github.com/brodo/GitDesk/issues No browser is set.
expect apperror.title Couldn't Open the Page
expect apperror.message $failed
snapshot $out/38c-help-failed
key return
gone apperror.message
gone dialog.title
rows changes.files 1
key cmd+,
keytitle Integrations
menubarmenu Help
item menubar.help.open.userGuides GitDesk Help
snapshot $out/38d-help-menu-settings
closemenu
menubar menubar.help.open.reportIssue
browser https://github.com/brodo/GitDesk/issues
keytitle Integrations
key cmd+w
keytitle repo
key cmd+w
gone changes.files
menubarmenu Help
item menubar.help.open.reportIssue Report Issue…
snapshot $out/38e-help-menu-no-window
closemenu
menubar menubar.help.open.reportIssue
browserrefuses https://github.com/brodo/GitDesk/issues No browser is set.
expect apperror.title Couldn't Open the Page
expect apperror.message $failed
snapshot $out/38f-help-failed-no-window
key return
gone apperror.message
menubar menubar.help.open.userGuides
browser https://github.com/brodo/GitDesk
quit
SCRIPT
session
}

# ---- the keyboard shortcuts ----
part_shortcuts() {
begin shortcuts
numbers_repo
open_repo
# Help › Show Keyboard Shortcuts, after GitDesk Help and before Report Issue…: a window of its own
# that lists the menus with a key, each with its items that have one and their keys as the menus
# write them, light and dark; Escape and ⌘W close it, and it opens with no window open too. The
# menus GitDesk, File, Edit, Format, View, Repository, Branch and Window: 8 titles and 54 items. First the
# keys of the issues: ⌥⌘F takes the focus to their search field, ⌘I opens New Issue, ⌘R syncs.
cat > "$tmp/script" <<SCRIPT
rows changes.files 1
menubarkey menubar.issue.new.open cmd+i
menubarkey menubar.issues.sync cmd+r
menubarkey menubar.issues.search alt+cmd+f
key cmd+3
is issues.title Issues
key alt+cmd+f
focused issues.search
key cmd+i
expect dialog.title New Issue
click dialog.cancel
gone dialog.title
key cmd+1
rows changes.files 1
appearance light
menubarmenu Help
item menubar.app.keyboardShortcuts.open Show Keyboard Shortcuts
closemenu
menubarkey menubar.app.keyboardShortcuts.open none
menubar menubar.app.keyboardShortcuts.open
rows shortcuts.list 65
keytitle Keyboard Shortcuts
expect shortcuts.menu:GitDesk GitDesk
expect shortcuts.title:menubar.app.settings.open Settings…
expect shortcuts.keys:menubar.app.settings.open ⌘,
expect shortcuts.keys:menubar.app.hideOthers ⌥⌘H
expect shortcuts.keys:menubar.window.new ⌥⌘N
expect shortcuts.keys:menubar.repository.clone.open ⇧⌘O
$(light_and_dark $out/40-shortcuts $out/40a-shortcuts-dark)
scroll shortcuts.list 23
expect shortcuts.title:menubar.issues.search Search Issues
expect shortcuts.keys:menubar.issues.search ⌥⌘F
scroll shortcuts.list 28
expect shortcuts.menu:Format Format
expect shortcuts.keys:menubar.format.bold ⌘B
expect shortcuts.keys:menubar.format.italic ⌘I
expect shortcuts.keys:menubar.format.link ⌘K
scroll shortcuts.list 46
expect shortcuts.title:menubar.issue.new.open New Issue…
expect shortcuts.keys:menubar.issue.new.open ⌘I
expect shortcuts.keys:menubar.issues.sync ⌘R
scroll shortcuts.list 63
expect shortcuts.menu:Window Window
expect shortcuts.title:menubar.branch.updateFromDefault Update from Default Branch
expect shortcuts.keys:menubar.branch.updateFromDefault ⇧⌘U
expect shortcuts.keys:menubar.branch.rebase.open ⇧⌘E
expect shortcuts.keys:menubar.changes.discardAll ⇧⌘⌫
gone shortcuts.menu:Commit
gone shortcuts.menu:Help
snapshot $out/40b-shortcuts-end
key escape
gone shortcuts.list
rows changes.files 1
key cmd+w
gone changes.files
menubar menubar.app.keyboardShortcuts.open
rows shortcuts.list 65
key cmd+w
gone shortcuts.list
quit
SCRIPT
session
}

# ---- GitDesk behind another app ----
part_behind() {
begin behind
published_repo
open_repo
echo note > "$tmp/note.txt"
# TextEdit is made active over the window of a repository that has a remote, with the list of a
# completion open under the summary, which each event draws again. Changes of the working tree
# from outside are read, and the keyboard shortcuts' window opens for an action that
# comes while TextEdit is active, as a call the person started may end after they went to another
# app: GitDesk stays behind TextEdit's window, and comes in front of it no more than it is made
# active (docs/ux/macos-conventions.md, "Windows").
cat > "$tmp/script" <<SCRIPT
wait changes.filesLabel
click commit.summary
type commit.summary Count in \\mo
rows completion.list 1
run open -a TextEdit $tmp/note.txt
behind TextEdit
run echo outside >> $tmp/repo/moved.txt
run sleep 2
idle
behind TextEdit
run echo again >> $tmp/repo/moved.txt
run sleep 2
idle
behind TextEdit
send app.keyboardShortcuts.open
wait shortcuts.list
behind TextEdit
quit
SCRIPT
session
pkill -x TextEdit || true
}

# ---- About, and the texts the app ships ----
part_about() {
begin about
identity
# About from the welcome: the app's name and version, and the release notes and the third-party
# notices, each a sheet over it that Close and Return close, light and dark; Escape closes the
# window.
cat > "$tmp/script" <<SCRIPT
expect welcome.name Ada Lovelace
appearance light
send app.about.open
expect about.name GitDesk
expect about.version Version $version
expect about.releaseNotes Release Notes…
expect about.notices Third-Party Notices…
$(light_and_dark $out/39-about $out/39a-about-dark)
click about.releaseNotes
expect dialog.title Release Notes
expect shipped.text ## $version
$(light_and_dark $out/39b-release-notes $out/39c-release-notes-dark)
click dialog.cancel
gone dialog.title
click about.notices
expect dialog.title Third-Party Notices
expect shipped.text nightwatch
expect shipped.text The Zig standard library
$(light_and_dark $out/39d-notices $out/39e-notices-dark)
key return
gone dialog.title
# Return and Escape close the sheet with the focus in its text too.
click about.releaseNotes
click shipped.text
key return
gone dialog.title
click about.releaseNotes
click shipped.text
key escape
gone dialog.title
wait about.name
key escape
gone about.name
expect welcome.name Ada Lovelace
quit
SCRIPT
session
}

# ---- the notice ----
part_notices() {
begin notices
numbers_repo
open_repo
# The notice of a call that failed with no dialog to say so: a status that can't be read, as the
# index is broken, while the app becomes active again. It shows between the file's path and the
# diff, which it pushes down, and under the popover and the menu that are open as it comes, which
# stay; it goes once a status is read. An error dialog whose cause is the notice's leaves it out.
cat > "$tmp/script" <<SCRIPT
appearance light
rows changes.files 1
click file:new.txt
rows diff.lines 401
run cp $tmp/repo/.git/index $tmp/index
run sh -c 'echo broken > $tmp/repo/.git/index'
activate
expect changes.notice Couldn't read the changes
rows diff.lines 401
$(light_and_dark $out/notice-changes $out/notice-changes-dark)
# The find bar opens under the notice, over the text.
text diff.lines 1
key cmd+f
findbar diff.lines old
snapshot $out/notice-find
key escape
findbar diff.lines none
run cp $tmp/index $tmp/repo/.git/index
activate
gone changes.notice
# Side by side, the notice is over both sides, and the find bar of the new side under it.
click diff.settings
click layout:1
wait diff.right
closepopover
run sh -c 'echo broken > $tmp/repo/.git/index'
activate
expect changes.notice Couldn't read the changes
snapshot $out/notice-split
text diff.lines 1r
key cmd+f
findbar diff.lines new
snapshot $out/notice-split-find
key escape
findbar diff.lines none
run cp $tmp/index $tmp/repo/.git/index
activate
gone changes.notice
click changes.filterOptions
wait filter:2
run sh -c 'echo broken > $tmp/repo/.git/index'
activate
expect changes.notice Couldn't read the changes
wait filter:2
snapshot $out/notice-popover
run cp $tmp/index $tmp/repo/.git/index
activate
gone changes.notice
closepopover
rightclick file:new.txt
item menu.discard
run sh -c 'echo broken > $tmp/repo/.git/index'
activate
expect changes.notice Couldn't read the changes
item menu.discard
snapshot $out/notice-menu
closemenu
expect changes.notice Couldn't read the changes
menubar menubar.changes.stashAll
expect dialog.title Couldn't Stash
# git says of the stash what the notice says of the changes: the dialog says it once.
expect error.cause index file smaller than expected
gone dialog.notice
snapshot $out/notice-error-dialog
click dialog.submit
gone dialog.title
run cp $tmp/index $tmp/repo/.git/index
activate
gone changes.notice
quit
SCRIPT
session
}

# ---- a clone cancelled, and a folder the Trash refuses ----
part_clone_cancel() {
begin clone-cancel
published_repo
open_repo
# A hook that waits after the checkout holds the clone, which Cancel of the overlay ends: the
# folder it made is gone. The hook is git's global config only for the clone, which the session
# sets and unsets. Then a repository whose folder is in a folder that can't be written: removing
# it to the Trash fails, and the repository stays in the list.
mkdir "$tmp/hooks" "$tmp/locked"
printf '#!/bin/sh\nexec sleep 30 < /dev/null > /dev/null 2>&1\n' > "$tmp/hooks/post-checkout"
chmod +x "$tmp/hooks/post-checkout"
kept="$tmp/locked/gitdesk-smoke-untrashable"
git init -q -b main "$kept"
git -C "$kept" commit -q --allow-empty -m "Kept"
cat > "$tmp/script" <<SCRIPT
rows changes.files 2
run git config --global core.hooksPath $tmp/hooks
menubar menubar.repository.clone.open
expect dialog.title Clone a Repository
type field:source $tmp/remote.git
type field:path $tmp/cloned
wait dialog.submit
click dialog.submit
wait busy.cancel
expect busy.doing Cloning
snapshot $out/31-clone
click busy.cancel
gone busy
run git config --global --unset core.hooksPath
# The clone was to go into a folder of the source's name in the one the dialog names.
run test ! -e $tmp/cloned/remote.git
expect dialog.title Clone a Repository
expect field:source $tmp/remote.git
# A cancel shows no error: the dialog comes back without its error box.
gone dialog.error
snapshot $out/31-clone-cancelled
click dialog.cancel
gone dialog.title
# Added in a new window, of no repository, it opens there.
menubar menubar.window.new
wait blank.addLocal
menubar menubar.repository.addLocal.open
type field:path $kept
wait dialog.submit
click dialog.submit
gone dialog.title
gone blank.addLocal
expect toolbar.repository gitdesk-smoke-untrashable
run chmod 555 $tmp/locked
menubar menubar.repository.remove.open
expect dialog.title Remove
click dialog.box
state dialog.box on
press dialog.submit
# The error dialog's other button opens Terminal, and is not clicked.
expect dialog.title Couldn't Remove the Repository
expect error.cause Couldn't remove the folder $kept: the system didn't do it.
snapshot $out/32-trash-refused
# The error goes back to the dialog that led to it.
click dialog.submit
expect dialog.title Remove
click dialog.cancel
gone dialog.title
run test -d $kept
run chmod 755 $tmp/locked
expect toolbar.repository gitdesk-smoke-untrashable
click toolbar.repository
checked repository:$kept
item repository:$tmp/repo repo
closemenu
# Writable again, it is removed from the list and left where it is.
menubar menubar.repository.remove.open
expect dialog.title Remove
state dialog.box off
press dialog.submit
gone dialog.title
# Its window shows none; closed by File › Close's ⌘W, the window of the other is in front.
wait blank.addLocal
key cmd+w
expect toolbar.repository repo
rows changes.files 2
quit
SCRIPT
session
test ! -e "$tmp/cloned/remote.git"
test -z "$(git config --global core.hooksPath)"
test -d "$kept/.git"
test "$(grep -c untrashable "$tmp/state/state.json")" = 0
}

# ---- what VoiceOver is told ----
part_accessibility() {
begin accessibility
published_repo
open_repo
# A commit on feature that origin lacks, which deletes new.txt; and the changes of each kind:
# docs/notes.txt new, moved.txt modified, numbers.txt deleted. The branch doomed, a commit over
# main that feature lacks, is deleted from outside while the merge dialog has it picked.
git rm -q new.txt
git commit -qm "Remove new"
head="$(git rev-parse HEAD)"
rm numbers.txt
git branch doomed "$(git commit-tree -p main -m Doomed 'main^{tree}')"
cat > "$tmp/script" <<SCRIPT
is changes.filesLabel 3 changed files
# The kind of each file says itself beside its colour and symbol, as its help too.
label file.kind:docs/notes.txt New
label file.kind:moved.txt Modified
label file.kind:numbers.txt Deleted
help file.kind:numbers.txt Deleted
# A file's box is named by the file, and says what it includes; the box over them all by the count.
label include:moved.txt moved.txt
help include:moved.txt Included in the next commit
label changes.includeAll 3 changed files
label changes.filter Filter
label commit.summary Summary
label diff.settings Diff Settings
wait toolbar.remoteMenu
label toolbar.remoteMenu Push, pull, fetch options
label sidebar.refs/heads/feature.current Current branch
# Space leaves out the file selected while the list has the focus, and includes it again.
click file:moved.txt
rowselected file:moved.txt
key space
state include:moved.txt off
help include:moved.txt Left out of the next commit
state changes.includeAll mixed
snapshot $out/accessible-changes
key space
state include:moved.txt on
state changes.includeAll on
# The commit origin lacks has its arrow, which says so; its file deleted says so too.
select sidebar.history
wait unpushed:$head
label unpushed:$head This commit has not been pushed to the remote repository
help unpushed:$head This commit has not been pushed to the remote repository
click commit:$head
label commitFile.kind:new.txt Deleted
snapshot $out/accessible-history
select sidebar.changes
wait changes.filesLabel
# The merge dialog names its list and its strategy by their labels; the branch picked, deleted
# from outside, has its error in red under the list, and the dialog can't be submitted.
send branch.merge.open
expect dialog.title Merge into feature
label dialog.branches Branch to merge
label dialog.strategy Merge strategy
click branch:doomed
wait dialog.submit
gone field:branch.error
run git -C $tmp/repo branch -q -D doomed
expect field:branch.error Branch doomed no longer exists
disabled dialog.submit
snapshot $out/accessible-merge-branch-gone
click dialog.cancel
gone dialog.title
# A form's field is named by its label.
key cmd+shift+n
expect dialog.title Create a Branch
label field:name Name
click dialog.cancel
gone dialog.title
quit
SCRIPT
session
}

# ---- the filter, and two repositories ----
part_repositories() {
begin repositories
published_repo
open_repo
# Two repositories more, each added in a new window, which takes it for its own, with a branch and
# changes of its own.
# In one, the filter of the changed files hides the selected file, the box that includes all acts
# on the files that show, a commit that takes a file the filter hides asks first, and an option
# ticks with the popover open; and the list of repositories, opened by the toolbar's repository
# button and once by the View menu, brings the window of the other forward and back, right after
# the commit and while a diff shows, each showing what it has and nothing of the other, each with
# its own filter; the button names the one of the window in front.
mkdir "$tmp/one" "$tmp/two"
git -C "$tmp/one" init -q -b main
printf 'a\n' > "$tmp/one/alpha.txt"
printf 'b\n' > "$tmp/one/beta.txt"
git -C "$tmp/one" add .
git -C "$tmp/one" commit -qm "One's first"
first_one="$(git -C "$tmp/one" rev-parse HEAD)"
echo more >> "$tmp/one/alpha.txt"
echo more >> "$tmp/one/beta.txt"
git -C "$tmp/two" init -q -b trunk
printf 'g\n' > "$tmp/two/gamma.txt"
git -C "$tmp/two" add .
git -C "$tmp/two" commit -qm "Two's first"
first_two="$(git -C "$tmp/two" rev-parse HEAD)"
echo more >> "$tmp/two/gamma.txt"
echo d > "$tmp/two/delta.txt"
cat > "$tmp/script" <<SCRIPT
rows changes.files 2
# The toolbar's button names the repository open, on one line in the height of the remote's.
expect toolbar.repository repo
help toolbar.repository Switch to another repository, or add one
height toolbar.repository toolbar.remote
snapshot $out/27a-repository-button
# Its list has the repositories, then the items that add one, which open their dialogs, and Edit
# Groups….
click toolbar.repository
checked repository:$tmp/repo
item menu.cloneRepository Clone Repository…
item menu.newRepository New Repository…
item menu.addLocalRepository Add Local Repository…
item repositoryList.editGroups Edit Groups…
menu 9
snapshot $out/27b-repository-list
closemenu
appearance dark
snapshot $out/27c-repository-button-dark
click toolbar.repository
checked repository:$tmp/repo
snapshot $out/27d-repository-list-dark
closemenu
appearance light
click toolbar.repository
pick menu.cloneRepository
expect dialog.title Clone a Repository
click dialog.cancel
gone dialog.title
click toolbar.repository
pick menu.newRepository
wait dialog.title
click dialog.cancel
gone dialog.title
menubar menubar.window.new
wait blank.addLocal
menubar menubar.repository.addLocal.open
expect dialog.title Add Local Repository
type field:path $tmp/two
wait dialog.submit
click dialog.submit
gone dialog.title
# The toolbar names the one added, and its button opens the list of repositories, which checks it.
expect toolbar.repository two
click toolbar.repository
item repository:$tmp/repo repo
checked repository:$tmp/two
closemenu
wait sidebar.refs/heads/trunk.current
expect changes.branchLabel Branch: trunk
rows changes.files 2
expect file:delta.txt delta.txt
click file:gamma.txt
expect diff.name:gamma.txt gamma.txt
# Another repository added, in a new window, while a diff shows: its own files, and no diff.
menubar menubar.window.new
wait blank.addLocal
menubar menubar.repository.addLocal.open
expect dialog.title Add Local Repository
type field:path $tmp/one
wait dialog.submit
click dialog.submit
gone dialog.title
# The View menu's item opens the list too.
expect toolbar.repository one
menubar menubar.repositoryList.open
checked repository:$tmp/one
closemenu
wait sidebar.refs/heads/main.current
expect changes.branchLabel Branch: main
rows changes.files 2
gone file:gamma.txt
gone diff.name:gamma.txt
expect diff.placeholder Select a file to see its changes
# The filter hides the selected file: its selection and its diff go.
click file:alpha.txt
expect diff.name:alpha.txt alpha.txt
type changes.filter beta
rows changes.files 1
gone diff.name:alpha.txt
expect diff.placeholder Select a file to see its changes
# With a filter, the box that includes all acts on the files that show.
state changes.includeAll on
click changes.includeAll
state changes.includeAll off
state include:beta.txt off
type changes.filter
rows changes.files 2
state include:alpha.txt on
state include:beta.txt off
state changes.includeAll mixed
# A commit that takes a file the filter hides asks first.
type changes.filter beta
rows changes.files 1
type commit.summary Alpha more
expect commit.submit Commit 1 file to main
click commit.submit
expect dialog.title Commit Hidden Changes
expect dialog.message Some of the 1 file this commit includes are hidden by the filter
snapshot $out/27-commit-hidden
click dialog.submit
gone dialog.title
expect commit.last Committed: Alpha more
rows changes.files 1
# Right after the commit, the other repository from the list of repositories.
click toolbar.repository
checked repository:$tmp/one
item repository:$tmp/two two
pick repository:$tmp/two
expect toolbar.repository two
wait sidebar.refs/heads/trunk.current
expect changes.branchLabel Branch: trunk
rows changes.files 2
gone file:beta.txt
select sidebar.history
rows history.commits 1
expect commit:$first_two Two's first
select sidebar.changes
rows changes.files 2
click file:gamma.txt
expect diff.name:gamma.txt gamma.txt
snapshot $out/28-two
# Back, while a diff shows.
click toolbar.repository
checked repository:$tmp/two
pick repository:$tmp/one
expect toolbar.repository one
wait sidebar.refs/heads/main.current
expect changes.branchLabel Branch: main
rows changes.files 1
gone diff.name:gamma.txt
expect diff.placeholder Select a file to see its changes
select sidebar.history
rows history.commits 2
expect commit:$first_one One's first
select sidebar.changes
rows changes.files 1
# The filter at the top of the list of repositories has the focus as the list opens. Its text
# keeps the repositories whose name it matches, as typed, and one that matches none says so;
# Return picks the first shown. Each window keeps its own text while the list is closed.
click toolbar.repository
focused repositoryList.filter
menu 13
type repositoryList.filter zzz
menu 8
item repositoryList.noneFound Sorry, I can't find that repository
snapshot $out/27e-repository-filter-none
type repositoryList.filter
menu 13
key t
key w
menu 9
item repository:$tmp/two two
snapshot $out/27f-repository-filter
key return
expect toolbar.repository two
wait sidebar.refs/heads/trunk.current
click toolbar.repository
menu 13
pick repository:$tmp/one
expect toolbar.repository one
wait sidebar.refs/heads/main.current
click toolbar.repository
menu 9
type repositoryList.filter
menu 13
closemenu
# An option ticked with the popover open: the list under it follows it while it is open.
click changes.filterOptions
wait filter:2
click filter:2
state filter:2 on
rows changes.files 0
wait changes.filterHidesAll
snapshot $out/29-option-open
closepopover
rows changes.files 0
wait changes.filterHidesAll
# Each repository is open in a window of its own, which keeps its filter: the other's has none,
# and back, the filter is as it was until it is cleared.
click toolbar.repository
pick repository:$tmp/two
expect toolbar.repository two
wait sidebar.refs/heads/trunk.current
expect changes.branchLabel Branch: trunk
rows changes.files 2
gone changes.filterHidesAll
click toolbar.repository
checked repository:$tmp/two
pick repository:$tmp/one
expect toolbar.repository one
wait sidebar.refs/heads/main.current
expect changes.branchLabel Branch: main
wait changes.filterHidesAll
click changes.filter.clear
rows changes.files 1
gone changes.filterHidesAll
is changes.filesLabel 1 changed file
# The Repository menu gives the repository open an alias, which the toolbar names it by, starts
# its dialog with it, then worded to edit it, and removes it: the toolbar names the folder again.
menubartitle menubar.repository.alias.edit Edit Alias
menubartitle menubar.repository.alias.remove Remove Alias
menubar menubar.repository.alias.edit
expect dialog.title Create Alias
expect dialog.submit Create Alias
type field:alias First app
wait dialog.submit
click dialog.submit
gone dialog.title
expect toolbar.repository First app
run grep -q '"First app"' $tmp/state/state.json
menubar menubar.repository.alias.edit
expect dialog.title Edit Alias
expect dialog.submit Save
expect field:alias First app
click dialog.cancel
gone dialog.title
menubar menubar.repository.alias.remove
expect toolbar.repository one
run ! grep -q '"First app"' $tmp/state/state.json
click toolbar.repository
checked repository:$tmp/one
closemenu
quit
SCRIPT
session
test "$(git -C "$tmp/one" log -1 --format=%s)" = "Alpha more"
test "$(git -C "$tmp/one" show --name-only --format= HEAD)" = "alpha.txt"
test "$(git -C "$tmp/one" status --porcelain)" = " M beta.txt"
test "$(git -C "$tmp/two" status --porcelain)" = "$(printf ' M gamma.txt\n?? delta.txt')"
}

# ---- git asks ----
# ---- the groups of the repositories ----
part_repository_groups() {
begin repository-groups
numbers_repo
open_repo
# Two repositories more, added from the list, which has no header while no group holds one; then
# the settings' pane Repositories makes two groups, names them, refuses a name taken, and moves a
# repository into one by its pop-up and into the other by a drag onto it, each change saved at
# once; the list shows the groups as its sections, under their names and Other, and the filter over
# them (ADR 0296).
mkdir "$tmp/one" "$tmp/two"
git -C "$tmp/one" init -q -b main
git -C "$tmp/one" commit -q --allow-empty -m "One's first"
git -C "$tmp/two" init -q -b main
git -C "$tmp/two" commit -q --allow-empty -m "Two's first"
cat > "$tmp/script" <<SCRIPT
wait changes.filesLabel
click toolbar.repository
pick menu.addLocalRepository
type field:path $tmp/one
wait dialog.submit
click dialog.submit
gone dialog.title
expect toolbar.repository one
click toolbar.repository
pick menu.addLocalRepository
type field:path $tmp/two
wait dialog.submit
click dialog.submit
gone dialog.title
expect toolbar.repository two
click toolbar.repository
menu 13
item repositoryList.editGroups Edit Groups…
pick repositoryList.editGroups
keytitle Repositories
toolbarselected settings.pane.repositories
rows settings.groups 0
rows settings.groupedRepositories 3
disabled settings.group.remove
is settings.repositoryGroup:$tmp/one None
click settings.group.add
rows settings.groups 1
expect field:groupName New Group
holds grep -Eq '"name": ?"New Group"' $tmp/state/state.json
type field:groupName Work
leave field:groupName
holds grep -Eq '"name": ?"Work"' $tmp/state/state.json
choose settings.repositoryGroup:$tmp/one Work
is settings.repositoryGroup:$tmp/one Work
click settings.group.add
rows settings.groups 2
type field:groupName work
leave field:groupName
expect field:groupName.error A group named Work already exists
type field:groupName Mine
leave field:groupName
gone field:groupName.error
holds grep -Eq '"name": ?"Mine"' $tmp/state/state.json
# A repository's row dragged onto a group moves it there, as its pop-up does: the group under the
# drag is highlighted, held over one not selected.
select settings.group:0
expect field:groupName Work
dragover settings.groupedRepository:$tmp/two settings.group:1
$(light_and_dark $out/31f-settings-repository-dragged $out/31g-settings-repository-dragged-dark)
dragend
drop settings.groupedRepository:$tmp/two settings.group:1
is settings.repositoryGroup:$tmp/two Mine
$(light_and_dark $out/31a-settings-repositories $out/31b-settings-repositories-dark)
key cmd+w
gone field:groupName
click toolbar.repository
menu 18
item repositoryList.header:0 Work
item repositoryList.header:1 Mine
item repositoryList.header:2 Other
item repository:$tmp/one one
snapshot $out/31c-repository-groups-list
appearance dark
snapshot $out/31d-repository-groups-list-dark
appearance light
# The filter over the sections: a section it leaves empty goes, with its header.
type repositoryList.filter tw
menu 10
item repositoryList.header:0 Mine
item repository:$tmp/two two
snapshot $out/31e-repository-groups-filter
type repositoryList.filter
menu 18
closemenu
quit
SCRIPT
session
# The next start reads the groups again: a repository moved out of its group with None, and the
# group removed, which leaves the other.
cat > "$tmp/script" <<SCRIPT
wait changes.filesLabel
key cmd+,
keytitle Repositories
rows settings.groups 2
select settings.group:0
expect field:groupName Work
is settings.repositoryGroup:$tmp/one Work
choose settings.repositoryGroup:$tmp/one None
is settings.repositoryGroup:$tmp/one None
click settings.group.remove
rows settings.groups 1
expect field:groupName Mine
holds ! grep -Eq '"name": ?"Work"' $tmp/state/state.json
key cmd+w
gone field:groupName
click toolbar.repository
item repositoryList.header:0 Mine
item repositoryList.header:1 Other
menu 16
closemenu
quit
SCRIPT
session
grep -Eq '"name": ?"Mine"' "$tmp/state/state.json"
}

part_git_asks() {
begin git-asks
identity
# git's questions in their dialogs, through the askpass helper of the bundle
# (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md), in a session recorded with a state of
# its own. A remote over HTTP, the program `zig build smoke` hands this script, wants the password
# of ada: a clone from it asks for a username and a password, answered by Return, and a fetch
# from a URL that names ada asks for the password alone, cancelled by Escape. An ssh of the
# script's, which git runs for the remote's URLs over ssh, asks what OpenSSH asks, through the
# helper, and runs git's command on this machine: a host seen for the first time, trusted once
# for the fetch and the sync of the issues after it; the passphrase of a key outside the home,
# whose path is longer than ssh names, typed once for the two; and a
# question of its own, cancelled. The recorded log holds none of what was typed into a secure field.
mkdir "$tmp/http" "$tmp/asking-state" "$tmp/asked" "$tmp/fakessh"
git init -q -b main "$tmp/asked-source"
echo asked > "$tmp/asked-source/asked.txt"
git -C "$tmp/asked-source" add asked.txt
git -C "$tmp/asked-source" -c user.name=Test -c user.email=t@example.com commit -qm "Add asked"
git clone -q --bare "$tmp/asked-source" "$tmp/http/r.git"
git -C "$tmp/http/r.git" update-server-info
password=smoke-password-4711
passphrase="smoke passphrase 0815"
answer=smoke-answer-1234
# The remote runs until the part ends, however it ends: a shell holds it, and kills it once the
# pipe the part holds open closes. It says its port first.
mkfifo "$tmp/http-hold" "$tmp/http-port"
sh -c '"$@" > "$0" & read -r _; kill $!' "$tmp/http-port" "$remote" "$tmp/http" ada "$password" < "$tmp/http-hold" &
exec 3> "$tmp/http-hold"
read -r port < "$tmp/http-port"
cat > "$tmp/fakessh/ssh" <<'SSH'
#!/bin/sh
# ssh as git starts it, `[<option>…] <host> <command>`: it asks what OpenSSH asks, through
# SSH_ASKPASS, and runs the command here. A host trusted once is kept in known_hosts, and asked
# for no more; a passphrase is asked at each connection.
for word; do host="$command"; command="$word"; done
refuse() {
    echo "$1" >&2
    exit 255
}
known="$HOME/.ssh/known_hosts"
case "$host" in
*@trust.example)
    if ! grep -q '^trust.example ' "$known" 2> /dev/null; then
        question="$(printf "The authenticity of host 'trust.example (127.0.0.1)' can't be established.\n\
ED25519 key fingerprint is: SHA256:uNiVztksCsDhcc0u9e8BujQXVUpKZIDTMczCvj3tD2s\n\
This key is not known by any other names.\n\
Are you sure you want to continue connecting (yes/no/[fingerprint])? ")"
        said="$("$SSH_ASKPASS" "$question")" && test "$said" = yes || refuse "Host key verification failed."
        mkdir -p "$(dirname "$known")"
        echo "trust.example ssh-ed25519 AAAA" >> "$known"
    fi
    ;;
*@key.example)
    key="$(dirname "$HOME")/keys/a-folder-with-a-name-long-enough-that-the-path-of-the-key-is-longer/id_ed25519"
    said="$("$SSH_ASKPASS" "Enter passphrase for key '$(printf %.100s "$key")': ")" &&
        test "$said" = "smoke passphrase 0815" || refuse "git@key.example: Permission denied (publickey)."
    ;;
*@other.example)
    "$SSH_ASKPASS" "git@other.example's password: " > /dev/null || refuse "git@other.example: Permission denied."
    ;;
esac
exec sh -c "git ${command#git-}"
SSH
chmod +x "$tmp/fakessh/ssh"
# The key's path as ssh names it, cut at 100 bytes, which the dialog ends with an ellipsis. The
# script names it in braces: in a locale of UTF-8, the bash of macOS reads the first byte of the
# ellipsis after it as a letter of the variable's name.
cut_key="$(printf %.100s "$tmp/keys/a-folder-with-a-name-long-enough-that-the-path-of-the-key-is-longer/id_ed25519")"
cat > "$tmp/script" <<SCRIPT
# A state of its own starts with the onboarding, filled from git's global config.
expect welcome.name Ada Lovelace
click welcome.finish
wait blank.clone
click blank.clone
expect dialog.title Clone a Repository
type field:source http://127.0.0.1:$port/r.git
type field:path $tmp/asked
wait dialog.submit
click dialog.submit
# The clone asks over its dialog, and no overlay of the clone hides the question.
expect dialog.title Sign in to 127.0.0.1:$port
expect dialog.message Personal Access Token (PAT)
gone dialog.explanation
gone busy
wait field:username
wait field:password
focused field:username
disabled dialog.submit
snapshot $out/33-sign-in
type field:username ada
type field:password $password
wait dialog.submit
snapshot $out/33-sign-in-typed
key return
expect toolbar.repository r
gone dialog.title
run test -f $tmp/asked/r/asked.txt
# A URL that names the username: the dialog asks for the password alone, and Escape cancels.
run git -C $tmp/asked/r remote set-url origin http://ada@127.0.0.1:$port/r.git
menubar menubar.remote.fetch
expect dialog.title Sign in to 127.0.0.1:$port
wait field:password
gone field:username
focused field:password
snapshot $out/34-sign-in-password
key escape
gone dialog.title
idle
gone dialog.title
# The questions of ssh.
run git -C $tmp/asked/r config core.sshCommand $tmp/fakessh/ssh
run git -C $tmp/asked/r remote set-url origin ssh://git@trust.example$tmp/http/r.git
menubar menubar.remote.fetch
expect dialog.title Trust trust.example?
expect dialog.message SHA256:uNiVztksCsDhcc0u9e8BujQXVUpKZIDTMczCvj3tD2s
expect dialog.submit Trust
snapshot $out/35-trust-host
click dialog.submit
gone dialog.title
run git -C $tmp/asked/r remote set-url origin ssh://git@key.example$tmp/http/r.git
menubar menubar.remote.fetch
expect dialog.title SSH Key Passphrase
expect dialog.message Enter the passphrase for the key ${cut_key}…
expect dialog.submit Unlock
focused field:passphrase
disabled dialog.submit
type field:passphrase $passphrase
wait dialog.submit
snapshot $out/36-passphrase
click dialog.submit
gone dialog.title
idle
gone dialog.title
run git -C $tmp/asked/r remote set-url origin ssh://git@other.example$tmp/http/r.git
menubar menubar.remote.fetch
expect dialog.title Git Asks
expect dialog.message git@other.example's password:
gone dialog.explanation
focused field:answer
type field:answer $answer
wait dialog.submit
snapshot $out/37-git-asks
click dialog.cancel
gone dialog.title
idle
gone dialog.title
quit
SCRIPT
GITDESK_STATE_DIR="$tmp/asking-state" GITDESK_RECORD="$out/asking.log" session
exec 3>&-
test "$(git -C "$tmp/asked/r" rev-parse origin/main)" = "$(git -C "$tmp/asked-source" rev-parse main)"
# The secure fields' text reached the core, which answered git with it, and is in no line of the log.
grep -q '"SignInDialog"' "$out/asking.log"
grep -q '"PassphraseDialog"' "$out/asking.log"
test "$(grep -c -F -e "$password" -e "$passphrase" -e "$answer" "$out/asking.log")" = 0
}

# ---- a quit at the start ----
part_quit_at_start() {
begin quit-at-start
numbers_repo
open_repo
cp "$tmp/state/state.json" "$tmp/saved.json"
# A git whose version takes three seconds holds the start, which reads it first: ⌘Q comes while
# it runs, twice, and the app ends once the core has ended the session
# (docs/adr/0265-a-quit-runs-the-machines-quit-operation-whatever-blocks.md).
mkdir "$tmp/bin"
cat > "$tmp/bin/git" <<GIT
#!/bin/sh
for word; do [ "\$word" = --version ] && sleep 3; done
exec $(command -v git) "\$@"
GIT
chmod +x "$tmp/bin/git"
cat > "$tmp/script" <<SCRIPT
quit
quit
wait the.app.did.not.end.at.the.quit
SCRIPT
PATH="$tmp/bin:$PATH" GITDESK_RECORD="$out/quit-at-start.log" session
# The core took the first quit while the start ran, before a window opened; the second was the
# same quit, on its way, so the shell sent no other. The save saved nothing over the windows
# saved, as the start had read no state.
test "$(grep -c '"action":"app.quit"' "$out/quit-at-start.log")" = 1
test "$(grep -c -e '"State.Windows"' -e '"Op.OpenWindow"' "$out/quit-at-start.log")" = 0
cmp "$tmp/state/state.json" "$tmp/saved.json"
}

part_drive() {
begin drive
published_repo
open_repo
# A driven session, as `zig build drive` starts one, given commands by gitdesk-drive with its
# folder of pictures, $tmp/pictures, which `ended` ends.
mkdir "$tmp/drive" "$tmp/pictures"
echo "$tmp/drive" > "$tmp/pictures/session"
(
    status=0
    GITDESK_UI_DRIVE="$tmp/drive" GITDESK_RECORD="$out/drive.log" "$app" || status=$?
    echo "$status" > "$tmp/pictures/ended"
) &
driven=$!
trap 'pkill -P "$driven" 2> /dev/null || true; pkill -x TextEdit || true' EXIT
give() { "$drive_client" "$tmp/pictures" "$@"; }
give shot
# TextEdit comes in front of GitDesk, as an editor does at Open in Editor: a click on GitDesk's
# window makes it active again, as a person's does, and selects the row History of the sidebar.
echo note > "$tmp/note.txt"
open -a TextEdit "$tmp/note.txt"
tries=0
until lsappinfo info -only name "$(lsappinfo front)" | grep -q '"TextEdit"'; do
    tries=$((tries + 1))
    [ "$tries" -lt 100 ] || { echo "smoke: drive: TextEdit did not come in front" >&2; return 1; }
    sleep 0.1
done
# The points of the pictures: the row History of the sidebar; the titles Branch and View of the
# menu bar, and the item Changes of the menu View; the branch main in the sidebar, under feature,
# and Rename… in the menu that opens where it was clicked. A change of the window's layout or of
# the menus moves them.
give click 85 142
grep -q '"action":"area.select","payload":{"AreaChoice":{"area":"history"' "$out/drive.log"
# A click on a title of the menu bar while another menu is open opens that menu, whose item
# Changes then selects the Changes again.
give click 395 15
give click 254 15
give click 287 101
grep -q '"action":"area.select","payload":{"AreaChoice":{"area":"changes"' "$out/drive.log"
give right-click 87 334
give click 132 405
give type trunk-2
give key return
# A double click on the renamed branch checks it out, as a person's does: Switch Branch of the
# dialog that asks what becomes of the changes leaves them on feature. Return presses it: a
# dialog's buttons lie where the window's size puts them, which the screen's bounds.
give double-click 87 334
give key return
tries=0
until [ "$(git symbolic-ref --short HEAD)" = trunk-2 ]; do
    tries=$((tries + 1))
    [ "$tries" -lt 100 ] || { echo "smoke: drive: the double click checked out no trunk-2" >&2; return 1; }
    sleep 0.1
done
give end
wait "$driven"
test "$(cat "$tmp/pictures/ended")" = 0
trap - EXIT
pkill -x TextEdit || true
# A picture of each command, and the rename in git.
test "$(ls "$tmp/pictures"/*.png | wc -l)" -eq 12
test "$(grep -c . "$tmp/pictures/commands.log")" -eq 12
git rev-parse --verify -q refs/heads/trunk-2 > /dev/null
test -z "$(git rev-parse --verify -q refs/heads/main || true)"
}

# Another GitDesk of this user, such as the app of another worktree, takes the activation and the
# clipboard from the one a part drives: no part starts beside one. One of another user's session
# takes neither.
alone() {
    others="$(pgrep -x -U "$(id -u)" GitDesk || true)"
    [ -z "$others" ] && return
    echo "smoke: $part: another GitDesk runs, which a part does not start beside:" >&2
    ps -o pid=,command= -p $others >&2
    return 1
}

# A driven session on the sample $drive (at the top): the sample built in the folder of the part
# `session`, the onboarding finished and the repository added in a first session, and the app on
# it, which takes the commands of gitdesk-drive from $out/drive until `end`, or until none came
# for 10 minutes; then the check of the sample's tasks, as $out/drive/check.txt. On this display
# with a <dir>, the folder of the session is named in <dir>, as the host names it for a run in
# the second user's session, and <dir> gets the check and `ended` at the end.
if [ -n "$drive" ]; then
    part=drive attempt=1
    alone
    begin session
    identity
    "$sample_repos" build "$tmp/samples" "$drive"
    open_repo "$tmp/samples/$drive"
    mkdir "$out/drive"
    if [ -n "$drive_dir" ]; then
        echo "$out/drive" > "$drive_dir/session"
        trap 'status=$?; rm -f "$drive_dir/session"; cp "$out/drive/check.txt" "$drive_dir/" 2> /dev/null;
            echo "$status" > "$drive_dir/ended"' EXIT
        echo "drive: give the session commands with $drive_client $drive_dir <command>"
    fi
    GITDESK_UI_DRIVE="$out/drive" "$app"
    "$sample_repos" check "$tmp/samples" "$drive" > "$out/drive/check.txt"
    cat "$out/drive/check.txt"
    echo "ok: $out"
    exit 0
fi

# Each part chosen, in a subshell of its own, which a failure ends, and the run with it. The ERR
# trap reaches the part's functions (-E) and says the command that failed; the run's end says the
# part. A part whose session failed after another app was made active (the UI script's exit code
# $disturbed) runs again from nothing, three times at most: the app that took the activation
# closed a popover or a menu, and the part failed by that and not by the app.
disturbed=86
set -E
trap '[ $? -eq 0 ] || echo "smoke: the part $part failed; the run is in $out" >&2' EXIT
for part in $chosen; do
    started=$(date +%s)
    attempt=1
    while :; do
        alone
        # The subshell is not the left side of a `||`, where bash would not end it at a failure.
        set +e
        (
            set -e
            trap 'failed $? "$BASH_COMMAND"' ERR
            "part_$(echo "$part" | tr - _)"
        )
        status=$?
        set -e
        [ "$status" -ne 0 ] || break
        [ "$status" -eq "$disturbed" ] && [ "$attempt" -lt 3 ] || exit "$status"
        echo "smoke: $part was disturbed by another app; it runs again" >&2
        attempt=$((attempt + 1))
    done
    echo "smoke: $part passed in $(($(date +%s) - started)) s"
done
echo "ok: $out"
