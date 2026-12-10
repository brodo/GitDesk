# The diff is coloured by its language

Its limit of 1 MiB and its start at a file's first line are superseded by
[ADR 0305](0305-a-hunk-far-into-a-file-is-coloured-from-near-it.md).

## What a person sees

**What happens now.** A diff draws every line's text in one colour: the lines removed over red,
the lines added over green, the part of a line that differs tinted more, in the changes, the
history and the stash, in Unified and in Split. A keyword, a string or a comment looks like the
text around it.

**What GitHub Desktop and Tower do.** GitHub Desktop colours every text diff by its file's
language, always, with no setting: keywords, strings, comments, types and names each in a colour
of its own, one set of colours for its light theme and one for its dark, adapted from GitHub's own
(`app/styles/ui/_diff.scss` and the `--syntax-*` colours of `app/styles/_variables.scss` and
`app/styles/themes/_dark.scss` in `desktop/desktop`). It colours about fifty languages. It shows
the diff first, in one colour, and the colours a moment later: it reads the whole file on each
side, the old as committed and the new as it is, up to 1 MiB each, parses it beside the window and
colours the lines the diff shows, and gives up after five seconds
(`initDiffSyntaxMode` of `app/src/ui/diff/side-by-side-diff.tsx`; `getFileContents`,
`getLineFilters` and `highlightContents` of `app/src/ui/diff/syntax-highlighting/index.ts`;
`workerMaxRunDuration` of `app/src/lib/highlighter/worker.ts`). It knows the language by the
file's name and extension, else by its first line (`#!`, `<?xml`)
(`app/src/highlighter/index.ts`), and colours nothing in a file it doesn't know. The colour of a
word is its text's colour, over the tint of a line added or removed; the part of a line that
differs is drawn in the diff's text colour over its stronger tint, not in its words' colours
(`syntaxHighlightLine` of `app/src/ui/diff/diff-helpers.tsx`; `.cm-diff-add-inner` and
`.cm-diff-delete-inner` of `app/styles/ui/_diff.scss`, "Intra line markings takes precedence over
syntax highlighting"). Tower colours diffs too, once
"Syntax Coloring in Diffs" is turned on (Help, *Inspecting Changes*), and offers themes, a
separate one for the light and the dark appearance, of its own and the person's (Help,
*Customizing the diff view with themes*).

**What is recommended.** GitDesk colours a diff as GitHub Desktop does: always, in every diff and
both layouts, with GitHub's colours, one set for the light and one for the dark appearance, and no
setting; the tint of what was added and removed, and of the part of a line that differs, stays
the background. It carries the grammars of 205 languages, those Visual Studio Code colours and
some 150 more, and colours the 178 of them a file is known as by its name or first line, by the
same grammars and with the same result as Visual Studio Code. Code inside another language is
coloured as its own: a code block of a Markdown file, the script and the style of an HTML file.

The colours come with the diff, not after it: a diff is shown coloured at once. A long file
takes longer to colour than GitDesk waits: each side of a diff is coloured for 150 ms at most,
from the file's first line down, and the lines of the diff past the one that was reached are
drawn in one colour, as now. That is a TypeScript file of about 2,000 lines or a C++ file of
about 4,500; a Markdown file is coloured to the end of its first 1 MiB. So a diff of a long file is
shown up to 150 ms later than now, and a change far down such a file has no colours. The first
diff of a language since GitDesk started takes up to a quarter of a second more, once.

A file of a language GitDesk doesn't colour, a file past its first 1 MiB, a binary file and a file
whose lines are not all UTF-8 are drawn as now.

**Why.** The grammars are those of TextMate, which Visual Studio Code, GitHub's linguist and the
highlighter Shiki use: a grammar is a file of data, some tens of kilobytes, so 205 languages add
about 1.9 MB to an app of 11 MB, and their notices 0.32 MB, and a language more is a file more.
They are slow: a grammar is some thousand regular expressions tried line by line, about 1.2 s
for 1 MiB of TypeScript, which is why the colouring has a limit of time. The parsers of
tree-sitter are ten times as fast and each a table of up to several megabytes: 25 languages add
about 23 MB.

