//! The macOS shell's layer, checked from its Swift source: a shell only draws views and reports
//! what the user does (ADR 0229). The build copies the `.swift` files of
//! `shells/macos/Sources/GitDesk/` and hands their folder to the test as `sources`; the test
//! tokenizes each (test/swift_tokens.zig) and holds three rules:
//!
//! - **Wording.** A string literal a person reads is one of the platform's words,
//!   `platform_words`; any other is reported. Where it stands decides whether a person reads it:
//!   a literal in a log line, an argument of a call of `log_calls`, is none, and neither is one
//!   where a name goes: an argument of a label of `name_labels` or of a call of `name_calls`, a
//!   value of a property of `name_properties`, a key of a subscript, a side of `==` or `!=`, and
//!   a `case`. One where a person reads it, an argument of a label of `wording_labels` or of a call
//!   of `wording_calls`, or a value of a property of `wording_properties`, is wording where it
//!   holds a letter. Anywhere else a literal is wording where it reads as words: it holds a letter
//!   and a space, or it is one word of a capital and small letters (`Cancel`, `Settings…`). A name
//!   as code writes it (`changes.files`, `GITDESK_UI_SCRIPT`, `GitDesk`, `com.apple.Terminal`) is
//!   none.
//!   What an element of accessibility says of itself, a value of an `accessibility…` property or
//!   what an override of one returns, is read too.
//! - **No text is built.** An interpolation that is no bare identifier is reported, but in a log
//!   line and where a name goes: an identifier may be made of values, as a row's of its path. So
//!   is a literal that holds a letter beside a `+` that joins it, but one written as a name
//!   (`"dividers." + name`), a separator of `joined` that holds a letter, and `String(format:)`.
//! - **IO** (files, processes, the environment, the workspace, the network, the user defaults,
//!   the keychain, the clipboard and the open and save panels), a use of a name of `io_names`,
//!   an initializer that reads `contentsOf:` a file or a `write(to:)`, only in the files of
//!   `io_files`.
//!
//! The literals inside an interpolation are checked as the others, and are of a log line or a
//! name where the literal around them is; a regex literal is one token, and holds none. The
//! files of `apart` draw nothing a person reads, and are checked for IO alone. What stays
//! reported is listed in `exceptions`, by file and what is reported, with why.
//!
//! What the check doesn't see, as it reads tokens and not where a value goes: a word of one
//! letter or written as a name (`"name"`) that a person reads where it ends up and not where it
//! is written; and IO behind a closure or a method of an object of another file, which is seen
//! where it is written.

const std = @import("std");
const tokens = @import("swift_tokens.zig");
const Token = tokens.Token;
const Allocator = std.mem.Allocator;

pub const Rule = enum { wording, built_text, io };

pub const File = struct {
    /// The name of the file in the shell's folder: `Sheets.swift`.
    path: []const u8,
    source: []const u8,
};

/// What is reported, which an exception names: the literal as written, quotes and all, for
/// wording; the source of the interpolation for built text; the name for IO.
pub const Violation = struct {
    path: []const u8,
    line: u32,
    rule: Rule,
    what: []const u8,

    pub fn format(v: Violation, w: *std.Io.Writer) std.Io.Writer.Error!void {
        try w.print("{s}:{d}: {s}: {s}", .{ v.path, v.line, @tagName(v.rule), v.what });
    }
};

pub const Exception = struct {
    path: []const u8,
    rule: Rule,
    what: []const u8,
    why: []const u8,
};

pub const Rules = struct {
    platform_words: []const []const u8,
    io_files: []const []const u8,
    apart: []const []const u8,
    exceptions: []const Exception,
};

