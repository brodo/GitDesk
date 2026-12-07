//! The colours of a diff's lines by their language: a TextMate grammar's tokeniser, which runs
//! a grammar as Visual Studio Code's `vscode-textmate` does, on Oniguruma, and the parts of each
//! line whose scopes map to a `SyntaxScope`. The executors alone import it, as the module
//! `gitdesk_syntax` (docs/adr/0288-the-diff-is-coloured-by-its-language.md).
//!
//! - `convert.zig`: a grammar's JSON made a block, which the build embeds
//! - `block.zig`: the block, written and read where it lies
//! - `scopes.zig`: the `SyntaxScope` a scope name maps to
//! - `files.zig`: a file's language by its name and its first line
//! - `grammar.zig`: the grammars the tokeniser has, and a language's grammar with its scanners
//! - `regex.zig` and `onig.zig`: a rule's regexes, and the scanners that search them on Oniguruma
//! - `tokenizer.zig`: a file's lines tokenised one at a time, and each line's spans
//!
//! The grammars the build ships, packed, and the table of the languages of files are the module
//! `gitdesk_grammars`, which `tools/grammars.zig` writes. A file is tokenised as so:
//!
//!     const grammars = @import("gitdesk_grammars");
//!     var languages: Languages = .init(gpa, io, &grammars.entries, grammars.table);
//!     const grammar = try languages.acquireFile(path, first_line) orelse return; // no colours
//!     defer languages.release(grammar);
//!     var lines: Lines = .init(gpa, grammar, deadline);
//!     defer lines.deinit();
//!     for (each line) |line| try lines.next(line, &spans);

pub const SyntaxScope = @import("scopes.zig").SyntaxScope;
pub const scopes = @import("scopes.zig");
pub const block = @import("block.zig");
pub const convert = @import("convert.zig");
pub const Entry = @import("grammar.zig").Entry;
pub const Table = @import("files.zig").Table;
pub const Languages = @import("grammar.zig").Languages;
pub const Grammar = @import("grammar.zig").Grammar;
pub const badRegex = @import("grammar.zig").badRegex;
pub const Lines = @import("tokenizer.zig").Lines;
pub const Span = @import("tokenizer.zig").Span;
pub const Deadline = @import("tokenizer.zig").Deadline;

test {
    _ = scopes;
    _ = block;
    _ = convert;
    _ = @import("files.zig");
    _ = @import("grammar.zig");
    _ = @import("regex.zig");
    _ = @import("tests.zig");
}
