//! The fake git of the simulation (fake_git/) held against real git by random sequences
//! (docs/adr/index.md#0159): a sequence of
//! effects is drawn from a seed, as a session could ask for them, and a repository of the fake and
//! one of git in a sandbox (sandbox.zig) are taken through each. After every effect both must have
//! the same outcome: its result or its error by name, and then the status as the app core reads
//! it, with the history, the branches, the stash and the worktrees, or the error its read failed
//! with. Now and then a step begins or ends a cause that lasts on both sides, as the sandbox can
//! make one: a lock of the index held, the repository's folder moved away, the remote's folder
//! moved away (docs/adr/index.md#0165), so the error
//! an executor finds by looking is held against the fake's; or a `prepare-commit-msg` hook that
//! refuses a message holding a word, which git runs for each commit it makes with a message.
//!
//! The issues a repository keeps under `refs/issues/` are drawn too: each pair starts with those
//! of the fake's example, written into both, with its milestones; a step reads them,
//! writes an issue or a change of one (its title, description, labels, milestone, parent,
//! blockers, a comment, a close or a reopen), or syncs them with the remote. A write names the
//! issues and milestones each side read before it by their places in the order of the titles and
//! names, which are the same on both sides, and its result is the issues each side reads after it.
//!
//! A difference the fake keeps is named in `named`, with why. It ends its sequence, since the two
//! repositories part there, and the next starts afresh. One that is not named fails the test,
//! which prints the seed, the sequence and the step, and the sequence shortened to the steps that
//! still part them, written as `cases` holds them: a difference fixed keeps its sequence there,
//! taken before the seeds, which draw other sequences once the effects drawn change.
//!
//! A commit is compared by its summary, whether it merges and is pushed, its tags, its author's
//! name, email, time and zone, and its description: both sides write at the same second, and a
//! patch of a mailbox by the author its mail names. What it compares of neither side, and why:
//! - the shas of commits, which git makes of every byte of a commit and its trees and the fake
//!   makes up, and so a sha that a marker or a description names, said as `<sha>`; and the
//!   description of a squash merge, git's log of the commits it squashed, with their shas and
//!   dates, which the fake writes none of;
//! - the time of the last fetch, but whether there was one: git's is the clock's as it writes
//!   `FETCH_HEAD`, the fake's the world's;
//! - the progress a transfer reports, which git throttles by the clock and the fake reports none of;
//! - the ids of issues made, which git-native-issuez draws at random on git's side and from a seed
//!   on the fake's, and so the order of the issues made in one second, which is by their ids: an
//!   issue is compared by its title, which a sequence makes each its own, and named by it where
//!   another names it, and a milestone by its name (`describeIssues`);
//! - `Folder.Trash`, which moves a folder to the user's own Trash, outside the sandbox
//!   (`fake_git_test.zig` holds the fake's); `Git.Version`, which names the git of the machine the
//!   test runs on; and the effects of the saved state, the platform and the shell, which git has
//!   no part in;
//! - a clone from elsewhere than the repository's remote: the fake makes a remote with a first
//!   commit at a URL it holds none at, which a session's clone of any URL relies on, where git
//!   finds none;
//! - a folder within a working tree: the fake holds files by their paths and no folders, so the top
//!   of a working tree git finds around one, and a repository made in one, which git lists in the
//!   outer one as untracked, have nothing on the fake's side;
//! - a repository made or cloned in the folder of the sequence's repository while that is moved
//!   away, which would leave the folder no place to come back to (`fake_git_test.zig` holds it).

const std = @import("std");
const Allocator = std.mem.Allocator;
const gitdesk_app = @import("gitdesk_app");
const app_lines = gitdesk_app.lines;
const M = gitdesk_app.M;
const fake = @import("gitdesk_world.zig");
const commands = @import("fake_git/commands.zig");
const fake_issues = @import("fake_git/issues.zig");
const sandbox = @import("sandbox.zig");
const Sandbox = sandbox.Sandbox;
const t = sandbox.t;

/// The seeds the sequences are drawn from, and how many effects the sequences of each take in all.
const seeds = [_]u64{ 0x159, 2, 7 };
const budget = 300;
/// The most effects of one sequence.
const longest = 40;

/// The effects a sequence draws, each as often as its weight says: what a session asks for of a
/// repository that is open, but for the platform's and the saved state's.
const drawn = [_]struct { M.Effect, u8 }{
    .{ .@"File.Write", 8 },
    .{ .@"File.AppendLine", 1 },
    .{ .@"Git.Add", 6 },
    .{ .@"Git.ResetIndex", 1 },
    .{ .@"Git.Apply", 2 },
    .{ .@"Git.Commit", 6 },
    .{ .@"Git.ResetHard", 1 },
    .{ .@"Git.Clean", 1 },
    .{ .@"Git.RestoreFile", 1 },
    .{ .@"Git.ResetSoft", 1 },
    .{ .@"Git.UndoFirstCommit", 1 },
    .{ .@"Git.Branch", 2 },
    .{ .@"Git.Switch", 2 },
    .{ .@"Git.BranchRename", 1 },
    .{ .@"Git.BranchDelete", 1 },
    .{ .@"Git.CheckoutDetached", 1 },
    .{ .@"Git.Merge", 2 },
    .{ .@"Git.Rebase", 1 },
    .{ .@"Git.CherryPick", 1 },
    .{ .@"Git.ResetMixed", 1 },
    .{ .@"Git.Revert", 1 },
    .{ .@"Git.ResolveFile", 2 },
    .{ .@"Git.Continue", 1 },
    .{ .@"Git.Skip", 1 },
    .{ .@"Git.Abort", 1 },
    .{ .@"Git.Reorder", 1 },
    .{ .@"Git.Squash", 1 },
    .{ .@"Git.StashPush", 2 },
    .{ .@"Git.StashPop", 2 },
    .{ .@"Git.StashDrop", 1 },
    .{ .@"Git.Tag", 1 },
    .{ .@"Git.TagDelete", 1 },
    .{ .@"Git.Diff", 1 },
    .{ .@"Git.Log", 1 },
    .{ .@"Git.Compare", 1 },
    .{ .@"Git.WorktreeAdd", 1 },
    .{ .@"Git.WorktreeRemove", 1 },
    .{ .@"Git.SetRemote", 1 },
    .{ .@"Git.RenameRemote", 1 },
    .{ .@"Git.RemoveRemote", 1 },
    .{ .@"Git.Fetch", 1 },
    .{ .@"Git.Pull", 1 },
    .{ .@"Git.Push", 2 },
    .{ .@"Git.SetLocalConfig", 1 },
    .{ .@"Git.RepositorySettings", 1 },
    // A repository made, cloned or added from a folder beside the repository, in it or in a
    // linked worktree of it, and git's global config, which none of them has of its own.
    .{ .@"Git.Init", 1 },
    .{ .@"Git.Clone", 1 },
    .{ .@"Git.TopLevel", 1 },
    .{ .@"Git.Identity", 1 },
    .{ .@"Git.SetGlobalConfig", 1 },
    // The issues the repository keeps: read, written, and synced with its remote.
    .{ .@"Git.Issues", 2 },
    .{ .@"Git.CreateIssue", 2 },
    .{ .@"Git.EditIssue", 4 },
    .{ .@"Git.SyncIssues", 1 },
    .{ .@"Git.Reword", 1 },
    .{ .@"Git.SetLocalSigning", 1 },
    // Taken by a case alone: drawn, the seeds part at differences of other effects first.
    .{ .@"Git.SetParent", 0 },
    .{ .@"Git.Restack", 0 },
    .{ .@"Git.SetUpGitFlow", 0 },
    .{ .@"Git.FinishGitFlowBranch", 0 },
};

/// The files a sequence writes, and the names it gives branches and tags.
const files = [_][]const u8{ "a.txt", "b.txt", "c.txt", "x.log", "a b \"c\".txt" };
const branch_names = [_][]const u8{ "topic", "side", "main", "fix/one" };
const tag_names = [_][]const u8{ "v1", "v2", "v1" };
/// The names a sequence gives remotes, each of the one remote it has.
const remote_names = [_][]const u8{ "origin", "upstream", "fork" };
/// What a sequence names that the repository doesn't hold, now and then.
const missing_path = "missing.txt";
const missing_branch = "nope";
const missing_sha = "0123456789abcdef0123456789abcdef01234567";
const missing_issue = "b0000000-0000-4000-8000-000000000009";
/// The labels a sequence gives issues and takes from them, by the bits of a number.
const label_names = [_][]const u8{ "ui", "bug", "design" };

/// A cause that lasts, which a step begins where it is not on and ends where it is, on both sides
/// (docs/adr/index.md#0165): another git holds the
/// lock of the index, the repository's folder is gone, or the remote is; or the repository has a
/// `prepare-commit-msg` hook that refuses a message holding one of `hook_words`; or its config
/// sets `rebase.backend = apply`, so a rebase applies patches.
const Cause = enum { lock, folder, remote, hook, apply };

/// The words a hook refuses a message for, by the step that begins it: of the commits a sequence
/// makes, of a merge, a revert and the commits of a conflict.
const hook_words = [_][]const u8{ "Commit 2", "Merge", "Revert", "Change" };

/// How often a step is a cause in place of an effect: one time in this many.
const cause_odds = 12;

/// A `git am` run in a terminal, on both sides where both are at rest: its first patch doesn't
/// apply, or with `--3way` conflicts, and the one after it, if there is one, is applied, or
/// doesn't apply (docs/adr/index.md#0177).
const Mail = enum { alone, then_applied, then_not_applied };

/// How often a step that is no cause is a `git am`: one time in this many.
const mail_odds = 16;

/// Commits whose changes of a file conflict, made on both sides as a session asks for them, and
/// the command that stops at them: a revert of the older of two commits that change the file's
/// line, a reorder of the two, or a merge of a branch that changed it another way. What a random
/// sequence seldom comes to by itself, so that the steps after it are taken while a file is
/// conflicted.
const Fork = enum { revert, reorder, merge };

/// How often a step that is no cause and no `git am` makes a conflict: one time in this many.
const fork_odds = 10;

/// One drawn effect: the effect and the numbers that pick what it names from what the repository
/// holds, which each side reads from its own; or a cause that lasts begun or ended; or a `git am`;
/// or commits that conflict.
const Step = struct {
    effect: M.Effect,
    a: u8,
    b: u8,
    /// One time in eight, a value the repository doesn't hold.
    c: u8,
    cause: ?Cause = null,
    mail: ?Mail = null,
    /// Whether the `git am` runs with `--3way`: its first patch then conflicts where it can.
    three_way: bool = false,
    fork: ?Fork = null,

    fn draw(r: std.Random) Step {
        var weights: [drawn.len]u8 = undefined;
        for (&weights, drawn) |*weight, d| weight.* = d[1];
        const cause: ?Cause = if (r.uintLessThan(u8, cause_odds) == 0) r.enumValue(Cause) else null;
        const mail: ?Mail = if (cause == null and r.uintLessThan(u8, mail_odds) == 0) r.enumValue(Mail) else null;
        const at_rest = cause == null and mail == null;
        const fork: ?Fork = if (at_rest and r.uintLessThan(u8, fork_odds) == 0) r.enumValue(Fork) else null;
        return .{
            .effect = drawn[r.weightedIndex(u8, &weights)][0],
            .a = r.int(u8),
            .b = r.int(u8),
            .c = r.int(u8),
            .cause = cause,
            .mail = mail,
            .three_way = mail != null and r.boolean(),
            .fork = fork,
        };
    }

    fn other(step: Step) bool {
        return step.c % 8 == 0;
    }
};

/// What one side holds as a sequence goes, read from its status, in the order git lists it.
const View = struct {
    status: t.Status,
    /// The branches, by name.
    branches: []const []const u8,
    /// The changes, by path.
    changes: []const t.Change,
    /// The repository, and where its worktrees, the folders beside it and its remote are.
    path: []const u8,
    root: []const u8,
    url: []const u8,
    /// The diff of the change `pick` names, for a patch of lines.
    diff: ?t.LoadedDiff = null,
    /// The issues the repository keeps, by their titles, which a sequence makes each its own, and
    /// the milestones, by their names: read before a write of an issue names one, as the app core
    /// read them.
    issues: t.Issues = .{},

    /// A folder where a repository is made, cloned or found, by `n`: one of two beside the
    /// repository, which a step before may have made one in, the repository's own, or a linked
    /// worktree's.
    fn folder(view: *const View, a: Allocator, n: u8) ![]const u8 {
        switch (n % 4) {
            0, 1 => return std.fs.path.join(a, &.{ view.root, try a.print("new-{d}", .{n / 4 % 2}) }),
            2 => return view.path,
            else => {
                for (view.status.worktrees) |wt| if (!wt.main) return wt.path;
                return view.path;
            },
        }
    }

    fn sha(view: *const View, step: Step, n: u8, within: usize) []const u8 {
        if (step.other()) return missing_sha;
        const commits = view.status.commits;
        if (commits.len == 0) return missing_sha;
        return commits[n % @min(commits.len, within)].sha;
    }

    fn branch(view: *const View, step: Step, n: u8) []const u8 {
        if (step.other() or view.branches.len == 0) return missing_branch;
        return view.branches[n % view.branches.len];
    }

    /// A remote the repository has, as the app core names one; one of `remote_names`, which it
    /// may not have, where it has none or where `step` says so.
    fn remote(view: *const View, step: Step, n: u8) []const u8 {
        const remotes = view.status.remotes;
        if (step.other() or remotes.len == 0) return remote_names[n % remote_names.len];
        return remotes[n % remotes.len].name;
    }

    fn change(view: *const View, step: Step, n: u8) ?[]const u8 {
        if (step.other()) return missing_path;
        if (view.changes.len == 0) return null;
        return view.changes[n % view.changes.len].path;
    }

    /// An issue by its place among them by title, which names the same one on both sides; one
    /// that is not there where `step` says so.
    fn issue(view: *const View, step: Step, n: u8) ?[]const u8 {
        if (step.other()) return missing_issue;
        const all = view.issues.issues;
        if (all.len == 0) return null;
        return all[n % all.len].id;
    }

    /// How many times the description of the issue `issue` names by `n` was edited, as the person
    /// read it.
    fn edits(view: *const View, step: Step, n: u8) u32 {
        const all = view.issues.issues;
        if (step.other() or all.len == 0) return 0;
        return all[n % all.len].descriptionEdits;
    }

    /// A milestone by its place among them by name, or none, one time in three.
    fn milestone(view: *const View, n: u8) ?[]const u8 {
        const all = view.issues.milestones;
        if (all.len == 0 or n % 3 == 0) return null;
        return all[n % all.len].id;
    }
};

