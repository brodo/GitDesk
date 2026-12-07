//! The declarations of Oniguruma's `oniguruma.h` the scanners use, of its release 6.9.10, which
//! `build.zig` compiles from its C (docs/adr/0288-the-diff-is-coloured-by-its-language.md).

pub const Regex = opaque {};
pub const RegSet = opaque {};
pub const Encoding = opaque {};
pub const Syntax = opaque {};

/// `OnigRegion`: where a match and each of its groups begin and end, -1 for a group that took
/// part in none.
pub const Region = extern struct {
    allocated: c_int,
    num_regs: c_int,
    beg: [*]c_int,
    end: [*]c_int,
    history_root: ?*anyopaque,
};

pub const ErrorInfo = extern struct {
    enc: ?*Encoding = null,
    par: ?[*]u8 = null,
    par_end: ?[*]u8 = null,
};

pub const option_none: c_uint = 0;
/// `ONIG_OPTION_CAPTURE_GROUP`: a group that is named captures too, as the grammars expect.
pub const option_capture_group: c_uint = 1 << 8;
/// `ONIG_REGSET_POSITION_LEAD`: a set's search finds the match that starts first.
pub const regset_position_lead: c_int = 0;
pub const normal: c_int = 0;
pub const mismatch: c_int = -1;

extern var OnigEncodingUTF8: Encoding;
extern var OnigDefaultSyntax: *Syntax;

extern fn onig_initialize(encodings: [*]const *Encoding, n: c_int) c_int;
extern fn onig_set_retry_limit_in_search(n: c_ulong) c_int;
pub extern fn onig_new(
    reg: *?*Regex,
    pattern: [*]const u8,
    pattern_end: [*]const u8,
    option: c_uint,
    enc: *Encoding,
    syntax: *Syntax,
    einfo: *ErrorInfo,
) c_int;
pub extern fn onig_free(reg: *Regex) void;
pub extern fn onig_regset_new(rset: *?*RegSet, n: c_int, regs: [*]const *Regex) c_int;
/// Frees the set and each regex of it.
pub extern fn onig_regset_free(set: *RegSet) void;
pub extern fn onig_regset_search(
    set: *RegSet,
    str: [*]const u8,
    end: [*]const u8,
    start: [*]const u8,
    range: [*]const u8,
    lead: c_int,
    option: c_uint,
    rmatch_pos: *c_int,
) c_int;
pub extern fn onig_regset_get_region(set: *RegSet, at: c_int) *Region;
pub extern fn onig_region_new() ?*Region;
pub extern fn onig_region_free(region: *Region, free_self: c_int) void;
pub extern fn onig_search(
    reg: *Regex,
    str: [*]const u8,
    end: [*]const u8,
    start: [*]const u8,
    range: [*]const u8,
    region: *Region,
    option: c_uint,
) c_int;

/// The encoding every regex is compiled in: the grammars' and the lines' text is UTF-8.
pub fn utf8() *Encoding {
    return &OnigEncodingUTF8;
}

/// The syntax of Oniguruma's own, which the grammars are written in.
pub fn defaultSyntax() *Syntax {
    return OnigDefaultSyntax;
}

/// How many times a search may go back before it gives up as one that finds nothing: a regex
/// that would take longer than a line's colours are worth.
pub const retry_limit_in_search = 10_000_000;

/// Readies Oniguruma for UTF-8 and sets the limit of a search's retries. It holds for the
/// process, and a second call changes nothing.
pub fn initialize() void {
    const encodings = [_]*Encoding{utf8()};
    _ = onig_initialize(&encodings, encodings.len);
    _ = onig_set_retry_limit_in_search(retry_limit_in_search);
}
