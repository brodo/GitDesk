# A person adds a diff or merge tool of their own

## What a person sees

**What happens now.** Settings › Integrations has a Diff tool and a Merge tool, each a pop-up of
None and the tools GitDesk knows that it finds installed: FileMerge, Kaleidoscope and Visual
Studio Code on a Mac. A person whose tool is another, Beyond Compare, Araxis Merge, P4Merge,
DeltaWalker or a tool of a terminal, can't choose it. Neither can one who wants another command
for a tool GitDesk knows, such as Visual Studio Code's merge editor with other arguments.

**What GitHub Desktop does.** It opens no diff or merge tool. Its Settings › Integrations lets
a person add a custom editor and a custom shell: a path to an app and the arguments it is run
with, where `%TARGET_PATH%` stands for the folder or file opened.

**What Tower does.** Its settings list the tools Tower supports and finds. A tool it doesn't
support is added by hand, outside the app: a file `CompareTools.plist` names it and whether it
diffs, merges or both, and a launch script of the person's runs it with the files it is handed,
LOCAL and REMOTE, and BASE and MERGE_RESULT for a merge (Tower's help, *Custom Diff & Merge
Tools*, Mac).

## Decision

Under the two pop-ups, a button **Custom Tools…** opens a sheet with a
list of the tools the person added, with + and − under it, as Templates has. A tool selected has
**Name** ("Beyond Compare"), **Diff command** and **Merge command**, each a line of `sh` in
which `$LOCAL`, `$REMOTE`, `$BASE` and `$MERGED` are the files, as git's `difftool.<tool>.cmd`
and `mergetool.<tool>.cmd` have them, and a box **The exit code says whether the merge
succeeded** for the merge command. A tool with a diff command is listed in the Diff tool's
pop-up after those GitDesk finds, and one with a merge command in the Merge tool's, by its name.
GitDesk keeps them in its saved settings and writes nothing to git's config; git runs the
command as it runs GitDesk's own. A merge command that fails says so in an error dialog with
what the shell said; a diff command runs beside GitDesk, which doesn't wait for it, as for a
tool it knows, so GitDesk shows none of its failures. It is Tower's feature in GitHub Desktop's
form: one sheet in the app, in place of a file and a script beside it, with git's own words for
the files, which people who set up a tool for `git mergetool` know already.

**What it costs to undo.** The saved settings get a list of tools, each a name, two commands
and a flag: a format on disk. Taking it away later leaves the list in the saved settings of
those who used it, which a newer GitDesk would read and drop, and their tools gone from the
pop-ups with no word of why.

## The machine and its types

- `StateSettings` gets `customTools: []const CustomTool = &.{}`, a `CustomTool` being
  `{ id, name, diff: ?[]const u8, merge: ?[]const u8, trustsExitCode: bool }`; its `id` is made
  by the core as the tool is added, and is what `diffTool` and `mergeTool` name, as a `Program`
  of a known tool names its id.
- `Git.DiffTool` and `Git.MergeTool` get the command with their request where the tool is a
  custom one, in place of the id `tools.zig` looks up; the executor hands it to git as
  `-c difftool.gitdesk.cmd=…` as it hands its own.
- A sheet `CustomToolsDialog` with a form and a list, as the pane Templates has, and an
  operation that saves the settings as each change is applied.
</content>
</invoke>