/// The words of the platform, which stay in its shell (ADR 0229): its standard menus and their
/// items, its standard buttons, what it calls its file manager and its settings, and the app's
/// name as the bundle names it.
const platform_words = [_][]const u8{
    // The app menu, with the app's name, which also titles a window before its first event.
    "GitDesk",
    "Settings…",
    "Services",
    "Hide GitDesk",
    "Hide Others",
    "Show All",
    "Quit GitDesk",
    // The File menu.
    "File",
    "New Window",
    "Close",
    // The Edit menu, with its Find submenu.
    "Edit",
    "Undo",
    "Redo",
    "Cut",
    "Copy",
    "Paste",
    "Delete",
    "Select All",
    "Find",
    "Find…",
    "Find Next",
    "Find Previous",
    "Use Selection for Find",
    "Jump to Selection",
    // The Format menu, with its Font submenu.
    "Format",
    "Font",
    // The View menu, whose items say what they do now: AppKit words Show Toolbar.
    "View",
    "Hide Toolbar",
    "Show Sidebar",
    "Hide Sidebar",
    // The Window and Help menus.
    "Window",
    "Minimize",
    "Zoom",
    "Bring All to Front",
    "Help",
    // The file manager and the default program, in the menu of a file and of a conflicted file,
    // in the Repository menu, and in File for the file selected.
    "Show in Finder",
    "Reveal in Finder",
    "Open with Default Program",
    // The same as buttons of a conflicted file, which open another app.
    "Reveal in Finder…",
    "Open with Default Program…",
    "Reveal File in Finder",
    "Open File with Default Program",
    // The standard buttons, and the title of the settings' window.
    "OK",
    "Cancel",
    "Choose…",
    "Choose",
    "Settings",
    // The labels of the open panel that chooses the program a folder opens with, as Finder's
    // Open With › Other… words it.
    "Choose Application",
    "Open",
};

/// The files that do IO, each for what only it does.
const io_files = [_][]const u8{
    // Creates the core from the process's environment, finds git and the askpass helper of the
    // bundle, and writes the log of the session.
    "Bridge.swift",
    // The shell's effects: opens files and programs, lists the programs installed, moves a folder
    // to the Trash.
    "Effects.swift",
    // The UI script reads its file and the variable that names it, saves snapshots and runs its
    // shell commands.
    "UIScript.swift",
    // A driven session reads its commands from the folder the variable names, and writes its
    // pictures and answers there.
    "Drive.swift",
};

/// The files that draw nothing a person reads: the UI script, whose texts are its commands and the
/// lines of its log, for whoever runs the smoke test, and the driven session, whose texts answer
/// a command that can't be read.
const apart = [_][]const u8{ "UIScript.swift", "Drive.swift" };

/// What stays reported, and why.
const exceptions = [_]Exception{
    .{
        .path = "main.swift",
        .rule = .io,
        .what = "Bundle",
        .why = "the app's icon, from its bundle, for the Dock of an app started by its executable",
    },
    .{
        .path = "main.swift",
        .rule = .io,
        .what = "contentsOf",
        .why = "the app's icon, from its bundle, for the Dock of an app started by its executable",
    },
    .{
        .path = "Controls.swift",
        .rule = .io,
        .what = "UserDefaults",
        .why = "where the dividers of a split stand, kept as AppKit's autosave of a split view keeps them",
    },
    .{
        .path = "Window.swift",
        .rule = .io,
        .what = "UserDefaults",
        .why = "whether the sidebar is hidden and the widths of the window's panes, as AppKit's autosave keeps them",
    },
    .{
        .path = "Sidebar.swift",
        .rule = .io,
        .what = "UserDefaults",
        .why = "the groups of the sidebar a person expanded or closed, as an outline view's autosave of its " ++
            "expanded items keeps them",
    },
    .{
        .path = "FilesScreen.swift",
        .rule = .io,
        .what = "NSWorkspace",
        .why = "the Finder's icon of a file's type, by its name's extension, for a row of the tree of files: " ++
            "the system's image of a type, which reads no file",
    },
    .{
        .path = "Forms.swift",
        .rule = .io,
        .what = "NSOpenPanel",
        .why = "the Choose… button of a field of a folder, which puts the folder chosen in the field, as typing " ++
            "its path does: the core gets it as the field's edit",
    },
};

pub const rules: Rules = .{
    .platform_words = &platform_words,
    .io_files = &io_files,
    .apart = &apart,
    .exceptions = &exceptions,
};

