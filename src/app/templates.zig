//! What a new repository can start with beside its README: a `.gitignore` and a license, from
//! texts compiled into the core
//! (docs/adr/0120-a-new-repositorys-gitignore-and-license-are-templates-of-the-core.md). Nothing
//! is fetched: the core is pure, and GitDesk needs no network but git's.
//!
//! A license names the year the form holds and the author of git's identity; the core reads no
//! clock.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const t = @import("../app.zig").t;
const must = uim.must;

/// What `.gitignore` holds for `template`; null for none.
pub fn gitIgnore(template: t.GitIgnore) ?[]const u8 {
    return switch (template) {
        .none => null,
        .macOS =>
        \\# macOS
        \\.DS_Store
        \\.AppleDouble
        \\.LSOverride
        \\._*
        \\.Spotlight-V100
        \\.Trashes
        \\
        ,
        .node =>
        \\# Node
        \\node_modules/
        \\npm-debug.log*
        \\yarn-debug.log*
        \\yarn-error.log*
        \\.npm
        \\.env
        \\dist/
        \\coverage/
        \\
        ,
        .python =>
        \\# Python
        \\__pycache__/
        \\*.py[cod]
        \\*.egg-info/
        \\.eggs/
        \\build/
        \\dist/
        \\.venv/
        \\venv/
        \\.pytest_cache/
        \\.mypy_cache/
        \\
        ,
        .rust =>
        \\# Rust
        \\/target/
        \\**/*.rs.bk
        \\
        ,
        .zig =>
        \\# Zig
        \\.zig-cache/
        \\zig-out/
        \\
        ,
    };
}

/// What `LICENSE` holds for `license`, naming `year` and `holder`; null for none.
pub fn license(a: Allocator, which: t.License, year: []const u8, holder: []const u8) ?[]const u8 {
    return switch (which) {
        .none => null,
        .mit => must(a.print(mit, .{ year, holder })),
        .isc => must(a.print(isc, .{ year, holder })),
        .bsd2Clause => must(a.print(bsd2, .{ year, holder })),
    };
}

const mit =
    \\MIT License
    \\
    \\Copyright (c) {s} {s}
    \\
    \\Permission is hereby granted, free of charge, to any person obtaining a copy
    \\of this software and associated documentation files (the "Software"), to deal
    \\in the Software without restriction, including without limitation the rights
    \\to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
    \\copies of the Software, and to permit persons to whom the Software is
    \\furnished to do so, subject to the following conditions:
    \\
    \\The above copyright notice and this permission notice shall be included in all
    \\copies or substantial portions of the Software.
    \\
    \\THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
    \\IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
    \\FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
    \\AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
    \\LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
    \\OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
    \\SOFTWARE.
    \\
;

const isc =
    \\ISC License
    \\
    \\Copyright (c) {s} {s}
    \\
    \\Permission to use, copy, modify, and/or distribute this software for any
    \\purpose with or without fee is hereby granted, provided that the above
    \\copyright notice and this permission notice appear in all copies.
    \\
    \\THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
    \\WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
    \\MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
    \\ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
    \\WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
    \\ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF
    \\OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.
    \\
;

const bsd2 =
    \\BSD 2-Clause License
    \\
    \\Copyright (c) {s}, {s}
    \\
    \\Redistribution and use in source and binary forms, with or without
    \\modification, are permitted provided that the following conditions are met:
    \\
    \\1. Redistributions of source code must retain the above copyright notice, this
    \\   list of conditions and the following disclaimer.
    \\
    \\2. Redistributions in binary form must reproduce the above copyright notice,
    \\   this list of conditions and the following disclaimer in the documentation
    \\   and/or other materials provided with the distribution.
    \\
    \\THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
    \\AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
    \\IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
    \\DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE
    \\FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
    \\DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
    \\SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER
    \\CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY,
    \\OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
    \\OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
    \\
;

test "a license names its year and its holder, and none is no file" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const text = license(a, .mit, "2026", "Ada Lovelace").?;
    try std.testing.expect(std.mem.find(u8, text, "Copyright (c) 2026 Ada Lovelace\n") != null);
    try std.testing.expectEqual(null, license(a, .none, "2026", "Ada"));
    try std.testing.expectEqual(null, gitIgnore(.none));
    try std.testing.expect(std.mem.endsWith(u8, gitIgnore(.zig).?, "zig-out/\n"));
}
