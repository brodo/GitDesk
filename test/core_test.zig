//! The core with its executors: against real git in temporary
//! repositories, through a host, and through the exported C functions; and a
//! session recorded through them, replayed on the app core.

test {
    _ = @import("exec_test.zig");
    _ = @import("host_git_test.zig");
    _ = @import("abi_test.zig");
    _ = @import("replay_test.zig");
}