/// The labels of `label_names` that the bits of `n` pick.
fn labelsOf(a: Allocator, n: u8) ![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    for (label_names, 0..) |name, i| if (n >> @intCast(i) & 1 == 1) try out.append(a, name);
    return out.items;
}

/// `id` alone, or none for none.
fn onlyId(a: Allocator, id: ?[]const u8) ![]const []const u8 {
    return a.dupe([]const u8, if (id) |one| &.{one} else &.{});
}

/// The request of `effect` that `step` makes from what `view` holds, or null where it names
/// nothing it could.
fn requestOf(a: Allocator, comptime effect: M.Effect, view: *const View, step: Step, at: usize) !?M.RequestOf(effect) {
    const s = step;
    // git's rebase starts beside a cherry-pick or a revert that waits, and keeps it, and a squash
    // step can't amend beside it: the fake models none of that, and the app core offers none of
    // them while a pick waits.
    switch (effect) {
        .@"Git.Rebase", .@"Git.Reorder", .@"Git.Squash", .@"Git.Reword" => if (picking(view.status)) return null,
        // A merge that rebases.
        .@"Git.Merge" => if (picking(view.status) and s.b % 3 == 2) return null,
        else => {},
    }
    return switch (effect) {
        .@"File.Write" => .{
            .path = if (s.other()) ".gitignore" else files[s.a % files.len],
            .text = if (s.other()) "*.log\n" else try a.print("line {d} of {d}\n", .{ at, s.b }),
        },
        .@"File.AppendLine" => .{ .path = ".gitignore", .line = if (s.a % 2 == 0) "*.log" else files[s.b % files.len] },
        .@"Git.Add" => paths: {
            if (s.other()) break :paths .{ .paths = try a.dupe([]const u8, &.{missing_path}) };
            var paths: std.ArrayList([]const u8) = .empty;
            for (view.changes, 0..) |c, i| if (s.a >> @intCast(i % 8) & 1 == 1 or i == s.b % @max(1, view.changes.len))
                try paths.append(a, c.path);
            if (paths.items.len == 0) break :paths null;
            break :paths .{ .paths = paths.items };
        },
        .@"Git.ResetIndex" => .{ .path = if (s.a % 2 == 0) null else view.change(s, s.b) orelse return null },
        // As the app core picks lines: of a file not conflicted, while nothing waits.
        .@"Git.Apply" => patch: {
            if (view.status.operation != null) return null;
            const path = view.change(s, s.a) orelse return null;
            for (view.status.conflicts) |c| if (std.mem.eql(u8, c.path, path)) return null;
            const diff = view.diff orelse return null;
            break :patch try linePatch(a, diff, path, s.b, if (s.b % 2 == 0) .stage else .discard);
        },
        .@"Git.Commit" => .{
            .summary = try a.print("Commit {d}", .{at}),
            .description = "",
            .amend = s.a % 6 == 0,
            .allowEmpty = s.b % 9 == 0,
            .options = &.{},
        },
        .@"Git.Clean" => .{ .path = if (s.a % 2 == 0) null else view.change(s, s.b) orelse return null },
        .@"Git.RestoreFile" => .{ .path = view.change(s, s.a) orelse return null },
        // One made on the branch checked out is stacked on it, as the app core asks (ADR 0299).
        // One time in five where git-flow is set up, one git-flow's Start makes from its development
        // branch (ADR 0300).
        .@"Git.Branch" => if (view.status.gitFlow != null and s.c % 5 == 3) .{
            .name = branch_names[s.a % branch_names.len],
            .from = view.status.gitFlow.?.development,
            .parent = view.status.gitFlow.?.development,
            .gitFlow = true,
        } else .{
            .name = branch_names[s.a % branch_names.len],
            .from = if (s.b % 3 == 0) view.sha(s, s.b, 4) else null,
            .parent = if (s.b % 3 != 0 and s.c % 2 == 0 and view.status.tip == .branch) view.status.branch else null,
        },
        // git-flow on a branch of the repository, or on one it lacks, its development branch made
        // where it is missing.
        .@"Git.SetUpGitFlow" => .{
            .production = view.branch(s, s.a),
            .development = branch_names[s.b % branch_names.len],
            .prefixes = .{ .versionTag = if (s.c % 2 == 0) "v" else "" },
        },
        // A branch finished into the base the status says it has, deleted two times in three, as the
        // app core asks, but for a branch of no kind: of none the base itself. One time in two it
        // is finished as a release, into the production branch, tagged now and then by a tag there
        // already or by a branch's name, with a message or none, and the tag merged into the
        // development branch, which is not the branch.
        .@"Git.FinishGitFlowBranch" => finish: {
            const flow = view.status.gitFlow orelse return null;
            const branch = view.branch(s, s.a);
            const tag: ?t.GitFlowTag = if (s.c % 2 == 1) .{
                .name = if (s.c % 7 == 5) "side" else tag_names[(s.c / 2) % tag_names.len],
                .message = if (s.c % 3 == 0) "" else "Release",
                .into = flow.development,
            } else null;
            const base = if (tag != null) flow.production else flow.finishesInto(branch);
            if (std.mem.eql(u8, branch, base)) return null;
            if (tag != null and std.mem.eql(u8, branch, flow.development)) return null;
            break :finish .{ .branch = branch, .base = base, .tag = tag, .deleteBranch = s.b % 3 != 0 };
        },
        // A branch stacked on another, or on none, or on one the repository lacks.
        .@"Git.SetParent" => .{
            .branch = view.branch(s, s.a),
            .parent = if (s.c % 3 == 0) null else view.branch(s, s.b),
        },
        // The line of a branch, as the app core asks for it of the status, and the branch checked
        // out to check out again one time in two (ADR 0299).
        .@"Git.Restack" => restack: {
            var steps: std.ArrayList(t.RestackStep) = .empty;
            var branch = view.branch(s, s.a);
            for (view.status.branchTips) |_| {
                const tip = for (view.status.branchTips) |tip| {
                    if (std.mem.eql(u8, tip.branch, branch)) break tip;
                } else break;
                const parent = tip.parent orelse break;
                try steps.insert(a, 0, .{ .branch = branch, .parent = parent, .base = tip.base });
                branch = parent;
            }
            if (steps.items.len == 0) return null;
            const back = s.b % 2 == 0 and view.status.tip == .branch;
            break :restack .{ .steps = steps.items, .back = if (back) view.status.branch else null };
        },
        // One switch in three makes a branch of a remote's name from it, tracking it, which git
        // refuses where the name is taken (ADR 0215).
        .@"Git.Switch" => if (s.b % 3 == 0 and view.status.remoteBranches.len != 0) track: {
            const theirs = view.status.remoteBranches[s.a % view.status.remoteBranches.len];
            break :track .{
                .branch = if (s.other()) branch_names[s.a % branch_names.len] else theirs.branch,
                .track = .{ .remote = theirs.remote, .branch = theirs.branch },
            };
        } else .{ .branch = view.branch(s, s.a) },
        .@"Git.Rebase", .@"Git.Compare" => .{ .branch = view.branch(s, s.a) },
        .@"Git.BranchRename" => .{ .branch = view.branch(s, s.a), .name = branch_names[s.b % branch_names.len] },
        .@"Git.BranchDelete" => .{ .branch = view.branch(s, s.a), .deleteRemote = s.b % 2 == 0 },
        .@"Git.CheckoutDetached", .@"Git.ResetMixed", .@"Git.Revert" => .{ .sha = view.sha(s, s.a, 6) },
        // HEAD, as the app core names the commit it undoes; now and then one it isn't.
        .@"Git.UndoFirstCommit" => .{ .sha = view.sha(s, s.a, 1) },
        .@"Git.Merge" => .{
            .branch = view.branch(s, s.a),
            .strategy = @as(t.MergeStrategy, @fromBackingInt(@intCast(s.b % 3))),
        },
        .@"Git.CherryPick" => .{
            .shas = if (s.b % 2 == 0)
                try a.dupe([]const u8, &.{view.sha(s, s.b, 4)})
            else
                try a.dupe([]const u8, &.{ view.sha(s, s.b, 4), view.sha(s, s.b +% 1, 4) }),
            .branch = view.branch(s, s.a),
        },
        // A conflicted file, as the app core names one, or a file resolved, whose undo the
        // conflicts dialog offers.
        .@"Git.ResolveFile" => resolve: {
            const choice: t.ConflictChoice = @fromBackingInt(@intCast(s.b % 3));
            if (s.other()) break :resolve .{ .path = missing_path, .choice = choice };
            const conflicts = view.status.conflicts;
            const resolved = view.status.resolved;
            if (choice == .undo and resolved.len != 0 and (conflicts.len == 0 or s.a % 2 == 0))
                break :resolve .{ .path = resolved[s.a / 2 % resolved.len], .choice = choice };
            if (conflicts.len == 0) break :resolve null;
            break :resolve .{ .path = conflicts[s.a % conflicts.len].path, .choice = choice };
        },
        .@"Git.Reorder" => .{
            .shas = try a.dupe([]const u8, &.{view.sha(s, s.a, 5)}),
            .before = if (s.b % 3 == 0) null else view.sha(s, s.b, 5),
        },
        .@"Git.Squash" => .{
            .shas = try a.dupe([]const u8, &.{view.sha(s, s.a, 5)}),
            .onto = view.sha(s, s.b, 5),
            .summary = if (s.a % 7 == 0) " " else "Squashed",
            .description = if (s.b % 2 == 0) "" else "Both of them",
        },
        // HEAD's message amended, or an older commit's reworded.
        .@"Git.Reword" => .{
            .sha = view.sha(s, s.a, 5),
            .summary = if (s.a % 7 == 0) " " else "Reworded",
            .description = if (s.b % 2 == 0) "" else "Why it changed",
        },
        .@"Git.Tag" => .{ .name = tag_names[s.a % tag_names.len], .sha = view.sha(s, s.b, 5) },
        .@"Git.TagDelete" => tags: {
            var tags: std.ArrayList([]const u8) = .empty;
            for (view.status.commits) |c| try tags.appendSlice(a, c.tags);
            if (tags.items.len == 0 or s.other()) break :tags .{ .tags = try a.dupe([]const u8, &.{"v9"}) };
            break :tags .{ .tags = try a.dupe([]const u8, &.{tags.items[s.a % tags.items.len]}) };
        },
        .@"Git.Diff" => .{ .extent = .{ .plain = .{
            .working = .{ .path = view.change(s, s.a) orelse return null },
        } } },
        .@"Git.Log" => .{ .from = view.sha(s, 0, 1), .offset = s.a % 3, .limit = 5 },
        .@"Git.WorktreeAdd" => .{
            .path = try std.fs.path.join(a, &.{ view.root, try a.print("wt-{d}", .{at}) }),
            .branch = view.branch(s, s.a),
        },
        .@"Git.WorktreeRemove" => .{
            .worktree = if (view.status.worktrees.len == 0)
                return null
            else
                view.status.worktrees[s.a % view.status.worktrees.len].path,
        },
        // A remote added by one of the names, or its URL set again.
        .@"Git.SetRemote" => .{ .remote = remote_names[s.a % remote_names.len], .remoteUrl = view.url },
        .@"Git.RenameRemote" => .{ .remote = view.remote(s, s.a), .name = remote_names[s.b % remote_names.len] },
        .@"Git.RemoveRemote" => .{ .remote = view.remote(s, s.a) },
        // The repository's own identity, or none, which leaves it none at all.
        .@"Git.SetLocalConfig" => .{
            .identity = if (s.a % 3 == 0) null else .{ .name = "Ada at work", .email = "ada@work.example.com" },
        },
        // The repository's own signing, which signs nothing, or none: a key to sign with is one
        // neither side has.
        .@"Git.SetLocalSigning" => .{ .signing = if (s.a % 3 == 0) null else .{} },
        .@"Git.Init", .@"Git.TopLevel" => .{ .path = try view.folder(a, s.b) },
        .@"Git.Clone" => .{ .source = view.url, .path = try view.folder(a, s.b) },
        .@"Git.SetGlobalConfig" => switch (s.a % 3) {
            0 => .{ .key = .userName, .value = "Grace Hopper" },
            1 => .{ .key = .userEmail, .value = "grace@example.com" },
            else => .{ .key = .initDefaultBranch, .value = "trunk" },
        },
        // A fetch of the branch's remote, of a remote by its name, now and then one it lacks, or of
        // every remote.
        .@"Git.Fetch" => .{
            .branch = if (view.status.tip == .detached) null else view.status.branch,
            .remotes = switch (s.b % 4) {
                0 => .{ .named = view.remote(s, s.a) },
                1 => .all,
                else => .ofBranch,
            },
        },
        .@"Git.Pull", .@"Git.SyncIssues" => .{
            .branch = if (view.status.tip == .detached) null else view.status.branch,
        },
        // An issue of a title of the step's own, with labels, a milestone, a parent and a blocker
        // now and then, each of what the repository keeps.
        .@"Git.CreateIssue" => .{
            .title = try a.print("Issue {d}", .{at}),
            .description = if (s.a % 3 == 0) "" else try a.print("About {d}.\n\nAnd more.", .{at}),
            .labels = try labelsOf(a, s.a),
            .milestone = view.milestone(s.b),
            .parent = if (s.b % 3 == 0) view.issue(s, s.a) else null,
            .blockedBy = try onlyId(a, if (s.b % 4 == 1) view.issue(s, s.b / 4) else null),
        },
        // A change of each kind, of an issue by its place: a title of the step's own, so that the
        // titles stay apart; a description, now and then as the person read it before it was
        // edited, which fails as `Issue.Changed`.
        .@"Git.EditIssue" => .{
            .issue = view.issue(s, s.a) orelse return null,
            .change = switch (s.b % 8) {
                0 => .{ .title = try a.print("Renamed {d}", .{at}) },
                1 => .{ .description = .{
                    .text = if (s.c % 4 == 1) "" else try a.print("Text {d}.", .{at}),
                    .edits = view.edits(s, s.a) +| @intFromBool(s.c % 5 == 1),
                } },
                2 => .{ .labels = .{ .add = try labelsOf(a, s.c), .remove = try labelsOf(a, s.c >> 3) } },
                3 => .{ .milestone = .{ .id = view.milestone(s.c) } },
                4 => .{ .parent = .{ .id = if (s.c % 3 == 0) null else view.issue(s, s.c) } },
                5 => if (s.c % 2 == 0)
                    .{ .blockedBy = .{ .add = try onlyId(a, view.issue(s, s.c / 2)) } }
                else
                    .{ .blockedBy = .{ .remove = try onlyId(a, view.issue(s, s.c / 2)) } },
                6 => .{ .comment = try a.print("Comment {d}.\n\nOn two lines.", .{at}) },
                // Closed by the commit HEAD names, as a commit whose message closes it closes it.
                else => if (s.c % 3 == 2) .closedByHead else .{ .state = if (s.c % 2 == 0) .closed else .open },
            },
        },
        .@"Git.Push" => .{ .branch = view.status.branch, .kind = @as(t.PushKind, @fromBackingInt(@intCast(s.a % 2))) },
        .@"Git.ResetHard",
        .@"Git.ResetSoft",
        .@"Git.Continue",
        .@"Git.Skip",
        .@"Git.Abort",
        .@"Git.StashPush",
        .@"Git.StashPop",
        .@"Git.StashDrop",
        .@"Git.RepositorySettings",
        .@"Git.Identity",
        .@"Git.Issues",
        => {},
        else => @compileError("not drawn: " ++ @tagName(effect)),
    };
}

