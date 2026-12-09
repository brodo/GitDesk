//! gitdesk-grammars: the grammars a diff is coloured by, as the build ships them
//! (docs/adr/0288-the-diff-is-coloured-by-its-language.md, decisions 4, 5 and 9). `build.zig`
//! runs it on the packages `build.zig.zon` names: `tm-grammars`, Visual Studio Code's grammar of
//! YAML, taplo's grammar of TOML and GitHub's linguist.
//!
//!     gitdesk-grammars grammars <tm-grammars> <yaml> <taplo> <linguist> <out>
//!
//! makes each grammar of `shipped` a block (`gitdesk_syntax`'s `convert`), checks that the
//! tokeniser reads it and that Oniguruma compiles its regexes, and packs it as raw flate into
//! `<out>/<name>.flate`; and writes `<out>/grammars.zig`, the module `gitdesk_grammars`: the
//! entries of the grammars, and the table of the languages of files, from the file names, the
//! extensions and the interpreters of linguist's `languages.yml`. A grammar that fails, a licence
//! other than the list says, or a name of the list that linguist lacks fails the build.
//!
//!     gitdesk-grammars notices <tm-grammars> <yaml> <taplo> <linguist> <git-lfs licenses> <notices.md> <out.md>
//!     gitdesk-grammars notices <tm-grammars> <yaml> <taplo> <linguist> <git-lfs licenses> <notices.md> --check
//!
//! writes `THIRD_PARTY_NOTICES.md` with its last sections, from `notices_heading` to its end, the
//! notices of the grammars and of the table, and those of Git LFS, which the macOS app carries,
//! from `third_party/git-lfs/licenses`: `zig build notices`; or fails where the file is not so,
//! which `zig build test-fast` checks.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const syntax = @import("gitdesk_syntax");

/// A licence a grammar is shipped under, by its SPDX name as tm-grammars' `NOTICE` gives it.
const License = enum {
    mit,
    apache_2_0,
    mpl_2_0,
    isc,
    bsd_3_clause,

    fn spdx(l: License) []const u8 {
        return switch (l) {
            .mit => "MIT",
            .apache_2_0 => "Apache-2.0",
            .mpl_2_0 => "MPL-2.0",
            .isc => "ISC",
            .bsd_3_clause => "BSD-3-Clause",
        };
    }
};

/// The package a grammar is in.
const Package = enum { tm_grammars, yaml, taplo };

const Grammar = struct {
    package: Package,
    /// Its file in the package. In tm-grammars, the name its `NOTICE` gives without `.json`.
    file: []const u8,
    license: License,
    /// The languages of linguist it colours whose `tm_scope` names another grammar, or none: a
    /// language whose `tm_scope` is the grammar's scope name it colours anyway.
    linguist: []const []const u8 = &.{},

    fn tm(file: []const u8, license: License) Grammar {
        return .{ .package = .tm_grammars, .file = file, .license = license };
    }

    fn tmFor(file: []const u8, license: License, linguist: []const []const u8) Grammar {
        return .{ .package = .tm_grammars, .file = file, .license = license, .linguist = linguist };
    }

    /// The name of its packed block.
    fn name(g: Grammar) []const u8 {
        const base = if (std.mem.findScalarLast(u8, g.file, '/')) |slash| g.file[slash + 1 ..] else g.file;
        return base[0 .. std.mem.find(u8, base, ".tmLanguage") orelse base.len];
    }
};

