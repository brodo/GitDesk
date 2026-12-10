//! A file's lines tokenised one at a time by a language's grammar, as vscode-textmate's
//! `_tokenizeString` of `src/grammar/tokenizeString.ts` tokenises them, the stack of the rules
//! open kept from one line to the next; and the parts of each line whose scopes map to a
//! `SyntaxScope`, its spans (docs/adr/0288-the-diff-is-coloured-by-its-language.md, decision 2).

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const block = @import("block.zig");
const regex = @import("regex.zig");
const scopes = @import("scopes.zig");
const Grammar = @import("grammar.zig").Grammar;
const Ref = regex.Ref;
const Capture = scopes.Capture;
const SyntaxScope = scopes.SyntaxScope;
const Case = scopes.Case;

/// Bytes of a line, `start` to before `end`, whose scopes map to `scope`.
pub const Span = struct { start: u32, end: u32, scope: SyntaxScope };

/// A rule open, and those under it. Of its scopes only the innermost that maps to a `Case` is
/// kept, which is the case of what it holds.
const State = struct {
    parent: ?*State,
    rule: Ref,
    enter_pos: i32,
    anchor_pos: i32,
    begin_captured_eol: bool,
    /// The end of a begin_end, or the while of a begin_while, with its back-references filled in.
    end_rule: ?[]const u8,
    /// The case of its name, and of its content's.
    name_scope: ?Case,
    content_scope: ?Case,

    fn push(
        s: *State,
        arena: Allocator,
        rule: Ref,
        enter_pos: i32,
        anchor_pos: i32,
        eol: bool,
        end_rule: ?[]const u8,
        name_scope: ?Case,
        content_scope: ?Case,
    ) !*State {
        const n = try arena.create(State);
        n.* = .{
            .parent = s,
            .rule = rule,
            .enter_pos = enter_pos,
            .anchor_pos = anchor_pos,
            .begin_captured_eol = eol,
            .end_rule = end_rule,
            .name_scope = name_scope,
            .content_scope = content_scope,
        };
        return n;
    }

    fn withContentScope(s: *State, arena: Allocator, scope: ?Case) !*State {
        if (s.content_scope == scope) return s;
        const n = try arena.create(State);
        n.* = s.*;
        n.content_scope = scope;
        return n;
    }

    fn withEndRule(s: *State, arena: Allocator, end_rule: []const u8) !*State {
        if (s.end_rule) |e| if (std.mem.eql(u8, e, end_rule)) return s;
        const n = try arena.create(State);
        n.* = s.*;
        n.end_rule = end_rule;
        return n;
    }

    fn safePop(s: *State) *State {
        return s.parent orelse s;
    }

    fn hasSameRuleAs(s: *State, other: *State) bool {
        var el: ?*State = s;
        while (el) |e| : (el = e.parent) {
            if (e.enter_pos != other.enter_pos) break;
            if (e.rule.eql(other.rule)) return true;
        }
        return false;
    }

    fn reset(s: *State) void {
        var el: ?*State = s;
        while (el) |e| : (el = e.parent) {
            e.enter_pos = -1;
            e.anchor_pos = -1;
        }
    }
};

/// A scope pushed on another: its own case where it has one, the other's where not.
fn pushed(under: ?Case, scope: ?Case) ?Case {
    return scope orelse under;
}

const Token = struct { end: u32, scope: ?Case };

/// When the tokenising of a file is to stop, by the clock of `io`.
pub const Deadline = struct { io: Io, at: Io.Clock.Timestamp };

