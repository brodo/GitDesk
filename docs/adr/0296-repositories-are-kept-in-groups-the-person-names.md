# Repositories are kept in groups the person names

## What a person sees

**What happens now.** The toolbar's repository button opens the list of repositories: a menu
with the field "Filter" at its top, then every repository GitDesk keeps, each by its name with
its folder under it, the one open checked, in the order they were added, and after a separator
Clone Repository…, New Repository… and Add Local Repository…. A person with thirty
repositories, some for work and some of their own, finds one by typing its name in "Filter" or
by reading down the whole list. Nothing sorts them into kinds, and a row has no menu.

**What GitHub Desktop and Tower do.** GitHub Desktop groups its list itself and lets no person
make a group: a group "Recent" of the repositories last opened, once there are more than seven,
then one per GitHub owner ("brodo"), one per GitHub Enterprise host, and "Other" for the rest,
each header with its name, and the repositories in each in the order of their names
(`groupRepositories` of `app/src/ui/repositories-list/group-repositories.ts` in
`desktop/desktop`). It has no folders, nothing to drag a repository into, and no way to rename a
group. Tower's Repositories window has folders the person makes (Help, *Organizing
Repositories*): "click the + button on the bottom left of the Repositories screen and choose Add
Folder", a repository is put into one by dragging it there, the items are reordered by
dragging, and "Sort Items by Name" sorts a folder; its help doesn't say how a folder is renamed
or removed, or whether folders nest. Tower's list is a window of its own; GitDesk's is a menu,
in which nothing can be dragged.

## Decision

Groups as Tower has them, named by the person, managed in one place, the settings, and shown in
the list GitDesk has:

- **The settings get a pane Repositories,** after Templates, drawn as the pane Templates is: at
  its leading side the groups by name in a bordered list, in the order they were made, with +
  and − under it; beside it the **Name** of the group selected, a field that applies when it is
  left or Return is pressed, as the settings' fields do, and under it the repositories GitDesk
  keeps, each by its name with its folder as its help, and a pop-up button **Group** per
  repository, whose items are **None** and the groups by name, the one it is in shown. A choice
  of it moves the repository there at once.
- **+ makes a group** named "New Group", or "New Group 2" and on where that is taken, which is
  selected; **− removes the group selected,** after no question, and its repositories are in no
  group then. A group may be empty. A name is not empty, and is not the name of another group,
  whatever the case of its letters; the field says so under it, and saves nothing until it is
  valid.
- **A repository is moved by its pop-up button, and by a drag of its row onto a group** in the
  list of the groups, which highlights the group under the drag, as a table shows a drop on a
  row; the drop moves it as the pop-up's choice of that group does. The pop-up shows each
  repository's group at a glance and moves it in one choice, by the pointer, the keyboard and
  VoiceOver alike, the second way Apple's guidelines ask of every drag. Out of every group a
  repository goes by the pop-up's **None** alone: the list of the groups has no row for none, and
  a drag out of a list that takes something away is the Dock's and the toolbar's, not a list's.
- **The list shows the groups as sections of the menu,** each under a header with its name, in
  the order of the pane, the repositories in each in the order they were added; the repositories
  of no group come last, under "Other", as GitHub Desktop's last group is named. While there are
  no groups, or none holds a repository, the list is as it is without groups, with no header. An
  empty group has no section. While the filter has a text, each section shows the repositories of
  it the text matches, the closest first, and a section with none is not shown, as GitHub Desktop
  filters its groups.
- **The list ends with Edit Groups…,** after the items that add a repository, which opens the
  settings at the pane Repositories, as Edit Templates… ends the menu of the commit templates.
- **Groups don't nest,** as GitHub Desktop's don't: a menu is read best one level deep.
- **Settings are the one place:** the Repository menu has no item of the groups, and no sheet
  asks for a name. Removing a repository from the list takes it out of its group; the group
  stays.

It is Tower's feature, which GitHub Desktop lacks: what is kept for the whole app is edited in
the settings, as the commit templates are, and the list shows the groups as a menu shows its
sections, with a header over each.

## The machine and the types

