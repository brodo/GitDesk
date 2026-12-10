//! The text of a paragraph or a heading as styled runs, read as CommonMark 0.31.2 reads inlines
//! (its appendix, "Processing emphasis", for the delimiters), with GitHub's extensions for text
//! struck through and for bare addresses. What a run can't hold, an image, HTML, a link's title
//! or a link by reference, and what the reading is not sure of, is `error.Opaque`.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Run = @import("gitdesk_machine").types.Run;
const chars = @import("chars.zig");

pub const Error = Allocator.Error || error{Opaque};

/// The runs of `text`, the lines of a paragraph joined by line feeds, allocated in `arena`.
/// `definitions` says that the text as a whole may define links by reference, which a pair of
/// brackets may then use.
pub fn runs(arena: Allocator, text: []const u8, definitions: bool) Error![]const Run {
    var p: Inlines = .{ .arena = arena, .src = text, .definitions = definitions };
    var i: usize = 0;
    while (i < text.len) {
        const c = text[i];
        i = switch (c) {
            0 => return error.Opaque,
            '\n' => try p.lineBreak(i),
            '\\' => try p.backslash(i),
            '`' => try p.codeSpan(i),
            '*', '_', '~' => try p.delimiterRun(i),
            '[' => try p.openBracket(i),
            '!' => if (i + 1 < text.len and text[i + 1] == '[') return error.Opaque else try p.literal(i, 1),
            ']' => try p.closeBracket(i),
            '<' => try p.angle(i),
            '&' => try p.reference(i),
            '@' => if (emailAround(text, i)) return error.Opaque else try p.literal(i, 1),
            'h', 'H', 'w', 'W', 'f', 'F' => try p.bareAddress(i),
            else => try p.literal(i, 1),
        };
    }
    try p.flush();
    try p.processEmphasis(0);
    return p.flatten();
}

const Style = enum { bold, italic, strike };

const Node = struct {
    kind: enum { text, code, delimiter, open, close, linkOpen, linkClose, hardBreak, softBreak },
    /// A text's or a code span's text, a delimiter run's characters, an open link's address.
    text: []const u8 = "",
    style: Style = .bold,
    next: ?u32 = null,
    prev: ?u32 = null,
    // A delimiter run's: its character, how many are left of it and how many it had, and whether
    // it can open or close emphasis and is still on the stack.
    char: u8 = 0,
    count: usize = 0,
    length: usize = 0,
    canOpen: bool = false,
    canClose: bool = false,
    active: bool = false,
};

/// A `[` that may open a link: its node, the delimiters below it, and whether a link may still
/// close it.
const Bracket = struct { node: u32, delimiters: usize, active: bool = true };

