// zig build-obj -target x86_64-linux -j1 repro.zig
// Zig 0.17.1: "panic: getOffset: (unreach)". With -fllvm it compiles.

// No value of S can exist: one of its fields has an uninstantiable type.
const S = struct { a: u64, e: enum {} };

fn f(s: *const S) S {
    // Builds the result through `ret_ptr`, though S has no possible value.
    return .{ .a = 0, .e = s.e };
}

export fn entry(s: *const S) void {
    _ = f(s);
}