/// What the call of `effect` is about, as the app core names it: the folder a new repository, a
/// clone or the top of a working tree is sought in, git's global config, or the repository at
/// `path`.
fn subjectOf(comptime effect: M.Effect, request: M.RequestOf(effect), path: []const u8) t.Subject {
    return switch (effect) {
        .@"Git.Init", .@"Git.Clone", .@"Git.TopLevel" => .{ .repository = request.path },
        .@"Git.Identity", .@"Git.SetGlobalConfig" => .{ .globalConfig = true },
        else => .{ .repository = path },
    };
}

/// Whether a cherry-pick or a revert waits in the repository `st` is the status of.
fn picking(st: t.Status) bool {
    return st.operation == .cherryPick or st.operation == .revert;
}

/// `path` with `root`, where each side keeps its folders, said as `<root>`.
fn underRoot(a: Allocator, root: []const u8, path: []const u8) ![]const u8 {
    if (!std.mem.startsWith(u8, path, root)) return path;
    return std.mem.concat(a, u8, &.{ "<root>", path[root.len..] });
}

/// The patch of the `n`-th changed line of `diff`, of the file at `path`, as the app core builds
/// one from lines picked in the gutter.
fn linePatch(a: Allocator, diff: t.LoadedDiff, path: []const u8, n: u8, action: t.PatchAction) !?t.Patch {
    const all = app_lines.flat(a, diff.hunks);
    var changed: usize = 0;
    for (all) |line| changed += @intFromBool(line.kind != .context);
    if (changed == 0) return null;
    const picks = try a.alloc(bool, all.len);
    var k = n % changed;
    for (all, picks) |line, *pick| {
        pick.* = false;
        if (line.kind == .context) continue;
        if (k == 0) pick.* = true;
        k -%= 1;
    }
    const hunks = switch (action) {
        .stage => app_lines.stagePatch(a, diff.hunks, picks),
        .discard => app_lines.discardPatch(a, diff.hunks, picks),
    };
    const patch_files = try a.alloc(t.FilePatch, 1);
    patch_files[0] = .{ .path = path, .hunks = hunks };
    return .{ .files = patch_files, .action = action };
}

/// How an effect ended, as the app core tells it: by its result, or by its error's name. Why it
/// failed is printed, and differs.
const Ended = union(enum) {
    result: []const u8,
    failed: struct { name: M.Error, cause: []const u8 },
};

/// What one side said after an effect: how it ended and the status after it, each in words.
const Said = struct {
    ended: Ended,
    status: []const u8,
};

/// The status a side read after a step, or the error its read failed with, as while the folder
/// of the repository is gone.
const Read = union(enum) {
    status: t.Status,
    failed: M.Error,

    fn describe(read: Read, a: Allocator) ![]const u8 {
        return switch (read) {
            .status => |s| describeStatus(a, s),
            .failed => |name| std.fmt.allocPrint(a, "the status failed with {t}\n", .{name}),
        };
    }
};

/// The status as the app core reads it, in words that the two sides must agree on: what git says
/// of commits but their shas, which differ, and the time of the last fetch.
fn describeStatus(a: Allocator, s: t.Status) ![]const u8 {
    var out: std.Io.Writer.Allocating = .init(a);
    const w = &out.writer;
    try w.print("{t} {s}, default {s}\n", .{ s.tip, s.branch, s.defaultBranch });
    try w.writeAll("branches:");
    for (try sorted(a, s.branches)) |b| try w.print(" {s}", .{b});
    try w.writeAll("\npublished:");
    for (try sorted(a, s.published)) |b| try w.print(" {s}", .{b});
    // The branches stacked on others, with the commits of their parents they lack (ADR 0299).
    try w.writeAll("\nstacked:");
    for (try sorted(a, s.branches)) |b| for (s.branchTips) |tip| {
        if (!std.mem.eql(u8, tip.branch, b)) continue;
        if (tip.parent) |parent| try w.print(" {s} on {s} behind {d},", .{ b, parent, tip.behindParent });
    };
    try w.print("\nremote {any} {?s}, ahead {d}, behind {d}, fetched {any}\n", .{
        s.remote, s.remoteName, s.ahead, s.behind, s.lastFetched != null,
    });
    // The remotes' branches in their order, each with whether HEAD names it and who tracks it.
    try w.writeAll("remote branches:");
    for (s.remoteBranches) |b| try w.print(" {s}/{s}{s} by {?s},", .{
        b.remote, b.branch, if (b.head) " (HEAD)" else "", b.trackedBy,
    });
    // The remotes, each with the last part of its URL, which is somewhere else on each side, and
    // the branches that track it.
    try w.writeAll("\nremotes:");
    for (s.remotes) |r| {
        try w.print(" {s} at {?s} by", .{ r.name, if (r.url) |url| std.fs.path.basename(url) else null });
        for (r.trackedBy) |b| try w.print(" {s}", .{b});
        try w.writeByte(',');
    }
    try w.writeByte('\n');
    try w.writeAll("changes:");
    for (try sortedChanges(a, s.changes)) |c| try w.print(" {t} {s},", .{ c.kind, c.path });
    try w.print("\nstash {any}:", .{s.stash});
    for (s.stashFiles) |c| try w.print(" {t} {s},", .{ c.kind, c.path });
    // The branches the sides are named by, on a line of their own: the line of the operation is
    // what a named difference reads.
    try w.print("\nrebased {?s}, merged {?s}", .{ s.rebasedBranch, s.mergedBranch });
    try w.print("\noperation {?t}{s}{s}, patch {?s}, conflicts:", .{
        s.operation,
        if (s.editing) " at an edit" else "",
        if (s.patchNotApplied) " at a patch not applied" else "",
        s.patch,
    });
    // Each with what the head side and the incoming side did to it, and the conflicts its markers
    // mark.
    const conflicts = try a.dupe(t.Conflict, s.conflicts);
    std.mem.sort(t.Conflict, conflicts, {}, conflictByPath);
    for (conflicts) |c| try w.print(" {s} ({t} by head, {t} incoming, {?d} marked)", .{
        c.path, c.head, c.incoming, c.marked,
    });
    // The files resolved that git holds the conflict of, in git's order.
    try w.writeAll("\nresolved:");
    for (s.resolved) |path| try w.print(" {s},", .{path});
    try w.print("\n{d} commits:\n", .{s.totalCommits});
    for (s.commits) |c| try describeCommit(w, a, c);
    try w.writeAll("worktrees:");
    for (s.worktrees) |wt| try w.print(" {s}{s}", .{ if (wt.main) "main " else "", wt.branch orelse "(detached)" });
    try w.writeByte('\n');
    return out.written();
}

/// A commit in words: its summary, whether it merges and is pushed, its tags, who wrote it and
/// when, and its description, a sha in it said as `<sha>`.
fn describeCommit(w: *std.Io.Writer, a: Allocator, c: t.CommitInfo) !void {
    const summary = try withoutUrl(a, c.summary);
    try w.print("  {s}{s}{s}", .{ summary, if (c.merge) " (merge)" else "", if (c.pushed) " (pushed)" else "" });
    for (try sorted(a, c.tags)) |tag| try w.print(" [{s}]", .{tag});
    if (c.author) |who| try w.print(" by {s} <{s}> at {d} {d}", .{ who.name, who.email, who.time, who.offset });
    // A squash merge's description is git's log of the commits it squashed, which the fake writes
    // none of.
    const squashed = std.mem.eql(u8, c.summary, "Squashed commit of the following:");
    if (c.description) |text| if (!squashed) try w.print("\n    {s}", .{try withoutShas(a, text)});
    try w.writeByte('\n');
}

/// `text` with each run of seven or more hexadecimal digits said as `<sha>`.
fn withoutShas(a: Allocator, text: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < text.len) {
        var j = i;
        while (j < text.len and std.ascii.isHex(text[j])) j += 1;
        if (j - i >= 7) {
            try out.appendSlice(a, "<sha>");
        } else try out.appendSlice(a, text[i..@max(j, i + 1)]);
        i = @max(j, i + 1);
    }
    return out.items;
}

/// `summary` with the URL a pull's merge message names said as `<remote>`: each side's remote is
/// somewhere else.
fn withoutUrl(a: Allocator, summary: []const u8) ![]const u8 {
    if (!std.mem.startsWith(u8, summary, "Merge branch '")) return summary;
    const of = std.mem.find(u8, summary, "' of ") orelse return summary;
    const start = of + "' of ".len;
    const end = std.mem.find(u8, summary[start..], " into ") orelse summary.len - start;
    return std.mem.concat(a, u8, &.{ summary[0..start], "<remote>", summary[start + end ..] });
}

