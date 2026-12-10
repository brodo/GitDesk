//! The blocks of a Markdown text as a tree, read line by line as CommonMark 0.31.2 reads them
//! (its appendix, "A parsing strategy", which cmark follows): the containers open at a line are
//! matched first, then the blocks a line starts, then its text is added to the block that takes
//! it. Every block keeps the lines it was read from. HTML blocks are read only for where they
//! end: `markdown.zig` makes them opaque.

const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Kind = enum {
    document,
    quote,
    list,
    item,
    paragraph,
    heading,
    rule,
    fencedCode,
    indentedCode,
    html,
};

/// A line a leaf block holds, from where its containers' marks end.
pub const Line = struct {
    text: []const u8,
    /// Its place among the text's lines.
    index: u32,
    /// Whether it continues a paragraph without the marks of the containers the paragraph is in.
    lazy: bool = false,
};

pub const Node = struct {
    kind: Kind,
    parent: ?u32,
    children: std.ArrayList(u32) = .empty,
    open: bool = true,
    /// The first and the last line of the text the block was read from; a container's last is
    /// its own, and its children's are read with `lastLine`.
    firstLine: u32,
    lastLine: u32,
    /// What a paragraph, a code block or an HTML block holds; a heading's text, one line.
    lines: std.ArrayList(Line) = .empty,
    /// A heading's level, and whether it is a paragraph underlined, whose lines are its text,
    /// or a line of `#`, whose closing `#`s its text still has.
    level: u8 = 0,
    setext: bool = false,
    /// A list's or an item's marker.
    list: ListData = .{},
    /// A fenced code block's fence, and its info string as written.
    fence: Fence = .{},
    info: []const u8 = "",
    /// An HTML block's kind, 1 to 7, which says where it ends.
    htmlKind: u8 = 0,
};

pub const ListData = struct {
    ordered: bool = false,
    /// `-`, `+` or `*` for a bullet; `.` or `)` after a number.
    char: u8 = 0,
    start: u32 = 0,
    markerOffset: usize = 0,
    padding: usize = 0,
};

const Fence = struct {
    char: u8 = 0,
    len: usize = 0,
    offset: usize = 0,
};

/// The bytes of the text a block was read from: its lines whole, from the start of the first to
/// the end of the last, without its line ending. A list item's are from its marker's line.
pub const Source = struct { start: usize, end: usize };

pub const Tree = struct {
    nodes: []const Node,
    /// The bytes of each line of the text, its line ending left out.
    lineStarts: []const usize,
    lineEnds: []const usize,

    pub fn node(tree: Tree, id: u32) *const Node {
        return &tree.nodes[id];
    }

    /// The last line of a block or of what it holds.
    pub fn lastLine(tree: Tree, id: u32) u32 {
        const n = tree.node(id);
        var last = n.lastLine;
        for (n.children.items) |child| last = @max(last, tree.lastLine(child));
        return last;
    }
};

const tab_stop = 4;

/// Reads `text` into a tree, allocated in `arena`; node 0 is the document.
pub fn parse(arena: Allocator, text: []const u8) Allocator.Error!Tree {
    var p: Parser = .{ .arena = arena };
    try p.nodes.append(arena, .{ .kind = .document, .parent = null, .firstLine = 0, .lastLine = 0 });
    var starts: std.ArrayList(usize) = .empty;
    var ends: std.ArrayList(usize) = .empty;
    var at: usize = 0;
    while (at < text.len) {
        var end = at;
        while (end < text.len and text[end] != '\n' and text[end] != '\r') end += 1;
        try starts.append(arena, at);
        try ends.append(arena, end);
        try p.line(text[at..end], @intCast(starts.items.len - 1));
        at = end;
        if (std.mem.startsWith(u8, text[at..], "\r\n")) {
            at += 2;
        } else if (at < text.len) at += 1;
    }
    while (p.tip != 0) p.close(p.tip);
    p.close(0);
    return .{ .nodes = p.nodes.items, .lineStarts = starts.items, .lineEnds = ends.items };
}