const Inlines = struct {
    arena: Allocator,
    src: []const u8,
    definitions: bool,
    nodes: std.ArrayList(Node) = .empty,
    first: ?u32 = null,
    last: ?u32 = null,
    delimiters: std.ArrayList(u32) = .empty,
    brackets: std.ArrayList(Bracket) = .empty,
    /// Text read and not yet a node.
    pending: std.ArrayList(u8) = .empty,

    fn n(p: *Inlines, id: u32) *Node {
        return &p.nodes.items[id];
    }

    fn flush(p: *Inlines) Allocator.Error!void {
        if (p.pending.items.len == 0) return;
        const text = try p.arena.dupe(u8, p.pending.items);
        p.pending.clearRetainingCapacity();
        _ = try p.appendNode(.{ .kind = .text, .text = text });
    }

    /// Appends `node`, the text pending before it.
    fn append(p: *Inlines, node: Node) Allocator.Error!u32 {
        try p.flush();
        return p.appendNode(node);
    }

    fn appendNode(p: *Inlines, node: Node) Allocator.Error!u32 {
        const id: u32 = @intCast(p.nodes.items.len);
        var with = node;
        with.prev = p.last;
        try p.nodes.append(p.arena, with);
        if (p.last) |last| p.n(last).next = id else p.first = id;
        p.last = id;
        return id;
    }

    fn insertAfter(p: *Inlines, at: u32, node: Node) Allocator.Error!void {
        const id: u32 = @intCast(p.nodes.items.len);
        var with = node;
        with.prev = at;
        with.next = p.n(at).next;
        try p.nodes.append(p.arena, with);
        if (with.next) |next| p.n(next).prev = id else p.last = id;
        p.n(at).next = id;
    }

    fn insertBefore(p: *Inlines, at: u32, node: Node) Allocator.Error!void {
        if (p.n(at).prev) |prev| return p.insertAfter(prev, node);
        const id: u32 = @intCast(p.nodes.items.len);
        var with = node;
        with.next = at;
        try p.nodes.append(p.arena, with);
        p.n(at).prev = id;
        p.first = id;
    }

    fn literal(p: *Inlines, i: usize, len: usize) Allocator.Error!usize {
        try p.pending.appendSlice(p.arena, p.src[i .. i + len]);
        return i + len;
    }

    fn skipSpaces(p: *Inlines, from: usize) usize {
        var i = from;
        while (i < p.src.len and (p.src[i] == ' ' or p.src[i] == '\t')) i += 1;
        return i;
    }

    /// A line's end: a hard break after two spaces or more, else a soft one; the spaces around it
    /// are dropped.
    fn lineBreak(p: *Inlines, i: usize) Allocator.Error!usize {
        var spaces: usize = 0;
        while (p.pending.items.len > 0 and p.pending.items[p.pending.items.len - 1] == ' ') {
            _ = p.pending.pop();
            spaces += 1;
        }
        while (p.pending.items.len > 0 and p.pending.items[p.pending.items.len - 1] == '\t') _ = p.pending.pop();
        _ = try p.append(.{ .kind = if (spaces >= 2) .hardBreak else .softBreak });
        return p.skipSpaces(i + 1);
    }

    fn backslash(p: *Inlines, i: usize) Allocator.Error!usize {
        if (i + 1 < p.src.len and p.src[i + 1] == '\n') {
            _ = try p.append(.{ .kind = .hardBreak });
            return p.skipSpaces(i + 2);
        }
        if (i + 1 < p.src.len and std.ascii.isPunctuation(p.src[i + 1])) return p.literal(i + 1, 1);
        return p.literal(i, 1);
    }

    fn codeSpan(p: *Inlines, i: usize) Allocator.Error!usize {
        const len = runLength(p.src, i);
        var at = i + len;
        while (std.mem.findScalar(u8, p.src[at..], '`')) |found| {
            const close = at + found;
            const close_len = runLength(p.src, close);
            if (close_len == len) {
                const content = try p.arena.dupe(u8, p.src[i + len .. close]);
                std.mem.replaceScalar(u8, content, '\n', ' ');
                var code: []const u8 = content;
                if (code.len >= 2 and code[0] == ' ' and code[code.len - 1] == ' ' and
                    std.mem.findNone(u8, code, " ") != null) code = code[1 .. code.len - 1];
                _ = try p.append(.{ .kind = .code, .text = code });
                return close + len;
            }
            at = close + close_len;
        }
        return p.literal(i, len);
    }

    fn delimiterRun(p: *Inlines, i: usize) Error!usize {
        const c = p.src[i];
        const len = runLength(p.src, i);
        const before = chars.before(p.src, i);
        const after = chars.after(p.src, i + len);
        if (before == .unknown or after == .unknown) return error.Opaque;
        const left = after != .whitespace and
            (after != .punctuation or before == .whitespace or before == .punctuation);
        const right = before != .whitespace and
            (before != .punctuation or after == .whitespace or after == .punctuation);
        const can_open = if (c == '_') left and (!right or before == .punctuation) else left;
        const can_close = if (c == '_') right and (!left or after == .punctuation) else right;
        if (!can_open and !can_close) return p.literal(i, len);
        // GitHub strikes through text between one tilde or two; two alone are read here.
        if (c == '~' and len != 2) return error.Opaque;
        const id = try p.append(.{
            .kind = .delimiter,
            .text = p.src[i .. i + len],
            .char = c,
            .count = len,
            .length = len,
            .canOpen = can_open,
            .canClose = can_close,
            .active = true,
        });
        try p.delimiters.append(p.arena, id);
        return i + len;
    }

    fn openBracket(p: *Inlines, i: usize) Allocator.Error!usize {
        const id = try p.append(.{ .kind = .text, .text = "[" });
        try p.brackets.append(p.arena, .{ .node = id, .delimiters = p.delimiters.items.len });
        return i + 1;
    }

    fn closeBracket(p: *Inlines, i: usize) Error!usize {
        const opener = p.brackets.pop() orelse return p.literal(i, 1);
        if (opener.active) {
            if (try p.inlineLink(i + 1)) |link| {
                try p.flush();
                // A run holds no link without text, nor one to no address.
                if (p.last == opener.node or link.address.len == 0) return error.Opaque;
                try p.processEmphasis(opener.delimiters);
                p.n(opener.node).kind = .linkOpen;
                p.n(opener.node).text = link.address;
                _ = try p.append(.{ .kind = .linkClose });
                for (p.brackets.items) |*earlier| earlier.active = false;
                return link.end;
            }
            // A link by reference, `[a]`, `[a][]` or `[a][b]`, where the text defines any.
            if (p.definitions) return error.Opaque;
        }
        return p.literal(i, 1);
    }

    const Link = struct { address: []const u8, end: usize };

    /// The destination of an inline link `(…)` at `at`; a link with a title is opaque.
    fn inlineLink(p: *Inlines, at: usize) Error!?Link {
        const s = p.src;
        if (at >= s.len or s[at] != '(') return null;
        var i = skipWhitespace(s, at + 1);
        var raw: []const u8 = "";
        if (i < s.len and s[i] == '<') {
            var j = i + 1;
            while (j < s.len and s[j] != '>') : (j += 1) {
                if (s[j] == '\n' or s[j] == '<') return null;
                if (s[j] == '\\' and j + 1 < s.len and std.ascii.isPunctuation(s[j + 1])) j += 1;
            }
            if (j >= s.len) return null;
            raw = s[i + 1 .. j];
            i = j + 1;
        } else if (i < s.len and s[i] != ')') {
            var j = i;
            var depth: usize = 0;
            while (j < s.len) : (j += 1) {
                const c = s[j];
                if (c == '\\' and j + 1 < s.len and std.ascii.isPunctuation(s[j + 1])) {
                    j += 1;
                } else if (c == '(') {
                    depth += 1;
                    if (depth > 32) return null;
                } else if (c == ')') {
                    if (depth == 0) break;
                    depth -= 1;
                } else if (c <= ' ' or c == 0x7F) break;
            }
            if (j == i or depth != 0) return null;
            raw = s[i..j];
            i = j;
        }
        const after = skipWhitespace(s, i);
        if (after < s.len and s[after] == ')') {
            return .{ .address = try unescape(p.arena, raw), .end = after + 1 };
        }
        if (after > i and after < s.len and (s[after] == '"' or s[after] == '\'' or s[after] == '(')) {
            return error.Opaque;
        }
        return null;
    }

    /// An autolink `<…>`; what may be HTML is opaque.
    fn angle(p: *Inlines, i: usize) Error!usize {
        const s = p.src;
        if (autolinkEnd(s, i)) |auto| {
            if (p.brackets.items.len > 0) return error.Opaque;
            const text = s[i + 1 .. auto.end - 1];
            const address = if (auto.email) try std.mem.concat(p.arena, u8, &.{ "mailto:", text }) else text;
            try p.addLink(address, text);
            return auto.end;
        }
        if (i + 1 < s.len and (std.ascii.isAlphabetic(s[i + 1]) or s[i + 1] == '/' or s[i + 1] == '!' or
            s[i + 1] == '?')) return error.Opaque;
        return p.literal(i, 1);
    }

    fn addLink(p: *Inlines, address: []const u8, text: []const u8) Allocator.Error!void {
        _ = try p.append(.{ .kind = .linkOpen, .text = address });
        _ = try p.append(.{ .kind = .text, .text = text });
        _ = try p.append(.{ .kind = .linkClose });
    }

    fn reference(p: *Inlines, i: usize) Error!usize {
        var buf: [4]u8 = undefined;
        const ref = chars.reference(p.src[i..], &buf) orelse return p.literal(i, 1);
        const text = ref.text orelse return error.Opaque;
        _ = try p.append(.{ .kind = .text, .text = try p.arena.dupe(u8, text) });
        return i + ref.len;
    }

    /// A bare address, as GitHub links it: `https://…`, `http://…` or `www.…` after the line's
    /// start, a space, or `*`, `_`, `~` or `(`.
    fn bareAddress(p: *Inlines, i: usize) Error!usize {
        const s = p.src;
        if (i > 0 and std.mem.findScalar(u8, " \t\n*_~(", s[i - 1]) == null) return p.literal(i, 1);
        const prefixes = [_][]const u8{ "https://", "http://", "www.", "ftp://" };
        const prefix = for (prefixes) |prefix| {
            if (std.ascii.startsWithIgnoreCase(s[i..], prefix)) break prefix;
        } else return p.literal(i, 1);
        // What GitHub does with an address in capitals or of FTP is not sure.
        if (!std.mem.startsWith(u8, s[i..], prefix) or prefix[0] == 'f') return error.Opaque;
        if (p.brackets.items.len > 0) return error.Opaque;
        var end = i;
        while (end < s.len and s[end] != '<' and !std.ascii.isWhitespace(s[end])) end += 1;
        end = try trimAddress(s, i, end);
        const www = prefix[0] == 'w';
        const host_start = i + if (www) 0 else prefix.len;
        var host_end = host_start;
        while (host_end < end and (std.ascii.isAlphanumeric(s[host_end]) or
            std.mem.findScalar(u8, "._-", s[host_end]) != null)) host_end += 1;
        const host = s[host_start..host_end];
        if (host_end < end and s[host_end] >= 0x80) return error.Opaque;
        if (host.len == 0 or (www and host.len == prefix.len)) return error.Opaque;
        // A host of segments of letters, digits and hyphens, with a period between two at least.
        if (std.mem.findScalar(u8, host, '.') == null or std.mem.findScalar(u8, host, '_') != null or
            host[0] == '.' or host[host.len - 1] == '.' or std.mem.find(u8, host, "..") != null)
        {
            return error.Opaque;
        }
        const text = s[i..end];
        const address = if (www) try std.mem.concat(p.arena, u8, &.{ "http://", text }) else text;
        try p.addLink(address, text);
        return end;
    }

    /// CommonMark's "process emphasis", for the delimiters above `bottom`.
    fn processEmphasis(p: *Inlines, bottom: usize) Allocator.Error!void {
        var bottoms: [3][2][3]usize = @splat(@splat(@splat(bottom)));
        var current = bottom;
        while (current < p.delimiters.items.len) {
            const closer_id = p.delimiters.items[current];
            const closer = p.n(closer_id);
            if (!closer.active or !closer.canClose) {
                current += 1;
                continue;
            }
            const which: usize = switch (closer.char) {
                '*' => 0,
                '_' => 1,
                else => 2,
            };
            const floor = &bottoms[which][@intFromBool(closer.canOpen)][closer.length % 3];
            var found: ?usize = null;
            var at = current;
            while (at > @max(bottom, floor.*)) {
                at -= 1;
                const opener = p.n(p.delimiters.items[at]);
                if (!opener.active or !opener.canOpen or opener.char != closer.char) continue;
                const odd = closer.char != '~' and (closer.canOpen or opener.canClose) and
                    closer.length % 3 != 0 and (opener.length + closer.length) % 3 == 0;
                if (odd) continue;
                found = at;
                break;
            }
            const opener_at = found orelse {
                floor.* = current;
                if (!closer.canOpen) closer.active = false;
                current += 1;
                continue;
            };
            const opener_id = p.delimiters.items[opener_at];
            const opener = p.n(opener_id);
            // The inserts at the end move the nodes, and these pointers with them.
            const use: usize = if (opener.count >= 2 and closer.count >= 2) 2 else 1;
            const style: Style = if (closer.char == '~') .strike else if (use == 2) .bold else .italic;
            for (p.delimiters.items[opener_at + 1 .. current]) |between| p.n(between).active = false;
            opener.count -= use;
            closer.count -= use;
            if (opener.count == 0) opener.active = false;
            const closer_done = closer.count == 0;
            if (closer_done) closer.active = false;
            try p.insertAfter(opener_id, .{ .kind = .open, .style = style });
            try p.insertBefore(closer_id, .{ .kind = .close, .style = style });
            if (closer_done) current += 1;
        }
        for (p.delimiters.items[bottom..]) |id| p.n(id).active = false;
        p.delimiters.shrinkRetainingCapacity(bottom);
    }

    fn flatten(p: *Inlines) Allocator.Error![]const Run {
        var out: std.ArrayList(Run) = .empty;
        var text: std.ArrayList(u8) = .empty;
        var styles: [3]usize = .{ 0, 0, 0 };
        var address: []const u8 = "";
        var at = p.first;
        var shape: Run = .{ .text = "" };
        while (at) |id| : (at = p.n(id).next) {
            const node = p.n(id);
            const piece: []const u8 = switch (node.kind) {
                .text, .code => node.text,
                .delimiter => node.text[0..node.count],
                .hardBreak => "\n",
                .softBreak => " ",
                .open, .close => {
                    const s = &styles[@backingInt(node.style)];
                    if (node.kind == .open) s.* += 1 else s.* -= 1;
                    continue;
                },
                .linkOpen => {
                    address = node.text;
                    continue;
                },
                .linkClose => {
                    address = "";
                    continue;
                },
            };
            if (piece.len == 0) continue;
            const next: Run = .{
                .text = "",
                .bold = styles[0] > 0,
                .italic = styles[1] > 0,
                .strike = styles[2] > 0,
                .code = node.kind == .code,
                .link = address,
            };
            if (text.items.len > 0 and !sameStyle(shape, next)) {
                shape.text = try text.toOwnedSlice(p.arena);
                try out.append(p.arena, shape);
            }
            shape = next;
            try text.appendSlice(p.arena, piece);
        }
        if (text.items.len > 0) {
            shape.text = try text.toOwnedSlice(p.arena);
            try out.append(p.arena, shape);
        }
        return out.items;
    }
};

