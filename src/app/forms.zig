//! GitDesk's forms: the rules that make each valid (ADR 0005, ADR 0046). The
//! app core holds the values of each open form, and those of the commit
//! message always, in a `uim.FormStore`; what a form starts with is the
//! `initial` of its fields type (types.zig). The library holds the rest of a
//! form and sends it with the event.
//!
//! A validator reads the values and the `Facts` of the model and writes an
//! error or a hint per field. The runtime asks for it through the `validate`
//! hook when the form opens, after an edit and whenever the model may have
//! changed; the request builder asks again when the form is submitted.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const gitdesk = @import("gitdesk_machine");
const M = gitdesk.M;
const t = gitdesk.types;
const Rt = uim.Runtime(M);
const Touched = @import("../app.zig").Touched;
const texts = @import("texts.zig");
const must = uim.must;

/// What the validators read of the model.
pub const Facts = struct {
    /// The current branch.
    branch: []const u8,
    branches: []const []const u8,
    /// The branch the history shows, where it is not the current one: a cherry-pick goes onto any
    /// other (docs/adr/index.md#0215).
    shown: ?[]const u8 = null,
    /// The history shows a remote's branch: a cherry-pick goes onto any local branch, the current
    /// one too.
    showsRemote: bool = false,
    /// The paths of the repositories GitDesk knows.
    repositories: []const []const u8,
    /// The person's home, from which a path typed from `~` is read; null where the shell names none.
    home: ?[]const u8 = null,
    /// The commits loaded so far, for their tags.
    commits: []const t.CommitInfo,
    /// The worktrees of the current repository, for the branches they have checked out.
    worktrees: []const t.WorktreeInfo = &.{},
    /// The URL of `origin` as the repository settings read it; null where it has none.
    remoteUrl: ?[]const u8 = null,
    /// The remotes of the repository, as the status lists them.
    remotes: []const t.RemoteInfo = &.{},
    /// The submodules of the working tree, as the status lists them.
    submodules: []const t.SubmoduleInfo = &.{},
    /// The remote the dialog open renames or edits the URL of; null for none.
    editedRemote: ?[]const u8 = null,
    /// git-flow's prefix of the kind the open Start makes, before the name it is given; null for
    /// none (docs/adr/0300-branches-follow-a-workflow.md).
    startPrefix: ?[]const u8 = null,
    /// The open Finish of git-flow tags its branch, a release or a hotfix.
    finishTags: bool = false,
    /// The editors, the terminals and the diff and merge tools found as the settings opened, and
    /// the settings the core keeps.
    found: Found = .{},
    settings: t.StateSettings = .{},
    /// The groups of the repositories as the settings apply them, and the place of the one the
    /// pane Repositories selects, whose name the form edits
    /// (docs/adr/0296-repositories-are-kept-in-groups-the-person-names.md).
    groups: []const t.RepositoryGroup = &.{},
    group: ?u32 = null,
    /// The local branches the status counted against HEAD (`Status.branchCounts`).
    counts: []const t.BranchCount = &.{},
    /// The issues and milestones of the working tree open, as they were read last; none before.
    issues: t.Issues = .{},
    /// The branch the dialog of a merge picked that git found no commit in common with HEAD, which
    /// it refuses to merge.
    unrelated: ?[]const u8 = null,
};

/// The commits HEAD and the local branch `branch` each have that the other hasn't, as the status
/// counted them in `counts`; null where it didn't.
pub fn countsOf(counts: []const t.BranchCount, branch: []const u8) ?t.AheadBehind {
    for (counts) |counted| if (std.mem.eql(u8, counted.branch, branch)) return counted.counts;
    return null;
}

/// The counts say the branch `picked` has no commit HEAD hasn't: a merge of it or a rebase onto it
/// has nothing to do, and the dialog's submit is off, as GitHub Desktop's `canStartOperation` has
/// it. A branch not counted brings what it may.
fn bringsNothing(facts: Facts, picked: ?[]const u8) bool {
    const counted = countsOf(facts.counts, picked orelse return false) orelse return false;
    return counted.behind == 0;
}

/// git found that the branch `picked` has no commit in common with HEAD: it refuses to merge it, and
/// the dialog's submit is off, as GitHub Desktop's `canStartOperation` has it for `Invalid`.
fn unrelated(facts: Facts, picked: ?[]const u8) bool {
    const branch = picked orelse return false;
    return std.mem.eql(u8, facts.unrelated orelse return false, branch);
}

/// The branch of a merge or a rebase that brings nothing says nothing of its error: the dialog's
/// status line says it already ("main is already up to date with feature-x"), and the form stays
/// not valid. So does one of a merge git refuses for unrelated histories. The error is kept for a
/// check of the request, which names it.
pub fn quietBringsNothing(comptime form: M.Form, facts: Facts, checked: *Rt.Checked(form)) void {
    if (form != .MergeDialog and form != .RebaseDialog) return;
    const branch = checked.fields.branch;
    if (bringsNothing(facts, branch) or (form == .MergeDialog and unrelated(facts, branch))) checked.quieten(.branch);
}

/// The choices of a program the settings have: the editor and the terminal
/// (docs/adr/index.md#0207), and the diff and the merge tool (docs/decisions.md), each a field of
/// `AppSettingsFields` and of `StateSettings` by its name.
pub const ProgramKind = enum {
    editor,
    terminal,
    diffTool,
    mergeTool,

    pub const all = std.enums.values(ProgramKind);
};

/// What was found installed as the settings opened: the editors and the terminals the shell found,
/// and the diff and merge tools the executor of the tools did; and the tools the person added
/// (docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md).
pub const Found = struct {
    programs: t.Programs = .{},
    tools: t.CompareTools = .{},
    custom: []const t.CustomTool = &.{},
};

/// The command of `tool` that makes it a tool of `kind`, the diff or the merge tool; null of the
/// editor and the terminal, and where it has none.
pub fn commandOf(tool: t.CustomTool, kind: ProgramKind) ?[]const u8 {
    return switch (kind) {
        .editor, .terminal => null,
        .diffTool => tool.diff,
        .mergeTool => tool.merge,
    };
}

/// Whether `id` is one the core made for a tool the person added (`newToolId`): no tool GitDesk
/// knows has such an id.
pub fn isCustomId(id: []const u8) bool {
    return std.mem.startsWith(u8, id, custom_id);
}

const custom_id = "custom-";

/// The tool the person added whose id is `id`, where it is a tool of `kind`.
pub fn customOf(found: Found, kind: ProgramKind, id: []const u8) ?t.CustomTool {
    for (found.custom) |tool| {
        if (std.mem.eql(u8, tool.id, id)) return if (commandOf(tool, kind) != null) tool else null;
    }
    return null;
}

/// The programs of `kind` that were found.
pub fn listed(found: Found, kind: ProgramKind) []const t.Program {
    return switch (kind) {
        .editor => found.programs.editors,
        .terminal => found.programs.terminals,
        .diffTool => found.tools.diffTools,
        .mergeTool => found.tools.mergeTools,
    };
}

/// The program of `kind` the settings name; null for the default, or none of a tool.
pub fn named(settings: t.StateSettings, kind: ProgramKind) ?t.Program {
    return switch (kind) {
        inline else => |k| @field(settings, @tagName(k)),
    };
}

/// The choice the settings make with `program`: the default for none.
pub fn choiceOf(program: ?t.Program) t.ProgramChoice {
    return if (program) |p| .{ .program = p.id } else .default;
}

/// The choice of the key to sign with that names `key`: the default for none.
pub fn keyChoiceOf(key: ?t.SigningKeyId) t.ProgramChoice {
    return if (key) |k| .{ .program = k.id } else .default;
}

/// The key to sign with that `choice` names: one of `found` by its id, else the one `named`, the
/// key the config names, where its id is that; one of neither is of GPG, as git takes an id without
/// `gpg.format`. None for the default.
pub fn keyOf(choice: t.ProgramChoice, found: []const t.SigningKey, configured: ?t.SigningKeyId) ?t.SigningKeyId {
    const id = switch (choice) {
        .default => return null,
        .program => |id| id,
    };
    for (found) |key| if (std.mem.eql(u8, key.key.id, id)) return key.key;
    if (configured) |key| if (std.mem.eql(u8, key.id, id)) return key;
    return .{ .format = .openpgp, .id = id };
}

/// The program of `kind` whose id is `id`: one that was found or the person added, else the one
/// the settings name; null where it is neither.
pub fn programOf(found: Found, settings: t.StateSettings, kind: ProgramKind, id: []const u8) ?t.Program {
    for (listed(found, kind)) |program| if (std.mem.eql(u8, program.id, id)) return program;
    if (customOf(found, kind, id)) |tool| return .{ .id = tool.id, .name = tool.name };
    const kept = named(settings, kind) orelse return null;
    return if (std.mem.eql(u8, kept.id, id)) kept else null;
}