const Parser = struct {
    arena: Allocator,
    nodes: std.ArrayList(Node) = .empty,
    /// The deepest block open.
    tip: u32 = 0,

    // The line read and where in it the reading is: its byte, its column, and whether the tab
    // at that byte is consumed in part.
    text: []const u8 = "",
    index: u32 = 0,
    offset: usize = 0,
    column: usize = 0,
    partialTab: bool = false,
    firstNonspace: usize = 0,
    firstNonspaceColumn: usize = 0,
    indent: usize = 0,
    blank: bool = false,

    fn n(p: *Parser, id: u32) *Node {
        return &p.nodes.items[id];
    }

    fn peek(p: *Parser, at: usize) u8 {
        return if (at < p.text.len) p.text[at] else '\n';
    }

    fn findNonspace(p: *Parser) void {
        var to_tab = tab_stop - (p.column % tab_stop);
        p.firstNonspace = p.offset;
        p.firstNonspaceColumn = p.column;
        while (p.firstNonspace < p.text.len) : (p.firstNonspace += 1) {
            switch (p.text[p.firstNonspace]) {
                ' ' => {
                    p.firstNonspaceColumn += 1;
                    to_tab -= 1;
                    if (to_tab == 0) to_tab = tab_stop;
                },
                '\t' => {
                    p.firstNonspaceColumn += to_tab;
                    to_tab = tab_stop;
                },
                else => break,
            }
        }
        p.indent = p.firstNonspaceColumn - p.column;
        p.blank = p.firstNonspace >= p.text.len;
    }

    /// Moves on `count` bytes, or `count` columns where `columns`, of which a tab may be a part.
    fn advance(p: *Parser, count_in: usize, columns: bool) void {
        var count = count_in;
        while (count > 0 and p.offset < p.text.len) {
            if (p.text[p.offset] == '\t') {
                const to_tab = tab_stop - (p.column % tab_stop);
                if (columns) {
                    p.partialTab = to_tab > count;
                    const by = @min(count, to_tab);
                    p.column += by;
                    if (!p.partialTab) p.offset += 1;
                    count -= by;
                } else {
                    p.partialTab = false;
                    p.column += to_tab;
                    p.offset += 1;
                    count -= 1;
                }
            } else {
                p.partialTab = false;
                p.offset += 1;
                p.column += 1;
                count -= 1;
            }
        }
    }

    fn advanceToNonspace(p: *Parser) void {
        p.advance(p.firstNonspace - p.offset, false);
    }

    fn advanceToEnd(p: *Parser) void {
        p.advance(p.text.len - p.offset, false);
    }

    /// The rest of the line, a tab consumed in part given as the spaces left of it.
    fn rest(p: *Parser) Allocator.Error![]const u8 {
        if (!p.partialTab) return p.text[p.offset..];
        const spaces = tab_stop - (p.column % tab_stop);
        const out = try p.arena.alloc(u8, spaces + p.text.len - p.offset - 1);
        @memset(out[0..spaces], ' ');
        @memcpy(out[spaces..], p.text[p.offset + 1 ..]);
        return out;
    }

    fn addLine(p: *Parser, id: u32) Allocator.Error!void {
        try p.n(id).lines.append(p.arena, .{ .text = try p.rest(), .index = p.index });
        p.n(id).lastLine = p.index;
    }

    fn lastOpenChild(p: *Parser, id: u32) ?u32 {
        const children = p.n(id).children.items;
        if (children.len == 0) return null;
        const last = children[children.len - 1];
        return if (p.n(last).open) last else null;
    }

    fn close(p: *Parser, id: u32) void {
        const node = p.n(id);
        node.open = false;
        if (node.kind == .indentedCode) {
            while (node.lines.items.len > 0 and isBlank(node.lines.items[node.lines.items.len - 1].text)) {
                _ = node.lines.pop();
            }
            if (node.lines.items.len > 0) node.lastLine = node.lines.items[node.lines.items.len - 1].index;
        }
        if (node.parent) |parent| {
            if (p.tip == id) p.tip = parent;
        }
    }

    /// Closes the blocks open below `keep`.
    fn closeBelow(p: *Parser, keep: u32) void {
        while (p.tip != keep) p.close(p.tip);
    }

    fn addChild(p: *Parser, parent_in: u32, kind: Kind) Allocator.Error!u32 {
        var parent = parent_in;
        while (!canContain(p.n(parent).kind, kind)) {
            const up = p.n(parent).parent.?;
            p.close(parent);
            parent = up;
        }
        const id: u32 = @intCast(p.nodes.items.len);
        try p.nodes.append(p.arena, .{ .kind = kind, .parent = parent, .firstLine = p.index, .lastLine = p.index });
        try p.n(parent).children.append(p.arena, id);
        p.tip = id;
        return id;
    }

    fn line(p: *Parser, text: []const u8, index: u32) Allocator.Error!void {
        p.text = text;
        p.index = index;
        p.offset = 0;
        p.column = 0;
        p.partialTab = false;

        // The containers open, matched by the line's marks.
        var container: u32 = 0;
        var all_matched = true;
        while (p.lastOpenChild(container)) |child| {
            p.findNonspace();
            const matched = switch (p.n(child).kind) {
                .quote => p.quotePrefix(),
                .item => p.itemPrefix(child),
                .fencedCode => switch (p.fencePrefix(child)) {
                    .matched => true,
                    .unmatched => false,
                    .closed => return,
                },
                .indentedCode => p.indentedPrefix(),
                .html => p.n(child).htmlKind <= 5 or !p.blank,
                .paragraph => !p.blank,
                .document, .list, .heading, .rule => true,
            };
            if (!matched) {
                all_matched = false;
                break;
            }
            container = child;
        }
        const last_matched = container;
        // The lines of a quote and of a list's item are those whose marks or indent they match, a
        // line of `>` alone among them.
        if (!isBlank(text)) {
            var up: ?u32 = last_matched;
            while (up) |id| : (up = p.n(id).parent) {
                if (p.n(id).kind == .quote or p.n(id).kind == .item) p.n(id).lastLine = index;
            }
        }

        // The blocks the line starts.
        var maybe_lazy = p.n(p.tip).kind == .paragraph;
        var started = false;
        while (true) {
            const kind = p.n(container).kind;
            if (kind == .fencedCode or kind == .indentedCode or kind == .html) break;
            p.findNonspace();
            const indented = p.indent >= 4;
            const c = p.peek(p.firstNonspace);
            if (!indented and c == '>') {
                p.advance(p.firstNonspace + 1 - p.offset, false);
                if (p.peek(p.offset) == ' ' or p.peek(p.offset) == '\t') p.advance(1, true);
                try p.start(&started, last_matched);
                container = try p.addChild(container, .quote);
            } else if (!indented and atxLevel(p.text[p.firstNonspace..]) != null) {
                const level = atxLevel(p.text[p.firstNonspace..]).?;
                p.advance(p.firstNonspace + level - p.offset, false);
                try p.start(&started, last_matched);
                container = try p.addChild(container, .heading);
                p.n(container).level = level;
                p.findNonspace();
                p.advanceToNonspace();
                try p.addLine(container);
                p.close(container);
                return;
            } else if (!indented and fenceOpen(p.text[p.firstNonspace..]) != null) {
                const len = fenceOpen(p.text[p.firstNonspace..]).?;
                const fence: Fence = .{ .char = c, .len = len, .offset = p.indent };
                try p.start(&started, last_matched);
                container = try p.addChild(container, .fencedCode);
                p.n(container).fence = fence;
                p.n(container).info = std.mem.trim(u8, p.text[p.firstNonspace + len ..], " \t");
                p.advanceToEnd();
                return;
            } else if (!indented and htmlStart(p.text[p.firstNonspace..], kind == .paragraph) != null) {
                const html_kind = htmlStart(p.text[p.firstNonspace..], kind == .paragraph).?;
                try p.start(&started, last_matched);
                container = try p.addChild(container, .html);
                p.n(container).htmlKind = html_kind;
                break;
            } else if (!indented and kind == .paragraph and setextLevel(p.text[p.firstNonspace..]) != null) {
                p.n(container).kind = .heading;
                p.n(container).level = setextLevel(p.text[p.firstNonspace..]).?;
                p.n(container).setext = true;
                p.n(container).lastLine = p.index;
                p.close(container);
                return;
            } else if (!indented and !(kind == .paragraph and !all_matched) and isRule(p.text[p.firstNonspace..])) {
                try p.start(&started, last_matched);
                container = try p.addChild(container, .rule);
                p.close(container);
                return;
            } else if ((!indented or kind == .list) and p.indent < 4 and
                p.listMarker(kind == .paragraph) != null)
            {
                var data, const width = p.listMarker(kind == .paragraph).?;
                p.advance(p.firstNonspace + width - p.offset, false);
                const saved = .{ p.offset, p.column, p.partialTab };
                while (p.column - saved[1] <= 5 and (p.peek(p.offset) == ' ' or p.peek(p.offset) == '\t')) {
                    p.advance(1, true);
                }
                const spaces = p.column - saved[1];
                if (spaces >= 5 or spaces < 1 or p.offset >= p.text.len) {
                    data.padding = width + 1;
                    p.offset, p.column, p.partialTab = saved;
                    if (spaces > 0) p.advance(1, true);
                } else data.padding = width + spaces;
                data.markerOffset = p.indent;
                try p.start(&started, last_matched);
                if (kind != .list or !listsMatch(p.n(container).list, data)) {
                    container = try p.addChild(container, .list);
                    p.n(container).list = data;
                }
                container = try p.addChild(container, .item);
                p.n(container).list = data;
            } else if (indented and !maybe_lazy and !p.blank) {
                p.advance(tab_stop, true);
                try p.start(&started, last_matched);
                container = try p.addChild(container, .indentedCode);
                break;
            } else break;
            if (p.n(container).kind == .paragraph) break;
            maybe_lazy = false;
        }

        // The line's text, to the block that takes it.
        p.findNonspace();
        if (!started and p.tip != last_matched and container == last_matched and !p.blank and
            p.n(p.tip).kind == .paragraph)
        {
            try p.addLine(p.tip);
            const lines = p.n(p.tip).lines.items;
            lines[lines.len - 1].lazy = true;
            return;
        }
        p.closeBelow(container);
        switch (p.n(container).kind) {
            .fencedCode, .indentedCode => try p.addLine(container),
            .html => {
                try p.addLine(container);
                if (htmlEnds(p.n(container).htmlKind, p.text)) p.close(container);
            },
            .paragraph => if (!p.blank) try p.addLine(container),
            else => if (!p.blank) {
                p.advanceToNonspace();
                const para = try p.addChild(container, .paragraph);
                try p.addLine(para);
            },
        }
    }

    /// Before the first block a line starts, the blocks it didn't match are closed.
    fn start(p: *Parser, started: *bool, last_matched: u32) Allocator.Error!void {
        if (started.*) return;
        started.* = true;
        p.closeBelow(last_matched);
    }

    fn quotePrefix(p: *Parser) bool {
        if (p.indent > 3 or p.peek(p.firstNonspace) != '>') return false;
        p.advance(p.indent + 1, true);
        if (p.peek(p.offset) == ' ' or p.peek(p.offset) == '\t') p.advance(1, true);
        return true;
    }

    fn itemPrefix(p: *Parser, id: u32) bool {
        const data = p.n(id).list;
        if (p.indent >= data.markerOffset + data.padding) {
            p.advance(data.markerOffset + data.padding, true);
            return true;
        }
        if (p.blank and p.n(id).children.items.len > 0) {
            p.advanceToNonspace();
            return true;
        }
        return false;
    }

    fn fencePrefix(p: *Parser, id: u32) enum { matched, unmatched, closed } {
        const fence = p.n(id).fence;
        if (p.indent <= 3 and p.peek(p.firstNonspace) == fence.char) {
            const line_rest = p.text[p.firstNonspace..];
            var len: usize = 0;
            while (len < line_rest.len and line_rest[len] == fence.char) len += 1;
            if (len >= fence.len and isBlank(line_rest[len..])) {
                p.n(id).lastLine = p.index;
                p.close(id);
                return .closed;
            }
        }
        var left = fence.offset;
        while (left > 0 and (p.peek(p.offset) == ' ' or p.peek(p.offset) == '\t')) : (left -= 1) {
            p.advance(1, true);
        }
        return .matched;
    }

    fn indentedPrefix(p: *Parser) bool {
        if (p.indent >= 4) {
            p.advance(tab_stop, true);
            return true;
        }
        if (p.blank) {
            p.advanceToNonspace();
            return true;
        }
        return false;
    }

    /// A list item's marker where the line has one: its data and its width.
    fn listMarker(p: *Parser, interrupts_paragraph: bool) ?struct { ListData, usize } {
        const at = p.firstNonspace;
        var pos = at;
        var data: ListData = .{};
        const c = p.peek(pos);
        if (c == '-' or c == '+' or c == '*') {
            pos += 1;
            data.char = c;
        } else if (std.ascii.isDigit(c)) {
            var digits: usize = 0;
            while (digits < 9 and std.ascii.isDigit(p.peek(pos))) : (digits += 1) {
                data.start = data.start * 10 + (p.peek(pos) - '0');
                pos += 1;
            }
            const delimiter = p.peek(pos);
            if (delimiter != '.' and delimiter != ')') return null;
            if (interrupts_paragraph and data.start != 1) return null;
            pos += 1;
            data.ordered = true;
            data.char = delimiter;
        } else return null;
        const after = p.peek(pos);
        if (after != ' ' and after != '\t' and after != '\n') return null;
        if (interrupts_paragraph and isBlank(p.text[@min(pos, p.text.len)..])) return null;
        return .{ data, pos - at };
    }
};

