# What a person checks by hand

What no test repeats in the macOS shell: the smoke test drives the app by a UI script, which
posts keys and clicks, reads a control's help as text and captures its snapshots from the
screen: what a snapshot of the smoke test shows is looked at there, and is not in this list. The
list is walked once per milestone, on a screen, with a real mouse and keyboard, in light and
in dark mode. What was done once says so.

## To look at on a screen

- [ ] Hover states, tooltips, and the popups of the forms
- [ ] The help of a dimmed item of the menu bar, such as Repository › Push while the branch is
  up to date, shown on a pause over the item; the UI script reads it as text alone
- [ ] An app started from the Finder whose core ends at a failed assertion: macOS's dialog that
  GitDesk quit unexpectedly, and the windows that open again at its Reopen
- [ ] The app started with `GITDESK_STATE_DIR` set to a relative path, as `state`: the alert
  "GitDesk can't start" says "GitDesk could not be set up with its settings.", and Console shows
  the line "the core could not be created" with `StateDirNotAbsolute`
  ([ADR 0275](adr/0275-the-librarys-create-says-why-it-made-no-core.md))
- [ ] The changes' header, which names the branch (`branchLabel`) at its trailing end
- [ ] A link of the summary or the description of a commit in the history: the pointing hand
  over it, its tooltip, a click that opens it, and VoiceOver, which names it a link and opens it
  with VO-Space; the UI script posts its click at the link's place alone
- [ ] The place of commits moved by the keyboard beside the table's own drop line: the smoke
  test's snapshots `14i-drop-line-*` (a drag held over a gap, the table's line) and
  `14i-move-*` (the keys at the same gap, the shell's copy), at the newest end, between two
  rows and under the last row that can be written again, light and dark, and `*-orange` in
  another accent color. The rows of the list are 36 points lower in `14i-move-*`, under the
  hint. Read from their pixels once (2026-11-26): the same, x 420 to 985 and 4 pixels tall at
  2×, (0, 92, 215) light, (0, 81, 197) dark, (198, 82, 24) orange in dark, one off in a channel
  at the newest end, where the edge of the scroll view tints the table's
- [ ] `RemoveMissingRepositoryDialog`, which no session of `shells/macos/smoke.sh` opens
- [ ] A diff coloured by its language with Increase Contrast on (System Settings › Accessibility
  › Display), light and dark: each colour darker in the light appearance and lighter in the
  dark than without it, readable on the tint of a line added or removed
  (docs/ux/macos-conventions.md, "The colours of a diff's text"); the UI script draws the app
  light or dark, and AppKit gives an app no appearance of increased contrast that it sets itself
- [ ] The graph of the history with Increase Contrast on, light and dark: each lane's colour
  told apart from the others and from the list's background (docs/ux/macos-conventions.md,
  "The graph of a history"), for the reason the item above gives
- [ ] The group of worktrees in the sidebar and its "+" button, which shows with the group's
  disclosure control while the pointer is over the header, just before it, and both go as the
  pointer leaves; the smoke test's snapshots show neither, as no pointer is over a header
- [ ] A group of the sidebar closed by its header, then a quit and a start: it is still closed,
  for that repository alone
- [ ] A tag made in GitDesk on a commit the remote has: the remote's button says Push with "1↑",
  the commit shows the mark of one not pushed, both stay after a quit and a start, and a push
  takes them away ([ADR 0253](adr/0253-a-tag-made-in-gitdesk-waits-for-the-next-push.md))
- [ ] The filter's field of the changed files, its popover and the button that clears it
- [ ] The completion list of the commit form and of an issue's text typed into by hand, on a
  keyboard of another layout too: a click on a row inserts it, a click elsewhere and ← → close
  it, it opens above the line near the screen's bottom, and VoiceOver reads its rows; in New
  Issue's description it stands over the sheet, and Escape closes it before the sheet
- [ ] The toolbar's items in the overflow menu as the window narrows, and a list or the diff
  settings opened from an item there (they open where the pointer is)
- [ ] The toolbar's repository button with VoiceOver: it says "Current Repository" and the name
  of the repository open, and a long name is cut at its end with the chevron still shown
- [ ] The board of the issues with VoiceOver: a column is read as a list by its name, a card by
  its title and its state, the card selected as selected; and a trackpad's swipe over a column
  scrolls its cards, and sideways the board
