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

**What is recommended.** Groups as Tower has them, named by the person, in the list GitDesk has:

- **The list shows the groups as sections of the menu,** each under a header with its name, in
  the order of their names, the repositories in each in the order they were added; the
  repositories of no group come last, under "Other", as GitHub Desktop's last group is named.
  While there are no groups the list is as it is now, with no header. While the filter has a
  text, each group shows the repositories of it the text matches, the closest first, and a
  group with none is not shown, as GitHub Desktop filters its groups.
- **Repository › Group puts the open repository in a group,** a submenu: the groups by name,
  the one it is in checked, then **None**, then **New Group…**, which asks for a name in a sheet
  and puts the repository in the group it makes; and **Rename Group…**, for the group of the
  open repository, which asks for the new name in a sheet. A name is not empty, and is not the
  name of another group, whatever the case of its letters; the sheet says so under its field.
- **A group is gone once it holds no repository.** It is made by putting a repository in it, so
  it has no other way to be removed, and nothing asks first: nothing is lost with it. Removing a
  repository from the list takes it out of its group.
- **Groups don't nest,** as GitHub Desktop's don't: a menu is read best one level deep.
- **No drag.** A menu can't be dragged in, and a row of the list has no menu
  ([ADR 0223](../index.md#0223)): what is done to a repository is done to the one open, from the
  Repository menu, as its alias is given (Repository › Edit Alias…). Dragging would need the list
  as a window or a popover (Considered options).

It is Tower's feature, which GitHub Desktop lacks, in the place macOS users look for it: what is
done to the repository open is in the Repository menu, and the list shows the groups as a menu
shows its sections, as Finder's Go › Recent Folders and the Window menu do, with a header over
each.

**What it costs to undo.** The groups are kept in GitDesk's saved state (`state.json`), a new key.
A GitDesk without the feature ignores the key, and the groups are lost to it; taking the feature
out later leaves the key in the files of those who used it.

## The machine and the types

- **What is saved.** The saved state gets `repositoryGroups: []const t.RepositoryGroup`,
  `RepositoryGroup = { name: []const u8, repositories: []const []const u8 }`, each repository by
  its path as `repositories` holds it, each in one group at most, of each group that holds one
  (`src/exec/store.zig`, `Saved`). A file without the key reads as no groups: the list is one
  section, as now. A group that names a repository the file's `repositories` lack, or none, is
  dropped as the file is read; a repository named by two groups is kept in the first. A new
  effect `State.RepositoryGroups` writes them all, in the turn `SavedState`, as
  `State.PinnedBranches` writes the pins.
- **The model** holds them in `Shared`, as the aliases are held, read by `State.Read` at the
  start. `Op.RemoveRepository` takes the repository out of its group and writes the groups where
  it was in one.
- **The actions,** of the main views of a repository, global, as `repository.alias.edit` is:
  `repository.group.move` with the group's place among the groups, or none, starts
  `Op.MoveRepositoryToGroup`; `repository.group.create.open` opens `CreateRepositoryGroupDialog`,
  whose form `RepositoryGroupForm` holds the name and whose submit starts
  `Op.CreateRepositoryGroup`; `repository.group.rename.open`, offered while the open repository is
  in a group (`openRepositoryHasGroup`), opens `RenameRepositoryGroupDialog` with the same form,
  whose submit starts `Op.RenameRepositoryGroup`. The forms check the name as the core checks an
  alias (`src/app/forms.zig`).
- **The view models.** `RepositoryListModel.repositories` becomes `sections: []const
  RepositorySection`, `RepositorySection = { header: ?[]const u8, repositories: []const
  RepositoryItem }`, the header null for the one section while there are no groups and "Other"
  for the repositories of none. The Repository menu's model lists the groups by name with the one
  of the open repository marked.
- **The shell.** `Menus.swift` draws a section's header as a header item
  (`NSMenuItem.sectionHeader`) over its rows, and the submenu Group of the Repository menu;
  `Sheets.swift` the two sheets of a name. A part of the smoke test, `repository-groups`, makes a
  group, puts a repository in it, renames it, filters the list, and empties the group.
- **The simulation's worlds** implement nothing new: the groups are of the saved state, which the
  fake store holds as it holds the pinned branches.

## Consequences

- To undo: hard. The saved state gets a new key, `repositoryGroups`, a list of a name and the
  paths of its repositories each. A GitDesk without it ignores the key and the groups are lost
  to it; taking the feature out later leaves the key in the files of those who used it. The C
  ABI gains the actions, the two sheets and the sections of the list's model, which a shell
  draws.
- No setting the shell passes changes, and no executor of git changes.
- A repository is put in a group only while it is open. One the person never opens again stays
  where it was put, or under "Other".
- A group is by its name: renaming it renames it for every repository in it.

## Considered options

- **The list as a popover with an outline, whose rows are dragged into groups** (Tower's drag).
  Refused: [ADR 0223](../index.md#0223) keeps the list a menu, which opens and is read as the
  toolbar's other menus are, and an outline in a popover would bring back the question of a
  row's menu it settled; a drag is one more way to do what the Repository menu does.
- **A window of its own to manage the repositories, as Tower's Repositories window,** with
  folders, drag and drop and + Add Folder. Refused for now: a second place that lists the
  repositories beside the toolbar's list, for one feature.
- **Groups GitDesk makes itself, by the remote's owner and "Recent", as GitHub Desktop does.**
  Refused as the answer to this issue, which asks for groups the person names; it is a choice of
  its own, and GitDesk reads a repository's remote only while it is open.
- **A group kept until the person removes it, with Remove Group.** Refused: one more command and
  a confirmation for a group that holds nothing; a group is made again with New Group… as soon
  as a repository is put in it.
- **Nested groups.** Refused: a menu's sections are one level, and neither reference app
  documents nesting.
- **The groups in the shell's user defaults.** Refused: which rows the list has and in what order
  is the core's; the shell only draws them, and a second shell would keep groups of its own.