/// The lines of one file, tokenised in order by a grammar.
pub const Lines = struct {
    gpa: Allocator,
    grammar: *Grammar,
    /// What lasts from one line to the next: the states and their ends.
    states: std.heap.ArenaAllocator,
    /// What lasts for one line: the groups of matches, the names their captures fill in.
    line_arena: std.heap.ArenaAllocator,
    stack: ?*State = null,
    tokens: std.ArrayList(Token) = .empty,
    last_end: u32 = 0,
    /// The text searched now, the line or the part of it a capture holds, as the grammar names
    /// it for its scanners' last results (`Grammar.texts`).
    text: u64 = 0,
    deadline: ?Deadline,
    /// Searches since the clock was last read.
    searches: u32 = 0,
    /// The time the grammar's scanners had taken to compile when the file began.
    compiled_before: i96,

    /// Where `deadline` is reached in a line, `next` fails as `OutOfTime`, and the lines after
    /// it are not tokenised. The time the grammar's scanners take to compile meanwhile, a
    /// language's first files', moves the deadline on: it counts the tokenising alone.
    pub fn init(gpa: Allocator, grammar: *Grammar, deadline: ?Deadline) Lines {
        return .{
            .gpa = gpa,
            .grammar = grammar,
            .states = .init(gpa),
            .line_arena = .init(gpa),
            .deadline = deadline,
            .compiled_before = grammar.compiling.nanoseconds,
        };
    }

    pub fn deinit(l: *Lines) void {
        l.tokens.deinit(l.gpa);
        l.line_arena.deinit();
        l.states.deinit();
    }

    /// Forgets the rules the lines before left open: the next line is tokenised as a file's
    /// first, by the same deadline, the time the scanners took to compile still left out.
    pub fn restart(l: *Lines) void {
        _ = l.states.reset(.retain_capacity);
        l.stack = null;
    }

    /// Tokenises the next line, without its line break, and appends its spans to `spans`, in
    /// order, apart, and each of a case other than the one before it where they meet. Fails as
    /// `BadRegex` where a regex the line needs doesn't compile.
    pub fn next(l: *Lines, line: []const u8, spans: *std.ArrayList(Span)) !void {
        _ = l.line_arena.reset(.retain_capacity);
        const la = l.line_arena.allocator();
        var is_first = false;
        const start: *State = if (l.stack) |s| start: {
            s.reset();
            break :start s;
        } else start: {
            is_first = true;
            break :start try l.initialState();
        };
        const text = try la.alloc(u8, line.len + 1);
        @memcpy(text[0..line.len], line);
        text[line.len] = '\n';
        l.tokens.clearRetainingCapacity();
        l.last_end = 0;
        l.stack = try l.tokenizeString(text, is_first, 0, start, true);
        try l.spansOf(line, spans);
    }

    fn initialState(l: *Lines) !*State {
        const g = l.grammar;
        const root = g.root();
        const scope = try l.nameOf(g.rule(root).name, "", &.{});
        const s = try l.states.allocator().create(State);
        s.* = .{
            .parent = null,
            .rule = root,
            .enter_pos = -1,
            .anchor_pos = -1,
            .begin_captured_eol = false,
            .end_rule = null,
            .name_scope = scope,
            .content_scope = scope,
        };
        return s;
    }

    /// The tokens of the line as spans: those whose case and text make one, within the line,
    /// joined where they meet.
    fn spansOf(l: *Lines, line: []const u8, spans: *std.ArrayList(Span)) !void {
        const first = spans.items.len;
        const len = line.len;
        var start: u32 = 0;
        for (l.tokens.items) |token| {
            const end: u32 = @min(token.end, @as(u32, @intCast(len)));
            defer start = token.end;
            if (end <= start) continue;
            const case = token.scope orelse continue;
            const scope = case.spanOf(line[start..end]) orelse continue;
            if (spans.items.len > first) {
                const last = &spans.items[spans.items.len - 1];
                if (last.end == start and last.scope == scope) {
                    last.end = end;
                    continue;
                }
            }
            try spans.append(l.gpa, .{ .start = start, .end = end, .scope = scope });
        }
        // The line holds the scope of the stack where no token was produced.
        if (l.tokens.items.len == 0 and len > 0) if (l.stack.?.content_scope) |case| {
            const scope = case.spanOf(line) orelse return;
            try spans.append(l.gpa, .{ .start = 0, .end = @intCast(len), .scope = scope });
        };
    }

    /// The case a rule's name gives, its captures filled in by a match.
    fn nameOf(l: *Lines, name: block.Name, line: []const u8, captures: []const Capture) !?Case {
        return switch (name) {
            .none => null,
            .scope => |case| case,
            .captures => |text| if (captures.len == 0)
                scopes.ofNames(text)
            else
                scopes.ofNames(try scopes.fillCaptures(l.line_arena.allocator(), text, line, captures)),
        };
    }

    fn produce(l: *Lines, scope: ?Case, end: i32) !void {
        const e: u32 = @intCast(end);
        if (l.last_end >= e) return;
        try l.tokens.append(l.gpa, .{ .end = e, .scope = scope });
        l.last_end = e;
    }

    fn search(l: *Lines, scanner: *regex.Scanner, line: []const u8, text: u64, pos: i32) !?regex.Match {
        if (l.deadline) |d| {
            l.searches += 1;
            if (l.searches >= 16) {
                l.searches = 0;
                var at = d.at;
                at.raw.nanoseconds += l.grammar.compiling.nanoseconds - l.compiled_before;
                if (Io.Clock.Timestamp.now(d.io, d.at.clock).compare(.gte, at)) return error.OutOfTime;
            }
        }
        return scanner.findNextMatch(l.line_arena.allocator(), line, text, @intCast(pos));
    }

    fn tokenizeString(
        l: *Lines,
        line: []const u8,
        is_first_in: bool,
        pos_in: i32,
        stack_in: *State,
        check_while: bool,
    ) !*State {
        l.grammar.texts += 1;
        l.text = l.grammar.texts;
        const text = l.text;
        const g = l.grammar;
        const sa = l.states.allocator();
        const line_len: i32 = @intCast(line.len);
        var is_first = is_first_in;
        var pos = pos_in;
        var stack = stack_in;
        var anchor: i32 = -1;

        if (check_while) {
            const w = try l.checkWhileConditions(line, is_first, pos, stack);
            stack = w.stack;
            pos = w.pos;
            is_first = w.is_first;
            anchor = w.anchor;
        }

        while (true) {
            const scanner = try g.scannerOf(stack.rule, stack.end_rule, is_first, pos == anchor);
            const m = try l.search(scanner, line, text, pos) orelse {
                try l.produce(stack.content_scope, line_len);
                return stack;
            };
            const caps = m.captures;
            const has_advanced = caps.len > 0 and caps[0].end > pos;

            if (m.target.eql(Ref.end)) {
                const popped_view = g.rule(stack.rule);
                try l.produce(stack.content_scope, caps[0].start);
                stack = try stack.withContentScope(sa, stack.name_scope);
                try l.handleCaptures(line, is_first, stack, stack.rule.part, popped_view.endCaptures(), caps);
                try l.produce(stack.content_scope, caps[0].end);
                const popped = stack;
                stack = stack.parent.?;
                anchor = popped.anchor_pos;
                if (!has_advanced and popped.enter_pos == pos) {
                    // A rule pushed and popped without advancing: the rest of the line is the
                    // rule's, as vscode-textmate has it.
                    stack = popped;
                    try l.produce(stack.content_scope, line_len);
                    return stack;
                }
            } else {
                const matched = m.target;
                const view = g.rule(matched);
                try l.produce(stack.content_scope, caps[0].start);
                const before_push = stack;
                const name_scope = pushed(stack.content_scope, try l.nameOf(view.name, line, caps));
                const eol = caps[0].end == line_len;
                stack = try stack.push(sa, matched, pos, anchor, eol, null, name_scope, name_scope);

                switch (view.kind) {
                    .begin_end, .begin_while => {
                        try l.handleCaptures(line, is_first, stack, matched.part, view.beginCaptures(), caps);
                        try l.produce(stack.content_scope, caps[0].end);
                        anchor = caps[0].end;
                        const content_scope = pushed(name_scope, try l.nameOf(view.content_name, line, caps));
                        stack = try stack.withContentScope(sa, content_scope);
                        const end = try g.endSource(matched);
                        if (end.has_back_references) {
                            stack = try stack.withEndRule(sa, try end.resolveBackReferences(sa, line, caps));
                        }
                        if (!has_advanced and before_push.hasSameRuleAs(stack)) {
                            // The rule is open at this place already: the rest of the line is the
                            // stack's.
                            stack = stack.parent.?;
                            try l.produce(stack.content_scope, line_len);
                            return stack;
                        }
                    },
                    .match => {
                        try l.handleCaptures(line, is_first, stack, matched.part, view.beginCaptures(), caps);
                        try l.produce(stack.content_scope, caps[0].end);
                        stack = stack.parent.?;
                        if (!has_advanced) {
                            // Neither advancing nor pushing or popping.
                            stack = stack.safePop();
                            try l.produce(stack.content_scope, line_len);
                            return stack;
                        }
                    },
                    else => unreachable,
                }
            }

            if (caps[0].end > pos) {
                pos = caps[0].end;
                is_first = false;
            }
        }
    }

    const WhileResult = struct { stack: *State, pos: i32, anchor: i32, is_first: bool };

    /// `_checkWhileConditions`: the begin_while rules open, outermost first, each kept where its
    /// while matches at the line's start, and those above the first that doesn't popped.
    fn checkWhileConditions(
        l: *Lines,
        line: []const u8,
        is_first_in: bool,
        pos_in: i32,
        stack_in: *State,
    ) !WhileResult {
        const g = l.grammar;
        var anchor: i32 = if (stack_in.begin_captured_eol) 0 else -1;
        var is_first = is_first_in;
        var pos = pos_in;
        var stack = stack_in;

        var whiles: std.ArrayList(*State) = .empty;
        var node: ?*State = stack;
        while (node) |n| : (node = n.parent) {
            if (g.rule(n.rule).kind == .begin_while) try whiles.append(l.line_arena.allocator(), n);
        }
        while (whiles.pop()) |w| {
            const scanner = try g.whileScannerOf(w.rule, w.end_rule, is_first, pos == anchor);
            const m = try l.search(scanner, line, l.text, pos) orelse {
                stack = w.parent.?;
                break;
            };
            if (!m.target.eql(Ref.@"while")) {
                stack = w.parent.?;
                break;
            }
            if (m.captures.len > 0) {
                try l.produce(w.content_scope, m.captures[0].start);
                try l.handleCaptures(line, is_first, w, w.rule.part, g.rule(w.rule).endCaptures(), m.captures);
                try l.produce(w.content_scope, m.captures[0].end);
                anchor = m.captures[0].end;
                if (m.captures[0].end > pos) {
                    pos = m.captures[0].end;
                    is_first = false;
                }
            }
        }
        return .{ .stack = stack, .pos = pos, .anchor = anchor, .is_first = is_first };
    }

    const Local = struct { scope: ?Case, end: i32 };

    /// `handleCaptures`: the tokens of a match's groups, each with its capture's name over those
    /// around it, and a group tokenised again by its capture's patterns.
    fn handleCaptures(
        l: *Lines,
        line: []const u8,
        is_first: bool,
        stack: *State,
        part: u8,
        rules: block.List,
        caps: []const Capture,
    ) anyerror!void {
        if (rules.len == 0) return;
        const g = l.grammar;
        const sa = l.states.allocator();
        const n = @min(rules.len, caps.len);
        var local: std.ArrayList(Local) = .empty;
        const max_end = caps[0].end;

        for (0..n) |i| {
            const index = rules.get(@intCast(i));
            if (index == 0) continue;
            const capture_rule: Ref = .{ .part = part, .rule = @intCast(index - 1) };
            const cap = caps[i];
            if (cap.end - cap.start == 0) continue;
            if (cap.start > max_end) break;

            while (local.items.len > 0 and local.items[local.items.len - 1].end <= cap.start) {
                const top = local.pop().?;
                try l.produce(top.scope, top.end);
            }
            const around = if (local.items.len > 0) local.items[local.items.len - 1].scope else stack.content_scope;
            try l.produce(around, cap.start);

            const view = g.rule(capture_rule);
            if (view.retokenize()) |retokenize| {
                const name_scope = pushed(stack.content_scope, try l.nameOf(view.name, line, caps));
                const content_scope = pushed(name_scope, try l.nameOf(view.content_name, line, caps));
                const again: Ref = .{ .part = part, .rule = @intCast(retokenize) };
                const clone = try stack.push(sa, again, cap.start, -1, false, null, name_scope, content_scope);
                const within = line[0..@intCast(cap.end)];
                _ = try l.tokenizeString(within, is_first and cap.start == 0, cap.start, clone, false);
                continue;
            }

            if (view.name != .none) {
                const name = try l.nameOf(view.name, line, caps);
                try local.append(l.line_arena.allocator(), .{ .scope = pushed(around, name), .end = cap.end });
            }
        }
        while (local.pop()) |top| try l.produce(top.scope, top.end);
    }
};
