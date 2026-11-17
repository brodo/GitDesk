# A menu item that names a value is worded by a model

Two menu items name a value and had no model to word them: *Update from {default}* of the Branch
menu, which names the default branch ([ADR 0098](0098-the-app-names-its-own-menus.md)), and the
item of a commit's menu that deletes its tags, which deleted every tag of the commit with no way
to pick one of several
([ADR 0097](0097-a-commit-of-the-history-says-whether-it-is-selected-and-who-wrote-it.md)).

- **The main views' models word the Branch menu's item,** as they word the toolbar
  ([ADR 0096](0096-the-toolbar-is-worded-by-the-model-of-each-main-view.md)):
  `updateFromDefault` of `ChangesModel`, `HistoryModel` and `StashModel`, "Update from main".
  The menu bar is drawn under any view, and a main view is at the bottom of every stack; the
  item is enabled while the event offers `branch.updateFromDefault`.
- **A commit with several tags offers an item per tag.** `CommitMenuModel.deleteTags` lists,
  for a commit with more than one tag, each tag with its item ("Delete Tag v1.0"); its action,
  `tag.deleteOne`, carries the tag. `deleteTag` stays the item that deletes them all ("Delete
  Tags v1.0 and v1.1"), and for a commit with one tag it is the only one.
- **The confirmation names the one tag,** from the param `tag` that the payload sets, and
  `Op.DeleteTag` deletes that one. A tag the commit doesn't have fails with `Input.Invalid`
  before any step.

## Considered options

- **A view model of the menu bar.** The machine shows one stack of views; the menu bar is no
  view, and its actions are the global ones.
- **A dialog that lists the commit's tags to pick from.** A dialog more, for a choice a menu
  holds.
- **A payload on `tag.delete`.** A shell that sends it without one would no longer compile,
  and the item that deletes every tag is still worth having.

## Consequences

- `src/types.zig` has `TagItem`, `Tag` and `DeleteTagParams`, and the field
  `updateFromDefault` of the three main views' models.
- The header has `gd_send_tag_deleteOne`.