/// The grammars the app ships: those of tm-grammars whose licence its `NOTICE` names and lets
/// them be shipped, without its YAML and TOML, whose sources name no licence, and in their place
/// Visual Studio Code's grammar of YAML and taplo's of TOML (decision 5). Left out are the six
/// under the GPL (ada, ahk2, gnuplot, nginx, org, racket) and the 31 whose source names no licence
/// (`NOASSERTION` or none in tm-grammars' index), and the 18 injection grammars, which the
/// tokeniser doesn't apply, but `cpp-macro`, which the grammar of C++ includes. A language is
/// added here, by its file.
const shipped = [_]Grammar{
    .tm("actionscript-3", .apache_2_0),
    .tm("ahk", .mit),
    .tm("angular-html", .mit),
    .tm("angular-ts", .mit),
    .tm("ara", .apache_2_0),
    .tmFor("asm", .mit, &.{"Assembly"}),
    .tm("astro", .mit),
    .tm("awk", .mit),
    .tm("ballerina", .apache_2_0),
    .tm("bat", .mit),
    .tm("beancount", .mit),
    .tm("berry", .mit),
    .tm("bibtex", .mit),
    .tm("bicep", .mit),
    .tm("bird2", .mpl_2_0),
    .tm("blade", .mit),
    .tm("bsl", .mit),
    .tm("c", .mit),
    .tm("c3", .mit),
    .tm("cadence", .apache_2_0),
    .tm("cairo", .apache_2_0),
    .tm("chapel", .apache_2_0),
    .tm("clarity", .mit),
    .tm("clojure", .mit),
    .tm("cmake", .mit),
    .tm("cobol", .mit),
    .tm("codeowners", .mit),
    .tm("codeql", .mit),
    .tm("coffee", .mit),
    .tm("common-lisp", .mit),
    .tmFor("coq", .mit, &.{"Rocq Prover"}),
    .tmFor("cpp", .mit, &.{"C++"}),
    .tm("cpp-macro", .mit),
    .tm("crystal", .mit),
    .tm("csharp", .mit),
    .tm("css", .mit),
    .tmFor("csv", .mit, &.{"CSV"}),
    .tm("cypher", .mit),
    .tm("d", .mit),
    .tm("dart", .mit),
    .tm("desktop", .mit),
    .tm("diff", .mit),
    .tm("docker", .mit),
    .tm("dotenv", .mit),
    .tm("edge", .mit),
    .tm("elm", .mit),
    .tm("emacs-lisp", .isc),
    .tm("erlang", .apache_2_0),
    .tm("fennel", .mit),
    .tm("fish", .mit),
    .tm("fluent", .mit),
    .tmFor("fortran-fixed-form", .mit, &.{"Fortran"}),
    .tmFor("fortran-free-form", .mit, &.{"Fortran Free Form"}),
    .tm("fsharp", .mit),
    .tm("gdresource", .mit),
    .tm("gdscript", .mit),
    .tm("gdshader", .mit),
    .tmFor("genie", .mit, &.{"Genie"}),
    .tm("gherkin", .mit),
    .tm("git-commit", .mit),
    .tm("git-rebase", .mit),
    .tm("gleam", .apache_2_0),
    .tm("glimmer-js", .mit),
    .tm("glimmer-ts", .mit),
    .tm("gn", .apache_2_0),
    .tm("go", .mit),
    .tm("graphql", .mit),
    .tm("groovy", .mit),
    .tm("hack", .mit),
    .tm("haml", .mit),
    .tm("handlebars", .mit),
    .tm("haskell", .bsd_3_clause),
    .tm("haxe", .mit),
    .tm("hcl", .mpl_2_0),
    .tm("hjson", .mit),
    .tm("hlsl", .mit),
    .tm("html", .mit),
    .tm("html-derivative", .mit),
    .tmFor("http", .mit, &.{"HTTP"}),
    .tm("hxml", .mit),
    .tm("hy", .mit),
    .tm("imba", .mit),
    .tm("ini", .mit),
    .tm("java", .mit),
    .tm("javascript", .mit),
    .tmFor("jinja", .mit, &.{"Jinja"}),
    .tm("jison", .mit),
    .tm("json", .mit),
    .tmFor("json5", .mit, &.{"JSON5"}),
    .tm("jsonc", .mit),
    .tm("jsonl", .mit),
    .tm("jsonnet", .apache_2_0),
    .tm("jssm", .mit),
    .tm("jsx", .mit),
    .tm("julia", .mit),
    .tm("just", .mit),
    .tm("kdl", .apache_2_0),
    .tm("kotlin", .mit),
    .tm("latex", .mit),
    .tm("lean", .apache_2_0),
    .tm("less", .mit),
    .tm("liquid", .mit),
    .tm("log", .mit),
    .tm("lua", .mit),
    .tm("make", .mit),
    .tmFor("markdown", .mit, &.{ "Markdown", "RMarkdown" }),
    .tm("marko", .mit),
    .tm("mdc", .mit),
    .tm("mdx", .mit),
    .tmFor("mermaid", .mit, &.{"Mermaid"}),
    .tm("mojo", .apache_2_0),
    .tm("moonbit", .apache_2_0),
    .tm("move", .mit),
    .tm("narrat", .mit),
    .tm("nextflow", .mit),
    .tm("nextflow-groovy", .mit),
    .tm("nix", .mit),
    .tm("nushell", .mit),
    .tm("objective-c", .mit),
    .tmFor("objective-cpp", .mit, &.{"Objective-C++"}),
    .tm("ocaml", .apache_2_0),
    .tm("odin", .mit),
    .tm("openscad", .mit),
    .tm("pascal", .mit),
    .tm("perl", .mit),
    .tmFor("php", .mit, &.{"PHP"}),
    .tm("pkl", .apache_2_0),
    .tmFor("plsql", .mit, &.{"PLSQL"}),
    .tm("polar", .apache_2_0),
    .tmFor("postcss", .mit, &.{"PostCSS"}),
    .tm("powerquery", .mit),
    .tm("powershell", .mit),
    .tm("prisma", .apache_2_0),
    .tm("prolog", .mit),
    .tm("proto", .mit),
    .tmFor("pug", .mit, &.{"Pug"}),
    .tm("puppet", .apache_2_0),
    .tm("python", .mit),
    .tm("qml", .mit),
    .tm("qmldir", .mit),
    .tm("qss", .mit),
    .tm("r", .mit),
    .tmFor("raku", .mit, &.{"Raku"}),
    .tmFor("razor", .mit, &.{"HTML+Razor"}),
    .tm("rbs", .mit),
    .tm("reg", .mit),
    .tm("regexp", .mit),
    .tm("riscv", .mit),
    .tm("ron", .mit),
    .tm("rosmsg", .mit),
    .tmFor("rst", .mit, &.{"reStructuredText"}),
    .tm("ruby", .mit),
    .tm("rust", .mit),
    .tm("sas", .mit),
    .tm("scala", .mit),
    .tm("scheme", .mit),
    .tm("scss", .mit),
    .tm("sdbl", .mit),
    .tm("shaderlab", .mit),
    .tm("shellscript", .mit),
    .tm("shellsession", .mit),
    .tmFor("smalltalk", .mit, &.{"Smalltalk"}),
    .tm("smithy", .apache_2_0),
    .tm("solidity", .mit),
    .tm("soy", .mit),
    .tm("splunk", .mit),
    .tm("sql", .mit),
    .tm("stata", .mit),
    .tm("stylus", .mit),
    .tm("surrealql", .apache_2_0),
    .tm("svelte", .mit),
    .tm("swift", .mit),
    .tm("system-verilog", .mit),
    .tm("systemd", .mit),
    .tm("talonscript", .mit),
    .tm("tasl", .mit),
    .tm("templ", .mit),
    .tm("terraform", .mpl_2_0),
    .tm("tex", .mit),
    .tmFor("tsv", .mit, &.{"TSV"}),
    .tm("tsx", .mit),
    .tm("twig", .mit),
    .tm("typescript", .mit),
    .tm("typespec", .mit),
    .tm("typst", .apache_2_0),
    .tm("v", .mit),
    .tm("vala", .mit),
    .tmFor("vb", .mit, &.{"Visual Basic .NET"}),
    .tm("verilog", .mit),
    .tm("vhdl", .mit),
    .tm("viml", .mit),
    .tm("vue", .mit),
    .tm("vue-html", .mit),
    .tm("vue-vine", .mit),
    .tm("vyper", .mit),
    .tmFor("wasm", .mit, &.{"WebAssembly"}),
    .tm("wenyan", .mit),
    .tm("wgsl", .mit),
    .tmFor("wikitext", .mit, &.{"Wikitext"}),
    .tm("wit", .mit),
    .tm("xml", .mit),
    .tm("xsl", .mit),
    .tm("zenscript", .mit),
    .tm("zig", .mit),
    // Visual Studio Code's YAML: the language, which includes the grammar of the version a file
    // names.
    .{ .package = .yaml, .file = "syntaxes/yaml.tmLanguage.json", .license = .mit },
    .{ .package = .yaml, .file = "syntaxes/yaml-1.0.tmLanguage.json", .license = .mit },
    .{ .package = .yaml, .file = "syntaxes/yaml-1.1.tmLanguage.json", .license = .mit },
    .{ .package = .yaml, .file = "syntaxes/yaml-1.2.tmLanguage.json", .license = .mit },
    .{ .package = .yaml, .file = "syntaxes/yaml-1.3.tmLanguage.json", .license = .mit },
    .{ .package = .taplo, .file = "editors/vscode/toml.tmLanguage.json", .license = .mit },
};