/// The calls a log line is an argument of, by their name or their receiver and name.
const log_calls = [_][]const u8{
    "print",               "debugPrint",          "NSLog",  "os_log",           "fatalError",
    "precondition",        "preconditionFailure", "assert", "assertionFailure", "LogFile.report",
    "standardError.write",
};
/// The labels, calls and properties a name goes in: an identifier, a key, a symbol's name.
const name_labels = [_][]const u8{
    "identifier",       "id",         "forKey",               "keyEquivalent", "key",
    "systemSymbolName", "symbolName", "withBundleIdentifier", "forResource",   "withExtension",
    "separator",        "prefix",     "forInfoDictionaryKey", "named",
};
const name_calls = [_][]const u8{
    "NSUserInterfaceItemIdentifier", "Identifier", "PasteboardType", "setAccessibilityIdentifier",
};
const name_properties = [_][]const u8{ "identifier", "keyEquivalent" };
/// The labels, calls and properties a person reads.
const wording_labels = [_][]const u8{
    "title",
    "withTitle",
    "message",
    "messageText",
    "informativeText",
    "placeholderString",
    "toolTip",
    "help",
    "prompt",
    "label",
    "accessibilityDescription",
    "labelWithString",
    "wrappingLabelWithString",
    "checkboxWithTitle",
    "radioButtonWithTitle",
};
const wording_calls = [_][]const u8{
    "setAccessibilityLabel",            "setAccessibilityTitle",            "setAccessibilityHelp",
    "setAccessibilityValue",            "setAccessibilityValueDescription", "setAccessibilityRoleDescription",
    "setAccessibilityPlaceholderValue",
};
const wording_properties = [_][]const u8{
    "title",                         "stringValue",                  "placeholderString",
    "toolTip",                       "prompt",                       "messageText",
    "informativeText",               "help",                         "accessibilityLabel",
    "accessibilityTitle",            "accessibilityHelp",            "accessibilityValue",
    "accessibilityValueDescription", "accessibilityRoleDescription", "accessibilityPlaceholderValue",
};
/// The names of what does IO: files, processes, the environment, the workspace and the network;
/// what the app keeps between its runs, the user defaults and the keychain; and the open and save
/// panels, which read the disk and choose a file or a folder.
const io_names = [_][]const u8{
    "FileManager",         "FileHandle",               "Process",                   "ProcessInfo",
    "NSWorkspace",         "URLSession",               "Bundle",                    "getenv",
    "setenv",              "unsetenv",                 "fopen",                     "popen",
    "contentsOfFile",      "Pipe",                     "FileWrapper",               "NSFileCoordinator",
    "DispatchIO",          "posix_spawn",              "NSAppleScript",             "NSUserAppleScriptTask",
    "UserDefaults",        "NSUserDefaultsController", "NSUbiquitousKeyValueStore", "SecItemAdd",
    "SecItemCopyMatching", "SecItemUpdate",            "SecItemDelete",             "NSOpenPanel",
    "NSSavePanel",
};

/// What a literal is a part of, which the literals in its interpolations are too.
const Context = struct { log: bool = false, name: bool = false };

/// What `files` break of `with`, but the exceptions it lists.
pub fn check(a: Allocator, files: []const File, with: Rules) ![]const Violation {
    var out: std.ArrayList(Violation) = .empty;
    for (files) |file| {
        const all = try tokens.tokenize(a, file.source, 1);
        const at: At = .{ .path = file.path, .rules = with, .out = &out, .a = a };
        try at.checkTokens(all, .{});
    }
    return out.items;
}

/// The exceptions of `with` that `files` don't need.
pub fn unneeded(a: Allocator, files: []const File, with: Rules) ![]const Exception {
    var none = with;
    none.exceptions = &.{};
    const all = try check(a, files, none);
    var out: std.ArrayList(Exception) = .empty;
    for (with.exceptions) |e| {
        for (all) |v| {
            if (e.rule == v.rule and eql(e.path, v.path) and eql(e.what, v.what)) break;
        } else try out.append(a, e);
    }
    return out.items;
}