**What it costs to undo.** The colours are a part of the diff the core hands the shell: undoing
them takes them out of the core's reading of a diff, out of what the shell is handed and draws,
and the grammars, their reader and the library of regular expressions out of the build, and the
app is as large as before. Nothing saved changes, and the simulation tests the diff without
colours either way.

## Decision

1. **An executor makes the spans, with the diff.** The executor of `Git.Diff`
   (`src/exec/changes.zig`) reads, after the patch, the old file by the blob its `index` line
   names and the new one by its blob, or from the working tree where the blob is of the working
   tree, each its first 1 MiB (`syntax_limit`), tokenises both on two threads of its job, each
   from its first line to the last line of it a hunk shows and for 150 ms at most
   (`syntax_budget`), and gives each line of a hunk that was reached its spans: a removed line
   those of the old file, an added line those of the new, a line of context those of the old
   file, or of the new one where the diff only adds, as GitHub Desktop picks them. `t.DiffLine`
   gets `syntax: []const SyntaxSpan = &.{}`, a `TextSpan` and a `SyntaxScope`. No effect,
   operation or step is added, and no world of the simulation changes: the fake git answers lines
   without spans.
2. **The tokeniser is GitDesk's own,** `src/syntax/`, which the executors alone import: the
   machine, the app core and the journeys build without it. It runs a TextMate grammar as
   Visual Studio Code's `vscode-textmate` does, whose `src/rule.ts` and
   `src/grammar/tokenizeString.ts` it follows: a line at a time, the stack of open rules kept
   from line to line, the regular expressions of a rule's patterns searched as one set. It takes
   `match`, `begin` with `end` or `while`, captures with patterns of their own, `include` of the
   repository, of `$self` and `$base` and of another grammar by its scope name, `contentName`,
   the back-references of `begin` in `end`, the anchors `\G` and `\A` and `applyEndPatternLast`.
   An injection grammar (`injectionSelector`, `injections`) is not applied. A language's regular
   expressions are compiled as its lines first need them and kept while the app runs.
3. **Oniguruma runs the regular expressions,** the library the grammars are written for
   (look-behind, back-references, `\G`), BSD-2-Clause, C: its release 6.9.10, fetched by URL and
   hash as `build.zig.zon` names it, its C compiled by `build.zig`, with a limit of retries on
   each search (`onig_set_retry_limit_in_search`) against an expression that never ends. It is
   linked by the executors alone, and the core library links libc.
4. **The grammars are fetched and converted by the build.** `build.zig.zon` names, by URL and
   hash, the package `tm-grammars` 1.32.22, the collection Shiki colours by, rebuilt from each
   grammar's own repository; Visual Studio Code's YAML grammar
   (`RedCMD/YAML-Syntax-Highlighter`, MIT) and taplo's TOML grammar (`tamasfe/taplo`, MIT), which
   `tm-grammars` has from sources without a licence; and GitHub's linguist (MIT), whose
   `languages.yml` names each language's extensions, file names and interpreters and its
   grammar's scope name. A program of the build, `tools/grammars.zig`, a step of `build.zig`,
   makes of each grammar one block without pointers: its strings in one run, addressed by
   offset, its rules and lists as packed indices, each scope name that is no pattern of
   captures already the `SyntaxScope` it maps to and the others dropped; compresses it; and
   writes the table of file names, extensions and first lines. The blocks are embedded in the
   executors, and one is unpacked when its language is first met. A grammar the tokeniser can't
   read fails the build.
5. **A grammar is taken where its licence is named and lets it be shipped:** 203 of the 242
   languages of `tm-grammars`, with YAML and TOML 205. Left out are the six under the GPL (Ada,
   AutoHotkey 2, gnuplot, nginx, Org, Racket) and the 31 others whose source names no licence,
   among them Elixir, Sass, GLSL, MATLAB, AppleScript and Tcl; code of one of them inside
   another language is drawn in one colour. A language is added by its grammar's source in the
   list of `tools/grammars.zig`.