/// A name linguist gives languages of more than one grammar, none of them its first extension,
/// and the scope name of the grammar GitHub Desktop gives it (`extensionModes` and
/// `guessMimeType` of `app/src/highlighter/index.ts` in `desktop/desktop`). Another such name
/// has no language.
const preferred = [_]struct { []const u8, []const u8 }{
    .{ ".cake", "source.cs" },
    .{ ".h", "source.c" },
    .{ ".hh", "source.cpp" },
    .{ ".pl", "source.perl" },
    .{ "node", "source.js" },
};

/// The scope name of the grammar of a file whose first line begins with `<?xml`, as GitHub
/// Desktop knows one.
const xml_scope = "text.xml";

/// The heading of the first of the last sections of `THIRD_PARTY_NOTICES.md`, which `notices` writes.
const notices_heading = "## The grammars of languages";

/// Where each package is.
const Packages = struct {
    tm_grammars: Io.Dir,
    yaml: Io.Dir,
    taplo: Io.Dir,
    linguist: Io.Dir,

    fn open(io: Io, paths: []const []const u8) !Packages {
        const cwd = Io.Dir.cwd();
        return .{
            .tm_grammars = try cwd.openDir(io, paths[0], .{}),
            .yaml = try cwd.openDir(io, paths[1], .{}),
            .taplo = try cwd.openDir(io, paths[2], .{}),
            .linguist = try cwd.openDir(io, paths[3], .{}),
        };
    }

    fn dir(p: Packages, package: Package) Io.Dir {
        return switch (package) {
            .tm_grammars => p.tm_grammars,
            .yaml => p.yaml,
            .taplo => p.taplo,
        };
    }
};