/// The values of `form`, checked against `facts`: an error and a hint per
/// field, allocated in `a`.
pub fn validate(a: Allocator, comptime form: M.Form, facts: Facts, values: M.FieldsOf(form)) Rt.Checked(form) {
    var out: Rt.Checked(form) = .{ .fields = values };
    check(a, form, facts, values, &out.errors, &out.hints);
    return out;
}

/// Each field of `checked` that is empty and not `touched` says nothing of its error yet: it is
/// quiet, which keeps the form from being valid and shows nothing. A field that holds something
/// shows its error, set by the user or by the core
/// (docs/adr/index.md#0101), but the error `unchanged`, which says only that it still holds what
/// the dialog opened with: a rename that opens with the name it renames says so once it is edited.
pub fn quietUntouched(comptime form: M.Form, checked: *Rt.Checked(form), touched: Touched) void {
    inline for (@typeInfo(M.FieldsOf(form)).@"struct".field_names, 0..) |name, i| {
        const said = @field(checked.errors, name);
        const quiet = holdsNothing(@field(checked.fields, name)) or
            (if (said) |text| std.mem.eql(u8, text, unchanged) else false);
        if (!touched.isSet(i) and quiet) checked.quieten(@field(M.FieldOf(form), name));
    }
}

/// The error of a rename's name that is the one it renames, which is no fault of the name but
/// says it is not changed yet. `quietUntouched` knows it as this text.
const unchanged = "Enter a new name";

/// A field holds nothing: it is null, a text of white space only, or an empty secret.
fn holdsNothing(value: anytype) bool {
    const held = value orelse return true;
    if (@TypeOf(held) == uim.Secret) return held.text.len == 0;
    return if (@TypeOf(held) == []const u8) blank(held) else false;
}

/// The errors of a form in one line, for the cause of `Form.Invalid`.
pub fn errorText(a: Allocator, errors: anytype) []const u8 {
    var out: std.ArrayList(u8) = .empty;
    inline for (@typeInfo(@TypeOf(errors)).@"struct".field_names) |field| if (@field(errors, field)) |text| {
        if (out.items.len != 0) must(out.appendSlice(a, "; "));
        must(out.print(a, "{s}: {s}", .{ field, text }));
    };
    return out.items;
}

/// Roughly what GitHub Desktop does to branch and tag names: a run of
/// characters git refuses becomes '-'.
pub fn sanitizeRef(a: Allocator, name: []const u8) []const u8 {
    var out: std.ArrayList(u8) = .empty;
    var in_run = false;
    for (std.mem.trim(u8, name, &std.ascii.whitespace)) |c| {
        if (std.ascii.isWhitespace(c) or std.mem.findScalar(u8, "~^:?*[\\", c) != null) {
            if (!in_run) must(out.append(a, '-'));
            in_run = true;
            continue;
        }
        in_run = false;
        if (c == '.' and std.mem.endsWith(u8, out.items, ".")) continue;
        must(out.append(a, c));
    }
    return std.mem.trim(u8, out.items, "-./");
}

/// The last part of a path: what a repository is called in the UI.
pub fn lastPart(path: []const u8) []const u8 {
    const whole = std.mem.trimEnd(u8, path, "/");
    const slash = std.mem.findScalarLast(u8, whole, '/') orelse return whole;
    return whole[slash + 1 ..];
}

/// The name of the folder a clone of `source` makes, as git and GitHub Desktop take it from a URL,
/// an scp-like address or a path: the last part after a `/` or a `:`, without a trailing `/`,
/// `/.git` or `.git`. Null where that leaves nothing, `.` or `..`, which name no folder of its own.
pub fn cloneName(source: []const u8) ?[]const u8 {
    var whole = std.mem.trimEnd(u8, trimmed(source), "/");
    if (std.mem.endsWith(u8, whole, "/.git")) whole = std.mem.trimEnd(u8, whole[0 .. whole.len - "/.git".len], "/");
    const cut = std.mem.findLastAny(u8, whole, "/:");
    var name = if (cut) |at| whole[at + 1 ..] else whole;
    if (std.mem.endsWith(u8, name, ".git")) name = name[0 .. name.len - ".git".len];
    if (name.len == 0 or std.mem.eql(u8, name, ".") or std.mem.eql(u8, name, "..")) return null;
    return name;
}

/// What the source of a clone says where it names no folder the clone could make.
pub const names_no_folder = "Names no folder to clone into";

/// What the field of the allowed signers says under it, in the settings and the repository
/// settings: GitDesk writes none of the file's lines (docs/decisions.md).
pub const allowed_signers_hint = "Lists the SSH keys git checks a signature with, a line per signer. " ++
    "Without it, git checks no SSH signature.";

/// The folder `path` is in, as `lastPart` names what is in it: "/" for a path at the top, "" for a
/// path of one part.
pub fn folderOf(path: []const u8) []const u8 {
    const whole = std.mem.trimEnd(u8, path, "/");
    const slash = std.mem.findScalarLast(u8, whole, '/') orelse return "";
    return if (slash == 0) "/" else whole[0..slash];
}

/// Whether the folder the dialog that creates a repository names, its name in its path, is one of
/// `repositories`: where its field `name` says it already holds a repository.
pub fn createsKnown(home: ?[]const u8, repositories: []const []const u8, v: t.CreateRepositoryFields) bool {
    const name = trimmed(v.name);
    if (name.len == 0 or trimmed(v.path).len == 0) return false;
    const typed: Typed = .of(home, v.path);
    const parts = [_][]const u8{ typed.head, std.mem.trimEnd(u8, typed.tail, "/"), "/", name };
    for (repositories) |repository| if (isParts(repository, &parts)) return true;
    return false;
}

/// Whether the path the dialog that adds a repository holds is one of `repositories`, which Add only
/// opens.
pub fn addsKnown(home: ?[]const u8, repositories: []const []const u8, path: ?[]const u8) bool {
    const typed: Typed = .of(home, path);
    const parts = [_][]const u8{ typed.head, std.mem.trimEnd(u8, typed.tail, "/") };
    if (parts[0].len + parts[1].len == 0) return false;
    for (repositories) |repository| if (isParts(repository, &parts)) return true;
    return false;
}

/// Where `name` is in `folder`, a path as it was typed: what a form with a folder and a name
/// creates.
pub fn inFolder(a: Allocator, home: ?[]const u8, folder: ?[]const u8, name: []const u8) []const u8 {
    const typed: Typed = .of(home, folder);
    return must(a.print("{s}{s}/{s}", .{ typed.head, std.mem.trimEnd(u8, typed.tail, "/"), name }));
}

/// The path `text` as it was typed, whole: without the white space around it, and from the
/// person's home, `home`, where it is written from `~`.
pub fn wholePath(a: Allocator, home: ?[]const u8, text: ?[]const u8) []const u8 {
    const typed: Typed = .of(home, text);
    return must(a.print("{s}{s}", .{ typed.head, typed.tail }));
}

/// A path as it was typed, in the two parts that make it up: `~` and what starts with `~/` are read
/// from the person's home, as GitHub Desktop's `untildify` reads them; any other path, and every
/// path where the shell names no home, is the path typed.
const Typed = struct {
    head: []const u8 = "",
    tail: []const u8,

    fn of(home: ?[]const u8, text: ?[]const u8) Typed {
        const path = trimmed(text);
        const from = home orelse return .{ .tail = path };
        if (!fromHome(path)) return .{ .tail = path };
        return .{ .head = std.mem.trimEnd(u8, from, "/"), .tail = path[1..] };
    }
};

/// Whether `path` is written from the home of the person: `~`, or what starts with `~/`.
fn fromHome(path: []const u8) bool {
    return path.len != 0 and path[0] == '~' and (path.len == 1 or path[1] == '/');
}

/// Whether `path` is `parts`, one after the other.
fn isParts(path: []const u8, parts: []const []const u8) bool {
    var rest = path;
    for (parts) |part| {
        if (!std.mem.startsWith(u8, rest, part)) return false;
        rest = rest[part.len..];
    }
    return rest.len == 0;
}

// ---- the rules ----