fn canContain(parent: Kind, child: Kind) bool {
    return switch (parent) {
        .document, .quote, .item => child != .item,
        .list => child == .item,
        else => false,
    };
}

fn listsMatch(a: ListData, b: ListData) bool {
    return a.ordered == b.ordered and a.char == b.char;
}

pub fn isBlank(text: []const u8) bool {
    for (text) |c| if (c != ' ' and c != '\t') return false;
    return true;
}

/// An ATX heading's level, where `text`, from its first character not a space, starts one.
fn atxLevel(text: []const u8) ?u8 {
    var level: u8 = 0;
    while (level < text.len and text[level] == '#') level += 1;
    if (level == 0 or level > 6) return null;
    if (level < text.len and text[level] != ' ' and text[level] != '\t') return null;
    return level;
}

/// The length of a code fence's opening, where `text` starts one.
fn fenceOpen(text: []const u8) ?usize {
    if (text.len == 0 or (text[0] != '`' and text[0] != '~')) return null;
    var len: usize = 0;
    while (len < text.len and text[len] == text[0]) len += 1;
    if (len < 3) return null;
    if (text[0] == '`' and std.mem.findScalar(u8, text[len..], '`') != null) return null;
    return len;
}

fn setextLevel(text: []const u8) ?u8 {
    if (text.len == 0 or (text[0] != '=' and text[0] != '-')) return null;
    var len: usize = 0;
    while (len < text.len and text[len] == text[0]) len += 1;
    if (!isBlank(text[len..])) return null;
    return if (text[0] == '=') 1 else 2;
}

