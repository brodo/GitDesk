//! The classes of characters CommonMark's emphasis is read by, and the references to characters
//! (`&amp;`, `&#38;`) it decodes. Where a class or a name is not one known here, the reading of a
//! block is not sure, and the block is opaque.

const std = @import("std");

pub const Class = enum { whitespace, punctuation, other, unknown };

/// The class of the character before `at` in `text`; the start of a line is whitespace.
pub fn before(text: []const u8, at: usize) Class {
    if (at == 0) return .whitespace;
    var start = at - 1;
    while (start > 0 and at - start < 4 and text[start] & 0xC0 == 0x80) start -= 1;
    return classOf(text[start..at]);
}

/// The class of the character at `at` in `text`; the end of a line is whitespace.
pub fn after(text: []const u8, at: usize) Class {
    if (at >= text.len) return .whitespace;
    const len = std.unicode.utf8ByteSequenceLength(text[at]) catch return .unknown;
    if (at + len > text.len) return .unknown;
    return classOf(text[at .. at + len]);
}

fn classOf(bytes: []const u8) Class {
    if (bytes.len == 1) {
        const c = bytes[0];
        if (c == ' ' or c == '\t' or c == '\n' or c == '\r' or c == 0x0C) return .whitespace;
        if (std.ascii.isPunctuation(c)) return .punctuation;
        return if (c < 0x80) .other else .unknown;
    }
    const cp = decode(bytes) orelse return .unknown;
    return classOfCodepoint(cp);
}

/// The character `bytes`, one UTF-8 sequence, encode; null where they are not one.
pub fn decode(bytes: []const u8) ?u21 {
    const len = std.unicode.utf8ByteSequenceLength(bytes[0]) catch return null;
    if (len != bytes.len) return null;
    var cp: u21 = switch (len) {
        2 => bytes[0] & 0x1F,
        3 => bytes[0] & 0x0F,
        4 => bytes[0] & 0x07,
        else => return null,
    };
    for (bytes[1..]) |b| {
        if (b & 0xC0 != 0x80) return null;
        cp = (cp << 6) | (b & 0x3F);
    }
    return cp;
}

/// What is known of a character beyond ASCII: Unicode's spaces, its punctuation and symbols in
/// the blocks a text in Latin, Greek, Cyrillic or East Asian script and its emoji use, and the
/// letters of those scripts. The rest is unknown.
fn classOfCodepoint(cp: u21) Class {
    return switch (cp) {
        0xA0, 0x1680, 0x2000...0x200A, 0x202F, 0x205F, 0x3000 => .whitespace,
        // Latin-1: its punctuation and symbols, not its letters, digits and fractions.
        0xA1...0xA9, 0xAB, 0xAC, 0xAE...0xB1, 0xB4, 0xB6...0xB8, 0xBB, 0xBF, 0xD7, 0xF7 => .punctuation,
        0xAA, 0xAD, 0xB2, 0xB3, 0xB5, 0xB9, 0xBA, 0xBC...0xBE => .other,
        0xC0...0xD6, 0xD8...0xF6, 0xF8...0x24F => .other,
        // Combining marks, Greek and Cyrillic letters.
        0x300...0x36F, 0x391...0x3A1, 0x3A3...0x3F5, 0x3F7...0x3FF, 0x400...0x481, 0x483...0x52F => .other,
        // General punctuation, currency, letterlike symbols to dingbats, arrows and the
        // supplemental symbols.
        0x2010...0x2027, 0x2030...0x205E, 0x20A0...0x20C0 => .punctuation,
        0x2190...0x23FF, 0x25A0...0x2775, 0x2794...0x27BF, 0x2900...0x2B73 => .punctuation,
        // The zero width joiner and the variation selectors, within emoji.
        0x200D, 0xFE00...0xFE0F => .other,
        // CJK punctuation; kana, ideographs and Hangul.
        0x3001...0x3003, 0x3008...0x3011, 0x3014...0x301F => .punctuation,
        0x3041...0x3096, 0x30A1...0x30FA, 0x4E00...0x9FFF, 0xAC00...0xD7A3 => .other,
        // Fullwidth punctuation.
        0xFF01...0xFF0F, 0xFF1A...0xFF20, 0xFF3B...0xFF40, 0xFF5B...0xFF65 => .punctuation,
        // Emoji and pictographs.
        0x1F300...0x1F64F, 0x1F680...0x1F6FF, 0x1F900...0x1F9FF, 0x1FA70...0x1FAFF => .punctuation,
        else => .unknown,
    };
}

/// The character a numeric reference names, as CommonMark decodes it: 0, a surrogate and what
/// is beyond Unicode are U+FFFD.
pub fn numeric(cp: u32) u21 {
    if (cp == 0 or cp > 0x10FFFF or (cp >= 0xD800 and cp <= 0xDFFF)) return 0xFFFD;
    return @intCast(cp);
}

/// The names of HTML's references that are decoded; any other is not sure, as HTML has some two
/// thousand.
const named = [_]struct { []const u8, []const u8 }{
    .{ "amp", "&" },  .{ "lt", "<" },        .{ "gt", ">" }, .{ "quot", "\"" },
    .{ "apos", "'" }, .{ "nbsp", "\u{A0}" },
    .{ "copy", "©" },
    .{ "reg", "®" },
    .{ "trade", "™" },
    .{ "hellip", "…" },
    .{ "mdash", "—" },
    .{ "ndash", "–" },
    .{ "lsquo", "‘" },
    .{ "rsquo", "’" },
    .{ "ldquo", "“" },
    .{ "rdquo", "”" },
    .{ "laquo", "«" },
    .{ "raquo", "»" },
    .{ "middot", "·" },
    .{ "times", "×" },
    .{ "divide", "÷" },
    .{ "deg", "°" },
    .{ "plusmn", "±" },
    .{ "para", "¶" },
    .{ "sect", "§" },
    .{ "euro", "€" },
    .{ "pound", "£" },
    .{ "yen", "¥" },
    .{ "cent", "¢" },
    .{ "bull", "•" },
};

pub fn entity(name: []const u8) ?[]const u8 {
    for (named) |entry| if (std.mem.eql(u8, entry[0], name)) return entry[1];
    return null;
}

/// A reference to a character at the start of `text`, `&` first: its length, and its text, or
/// null for a name not known. Null where `text` starts none.
pub const Reference = struct { len: usize, text: ?[]const u8 };

pub fn reference(text: []const u8, buf: *[4]u8) ?Reference {
    if (text.len < 3 or text[0] != '&') return null;
    if (text[1] == '#') {
        const hex = text.len > 2 and (text[2] == 'x' or text[2] == 'X');
        const digits_at: usize = if (hex) 3 else 2;
        const most: usize = if (hex) 6 else 7;
        var end = digits_at;
        while (end < text.len and end - digits_at < most and
            (if (hex) std.ascii.isHex(text[end]) else std.ascii.isDigit(text[end]))) end += 1;
        if (end == digits_at or end >= text.len or text[end] != ';') return null;
        const value = std.fmt.parseInt(u32, text[digits_at..end], if (hex) 16 else 10) catch return null;
        const len = std.unicode.utf8Encode(numeric(value), buf) catch unreachable;
        return .{ .len = end + 1, .text = buf[0..len] };
    }
    if (!std.ascii.isAlphabetic(text[1])) return null;
    var end: usize = 2;
    while (end < text.len and end < 33 and std.ascii.isAlphanumeric(text[end])) end += 1;
    // HTML names no character with one letter.
    if (end >= text.len or text[end] != ';' or end == 2) return null;
    return .{ .len = end + 1, .text = entity(text[1..end]) };
}