/// Writes what is wrong with the values `v` of `form` to `errors`, and what
/// the user should know about them to `hints`.
fn check(
    a: Allocator,
    comptime form: M.Form,
    facts: Facts,
    v: M.FieldsOf(form),
    errors: anytype,
    hints: anytype,
) void {
    switch (form) {
        .WelcomeConfigureGit, .AppSettingsDialog => {
            errors.name = required(v.name);
            errors.email = emailError(v.email);
            // The branch a new repository starts on is saved as a name git takes, as GitHub
            // Desktop's `RefNameTextBox` of its Git preferences says.
            if (form == .AppSettingsDialog) if (v.defaultBranch) |raw| {
                const clean = sanitizeRef(a, raw);
                if (clean.len == 0) {
                    errors.defaultBranch = "Required";
                } else if (!std.mem.eql(u8, clean, raw)) {
                    hints.defaultBranch = must(a.print("Will be saved as {s}", .{clean}));
                }
            };
            // A commit template is named, as the menu of the commit form lists it by its name
            // (docs/adr/0292-gitdesk-keeps-commit-templates-of-its-own.md).
            if (form == .AppSettingsDialog and v.templateName != null) errors.templateName = required(v.templateName);
            // A group is named, and by a name no other group has, whatever the case, as the list
            // of repositories heads its section with it (ADR 0296).
            if (form == .AppSettingsDialog) if (v.groupName) |raw| {
                errors.groupName = required(raw) orelse taken: {
                    const name = trimmed(raw);
                    for (facts.groups, 0..) |group, place| {
                        if (facts.group) |selected| if (selected == place) continue;
                        if (!std.ascii.eqlIgnoreCase(trimmed(group.name), name)) continue;
                        break :taken must(a.print("A group named {s} already exists", .{trimmed(group.name)}));
                    }
                    break :taken null;
                };
            };
            // The file of the allowed signers says what it is for: GitDesk writes none of its lines.
            if (form == .AppSettingsDialog) hints.allowedSigners = allowed_signers_hint;
            // The message says how a pick reads it: its first line is the summary, a comment is
            // taken out, and a placeholder is the person's to fill (ADR 0307).
            if (form == .AppSettingsDialog) hints.templateText = "The first line is the summary. Lines that start " ++
                "with # are left out. Type <#name#> for what is yours to replace.";
            // A program is one that was found, or the one the settings name (ADR 0207).
            if (form == .AppSettingsDialog) inline for (ProgramKind.all) |kind| {
                if (@field(v, @tagName(kind))) |choice| switch (choice) {
                    .default => {},
                    .program => |id| if (programOf(facts.found, facts.settings, kind, id) == null) {
                        @field(errors, @tagName(kind)) = "GitDesk didn't find this program";
                    },
                };
            };
        },
        .CreateRepositoryDialog => {
            errors.name = required(v.name);
            errors.path = folderError(facts.home, v.path);
            // A license with a line of copyright names its year, which the form opens with as
            // this year and the person may type over (ADR 0120, ADR 0272).
            const license: t.License = v.license orelse .none;
            if (license.namesHolder()) {
                if (blank(v.year)) {
                    errors.license = "Enter the year the license names";
                } else if (!isYear(trimmed(v.year))) errors.year = "Not a year";
            }
            if (blank(v.name) or errors.path != null) return;
            const at = inFolder(a, facts.home, v.path, trimmed(v.name));
            errors.name = taken(a, facts, at);
            hints.path = must(a.print("The repository will be created at {s}", .{at}));
        },
        .AddLocalRepositoryDialog => {
            errors.path = required(v.path);
            if (addsKnown(facts.home, facts.repositories, v.path)) hints.path = "GitDesk has this repository already";
        },
        .CloneRepositoryDialog => {
            errors.source = required(v.source);
            errors.path = folderError(facts.home, v.path);
            if (errors.source == null and cloneName(v.source.?) == null) errors.source = names_no_folder;
            if (errors.source != null or errors.path != null) return;
            const at = inFolder(a, facts.home, v.path, cloneName(v.source.?).?);
            errors.path = taken(a, facts, at);
        },
        .RepositorySettingsDialog => {
            // A URL that was there and is emptied removes the remote (ADR 0121).
            if (facts.remoteUrl != null and blank(v.remoteUrl)) hints.remoteUrl = "Saving removes the remote origin";
            hints.allowedSigners = allowed_signers_hint;
            if (v.gitConfig != .local) return;
            errors.name = required(v.name);
            errors.email = emailError(v.email);
        },
        .CreateAliasDialog => errors.alias = required(v.alias),
        .NewIssueDialog => newIssue(a, facts.issues, v, errors),
        // The executor's refusal of the first row it refuses, in its words.
        .EditColumnsDialog => {
            const rows = v.columns orelse &.{};
            if (rows.len == 0) {
                errors.columns = must((t.WorkflowRefusal{ .reason = .none }).text(a));
            } else for (0..rows.len) |i| if (columnRefusal(a, rows, i)) |why| {
                errors.columns = why;
                break;
            };
        },
        // A title is checked while it is edited, which its field holds.
        // A comment is needed of Comment, which the field is for alone.
        .IssueForm => {
            if (v.title != null) errors.title = titleError(v.title);
            errors.comment = requiredDocument(v.comment);
        },
        .AddWorktreeDialog => {
            errors.name = required(v.name);
            errors.path = folderError(facts.home, v.path);
            errors.branch = required(v.branch);
            // git checks a branch out in one worktree at a time.
            if (errors.branch == null) if (checkedOutIn(facts.worktrees, facts.branch, trimmed(v.branch))) |at| {
                errors.branch = if (at.len == 0)
                    "Checked out here"
                else
                    must(a.print("Checked out in {s}", .{at}));
            };
            // Where every branch is checked out, the list of the branches to choose from is empty.
            const none_free = facts.branches.len != 0 and for (facts.branches) |branch| {
                if (checkedOutIn(facts.worktrees, facts.branch, branch) == null) break false;
            } else true;
            if (none_free) hints.branch = "Every branch is checked out in a worktree. Create a branch first.";
        },
        .CreateBranchDialog => refName(a, facts, v, errors, hints, .{ .kind = "branch", .verb = "created" }),
        .RenameBranchDialog => {
            refName(a, facts, v, errors, hints, .{ .kind = "branch", .verb = "renamed", .rename = true });
        },
        .CreateTagDialog => refName(a, facts, v, errors, hints, .{ .kind = "tag", .verb = "created" }),
        // The production branch is a local branch, and the development branch another, which Set
        // Up makes where it is missing; each kind has a prefix, and the tags may have none, as
        // `git flow init` asks (docs/adr/0300-branches-follow-a-workflow.md).
        .GitFlowSetupDialog => {
            errors.production = required(v.production);
            if (errors.production == null and !contains(facts.branches, trimmed(v.production))) {
                errors.production = must(a.print("No local branch is named {s}", .{trimmed(v.production)}));
            }
            errors.development = required(v.development);
            if (errors.development == null and std.mem.eql(u8, trimmed(v.development), trimmed(v.production))) {
                errors.development = "Must be another branch than the production branch";
            }
            errors.feature = required(v.feature);
            errors.bugfix = required(v.bugfix);
            errors.release = required(v.release);
            errors.hotfix = required(v.hotfix);
        },
        // The branch is the kind's prefix and the name, which no branch has.
        .GitFlowStartDialog => {
            const raw = v.name orelse "";
            const clean = sanitizeRef(a, raw);
            const branch = must(std.mem.concat(a, u8, &.{ facts.startPrefix orelse "", clean }));
            if (clean.len == 0) {
                errors.name = "Required";
            } else if (contains(facts.branches, branch)) {
                errors.name = must(a.print("A branch named {s} already exists", .{branch}));
            } else if (!std.mem.eql(u8, clean, raw)) {
                hints.name = must(a.print("Will be started as {s}", .{branch}));
            }
        },
        .AddRemoteDialog => {
            remoteName(a, facts, v.name, &errors.name, &hints.name, "added");
            errors.url = required(v.url);
        },
        // git adds a submodule at a path within the working tree, where none is yet.
        .AddSubmoduleDialog => {
            errors.url = required(v.url);
            errors.path = required(v.path);
            const path = trimmed(v.path);
            if (errors.path == null) {
                if (path[0] == '/' or path[0] == '~') {
                    errors.path = "Must be a path within the repository";
                } else for (facts.submodules) |submodule| if (std.mem.eql(u8, submodule.path, path)) {
                    errors.path = "A submodule is there already";
                };
            }
        },
        .RenameRemoteDialog => remoteName(a, facts, v.name, &errors.name, &hints.name, "renamed"),
        .EditRemoteUrlDialog => errors.url = required(v.url),
        // A tool is named, as the pop-ups list it by its name; its commands say what git hands them
        // (docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md).
        .CustomToolsDialog => {
            errors.name = required(v.name);
            hints.diff = "A line of sh, in which $LOCAL and $REMOTE are the files compared.";
            hints.merge = "A line of sh, in which $LOCAL and $REMOTE are the two sides, $BASE their " ++
                "base, and $MERGED the file to save.";
        },
        .MergeDialog, .RebaseDialog => errors.branch = branchPick(a, facts, v.branch, facts.branch) orelse
            if (bringsNothing(facts, v.branch))
                texts.upToDate(a, facts.branch, v.branch.?)
            else if (form == .MergeDialog and unrelated(facts, v.branch))
                texts.unrelated_histories
            else
                null,
        // Onto any branch but the one the history shows, any at all of a remote's (ADR 0215).
        .CherryPickDialog => errors.branch = branchPick(
            a,
            facts,
            v.branch,
            if (facts.showsRemote) null else facts.shown orelse facts.branch,
        ),
        // Sign In and Unlock answer git only with what it asks for; any other question may be
        // answered with nothing (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md).
        .SignInDialog => {
            errors.username = required(v.username);
            errors.password = requiredSecret(v.password);
        },
        .PassphraseDialog => errors.passphrase = requiredSecret(v.passphrase),
        // A box, which either way is a Finish.
        .GitQuestionDialog => {},
        // A release and a hotfix are tagged: the tag's name is required, and a tag of that name is
        // kept, as a Finish stopped after its tag goes on past it
        // (docs/adr/0300-branches-follow-a-workflow.md).
        .GitFlowFinishDialog => if (facts.finishTags) {
            const raw = trimmed(v.tagName);
            const clean = sanitizeRef(a, raw);
            if (clean.len == 0) {
                errors.tagName = "Required";
            } else if (hasTag(facts, clean)) {
                hints.tagName = must(a.print("A tag named {s} already exists and is kept", .{clean}));
            } else if (!std.mem.eql(u8, clean, raw)) {
                hints.tagName = must(a.print("Will be created as {s}", .{clean}));
            }
        },
        // A squash's message and a message edited are a commit's. One with a placeholder left is
        // not committed: the field that holds the first says why (ADR 0307).
        .CommitMessageForm, .SquashDialog, .EditCommitMessageDialog => {
            const summary_left = placeholderLeft(a, v.summary);
            errors.summary = required(v.summary) orelse summary_left;
            if (summary_left == null) errors.description = placeholderLeft(a, v.description);
            const summary = v.summary orelse "";
            const length = std.unicode.utf8CountCodepoints(summary) catch summary.len;
            if (length > 50) hints.summary = "Summary is longer than 50 characters";
        },
    }
}