6. **A span names a scope, not a colour.** `t.SyntaxScope` has a case for each colour GitHub
   Desktop gives: `keyword`, `string`, `comment`, `type`, `function`, `constant`, `property`,
   `attribute`, `tag`, `link`, `heading`, `quote`. A token's case is that of the innermost of its
   scopes that begins with a name of the table: `comment` is `comment`; `keyword.operator`, and
   `storage.type.function.arrow`, JavaScript's and TypeScript's `=>`, are an operator, which is
   `keyword` where the token's text is a word (it begins with a letter: `new`, `typeof`, `and`,
   `not`) and none where it is a symbol (`+`, `=`, `=>`), as GitHub Desktop's CodeMirror colours
   a word that is an operator as a keyword and gives `cm-operator` no colour, and as grammars
   name a word's scope in too many ways (`keyword.operator.new`,
   `keyword.operator.expression.typeof`, `keyword.operator.logical.python`,
   `keyword.operator.wordlike`) to tell it by the scope alone; the other scopes under `keyword`,
   and `storage.type` and `storage.modifier`, are `keyword`; `string` is `string`;
   `entity.name.function` and `support.function` are `function`; `entity.name.type`,
   `entity.name.class`, `support.type` and `support.class` are `type`; `constant`,
   `variable.language` and `variable.other.constant` are `constant`; `variable.other.property`
   and `meta.object-literal.key` are `property`; `entity.other.attribute-name` is `attribute`;
   `entity.name.tag` is `tag`; `markup.underline.link` is `link`; `markup.heading` is `heading`;
   `markup.quote` is `quote`. A token of none, such as a variable and punctuation, makes no
   span, and nor does a symbol that is an operator, inside a string or an interpolation too. These
   are the names GitHub's own themes colour by.
7. **A row carries its line's spans.** `t.DiffRow` gets `syntax: []const SyntaxSpan`, its line's,
   in the unified and the split layout, and none on a hunk's header. A row of Words
   ([ADR 0289](0289-the-diff-compares-by-words.md)) takes the spans of its removed words from
   their old lines and the rest from its added line, cut as its words are.
   The marks of the changed part and of words lie over them: a mark is a background and a strike,
   a span a colour of the text.
8. **The macOS shell holds the colours.** Each `SyntaxScope` has a colour of GitHub Desktop's for
   the light and one for the dark appearance, as an `NSColor` with a dynamic provider, and with
   Increase Contrast one darker in the light appearance and lighter in the dark; a span is drawn
   as a foreground colour over the text's attributes, but in the part of a line that differs,
   which is drawn in the text's colour over its tint, as GitHub Desktop draws it. Its section is
   written in
   [docs/ux/macos-conventions.md](../ux/macos-conventions.md) first, beside "A diff side by
   side".
9. **`THIRD_PARTY_NOTICES.md` names** Oniguruma, `vscode-textmate` (MIT), whose design the
   tokeniser follows, `tm-grammars`, linguist and each grammar that is shipped, from the notices
   `tm-grammars` carries and the licences of the two others.

## Consequences

- To undo: `t.DiffLine.syntax`, `t.DiffRow.syntax` and `t.SyntaxScope` go from the types and the
  C header, the spans from `src/exec/changes.zig`, the colours from the macOS shell,
  `src/syntax/`, `tools/grammars.zig`, Oniguruma and the grammars from the build, and their
  notices. No saved file, effect, world of the simulation or setting changes either way.
- The app grows by about 1.9 MB: the tokeniser and Oniguruma about 0.63 MB, the blocks of the
  grammars about 1.15 MB, their unpacking about 85 KB; and by the grammars' notices in
  `THIRD_PARTY_NOTICES.md`, which the app embeds, about 0.32 MB.
- 27 of the 205 languages are known by no file's name, extension or interpreter in linguist's
  `languages.yml`, or by one another language has too, among them Vue's and Angular's
  templates, JSX, LaTeX's `tex`, systemd and V: their grammars colour code inside another
  language alone.
- A diff read costs the two files' read and their tokenising, on two threads of the executor's
  job: about 70 µs a line of TypeScript, 33 µs of C++ and 3 µs of Markdown, to the last line a
  hunk shows and 150 ms at most. A diff read again, after a change of the tree or to grow a hunk,
  tokenises again.