- [ ] A card of the board dragged with the trackpad, in light and dark: the drag starts once the
  pointer moved a little and a click still selects; the image is the card not selected and
  translucent; a line shows between the cards where it lands, and none over its own place, a
  column in italics or done work for a parent with an open sub-issue; a column scrolls near its
  top and bottom, the board near its edges; Escape and a drop outside the board slide the image
  back; a drag onto another window of GitDesk or onto another app is refused. The smoke test
  calls the columns' methods of a drop, and draws no drag's image
- [ ] A row of the sheet Edit Columns dragged with the trackpad: the table draws its line between
  two rows and none at the row's own place, the row lands there and stays selected; a click on
  the name of the row selected edits it in place, Escape gives the name back, Return ends the
  edit with the sheet open, Tab and Shift-Tab leave it, and a secondary click opens Move Up, Move
  Down and Remove Column. The smoke test calls the table's data source for the drop, and sets the
  names through the fields' delegate
- [ ] Hide Whitespace turned on over a file whose indentation alone changed, in the changes and
  in the history: the diff is read again and says "Only whitespace changes found", a file
  included in part is left out, and turned off the lines come back and can be picked
- [ ] Several windows: each a little below and right of the one before, titled by its repository
  or "No Repository", the Window menu listing them; the settings and About in windows of their
  own, dimmed minimize and zoom, closed by their buttons, ⌘W and Escape; About's release notes
  and third-party notices scrolled to their end and read by VoiceOver, the notices, some 330 KB
  with those of the grammars, shown at once; the app with no window
  after the last closes, File › New Window ⌥⌘N; Quit with two windows open, and both open again
  at the next start, the one used last in front
- [ ] GitDesk behind another app's window for ten minutes, with two windows of repositories that
  have a remote open, while its fetches in the background run, one failing offline: no window of
  GitDesk comes in front of the other app's, and none does as GitDesk starts while another app
  is clicked before its windows show, nor while agents add and remove worktrees, commit and rebase
  in the repository from outside (the smoke part `behind` holds changes read and a window opened
  while another app is active, not the fetch, which comes every five minutes)
- [ ] A logout of macOS, and a restart, while a push runs: GitDesk shows "Quitting…" with the
  push's words, macOS waits for it, and the logout goes on once the push has ended; ⌘Q pressed
  again meanwhile changes nothing
  ([ADR 0265](adr/0265-a-quit-runs-the-machines-quit-operation-whatever-blocks.md))
- [ ] The menu bar opened by a real click: the services the system lists under GitDesk ›
  Services, Hide GitDesk ⌘H, Hide Others ⌥⌘H and Show All, Edit › Delete in a text field, View ›
  Enter Full Screen, View › Hide Toolbar in the settings' window disabled and About's Show
  Toolbar disabled, and the Help menu's search
  (the smoke test's snapshots show a copy of each menu popped up in the window, which has no
  Help search)
- [ ] Help › GitDesk Help and Report Issue… open `https://github.com/brodo/GitDesk` and its
  issues in the default browser (under the smoke test's UI script no browser opens: the script
  answers the address)
- [ ] A page of the help that doesn't open, such as Report Issue… with no browser able to open
  it: an alert titled "Couldn't Open the Page" in bold, at most two lines, the cause under it in
  the smaller informative text, and OK the default button, which Return presses; a sheet of the
  window in front, and a window of its own with no window open; read by VoiceOver, its title
  then its text; in light and dark mode
  ([ADR 0270](adr/0270-the-apps-error-has-a-model-the-app-core-builds.md))
- [ ] Help › Show Keyboard Shortcuts against the menus opened by a real click: each key the
  window lists is the one its menu item shows, the list scrolled to its end, and read by
  VoiceOver, each item's title with its key
- [ ] VoiceOver on the dialogs of git's questions: the secure fields read as secure, with no
  character spoken, and their labels and the explanation read
  ([ADR 0252](adr/0252-git-asks-for-credentials-in-a-dialog.md))
- [ ] Password AutoFill in the sign-in dialog: the system's Passwords… under the field, filling
  Username and Password from a saved password, and nothing offering to save what was typed
- [ ] Review Branches… over a repository with more branches than its list shows: the list
  scrolled by a trackpad to its end, and VoiceOver reading each box with its branch, then its
  marks and when it was last committed to
