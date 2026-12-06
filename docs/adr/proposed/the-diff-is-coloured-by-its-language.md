# The diff is coloured by its language

## What a person sees

**What happens now.** A diff draws every line's text in one colour: the lines removed over red,
the lines added over green, the part of a line that differs tinted more, in the changes, the
history and the stash, in Unified and in Split. A keyword, a string or a comment looks like the
text around it.

**What GitHub Desktop and Tower do.** GitHub Desktop colours every text diff by its file's
language, always, with no setting: keywords, strings, comments, types and names each in a colour
of its own, one set of colours for its light theme and one for its dark, adapted from GitHub's own
(`app/styles/ui/_diff.scss` and the `--syntax-*` colours of `app/styles/_variables.scss` and
`app/styles/themes/_dark.scss` in `desktop/desktop`). It reads the whole file on each side, the
old as committed and the new as it is, up to 1 MiB each, parses it, and colours the lines the diff
shows (`getFileContents`, `getLineFilters` and `highlightContents` of
`app/src/ui/diff/syntax-highlighting/index.ts`). It knows the language by the file's name and
extension, else by its first line (`#!`, `<?xml`) (`app/src/highlighter/index.ts`), and colours
nothing in a file it doesn't know. The colour of a word is its text's colour, and the tint of the
part that differs its background, so both show (`syntaxHighlightLine` of
`app/src/ui/diff/diff-helpers.tsx`). Tower colours diffs too, once "Syntax Coloring in Diffs" is
turned on (Help, *Inspecting Changes*), and offers themes, a separate one for the light and the
dark appearance, of its own and the person's (Help, *Customizing the diff view with themes*).

**What is recommended.** GitDesk colours a diff as GitHub Desktop does: always, in every diff and
both layouts, with GitHub's colours, one set for the light and one for the dark appearance, and no
setting; the tint of what was added and removed, and of the part of a line that differs, stays
the background. A file of a language GitDesk doesn't colour, a file longer than 1 MiB past its
first 1 MiB, a binary file and a file whose lines are not all UTF-8 are drawn as now. The colours
come with the diff: a diff is shown coloured at once, a little later than now for a long file, up
to about a tenth of a second for a file of 1 MiB.

GitDesk colours 25 languages: Bash, C, C++, CSS, Diff, Dockerfile, Go, HTML, Java, JavaScript,
JSON, Lua, Make, Markdown, PHP, Python, Ruby, Rust, Swift, TOML, TSX, TypeScript, XML, YAML and
Zig. GitHub Desktop colours about fifty; the parsers GitDesk uses are much larger than its, and
each language adds to the app: these 25 add about 23 MB to an app of 11 MB, GitHub Desktop's
fifty, where the parsers have them, about 80 MB, and all 125 the parsers know about 160 MB. A
language is added to the list by a line of its own.

**What it costs to undo.** The colours are a part of the diff the core hands the shell: undoing
them takes them out of the core's reading of a diff, out of what the shell is handed and draws,
and the parsers out of the build, and the app is as large as before. Nothing saved changes, and
the simulation tests the diff without colours either way.

## Decision

1. **An executor makes the spans, with the diff.** The executor of `Git.Diff`
   (`src/exec/changes.zig`) reads, after the patch, the old file by the blob its `index` line
   names and the new one by its blob, or from the working tree where the blob is of the working
   tree, each its first 1 MiB (`syntax_limit`), parses both with flow-syntax on two threads of its
   job, and gives each line of a hunk its spans: a removed line those of the old file, an added
   line those of the new, a line of context those of the old file, or of the new one where the diff
   only adds, as GitHub Desktop picks them. `t.DiffLine` gets `syntax: []const SyntaxSpan = &.{}`,
   a `TextSpan` and a `SyntaxScope`. No effect, operation or step is added, and no world of the
   simulation changes: the fake git answers lines without spans.
2. **A span names a scope, not a colour.** `t.SyntaxScope` has a case for each colour GitHub
   Desktop gives: `keyword`, `string`, `comment`, `type`, `function`, `constant`, `property`,
   `attribute`, `tag`, `link`, `heading`, `quote`. The executor maps flow-syntax's scope names,
   nvim-treesitter's captures, by their first part and a few full names (`keyword.*` is `keyword`,
   `function.*` and `constructor` are `function`, `number`, `boolean`, `character` and
   `constant.*` are `constant`, `variable.member` is `property`, `markup.heading` is `heading`);
   a capture of none, such as `variable`, `operator` and `punctuation.*`, makes no span.
3. **A row carries its line's spans.** `t.DiffRow` gets `syntax: []const SyntaxSpan`, its line's,
   in the unified and the split layout, and none on a hunk's header. A row of Words, where the
   proposal [The diff compares by words](the-diff-compares-by-words.md) is built, takes the spans of
   its removed words from their old lines and the rest from its added line, cut as its words are.
   The marks of the changed part and of words lie over them: a mark is a background and a strike,
   a span a colour of the text.