/// What the squash dialog opens with, as GitHub Desktop fills its: the summary of the commit
/// squashed into, `onto`; then its description, and the summary and the description of each of
/// the `others`, in their order, each trimmed, the empty ones left out and a blank line between
/// them. A `Co-authored-by` line of any is taken out of where it stands, and each co-author once
/// ends the description, where GitHub Desktop's dialog names them in its field of co-authors.
pub fn squashMessage(a: Allocator, onto: t.CommitInfo, others: []const t.CommitInfo) t.SquashFields {
    var coauthors: std.ArrayList([]const u8) = .empty;
    var parts: std.ArrayList([]const u8) = .empty;
    const own = withoutCoauthors(a, onto.description orelse "", &coauthors);
    if (own.len != 0) must(parts.append(a, own));
    for (others) |commit| {
        const summary = trimmed(commit.summary);
        const description = withoutCoauthors(a, commit.description orelse "", &coauthors);
        const message = if (summary.len == 0)
            description
        else if (description.len == 0)
            summary
        else
            must(a.print("{s}\n\n{s}", .{ summary, description }));
        if (message.len != 0) must(parts.append(a, message));
    }
    if (coauthors.items.len != 0) must(parts.append(a, must(std.mem.join(a, "\n", coauthors.items))));
    return .{ .summary = trimmed(onto.summary), .description = must(std.mem.join(a, "\n\n", parts.items)) };
}

/// What the commit form starts from with the commit template `text`, as git cleans up a message
/// written in its editor: without the lines of comments, which start with `#`, each line without
/// the white space it ends with, a blank line for each run of them, and none first or last. Its
/// first line is the summary, the rest the description. Its placeholders are kept as they are
/// written, `placeholders` finding them in each field.
pub fn templateMessage(a: Allocator, text: []const u8) t.CommitMessageFields {
    var kept: std.ArrayList([]const u8) = .empty;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        if (std.mem.startsWith(u8, raw, "#")) continue;
        const line = std.mem.trimEnd(u8, raw, &std.ascii.whitespace);
        const after_blank = kept.items.len == 0 or kept.items[kept.items.len - 1].len == 0;
        if (line.len == 0 and after_blank) continue;
        must(kept.append(a, line));
    }
    if (kept.items.len != 0 and kept.items[kept.items.len - 1].len == 0) _ = kept.pop();
    if (kept.items.len == 0) return .initial;
    const rest = kept.items[1..];
    const body = if (rest.len != 0 and rest[0].len == 0) rest[1..] else rest;
    return .{ .summary = kept.items[0], .description = must(std.mem.join(a, "\n", body)) };
}

/// The placeholders of `text`, in their order: each `<#name#>`, whose `<#` and `#>` are on one
/// line, with a name between them that is not empty and holds neither. What is not closed on its
/// line, and angle brackets alone, are plain text
/// (docs/adr/0307-a-placeholder-in-a-template-is-written-as-xcode-writes-one.md).
pub fn placeholders(a: Allocator, text: []const u8) []const t.Placeholder {
    var found: std.ArrayList(t.Placeholder) = .empty;
    var from: usize = 0;
    while (placeholderFrom(text, from)) |one| {
        must(found.append(a, one));
        from = one.span.end;
    }
    return found.items;
}

/// The first placeholder of `text`, or null for none.
pub fn firstPlaceholder(text: []const u8) ?t.Placeholder {
    return placeholderFrom(text, 0);
}

/// The first placeholder of `text` that starts at `from` or after it.
fn placeholderFrom(text: []const u8, from: usize) ?t.Placeholder {
    var at = from;
    while (std.mem.indexOfPos(u8, text, at, "<#")) |open| {
        const line_end = std.mem.indexOfScalarPos(u8, text, open, '\n') orelse text.len;
        const line = text[0..line_end];
        const close = std.mem.indexOfPos(u8, line, open + 2, "#>") orelse {
            at = line_end;
            continue;
        };
        // A `<#` before the `#>` starts the placeholder in its place: a name holds no `<#`.
        if (std.mem.indexOfPos(u8, line[0..close], open + 2, "<#")) |later| {
            at = later;
            continue;
        }
        if (close == open + 2) {
            at = open + 1;
            continue;
        }
        return .{
            .span = .{ .start = @intCast(open), .end = @intCast(close + 2) },
            .name = text[open + 2 .. close],
        };
    }
    return null;
}

/// Why a commit's message that holds a placeholder is not committed: it names the first one
/// (docs/adr/0307-a-placeholder-in-a-template-is-written-as-xcode-writes-one.md).
fn placeholderLeft(a: Allocator, text: ?[]const u8) ?[]const u8 {
    const left = firstPlaceholder(text orelse return null) orelse return null;
    return must(a.print("Fill in or remove {s}", .{left.name}));
}

/// The name of what the settings add to `list`, a commit template, a group of repositories or a
/// tool: `base`, else the first of "`base` 2", "`base` 3"… that none of them has, whatever the case.
pub fn newName(a: Allocator, base: []const u8, list: anytype) []const u8 {
    var number: usize = 1;
    while (true) : (number += 1) {
        const name = if (number == 1) base else must(a.print("{s} {d}", .{ base, number }));
        for (list) |one| {
            if (std.ascii.eqlIgnoreCase(one.name, name)) break;
        } else return name;
    }
}

/// The id of a tool the person adds to `tools`: the first of "custom-1", "custom-2"… that none of
/// them has, nor any of `chosen`, the ids the settings name as the diff and the merge tool
/// (docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md).
pub fn newToolId(a: Allocator, tools: []const t.CustomTool, chosen: []const []const u8) []const u8 {
    var number: usize = 1;
    while (true) : (number += 1) {
        const id = must(a.print(custom_id ++ "{d}", .{number}));
        if (contains(chosen, id)) continue;
        for (tools) |tool| {
            if (std.mem.eql(u8, tool.id, id)) break;
        } else return id;
    }
}

/// `description` trimmed and without its `Co-authored-by` lines, each of which is added to
/// `coauthors` unless it names a co-author there already.
fn withoutCoauthors(a: Allocator, description: []const u8, coauthors: *std.ArrayList([]const u8)) []const u8 {
    const key = "co-authored-by:";
    var kept: std.ArrayList(u8) = .empty;
    var lines = std.mem.splitScalar(u8, description, '\n');
    while (lines.next()) |raw| {
        const line = trimmed(raw);
        if (line.len < key.len or !std.ascii.eqlIgnoreCase(line[0..key.len], key)) {
            must(kept.appendSlice(a, std.mem.trimEnd(u8, raw, "\r")));
            must(kept.append(a, '\n'));
            continue;
        }
        const who = trimmed(line[key.len..]);
        const known = for (coauthors.items) |coauthor| {
            if (std.ascii.eqlIgnoreCase(trimmed(coauthor[key.len..]), who)) break true;
        } else false;
        if (who.len != 0 and !known) must(coauthors.append(a, line));
    }
    return trimmed(kept.items);
}

const RefRule = struct { kind: []const u8, verb: []const u8, rename: bool = false };

/// The errors or the hints of a form whose fields are `t.NameFields`.
const NameNotes = uim.compile.Notes(t.NameFields);