/// `text` with its backslash escapes and references decoded, in `arena`.
pub fn unescape(arena: Allocator, text: []const u8) Error![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < text.len) {
        if (text[i] == '\\' and i + 1 < text.len and std.ascii.isPunctuation(text[i + 1])) {
            try out.append(arena, text[i + 1]);
            i += 2;
            continue;
        }
        var buf: [4]u8 = undefined;
        if (chars.reference(text[i..], &buf)) |ref| {
            try out.appendSlice(arena, ref.text orelse return error.Opaque);
            i += ref.len;
            continue;
        }
        try out.append(arena, text[i]);
        i += 1;
    }
    return out.items;
}

fn sameStyle(a: Run, b: Run) bool {
    return a.bold == b.bold and a.italic == b.italic and a.strike == b.strike and a.code == b.code and
        std.mem.eql(u8, a.link, b.link);
}

fn runLength(s: []const u8, i: usize) usize {
    var end = i;
    while (end < s.len and s[end] == s[i]) end += 1;
    return end - i;
}

fn skipWhitespace(s: []const u8, from: usize) usize {
    var i = from;
    while (i < s.len and (s[i] == ' ' or s[i] == '\t' or s[i] == '\n')) i += 1;
    return i;
}

pub const Autolink = struct { end: usize, email: bool };