/// The result of `effect` in words, as far as the fake models it, with the paths under `root`
/// said from there.
fn describeResult(a: Allocator, comptime effect: M.Effect, result: M.ResultOf(effect), root: []const u8) ![]const u8 {
    var out: std.Io.Writer.Allocating = .init(a);
    const w = &out.writer;
    switch (effect) {
        .@"Git.Init", .@"Git.TopLevel" => try w.print("at {s}", .{try underRoot(a, root, result.path)}),
        .@"Git.RepositorySettings" => {
            const url = if (result.remoteUrl) |url| try underRoot(a, root, url) else null;
            try w.print("origin {?s}, ignored \"{s}\", ", .{ url, result.ignored });
            if (result.identity) |who| try w.print("{s} <{s}>", .{ who.name, who.email }) else try w.writeAll("no one");
            if (result.signing) |signing| try w.print(", signs commits {}, tags {}, with {?s}", .{
                signing.commits,
                signing.tags,
                if (signing.key) |key| key.id else null,
            });
        },
        .@"Git.Identity" => {
            if (result.identity) |who| try w.print("{s} <{s}>", .{ who.name, who.email }) else try w.writeAll("no one");
            try w.print(", new repositories on {?s}", .{result.defaultBranch});
        },
        // Each line, as the executor read it from git's patch.
        .@"Git.Diff" => {
            try w.print("{t}{s}{s}\n", .{
                result.content,
                if (result.notUtf8) ", not UTF-8" else "",
                if (result.onlyWhitespace) ", only white space" else "",
            });
            for (result.hunks) |hunk| {
                try w.print("{s}{s}{s}\n", .{
                    hunk.header,
                    if (hunk.growsUp) " (grows up)" else "",
                    if (hunk.growsDown) " (grows down)" else "",
                });
                for (hunk.lines) |line| try w.print("{c}{s} {?d} {?d}{s}\n", .{
                    @as(u8, switch (line.kind) {
                        .context => ' ',
                        .added => '+',
                        .removed => '-',
                    }),
                    try markerWithoutSha(a, line.text),
                    line.oldLine,
                    line.newLine,
                    if (line.noNewline) " (no line end)" else "",
                });
            }
        },
        .@"Git.Log" => {
            try w.print("{d} commits:\n", .{result.total});
            for (result.commits) |c| try describeCommit(w, a, c);
        },
        .@"Git.Compare" => {
            try w.writeAll("ahead:\n");
            for (result.ahead) |c| try describeCommit(w, a, c);
            try w.writeAll("behind:\n");
            for (result.behind) |c| try describeCommit(w, a, c);
        },
        .@"Git.Issues" => try describeIssues(w, a, result),
        else => if (comptime M.ResultOf(effect) == t.RemoteEnd) if (result.prompt) |prompt| {
            try w.print("git asked: {any}", .{prompt});
        },
    }
    return out.written();
}

/// The issues read, in words the two sides must agree on: the counts of those not pushed and not
/// merged, the labels and the workflow states, the milestones by their names, and each issue by its
/// title, in the order of the titles, which a sequence makes each its own: its state, labels,
/// milestone by its name, parent and blockers by their titles, workflow state, author, description
/// with how often it was edited, and its comments. No id, which git-native-issuez draws at random
/// on git's side and from the seed on the fake's, and so not the order of the issues made in one
/// second, which is by their ids.
fn describeIssues(w: *std.Io.Writer, a: Allocator, read: t.Issues) !void {
    const names = struct {
        fn issue(of: t.Issues, id: []const u8) []const u8 {
            for (of.issues) |each| if (std.mem.eql(u8, each.id, id)) return each.title;
            return "(not there)";
        }
        fn milestone(of: t.Issues, id: ?[]const u8) ?[]const u8 {
            const one = id orelse return null;
            for (of.milestones) |m| if (std.mem.eql(u8, m.id, one)) return m.name;
            return "(not there)";
        }
    };
    try w.print("{d} not pushed, {d} unmerged\nlabels:", .{ read.notPushed, read.unmerged });
    for (read.labels) |label| try w.print(" {s}", .{label});
    try w.writeAll("\nworkflow states:");
    for (read.workflowStates) |state| try w.print(" {s}", .{state});
    try w.writeAll("\nmilestones:");
    for (read.milestones) |m| try w.print(" {s} ({t}, {d} of {d}),", .{ m.name, m.status, m.done, m.total });
    try w.writeByte('\n');
    for ((try byTitle(a, read)).issues) |issue| {
        try w.print("  {s}: {t}, labels", .{ issue.title, issue.state });
        for (issue.labels) |place| try w.print(" {s}", .{read.labels[place]});
        try w.print(", milestone {?s}, parent {?s}, blocked by", .{
            names.milestone(read, issue.milestone),
            if (issue.parent) |id| names.issue(read, id) else null,
        });
        var blockers: std.ArrayList([]const u8) = .empty;
        for (issue.blockedBy) |id| try blockers.append(a, names.issue(read, id));
        for (try sorted(a, blockers.items)) |title| try w.print(" {s},", .{title});
        const who = issue.author;
        try w.print(" workflow {?s}, by {s} <{s}> at {d} {d}, {d} edits\n    {s}\n", .{
            if (issue.workflow) |place| read.workflowStates[place] else null,
            who.name,
            who.email,
            who.time,
            who.offset,
            issue.descriptionEdits,
            issue.description,
        });
        for (issue.comments) |c| try w.print("    by {s} <{s}> at {d} {d}: {s}\n", .{
            c.author.name, c.author.email, c.author.time, c.author.offset, c.text,
        });
    }
}

/// `read` with its issues in the order of their titles.
fn byTitle(a: Allocator, read: t.Issues) !t.Issues {
    var out = read;
    const issues = try a.dupe(t.Issue, read.issues);
    std.mem.sort(t.Issue, issues, {}, issueByTitle);
    out.issues = issues;
    return out;
}

fn issueByTitle(_: void, x: t.Issue, y: t.Issue) bool {
    return std.mem.lessThan(u8, x.title, y.title);
}

/// `line`, where it is git's marker after the side of a commit picked, with the commit's sha said
/// as `<sha>`: each side's commits have shas of their own.
fn markerWithoutSha(a: Allocator, line: []const u8) ![]const u8 {
    if (!std.mem.startsWith(u8, line, ">>>>>>> ")) return line;
    var out: std.ArrayList(u8) = .empty;
    var words = std.mem.splitScalar(u8, line, ' ');
    var first = true;
    while (words.next()) |word| {
        if (!first) try out.append(a, ' ');
        first = false;
        const hex = word.len >= 7 and for (word) |c| {
            if (!std.ascii.isHex(c)) break false;
        } else true;
        try out.appendSlice(a, if (hex) "<sha>" else word);
    }
    return out.items;
}

fn sorted(a: Allocator, list: []const []const u8) ![]const []const u8 {
    const copy = try a.dupe([]const u8, list);
    std.mem.sort([]const u8, copy, {}, lessThan);
    return copy;
}

fn sortedChanges(a: Allocator, list: []const t.Change) ![]const t.Change {
    const copy = try a.dupe(t.Change, list);
    std.mem.sort(t.Change, copy, {}, byPath);
    return copy;
}

fn lessThan(_: void, x: []const u8, y: []const u8) bool {
    return std.mem.lessThan(u8, x, y);
}

fn byPath(_: void, x: t.Change, y: t.Change) bool {
    return std.mem.lessThan(u8, x.path, y.path);
}

fn conflictByPath(_: void, x: t.Conflict, y: t.Conflict) bool {
    return std.mem.lessThan(u8, x.path, y.path);
}

/// Where the two sides of a sequence part: the effect, what each said, and what each said before.
const Parted = struct {
    step: Step,
    /// The place of the step in its sequence.
    at: usize,
    fake: Said,
    real: Said,
    fake_before: []const u8,
    real_before: []const u8,
};

/// A difference the fake keeps, and why.
const Named = struct {
    why: []const u8,
    holds: *const fn (p: *const Parted) bool,
};

/// The differences the fake keeps from git, each with why. One ends its sequence.
const named: []const Named = &.{};

test "no difference is named of a command that stops at a conflict on one side alone" {
    const status = "on main, default main\noperation null, patch null, conflicts:\n1 commits:\n  Add a\n";
    const merging = "on main, default main\noperation merge, patch null, conflicts: a.txt\n1 commits:\n  Add a\n";
    const parted: Parted = .{
        .step = .{ .effect = .@"Git.Merge", .a = 0, .b = 0, .c = 1 },
        .at = 1,
        .fake = .{ .ended = .{ .result = "" }, .status = status },
        .real = .{ .ended = .{ .result = "" }, .status = merging },
        .fake_before = status,
        .real_before = status,
    };
    try std.testing.expectEqual(null, nameOf(&parted));
}

/// Did the effect end the same on both sides: with the same result, or with an error of the same
/// name?
fn sameEnd(p: *const Parted) bool {
    return switch (p.fake.ended) {
        .result => |text| p.real.ended == .result and std.mem.eql(u8, text, p.real.ended.result),
        .failed => |failed| p.real.ended == .failed and p.real.ended.failed.name == failed.name,
    };
}

fn nameOf(p: *const Parted) ?usize {
    for (named, 0..) |n, i| if (n.holds(p)) return i;
    return null;
}