fn refName(
    a: Allocator,
    facts: Facts,
    v: t.NameFields,
    errors: *NameNotes,
    hints: *NameNotes,
    rule: RefRule,
) void {
    const raw = v.name orelse "";
    const clean = sanitizeRef(a, raw);
    const is_tag = std.mem.eql(u8, rule.kind, "tag");
    if (clean.len == 0) {
        errors.name = "Required";
    } else if (rule.rename and std.mem.eql(u8, clean, facts.branch)) {
        errors.name = unchanged;
    } else if (if (is_tag) hasTag(facts, clean) else contains(facts.branches, clean)) {
        errors.name = must(a.print("A {s} named {s} already exists", .{ rule.kind, clean }));
    } else if (!std.mem.eql(u8, clean, raw)) {
        hints.name = must(a.print("Will be {s} as {s}", .{ rule.verb, clean }));
    }
}

/// The error and the hint of the name of a remote that is added or renamed, `verb`: it is required,
/// it is taken as git takes a branch's name, and it names no other remote; renamed, it is new.
fn remoteName(
    a: Allocator,
    facts: Facts,
    raw: ?[]const u8,
    error_: *?[]const u8,
    hint: *?[]const u8,
    verb: []const u8,
) void {
    const typed = trimmed(raw);
    const clean = sanitizeRef(a, typed);
    if (clean.len == 0) {
        error_.* = "Required";
    } else if (if (facts.editedRemote) |was| std.mem.eql(u8, clean, was) else false) {
        error_.* = unchanged;
    } else if (remoteOf(facts.remotes, clean) != null) {
        error_.* = must(a.print("A remote named {s} already exists", .{clean}));
    } else if (!std.mem.eql(u8, clean, typed)) {
        hint.* = must(a.print("Will be {s} as {s}", .{ verb, clean }));
    }
}

/// The remote named `name` among `remotes`; null where none is.
pub fn remoteOf(remotes: []const t.RemoteInfo, name: []const u8) ?t.RemoteInfo {
    for (remotes) |remote| if (std.mem.eql(u8, remote.name, name)) return remote;
    return null;
}

/// The error of a dialog's field `branch` that holds none.
pub const choose_branch = "Choose a branch";

/// The error of the branch `picked` of a dialog that lists every branch but `on`, the one whose
/// commits it brings elsewhere or onto which it brings others; every branch where `on` is null.
fn branchPick(a: Allocator, facts: Facts, picked: ?[]const u8, on: ?[]const u8) ?[]const u8 {
    const branch = picked orelse return choose_branch;
    if (branch.len == 0) return choose_branch;
    if (!contains(facts.branches, branch))
        return must(a.print("Branch {s} no longer exists", .{branch}));
    if (on) |onto| if (std.mem.eql(u8, branch, onto)) return must(a.print("Already on {s}", .{branch}));
    return null;
}

/// The worktree that has `branch` checked out, by its path: one of `worktrees`, or the empty path
/// for the one that is open, whose branch is `current`, where `worktrees` names none. Null where no
/// worktree has.
pub fn checkedOutIn(worktrees: []const t.WorktreeInfo, current: []const u8, branch: []const u8) ?[]const u8 {
    for (worktrees) |worktree| if (worktree.branch) |checked_out| {
        if (std.mem.eql(u8, checked_out, branch)) return worktree.path;
    };
    return if (std.mem.eql(u8, current, branch)) "" else null;
}

fn taken(a: Allocator, facts: Facts, path: []const u8) ?[]const u8 {
    if (!contains(facts.repositories, path)) return null;
    return must(a.print("{s} already holds a repository", .{path}));
}

fn hasTag(facts: Facts, tag: []const u8) bool {
    for (facts.commits) |commit| if (contains(commit.tags, tag)) return true;
    return false;
}

/// `text` without the white space around it; "" for none.
pub fn trimmed(text: ?[]const u8) []const u8 {
    return std.mem.trim(u8, text orelse "", &std.ascii.whitespace);
}

/// `text` is a year as a license names it: four digits.
fn isYear(text: []const u8) bool {
    if (text.len != 4) return false;
    for (text) |c| if (!std.ascii.isDigit(c)) return false;
    return true;
}

fn blank(text: ?[]const u8) bool {
    return trimmed(text).len == 0;
}

fn required(text: ?[]const u8) ?[]const u8 {
    return if (blank(text)) "Required" else null;
}

/// What the folder of a clone, a new repository or a new worktree says where it names another
/// person's home, as `~ada` does.
const other_home = "Enter the whole path: GitDesk reads ~ as your home folder alone";
/// What it says where it is written from `~` and the shell names no home.
const no_home = "Enter the whole path: GitDesk doesn't know your home folder";

/// The error of the folder a clone, a new repository or a new worktree is made in: it is required,
/// and where it starts with `~` it is one `Typed` reads from the person's home, `home`: git expands
/// none, and would make a folder of that name.
fn folderError(home: ?[]const u8, text: ?[]const u8) ?[]const u8 {
    if (required(text)) |why| return why;
    const path = trimmed(text);
    if (path[0] != '~') return null;
    if (!fromHome(path)) return other_home;
    return if (home == null) no_home else null;
}

/// The error of a field that holds an email address: it is required, and has an `@`.
fn emailError(text: ?[]const u8) ?[]const u8 {
    if (required(text)) |why| return why;
    return if (std.mem.findScalar(u8, text.?, '@') == null) "Not an email address" else null;
}

/// A secret is required: one of white space is one, as a password may be. A replay hands the
/// core `"•"` for a secret, so nothing but whether it is empty is read of it (ADR 0249).
/// A document is blank as a text is: it writes as nothing but white space. Its blocks are each a
/// paragraph or an opaque block of white space, or it has none: a heading, an item of a list, a
/// code block and a rule write their marks.
pub fn blankDocument(document: ?t.Document) bool {
    for ((document orelse return true).blocks) |block| {
        if (block.kind != .paragraph and block.kind != .@"opaque") return false;
        for (block.runs) |run| if (trimmed(run.text).len != 0) return false;
    }
    return true;
}

fn requiredDocument(document: ?t.Document) ?[]const u8 {
    return if (blankDocument(document)) "Required" else null;
}

fn requiredSecret(secret: ?uim.Secret) ?[]const u8 {
    const typed = secret orelse return "Required";
    return if (typed.text.len == 0) "Required" else null;
}

/// Why the row at `at` of the list of the dialog Edit Columns is refused, by the names of the rows
/// up to it without the white space around them, as the executor refuses the edit in the same
/// words (`t.stateRefusal`); null where it is not.
pub fn columnRefusal(a: Allocator, rows: []const t.WorkflowColumn, at: usize) ?[]const u8 {
    const names = must(a.alloc([]const u8, at + 1));
    for (names, rows[0 .. at + 1]) |*name, row| name.* = trimmed(row.name);
    const refusal = t.stateRefusal(names, at) orelse return null;
    return must(refusal.text(a));
}

pub fn contains(list: []const []const u8, item: []const u8) bool {
    for (list) |x| if (std.mem.eql(u8, x, item)) return true;
    return false;
}

// ---- the rules of an issue (docs/adr/0286-issues-are-an-area-of-the-window.md) ----
// What git-native-issuez refuses to write, as the issues read say it would: a title of more than
// one line, a label with a comma or a line break, a milestone that is not open, a parent that
// would make a loop or put an open issue under one that is done, and a blocker that would block
// itself, or one that blocks it.

/// What the fields of the sheet New Issue say of `v`, of the issues `read`.
fn newIssue(a: Allocator, read: t.Issues, v: t.NewIssueFields, errors: anytype) void {
    errors.title = titleError(v.title);
    for (v.labels orelse &.{}) |place| if (place >= read.labels.len) {
        errors.labels = no_such_label;
        break;
    };
    for (v.newLabels orelse &.{}) |name| if (labelError(name)) |why| {
        errors.newLabels = why;
        break;
    };
    if (idOf(v.milestone)) |id| if (openMilestone(read, id) == null) {
        errors.milestone = not_open_milestone;
    };
    if (idOf(v.parent)) |id| errors.parent = parentError(read, null, id);
    for (v.blockedBy orelse &.{}) |id| if (blockerError(a, read, null, id)) |why| {
        errors.blockedBy = why;
        break;
    };
}

pub const no_such_label = "No such label";
pub const not_open_milestone = "Not an open milestone";
pub const no_such_issue = "No such issue";

/// The error of the title of an issue: it is required, and one line.
pub fn titleError(text: ?[]const u8) ?[]const u8 {
    if (required(text)) |why| return why;
    return if (std.mem.findAny(u8, trimmed(text), "\r\n") != null) "Write the title on one line" else null;
}

/// The error of the name of a new label, which the library refuses with a comma or a line break in
/// it. One of white space alone is none, and left out.
pub fn labelError(name: []const u8) ?[]const u8 {
    return if (std.mem.findAny(u8, name, ",\r\n") != null) "A label has no comma or line break" else null;
}

