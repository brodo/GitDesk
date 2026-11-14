//! GitDesk's forms: the values each starts with and the rules that make it
//! valid (ADR 0005). A form is held as the struct its view model shows:
//! `{valid, errors, hints, values}`. The live state publishes it without
//! its values.
//!
//! A validator reads the values and the `Facts` of the model and writes an
//! error or a hint per field. It runs after every edit, when the facts
//! change while the form is open, and again when the form is submitted.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const gitdesk = @import("gitdesk_machine");
const Held = @import("held.zig").Held;
const M = gitdesk.M;
const t = gitdesk.types;
const must = uim.must;

/// The open forms, by the name of the form.
pub const Forms = struct {
    WelcomeConfigureGit: Held(t.IdentityForm) = .{},
    CreateRepositoryDialog: Held(t.CreateRepositoryForm) = .{},
    AddLocalRepositoryDialog: Held(t.PathForm) = .{},
    CloneRepositoryDialog: Held(t.CloneForm) = .{},
    PublishRepositoryDialog: Held(t.PublishRepositoryForm) = .{},
    RepositorySettingsDialog: Held(t.RemoteForm) = .{},
    CreateAliasDialog: Held(t.AliasForm) = .{},
    AddWorktreeDialog: Held(t.WorktreeForm) = .{},
    CreateBranchDialog: Held(t.NameForm) = .{},
    RenameBranchDialog: Held(t.NameForm) = .{},
    MergeDialog: Held(t.MergeForm) = .{},
    RebaseDialog: Held(t.BranchPickForm) = .{},
    CreateTagDialog: Held(t.NameForm) = .{},
    CherryPickDialog: Held(t.BranchPickForm) = .{},
    AppSettingsDialog: Held(t.IdentityForm) = .{},
    SignInDialog: Held(t.SignInForm) = .{},
    CommitMessageForm: Held(t.CommitMessageForm) = .{},

    pub fn deinit(forms: *Forms) void {
        inline for (@typeInfo(Forms).@"struct".field_names) |name| @field(forms, name).clear();
        forms.* = undefined;
    }
};

/// The struct a form is held as.
pub fn FormOf(comptime form: M.Form) type {
    return @FieldType(Forms, @tagName(form)).Value;
}

/// The values of a form: what an edit sends, with every field set.
pub fn Values(comptime form: M.Form) type {
    return @FieldType(FormOf(form), "values");
}

const default_folder = "~/Documents/GitHub";

/// The values a form starts with.
pub fn initial(comptime form: M.Form) Values(form) {
    return switch (form) {
        .WelcomeConfigureGit, .AppSettingsDialog => .{ .name = "", .email = "" },
        .CreateRepositoryDialog => .{ .name = "", .path = default_folder, .description = "", .readme = false },
        .AddLocalRepositoryDialog => .{ .path = "" },
        .CloneRepositoryDialog => .{ .source = "", .path = default_folder },
        .PublishRepositoryDialog => .{ .name = "", .description = "", .keepPrivate = true },
        .RepositorySettingsDialog => .{ .remoteUrl = "" },
        .CreateAliasDialog => .{ .alias = "" },
        .AddWorktreeDialog => .{ .name = "", .path = default_folder, .branch = "" },
        .CreateBranchDialog, .RenameBranchDialog, .CreateTagDialog => .{ .name = "" },
        .MergeDialog => .{ .strategy = .merge },
        .RebaseDialog, .CherryPickDialog => .{},
        .SignInDialog => .{ .enterprise = false, .host = "" },
        .CommitMessageForm => .{ .summary = "", .description = "" },
    };
}

/// What the validators read of the model.
pub const Facts = struct {
    /// The current branch.
    branch: []const u8,
    branches: []const []const u8,
    /// The paths of the repositories GitDesk knows.
    repositories: []const []const u8,
    /// The commits loaded so far, for their tags.
    commits: []const t.CommitInfo,
};

/// The form with `values`, checked against `facts`. Its messages are
/// allocated in `a`.
pub fn validate(a: Allocator, comptime form: M.Form, facts: Facts, values: Values(form)) FormOf(form) {
    var out: FormOf(form) = .{ .valid = true, .errors = .{}, .hints = .{}, .values = values };
    check(a, form, facts, values, &out.errors, &out.hints);
    inline for (@typeInfo(@TypeOf(out.errors)).@"struct".field_names) |field| {
        if (@field(out.errors, field) != null) out.valid = false;
    }
    return out;
}

