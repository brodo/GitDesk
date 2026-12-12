# A placeholder in a template is written as Xcode writes one

## What a person sees

**What happens now.** A commit template is one text. The template a new installation has,
Conventional Commits, marks what the person is to fill in with angle brackets,
`<type>(<optional scope>): <description>`, and the settings say under the template's Message
that "Text in <angle brackets> is yours to replace". The brackets mean nothing to GitDesk: a
pick fills the summary and the description with them as plain text, the person selects each by
hand, and a commit made with one left has it in its message.

**What GitHub Desktop and Tower do.** GitHub Desktop has no commit templates. Tower has them
(Help, *Commit Templates*), and its help names no placeholder: a template "prefills your commit
subject and body", and the templates of its gallery write what is to be replaced in angle
brackets, as plain text. Git's own template file (`commit.template`) has no placeholder either:
its only form is the comment, a line that starts with `#`. Xcode has placeholders, in its code
snippets and completions: one is written `<#name#>`, is drawn as a rounded token with its name
alone, is selected whole by a click, is replaced by what is typed, and Tab moves to the next;
one left in the source is an error when it is built.

**What is recommended.** Three choices, of which the first is hard to undo:

1. *A placeholder is written `<#name#>`,* as Xcode writes one, in a template's Message and in
   git's template file: `<#` and `#>` on one line, with a name between them that is not empty
   and holds neither. What is not closed on its line is plain text. The settings draw it as a
   pill as soon as its `#>` is typed, and the commit form draws each of a template picked. Angle
   brackets alone stay plain text: a template that holds `Co-authored-by: Ada <ada@example.org>`
   or `#include <stdio.h>` has no placeholder in it, which is why the form the starter has now
   is not taken. The form is one macOS users who know Xcode have typed already, and no commit
   message holds it by chance.
2. *Git's template is read for them too.* The menu's Git's Template is filled into the form as
   GitDesk's own are, so one rule holds for every text picked, and a `<#name#>` in git's file
   can mean nothing else.
3. *A message with a placeholder left is not committed.* Commit is disabled, and the line under
   the form that says why a commit can't be made says "Fill in or remove <name>", with the name
   of the first one left, as Xcode refuses to build a source with one. A placeholder that is
   optional is selected and deleted with one key. Leaving the text in the message, or taking it
   out unasked, would each make a commit the person did not write: `feat(<#scope#>): …`, or
   `feat(): …`.

The starter, Conventional Commits, is written in the new form:
`<#type#>(<#optional scope#>): <#description#>`, its body and footers as one placeholder each,
and the line of help under the Message says "Type <#name#> for what is yours to replace". A
saved template whose text is the starter's as it was, unchanged, is read as the new starter;
any other saved template is left as it was written, its angle brackets plain text.

**What it costs to undo.** The form is kept in the texts of the templates the person saved, in
`state.json`. Another form later means every saved template is rewritten when it is read, or
both forms are read for good. The second and third choices are easy to undo: neither is kept
anywhere.

## The machine and the types

- A parser of the app core finds the placeholders of a text: `forms.placeholders(text)` gives
  each one's range in bytes and its name. `forms.templateMessage` keeps them in the summary and
  the description it makes.
- The models of the commit form's summary and description and of the settings' Message carry
  the ranges, so a shell draws the pills without reading the text, and the commit form's model
  names the field and the placeholder to select after a pick (issue 4af8364). The types reach
  `gitdesk.h`.
- The condition that lets a commit be made holds only while the message has no placeholder, and
  the reason the form shows names the first one.
- `t.CommitTemplate.starter` is in the new form, and the store reads a saved template whose
  text is the starter's former text as the starter (`src/exec/store.zig`).
- The simulation's worlds implement nothing new.

## Consequences

- To undo: hard, as above: `<#name#>` is in the saved templates' texts.
- A message typed by hand that holds `<#name#>` is not committed until it is changed. No commit
  message is known that needs the two marks on one line.
- A GitDesk without placeholders shows a saved template's `<#name#>` as plain text.

## Considered options

- **Angle brackets alone, `<name>`,** as the starter and Tower's gallery write them, with no
  template to rewrite. Refused: a trailer's address and an include are angle brackets too, and
  a commit would be refused for them.
- **`{{name}}` or `${name}`,** as web templates and shells write a variable. Refused: they
  promise a value filled in by the app, which a placeholder is not, and commit messages on
  code hold them.
- **Git's template left as plain text.** Refused: two rules for the two kinds of rows of one
  menu.
- **A commit that leaves the placeholder's text in the message, or takes it out.** Refused, as
  the third choice says.
- **Every saved template rewritten from angle brackets when it is read.** Refused: only the
  starter's text is known to mean placeholders by them.