4. **The macOS shell holds the colours.** Each `SyntaxScope` has a colour of GitHub Desktop's for
   the light and one for the dark appearance, as an `NSColor` with a dynamic provider, and with
   Increase Contrast one darker in the light appearance and lighter in the dark; a span is drawn
   as a foreground colour over the text's attributes. Its section is written in
   [docs/ux/macos-conventions.md](../../ux/macos-conventions.md) first, beside "A diff side by
   side".
5. **flow-syntax is a copy in `third_party/flow-syntax/`,** of its commit
   `01738c75e13d2b5024fb790be4fbb02330b1dff1`, with its license, and `build.zig.zon` names it by
   its path, as nightwatch is ([ADR 0228](../0228-the-core-is-pure-and-executors-do-its-io.md)).
   Its patch lists the 25 languages, Markdown with its inline grammar, in `src/file_types.zig`,
   and their queries alone in `build.zig`: a language left out of the list leaves its parser out of the link. Its
   dependencies are fetched as its `build.zig.zon` names them, by URL and hash: tree-sitter as
   neurocyte's release `master-0324f7c57dd28ac6931fe8a4776b73859d8b4188`, which holds the runtime
   and 125 grammars, and cbor at `1e1a1c7e9e865b6c7df729bbff40a07f45774042`, as
   git-native-issuez is fetched. flow-syntax is imported by the executors alone; the machine, the
   app core and the journeys build without it.
6. **`THIRD_PARTY_NOTICES.md` names** flow-syntax, cbor, tree-sitter, nvim-treesitter's queries
   (Apache-2.0) and each grammar of the list, from their licenses.

## Consequences

- To undo: `t.DiffLine.syntax`, `t.DiffRow.syntax` and `t.SyntaxScope` go from the types and the
  C header, the spans from `src/exec/changes.zig`, the colours from the macOS shell,
  `third_party/flow-syntax/` and its dependencies from the build, and their notices. No saved file,
  effect, world of the simulation or setting changes either way.
- The app grows by about 23 MB, the parsers' tables. A build on a cold cache compiles the C of all
  125 grammars, about 80 s on eight cores, the link keeping the 25; a build after that
  relinks in seconds. The thread sanitizer's build compiles them once more.
- The core library links libc, and libc++, which the copy's tree-sitter asks for; the macOS shell
  links libc++ with it. tree-sitter reads nothing of the process: the core still reads no
  environment ([ADR 0228](../0228-the-core-is-pure-and-executors-do-its-io.md)).
- A diff read costs the two files' read and parse: about 10 ms for a file of 50 KB, about 110 ms
  for one of 1 MiB, on the executor's thread. A diff read again, after a change of the tree or to
  grow a hunk, parses again.
- The spans are tested by the executor's tests against real git and by flow-syntax's; the journeys
  and the simulation see rows without them.
- A line's spans are of the file around it: a line inside a comment opened above the hunk is
  coloured as a comment.

## Choices easy to undo, as recommended

- **The 25 languages.** The most used languages and the formats of a repository's own files. A
  language is a line of the copy's patch and adds its parser's size.
- **The scopes and their mapping** (decision 2), and the colours of Increase Contrast.
- **Spans for the lines a diff shows, made again with each read,** not for the whole file once.

## Considered options

- **The spans made in the app core**, from the two files read by an effect. Refused: the C of
  tree-sitter and its grammars would be built into the app core, the journeys and the simulation,
  the parse would run on the core's thread for every view, and the model would hold both files.
- **The colours as an effect of their own, after the diff,** so a diff is shown at once and its
  colours a moment later, as GitHub Desktop shows them. Refused: every operation that lists
  `Git.Diff`, 29 of them, would list it after, and every world of the simulation would
  answer it, for at most about a tenth of a second on a file of 1 MiB.
- **Only the lines of the hunks parsed**, without reading the files. Refused: a line out of its
  file is parsed wrongly, inside a comment or a string opened above it, and GitHub Desktop parses
  the file.
- **flow-syntax as it is, by URL and hash.** Refused: all 125 grammars are linked, about 160 MB.
  Its `build.zig` has no option that picks the languages, only `use_tree_sitter`, which turns
  every one of them off: the list is every declaration of `src/file_types.zig`, read at compile
  time (`load_file_types` of `src/file_type.zig`), each naming its parser by `@extern`, and the
  queries are listed one by one in `build.zig`.
- **GitHub Desktop's languages, the fifty or so the parsers have.** Refused for now: about 80 MB;
  SQL alone is about 11 MB, C++, Kotlin, Objective-C and C# about 5 MB each.
- **flow's themes, or a theme to pick for each appearance, as Tower offers.** Refused: GitHub
  Desktop has its colours and no choice; a theme is a setting more and a second dependency.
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
| A span's colour is its text's colour and the tint of the part of a line that differs its background, so both show | GitHub Desktop | `syntaxHighlightLine` of `app/src/ui/diff/diff-helpers.tsx`, and `.cm-diff-add-inner`, `.cm-diff-delete-inner` of `app/styles/ui/_diff.scss`, in `desktop/desktop` |

Relations: issue c53cdda; issue 5491d7b (Words, whose marks lie over these spans);
[ADR 0228](../0228-the-core-is-pure-and-executors-do-its-io.md) (the core is pure, and the copy
of nightwatch); docs/ux/macos-conventions.md, "A diff side by side".