- [ ] The snapshots of a smoke run in the second user's session (`zig build smoke`), its runner a
  LaunchAgent of that user: the window drawn with its glass and sidebar, as on this display, an
  open menu's picture with its items, on glass with nothing behind it, and no question of the
  system left open in that session, such as one to record the screen

## To do with a real mouse

- [ ] A drag of the window's edge and of a divider
- [ ] The slider over the diff of an image that changed, dragged in Swipe and in Onion Skin, and
  a drag across the images of Swipe: the split and the opacity follow the pointer live; images
  of each format, a JPEG, a WebP and an AVIF among them, and one with transparent pixels, light
  and dark
- [ ] A row of the list of repositories with Option held, which opens the repository in a window
  of its own; one open in another window brings that window forward
- [ ] A double click on a worktree's row, which the outline never selects
- [ ] The combo box of a worktree's branch, and the popups and radio buttons of the forms
- [ ] The list of the branches to compare with opened by a real click on the toolbar's button, a
  branch picked with the mouse and with the arrow keys from its filter, and the counts of each row
  as its badge
- [ ] The toolbar's button of the comparison in the overflow menu of a narrow window, by a real
  click on its chevron: Compare to Branch opens a submenu of the branches with their counts as
  badges, the one compared checked, which compares with the branch picked, and End Comparison
  after a separator while a comparison is shown
- [ ] A program picked in the pane Integrations of the settings
- [ ] The menus of an issue's fields opened by a real click on their chevrons, in the detail and
  in the sheet New Issue: each opens under its button, the items checked are those in effect,
  and a pick closes it and writes at once; the smoke test opens and picks them through the
  buttons' own click and action
- [ ] The settings' panes by real clicks on the toolbar: each fits a 13-inch display at its
  default resolution, the window grows and shrinks to the pane from its top, the button of the
  pane shown is marked, and VoiceOver reads the buttons; a text field of the Git pane left by Tab,
  by a click in another field and by a click on a toolbar button writes git's global config, and
  ⌘W with a field still being edited writes it before the window closes
  ([ADR 0260](adr/0260-the-settings-apply-a-change-at-once-in-a-pane-per-region.md))
- [ ] Commits dragged in the history, between rows and onto one, which the UI script can't do:
  done once, with no file changed
- [ ] A commit dragged under the last row of the history, with more to load and with the first
  commit as the last row: it lands under that row, and under the first commit it is the new
  first commit; under a merge's row the drop is not taken
- [ ] Commits dragged from the history onto a local branch's row of the sidebar: the row
  highlighted as the target and the pointer's copy badge, none on a remote's branch, a remote or a
  folder; the UI script drops through the data sources and sees neither
- [ ] Lines picked by a drag in the diff's gutter, and its menu opened by a right click: done
  once
- [ ] In the split layout, the gutter of each side under the pointer, and a drag that starts in
  one side's gutter and goes to the other side: the lines between highlighted on both sides
- [ ] The items that copy: a file's path and relative path, a branch's name and a commit's sha
  and tag were copied once
- [ ] Text of a diff selected by a drag with the mouse, from the middle of a line, past the top
  and the bottom of the pane so it scrolls, in the split layout the other side scrolling with
  it; a click with Shift, a triple click and Shift with the arrow keys; the I-beam over the text
  and the arrow over the gutter; the selection's tint turned grey once another view or window
  has the focus; the copy pasted in another app
- [ ] The find bar of the diff on a real keyboard: ⌘F, typing, Return and ⇧Return in its field,
  ⌘G and ⇧⌘G while its field has the focus, ⌘E with a selection, ⌥⌘F, and Escape; the matches
  in sight shown by the bar while it finds, the find indicator on the match, its options menu
  (Ignore Case, Contains and Starts With) and no Replace; VoiceOver reading the bar; in the
  split layout the rows staying level as the bar opens and closes on one side, scrolled to the
  bottom too, and with a bar open on both sides
- [ ] A diff of tens of thousands of lines scrolled from the top to the bottom by its scroller
  and the scroll wheel: the rows stay level with the gutter, and the scroll doesn't stall
- [ ] A summary typed beside a diff of tens of thousands of lines, in the app built
  `-Doptimize=ReleaseSafe`: each keystroke shows at once, as beside a short diff; a click in
  the diff's text, which reads its rows again, shows its insertion point without a stall a
  person notices

## To press on a real keyboard

The smoke test presses shortcuts as keys the UI script posts, made from their codes on a US
keyboard.

