//! What every executor has in common: the machine's names, and the state the executors share
//! (docs/architecture-executors.md).

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const uim = @import("uim");
const gitdesk = @import("gitdesk_machine");
const syntax = @import("gitdesk_syntax");
const grammars = @import("gitdesk_grammars");
const git = @import("git.zig");
const store = @import("store.zig");
const history = @import("history.zig");
const diff_syntax = @import("diff_syntax.zig");

pub const M = gitdesk.M;
pub const t = gitdesk.types;
pub const Host = uim.Host(M);
pub const Job = Host.Job;

/// What the executors share: git and what it runs with, the environment of git in each
/// repository, the app's saved state, the number of the last status snapshot, the count of
/// each working tree's history (`history.Totals`) and the grammars that colour a diff, with the
/// time each side of a diff is coloured for. It stays where it is made, as the environments
/// point at its git and the grammars at their languages.
pub const Shared = struct {
    git: git.Git,
    environments: git.Environments,
    store: store.Store,
    /// The number of the last status snapshot. A snapshot is numbered when
    /// its read begins: one read beside a call that changes the repository
    /// may see it half done, and that call's own snapshot, read after its
    /// commands, has a higher number.
    version: std.atomic.Value(u64) = .init(0),
    /// The commits of the history of each working tree at the HEAD it was last read at.
    totals: history.Totals,
    /// The grammars of the languages the app colours, and those made to colour files of them
    /// (docs/adr/0288-the-diff-is-coloured-by-its-language.md).
    languages: syntax.Languages,
    /// How long each side of a diff is coloured for at most (`diff_syntax.syntax_budget`); a test sets
    /// it shorter.
    syntax_budget: Io.Duration,

    /// `program` and `environment` are copied; `state_dir` is the folder of the app's state.
    /// `io` is the core's, which the threads that colour a diff share the grammars on.
    pub fn init(
        shared: *Shared,
        gpa: Allocator,
        io: Io,
        program: []const u8,
        environment: t.GitEnvironment,
        state_dir: []const u8,
    ) Allocator.Error!void {
        var inherited = try git.Git.init(gpa, program, environment);
        errdefer inherited.deinit();
        try inherited.handLfsFilters(io);
        shared.* = .{
            .git = inherited,
            .environments = .init(gpa, &shared.git),
            .store = try .init(gpa, state_dir),
            .totals = .init(gpa),
            .languages = .init(gpa, io, &grammars.entries, grammars.table),
            .syntax_budget = diff_syntax.syntax_budget,
        };
    }

    /// What colours a diff's lines.
    pub fn colouring(shared: *Shared) diff_syntax.Colouring {
        return .{
            .gpa = shared.languages.blocks.gpa,
            .languages = &shared.languages,
            .budget = shared.syntax_budget,
        };
    }

    pub fn deinit(shared: *Shared) void {
        shared.languages.deinit();
        shared.totals.deinit();
        shared.store.deinit();
        shared.environments.deinit();
        shared.git.deinit();
    }

    /// The number of the next status snapshot.
    pub fn nextVersion(shared: *Shared) u64 {
        return shared.version.fetchAdd(1, .monotonic) + 1;
    }
};