- **What is saved.** The saved state gets `repositoryGroups: []const t.RepositoryGroup`,
  `RepositoryGroup = { name: []const u8, repositories: []const []const u8 = &.{} }`, each
  repository by its path as `repositories` holds it, each in one group at most, every group in the
  pane's order, an empty one too (`src/exec/store.zig`, `Saved`). A file without the key reads as
  no groups: the list is one section. A repository a group names that the file's `repositories`
  lack is left out as the file is read, and one named by two groups is kept in the first. The
  effect `State.RepositoryGroups` writes them all, in the turn `SavedState`, as a step of
  `Op.SaveSettings` where a change of them waits; `State.Forget` takes a repository out of its
  group.
- **The model** holds them in `Shared`, read by `State.Read` at the start, with a change that
  waits to be saved over them, as the commit templates are held, and the place of the group the
  pane selects.
- **The actions** of `AppSettingsDialog`: `settings.group.add`, and `settings.group.remove`
  while a group is selected (`groupSelected`), apply as a setting does (`Op.ApplySetting`);
  `settings.group.select` with the group's place selects it (`Op.SelectGroup`), unsaved; the
  field `groupName` of `AppSettingsFields` names the group selected; `settings.repository.group`
  with a repository's path and a group's place, or none, moves it (`Op.ApplySetting`). The list's
  `repositoryList.editGroups` opens the settings at the pane (`Op.EditGroups`).
- **The view models.** `RepositoryListModel.sections: []const RepositorySection`,
  `RepositorySection = { header: ?[]const u8, repositories: []const RepositoryItem }`, the header
  null for the one section while no group holds a repository, and "Other" for the repositories of
  none. `FormDialogModel` gets the groups' names, the place of the one selected, and the
  repositories with the place of the group each is in.
- **The shell.** `Settings.swift` draws the pane, a repository's row dropped on a group sending
  `settings.repository.group` as its pop-up does, `Menus.swift` a section's header as a header
  item (`NSMenuItem.sectionHeader`) over its rows and Edit Groups…; a part of the smoke test,
  `repository-groups`.
- **The simulation's worlds** implement nothing new: the groups are of the saved state, which the
  fake store holds as it holds the pinned branches.

## Consequences

- To undo: hard. The saved state gets a new key, `repositoryGroups`, a list of a name and the
  paths of its repositories each. A GitDesk without it ignores the key and the groups are lost
  to it; taking the feature out later leaves the key in the files of those who used it. The C
  ABI gains the actions, the pane and the sections of the list's model, which a shell draws.
- No setting the shell passes changes, and no executor of git changes.
- A group is by its name in the pane and its place in the list: renaming it renames it for every
  repository in it.

## Considered options

- **Repository › Group, a submenu that puts the open repository in a group, with New Group… and
  Rename Group… in sheets, and a group that is gone once it holds no repository.** Refused by
  the user: the groups are managed in the settings, the one place, moving repositories between
  them included.
- **A drag alone, onto a group in an outline of the pane,** what the issue first asked for.
  Refused: it would need the pop-up all the same for the keyboard and VoiceOver, and the pop-up
  shows where each repository is.
- **A drag to no group:** a row None at the top of the list of the groups, or a row dragged out
  of the pane. Refused: None is no group to select, name or remove, and a drag that takes away by
  leaving its container is not a list's on macOS; the pop-up's None does it.
- **The list as a popover with an outline, whose rows are dragged into groups** (Tower's drag).
  Refused: [ADR 0223](index.md#0223) keeps the list a menu, which opens and is read as the
  toolbar's other menus are, and an outline in a popover would bring back the question of a
  row's menu it settled.
- **A window of its own to manage the repositories, as Tower's Repositories window.** Refused: a
  second place that lists the repositories beside the toolbar's list and the settings.
- **Groups GitDesk makes itself, by the remote's owner and "Recent", as GitHub Desktop does.**
  Refused as the answer to this issue, which asks for groups the person names, and GitDesk reads
  a repository's remote only while it is open.
- **Nested groups.** Refused: a menu's sections are one level, and neither reference app
  documents nesting.
- **The groups in the settings' key of the saved state, as the commit templates are.** Refused:
  they name repositories, as the other keys of the repositories do, and `State.Forget` takes a
  repository out of them.
- **The groups in the shell's user defaults.** Refused: which rows the list has and in what order
  is the core's; the shell only draws them, and a second shell would keep groups of its own.