- [ ] ⇧⌘E, ⇧⌘N and ⌘5 (View › Reflog). Pressed once: ⌘1, ⌘2, ⌘3, ⌘4, ⌘,, ⌘N,
  ⌘T, ⇧⌘O, ⇧⌘U, ⌘⌫ and ⌘O
- [ ] ⌘⌫ while a text is edited, which is the text's: tried once; the smoke test holds it by
  the dialog that doesn't open, not by the text deleted
- [ ] Commits moved by the keyboard in the history, with increased contrast turned on: the line
  and the rows lifted under it, one row and two, light and dark; the smoke test's snapshots have
  the system's contrast
- [ ] The arrows in the tree of branches: whether they close a folder from a branch in it,
  where a folder is never selected
- [ ] With VoiceOver on (⌘F5): a row of the changed files says the file's name, whether its box
  is checked, and its kind; a commit's row says its arrow while not pushed; a branch's row its
  checkmark while checked out; a dialog's field its label; the toolbar's diff settings and the
  remote's menu their names; and Space in the list of the changes includes or leaves out the
  file selected, with Full Keyboard Access on too. The smoke test reads the labels as text alone
- [ ] The keys of an issue's detail, which the smoke test drives by clicks: Return saves the title
  and Escape cancels its edit, ⌘Return saves the description while Return breaks its line, and
  ⌘Return writes the comment; in the sheet New Issue, a comma and Return turn a new label into a
  token
- [ ] The keyboard through the sheet New Issue and the comment field, with full keyboard access on
  and off: Tab from the title into the description and out of its body text to the next control,
  ⇧Tab back, Tab nesting an item of a list, ⌃Tab leaving the field from an item and from a code
  block, and ⌘I italic in the description and New Issue… again once the sheet ends with the focus
  in it
- [ ] The rich text editor of an issue's text, typed into by hand: typing, the selection,
  undo and redo of typing and of each format command, ⇧Return breaking a line within a
  paragraph, Delete at the start of an item and of a heading, Tab and ⇧Tab in an item, Return on
  an empty last line of a code block, a click on a task's checkbox, Add Link… ⌘K and its popover,
  a text with marks typed (`**a**`, `- `), which stays text, and text pasted from Safari and from
  TextEdit, reduced to the styles the editor knows; the smoke test types through the text view's
  calls and the keys it posts
- [ ] An issue's description and a comment read, by hand: a drag selects across blocks, ⌘C copies
  the text, a real click on a link opens its page in the browser and a click on a task's checkbox
  changes nothing, the pointer a hand over a link with its address as its tooltip; and with
  VoiceOver on each reads as a static text with its text
- [ ] The references of an issue's text read, by hand: a real click on each kind of chip, the
  pointing hand over one offered and the arrow over one withheld, its fill darker while the mouse
  is down, its tooltip; a chip of a long path cut in its middle; ⌘C over chips pasted into TextEdit
  as their words; Tab and ⇧Tab through the links and chips, a table's too, and on out of the text,
  Return following the one selected; Increase Contrast outlining a chip; and with VoiceOver on
  (⌘F5), VO-arrows over the text reading each chip as a link, "Issue #…, link", "Commit …, link",
  VO-Space following it, a withheld one dimmed
- [ ] A table of an issue's text read, by hand: a table wider than the page scrolled sideways by
  a trackpad's two fingers and by Shift and the wheel, a scroll mostly up or down over it moving
  the page, its overlay scroller; a drag from the text before it to the text after outlines it,
  ⌘C pastes into TextEdit and Numbers as rows of tab-separated cells, a double click in a cell
  selects a word there alone; and with VoiceOver on (⌘F5) it reads as a table of its rows and
  columns, the header's cells as column headers, VO-arrows moving cell by cell
- [ ] A table of an issue's text edited, by hand: real keys through it, the arrows from the line
  over it, under it and beside it into its cells and out, ↑ and ↓ between the lines of a cell
  that wraps, Tab and Return, ⌃Return in a cell; a click in a cell and beside the table; the
  context menu's commands and their undo and redo mixed with typing in the text and in cells; a
  word completed in a cell, its list under the cell's caret; text pasted from Safari and TextEdit
  into a cell, put on one line; a table copied with the text around it and pasted into another
  issue's description as a table; an input method typing in a cell; and the widths of a column
  that grows while typing, which fit their content again once the focus leaves the table