fn fail(comptime format: []const u8, args: anytype) noreturn {
    std.debug.print("gitdesk-grammars: " ++ format ++ "\n", args);
    std.process.exit(1);
}

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const io = init.io;
    const args = try init.minimal.args.toSlice(arena);
    if (args.len == 7 and std.mem.eql(u8, args[1], "grammars")) {
        const packages = try Packages.open(io, args[2..6]);
        return writeGrammars(arena, io, packages, args[6]);
    }
    if (args.len == 9 and std.mem.eql(u8, args[1], "notices")) {
        const packages = try Packages.open(io, args[2..6]);
        return writeNotices(arena, io, packages, args[6], args[7], args[8]);
    }
    if (args.len == 6 and std.mem.eql(u8, args[1], "list")) return printPaths(io, args[2..6]);
    fail("usage: gitdesk-grammars grammars|notices|list <tm-grammars> <yaml> <taplo> <linguist> ...", .{});
}

/// Prints the path of each grammar shipped, a line each: what `zig build syntax-reference` hands
/// vscode-textmate.
fn printPaths(io: Io, paths: []const []const u8) !void {
    var buffer: [4096]u8 = undefined;
    var out = Io.File.stdout().writer(io, &buffer);
    const w = &out.interface;
    for (shipped) |g| {
        const dir = paths[@backingInt(g.package)];
        if (g.package == .tm_grammars) {
            try w.print("{s}/grammars/{s}.json\n", .{ dir, g.file });
        } else {
            try w.print("{s}/{s}\n", .{ dir, g.file });
        }
    }
    try w.flush();
}

/// A grammar as the build ships it.
const Converted = struct {
    grammar: Grammar,
    scope: []const u8,
    unpacked_len: u32,
};

