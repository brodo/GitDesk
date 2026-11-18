# Apache-2.0, GPL-3.0 and MPL-2.0 are offered as their official texts

`CreateRepositoryDialog` offers licenses compiled into the core
([ADR 0120](0120-a-new-repositorys-gitignore-and-license-are-templates-of-the-core.md)). Beside
MIT, ISC and BSD 2-Clause it offers Apache-2.0, GPL-3.0 and MPL-2.0, which many projects pick.
Their texts are long, about 60 KB together, and are the same for every project: none has a line
of copyright with a year and a holder.

- **Each is its official text, byte for byte**, as its steward publishes it as plain text:
  `https://www.apache.org/licenses/LICENSE-2.0.txt`, `https://www.gnu.org/licenses/gpl-3.0.txt`
  and `https://www.mozilla.org/media/MPL/2.0/index.txt`. They are the files of
  `src/app/licenses/`, which `src/app/templates.zig` embeds; the build copies them beside the
  layers test with the app core's files. A test holds each to a line only the real text has, and
  to its length.
- **They name no one.** `LICENSE` is the text as it is. The appendix of Apache-2.0, which shows
  how a file of a project names its license, keeps its placeholders `[yyyy]` and
  `[name of copyright owner]`, as the official text has them.
- **The year is asked for where the text names it.** The form wants a year while a license with
  a line of copyright is picked (`License.namesHolder`: MIT, ISC and BSD 2-Clause), and is valid
  without one while one of the others is.

## Considered options

- **The texts as multiline strings in `templates.zig`.** Some 1250 lines of Zig that `zig fmt`
  and a reader go through, where a file holds the text as it was fetched.
- **Filling the appendix of Apache-2.0** with the year and the author. It is an example for the
  files of a project, not a notice of the license, and the official text leaves it as it is.
- **A year for every license.** A field the form would require and no text uses.

## Consequences

- `License` has the cases `apache2`, `gpl3` and `mpl2`, each worded for the popup.
- GitDesk holds the texts as data it writes into a new repository; the app links no code under
  those licenses, so no notice of the app names them.