- A language first met costs the unpacking of its block, about 1 ms, and the compiling of the
  regular expressions its lines need, up to 260 ms for the largest grammars, C++ with 8,984 of
  them and TypeScript with 3,474; the limit of time counts the tokenising alone.
- GitDesk owns the tokeniser, about 1,200 lines, and the grammars' converter and reader, about
  250. It is checked against `vscode-textmate` by a test of the build that tokenises files of
  some languages with both and compares the tokens; the journeys and the simulation see rows
  without spans.
- The core library links libc, which Oniguruma asks for. Oniguruma reads nothing of the
  process: the core still reads no environment
  ([ADR 0228](0228-the-core-is-pure-and-executors-do-its-io.md)).
- A build fetches the grammars and Oniguruma once, compiles Oniguruma's C, and converts 205
  grammars, 210 files, in about 1 s, after its program is compiled once, about 85 s.
- The grammars of Vue and Angular colour less than Visual Studio Code does: what their
  injection grammars add, the directives and the expressions in a template, is drawn in one
  colour.
- A line's spans are of the file above it: a line inside a comment opened above the hunk is
  coloured as a comment.

## What was tried

The spike, the commits 25287b32 and fa47d785 of the branch `spike-textmate`
(`spikes/textmate/`), is a tokeniser of this design in Zig 0.17.1 on Oniguruma 6.9.10, with the
grammars as the blocks of decision 4, compressed by zstd.

- **The tokens are Visual Studio Code's.** Against `vscode-textmate` 9.4.1 with
  `vscode-oniguruma` 2.0.1, every line has the same tokens, their ranges and their scopes: the
  first 1 MiB of TypeScript's `src/compiler/checker.ts`, 18,032 lines, by Visual Studio Code's
  TypeScript grammar; 300 KiB of nlohmann's `json.hpp`, 6,477 lines, by the C++ grammar; node's
  `doc/api/fs.md`, 9,859 lines, by the Markdown grammar. An include of another grammar, which
  decision 2 takes, and injections were left out of both: code inside another language is not
  tried.
- **The time is the regular expressions'.** Tokenising takes 1.23 s for the 1 MiB of TypeScript,
  205 ms for the 300 KiB of C++ and 29 ms for the 320 KB of Markdown, with 95% of it inside
  Oniguruma; `vscode-textmate` in node takes 1.53 s, 290 ms and 51 ms.
- **The size.** The tokeniser and Oniguruma add 629 KB to a binary. The 260 grammars of
  `tm-grammars`, 11.8 MB of JSON, are 4.2 MB as blocks and 1.08 MB compressed each by itself,
  and add 1.03 MB, compressed by zstd. The 205 shipped, 210 files of 3.9 MB as blocks, are
  1.15 MB compressed by the standard library's flate at its best level. Embedded as ZON,
  the 260 add about 13 MB, the pointers of their structs.
- **The spans by scope** are the same from a block as from the JSON, on the three files.

## Choices easy to undo, as recommended

- **The limit of 150 ms a side,** a constant of the executor.
- **The scopes and their mapping** (decision 6), and the colours of Increase Contrast.
- **Which grammars are shipped,** and from where: the list of `tools/grammars.zig`.
- **The blocks compressed as flate, by the compressor of Zig's standard library,** so a build
  needs no tool beside Zig. The spike compressed them by the `zstd` command, which the
  standard library can unpack and not make; the size as flate is not measured.
- **Injection grammars not applied.**
- **Spans for the lines a diff shows, made again with each read,** not kept by the file's blob.

## Considered options

- **The colours after the diff, as GitHub Desktop shows them:** the diff at once in one colour,
  its colours when they are made, with no limit of time but GitHub Desktop's 1 MiB. Refused for
  now: the colours would be an effect of their own, which each of the 29 operations that list
  `Git.Diff` lists after it and every world of the simulation answers, and a diff's rows would
  change under a selection of text and a find. It is what lifts the limit of 150 ms: a change
  far down a long file would be coloured, a second later.