fn writeGrammars(arena: Allocator, io: Io, packages: Packages, out_path: []const u8) !void {
    var out = try Io.Dir.cwd().createDirPathOpen(io, out_path, .{});
    defer out.close(io);
    const notice = try packages.tm_grammars.readFileAlloc(io, "NOTICE", arena, .unlimited);
    const sections = try noticeSections(arena, notice);

    var converted: std.ArrayList(Converted) = .empty;
    var window: [std.compress.flate.max_window_len]u8 = undefined;
    for (shipped) |g| {
        if (g.package == .tm_grammars) {
            const spdx = licenseOf(sections, g.file) orelse
                fail("{s}: tm-grammars' NOTICE names no licence", .{g.file});
            if (!std.mem.eql(u8, spdx, g.license.spdx())) {
                fail("{s}: tm-grammars' NOTICE names {s}, the list {s}", .{ g.file, spdx, g.license.spdx() });
            }
        }
        const path = if (g.package == .tm_grammars)
            try std.fmt.allocPrint(arena, "grammars/{s}.json", .{g.file})
        else
            g.file;
        const json = try packages.dir(g.package).readFileAlloc(io, path, arena, .unlimited);
        const bytes = syntax.convert.blockOf(arena, json) catch |err| fail("{s}: {t}", .{ path, err });
        const b = syntax.block.Block.init(bytes) catch |err| fail("{s}: its block reads as {t}", .{ path, err });
        if (try syntax.badRegex(arena, b)) |regex| fail("{s}: Oniguruma doesn't compile {s}", .{ path, regex });
        for (converted.items) |c| if (std.mem.eql(u8, c.scope, b.scope)) {
            fail("{s}: {s} is the scope name of {s} too", .{ path, b.scope, c.grammar.file });
        };
        try out.writeFile(io, .{
            .sub_path = try std.fmt.allocPrint(arena, "{s}.flate", .{g.name()}),
            .data = try pack(arena, &window, bytes),
        });
        try converted.append(arena, .{ .grammar = g, .scope = b.scope, .unpacked_len = @intCast(bytes.len) });
    }

    const languages_yml = try packages.linguist.readFileAlloc(io, "lib/linguist/languages.yml", arena, .unlimited);
    const table = try tableOf(arena, try parseLanguages(arena, languages_yml), converted.items);

    var source: Io.Writer.Allocating = .init(arena);
    const w = &source.writer;
    try w.writeAll(
        \\//! The grammars the app ships and the table of the languages of files, the module
        \\//! `gitdesk_grammars`: written by `tools/grammars.zig`, which `build.zig` runs.
        \\
        \\const syntax = @import("gitdesk_syntax");
        \\
        \\pub const entries = [_]syntax.Entry{
        \\
    );
    for (converted.items) |c| try w.print(
        "    .{{ .scope = \"{f}\", .block = @embedFile(\"{s}.flate\"), .unpacked_len = {d} }},\n",
        .{ std.zig.fmtString(c.scope), c.grammar.name(), c.unpacked_len },
    );
    try w.writeAll("};\n\npub const table: syntax.Table = .{\n");
    inline for (.{ "names", "extensions", "interpreters" }) |list_name| {
        try w.writeAll("    ." ++ list_name ++ " = &.{\n");
        for (@field(table, list_name)) |pair| {
            try w.print("        .{{ \"{f}\", \"{f}\" }},\n", .{
                std.zig.fmtString(pair[0]),
                std.zig.fmtString(pair[1]),
            });
        }
        try w.writeAll("    },\n");
    }
    try w.print("    .xml = \"{f}\",\n}};\n", .{std.zig.fmtString(table.xml.?)});
    try out.writeFile(io, .{ .sub_path = "grammars.zig", .data = source.written() });
}

/// A block packed as a raw flate stream, at the best compression.
fn pack(arena: Allocator, window: *[std.compress.flate.max_window_len]u8, bytes: []const u8) ![]u8 {
    var out: Io.Writer.Allocating = try .initCapacity(arena, bytes.len / 2 + 64);
    const compress = try arena.create(std.compress.flate.Compress);
    compress.* = try .init(&out.writer, window, .raw, .best);
    try compress.writer.writeAll(bytes);
    try compress.finish();
    return out.written();
}

/// A section of tm-grammars' `NOTICE`: the grammars' files it names, and its text.
const Section = struct {
    files: []const []const u8,
    license_url: []const u8,
    spdx: []const u8,
    text: []const u8,
};

const notice_rule: [105]u8 = @splat('=');
const notice_dashes: [105]u8 = @splat('-');

fn noticeSections(arena: Allocator, notice: []const u8) ![]Section {
    var sections: std.ArrayList(Section) = .empty;
    var parts = std.mem.splitSequence(u8, notice, notice_rule ++ "\n");
    _ = parts.next(); // The preamble.
    while (parts.next()) |part| {
        const dashes = std.mem.find(u8, part, notice_dashes ++ "\n") orelse
            fail("NOTICE: a section without its rule", .{});
        var files: std.ArrayList([]const u8) = .empty;
        var section: Section = .{ .files = &.{}, .license_url = "", .spdx = "", .text = undefined };
        var lines = std.mem.splitScalar(u8, part[0..dashes], '\n');
        while (lines.next()) |line| {
            if (field(line, "Files:")) |list| {
                var it = std.mem.tokenizeAny(u8, list, ", ");
                while (it.next()) |file| try files.append(arena, file);
            } else if (field(line, "License:")) |url| {
                section.license_url = url;
            } else if (field(line, "SPDX:")) |spdx| {
                section.spdx = spdx;
            }
        }
        section.files = files.items;
        section.text = std.mem.trim(u8, part[dashes + notice_dashes.len + 1 ..], "\n");
        try sections.append(arena, section);
    }
    return sections.items;
}

fn field(line: []const u8, name: []const u8) ?[]const u8 {
    if (!std.mem.startsWith(u8, line, name)) return null;
    return std.mem.trim(u8, line[name.len..], " ");
}

/// The SPDX name the `NOTICE` gives the grammar of `file`, without `.json`.
fn licenseOf(sections: []const Section, file: []const u8) ?[]const u8 {
    for (sections) |s| for (s.files) |f| {
        if (std.mem.endsWith(u8, f, ".json") and std.mem.eql(u8, f[0 .. f.len - 5], file)) return s.spdx;
    };
    return null;
}

/// A language of linguist's `languages.yml`, with what the table takes of it.
const Language = struct {
    name: []const u8,
    tm_scope: []const u8 = "",
    extensions: std.ArrayList([]const u8) = .empty,
    filenames: std.ArrayList([]const u8) = .empty,
    interpreters: std.ArrayList([]const u8) = .empty,
};

/// The languages of `languages.yml`: a name at the start of a line, then its fields indented by
/// two spaces, each a value or a list of items on the lines after it, `  - item`.
fn parseLanguages(arena: Allocator, text: []const u8) ![]Language {
    var languages: std.ArrayList(Language) = .empty;
    var list: ?*std.ArrayList([]const u8) = null;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trimEnd(u8, raw, "\r ");
        if (line.len == 0 or line[0] == '#' or std.mem.eql(u8, line, "---")) continue;
        if (line[0] != ' ') {
            if (line[line.len - 1] != ':') fail("languages.yml: {s}", .{line});
            try languages.append(arena, .{ .name = unquoted(line[0 .. line.len - 1]) });
            list = null;
            continue;
        }
        if (languages.items.len == 0) fail("languages.yml: {s}", .{line});
        const language = &languages.items[languages.items.len - 1];
        if (std.mem.startsWith(u8, line, "  - ")) {
            if (list) |l| try l.append(arena, unquoted(line[4..]));
            continue;
        }
        if (!std.mem.startsWith(u8, line, "  ")) fail("languages.yml: {s}", .{line});
        const colon = std.mem.findScalar(u8, line, ':') orelse fail("languages.yml: {s}", .{line});
        const key = line[2..colon];
        const value = std.mem.trim(u8, line[colon + 1 ..], " ");
        list = null;
        if (std.mem.eql(u8, key, "tm_scope")) {
            language.tm_scope = unquoted(value);
        } else if (std.mem.eql(u8, key, "extensions")) {
            list = &language.extensions;
        } else if (std.mem.eql(u8, key, "filenames")) {
            list = &language.filenames;
        } else if (std.mem.eql(u8, key, "interpreters")) {
            list = &language.interpreters;
        }
    }
    return languages.items;
}