/// What the live state publishes of the open forms: each without its values.
pub fn published(a: Allocator, forms: *const Forms) t.Forms {
    var out: t.Forms = .{};
    inline for (@typeInfo(Forms).@"struct".field_names) |name| {
        if (@field(forms, name).get()) |form| @field(out, name) = .{
            .valid = form.valid,
            .errors = messages(a, form.errors),
            .hints = messages(a, form.hints),
        };
    }
    return out;
}

/// The errors of a form in one line, for the cause of `Form.Invalid`.
pub fn errorText(a: Allocator, errors: anytype) []const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (messages(a, errors)) |message| {
        if (out.items.len != 0) must(out.appendSlice(a, "; "));
        must(out.print(a, "{s}: {s}", .{ message.field, message.text }));
    }
    return out.items;
}

/// The fields of `per_field` that hold a message, as a list.
fn messages(a: Allocator, per_field: anytype) []const t.FieldText {
    var out: std.ArrayList(t.FieldText) = .empty;
    inline for (@typeInfo(@TypeOf(per_field)).@"struct".field_names) |field| {
        if (@field(per_field, field)) |text| must(out.append(a, .{ .field = field, .text = text }));
    }
    return out.items;
}

/// Roughly what GitHub Desktop does to branch and tag names: a run of
/// characters git refuses becomes '-'.
pub fn sanitizeRef(a: Allocator, name: []const u8) []const u8 {
    var out: std.ArrayList(u8) = .empty;
    var in_run = false;
    for (std.mem.trim(u8, name, &std.ascii.whitespace)) |c| {
        if (std.ascii.isWhitespace(c) or std.mem.findScalar(u8, "~^:?*[\\", c) != null) {
            if (!in_run) must(out.append(a, '-'));
            in_run = true;
            continue;
        }
        in_run = false;
        if (c == '.' and out.items.len != 0 and out.items[out.items.len - 1] == '.') continue;
        must(out.append(a, c));
    }
    return std.mem.trim(u8, out.items, "-./");
}

/// The last part of a path: what a repository is called in the UI.
pub fn lastPart(path: []const u8) []const u8 {
    const whole = std.mem.trimEnd(u8, path, "/");
    const slash = std.mem.findScalarLast(u8, whole, '/') orelse return whole;
    return whole[slash + 1 ..];
}

// ---- the rules ----

/// Writes what is wrong with the values `v` of `form` to `errors`, and what
/// the user should know about them to `hints`.
fn check(a: Allocator, comptime form: M.Form, facts: Facts, v: Values(form), errors: anytype, hints: anytype) void {
    switch (form) {
        .WelcomeConfigureGit, .AppSettingsDialog => {
            errors.name = required(v.name);
            errors.email = required(v.email);
            if (errors.email == null and std.mem.findScalar(u8, v.email.?, '@') == null)
                errors.email = "Not an email address";
        },
        .CreateRepositoryDialog => {
            errors.name = required(v.name);
            errors.path = required(v.path);
            if (blank(v.name)) return;
            const at = must(a.print("{s}/{s}", .{ v.path orelse "", trimmed(v.name) }));
            if (errors.path == null) errors.name = taken(a, facts, at);
            hints.path = must(a.print("The repository will be created at {s}", .{at}));
        },
        .AddLocalRepositoryDialog => errors.path = required(v.path),
        .CloneRepositoryDialog => {
            errors.source = required(v.source);
            errors.path = required(v.path);
            if (errors.source != null or errors.path != null) return;
            const at = must(a.print("{s}/{s}", .{ v.path.?, lastPart(trimmed(v.source)) }));
            errors.path = taken(a, facts, at);
        },
        .PublishRepositoryDialog => errors.name = required(v.name),
        .RepositorySettingsDialog => {},
        .CreateAliasDialog => errors.alias = required(v.alias),
        .AddWorktreeDialog => {
            errors.name = required(v.name);
            errors.path = required(v.path);
            errors.branch = required(v.branch);
        },
        .CreateBranchDialog => refName(a, facts, v, errors, hints, .{ .kind = "branch", .verb = "created" }),
        .RenameBranchDialog => {
            refName(a, facts, v, errors, hints, .{ .kind = "branch", .verb = "renamed", .rename = true });
        },
        .CreateTagDialog => refName(a, facts, v, errors, hints, .{ .kind = "tag", .verb = "created" }),
        .MergeDialog, .RebaseDialog, .CherryPickDialog => errors.branch = branchPick(a, facts, v.branch),
        .SignInDialog => if (v.enterprise orelse false) {
            errors.host = required(v.host);
        },
        .CommitMessageForm => {
            errors.summary = required(v.summary);
            const summary = v.summary orelse "";
            const length = std.unicode.utf8CountCodepoints(summary) catch summary.len;
            if (length > 50) hints.summary = "Summary is longer than 50 characters";
        },
    }
}