- [ ] An input method in the rich text editor, such as Japanese or the accent menu of a held
  key: the marked text, which the editor leaves alone until it is committed
- [ ] With VoiceOver on: the rich text editor reads its text, the comment field its label
  "Comment" and its placeholder "Add a comment", and its bar of format controls each
  control by its name, whether it is on, and the pop-up of a paragraph's kind its value
- [ ] The pills of a template's placeholders in the commit form and the settings' Message: a click
  on one selects it whole, the arrows move over it, Delete after it and forward Delete before it
  remove it whole, ⌘Z after typing over one brings it back, ⇧Tab steps back from the description
  into the summary, and with VoiceOver on (⌘F5) a pill is read by its name, in its line and as
  the selection, not as its marks
- [ ] With VoiceOver on: the chevrons of an issue's fields say the field's name, and the items of
  their menus an issue's state before its title
- [ ] With VoiceOver on: View › Show Issues in Sidebar, Show Milestones in Sidebar and Show Reflog
  in Sidebar say whether they are checked, and Show Milestones in Sidebar that it is dimmed
  while the Issues are hidden; the smoke test reads the checkmarks of a copy of the menu
- [ ] Sync Issues against a slow remote: the spinner in its place while it runs, the remote's
  button busy, and Cancel in the pill of the calls; the smoke test's local remote ends too soon to
  see the spinner
- [ ] Cancel of a clone or a push, disabled from the click until the call ends: too brief for the
  smoke test to see, where git ends at once on its signal

## What reaches outside the app

Run by hand alone:

- [ ] The folder picker, a panel another process draws
- [ ] The three items of the menu of a changed or a committed file that open it: in the
  Finder, the editor and the default program; and File's for the file selected
- [ ] The Repository menu's items that open the repository in the editor, in Terminal and in
  the Finder, by the menu, and the editor and the Finder by ⇧⌘A and ⇧⌘F
- [ ] Repository › Open With… and ⌥⇧⌘A: an application picked in the panel by a person, and its
  Open, which open the repository's folder in it, where the smoke test answers the panel by
  its UI script; Cancel, which opens nothing
- [ ] Showing a worktree in the Finder
- [ ] The settings' button that opens git's global config
- [ ] The error dialog's *Open in Terminal*, offered after a command of git failed
- [ ] GitDesk › Install Command Line Tool… where `/usr/local/bin` is the administrator's: the
  system's dialog for the administrator's password, the link made once it is given, and its
  Cancel, which ends in the app's error "the administrator's password was not given"; the
  smoke test makes its link in a folder of its own
  ([ADR 0294](adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md))
- [ ] `gitdesk`, `gitdesk history main` and `gitdesk commit HEAD~1` in Terminal, in a folder of a
  repository of the list, with GitDesk running and with it quit: `open -a` hands the app the
  request, and the repository's window comes forward at what was asked; the smoke test hands
  the app its URLs by its UI script, so that no second copy of the app starts on the person's
  state
- [ ] A folder dropped on GitDesk's icon in the Dock, of a repository of the list and of none:
  its window comes forward, or Add Local Repository opens with the folder
- [ ] A long notice over the diff of a window at its least width, which wraps within its box and
  pushes the diff down; VoiceOver reading the notice of a dialog and of
  the changes

Not run by anyone:

- [ ] git's questions with the person's own setup: a credential helper of the keychain that
  knows the password, so that no dialog shows, and that stores the one a dialog asked for; a
  real SSH key with a passphrase and a host seen for the first time, through the system's ssh,
  where the smoke test runs an ssh of its own; a clone from GitHub over HTTPS with a token
  ([ADR 0252](adr/0252-git-asks-for-credentials-in-a-dialog.md))
- [ ] A stash GitHub Desktop made on a branch, shown, restored and overwritten in GitDesk, and
  one GitDesk made shown in GitHub Desktop, on the same repository
  ([ADR 0247](adr/0247-a-stash-is-of-the-branch-it-was-made-on-as-github-desktop-marks-it.md))
- [ ] Pull over changes in a repository whose config sets `pull.rebase`, in the app against a
  remote: "Stash Changes and Pull", the window blocked while the changes are stashed, and the
  changes back once pulled; no smoke part drives it
- [ ] Pull, where the remote changed a file you changed, in a repository whose pull merges, in the
  app against a remote: "Stash Changes and Pull" names the file once the fetch is done, with no
  error from git; confirmed, the changes come back, conflicting with what was pulled; no smoke
  part drives it
