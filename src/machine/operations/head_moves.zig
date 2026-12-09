//! The operations that can move HEAD, and what each reads again after its status where the window
//! read it before: the history it lists and the search of it, HEAD's reflog, and the tree of the
//! area Files with its file selected. The app core asks for each read in its order after the status
//! (`readAfter`, src/app/steps.zig).

const uim = @import("uim");
const Name = uim.def.Name;

/// What a call of an operation that can move HEAD may read again after its status.
const reads: []const Name = &.{ .@"Git.Log", .@"Git.Reflog", .@"Git.Files", .@"Git.FileContent", .@"Git.Blame" };

/// The effects of an operation that can move HEAD: `own`, then each of `reads` it doesn't list.
pub fn effects(comptime own: []const Name) []const Name {
    comptime {
        var out: []const Name = own;
        for (reads) |read| {
            if (!lists(out, read)) out = out ++ &[_]Name{read};
        }
        return out;
    }
}

fn lists(comptime names: []const Name, comptime name: Name) bool {
    for (names) |listed| if (listed == name) return true;
    return false;
}