fn unquoted(s: []const u8) []const u8 {
    if (s.len >= 2 and s[0] == '"' and s[s.len - 1] == '"') return s[1 .. s.len - 1];
    return s;
}

const Pair = syntax.Table.Pair;

/// What the build writes of `Table`, which owns its lists.
const Lists = struct {
    names: []const Pair,
    extensions: []const Pair,
    interpreters: []const Pair,
    xml: ?[]const u8,
};

/// The table of the languages of files: each name linguist gives a language, in lower case, with
/// the scope name of the language's grammar. A language's grammar is the one the list gives it,
/// else the one its `tm_scope` names. A name of languages of more than one grammar is the
/// grammar's whose first extension it is, else the one `preferred` gives it, else none's.
fn tableOf(arena: Allocator, languages: []const Language, converted: []const Converted) !Lists {
    const Candidate = struct { scope: []const u8, first: bool };
    const Map = std.StringArrayHashMapUnmanaged(std.ArrayList(Candidate));
    var maps: [3]Map = @splat(.empty);
    for (converted) |c| for (c.grammar.linguist) |name| {
        for (languages) |l| {
            if (std.mem.eql(u8, l.name, name)) break;
        } else fail("{s}: linguist has no language {s}", .{ c.grammar.file, name });
    };
    for (languages) |l| {
        const scope = scopeOfLanguage(l, converted) orelse continue;
        const lists = [3][]const []const u8{ l.filenames.items, l.extensions.items, l.interpreters.items };
        for (lists, &maps, 0..) |items, *map, kind| for (items, 0..) |item, i| {
            const r = try map.getOrPut(arena, try std.ascii.allocLowerString(arena, item));
            if (!r.found_existing) r.value_ptr.* = .empty;
            try r.value_ptr.append(arena, .{ .scope = scope, .first = kind == 1 and i == 0 });
        };
    }
    for (preferred) |p| if (!isShipped(converted, p[1])) fail("preferred: no grammar {s}", .{p[1]});
    if (!isShipped(converted, xml_scope)) fail("no grammar {s}", .{xml_scope});

    var out: [3][]const Pair = undefined;
    for (&maps, &out) |*map, *pairs| {
        var list: std.ArrayList(Pair) = .empty;
        var it = map.iterator();
        while (it.next()) |e| {
            const scope = chosen(e.key_ptr.*, e.value_ptr.items) orelse continue;
            try list.append(arena, .{ e.key_ptr.*, scope });
        }
        std.mem.sortUnstable(Pair, list.items, {}, struct {
            fn lessThan(_: void, a: Pair, b: Pair) bool {
                return std.mem.lessThan(u8, a[0], b[0]);
            }
        }.lessThan);
        pairs.* = list.items;
    }
    return .{ .names = out[0], .extensions = out[1], .interpreters = out[2], .xml = xml_scope };
}

