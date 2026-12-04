# Issues are an area of the window

## What a person sees

**What happens now.** A repository may keep its issues in itself, under `refs/issues/`, written
by `git issue` ([git-native-issuez](https://github.com/EuroZig/git-native-issuez)). GitDesk shows
none of them: the person reads and writes them in a terminal.

**What GitHub Desktop and Tower do.** GitHub Desktop has no view of issues. Its menu Repository
has "Create Issue on GitHub", which opens the browser (`create-issue-in-repository-on-github` in
`app/src/models/menu-ids.ts`). Tower's help was not looked up for this proposal. Neither reads
issues kept in the repository, so this is a choice of GitDesk's own.

**What is recommended.** The sidebar has a third row under Changes and History: **Issues**, with
the count of the open ones. With it selected, the window's three panes are:

- **The sidebar** gains a group **Milestones** under the three rows: the open milestones in the
  order of their names, each with how many of its issues are done ("0/9"). A click on one shows
  its issues alone in the list; a click on Issues shows all.
- **The list** has a search field over it, and under that "Open" and "Closed" and a menu "Label".
  A row is an issue: its title, and under it its short id, its labels and "Blocked" where an open
  issue blocks it. A sub-issue is a row under its parent, indented, and a parent's row opens and
  closes as a folder of branches does and says how many of its sub-issues are done ("1/3"). An
  issue whose parent the filter hides stands at the top level. Under the list a line says how
  many issues are not pushed ("3 issues not pushed"), while there are any.
- **The detail** is the issue selected: its title; a line of its short id, "Open" or "Closed",
  its workflow state, its author and date; then Labels, Milestone, Parent, Blocked by and Blocks,
  each of which is changed there, and an issue named there is a link that selects it; then the
  description, the comments in their order, and a field "Add a comment" with the buttons
  "Comment" and "Close issue" ("Reopen issue" on a closed one).

The toolbar has "New issue" and "Sync issues" while Issues is selected. "New issue" opens a
sheet on the window: a title, a description, Labels, Milestone, Parent and Blocked by, with
"Cancel" and "Create issue". "Sync issues" merges from the remote and pushes, as `git issue sync`
does.

In a repository that has no issues, the row Issues is there with no count, the list is empty and
the detail says how to start: "No issues yet", with the button "New issue".

**Left out.** Attachments, reactions, quarantined issues, mirrors to a forge, import and export,
and creating or editing a milestone: `git issue` does them. A milestone is shown and an issue is
put in one.

**Why.** The window has three panes, and Changes and History already fill them the same way: a
row of the sidebar, a list, what is selected. Issues read as one more area, and the shell draws
them with the components it has: the sidebar's rows and groups, a list whose rows nest as the
branches' folders do, a detail pane. An outline of every milestone with the issue in an
inspector at the side shows more of the progress at once, but needs an outline and an inspector
the shell has not, and leaves little room for comments.

**What it costs to undo.** Little before it ships: the area is one row of the sidebar, one list
model and one detail model, and removing them removes no format and no setting. Once people work
with it, moving issues to another place in the window is a change of what they have learned,
as with any area.

## The machine and the types

- `Area` gains `issues`; `sidebar` gains the row and `sidebar.milestones`, a list of
  `MilestoneItem` (id, name, done, total, selected).
- `IssuesModel` is the list: the filter (state, label, milestone, search text) and rows of
  `IssueRow` (id, short id, title, labels, depth, whether it is open as a folder, sub-issues
  done and total, blocked, selected), and `notPushed`.
- `IssueDetailsModel` is the detail: the fields above, the description and the comments as text,
  and the actions it offers.
- A label is an id into the repository's labels, not a string the shell compares.
- The executors read and write issues through the library (issue 69da553), and the core holds
  what they answered.

## Consequences

- To undo: remove the area's row, its two models and its operations; nothing on disk changes.
- [docs/ux/macos-conventions.md](../../ux/macos-conventions.md) gets a section on a list whose
  rows nest and on the detail's fields, before the shell is built.
- The window's snapshots of the smoke test are shown before the shell's part is merged.
- Markdown in a description and a comment is shown as text; drawing it is a choice of its own.

## Considered options

- **An outline by milestone with an inspector.** Refused above.
- **A window of its own for issues.** Refused: an issue names commits and branches, and a second
  window parts it from them.
- **The list flat, with the parent named in the row.** Refused: a parent's progress and what is
  left of it show only where its sub-issues stand under it.