- **tree-sitter, through flow-syntax** (MIT, the module of the editor flow). Refused: a
  language's parser is a table of up to several megabytes. flow's own release, with all 125
  languages, is 119 MB, 104 MB of it tables; flow-syntax has no option that picks the
  languages, only `use_tree_sitter`, which turns every one of them off, so a list of 25 is a
  patch of a copy, and adds about 23 MB. It parses 1 MiB in about 110 ms.
- **GitHub Desktop's own highlighter,** the modes of CodeMirror. Refused: it is JavaScript, and
  the core runs none.
- **The grammars read as JSON by the app, or embedded as ZON.** Refused: as files beside the
  app they are to be found and parsed, 11.8 MB or 1.25 MB compressed; as ZON they add 13 MB.
- **The spans made in the app core**, from the two files read by an effect. Refused: the C of
  Oniguruma would be built into the app core, the journeys and the simulation, the tokenising
  would run on the core's thread, and the model would hold both files.
- **Only the lines of the hunks tokenised**, without reading the files. Refused: a line out of
  its file is read wrongly, inside a comment or a string opened above it, and GitHub Desktop
  parses the file.
- **Every grammar of `tm-grammars`,** the 39 without a licence that lets them be shipped too.
  Refused: GitDesk ships what it may.
- **A theme to pick for each appearance, as Tower offers.** Refused: GitHub Desktop has its
  colours and no choice; a theme is a setting more.
- **A setting that turns the colours off, as Tower has.** Refused: GitHub Desktop has none.
- **The colours made in the shell,** by a highlighter of the platform's. Refused: the logic would
  be written once per platform, and a shell only draws.

## Rows for docs/decisions.md, once built

| What GitDesk does | As | Seen in |
| --- | --- | --- |
| Every text diff is coloured by its file's language, in the changes, the history and the stash and in both layouts, with no setting; a file of a language not coloured is drawn in one colour | GitHub Desktop | `initDiffSyntaxMode` of `app/src/ui/diff/side-by-side-diff.tsx` in `desktop/desktop`, with no preference of it in `app/src/ui/preferences/`; Tower colours diffs once "Syntax Coloring in Diffs" is checked (Help, *Inspecting Changes*) |
| The colours are of the whole file on each side, the old as committed and the new as it is, its first 1 MiB, for the lines the diff shows; a line of context takes the old file's, or the new file's where the diff only adds | GitHub Desktop | `MaxHighlightContentLength`, `getFileContents` and `getLineFilters` of `app/src/ui/diff/syntax-highlighting/index.ts` in `desktop/desktop` |
| A file's language is known by its name and extension, else by its first line | GitHub Desktop | `extensionModes`, `basenameModes` and `guessMimeType` of `app/src/highlighter/index.ts` in `desktop/desktop` |
| The colours are GitHub's, one set for the light and one for the dark appearance, with no theme to pick | GitHub Desktop | the `--syntax-*` colours of `app/styles/_variables.scss` and `app/styles/themes/_dark.scss`, and `.cm-s-default` of `app/styles/ui/_diff.scss` ("Adapted from github-syntax-light"), in `desktop/desktop`; Tower keeps a theme for each appearance (Help, *Customizing the diff view with themes*) |
| A span's colour is its text's colour over the tint of a line added or removed; the part of a line that differs is drawn in the text's colour over its stronger tint | GitHub Desktop | `syntaxHighlightLine` of `app/src/ui/diff/diff-helpers.tsx`, and `.cm-diff-add-inner`, `.cm-diff-delete-inner` of `app/styles/ui/_diff.scss`, in `desktop/desktop` |

GitDesk does otherwise than GitHub Desktop in one thing: its colours come with the diff and stop
after 150 ms a side, where GitHub Desktop's come after the diff and stop after five seconds.

Relations: issue c53cdda; issue 5491d7b (Words, whose marks lie over these spans);
[ADR 0228](0228-the-core-is-pure-and-executors-do-its-io.md) (the core is pure, and what the
executors depend on); docs/ux/macos-conventions.md, "A diff side by side".