fn scopeOfLanguage(l: Language, converted: []const Converted) ?[]const u8 {
    for (converted) |c| for (c.grammar.linguist) |name| {
        if (std.mem.eql(u8, name, l.name)) return c.scope;
    };
    for (converted) |c| if (std.mem.eql(u8, c.scope, l.tm_scope)) return c.scope;
    return null;
}

fn isShipped(converted: []const Converted, scope: []const u8) bool {
    for (converted) |c| if (std.mem.eql(u8, c.scope, scope)) return true;
    return false;
}

/// The grammar of a name given to the languages of `candidates`, or null.
fn chosen(key: []const u8, candidates: anytype) ?[]const u8 {
    if (one(candidates, false)) |scope| return scope;
    if (one(candidates, true)) |scope| return scope;
    for (preferred) |p| if (std.mem.eql(u8, p[0], key)) return p[1];
    return null;
}

/// The one scope of the candidates, or of those whose first extension the name is; null where
/// there is none, or more than one.
fn one(candidates: anytype, first_only: bool) ?[]const u8 {
    var found: ?[]const u8 = null;
    for (candidates) |c| {
        if (first_only and !c.first) continue;
        if (found) |f| {
            if (!std.mem.eql(u8, f, c.scope)) return null;
        } else found = c.scope;
    }
    return found;
}

/// The section of Git LFS, which the macOS app carries (docs/adr/0301-git-lfs-is-shipped-with-the-app.md):
/// the license files of `lfs_licenses`, `third_party/git-lfs/licenses`, one folder for each Go module
/// its program is built from, by the module's path, and `go` for Go's standard library; those of one
/// text once, with the modules of each.
fn writeLfsNotices(arena: Allocator, io: Io, w: *Io.Writer, lfs_licenses: []const u8) !void {
    var dir = try Io.Dir.cwd().openDir(io, lfs_licenses, .{ .iterate = true });
    defer dir.close(io);
    const File = struct { module: []const u8, text: []const u8 };
    var files: std.ArrayList(File) = .empty;
    var walker = try dir.walk(arena);
    defer walker.deinit();
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file) continue;
        const module = std.fs.path.dirname(entry.path) orelse fail("{s} lies outside a module's folder", .{entry.path});
        const text = try entry.dir.readFileAlloc(io, entry.basename, arena, .unlimited);
        try files.append(arena, .{ .module = try arena.dupe(u8, module), .text = std.mem.trim(u8, text, "\n") });
    }
    // The order the folders are walked in is the file system's: by the module, then by the text.
    std.mem.sort(File, files.items, {}, struct {
        fn lessThan(_: void, a: File, b: File) bool {
            const order = std.mem.order(u8, a.module, b.module);
            return order == .lt or (order == .eq and std.mem.order(u8, a.text, b.text) == .lt);
        }
    }.lessThan);
    var by_text: std.StringArrayHashMapUnmanaged(std.ArrayList([]const u8)) = .empty;
    for (files.items) |f| {
        const r = try by_text.getOrPut(arena, f.text);
        if (!r.found_existing) r.value_ptr.* = .empty;
        try r.value_ptr.append(arena, f.module);
    }
    try w.writeAll(
        \\
        \\## Git LFS
        \\
        \\The program the app carries as `Contents/Helpers/lfs/git-lfs`: Git LFS, as GitHub releases it,
        \\built from the Go modules below and Go's standard library (`go`). Their license files are kept
        \\in `third_party/git-lfs/licenses`, a folder for each, and those of one text are given once.
        \\<https://github.com/git-lfs/git-lfs>
        \\
        \\```
        \\
    );
    for (by_text.keys(), by_text.values(), 0..) |text, modules, n| {
        if (n > 0) try w.writeAll("\n" ++ notice_rule ++ "\n");
        try w.writeAll("Modules: ");
        for (modules.items, 0..) |m, i| try w.print("{s}{s}", .{ if (i > 0) ", " else "", m });
        try w.print("\n" ++ notice_dashes ++ "\n{s}\n", .{text});
    }
    try w.writeAll("```\n");
}