const At = struct {
    path: []const u8,
    rules: Rules,
    out: *std.ArrayList(Violation),
    a: Allocator,

    fn report(at: At, line: u32, rule: Rule, what: []const u8) !void {
        for (at.rules.exceptions) |e| {
            if (e.rule == rule and eql(e.path, at.path) and eql(e.what, what)) return;
        }
        try at.out.append(at.a, .{ .path = at.path, .line = line, .rule = rule, .what = what });
    }

    fn checkTokens(at: At, all: []const Token, outer: Context) !void {
        const io_allowed = has(at.rules.io_files, at.path);
        const words_apart = has(at.rules.apart, at.path);
        for (all, 0..) |token, i| {
            if (!io_allowed) if (ioName(all, i)) |name| try at.report(token.line, .io, name);
            if (!words_apart and !outer.log) if (formatCall(all, i)) |call| {
                if (!inLog(all, i)) try at.report(token.line, .built_text, call);
            };
            if (token.kind != .string) continue;
            const context: Context = .{
                .log = outer.log or inLog(all, i),
                .name = outer.name or standsAsName(all, i),
            };
            const parts = try tokens.segments(at.a, token);
            // A sentence joined of pieces: `count + " files"`, `names.joined(separator: " and ")`.
            if (!words_apart and !context.log) if (try joins(at.a, all, i, parts, context)) |how| {
                try at.report(token.line, .built_text, try std.fmt.allocPrint(at.a, "{s} {s}", .{ how, token.text }));
            };
            // A name may be made of values, such as the identifier of a row: no person reads it.
            if (!words_apart and !context.log and !context.name) {
                if (isWording(at.a, all, i, parts) and !platformWord(at.rules, parts))
                    try at.report(token.line, .wording, token.text);
                for (parts) |part| if (part.kind == .interpolation and !bare(part.text))
                    try at.report(part.line, .built_text, std.mem.trim(u8, part.text, " "));
            }
            for (parts) |part| if (part.kind == .interpolation)
                try at.checkTokens(try tokens.tokenize(at.a, part.text, part.line), context);
        }
    }
};

fn eql(x: []const u8, y: []const u8) bool {
    return std.mem.eql(u8, x, y);
}

fn has(list: []const []const u8, item: []const u8) bool {
    for (list) |x| if (eql(x, item)) return true;
    return false;
}

/// The name of what the token at `i` does IO with, if it does.
fn ioName(all: []const Token, i: usize) ?[]const u8 {
    const token = all[i];
    if (token.kind != .identifier) return null;
    if (has(&io_names, token.text)) return token.text;
    // The clipboard; the pasteboard AppKit hands a drag is the drag's own.
    if (eql(token.text, "general") and i >= 2 and all[i - 1].is(.punctuation, ".") and
        all[i - 2].is(.identifier, "NSPasteboard")) return "NSPasteboard.general";
    // What writes a file: `data.write(to: url)`, `text.write(toFile: path, atomically: true)`.
    if (eql(token.text, "write") and i + 3 < all.len and all[i + 1].is(.punctuation, "(") and
        (all[i + 2].is(.identifier, "to") or all[i + 2].is(.identifier, "toFile")) and
        all[i + 3].is(.punctuation, ":")) return "write(to:)";
    // An initializer that reads a file: `NSImage(contentsOf: url)`, `Data(contentsOf: url)`.
    if (eql(token.text, "contentsOf") and i >= 2 and all[i - 1].is(.punctuation, "(") and
        all[i - 2].kind == .identifier and std.ascii.isUpper(all[i - 2].text[0])) return token.text;
    return null;
}

/// The call that formats a text, if the token at `i` begins one: `String(format:)`,
/// `NSString(format:)`, `String.localizedStringWithFormat`.
fn formatCall(all: []const Token, i: usize) ?[]const u8 {
    const token = all[i];
    if (token.kind != .identifier) return null;
    if (token.is(.identifier, "localizedStringWithFormat")) return "localizedStringWithFormat";
    if (!eql(token.text, "String") and !eql(token.text, "NSString")) return null;
    if (i + 3 >= all.len or !all[i + 1].is(.punctuation, "(") or !all[i + 2].is(.identifier, "format") or
        !all[i + 3].is(.punctuation, ":")) return null;
    return if (eql(token.text, "String")) "String(format:)" else "NSString(format:)";
}