fn isRule(text: []const u8) bool {
    if (text.len == 0 or (text[0] != '-' and text[0] != '_' and text[0] != '*')) return false;
    var count: usize = 0;
    for (text) |c| {
        if (c == text[0]) {
            count += 1;
        } else if (c != ' ' and c != '\t') return false;
    }
    return count >= 3;
}

const raw_tags = [_][]const u8{ "pre", "script", "style", "textarea" };

const block_tags = [_][]const u8{
    "address",  "article",  "aside",    "base",       "basefont", "blockquote", "body",   "caption",
    "center",   "col",      "colgroup", "dd",         "details",  "dialog",     "dir",    "div",
    "dl",       "dt",       "fieldset", "figcaption", "figure",   "footer",     "form",   "frame",
    "frameset", "h1",       "h2",       "h3",         "h4",       "h5",         "h6",     "head",
    "header",   "hr",       "html",     "iframe",     "legend",   "li",         "link",   "main",
    "menu",     "menuitem", "nav",      "noframes",   "ol",       "optgroup",   "option", "p",
    "param",    "search",   "section",  "summary",    "table",    "tbody",      "td",     "tfoot",
    "th",       "thead",    "title",    "tr",         "track",    "ul",
};

/// The kind of HTML block `text`, from its first character not a space, starts; the seventh
/// can't interrupt a paragraph.
fn htmlStart(text: []const u8, in_paragraph: bool) ?u8 {
    if (text.len < 2 or text[0] != '<') return null;
    const after = text[1..];
    for (raw_tags) |tag| {
        if (std.ascii.startsWithIgnoreCase(after, tag) and endsTagName(after[tag.len..])) return 1;
    }
    if (std.mem.startsWith(u8, after, "!--")) return 2;
    if (after[0] == '?') return 3;
    if (after[0] == '!' and after.len > 1 and std.ascii.isAlphabetic(after[1])) return 4;
    if (std.mem.startsWith(u8, after, "![CDATA[")) return 5;
    const name = if (after[0] == '/') after[1..] else after;
    for (block_tags) |tag| {
        if (!std.ascii.startsWithIgnoreCase(name, tag)) continue;
        const tail = name[tag.len..];
        if (tail.len == 0 or tail[0] == ' ' or tail[0] == '\t' or tail[0] == '>' or
            std.mem.startsWith(u8, tail, "/>")) return 6;
    }
    if (!in_paragraph) {
        if (completeTag(text)) |end| if (isBlank(text[end..])) return 7;
    }
    return null;
}