fn writeNotices(
    arena: Allocator,
    io: Io,
    packages: Packages,
    lfs_licenses: []const u8,
    notices_path: []const u8,
    out_path: []const u8,
) !void {
    const current = try Io.Dir.cwd().readFileAlloc(io, notices_path, arena, .unlimited);
    const head = if (std.mem.find(u8, current, "\n" ++ notices_heading ++ "\n")) |at| current[0 .. at + 1] else current;

    var text: Io.Writer.Allocating = .init(arena);
    const w = &text.writer;
    try w.writeAll(head);
    const notice = try packages.tm_grammars.readFileAlloc(io, "NOTICE", arena, .unlimited);
    const sections = try noticeSections(arena, notice);
    const package_json = try packages.tm_grammars.readFileAlloc(io, "package.json", arena, .unlimited);
    const version = (try std.json.parseFromSliceLeaky(struct { version: []const u8 }, arena, package_json, .{
        .ignore_unknown_fields = true,
    })).version;

    var count: usize = 0;
    for (shipped) |g| count += @intFromBool(g.package == .tm_grammars);
    try w.print(
        \\{s}
        \\
        \\What a diff is coloured by: the grammars of TextMate of the languages, which GitDesk's build
        \\converts and compiles into the app unchanged, and the table of the languages of files, which
        \\it makes from GitHub's linguist. This section, and that of Git LFS after it, to the end of
        \\the file, are written by `zig build notices`.
        \\
        \\### tm-grammars
        \\
        \\A collection of grammars, which GitDesk takes {d} of from its release {s}.
        \\<https://github.com/shikijs/textmate-grammars-themes>
        \\
        \\```
        \\{s}
        \\```
        \\
        \\Each grammar taken, with its copyright notice and its license, as the NOTICE of tm-grammars
        \\names them:
        \\
        \\```
        \\
    , .{
        notices_heading,
        count,
        version,
        std.mem.trim(u8, try packages.tm_grammars.readFileAlloc(io, "LICENSE", arena, .unlimited), "\n"),
    });
    // The sections of the grammars shipped, each with the files of them alone, and those of one
    // text once, with the files and the link of each.
    var by_text: std.StringArrayHashMapUnmanaged(std.ArrayList(Section)) = .empty;
    for (sections) |s| {
        var files: std.ArrayList([]const u8) = .empty;
        for (s.files) |f| for (shipped) |g| {
            if (g.package != .tm_grammars or !std.mem.endsWith(u8, f, ".json")) continue;
            if (std.mem.eql(u8, f[0 .. f.len - 5], g.file)) try files.append(arena, f);
        };
        if (files.items.len == 0) continue;
        var kept = s;
        kept.files = files.items;
        const r = try by_text.getOrPut(arena, s.text);
        if (!r.found_existing) r.value_ptr.* = .empty;
        try r.value_ptr.append(arena, kept);
    }
    for (by_text.keys(), by_text.values(), 0..) |body, group, n| {
        if (n > 0) try w.writeAll("\n" ++ notice_rule ++ "\n");
        for (group.items) |s| {
            try w.writeAll("Files:   ");
            for (s.files, 0..) |f, i| try w.print("{s}{s}", .{ if (i > 0) ", " else "", f });
            try w.print("\nLicense: {s}\n", .{s.license_url});
        }
        try w.print("SPDX:    {s}\n" ++ notice_dashes ++ "\n{s}\n", .{ group.items[0].spdx, body });
    }
    try w.writeAll("```\n");
    const others = [_]struct { []const u8, []const u8, Io.Dir, []const u8 }{
        .{
            "YAML-Syntax-Highlighter",
            "Visual Studio Code's grammar of YAML. <https://github.com/RedCMD/YAML-Syntax-Highlighter>",
            packages.yaml,
            "LICENSE.md",
        },
        .{
            "taplo",
            "The grammar of TOML of taplo, a toolkit of TOML. <https://github.com/tamasfe/taplo>",
            packages.taplo,
            "editors/vscode/LICENSE.md",
        },
        .{
            "linguist",
            "GitHub's list of languages, whose `languages.yml` the table of the languages of files is " ++
                "made from. <https://github.com/github-linguist/linguist>",
            packages.linguist,
            "LICENSE",
        },
    };
    for (others) |o| {
        const license = try o[2].readFileAlloc(io, o[3], arena, .unlimited);
        try w.print("\n### {s}\n\n{s}\n\n```\n{s}\n```\n", .{ o[0], o[1], std.mem.trim(u8, license, "\n") });
    }
    try writeLfsNotices(arena, io, w, lfs_licenses);

    if (!std.mem.eql(u8, out_path, "--check")) {
        return Io.Dir.cwd().writeFile(io, .{ .sub_path = out_path, .data = text.written() });
    }
    if (!std.mem.eql(u8, current, text.written())) {
        const why = "holds other notices of the grammars or of Git LFS than they carry: run `zig build notices`";
        fail("{s} " ++ why, .{notices_path});
    }
}
