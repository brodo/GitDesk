//! What every executor has in common: the machine's names, and the state the executors share
//! (docs/architecture-executors.md).

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const gitdesk = @import("gitdesk_machine");
const git = @import("git.zig");
const store = @import("store.zig");
const history = @import("history.zig");

pub const M = gitdesk.M;
pub const t = gitdesk.types;
pub const Host = uim.Host(M);
pub const Job = Host.Job;

/// What the executors share: git and what it runs with, the environment of git in each
/// repository, the app's saved state, the number of the last status snapshot and the count of
/// each working tree's history (`history.Totals`). It stays where
/// it is made, as the environments point at its git.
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

    /// `program` and `environment` are copied; `state_dir` is the folder of the app's state.
    pub fn init(
        shared: *Shared,
        gpa: Allocator,
        program: []const u8,
        environment: t.GitEnvironment,
        state_dir: []const u8,
    ) Allocator.Error!void {
        var inherited = try git.Git.init(gpa, program, environment);
        errdefer inherited.deinit();
        shared.* = .{
            .git = inherited,
            .environments = .init(gpa, &shared.git),
            .store = try .init(gpa, state_dir),
            .totals = .init(gpa),
        };
    }

    pub fn deinit(shared: *Shared) void {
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