fn endsTagName(tail: []const u8) bool {
    return tail.len == 0 or tail[0] == ' ' or tail[0] == '\t' or tail[0] == '>';
}

fn htmlEnds(kind: u8, text: []const u8) bool {
    return switch (kind) {
        1 => closesRawTag(text),
        2 => std.mem.find(u8, text, "-->") != null,
        3 => std.mem.find(u8, text, "?>") != null,
        4 => std.mem.findScalar(u8, text, '>') != null,
        5 => std.mem.find(u8, text, "]]>") != null,
        else => false,
    };
}

/// Whether `text` holds `</pre>`, `</script>`, `</style>` or `</textarea>`, in any case.
fn closesRawTag(text: []const u8) bool {
    var at: usize = 0;
    while (std.mem.find(u8, text[at..], "</")) |found| {
        const tail = text[at + found + 2 ..];
        for (raw_tags) |tag| {
            if (std.ascii.startsWithIgnoreCase(tail, tag) and tail.len > tag.len and tail[tag.len] == '>') return true;
        }
        at += found + 2;
    }
    return false;
}

/// Where a complete open or closing tag that starts `text` ends, as CommonMark's raw HTML has it.
pub fn completeTag(text: []const u8) ?usize {
    if (text.len < 3 or text[0] != '<') return null;
    var at: usize = 1;
    const closing = text[at] == '/';
    if (closing) at += 1;
    if (at >= text.len or !std.ascii.isAlphabetic(text[at])) return null;
    while (at < text.len and (std.ascii.isAlphanumeric(text[at]) or text[at] == '-')) at += 1;
    if (closing) {
        while (at < text.len and isSpace(text[at])) at += 1;
        return if (at < text.len and text[at] == '>') at + 1 else null;
    }
    while (true) {
        const before = at;
        while (at < text.len and isSpace(text[at])) at += 1;
        if (at >= text.len) return null;
        if (text[at] == '>') return at + 1;
        if (text[at] == '/') return if (at + 1 < text.len and text[at + 1] == '>') at + 2 else null;
        if (at == before) return null;
        // An attribute: its name, and maybe a value.
        if (!(std.ascii.isAlphabetic(text[at]) or text[at] == '_' or text[at] == ':')) return null;
        while (at < text.len and (std.ascii.isAlphanumeric(text[at]) or
            std.mem.findScalar(u8, "_.:-", text[at]) != null)) at += 1;
        var look = at;
        while (look < text.len and isSpace(text[look])) look += 1;
        if (look >= text.len or text[look] != '=') continue;
        at = look + 1;
        while (at < text.len and isSpace(text[at])) at += 1;
        if (at >= text.len) return null;
        if (text[at] == '"' or text[at] == '\'') {
            const end = std.mem.findScalar(u8, text[at + 1 ..], text[at]) orelse return null;
            at += end + 2;
        } else {
            const value_start = at;
            while (at < text.len and std.mem.findScalar(u8, " \t\n\"'=<>`", text[at]) == null) at += 1;
            if (at == value_start) return null;
        }
    }
}

fn isSpace(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\n';
}
