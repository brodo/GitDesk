# The app names its own menus

A shell's menu bar holds the platform's menus and the app's. The words of the platform stay in
the shell ([ADR 0058](0058-the-apps-wording-lives-in-the-core-and-the-core-formats-it.md)), so
nothing named the menus Repository and Branch, or the items that open a merge, a squash and
merge, a rebase, the rename and the deletion of a branch: the macOS shell offered none of them,
and the rebase dialog was never opened.

- **A menu that only the app has is the app's word:** `GD_TEXT_repository_menu` and
  `GD_TEXT_branch_menu`. The app menu, File, Edit, View, Window and Help are the platform's,
  which names them in its own language, and so are their standard items.
- **The app's items are texts of the machine,** whatever menu holds them: the Branch menu's
  (`GD_TEXT_rename_ellipsis`, `GD_TEXT_delete_ellipsis`,
  `GD_TEXT_merge_into_current_branch_ellipsis`,
  `GD_TEXT_squash_and_merge_into_current_branch_ellipsis`,
  `GD_TEXT_rebase_current_branch_ellipsis`, …), the Repository menu's (`GD_TEXT_push`,
  `GD_TEXT_pull`, `GD_TEXT_fetch`, `GD_TEXT_remove_ellipsis`, …), and those of a branch's and
  a commit's menu. An item that names a value, such as the tags a commit's menu deletes, is its
  view's model's.
- **The actions are the machine's global actions,** which a main view offers with the menu bar:
  `branch.merge.open`, `branch.squashMerge.open`, `branch.rebase.open`, `branch.rename.open` and
  `branch.delete.open`. An item is enabled while the event offers its action.

## Considered options

- **Every menu's name in the shell,** as the platform's. Repository and Branch are not menus of
  any platform; three shells would word them three times.
- **A view for the menu bar,** with a model of its items. The menu bar is drawn whatever view is
  on top, and the machine shows one stack of views; the global actions are the menu bar's
  already.
- **A text per action,** its label wherever it stands. ADR 0058 refuses it: a button and a menu
  item word an action differently.

## Consequences

- `src/texts.zig` has the names of the two menus and the items of the menus of the app.
- *Update from {default}* names the default branch: the models of the main views word it
  (`updateFromDefault`), as they word the toolbar
  ([ADR 0123](0123-a-menu-item-that-names-a-value-is-worded-by-a-model.md)).
- `docs/architecture.md` says which menus are the app's.
