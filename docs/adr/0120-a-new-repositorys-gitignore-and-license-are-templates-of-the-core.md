# A new repository's .gitignore and license are templates of the core

`CreateRepositoryDialog` offers a `.gitignore` and a license beside the README, as GitHub
Desktop does, which takes both lists and their texts from GitHub. GitDesk is a client for plain
git ([ADR 0041](0041-gitdesk-is-a-client-for-plain-git.md)) and its core is pure: nothing is
fetched, and the core reads no clock, while a license names its year.

- **The templates are compiled into the core** (`src/app/templates.zig`): a few `.gitignore`
  files of common platforms and languages (`GitIgnore`: macOS, Node, Python, Rust, Zig) and
  licenses (`License`: MIT, ISC, BSD 2-Clause, and Apache-2.0, GPL-3.0 and MPL-2.0 as their
  official texts, [ADR 0163](0163-apache-gpl-and-mpl-are-offered-as-their-official-texts.md)),
  each with `none`. Each case words
  itself for its popup (`GitIgnore.text`, `License.text`), and the form's fields
  `gitIgnore` and `license` hold the case picked.
- **The request holds the texts.** `prepare` makes `.gitignore` from its template and
  `LICENSE` from the license with its year and holder; the steps write each with `File.Write`
  after the README, add the files written and make the first commit of them.
- **The year is a field of the form.** The core has no clock, and a year passed in
  `gd_settings` would reach the executors, not the app core that writes the text. While a
  license whose text names its year is picked, the form is not valid without a year of four
  digits; the error stands on
  the license field ("Enter the year the license names"), which holds something, so it shows
  at once ([ADR 0101](0101-a-field-shows-its-error-once-it-is-touched-or-holds-something.md)).
- **The license names the author of git's identity,** which the core read at the start, else
  the repository's name, where its text has a line of copyright.

## Considered options

- **Lists and texts passed in by the shell.** Three shells would carry the same files, and the
  core would still word the license.
- **Fetched from GitHub or another service.** GitDesk talks to no service but git's remote.
- **The year from the shell's settings.** `gd_settings` reaches the executors; the app core,
  which words the license, sees none of it, and a replay has none.
- **A placeholder the user sees, `[year]`, left in the file.** A first commit with a license
  that is not filled in.
- **Every license GitHub offers.** The Apache and GPL texts are long, and which licenses an app
  bundles, with what notice, is a question for the project, not for the code.

## Consequences

- `CreateRepositoryFields` has `gitIgnore`, `license` and `year`; `CreateRepositoryRequest`
  the texts `gitIgnore` and `license`.
- More templates or licenses are cases of the enums and texts in `templates.zig`.
- The texts of the licenses are in the core; ADR 0163 decides the size and the notice of the
  long ones.
