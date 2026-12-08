# GitDesk keeps commit templates of its own

## What a person sees

**What happens now.** The commit form starts from the template git's `commit.template` names,
its comments taken out: when it is empty and no one typed in it, and again after each commit.
There is one template, git's, and GitDesk has no way to write one, to keep several or to pick
one while writing a message.

**What GitHub Desktop and Tower do.** GitHub Desktop has no commit templates and reads no
`commit.template`. Tower has templates of its own (Help, *Commit Templates*): the Settings have
a tab Templates, where a template is created, edited, imported from a file, and one is set as
git's global `commit.template`; a repository's settings name its default template. While a
message is written, the button "Commit template", in the toolbar under the description, lists
the templates, and typing `t:` or `/` in the summary opens the same list, which is searched and
picked from; a template fills "your commit subject and body". The help says nothing of how one
is deleted, of where the templates are kept, or of whether a pick replaces a message typed.

## Decision

- The settings get a fourth pane, **Templates**, after Prompts: a list of the templates by their
  names, with + and − under it, as macOS lists show adding and removing, and beside it the
  selected template's **Name** and its **Message**, one text whose first line is the summary, as
  git's template file is. Each change applies at once, as in the other panes. − deletes the
  template selected, after no question: it is text the person can write again.
- The commit form gets a button under the description, **Templates**, with the symbol of a
  document, which opens a menu: the templates by their names, a separator, and **Edit
  Templates…**, which opens the settings at the pane Templates. Picking one fills the summary
  and the description with it, comments taken out as from git's template, and replaces what the
  form held; the person's message is one ⌘Z away, as the shell's text fields undo an edit. The
  menu lists git's template too, first, as **Git's Template**, while `commit.template` names one.
- The templates are kept with the settings, in GitDesk's saved state (`state.json`), and are the
  same in every repository, as Tower's tab in the Settings keeps them.

It is Tower's feature, where GitHub Desktop has none, in the place macOS users look for
it: what is kept for the app is edited in the settings, and what is used while writing is a
button by the field. Keeping them in the saved state, not in git's config, keeps git's config as
the person wrote it, as GitDesk writes git's config only where the person asks for a value of git
itself.

## The machine and the types

- `t.StateSettings.commitTemplates: []const t.CommitTemplate`, `CommitTemplate = { name, text }`,
  read and written by the store with the other settings (`src/exec/store.zig`, `Saved.settings`).
- `t.SettingsPane.templates`, with a form of the template selected in the settings' window
  (its name and text), applied as a setting is (`Op.ApplySetting`), and the actions
  `settings.template.add`, `settings.template.remove` and `settings.template.select`.
- In `ChangesView`, `commitTemplates.open` opens `CommitTemplatesMenu`, whose model lists git's
  template while the status read one (`Status.commitTemplate`) and GitDesk's by name; its
  action `commitTemplate.pick` with the template's place sets the commit form as
  `forms.templateMessage` makes it from that text, and untouches it; `commitTemplates.edit` opens
  the settings at the pane Templates.
- The simulation's worlds implement nothing new: the templates are of the saved state, which the
  fake store holds as it holds the other settings.

## Consequences

- To undo: hard. The saved state gets a new key, `settings.commitTemplates`, a list of a name
  and a text each. A GitDesk without it ignores the key and the templates are lost to it; taking
  the feature out later leaves the key in the files of those who used it.
- The settings the shell passes don't change: the templates come with the saved state, as the
  other settings do.

## Considered options

- **Tower's `t:` and `/` in the summary, which open the list of templates.** Refused: the menu
  of the button reaches the templates.
- **An import of a template from a file.** Refused: a file is git's template already, which the
  menu lists.
- **A default template per repository, and a button that sets git's global `commit.template`.**
  Refused: git's own config sets one per repository and for all.
- **The templates kept in git's config.** Refused: it keeps git's config as the person wrote it.