/// The id a field of a milestone or of a parent holds, without the white space around it; null for
/// none.
pub fn idOf(text: ?[]const u8) ?[]const u8 {
    const id = trimmed(text);
    return if (id.len == 0) null else id;
}

/// The open milestone `id` of `read`.
pub fn openMilestone(read: t.Issues, id: []const u8) ?t.Milestone {
    for (read.milestones) |m| if (std.mem.eql(u8, m.id, id) and m.status == .open) return m;
    return null;
}

/// The place of the issue `id` in `read`.
pub fn issueIndex(read: t.Issues, id: []const u8) ?usize {
    for (read.issues, 0..) |issue, i| if (std.mem.eql(u8, issue.id, id)) return i;
    return null;
}

/// Why the issue `id` of `read` can't be the parent of the issue `of`, a new one for null, which is
/// open: it is not there, it is `of` or under it, or `of` is open and it is done or under an issue
/// that is.
pub fn parentError(read: t.Issues, of: ?[]const u8, id: []const u8) ?[]const u8 {
    const place = issueIndex(read, id) orelse return no_such_issue;
    const open = if (of) |own| if (issueIndex(read, own)) |i| read.issues[i].state == .open else true else true;
    // Up from it: not `of`, and none done where `of` is open. A loop someone else made ends.
    var up: ?usize = place;
    var steps: usize = 0;
    while (up) |i| : (steps += 1) {
        if (steps > read.issues.len) break;
        const issue = read.issues[i];
        if (of) |own| if (std.mem.eql(u8, issue.id, own)) return "Can't be under itself";
        if (open and issue.state == .closed) return "An open issue can't be under a closed one";
        up = if (issue.parent) |p| issueIndex(read, p) else null;
    }
    return null;
}

/// Why the issue `id` of `read` can't block the issue `of`, a new one for null: it is not there, it
/// is `of`, or `of` blocks it, itself or through others.
pub fn blockerError(a: Allocator, read: t.Issues, of: ?[]const u8, id: []const u8) ?[]const u8 {
    const place = issueIndex(read, id) orelse return no_such_issue;
    const own = of orelse return null;
    if (std.mem.eql(u8, id, own)) return "Can't block itself";
    // What blocks it, and what blocks those, each once.
    const seen = must(a.alloc(bool, read.issues.len));
    @memset(seen, false);
    var stack: std.ArrayList(usize) = .empty;
    must(stack.append(a, place));
    while (stack.pop()) |i| {
        if (seen[i]) continue;
        seen[i] = true;
        for (read.issues[i].blockedBy) |b| {
            if (std.mem.eql(u8, b, own)) return "It waits for this issue";
            if (issueIndex(read, b)) |next| if (!seen[next]) must(stack.append(a, next));
        }
    }
    return null;
}

const no_facts: Facts = .{
    .branch = "main",
    .branches = &.{ "main", "feature-x" },
    .repositories = &.{"/r/demo"},
    .commits = &.{},
};

test "a ref name is cleaned the way GitHub Desktop does" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("my-new-branch", sanitizeRef(a, "  my new  branch "));
    try std.testing.expectEqualStrings("a.b", sanitizeRef(a, "a...b/"));
    try std.testing.expectEqualStrings("", sanitizeRef(a, " ~^ "));
    try std.testing.expectEqualStrings("demo", lastPart("/r/demo/"));
    try std.testing.expectEqualStrings("demo", lastPart("demo"));
    try std.testing.expectEqualStrings("/r/demo", inFolder(a, null, " /r/ ", "demo"));
    try std.testing.expectEqualStrings("/demo", inFolder(a, null, "/", "demo"));
    // A path splits into the folder and the last part, which `inFolder` joins again.
    try std.testing.expectEqualStrings("/r", folderOf("/r/demo/"));
    try std.testing.expectEqualStrings("/", folderOf("/demo"));
    try std.testing.expectEqualStrings("~", folderOf("~/demo"));
    try std.testing.expectEqualStrings("", folderOf("demo"));
    try std.testing.expectEqualStrings("/r/demo", inFolder(a, null, folderOf("/r/demo"), lastPart("/r/demo")));
}

test "a squash's message is GitHub Desktop's: the summary of the commit squashed into, then the others' messages" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // As `getSquashedCommitDescription` of GitHub Desktop's tests, whitespace trimmed.
    const onto = commitWith("ontoSummary", "ontoDesc  \n");
    const others: []const t.CommitInfo = &.{
        commitWith("summary1    ", "desc1   "),
        commitWith("summary2\n", "desc2\n"),
    };
    const message = squashMessage(a, onto, others);
    try std.testing.expectEqualStrings("ontoSummary", message.summary.?);
    try std.testing.expectEqualStrings("ontoDesc\n\nsummary1\n\ndesc1\n\nsummary2\n\ndesc2", message.description.?);

    // A commit without a description is its summary; one into which commits without any are
    // squashed starts with theirs.
    const bare = commitWith("Base", null);
    const plain: []const t.CommitInfo = &.{ commitWith("One", null), commitWith("Two", "Why") };
    try std.testing.expectEqualStrings("One\n\nTwo\n\nWhy", squashMessage(a, bare, plain).description.?);
    try std.testing.expectEqualStrings("", squashMessage(a, bare, &.{}).description.?);

    // Each co-author once, at the end, whatever the case of the line that names them.
    const by_ada = "Co-authored-by: Ada <ada@example.com>";
    const paired = commitWith("Base", "Why\n\n" ++ by_ada);
    const also: []const t.CommitInfo = &.{
        commitWith("One", "co-authored-by: ada <ADA@example.com>\n"),
        commitWith("Two", "Co-Authored-By: Bo <bo@example.com>"),
    };
    try std.testing.expectEqualStrings(
        "Why\n\nOne\n\nTwo\n\n" ++ by_ada ++ "\nCo-Authored-By: Bo <bo@example.com>",
        squashMessage(a, paired, also).description.?,
    );
}

test "a commit template is cleaned up as git cleans up a message: its first line is the summary" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const message = templateMessage(a, "\n# Why:\nfeat: \t\n\n\n# What:\nWhy:  \n\n\n  - item\n\n# end\n\n");
    try std.testing.expectEqualStrings("feat:", message.summary.?);
    try std.testing.expectEqualStrings("Why:\n\n  - item", message.description.?);
    const summary_alone = templateMessage(a, "Fix: \r\n# Say what broke\n");
    try std.testing.expectEqualStrings("Fix:", summary_alone.summary.?);
    try std.testing.expectEqualStrings("", summary_alone.description.?);
    // A body right under the summary is the description.
    try std.testing.expectEqualStrings("Body", templateMessage(a, "Subject\nBody\n").description.?);
    // Comments alone are no message.
    try std.testing.expectEqualStrings("", templateMessage(a, "# Write a summary\n\n#\n").summary.?);
}

/// The names of the placeholders of `text`, each with its first byte and the byte after it.
fn expectPlaceholders(text: []const u8, expected: []const struct { u32, u32, []const u8 }) !void {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const found = placeholders(arena.allocator(), text);
    try std.testing.expectEqual(expected.len, found.len);
    for (expected, found) |want, got| {
        try std.testing.expectEqual(t.TextSpan{ .start = want[0], .end = want[1] }, got.span);
        try std.testing.expectEqualStrings(want[2], got.name);
    }
}

test "a placeholder is <#name#> on one line, at either edge of a text or within it" {
    try expectPlaceholders("<#type#>", &.{.{ 0, 8, "type" }});
    try expectPlaceholders("<#type#>(<#optional scope#>): <#description#>", &.{
        .{ 0, 8, "type" },
        .{ 9, 27, "optional scope" },
        .{ 30, 45, "description" },
    });
    try expectPlaceholders("fix: <#what#>", &.{.{ 5, 13, "what" }});
    try expectPlaceholders("<#what#> broke", &.{.{ 0, 8, "what" }});
    try expectPlaceholders("Body\n<#why#>\n", &.{.{ 5, 12, "why" }});
    // Its bytes are UTF-8's, a name of any characters.
    try expectPlaceholders("Ä <#Größe#>", &.{.{ 3, 14, "Größe" }});
    try std.testing.expectEqualStrings("type", firstPlaceholder("x <#type#> <#scope#>").?.name);
}

test "what is not closed on its line, an empty name and angle brackets alone are plain text" {
    try expectPlaceholders("<#type", &.{});
    try expectPlaceholders("fix: <#what", &.{});
    try expectPlaceholders("<#what\nbroke#>", &.{});
    try expectPlaceholders("<#what\n<#why#>", &.{.{ 7, 14, "why" }});
    try expectPlaceholders("<##>", &.{});
    try expectPlaceholders("<#>", &.{});
    try expectPlaceholders("<##> <#a#>", &.{.{ 5, 10, "a" }});
    try expectPlaceholders("<type>(<optional scope>): <description>", &.{});
    try expectPlaceholders("Co-authored-by: Ada <ada@example.org>\n#include <stdio.h>", &.{});
    // A name holds no `<#`: the later one starts the placeholder.
    try expectPlaceholders("<#a <#b#>", &.{.{ 4, 9, "b" }});
    try expectPlaceholders("#> <#a#>#>", &.{.{ 3, 8, "a" }});
    try std.testing.expectEqual(null, firstPlaceholder("<type>"));
}