/// How the literal at `i`, of `parts`, joins a sentence, if it does: beside a `+` that joins it to
/// another text, where it holds a letter and isn't written as a name, or as the separator of
/// `joined` that holds a letter.
fn joins(a: Allocator, all: []const Token, i: usize, parts: []const tokens.Segment, context: Context) !?[]const u8 {
    const text = try said(a, parts);
    const letter = for (text) |c| {
        if (std.ascii.isAlphabetic(c)) break true;
    } else false;
    if (!letter) return null;
    if (labelOf(all, i)) |label| if (eql(label, "separator")) {
        var calls: Calls = .{ .all = all, .at = i };
        if (calls.next()) |call| if (eql(call.name, "joined")) return "joined(separator:)";
    };
    if (context.name or writtenAsName(text)) return null;
    if (i > 0 and (all[i - 1].is(.operator, "+") or all[i - 1].is(.operator, "+="))) return all[i - 1].text;
    if (i + 1 < all.len and all[i + 1].is(.operator, "+")) return "+";
    return null;
}

/// Whether `text` is written as a name, a key or a path: one word that holds a `.`, `_`, `:`, `/`
/// or `-`, as `dividers.` or `com.apple.Terminal`.
fn writtenAsName(text: []const u8) bool {
    if (std.mem.indexOfAny(u8, text, " \t") != null) return false;
    return std.mem.indexOfAny(u8, text, "._:/-") != null;
}

/// The label of the argument the token at `i` is, as in `f(x, title: "…")`.
fn labelOf(all: []const Token, i: usize) ?[]const u8 {
    if (i < 3 or !all[i - 1].is(.punctuation, ":") or all[i - 2].kind != .identifier) return null;
    if (!all[i - 3].is(.punctuation, "(") and !all[i - 3].is(.punctuation, ",")) return null;
    return all[i - 2].text;
}

/// The property the token at `i` is the value of, as in `x.title = "…"`.
fn propertyOf(all: []const Token, i: usize) ?[]const u8 {
    if (i < 3 or !all[i - 1].is(.operator, "=") or all[i - 2].kind != .identifier) return null;
    if (!all[i - 3].is(.punctuation, ".")) return null;
    return all[i - 2].text;
}

/// The calls the token at `i` is in an argument of, the innermost first, each by its name and its
/// receiver's, as in `standardError.write`.
const Calls = struct {
    all: []const Token,
    at: usize,

    fn next(calls: *Calls) ?struct { name: []const u8, receiver: ?[]const u8 } {
        var depth: usize = 0;
        while (calls.at > 0) {
            calls.at -= 1;
            const token = calls.all[calls.at];
            if (token.kind != .punctuation) continue;
            switch (token.text[0]) {
                ')', ']', '}' => depth += 1,
                '[' => depth -|= 1,
                '{' => if (depth == 0) return null else {
                    depth -= 1;
                },
                '(' => if (depth == 0) {
                    const open = calls.at;
                    if (open == 0 or calls.all[open - 1].kind != .identifier) continue;
                    const name = calls.all[open - 1].text;
                    const receiver = if (open >= 3 and calls.all[open - 2].is(.punctuation, ".") and
                        calls.all[open - 3].kind == .identifier) calls.all[open - 3].text else null;
                    return .{ .name = name, .receiver = receiver };
                } else {
                    depth -= 1;
                },
                else => {},
            }
        }
        return null;
    }
};

fn callIn(list: []const []const u8, name: []const u8, receiver: ?[]const u8) bool {
    for (list) |entry| {
        if (std.mem.indexOfScalar(u8, entry, '.')) |dot| {
            if (receiver) |r| if (eql(entry[0..dot], r) and eql(entry[dot + 1 ..], name)) return true;
        } else if (eql(entry, name)) return true;
    }
    return false;
}

/// Whether the literal at `i` is in a log line.
fn inLog(all: []const Token, i: usize) bool {
    var calls: Calls = .{ .all = all, .at = i };
    while (calls.next()) |call| if (callIn(&log_calls, call.name, call.receiver)) return true;
    return false;
}