const RefRule = struct { kind: []const u8, verb: []const u8, rename: bool = false };

fn refName(
    a: Allocator,
    facts: Facts,
    v: t.NameFields,
    errors: *t.NameFields,
    hints: *t.NameFields,
    rule: RefRule,
) void {
    const raw = v.name orelse "";
    const clean = sanitizeRef(a, raw);
    const is_tag = std.mem.eql(u8, rule.kind, "tag");
    if (clean.len == 0) {
        errors.name = "Required";
    } else if (rule.rename and std.mem.eql(u8, clean, facts.branch)) {
        errors.name = "Enter a new name";
    } else if (if (is_tag) hasTag(facts, clean) else contains(facts.branches, clean)) {
        errors.name = must(a.print("A {s} named {s} already exists", .{ rule.kind, clean }));
    } else if (!std.mem.eql(u8, clean, raw)) {
        hints.name = must(a.print("Will be {s} as {s}", .{ rule.verb, clean }));
    }
}

fn branchPick(a: Allocator, facts: Facts, picked: ?[]const u8) ?[]const u8 {
    const branch = picked orelse return "Choose a branch";
    if (branch.len == 0) return "Choose a branch";
    if (!contains(facts.branches, branch))
        return must(a.print("Branch {s} no longer exists", .{branch}));
    if (std.mem.eql(u8, branch, facts.branch)) return must(a.print("Already on {s}", .{branch}));
    return null;
}

fn taken(a: Allocator, facts: Facts, path: []const u8) ?[]const u8 {
    if (!contains(facts.repositories, path)) return null;
    return must(a.print("{s} already holds a repository", .{path}));
}

fn hasTag(facts: Facts, tag: []const u8) bool {
    for (facts.commits) |commit| if (contains(commit.tags, tag)) return true;
    return false;
}

fn trimmed(text: ?[]const u8) []const u8 {
    return std.mem.trim(u8, text orelse "", &std.ascii.whitespace);
}

fn blank(text: ?[]const u8) bool {
    return trimmed(text).len == 0;
}

fn required(text: ?[]const u8) ?[]const u8 {
    return if (blank(text)) "Required" else null;
}

pub fn contains(list: []const []const u8, item: []const u8) bool {
    for (list) |x| if (std.mem.eql(u8, x, item)) return true;
    return false;
}

const no_facts: Facts = .{
    .branch = "main",
    .branches = &.{ "main", "feature-x" },
    .repositories = &.{"/r/demo"},
    .commits = &.{},
};

test "a ref name is cleaned the way GitHub Desktop does" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("my-new-branch", sanitizeRef(a, "  my new  branch "));
    try std.testing.expectEqualStrings("a.b", sanitizeRef(a, "a...b/"));
    try std.testing.expectEqualStrings("", sanitizeRef(a, " ~^ "));
    try std.testing.expectEqualStrings("demo", lastPart("/r/demo/"));
    try std.testing.expectEqualStrings("demo", lastPart("demo"));
}

test "a form is valid when no field has an error" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const empty = validate(a, .CreateBranchDialog, no_facts, .{ .name = "" });
    try std.testing.expect(!empty.valid);
    try std.testing.expectEqualStrings("Required", empty.errors.name.?);
    const exists = validate(a, .CreateBranchDialog, no_facts, .{ .name = "feature x" });
    try std.testing.expectEqualStrings("A branch named feature-x already exists", exists.errors.name.?);
    const cleaned = validate(a, .CreateBranchDialog, no_facts, .{ .name = "hot fix" });
    try std.testing.expect(cleaned.valid);
    try std.testing.expectEqualStrings("Will be created as hot-fix", cleaned.hints.name.?);
    const same = validate(a, .RenameBranchDialog, no_facts, .{ .name = "main" });
    try std.testing.expectEqualStrings("Enter a new name", same.errors.name.?);
    const here = validate(a, .CreateRepositoryDialog, no_facts, .{ .name = "demo", .path = "/r" });
    try std.testing.expectEqualStrings("/r/demo already holds a repository", here.errors.name.?);
    const email = validate(a, .AppSettingsDialog, no_facts, .{ .name = "Ada", .email = "ada" });
    try std.testing.expectEqualStrings("email: Not an email address", errorText(a, email.errors));
    const on_it = validate(a, .RebaseDialog, no_facts, .{ .branch = "main" });
    try std.testing.expectEqualStrings("Already on main", on_it.errors.branch.?);
}
