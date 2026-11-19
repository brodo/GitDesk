# The toolbar words its help and the remote's menu

A button of the toolbar shows a symbol or a short title, and its help (a tooltip on macOS) says
what it does. The macOS shell used the remote's subtitle as the help of its button, which most
states leave null, and the words of the diff settings as theirs; the tabs, the branch and the
button of the remote's menu had none. The remote's menu holds fetching and force pushing,
neither of which is offered without a remote, but its button was there all the same.

- **A button whose help never changes has a text of the machine:** `GD_TEXT_changes_help`,
  `GD_TEXT_history_help`, `GD_TEXT_remote_menu_help` and
  `GD_TEXT_diff_settings_help` ([ADR 0058](0058-the-apps-wording-lives-in-the-core-and-the-core-formats-it.md)).
  The toolbar has no button of the branch
  ([ADR 0215](0215-the-sidebar-lists-the-branches-as-a-tree-and-selecting-one-shows-its-history.md)).
- **The remote's button words its help in its model:** `RemoteButton.help`, what a click does
  with the commits it moves and the remote it names: "Push 2 commits to origin", "Pull 1 commit
  from origin", "Publish this branch to origin", "Fetch the latest changes from origin". It
  follows `action`, so while a call of the remote runs it says what a click does once it is
  over, as `action` does ([ADR 0096](0096-the-toolbar-is-worded-by-the-model-of-each-main-view.md)).
- **The button of the remote's menu is shown while the repository has a remote:**
  `RemoteButton.hasMenu`. Without one the menu has no item to offer, whatever runs. While a call
  of the remote runs its items are not offered for a moment, and the button stays.

## Considered options

- **The help in the subtitle.** The subtitle is a second line some states draw under the title;
  the help is there for every state.
- **Hide the menu's button while no item of it is offered.** It would vanish for the length of
  every fetch and push, and come back after.
- **A condition on `remoteMenu.toggle`.** The action would be refused without a remote, but a
  shell enables a control by its action and hides none by it; whether the button is there is a
  fact about the view, which its model carries.

## Consequences

- `RemoteButton` has `help` and `hasMenu`; `src/texts.zig` has the help of the other buttons.
- A journey checks the help and `hasMenu` with and without a remote.
- Drawing the help and hiding the menu's button is the macOS shell's to do.