/// Whether the literal at `i` stands where a name goes.
fn standsAsName(all: []const Token, i: usize) bool {
    if (labelOf(all, i)) |label| return has(&name_labels, label);
    if (propertyOf(all, i)) |property| return has(&name_properties, property);
    if (i >= 1) {
        const before = all[i - 1];
        if (before.is(.operator, "==") or before.is(.operator, "!=") or before.is(.identifier, "case")) return true;
        // A key of a subscript: `environment["HOME"]`, `userInfo?["NSObject"]`.
        if (before.is(.punctuation, "[") and i >= 2) {
            const of = all[i - 2];
            if (of.kind == .identifier or of.is(.punctuation, ")") or of.is(.punctuation, "]") or
                of.is(.operator, "?") or of.is(.operator, "!")) return true;
        }
    }
    if (i + 1 < all.len and (all[i + 1].is(.operator, "==") or all[i + 1].is(.operator, "!="))) return true;
    var calls: Calls = .{ .all = all, .at = i };
    if (calls.next()) |call| if (callIn(&name_calls, call.name, call.receiver)) return true;
    return false;
}

/// Whether the literal at `i`, of `parts`, is one a person reads.
fn isWording(a: Allocator, all: []const Token, i: usize, parts: []const tokens.Segment) bool {
    const text = said(a, parts) catch return true;
    const letter = for (text) |c| {
        if (std.ascii.isAlphabetic(c)) break true;
    } else false;
    if (!letter) return false;
    if (labelOf(all, i)) |label| if (has(&wording_labels, label)) return true;
    if (propertyOf(all, i)) |property| if (has(&wording_properties, property)) return true;
    var calls: Calls = .{ .all = all, .at = i };
    if (calls.next()) |call| if (callIn(&wording_calls, call.name, call.receiver)) return true;
    // What an element of accessibility says of itself, as VoiceOver reads it:
    // `override func accessibilityValue() -> Any? { "on" }`.
    if (functionOf(all, i)) |name| if (has(&wording_properties, name)) return true;
    return readsAsWords(text);
}

/// The name of the function whose body the token at `i` is in, or null.
fn functionOf(all: []const Token, i: usize) ?[]const u8 {
    var depth: usize = 0;
    var at = i;
    const open = while (at > 0) {
        at -= 1;
        const token = all[at];
        if (token.is(.punctuation, "}")) depth += 1;
        if (token.is(.punctuation, "{")) {
            if (depth == 0) break at;
            depth -= 1;
        }
    } else return null;
    // Back over the signature: `func name(…) -> Type`, which holds no brace.
    var k = open;
    while (k >= 2 and open - k < 40) {
        k -= 1;
        const token = all[k];
        if (token.is(.punctuation, "{") or token.is(.punctuation, "}") or token.is(.operator, "=")) return null;
        if (token.is(.identifier, "func") and all[k + 1].kind == .identifier) return all[k + 1].text;
    }
    return null;
}

/// The text the parts of a literal say, escapes taken out: a space for `\n`, `\t` and `\r`, and a
/// mark that is no letter for any other; an interpolation says nothing.
fn said(a: Allocator, parts: []const tokens.Segment) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (parts) |part| {
        if (part.kind != .text) continue;
        var i: usize = 0;
        while (i < part.text.len) : (i += 1) {
            const c = part.text[i];
            if (c != '\\') {
                try out.append(a, c);
                continue;
            }
            while (i + 1 < part.text.len and part.text[i + 1] == '#') i += 1;
            if (i + 1 >= part.text.len) break;
            i += 1;
            switch (part.text[i]) {
                'n', 't', 'r' => try out.append(a, ' '),
                'u' => {
                    while (i < part.text.len and part.text[i] != '}') i += 1;
                    try out.append(a, 0x01);
                },
                else => try out.append(a, 0x01),
            }
        }
    }
    return out.items;
}

/// Whether `text`, which holds a letter, reads as words: it holds a space, or it is one word of a
/// capital and small letters, which may end with marks that are no ASCII, such as `…`.
fn readsAsWords(text: []const u8) bool {
    if (std.mem.indexOfAny(u8, text, " \t") != null) return true;
    if (text.len < 2 or !std.ascii.isUpper(text[0]) or !std.ascii.isLower(text[1])) return false;
    for (text[1..]) |c| {
        if (c >= 0x80) continue;
        if (!std.ascii.isLower(c)) return false;
    }
    return true;
}