/// A repository of each side, made for one sequence.
const Pair = struct {
    s: *Sandbox,
    app: *gitdesk_app.App,
    world: fake.World,
    /// The fake's repository, and git's, by path.
    fake_path: []const u8,
    real_path: []const u8,
    /// git's repository, by its folder in the sandbox.
    real_name: []const u8,
    real_url: []const u8,
    /// Where git's side keeps the repository, its remote and the folders beside them.
    real_root: []const u8,

    const fake_root = "/fake";
    const fake_url = "/fake/remote.git";

    fn init(pair: *Pair, s: *Sandbox, app: *gitdesk_app.App, number: usize) !void {
        const a = s.arena();
        pair.* = .{
            .s = s,
            .app = app,
            .world = try .init(std.testing.allocator, app, null),
            .fake_path = "/fake/work",
            .real_path = undefined,
            .real_name = undefined,
            .real_url = undefined,
            .real_root = try s.path(try a.print("seq-{d}", .{number})),
        };
        errdefer pair.world.deinit();
        // Each repository has an identity of its own, and git's global config has none. git
        // takes one only from its config, as the fake does: it would guess one from the system.
        pair.world.identity = null;
        try s.write(sandbox.global_config, "[init]\n\tdefaultBranch = main\n");
        const repo = try pair.world.addRepository(pair.fake_path);
        repo.local_identity = .{ .name = "Ada Lovelace", .email = "ada@example.com" };
        const name = try a.print("seq-{d}/work", .{number});
        pair.real_path = try s.init(name);
        pair.real_name = name;
        _ = try s.git(name, &.{ "config", "user.useConfigOnly", "true" });
        _ = try s.git(name, &.{ "commit", "--quiet", "--allow-empty", "-m", "Initial commit" });
        // The remote is there, empty, before a step names it.
        const remote = try a.print("seq-{d}/remote.git", .{number});
        _ = try s.git("", &.{ "init", "--quiet", "--bare", remote });
        _ = try pair.world.makeRemote(fake_url);
        pair.real_url = try s.path(remote);
        // Both keep the issues and milestones of the fake's example, with the same ids of issues,
        // whatever steps a sequence holds, so that one shortened starts as it did. The fake's new
        // ones have ids drawn from the pair's number.
        const store = try fake_issues.empty(pair.world.w(), number);
        var sim = try fake_issues.open(pair.world.w(), store);
        try fake_issues.writeExample(@import("issuez").GitSim, pair.world.w(), &sim);
        try sim.commit();
        try s.writeIssues(pair.real_path);
        repo.git.issues = store;
    }

    /// The issues of the fake's repository, as the app core read them to name one: none where the
    /// read fails.
    fn fakeIssues(pair: *Pair, a: Allocator) !t.Issues {
        return pair.world.perform(a, .@"Git.Issues", pair.fake_path, {}) catch |e| switch (e) {
            error.Failed => .{},
            else => |other| return other,
        };
    }

    /// The issues of git's repository, as the app core read them to name one: none where the read
    /// fails.
    fn realIssues(pair: *Pair) !t.Issues {
        return pair.s.call(.@"Git.Issues", pair.real_path, {}) catch |e| switch (e) {
            error.OpFailed => .{},
            else => |other| return other,
        };
    }

    /// The issues of each side in words, as `describeIssues` says them, or the error its read
    /// failed with.
    fn issuesSaid(pair: *Pair, a: Allocator) ![2][]const u8 {
        var fake_out: std.Io.Writer.Allocating = .init(a);
        if (pair.world.perform(a, .@"Git.Issues", pair.fake_path, {})) |read|
            try describeIssues(&fake_out.writer, a, read)
        else |e| switch (e) {
            error.Failed => try fake_out.writer.print("the issues failed with {t}\n", .{pair.world.failed_with}),
            else => |other| return other,
        }
        var real_out: std.Io.Writer.Allocating = .init(a);
        if (pair.s.call(.@"Git.Issues", pair.real_path, {})) |read|
            try describeIssues(&real_out.writer, a, read)
        else |e| switch (e) {
            error.OpFailed => try real_out.writer.print("the issues failed with {t}\n", .{pair.s.failure.?.name}),
            else => |other| return other,
        }
        return .{ fake_out.written(), real_out.written() };
    }

    fn deinit(pair: *Pair) void {
        pair.world.deinit();
    }

    fn fakeView(pair: *Pair, a: Allocator, st: t.Status) !View {
        return view(a, st, pair.fake_path, fake_root, fake_url);
    }

    fn realView(pair: *Pair, a: Allocator, st: t.Status) !View {
        return view(a, st, pair.real_path, pair.real_root, pair.real_url);
    }

    /// The status of the repository at `path` on the fake's side, as `Git.Status` reads it.
    fn readFakeAt(pair: *Pair, a: Allocator, path: []const u8) !Read {
        const st = pair.world.perform(a, .@"Git.Status", path, sandbox.readIn(path)) catch |e| switch (e) {
            error.Failed => return .{ .failed = pair.world.failed_with },
            else => |other| return other,
        };
        return .{ .status = st };
    }

    /// The status of the repository at `path` on git's side, as `Git.Status` reads it.
    fn readRealAt(pair: *Pair, path: []const u8) !Read {
        const st = pair.s.status(path) catch |e| switch (e) {
            error.OpFailed => return .{ .failed = pair.s.failure.?.name },
            else => |other| return other,
        };
        return .{ .status = st };
    }

    /// The status of the fake's repository, as `Git.Status` reads it.
    fn readFake(pair: *Pair, a: Allocator) !Read {
        return pair.readFakeAt(a, pair.fake_path);
    }

    /// The status of git's repository, as `Git.Status` reads it.
    fn readReal(pair: *Pair) !Read {
        return pair.readRealAt(pair.real_path);
    }

    /// Begins `cause` on both sides where it is not on, and ends it where it is: an empty
    /// `index.lock` written in git's folder of the repository, or deleted; the folder of the
    /// repository moved away, or back; the remote's folder moved away, or back; a hook that
    /// refuses the word `n` picks of `hook_words` written, or deleted; `rebase.backend = apply`
    /// set in the repository's config, or unset.
    fn toggle(pair: *Pair, cause: Cause, n: u8) !void {
        const a = pair.s.arena();
        const io = pair.s.io;
        const cwd = std.Io.Dir.cwd();
        const repo = pair.world.find(pair.fake_path).?;
        switch (cause) {
            // No git takes a lock in a folder that is gone.
            .lock => if (repo.away == null) {
                repo.locked = !repo.locked;
                const lock = try std.fs.path.join(a, &.{ pair.real_path, ".git", "index.lock" });
                if (repo.locked)
                    try cwd.writeFile(io, .{ .sub_path = lock, .data = "" })
                else
                    try cwd.deleteFile(io, lock);
            },
            // The linked worktrees keep their folders, whose git folders went with the repository's,
            // as after it went to the trash.
            .folder => {
                repo.away = if (repo.away == null) .gone else null;
                for (repo.worktrees.items) |linked| if (pair.world.find(linked)) |tree| {
                    tree.away = if (repo.away == null) null else .not_repository;
                };
                const away = try std.mem.concat(a, u8, &.{ pair.real_path, ".away" });
                if (repo.away != null)
                    try cwd.rename(pair.real_path, cwd, away, io)
                else
                    try cwd.rename(away, cwd, pair.real_path, io);
            },
            .remote => {
                pair.world.remote_trouble = if (pair.world.remote_trouble == null) .unreachable_host else null;
                const away = try std.mem.concat(a, u8, &.{ pair.real_url, ".away" });
                if (pair.world.remote_trouble != null)
                    try cwd.rename(pair.real_url, cwd, away, io)
                else
                    try cwd.rename(away, cwd, pair.real_url, io);
            },
            // Written in a folder that is there.
            .hook => if (repo.away == null) {
                const hook = try std.fs.path.join(a, &.{ pair.real_name, ".git", "hooks", "prepare-commit-msg" });
                if (repo.git.hook_refuses == null) {
                    const word = hook_words[n % hook_words.len];
                    repo.git.hook_refuses = word;
                    try pair.s.writeScript(hook, try a.print(
                        "grep -v '^#' \"$1\" | grep -q '{s}' && {{ echo 'the hook says no' >&2; exit 1; }}\nexit 0",
                        .{word},
                    ));
                } else {
                    repo.git.hook_refuses = null;
                    try pair.s.remove(hook);
                }
            },
            .apply => if (repo.away == null) {
                repo.rebase_applies = !repo.rebase_applies;
                if (repo.rebase_applies)
                    _ = try pair.s.git(pair.real_name, &.{ "config", "rebase.backend", "apply" })
                else
                    _ = try pair.s.git(pair.real_name, &.{ "config", "--unset", "rebase.backend" });
            },
        }
    }

    /// Runs a `git am` of the patches `mail` names on both sides, where both are at rest and the
    /// index holds what HEAD has, as git asks: on git's side of a mailbox written for it, the
    /// `at`-th step's. Its first patch changes a file no repository has, or, with `three_way`, the
    /// first line of a file HEAD has and the working tree doesn't change, from a text the
    /// repository holds that has another first line: its merge conflicts. The second adds a file
    /// of the step's own, or changes `absent.txt`. Whether it ran.
    fn mailIn(pair: *Pair, a: Allocator, mail: Mail, three_way: bool, at: usize) !bool {
        const repo = pair.world.find(pair.fake_path).?;
        const fake_rests = repo.operation == null and repo.conflicts.items.len == 0 and
            repo.staged.items.len == 0 and repo.partly.items.len == 0 and repo.away == null and !repo.locked;
        if (!fake_rests) return false;
        var terminal: sandbox.exec.git.Run = .{
            .git = &pair.s.executors.shared.git,
            .io = pair.s.io,
            .arena = a,
            .cwd = pair.real_path,
            .env = &pair.s.harness_env,
        };
        const real = try pair.s.status(pair.real_path);
        if (real.operation != null or !try terminal.succeeds(&.{ "diff-index", "--cached", "--quiet", "HEAD", "--" }))
            return false;
        const added = try a.print("patched-{d}.txt", .{at});
        var first: fake.Patch = .{
            .subject = try a.print("Change absent.txt by mail {d}", .{at}),
            .does = .notApplied,
            .path = "absent.txt",
            .author = mail_author,
        };
        var first_diff = try absentDiff(a, first.path);
        if (three_way) if (try pair.conflictingFile(a)) |path| {
            const ours = (try pair.world.headText(a, repo, path)).?;
            const base = try withFirstLine(a, ours, try a.print("base of mail {d}", .{at}));
            const theirs = try withFirstLine(a, ours, try a.print("mail {d}", .{at}));
            // git merges from a text it holds: the patch's first.
            const base_file = try a.print("mail-{d}.base", .{at});
            try pair.s.write(base_file, base);
            const theirs_file = try a.print("mail-{d}.theirs", .{at});
            try pair.s.write(theirs_file, theirs);
            const written = try terminal.out(&.{ "hash-object", "-w", try pair.s.path(base_file) });
            const from = std.mem.trim(u8, written, "\n");
            const to = std.mem.trim(u8, try terminal.out(&.{ "hash-object", try pair.s.path(theirs_file) }), "\n");
            first = .{
                .subject = try a.print("Change {s} by mail {d}", .{ path, at }),
                .does = .conflicts,
                .path = path,
                .before = base,
                .after = theirs,
                .author = mail_author,
            };
            first_diff = try firstLineDiff(a, path, from, to, base, theirs);
        };
        const second: ?fake.Patch = switch (mail) {
            .alone => null,
            .then_applied => .{
                .subject = try a.print("Add {s} by mail", .{added}),
                .does = .adds,
                .path = added,
                .author = mail_author,
            },
            .then_not_applied => .{
                .subject = try a.print("Change absent.txt again by mail {d}", .{at}),
                .does = .notApplied,
                .path = "absent.txt",
                .author = mail_author,
            },
        };
        var mbox: std.Io.Writer.Allocating = .init(a);
        const total: usize = if (second == null) 1 else 2;
        try mailPatch(&mbox.writer, 1, total, first.subject, first_diff);
        if (second) |patch| try mailPatch(&mbox.writer, 2, total, patch.subject, if (patch.does == .adds)
            try addsDiff(a, patch.path)
        else
            try absentDiff(a, patch.path));
        const name = try a.print("mail-{d}.mbox", .{at});
        try pair.s.write(name, mbox.written());
        // git stops at the first patch, which doesn't apply or conflicts.
        const args: []const []const u8 = if (three_way)
            &.{ "am", "--quiet", "--3way", try pair.s.path(name) }
        else
            &.{ "am", "--quiet", try pair.s.path(name) };
        _ = try terminal.exec(args);
        // git applies no patch where it knows no one to commit it as.
        pair.world.identified(repo) catch |e| switch (e) {
            error.Failed => return true,
            else => |other| return other,
        };
        var patches: std.ArrayList(fake.Patch) = .empty;
        try patches.append(a, first);
        if (second) |patch| try patches.append(a, patch);
        commands.amIn(&pair.world, repo, patches.items) catch |e| switch (e) {
            error.Failed => {},
            else => |other| return other,
        };
        if (repo.operation == .am and repo.conflicts.items.len != 0) mails_conflicted += 1;
        return true;
    }

    /// The first of `files` that HEAD of the fake's repository has, of a text that ends in a line
    /// end, and that the working tree doesn't change: one a patch of its first line merges with.
    fn conflictingFile(pair: *Pair, a: Allocator) !?[]const u8 {
        const repo = pair.world.find(pair.fake_path).?;
        for (files) |path| {
            const text = try pair.world.headText(a, repo, path) orelse continue;
            if (text.len == 0 or text[text.len - 1] != '\n') continue;
            for (repo.changes.items) |change| {
                if (std.mem.eql(u8, change.path, path)) break;
            } else return path;
        }
        return null;
    }

    fn view(a: Allocator, st: t.Status, path: []const u8, root: []const u8, url: []const u8) !View {
        return .{
            .status = st,
            .branches = try sorted(a, st.branches),
            .changes = try sortedChanges(a, st.changes),
            .path = path,
            .root = root,
            .url = url,
        };
    }

    /// Takes both sides through `step`. Null where the step names nothing either side could.
    fn take(pair: *Pair, a: Allocator, step: Step, at: usize, fake_view: *View, real_view: *View) !?[2]Ended {
        inline for (drawn) |d| if (d[0] == step.effect) {
            const effect = d[0];
            if (effect == .@"Git.Apply") {
                // The diff of the change the patch is of, as the app core read it to pick lines.
                fake_view.diff = try pair.fakeDiff(a, fake_view, step);
                real_view.diff = try pair.realDiff(a, real_view, step);
            }
            if (effect == .@"Git.CreateIssue" or effect == .@"Git.EditIssue") {
                fake_view.issues = try byTitle(a, try pair.fakeIssues(a));
                real_view.issues = try byTitle(a, try pair.realIssues());
            }
            const fake_request = try requestOf(a, effect, fake_view, step, at) orelse return null;
            const real_request = try requestOf(a, effect, real_view, step, at) orelse return null;
            // A repository made in the folder of the sequence's while it is moved away would leave
            // the folder no place to come back to: `fake_git_test.zig` holds that one.
            const makes = effect == .@"Git.Init" or effect == .@"Git.Clone";
            if (makes) if (std.mem.eql(u8, fake_request.path, pair.fake_path)) {
                if (pair.world.find(pair.fake_path).?.away != null) return null;
            };
            var fake_ended: Ended, var real_ended: Ended = try pair.both(a, effect, fake_request, real_request);
            // What a new repository, a clone or the top of a working tree left in the folder it
            // names: the status of the repository there, or the error its read fails with.
            switch (effect) {
                .@"Git.Init", .@"Git.Clone", .@"Git.TopLevel" => if (fake_ended == .result and real_ended == .result) {
                    const fake_there = try (try pair.readFakeAt(a, fake_request.path)).describe(a);
                    const real_there = try (try pair.readRealAt(real_request.path)).describe(a);
                    fake_ended.result = try std.mem.concat(a, u8, &.{ fake_ended.result, "\nthere:\n", fake_there });
                    real_ended.result = try std.mem.concat(a, u8, &.{ real_ended.result, "\nthere:\n", real_there });
                },
                // What a write or a sync of the issues left: the issues as each side reads them.
                .@"Git.CreateIssue", .@"Git.EditIssue", .@"Git.SyncIssues" => if (fake_ended == .result and
                    real_ended == .result)
                {
                    const fake_kept, const real_kept = try pair.issuesSaid(a);
                    fake_ended.result = try std.mem.concat(a, u8, &.{ fake_ended.result, "\nissues:\n", fake_kept });
                    real_ended.result = try std.mem.concat(a, u8, &.{ real_ended.result, "\nissues:\n", real_kept });
                },
                else => {},
            }
            return .{ fake_ended, real_ended };
        };
        unreachable;
    }

    /// Runs `effect` on both sides, the fake's with `fake_request` and git's with `real_request`,
    /// and says how each ended.
    fn both(
        pair: *Pair,
        a: Allocator,
        comptime effect: M.Effect,
        fake_request: M.RequestOf(effect),
        real_request: M.RequestOf(effect),
    ) ![2]Ended {
        const fake_subject = subjectOf(effect, fake_request, pair.fake_path);
        const real_subject = subjectOf(effect, real_request, pair.real_path);
        const fake_ended: Ended = if (pair.world.performFor(a, effect, fake_subject, fake_request)) |result|
            .{ .result = try describeResult(a, effect, result, fake_root) }
        else |e| switch (e) {
            error.Failed => .{ .failed = .{
                .name = pair.world.failed_with,
                .cause = try a.dupe(u8, pair.world.cause),
            } },
            error.Rejected => .{ .failed = .{ .name = .@"Git.PushRejected", .cause = "" } },
            else => |other| return other,
        };
        const real_job = pair.s.job(effect, real_subject.repository, real_request);
        const real_ended: Ended = if (pair.s.runAsked(effect, real_job)) |result|
            .{ .result = try describeResult(a, effect, result, pair.real_root) }
        else |e| switch (e) {
            error.OpFailed => .{ .failed = .{
                .name = pair.s.failure.?.name,
                .cause = try a.dupe(u8, pair.s.failure.?.cause),
            } },
            else => |other| return other,
        };
        return .{ fake_ended, real_ended };
    }

    /// Takes both sides through the commits and the command `fork` makes, as `Fork` says, at the
    /// `at`-th step, of the file `path`: each runs on both sides, and what they say after the last
    /// is compared. Whether it ran: not where HEAD names no branch, for a merge.
    fn forkIn(pair: *Pair, a: Allocator, fork: Fork, path: []const u8, at: usize) !bool {
        const writes = struct {
            fn commit(p: *Pair, al: Allocator, file: []const u8, text: []const u8) !void {
                _ = try p.both(al, .@"File.Write", .{ .path = file, .text = text }, .{ .path = file, .text = text });
                const paths = try al.dupe([]const u8, &.{file});
                _ = try p.both(al, .@"Git.Add", .{ .paths = paths }, .{ .paths = paths });
                const summary = try al.print("Change {s}", .{file});
                _ = try p.both(al, .@"Git.Commit", message(summary), message(summary));
            }

            fn message(summary: []const u8) t.CommitMessage {
                return .{ .summary = summary, .description = "", .amend = false, .allowEmpty = false, .options = &.{} };
            }
        };
        // No commit is made in a folder that is gone; no reorder beside a pick that waits, as
        // `requestOf` draws none.
        const repo = pair.world.find(pair.fake_path).?;
        if (repo.away != null) return false;
        if (fork == .reorder and (repo.operation == .cherryPick or repo.operation == .revert)) return false;
        const before = try pair.heads(a);
        const branch = try a.print("fork-{d}", .{at});
        switch (fork) {
            .revert, .reorder => {
                try writes.commit(pair, a, path, try a.print("first of {d}\n", .{at}));
                const first = try pair.heads(a);
                try writes.commit(pair, a, path, try a.print("second of {d}\n", .{at}));
                const second = try pair.heads(a);
                if (fork == .revert) {
                    _ = try pair.both(a, .@"Git.Revert", .{ .sha = first[0] }, .{ .sha = first[1] });
                } else {
                    _ = try pair.both(
                        a,
                        .@"Git.Reorder",
                        .{ .shas = try a.dupe([]const u8, &.{second[0]}), .before = first[0] },
                        .{ .shas = try a.dupe([]const u8, &.{second[1]}), .before = first[1] },
                    );
                }
            },
            .merge => {
                const fake_branch = pair.world.find(pair.fake_path).?.branch;
                if (std.mem.eql(u8, fake_branch, "HEAD")) return false;
                const on = try a.dupe(u8, fake_branch);
                _ = try pair.both(a, .@"Git.Branch", .{ .name = branch, .from = before[0] }, .{
                    .name = branch,
                    .from = before[1],
                });
                try writes.commit(pair, a, path, try a.print("ours of {d}\n", .{at}));
                _ = try pair.both(a, .@"Git.Switch", .{ .branch = branch }, .{ .branch = branch });
                try writes.commit(pair, a, path, try a.print("theirs of {d}\n", .{at}));
                _ = try pair.both(a, .@"Git.Switch", .{ .branch = on }, .{ .branch = on });
                const request: t.MergeRequest = .{ .branch = branch, .strategy = .merge };
                _ = try pair.both(a, .@"Git.Merge", request, request);
            },
        }
        return true;
    }

    /// The commit HEAD names on each side, the fake's first; a sha neither has where it names none.
    fn heads(pair: *Pair, a: Allocator) ![2][]const u8 {
        const fake_tip = if (pair.world.headCommit(pair.world.find(pair.fake_path).?)) |c| c.sha else missing_sha;
        const real_tip = pair.s.revParse(pair.real_name, "HEAD") catch missing_sha;
        return .{ try a.dupe(u8, fake_tip), real_tip };
    }

    fn fakeDiff(pair: *Pair, a: Allocator, v: *const View, step: Step) !?t.LoadedDiff {
        const path = v.change(step, step.a) orelse return null;
        const request: t.DiffRequest = .{ .extent = .{ .plain = .{ .working = .{ .path = path } } } };
        return pair.world.perform(a, .@"Git.Diff", pair.fake_path, request) catch null;
    }

    fn realDiff(pair: *Pair, a: Allocator, v: *const View, step: Step) !?t.LoadedDiff {
        const path = v.change(step, step.a) orelse return null;
        const request: t.DiffRequest = .{ .extent = .{ .plain = .{ .working = .{ .path = path } } } };
        _ = a;
        return pair.s.call(.@"Git.Diff", pair.real_path, request) catch null;
    }
};