test "a commit's message with a placeholder left says to fill in or remove the first" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const both = validate(a, .CommitMessageForm, no_facts, .{
        .summary = "<#type#>: <#description#>",
        .description = "<#body#>",
    });
    try std.testing.expect(!both.valid());
    try std.testing.expectEqualStrings("Fill in or remove type", both.errors.summary.?);
    try std.testing.expectEqual(null, both.errors.description);
    const body = validate(a, .CommitMessageForm, no_facts, .{ .summary = "fix: it", .description = "<#body#>" });
    try std.testing.expectEqual(null, body.errors.summary);
    try std.testing.expectEqualStrings("Fill in or remove body", body.errors.description.?);
    // An empty summary is required first; angle brackets alone are a message as any other.
    const empty = validate(a, .SquashDialog, no_facts, .{ .summary = "", .description = "<#body#>" });
    try std.testing.expectEqualStrings("Required", empty.errors.summary.?);
    try std.testing.expectEqualStrings("Fill in or remove body", empty.errors.description.?);
    const plain = validate(a, .EditCommitMessageDialog, no_facts, .{
        .summary = "fix(<scope>): it",
        .description = "Co-authored-by: Ada <ada@example.org>",
    });
    try std.testing.expect(plain.valid());
}

test "a template the settings add is named New Template, numbered after the names taken" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const none: []const t.CommitTemplate = &.{};
    try std.testing.expectEqualStrings("New Template", newName(a, "New Template", none));
    const existing: []const t.CommitTemplate = &.{
        .{ .name = "New Template", .text = "" },
        .{ .name = "new template 2", .text = "" },
        .{ .name = "Fix", .text = "" },
    };
    try std.testing.expectEqualStrings("New Template 3", newName(a, "New Template", existing));
    try std.testing.expectEqualStrings("New Template", newName(a, "New Template", existing[1..]));
}

test "a tool the person adds has an id no tool has and the settings don't name" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("custom-1", newToolId(a, &.{}, &.{}));
    const tools: []const t.CustomTool = &.{
        .{ .id = "custom-1", .name = "One" },
        .{ .id = "custom-3", .name = "Three" },
    };
    try std.testing.expectEqualStrings("custom-2", newToolId(a, tools, &.{}));
    // One removed while chosen keeps its id.
    try std.testing.expectEqualStrings("custom-4", newToolId(a, tools, &.{ "vscode", "custom-2" }));
}

test "a squash's summary is required, and one longer than 50 characters says so" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const blank_summary = validate(a, .SquashDialog, no_facts, .{ .summary = " ", .description = "Why" });
    try std.testing.expectEqualStrings("Required", blank_summary.errors.summary.?);
    const fifty_one: [51]u8 = @splat('x');
    const long = validate(a, .SquashDialog, no_facts, .{ .summary = &fifty_one, .description = "" });
    try std.testing.expect(long.valid());
    try std.testing.expectEqualStrings("Summary is longer than 50 characters", long.hints.summary.?);
}

test "a Finish of a release names its tag, and keeps a tag of that name; a feature's has none" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const unnamed: t.GitFlowFinishFields = .{ .tagName = " ", .deleteBranch = true };
    try std.testing.expect(validate(a, .GitFlowFinishDialog, no_facts, unnamed).valid());
    var release = no_facts;
    release.finishTags = true;
    const required_ = validate(a, .GitFlowFinishDialog, release, unnamed);
    try std.testing.expectEqualStrings("Required", required_.errors.tagName.?);
    const spaced = validate(a, .GitFlowFinishDialog, release, .{ .tagName = "v1 4", .deleteBranch = true });
    try std.testing.expectEqualStrings("Will be created as v1-4", spaced.hints.tagName.?);
    var tagged = commitWith("Release", null);
    tagged.tags = &.{"v1.4"};
    release.commits = &.{tagged};
    const kept = validate(a, .GitFlowFinishDialog, release, .{ .tagName = "v1.4", .deleteBranch = true });
    try std.testing.expect(kept.valid());
    try std.testing.expectEqualStrings("A tag named v1.4 already exists and is kept", kept.hints.tagName.?);
}

/// A commit of the history with a summary and a description, for the tests.
fn commitWith(summary: []const u8, description: ?[]const u8) t.CommitInfo {
    return .{ .sha = "a1", .summary = summary, .description = description, .pushed = false, .tags = &.{} };
}

test "a new worktree's branch says so where every branch is checked out" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const values: t.WorktreeFields = .{ .name = "fix", .path = "/r", .branch = "" };
    // One branch is free: nothing to say.
    try std.testing.expectEqual(null, validate(a, .AddWorktreeDialog, no_facts, values).hints.branch);
    // Each is checked out, here or in a linked worktree.
    var all_out = no_facts;
    all_out.worktrees = &.{
        .{ .path = "/r/demo", .branch = "main", .main = true },
        .{ .path = "/r/demo-review", .branch = "feature-x" },
    };
    try std.testing.expectEqualStrings(
        "Every branch is checked out in a worktree. Create a branch first.",
        validate(a, .AddWorktreeDialog, all_out, values).hints.branch.?,
    );
    // A repository of one branch, checked out here.
    var one_out = no_facts;
    one_out.branches = &.{"main"};
    try std.testing.expectEqualStrings(
        "Every branch is checked out in a worktree. Create a branch first.",
        validate(a, .AddWorktreeDialog, one_out, values).hints.branch.?,
    );
    // A repository without a branch has none to be checked out.
    var unborn = no_facts;
    unborn.branches = &.{};
    try std.testing.expectEqual(null, validate(a, .AddWorktreeDialog, unborn, values).hints.branch);
}

test "an empty field that is not touched is quiet: it says nothing, and keeps the form invalid" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var fresh = validate(a, .AddWorktreeDialog, no_facts, .{ .name = "", .path = "", .branch = "main" });
    var touched: Touched = .empty;
    touched.set(1); // the path
    quietUntouched(.AddWorktreeDialog, &fresh, touched);
    try std.testing.expectEqual(null, fresh.errors.name);
    try std.testing.expectEqual(.quiet, fresh.state(.name));
    try std.testing.expectEqualStrings("Required", fresh.errors.path.?);
    try std.testing.expect(!fresh.valid());
    // A field that holds something shows its error, touched or not, but that it is unchanged.
    var preset = validate(a, .AppSettingsDialog, no_facts, .{ .name = "Ada", .email = "ada" });
    quietUntouched(.AppSettingsDialog, &preset, .empty);
    try std.testing.expectEqualStrings("Not an email address", preset.errors.email.?);
    try std.testing.expectEqual(.valid, preset.state(.name));
}

test "no form says a name is not changed before it is edited, and every one says so after" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // Each text holds the name of the branch checked out and of the remote renamed.
    var facts = no_facts;
    facts.editedRemote = facts.branch;
    var said: std.EnumSet(M.Form) = .empty;
    inline for (@typeInfo(M.Form).@"enum".field_names) |name| {
        const form = @field(M.Form, name);
        var values = uim.typed.blank(M.FieldsOf(form));
        inline for (@typeInfo(M.FieldsOf(form)).@"struct".field_names) |field| {
            if (@TypeOf(@field(values, field)) == ?[]const u8) @field(values, field) = facts.branch;
        }
        var opened = validate(a, form, facts, values);
        quietUntouched(form, &opened, .empty);
        const edited = validate(a, form, facts, values);
        inline for (@typeInfo(M.FieldOf(form)).@"enum".field_names) |field| {
            if (@field(opened.errors, field)) |text| try std.testing.expect(!std.mem.eql(u8, text, unchanged));
            if (@field(edited.errors, field)) |text| {
                if (std.mem.eql(u8, text, unchanged)) said.insert(form);
            }
        }
    }
    try std.testing.expect(said.contains(.RenameBranchDialog));
    try std.testing.expect(said.contains(.RenameRemoteDialog));
}

test "a path is its folder and its name" {
    const nested: t.Path = .{ .path = "src/app/main.zig" };
    try std.testing.expectEqualStrings("src/app/", nested.folder().?);
    try std.testing.expectEqualStrings("main.zig", nested.name());
    const top: t.Path = .{ .path = "README.md" };
    try std.testing.expectEqual(null, top.folder());
    try std.testing.expectEqualStrings("README.md", top.name());
}