/// An autolink `<scheme:…>` or `<address@host>` that starts at `i`.
pub fn autolinkEnd(s: []const u8, i: usize) ?Autolink {
    const close = std.mem.findScalar(u8, s[i..], '>') orelse return null;
    const inner = s[i + 1 .. i + close];
    const end = i + close + 1;
    // A URI: a scheme of 2 to 32 characters, a colon, and no space, control or `<`.
    var scheme: usize = 0;
    while (scheme < inner.len and (std.ascii.isAlphanumeric(inner[scheme]) or
        std.mem.findScalar(u8, "+.-", inner[scheme]) != null)) scheme += 1;
    if (scheme >= 2 and scheme <= 32 and std.ascii.isAlphabetic(inner[0]) and scheme < inner.len and
        inner[scheme] == ':')
    {
        for (inner) |c| if (c <= ' ' or c == '<' or c == 0x7F) return null;
        return .{ .end = end, .email = false };
    }
    // An email address, as HTML's input of email checks it.
    const at = std.mem.findScalar(u8, inner, '@') orelse return null;
    if (at == 0) return null;
    for (inner[0..at]) |c| {
        if (!std.ascii.isAlphanumeric(c) and std.mem.findScalar(u8, ".!#$%&'*+/=?^_`{|}~-", c) == null) return null;
    }
    var labels = std.mem.splitScalar(u8, inner[at + 1 ..], '.');
    while (labels.next()) |label| {
        if (label.len == 0 or label.len > 63 or label[0] == '-' or label[label.len - 1] == '-') return null;
        for (label) |c| if (!std.ascii.isAlphanumeric(c) and c != '-') return null;
    }
    return .{ .end = end, .email = true };
}