/// Who wrote each patch of a mailbox, and when, as `mailPatch` writes it: 2024-01-01 00:00 +0000.
const mail_author: t.Author = .{ .name = "Grace Hopper", .email = "grace@example.com", .time = 1704067200 };

/// Writes the patch `n` of `total` of a mailbox, of `subject` and the diff `diff`, as
/// `git format-patch` writes one.
fn mailPatch(w: *std.Io.Writer, n: usize, total: usize, subject: []const u8, diff: []const u8) !void {
    try w.print(
        \\From 0000000000000000000000000000000000000000 Mon Sep 17 00:00:00 2001
        \\From: Grace Hopper <grace@example.com>
        \\Date: Mon, 1 Jan 2024 00:00:00 +0000
        \\Subject: [PATCH {d}/{d}] {s}
        \\
        \\---
        \\
    , .{ n, total, subject });
    try w.writeAll(diff);
    try w.writeAll("--\n2.54.0\n\n");
}

/// The diff that adds the file `path`.
fn addsDiff(a: Allocator, path: []const u8) ![]const u8 {
    return a.print(
        \\diff --git a/{s} b/{s}
        \\new file mode 100644
        \\index 0000000..e69de29
        \\--- /dev/null
        \\+++ b/{s}
        \\@@ -0,0 +1 @@
        \\+patched
        \\
    , .{ path, path, path });
}

/// The diff that changes a line of the file `path` from texts no repository holds.
fn absentDiff(a: Allocator, path: []const u8) ![]const u8 {
    return a.print(
        \\diff --git a/{s} b/{s}
        \\index 1111111..2222222 100644
        \\--- a/{s}
        \\+++ b/{s}
        \\@@ -1 +1 @@
        \\-old
        \\+new
        \\
    , .{ path, path, path, path });
}

/// The diff of the file `path` from `before`, of the blob `from`, to `after`, of `to`, which differ
/// in their first line alone and end in a line end: one hunk of the whole file.
fn firstLineDiff(
    a: Allocator,
    path: []const u8,
    from: []const u8,
    to: []const u8,
    before: []const u8,
    after: []const u8,
) ![]const u8 {
    var out: std.Io.Writer.Allocating = .init(a);
    const w = &out.writer;
    try w.print("diff --git a/{s} b/{s}\nindex {s}..{s} 100644\n--- a/{s}\n+++ b/{s}\n", .{
        path, path, from, to, path, path,
    });
    const count = std.mem.count(u8, before, "\n");
    if (count == 1) try w.writeAll("@@ -1 +1 @@\n") else try w.print("@@ -1,{d} +1,{d} @@\n", .{ count, count });
    var old = std.mem.splitScalar(u8, before[0 .. before.len - 1], '\n');
    var new = std.mem.splitScalar(u8, after[0 .. after.len - 1], '\n');
    try w.print("-{s}\n+{s}\n", .{ old.next().?, new.next().? });
    while (old.next()) |line| try w.print(" {s}\n", .{line});
    return out.written();
}

/// `text`, which ends in a line end, with `line` in place of its first line.
fn withFirstLine(a: Allocator, text: []const u8, line: []const u8) ![]const u8 {
    const end = std.mem.findScalar(u8, text, '\n').?;
    return std.mem.concat(a, u8, &.{ line, text[end..] });
}

/// How a sequence went.
const Course = union(enum) {
    /// The two sides agreed after every step.
    agreed,
    /// They parted where a named difference holds: its place in `named`.
    named: usize,
    /// They parted where no named difference holds.
    parted: Parted,
};

/// Takes a fresh pair through `steps`, and says where they part, if they do. `taken` counts the
/// effects run.
fn run(s: *Sandbox, app: *gitdesk_app.App, number: usize, steps: []const Step, taken: *usize) !Course {
    var pair: Pair = undefined;
    try pair.init(s, app, number);
    defer pair.deinit();
    const a = s.arena();
    var fake_read = try pair.readFake(a);
    var real_read = try pair.readReal();
    // The requests are made from the last status each side read.
    var fake_view = try pair.fakeView(a, fake_read.status);
    var real_view = try pair.realView(a, real_read.status);
    for (steps, 0..) |step, at| {
        if (step.cause) |cause| {
            try pair.toggle(cause, step.a);
            continue;
        }
        // A `git am` in a terminal ends as nothing the app asked for: what both sides say after it
        // is compared.
        const ended: [2]Ended = if (step.mail) |mail| ended: {
            if (!try pair.mailIn(a, mail, step.three_way, at)) continue;
            break :ended .{ .{ .result = "" }, .{ .result = "" } };
        } else if (step.fork) |fork| ended: {
            if (!try pair.forkIn(a, fork, files[step.a % 3], at)) continue;
            break :ended .{ .{ .result = "" }, .{ .result = "" } };
        } else try pair.take(a, step, at, &fake_view, &real_view) orelse continue;
        taken.* += 1;
        if (fake_read == .status and fake_read.status.conflicts.len != 0) {
            taken_conflicted += 1;
            done_to_conflicted.insert(step.effect);
        }
        const fake_before = try fake_read.describe(a);
        const real_before = try real_read.describe(a);
        fake_read = try pair.readFake(a);
        real_read = try pair.readReal();
        if (fake_read == .status) fake_view = try pair.fakeView(a, fake_read.status);
        const after = pair.world.find(pair.fake_path).?;
        if (after.operation == .rebase and after.applies_patches) rebases_applying += 1;
        if (real_read == .status) real_view = try pair.realView(a, real_read.status);
        const parted: Parted = .{
            .step = step,
            .at = at,
            .fake = .{ .ended = ended[0], .status = try fake_read.describe(a) },
            .real = .{ .ended = ended[1], .status = try real_read.describe(a) },
            .fake_before = fake_before,
            .real_before = real_before,
        };
        if (agree(&parted)) continue;
        if (nameOf(&parted)) |n| return .{ .named = n };
        return .{ .parted = parted };
    }
    return .agreed;
}

fn agree(p: *const Parted) bool {
    return sameEnd(p) and std.mem.eql(u8, p.fake.status, p.real.status);
}

fn printEnded(ended: Ended) void {
    switch (ended) {
        .result => |text| std.debug.print("succeeded {s}\n", .{text}),
        .failed => |failed| std.debug.print("failed with {t}: {s}\n", .{ failed.name, failed.cause }),
    }
}

test "the fake and git agree on random sequences of effects, but where a difference is named" {
    const s = try Sandbox.create();
    defer s.destroy();
    // git's log shows the newest commits first, and of those written at one time, the one it
    // reached first, as the fake's does: the commits of both sides are written at one time.
    for ([_]*std.process.Environ.Map{ &s.executors.shared.git.env, &s.harness_env }) |env| {
        try env.put("GIT_AUTHOR_DATE", "1794920580 +0100");
        try env.put("GIT_COMMITTER_DATE", "1794920580 +0100");
    }
    const app = gitdesk_app.App.create(std.testing.allocator, .every(sandbox.started));
    defer app.destroy();

    var number: usize = 0;
    for (cases, 0..) |case, i| {
        number += 1;
        var taken: usize = 0;
        switch (try run(s, app, number, case, &taken)) {
            .agreed => {},
            // A case is a sequence the two once parted at, and agree on since it was fixed: one
            // that parts where a difference is named ends before its end, and holds nothing more.
            .named => |n| {
                for (named, 0..) |difference, k| if (k == n)
                    std.debug.print("the case {d} ended where the difference {d} is named: {s}\n", .{
                        i, n + 1, difference.why,
                    });
                return error.TestCaseEndedOnANamedDifference;
            },
            .parted => |first| {
                std.debug.print("the case {d}, step {d}:\n", .{ i, first.at });
                return shorten(s, app, &number, case, first);
            },
        }
    }
    var steps: std.ArrayList(Step) = .empty;
    defer steps.deinit(std.testing.allocator);
    for (seeds) |seed| try runSeed(s, app, seed, &number, &steps);
    // The sequences go on while a file is conflicted, and what is done to one is held to git.
    for ([_]M.Effect{ .@"Git.Add", .@"Git.ResolveFile", .@"Git.Continue", .@"Git.Abort" }) |effect| {
        std.testing.expect(done_to_conflicted.contains(effect)) catch |e| {
            std.debug.print("no {t} was taken while a file was conflicted, of {d} steps\n", .{
                effect,
                taken_conflicted,
            });
            return e;
        };
    }
    // A `git am --3way` stopped at a conflict on both sides.
    std.testing.expect(mails_conflicted != 0) catch |e| {
        std.debug.print("no git am --3way stopped at a conflict\n", .{});
        return e;
    };
    // A rebase by the apply backend stopped on both sides.
    std.testing.expect(rebases_applying != 0) catch |e| {
        std.debug.print("no rebase by the apply backend stopped\n", .{});
        return e;
    };
}

/// How many `git am --3way` stopped at a conflict.
var mails_conflicted: usize = 0;

/// How many steps left a rebase by the apply backend waiting.
var rebases_applying: usize = 0;

