//! The core with its executors: against real git in temporary
//! repositories, through a host, and through the exported C functions; and a
//! session recorded through them, replayed on the app core; and the fake git
//! of the simulation held to real git, by hand and by random sequences.

test {
    _ = @import("exec_test.zig");
    _ = @import("user_config_test.zig");
    _ = @import("host_git_test.zig");
    _ = @import("abi_test.zig");
    _ = @import("replay_test.zig");
    _ = @import("fake_git_test.zig");
    _ = @import("fake_git_random_test.zig");
    _ = @import("watch_test.zig");
    _ = @import("resolve_undo_test.zig");
    _ = @import("undo_first_commit_test.zig");
    _ = @import("patch_not_applied_test.zig");
    _ = @import("rebase_apply_stop_test.zig");
    _ = @import("stop_git_test.zig");
    _ = @import("credentials_test.zig");
    _ = @import("ssh_askpass_test.zig");
    _ = @import("askpass_test.zig");
}

// A filter of `-Dtest-filter` that matches no test fails the run.
test {
    try @import("test_filters.zig").expectEachMatches(@import("filter_options").filters);
}