/// Whether the literal of `parts` is one of the platform's words.
fn platformWord(with: Rules, parts: []const tokens.Segment) bool {
    if (parts.len != 1 or parts[0].kind != .text) return false;
    return has(with.platform_words, parts[0].text);
}

/// Whether the source of an interpolation is a bare identifier.
fn bare(source: []const u8) bool {
    const name = std.mem.trim(u8, source, " ");
    if (name.len == 0 or !std.ascii.isAlphabetic(name[0]) and name[0] != '_') return false;
    for (name) |c| if (!std.ascii.isAlphanumeric(c) and c != '_') return false;
    return true;
}

// ---- the shell ----

const sources = @import("swift_paths").sources;

/// The `.swift` files of the shell, from the copy the build made.
fn shellFiles(a: Allocator) ![]const File {
    const io = std.testing.io;
    var dir = try std.Io.Dir.cwd().openDir(io, sources, .{ .iterate = true });
    defer dir.close(io);
    var out: std.ArrayList(File) = .empty;
    var it = dir.iterate();
    while (try it.next(io)) |entry| {
        if (entry.kind != .file or !std.mem.endsWith(u8, entry.name, ".swift")) continue;
        try out.append(a, .{
            .path = try a.dupe(u8, entry.name),
            .source = try dir.readFileAlloc(io, entry.name, a, .unlimited),
        });
    }
    std.mem.sort(File, out.items, {}, struct {
        fn less(_: void, x: File, y: File) bool {
            return std.mem.lessThan(u8, x.path, y.path);
        }
    }.less);
    return out.items;
}

fn expectNone(found: []const Violation) !void {
    for (found) |v| std.debug.print("{f}\n", .{v});
    if (found.len != 0) return error.LayerViolated;
}

test "the macOS shell draws views, reports what the user does, and does its IO where the check names" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const files = try shellFiles(arena.allocator());
    try std.testing.expect(files.len > 10);
    try expectNone(try check(arena.allocator(), files, rules));
}

test "every exception of the check is needed, and every file it names is there" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const files = try shellFiles(a);
    const left = try unneeded(a, files, rules);
    for (left) |e| std.debug.print("{s}: {s}: {s} is not reported\n", .{ e.path, @tagName(e.rule), e.what });
    try std.testing.expectEqual(0, left.len);
    for ([_][]const []const u8{ &io_files, &apart }) |named| for (named) |path| {
        for (files) |f| {
            if (eql(f.path, path)) break;
        } else return error.TestExpectedFile;
    };
    // Each word of the platform the check lists is one the shell says.
    var no_words = rules;
    no_words.platform_words = &.{};
    const said_words = try check(a, files, no_words);
    for (platform_words) |word| {
        const literal = try std.fmt.allocPrint(a, "\"{s}\"", .{word});
        for (said_words) |v| {
            if (v.rule == .wording and eql(v.what, literal)) break;
        } else {
            std.debug.print("the shell doesn't say {s}\n", .{literal});
            return error.TestUnexpectedResult;
        }
    }
}

// ---- seeded violations ----

fn expectReported(source: []const u8, rule: Rule, line: u32, what: []const u8) !void {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const found = try check(arena.allocator(), &.{.{ .path = "Seeded.swift", .source = source }}, rules);
    try std.testing.expectEqual(1, found.len);
    try std.testing.expectEqualStrings("Seeded.swift", found[0].path);
    try std.testing.expectEqual(rule, found[0].rule);
    try std.testing.expectEqual(line, found[0].line);
    try std.testing.expectEqualStrings(what, found[0].what);
}

fn expectClean(source: []const u8) !void {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try expectNone(try check(arena.allocator(), &.{.{ .path = "Seeded.swift", .source = source }}, rules));
}