/// How many effects the sequences took while a file was conflicted, and which.
var taken_conflicted: usize = 0;
var done_to_conflicted: std.EnumSet(M.Effect) = .empty;

/// Sequences in which the fake answered otherwise than git, each taken before the seeds, which
/// draw other sequences when the effects drawn change.
const cases = [_][]const Step{
    // Branches stacked as they are made, on one another, on none, renamed and deleted (ADR 0299).
    &.{
        .{ .effect = .@"Git.Branch", .a = 0, .b = 1, .c = 2 },
        .{ .effect = .@"Git.Branch", .a = 1, .b = 1, .c = 4 },
        .{ .effect = .@"Git.SetParent", .a = 0, .b = 1, .c = 1 },
        .{ .effect = .@"Git.SetParent", .a = 1, .b = 2, .c = 1 },
        .{ .effect = .@"Git.SetParent", .a = 2, .b = 0, .c = 1 },
        .{ .effect = .@"Git.SetParent", .a = 1, .b = 0, .c = 8 },
        .{ .effect = .@"Git.BranchRename", .a = 0, .b = 3, .c = 1 },
        .{ .effect = .@"Git.BranchDelete", .a = 1, .b = 0, .c = 1 },
        .{ .effect = .@"Git.SetParent", .a = 0, .b = 1, .c = 3 },
    },
    // A stack made and restacked onto its parents, from the branch checked out and from another.
    &.{
        .{ .effect = .@"Git.Branch", .a = 0, .b = 1, .c = 2 },
        .{ .effect = .@"Git.Branch", .a = 1, .b = 1, .c = 4 },
        .{ .effect = .@"Git.SetParent", .a = 1, .b = 0, .c = 1 },
        .{ .effect = .@"Git.Restack", .a = 1, .b = 0, .c = 0 },
        .{ .effect = .@"Git.Restack", .a = 0, .b = 1, .c = 0 },
        .{ .effect = .@"Git.Restack", .a = 2, .b = 2, .c = 0 },
    },
    // git-flow set up on the branch checked out, with its development branch made and one there
    // already, and branches started from it (ADR 0300).
    &.{
        .{ .effect = .@"Git.SetUpGitFlow", .a = 0, .b = 0, .c = 0 },
        .{ .effect = .@"Git.SetUpGitFlow", .a = 0, .b = 1, .c = 0 },
        .{ .effect = .@"Git.Branch", .a = 3, .b = 1, .c = 3 },
        .{ .effect = .@"Git.SetUpGitFlow", .a = 0, .b = 3, .c = 1 },
        .{ .effect = .@"Git.Branch", .a = 0, .b = 1, .c = 8 },
    },
    // Branches git-flow started from side: fix/one with a commit, fast-forwarded into it and kept;
    // topic with two, merged with a merge commit and deleted; then fix/one finished again, merged
    // already, which deletes it (ADR 0300).
    &.{
        .{ .effect = .@"Git.SetUpGitFlow", .a = 0, .b = 1, .c = 0 },
        .{ .effect = .@"Git.Branch", .a = 0, .b = 1, .c = 3 },
        .{ .effect = .@"Git.Branch", .a = 3, .b = 1, .c = 3 },
        .{ .effect = .@"Git.Switch", .a = 0, .b = 1, .c = 0 },
        .{ .effect = .@"File.Write", .a = 0, .b = 1, .c = 0 },
        .{ .effect = .@"Git.Add", .a = 255, .b = 0, .c = 0 },
        .{ .effect = .@"Git.Commit", .a = 1, .b = 1, .c = 0 },
        .{ .effect = .@"Git.FinishGitFlowBranch", .a = 0, .b = 0, .c = 0 },
        .{ .effect = .@"Git.Switch", .a = 3, .b = 1, .c = 0 },
        .{ .effect = .@"File.Write", .a = 1, .b = 2, .c = 0 },
        .{ .effect = .@"Git.Add", .a = 255, .b = 0, .c = 0 },
        .{ .effect = .@"Git.Commit", .a = 1, .b = 1, .c = 0 },
        .{ .effect = .@"File.Write", .a = 2, .b = 3, .c = 0 },
        .{ .effect = .@"Git.Add", .a = 255, .b = 0, .c = 0 },
        .{ .effect = .@"Git.Commit", .a = 1, .b = 1, .c = 0 },
        .{ .effect = .@"Git.FinishGitFlowBranch", .a = 3, .b = 1, .c = 0 },
        .{ .effect = .@"Git.FinishGitFlowBranch", .a = 3, .b = 2, .c = 0 },
    },
    // A branch with a commit finished as a release: merged into the production branch with a
    // merge commit, tagged v1 with a message, the tag merged into the development branch, and
    // deleted; then another, tagged v1 again, which is kept (ADR 0300).
    &.{
        .{ .effect = .@"Git.SetUpGitFlow", .a = 0, .b = 1, .c = 0 },
        .{ .effect = .@"Git.Branch", .a = 0, .b = 1, .c = 3 },
        .{ .effect = .@"Git.Branch", .a = 3, .b = 1, .c = 3 },
        .{ .effect = .@"Git.Switch", .a = 0, .b = 1, .c = 0 },
        .{ .effect = .@"File.Write", .a = 0, .b = 1, .c = 0 },
        .{ .effect = .@"Git.Add", .a = 255, .b = 0, .c = 0 },
        .{ .effect = .@"Git.Commit", .a = 1, .b = 1, .c = 0 },
        .{ .effect = .@"Git.FinishGitFlowBranch", .a = 0, .b = 1, .c = 1 },
        .{ .effect = .@"Git.Switch", .a = 3, .b = 1, .c = 0 },
        .{ .effect = .@"File.Write", .a = 1, .b = 2, .c = 0 },
        .{ .effect = .@"Git.Add", .a = 255, .b = 0, .c = 0 },
        .{ .effect = .@"Git.Commit", .a = 1, .b = 1, .c = 0 },
        .{ .effect = .@"Git.FinishGitFlowBranch", .a = 3, .b = 0, .c = 7 },
    },
    // The top of a working tree in a folder that holds no repository, and is not there.
    &.{.{ .effect = .@"Git.TopLevel", .a = 240, .b = 45, .c = 173 }},
    // A stash pop with an untracked file of the stash in the way brings back the other one.
    &.{
        .{ .effect = .@"File.Write", .a = 233, .b = 135, .c = 247 },
        .{ .effect = .@"File.Write", .a = 61, .b = 26, .c = 98 },
        .{ .effect = .@"Git.StashPush", .a = 68, .b = 190, .c = 241 },
        .{ .effect = .@"File.Write", .a = 53, .b = 157, .c = 63 },
        .{ .effect = .@"Git.StashPop", .a = 132, .b = 200, .c = 87 },
    },
    // The top of a working tree in the folder of a repository that is gone.
    &.{
        .{ .effect = .@"Git.Add", .a = 0, .b = 0, .c = 0, .cause = .folder },
        .{ .effect = .@"Git.TopLevel", .a = 35, .b = 231, .c = 20 },
    },
    // The top of a linked worktree whose repository's folder is gone.
    &.{
        .{ .effect = .@"Git.Branch", .a = 85, .b = 4, .c = 66 },
        .{ .effect = .@"Git.WorktreeAdd", .a = 149, .b = 144, .c = 102 },
        .{ .effect = .@"Git.Add", .a = 74, .b = 134, .c = 15, .cause = .folder },
        .{ .effect = .@"Git.TopLevel", .a = 51, .b = 227, .c = 222 },
    },
    // An abort of a `git am` where git knows no one to commit as.
    &.{
        .{ .effect = .@"Git.Apply", .a = 143, .b = 109, .c = 8, .mail = .then_not_applied },
        .{ .effect = .@"Git.SetLocalConfig", .a = 171, .b = 228, .c = 208 },
        .{ .effect = .@"Git.Abort", .a = 24, .b = 247, .c = 223 },
    },
    // A pull from a remote that is not there.
    &.{
        .{ .effect = .@"Git.ResetSoft", .a = 76, .b = 77, .c = 177, .cause = .remote },
        .{ .effect = .@"Git.SetRemote", .a = 225, .b = 160, .c = 94 },
        .{ .effect = .@"Git.Pull", .a = 119, .b = 247, .c = 218 },
    },
    // Messages edited, of two commits made: the older's, HEAD's over a change added, the root's,
    // one without a summary, and the older's again beside a hook that refuses other words.
    &.{
        .{ .effect = .@"File.Write", .a = 0, .b = 1, .c = 1 },
        .{ .effect = .@"Git.Add", .a = 0, .b = 0, .c = 1 },
        .{ .effect = .@"Git.Commit", .a = 1, .b = 1, .c = 1 },
        .{ .effect = .@"File.Write", .a = 0, .b = 2, .c = 1 },
        .{ .effect = .@"Git.Add", .a = 0, .b = 0, .c = 1 },
        .{ .effect = .@"Git.Commit", .a = 1, .b = 1, .c = 1 },
        .{ .effect = .@"Git.Reword", .a = 1, .b = 1, .c = 1 },
        .{ .effect = .@"File.Write", .a = 0, .b = 3, .c = 1 },
        .{ .effect = .@"Git.Add", .a = 0, .b = 0, .c = 1 },
        .{ .effect = .@"Git.Reword", .a = 3, .b = 2, .c = 1 },
        .{ .effect = .@"Git.ResetHard", .a = 0, .b = 0, .c = 1 },
        .{ .effect = .@"Git.Reword", .a = 8, .b = 1, .c = 1 },
        .{ .effect = .@"Git.Reword", .a = 7, .b = 1, .c = 1 },
        .{ .effect = .@"Git.Reword", .a = 1, .b = 1, .c = 1, .cause = .hook },
    },
    // A reorder that keeps the order, while a `git am` waits.
    &.{
        .{ .effect = .@"File.Write", .a = 35, .b = 18, .c = 86, .mail = .alone },
        .{ .effect = .@"Git.Reorder", .a = 243, .b = 246, .c = 228 },
    },
    // An undo of a file git holds no conflict of, while another git holds the lock of the index.
    &.{
        .{ .effect = .@"Git.Continue", .a = 128, .b = 225, .c = 180, .cause = .lock },
        .{ .effect = .@"Git.ResolveFile", .a = 39, .b = 236, .c = 112 },
    },
    // A `git am --3way` whose first patch conflicts, resolved and continued: the next is not
    // applied, and the file resolved is kept.
    &.{
        .{ .effect = .@"File.Write", .a = 0, .b = 1, .c = 1 },
        .{ .effect = .@"Git.Add", .a = 0, .b = 0, .c = 1 },
        .{ .effect = .@"Git.Commit", .a = 1, .b = 1, .c = 1 },
        .{ .effect = .@"Git.Diff", .a = 0, .b = 0, .c = 1, .mail = .then_not_applied, .three_way = true },
        .{ .effect = .@"Git.Diff", .a = 0, .b = 0, .c = 1 },
        .{ .effect = .@"Git.ResolveFile", .a = 0, .b = 1, .c = 1 },
        .{ .effect = .@"Git.Continue", .a = 0, .b = 0, .c = 1 },
        .{ .effect = .@"Git.Abort", .a = 0, .b = 0, .c = 1 },
    },
    // A rebase by the apply backend of a commit whose patch conflicts, resolved and continued.
    &.{
        .{ .effect = .@"Git.Diff", .a = 0, .b = 0, .c = 1, .cause = .apply },
        .{ .effect = .@"File.Write", .a = 0, .b = 1, .c = 1 },
        .{ .effect = .@"Git.Add", .a = 0, .b = 0, .c = 1 },
        .{ .effect = .@"Git.Commit", .a = 1, .b = 1, .c = 1 },
        .{ .effect = .@"Git.Branch", .a = 0, .b = 1, .c = 1 },
        .{ .effect = .@"Git.Switch", .a = 1, .b = 1, .c = 1 },
        .{ .effect = .@"File.Write", .a = 0, .b = 1, .c = 1 },
        .{ .effect = .@"Git.Add", .a = 0, .b = 0, .c = 1 },
        .{ .effect = .@"Git.Commit", .a = 1, .b = 1, .c = 1 },
        .{ .effect = .@"Git.Switch", .a = 0, .b = 1, .c = 1 },
        .{ .effect = .@"File.Write", .a = 0, .b = 1, .c = 1 },
        .{ .effect = .@"Git.Add", .a = 0, .b = 0, .c = 1 },
        .{ .effect = .@"Git.Commit", .a = 1, .b = 1, .c = 1 },
        .{ .effect = .@"Git.Switch", .a = 1, .b = 1, .c = 1 },
        .{ .effect = .@"Git.Rebase", .a = 0, .b = 0, .c = 1 },
        .{ .effect = .@"Git.Diff", .a = 0, .b = 0, .c = 1 },
        .{ .effect = .@"Git.ResolveFile", .a = 0, .b = 1, .c = 1 },
        .{ .effect = .@"Git.Continue", .a = 0, .b = 0, .c = 1 },
    },
    // The default branch of a detached HEAD without `main`: the first in git's order of refs.
    &.{
        .{ .effect = .@"Git.CheckoutDetached", .a = 85, .b = 140, .c = 164 },
        .{ .effect = .@"Git.BranchRename", .a = 40, .b = 124, .c = 204 },
        .{ .effect = .@"Git.Branch", .a = 219, .b = 58, .c = 227 },
    },
    // A restore of a file both sides of a merge added, conflicted: resolved as HEAD has it, its
    // conflict kept to make again.
    &.{
        .{ .effect = .@"Git.Switch", .a = 189, .b = 51, .c = 129, .cause = .folder },
        .{ .effect = .@"Git.Merge", .a = 33, .b = 19, .c = 131, .cause = .folder },
        .{ .effect = .@"Git.CreateIssue", .a = 140, .b = 88, .c = 48, .fork = .merge },
        .{ .effect = .@"Git.RestoreFile", .a = 196, .b = 184, .c = 44 },
    },
    // A sync of the issues without a remote, while another git holds the lock of the index: the
    // executor's own words, before git is asked.
    &.{
        .{ .effect = .@"Git.StashPush", .a = 93, .b = 164, .c = 81, .cause = .lock },
        .{ .effect = .@"Git.SyncIssues", .a = 21, .b = 149, .c = 42 },
    },
    // A new issue blocked by one that is not there, while another git holds the lock of the
    // index: the library's words, which the executor fails with as its own.
    &.{
        .{ .effect = .@"Git.Add", .a = 235, .b = 41, .c = 50, .cause = .lock },
        .{ .effect = .@"Git.CreateIssue", .a = 125, .b = 189, .c = 48 },
    },
    // A rename of the branch HEAD names before its first commit, after that commit is undone.
    &.{
        .{ .effect = .@"Git.UndoFirstCommit", .a = 240, .b = 71, .c = 107 },
        .{ .effect = .@"Git.BranchRename", .a = 143, .b = 239, .c = 9 },
    },
    // A commit where git's config names someone with no email: git refuses it.
    &.{
        .{ .effect = .@"Git.Issues", .a = 175, .b = 151, .c = 132, .fork = .merge },
        .{ .effect = .@"Git.SetGlobalConfig", .a = 108, .b = 13, .c = 233 },
        .{ .effect = .@"Git.SetLocalConfig", .a = 45, .b = 96, .c = 133 },
        .{ .effect = .@"Git.Compare", .a = 82, .b = 230, .c = 90, .fork = .reorder },
    },
    // A mixed reset of a file added that `.gitignore` leaves out since: it is untracked and ignored.
    &.{
        .{ .effect = .@"File.Write", .a = 48, .b = 30, .c = 123 },
        .{ .effect = .@"Git.Add", .a = 29, .b = 147, .c = 27 },
        .{ .effect = .@"File.AppendLine", .a = 216, .b = 183, .c = 153 },
        .{ .effect = .@"Git.ResetMixed", .a = 130, .b = 231, .c = 1 },
    },
    // A new issue in a milestone that is completed, where git knows no one to write as and another
    // git holds the lock of the index: the library refuses the milestone before it asks who writes.
    &.{
        .{ .effect = .@"Git.Add", .a = 0, .b = 0, .c = 1, .cause = .lock },
        .{ .effect = .@"Git.SetLocalConfig", .a = 0, .b = 0, .c = 1 },
        .{ .effect = .@"Git.CreateIssue", .a = 0, .b = 2, .c = 1 },
        .{ .effect = .@"Git.CreateIssue", .a = 0, .b = 0, .c = 1 },
    },
    // The repository's own signing, which signs nothing, read, a commit made under it, and unset.
    &.{
        .{ .effect = .@"Git.SetLocalSigning", .a = 1, .b = 0, .c = 1 },
        .{ .effect = .@"Git.RepositorySettings", .a = 0, .b = 0, .c = 1 },
        .{ .effect = .@"File.Write", .a = 1, .b = 1, .c = 1 },
        .{ .effect = .@"Git.Add", .a = 1, .b = 1, .c = 1 },
        .{ .effect = .@"Git.Commit", .a = 1, .b = 1, .c = 1 },
        .{ .effect = .@"Git.SetLocalSigning", .a = 0, .b = 0, .c = 1 },
        .{ .effect = .@"Git.RepositorySettings", .a = 0, .b = 0, .c = 1 },
    },
    // A revert that brings nothing while a `git am` waits, with a file resolved: the index the
    // revert wrote forgets it.
    &.{
        .{ .effect = .@"Git.StashPop", .a = 52, .b = 60, .c = 145, .fork = .merge },
        .{ .effect = .@"Git.ResetMixed", .a = 28, .b = 255, .c = 165 },
        .{ .effect = .@"Git.WorktreeAdd", .a = 152, .b = 206, .c = 116, .mail = .then_not_applied },
        .{ .effect = .@"Git.Revert", .a = 17, .b = 224, .c = 62 },
    },
    // A squash merge while a rebase waits, whose message lists a commit with the word a hook
    // refuses.
    &.{
        .{ .effect = .@"Git.Add", .a = 34, .b = 241, .c = 252, .fork = .reorder },
        .{ .effect = .@"Git.Branch", .a = 167, .b = 214, .c = 120, .cause = .hook },
        .{ .effect = .@"Git.ResetHard", .a = 250, .b = 213, .c = 198 },
        .{ .effect = .@"Git.Merge", .a = 74, .b = 88, .c = 235 },
    },
    // A revert stopped beside a `git am`, which a continue of the `git am` commits: the revert
    // waits then.
    &.{
        .{ .effect = .@"Git.Switch", .a = 189, .b = 51, .c = 129, .mail = .alone, .three_way = true },
        .{ .effect = .@"Git.Add", .a = 118, .b = 226, .c = 95 },
        .{ .effect = .@"Git.Commit", .a = 24, .b = 209, .c = 199 },
        .{ .effect = .@"Git.EditIssue", .a = 36, .b = 12, .c = 137, .fork = .revert },
        .{ .effect = .@"Git.SyncIssues", .a = 92, .b = 158, .c = 164, .fork = .revert },
        .{ .effect = .@"Git.Add", .a = 133, .b = 81, .c = 196 },
        .{ .effect = .@"Git.Continue", .a = 137, .b = 222, .c = 19 },
    },
    // Two remotes and no origin: the status names the first by name.
    &.{
        .{ .effect = .@"Git.SetRemote", .a = 124, .b = 87, .c = 154 },
        .{ .effect = .@"Git.SetRemote", .a = 245, .b = 42, .c = 18 },
    },
    // A soft reset while a revert waits gives it up; a detached checkout then keeps the deletion
    // added, which the commit checked out has.
    &.{
        .{ .effect = .@"Git.Commit", .a = 68, .b = 18, .c = 117 },
        .{ .effect = .@"Git.StashPop", .a = 148, .b = 0, .c = 109, .fork = .revert },
        .{ .effect = .@"Git.ResolveFile", .a = 101, .b = 133, .c = 33 },
        .{ .effect = .@"Git.ResetSoft", .a = 48, .b = 192, .c = 84 },
        .{ .effect = .@"Git.CheckoutDetached", .a = 10, .b = 67, .c = 193 },
    },
    // A continue of a rebase while a file it tracks has a change not added.
    &.{
        .{ .effect = .@"Git.ResolveFile", .a = 69, .b = 58, .c = 83, .fork = .reorder },
        .{ .effect = .@"Git.ResolveFile", .a = 7, .b = 244, .c = 252 },
        .{ .effect = .@"File.Write", .a = 245, .b = 105, .c = 150 },
        .{ .effect = .@"Git.Continue", .a = 13, .b = 106, .c = 87 },
    },
    // A clone of the empty remote: its branch tracks the remote's.
    &.{.{ .effect = .@"Git.Clone", .a = 66, .b = 192, .c = 184 }},
    // A commit while a cherry-pick that brought nothing waits, by the picked commit's author.
    &.{
        .{ .effect = .@"Git.CherryPick", .a = 162, .b = 111, .c = 137 },
        .{ .effect = .@"Git.SetLocalConfig", .a = 50, .b = 98, .c = 137 },
        .{ .effect = .@"File.Write", .a = 160, .b = 41, .c = 208, .fork = .revert },
    },
    // A revert that stops at a conflict and deletes `.gitignore`, which an earlier commit added:
    // the file it left out is untracked.
    &.{
        .{ .effect = .@"File.Write", .a = 153, .b = 35, .c = 254 },
        .{ .effect = .@"File.Write", .a = 204, .b = 70, .c = 8 },
        .{ .effect = .@"Git.CheckoutDetached", .a = 171, .b = 177, .c = 102, .cause = .lock },
        .{ .effect = .@"Git.Reorder", .a = 118, .b = 5, .c = 194, .cause = .lock },
        .{ .effect = .@"Git.Add", .a = 11, .b = 241, .c = 135 },
        .{ .effect = .@"Git.TagDelete", .a = 147, .b = 186, .c = 34, .fork = .revert },
    },
    // A merge beside a `git am` and the `CHERRY_PICK_HEAD` of a pick that brought nothing.
    &.{
        .{ .effect = .@"Git.StashPop", .a = 61, .b = 189, .c = 196, .cause = .lock },
        .{ .effect = .@"Git.Merge", .a = 181, .b = 49, .c = 81, .cause = .lock },
        .{ .effect = .@"Git.StashPush", .a = 121, .b = 4, .c = 150, .mail = .alone },
        .{ .effect = .@"Git.ResetMixed", .a = 49, .b = 156, .c = 99 },
        .{ .effect = .@"Git.CherryPick", .a = 19, .b = 59, .c = 185 },
        .{ .effect = .@"Git.Merge", .a = 242, .b = 168, .c = 198 },
    },
    // A stash with no change on a branch whose first commit was undone.
    &.{
        .{ .effect = .@"Git.UndoFirstCommit", .a = 12, .b = 154, .c = 189 },
        .{ .effect = .@"Git.StashPush", .a = 37, .b = 156, .c = 111 },
    },
    // A revert of a revert, which reapplies the commit.
    &.{
        .{ .effect = .@"Git.Push", .a = 255, .b = 136, .c = 133, .mail = .then_applied, .three_way = true },
        .{ .effect = .@"File.AppendLine", .a = 121, .b = 206, .c = 42 },
        .{ .effect = .@"File.AppendLine", .a = 243, .b = 247, .c = 109 },
        .{ .effect = .@"Git.Diff", .a = 99, .b = 141, .c = 166, .fork = .merge },
        .{ .effect = .@"Git.ResetMixed", .a = 202, .b = 83, .c = 48, .fork = .revert },
        .{ .effect = .@"Git.Commit", .a = 212, .b = 194, .c = 19, .fork = .revert },
    },
};