- [ ] The buttons of a conflicted file that open it with the default program and reveal it in
  the Finder
- [ ] Amend mode with a commit made in Terminal meanwhile: "Amending: …" and Cancel Amend go
  once the watcher reads the status, the commit button commits again, and the message typed
  stays; no smoke part drives it
- [ ] A removed repository's folder moved by the shell's `Folder.Trash` to the Trash of the
  home's volume; the smoke test moves one to the Trash of a disk image of its own
- [ ] The save panel of Export as ZIP… and Save as Patch…, by a person: its title, its button,
  the name proposed and its extension kept as typed over, and the file written where it was
  picked; the smoke test answers the panel in place of a person, and so never types in it
- [ ] The open panel of Branch › Apply Patch…, by a person: its title and button, the files of the
  extension patch, diff and mbox pickable and the others dimmed, and the patch picked applied; the
  smoke test answers the panel in place of a person, and so never picks in it
- [ ] An editor or a terminal the settings list, opened with: whether kitty, WezTerm and Warp
  open a folder handed to them is not known, and no program that is gone was met. Alacritty is
  not among the terminals the shell knows: its bundle identifier is not known for sure
- [ ] Each diff and merge tool the settings list, with the real app: FileMerge, Kaleidoscope and
  Visual Studio Code, a changed file, a file of a commit and an untracked file opened in each as
  a diff, and a conflicted file merged and saved, and closed unsaved, which stays conflicted;
  the smoke test hands git a `code` of its own, and none of the apps opens
  ([decisions](decisions.md))
- [ ] A real tool added in the settings' sheet Custom Tools, such as Beyond Compare with
  `bcomp "$LOCAL" "$REMOTE"` and `bcomp "$LOCAL" "$REMOTE" "$BASE" "$MERGED"`: a changed file
  opened in it as a diff, and a conflicted file merged and saved, and closed unsaved, with the
  box of the exit code ticked and cleared; the smoke test hands git a program of its own
  ([ADR 0297](adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md))
- [ ] Signing with the person's own keys: the settings' Signing key listing their GPG keys, the
  keys of `~/.ssh` and those of the agent (1Password's too, where `SSH_AUTH_SOCK` names it); a
  commit and a tag signed with a GPG key whose passphrase pinentry asks for, and one of SSH
  whose agent asks; a commit whose key gpg lacks, which fails with git's words; and the history
  marking a GPG signature good, not trusted and of a missing key, and an SSH one good once the
  Allowed signers file picked with Choose… names the key; the smoke test signs with an SSH key of
  its own that has no passphrase, and types the file's path, as it can't drive the open panel
  ([decisions](decisions.md))

## What the app ships

After an update of Zig or of a copy in `third_party/`, on the app built as it ships
(`zig build shell -Doptimize=ReleaseSafe`):

- [ ] What `THIRD_PARTY_NOTICES.md` names against what the bundle holds: `otool -L` of
  `Contents/MacOS/GitDesk` and `Contents/Helpers/gitdesk-askpass` lists only `/System` and
  `/usr/lib`, and `nm --defined-only` of each names no code Zig's toolchain or a copy brings
  whose license the file lacks: the files of `compiler_rt` and `std` that a symbol is of say
  where they are ported from. Done once (2026-11-26), Zig 0.17.1: compiler-rt's float routines
  of LLVM's and `roundq` of musl's, and no `std.math` port

After a new release of Git LFS in `build.zig.zon`
([ADR 0301](adr/0301-git-lfs-is-shipped-with-the-app.md)):

- [ ] Each hash is the one `zig build shell` names in its "hash mismatch" from an empty global
  cache (`--global-cache-dir` of a new folder) and no `zig-pkg/`, and the build passes there and
  once more: a `zig fetch` of the URL into `~/.cache/zig` leaves an archive in its `p/` that
  keeps the release's top folder, under the hash it prints, which a build then hashes otherwise
- [ ] `third_party/git-lfs/licenses` holds the license files of the modules `go version -m` names
  of `Contents/Helpers/lfs/git-lfs`, at their versions, and of Go's standard library, and
  `zig build notices` wrote them
- [ ] On an Intel Mac, a file tracked with Git LFS in GitDesk opened from the Finder is committed
  as a pointer: the program's x86_64 half, which no Mac with Apple silicon runs without Rosetta