test "a form is valid when no field has an error" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const empty = validate(a, .CreateBranchDialog, no_facts, .{ .name = "" });
    try std.testing.expect(!empty.valid());
    try std.testing.expectEqualStrings("Required", empty.errors.name.?);
    const exists = validate(a, .CreateBranchDialog, no_facts, .{ .name = "feature x" });
    try std.testing.expectEqualStrings("A branch named feature-x already exists", exists.errors.name.?);
    const cleaned = validate(a, .CreateBranchDialog, no_facts, .{ .name = "hot fix" });
    try std.testing.expect(cleaned.valid());
    try std.testing.expectEqualStrings("Will be created as hot-fix", cleaned.hints.name.?);
    const same = validate(a, .RenameBranchDialog, no_facts, .{ .name = "main" });
    try std.testing.expectEqualStrings("Enter a new name", same.errors.name.?);
    const here = validate(a, .CreateRepositoryDialog, no_facts, .{ .name = "demo", .path = "/r" });
    try std.testing.expectEqualStrings("/r/demo already holds a repository", here.errors.name.?);
    // Where the name says so, and nowhere else, the dialog offers to open the repository instead.
    const cases = [_]t.CreateRepositoryFields{
        .{ .name = "demo", .path = "/r" },      .{ .name = " demo ", .path = " /r/ " },
        .{ .name = "demo", .path = "/r/demo" }, .{ .name = "demo", .path = "" },
        .{ .name = "", .path = "/r" },          .{ .name = "emo", .path = "/r/d" },
        .{ .name = "demo", .path = "/" },       .{ .name = "r/demo", .path = "/" },
    };
    for (cases) |fields| {
        const checked = validate(a, .CreateRepositoryDialog, no_facts, fields);
        const said = checked.errors.name orelse "";
        const taken_here = std.mem.endsWith(u8, said, "already holds a repository");
        try std.testing.expectEqual(taken_here, createsKnown(null, no_facts.repositories, fields));
    }
    // A path typed from `~` is read from the person's home, in what is said and in what is known.
    var at_home = no_facts;
    at_home.home = "/r/";
    for ([_][]const u8{ "~", "~/", " ~ " }) |path| {
        const fields: t.CreateRepositoryFields = .{ .name = "demo", .path = path };
        const checked = validate(a, .CreateRepositoryDialog, at_home, fields);
        try std.testing.expectEqualStrings("/r/demo already holds a repository", checked.errors.name.?);
        try std.testing.expect(createsKnown(at_home.home, at_home.repositories, fields));
        try std.testing.expect(!createsKnown(null, at_home.repositories, fields));
    }
    try std.testing.expect(addsKnown("/r", at_home.repositories, "~/demo/"));
    try std.testing.expect(!addsKnown("/r", at_home.repositories, "~"));
    try std.testing.expect(!addsKnown(null, at_home.repositories, "~/demo"));
    try std.testing.expectEqualStrings("/r/demo", wholePath(a, "/r", " ~/demo "));
    try std.testing.expectEqualStrings("~ada/demo", wholePath(a, "/r", "~ada/demo"));
    try std.testing.expectEqualStrings("/demo", inFolder(a, "/", "~", "demo"));
    const email = validate(a, .AppSettingsDialog, no_facts, .{ .name = "Ada", .email = "ada" });
    try std.testing.expectEqualStrings("email: Not an email address", errorText(a, email.errors));
    const on_it = validate(a, .RebaseDialog, no_facts, .{ .branch = "main" });
    try std.testing.expectEqualStrings("Already on main", on_it.errors.branch.?);
    // A value of one character is a value: a branch `x`, an alias `A`.
    var short = no_facts;
    short.branches = &.{ "main", "x" };
    try std.testing.expect(validate(a, .MergeDialog, short, .{ .branch = "x" }).valid());
    try std.testing.expect(validate(a, .CreateAliasDialog, no_facts, .{ .alias = "A" }).valid());
    try std.testing.expect(!validate(a, .CreateAliasDialog, no_facts, .{ .alias = " " }).valid());
}

test "a name is required of an identity, and of a repository's only where it has its own" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const welcome = validate(a, .WelcomeConfigureGit, no_facts, .{ .name = "", .email = "ada@example.com" });
    try std.testing.expectEqualStrings("Required", welcome.errors.name.?);
    const settings = validate(a, .AppSettingsDialog, no_facts, .{ .name = " ", .email = "ada@example.com" });
    try std.testing.expectEqualStrings("Required", settings.errors.name.?);
    // The global config's identity is the welcome's and the settings' to check.
    var repository: t.RemoteFields = .initial;
    try std.testing.expect(validate(a, .RepositorySettingsDialog, no_facts, repository).valid());
    repository.gitConfig = .local;
    const own = validate(a, .RepositorySettingsDialog, no_facts, repository);
    try std.testing.expectEqualStrings("Required", own.errors.name.?);
    try std.testing.expectEqualStrings("Required", own.errors.email.?);
}

test "a branch to merge or rebase onto is chosen before it is looked for" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const none = validate(a, .MergeDialog, no_facts, .{ .branch = null });
    try std.testing.expectEqualStrings("Choose a branch", none.errors.branch.?);
    const empty = validate(a, .RebaseDialog, no_facts, .{ .branch = "" });
    try std.testing.expectEqualStrings("Choose a branch", empty.errors.branch.?);
}

test "a merge or a rebase of a branch that brings nothing is not valid, and says so only in its status line" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var facts = no_facts;
    facts.branches = &.{ "main", "behind", "ahead", "uncounted" };
    facts.counts = &.{
        .{ .branch = "behind", .tip = "b1", .counts = .{ .ahead = 2, .behind = 0 } },
        .{ .branch = "ahead", .tip = "a1", .counts = .{ .ahead = 0, .behind = 1 } },
        .{ .branch = "uncounted", .tip = "u1" },
    };
    inline for (.{ .MergeDialog, .RebaseDialog }) |form| {
        var nothing = validate(a, form, facts, .{ .branch = "behind" });
        try std.testing.expectEqualStrings("main is already up to date with behind", nothing.errors.branch.?);
        quietBringsNothing(form, facts, &nothing);
        try std.testing.expect(!nothing.valid());
        try std.testing.expectEqual(.quiet, nothing.state(.branch));
        try std.testing.expect(validate(a, form, facts, .{ .branch = "ahead" }).valid());
        try std.testing.expect(validate(a, form, facts, .{ .branch = "uncounted" }).valid());
        // The current branch is never counted: its error is its own.
        var on_it = validate(a, form, facts, .{ .branch = "main" });
        quietBringsNothing(form, facts, &on_it);
        try std.testing.expectEqualStrings("Already on main", on_it.errors.branch.?);
    }
}

test "a clone needs its source and its folder, each saying so, before the folder it makes is checked" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const source = "https://example.com/ada/demo";
    const no_path = validate(a, .CloneRepositoryDialog, no_facts, .{ .source = source, .path = "" });
    try std.testing.expect(!no_path.valid());
    try std.testing.expectEqualStrings("Required", no_path.errors.path.?);
    const no_source = validate(a, .CloneRepositoryDialog, no_facts, .{ .source = "", .path = "/r" });
    try std.testing.expect(!no_source.valid());
    try std.testing.expectEqualStrings("Required", no_source.errors.source.?);
    try std.testing.expectEqual(null, no_source.errors.path);
    // The folder a clone makes is named by the last part of its source.
    const here = validate(a, .CloneRepositoryDialog, no_facts, .{ .source = source, .path = "/r" });
    try std.testing.expectEqualStrings("/r/demo already holds a repository", here.errors.path.?);
    const scp = validate(a, .CloneRepositoryDialog, no_facts, .{ .source = "git@example.com:demo.git", .path = "/r" });
    try std.testing.expectEqualStrings("/r/demo already holds a repository", scp.errors.path.?);
    // A source that leaves no name of a folder of its own is refused: git would be handed the
    // folder the person picked, or the one above it.
    const above = validate(a, .CloneRepositoryDialog, no_facts, .{ .source = "https://example.com/..", .path = "/r" });
    try std.testing.expectEqualStrings(names_no_folder, above.errors.source.?);
}

test "a clone's folder is named as GitHub Desktop's sanitizeCloneName names it" {
    try std.testing.expectEqualStrings("Hello-World", cloneName("https://github.com/octocat/Hello-World.git").?);
    try std.testing.expectEqualStrings("Hello-World", cloneName("https://github.com/octocat/Hello-World.git/").?);
    try std.testing.expectEqualStrings("Hello-World", cloneName("git@github.com:octocat/Hello-World.git").?);
    try std.testing.expectEqualStrings("demo", cloneName("git@example.com:demo.git").?);
    try std.testing.expectEqualStrings("demo", cloneName("ssh://git@example.com/ada/demo").?);
    try std.testing.expectEqualStrings("demo", cloneName(" /r/demo/.git/ ").?);
    try std.testing.expectEqualStrings("demo", cloneName("/r/demo.git").?);
    try std.testing.expectEqualStrings("otherdir", cloneName("desktop.git/../../otherdir").?);
    try std.testing.expectEqual(null, cloneName("https://example.com/.."));
    try std.testing.expectEqual(null, cloneName("example.com:"));
    try std.testing.expectEqual(null, cloneName(".git"));
}