/// Takes pairs through the sequences `seed` draws, until they took `budget` effects. `number`
/// counts the pairs made, each in a folder of its own.
fn runSeed(s: *Sandbox, app: *gitdesk_app.App, seed: u64, number: *usize, steps: *std.ArrayList(Step)) !void {
    var prng: std.Random.DefaultPrng = .init(seed);
    const r = prng.random();
    var taken: usize = 0;
    var sequence: usize = 0;
    while (taken < budget) : (sequence += 1) {
        steps.clearRetainingCapacity();
        for (0..longest) |_| try steps.append(std.testing.allocator, Step.draw(r));
        number.* += 1;
        const course = try run(s, app, number.*, steps.items, &taken);
        switch (course) {
            .agreed, .named => {},
            .parted => |first| {
                std.debug.print("seed 0x{x}, its sequence {d}, step {d}:\n", .{ seed, sequence, first.at });
                return shorten(s, app, number, steps.items, first);
            },
        }
    }
}

/// Fails with the sequence `steps`, which parted the two sides at `first`, shortened: each step
/// left out whose leaving out still parts them where no difference is named. It prints the steps
/// as `cases` holds them.
fn shorten(s: *Sandbox, app: *gitdesk_app.App, number: *usize, steps: []const Step, first: Parted) !void {
    var short = try s.arena().dupe(Step, steps[0 .. first.at + 1]);
    var last = first;
    var i = short.len;
    while (i > 0) {
        i -= 1;
        const without = try std.mem.concat(s.arena(), Step, &.{ short[0..i], short[i + 1 ..] });
        number.* += 1;
        var ignored: usize = 0;
        switch (try run(s, app, number.*, without, &ignored)) {
            .parted => |p| {
                short = try s.arena().dupe(Step, without[0 .. p.at + 1]);
                last = p;
                i = @min(i, short.len);
            },
            else => {},
        }
    }
    std.debug.print("the fake and git part, where no difference is named, after:\n", .{});
    for (short) |step| {
        std.debug.print("    .{{ .effect = .@\"{t}\", .a = {d}, .b = {d}, .c = {d}", .{
            step.effect, step.a, step.b, step.c,
        });
        if (step.cause) |cause| std.debug.print(", .cause = .{t}", .{cause});
        if (step.mail) |mail| std.debug.print(", .mail = .{t}", .{mail});
        if (step.three_way) std.debug.print(", .three_way = true", .{});
        if (step.fork) |fork| std.debug.print(", .fork = .{t}", .{fork});
        std.debug.print(" }},\n", .{});
    }
    std.debug.print("the fake: ", .{});
    printEnded(last.fake.ended);
    std.debug.print("git: ", .{});
    printEnded(last.real.ended);
    std.debug.print("the fake before:\n{s}git before:\n{s}", .{ last.fake_before, last.real_before });
    std.debug.print("the fake after:\n{s}git after:\n{s}", .{ last.fake.status, last.real.status });
    return error.TestFakeAndGitPart;
}