test "a sentence of the shell's own is reported with its file and line" {
    try expectReported(
        \\let ok = ActionButton("Cancel", identifier: "dialog.cancel") {}
        \\box.title = "Also forget its branches"
    , .wording, 2, "\"Also forget its branches\"");
    // A word a person reads where it stands, though it is written as a name.
    try expectReported("\n\nfield.placeholderString = \"name\"", .wording, 3, "\"name\"");
    // What VoiceOver says of a control's value.
    try expectReported("button.setAccessibilityValue(\"on\")", .wording, 1, "\"on\"");
    // In an interpolation, a word of the shell's own, beside the text it builds.
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const source = "\nlet s = \"\\(count) \\(one ? \"file\" : \"Files\")\"";
    const found = try check(arena.allocator(), &.{.{ .path = "Seeded.swift", .source = source }}, rules);
    try std.testing.expectEqual(2, found.len);
    try std.testing.expectEqual(.built_text, found[0].rule);
    try std.testing.expectEqualStrings("one ? \"file\" : \"Files\"", found[0].what);
    try std.testing.expectEqual(.wording, found[1].rule);
    try std.testing.expectEqualStrings("\"Files\"", found[1].what);
    try std.testing.expectEqual(2, found[1].line);
}

test "names, keys, symbols, log lines and the platform's words are no wording" {
    try expectClean(
        \\let a = NSMenuItem(title: "Show in Finder", action: nil, keyEquivalent: "Z")
        \\a.identifier = NSUserInterfaceItemIdentifier("Menu Item")
        \\let home = environment["HOME"], path = "Contents/Helpers/gitdesk-askpass"
        \\if kind == "Some Kind" { fatalError("not used") }
        \\NSLog("GitDesk: message %u was refused", id)
        \\LogFile.report("the log can't be written to \(path.lastPathComponent)")
        \\let image = NSImage(systemSymbolName: "doc.text", accessibilityDescription: nil)
        \\let sign = "+ ", ids = ["com.apple.Terminal", "GitDesk", "PATH"], cr = "\r"
    );
}

test "a text built in the shell is reported with its file and line" {
    try expectReported(
        \\let id = "row:\(path)"
        \\label.stringValue = "\(commits.count)"
    , .built_text, 2, "commits.count");
    try expectClean("print(\"read \\(files.count) files\")");
}

test "a sentence joined with +, formatted or joined with a word is reported as built text" {
    try expectReported("\nlet plural = name + \"s\"", .built_text, 2, "+ \"s\"");
    try expectReported("var text = count; text += \"files\"", .built_text, 1, "+= \"files\"");
    try expectReported("let s = String(format: \"%d\", n)", .built_text, 1, "String(format:)");
    try expectReported("let s = names.joined(separator: \" and \")", .built_text, 1, "joined(separator:) \" and \"");
    try expectClean(
        \\let key = "dividers." + name, tab = "\t" + badge, lines = texts.joined(separator: "\n")
        \\NSLog(String(format: "%d", n)); print("read " + path)
    );
}

test "what an element of accessibility says of itself is wording" {
    try expectReported("override func accessibilityValue() -> Any? { \"on\" }", .wording, 1, "\"on\"");
    try expectReported("view.accessibilityLabel = \"row\"", .wording, 1, "\"row\"");
}

test "the user defaults, the clipboard, the open panel and a write to a file are IO" {
    try expectReported("UserDefaults.standard.set(1, forKey: k)", .io, 1, "UserDefaults");
    try expectReported("NSPasteboard.general.clearContents()", .io, 1, "NSPasteboard.general");
    try expectReported("let panel = NSOpenPanel()", .io, 1, "NSOpenPanel");
    try expectReported("try data.write(to: url)", .io, 1, "write(to:)");
    try expectClean("let item = NSPasteboardItem(); let type = NSPasteboard.PasteboardType(\"org.x\")");
}

test "a regex literal is no operator and holds no wording" {
    try expectClean("let r = /\"Some Words\" here/");
}

test "IO outside the files that do it is reported with its file and line" {
    try expectReported(
        \\let width = 3
        \\let ui = ProcessInfo.processInfo.environment["GITDESK_UI_SCRIPT"]
    , .io, 2, "ProcessInfo");
    try expectReported("\n\nlet icon = NSImage(contentsOf: url)", .io, 3, "contentsOf");
    try expectClean("rows.append(contentsOf: more)");
}

test {
    _ = tokens;
}