/// Whether the `@` at `i` is within what GitHub links as an email address: a letter, a digit or
/// one of `.+_-` before it, and after it a host with a period.
pub fn emailAround(s: []const u8, i: usize) bool {
    if (i == 0 or !(std.ascii.isAlphanumeric(s[i - 1]) or std.mem.findScalar(u8, ".+_-", s[i - 1]) != null)) {
        return false;
    }
    var end = i + 1;
    var period = false;
    while (end < s.len and (std.ascii.isAlphanumeric(s[end]) or std.mem.findScalar(u8, "._-", s[end]) != null)) {
        if (s[end] == '.' and end > i + 1 and end + 1 < s.len and std.ascii.isAlphanumeric(s[end + 1])) period = true;
        end += 1;
    }
    return period;
}

/// The end of a bare address from `start` to `end` without what GitHub leaves out of it: the
/// punctuation that ends it, a `)` it doesn't open, and a reference to a character; a quote that
/// ends it is not sure.
fn trimAddress(s: []const u8, start: usize, end_in: usize) error{Opaque}!usize {
    var end = end_in;
    while (end > start) {
        const last = s[end - 1];
        if (std.mem.findScalar(u8, "?!.,:*_~", last) != null) {
            end -= 1;
        } else if (last == '\'' or last == '"') {
            return error.Opaque;
        } else if (last == ';') {
            var name = end - 1;
            while (name > start and std.ascii.isAlphabetic(s[name - 1])) name -= 1;
            end = if (name > start and name < end - 1 and s[name - 1] == '&') name - 1 else end - 1;
        } else if (last == ')') {
            const opening = std.mem.count(u8, s[start..end], "(");
            const closing = std.mem.count(u8, s[start..end], ")");
            if (closing <= opening) break;
            end -= 1;
        } else break;
    }
    return end;
}
