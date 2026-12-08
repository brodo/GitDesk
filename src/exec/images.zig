//! The versions of an image a diff shows: its format by the extension of its file, as GitHub
//! Desktop knows it (`imageFileExtensions` of `app/src/lib/git/diff.ts`), its bytes read from a
//! blob or the working tree, and its width and height read from its header (docs/decisions.md).

const std = @import("std");
const Io = std.Io;
const t = @import("gitdesk_machine").types;
const git = @import("git.zig");

/// The format of the image the file at `path` is, by its extension in any case; null for a file
/// of another extension, whose diff is that of a binary.
pub fn formatOf(path: []const u8) ?t.ImageFormat {
    const extension = std.fs.path.extension(path);
    const formats = [_]struct { []const u8, t.ImageFormat }{
        .{ ".png", .png }, .{ ".jpg", .jpeg },  .{ ".jpeg", .jpeg }, .{ ".gif", .gif },
        .{ ".ico", .ico }, .{ ".webp", .webp }, .{ ".bmp", .bmp },   .{ ".avif", .avif },
    };
    for (formats) |format| if (std.ascii.eqlIgnoreCase(extension, format[0])) return format[1];
    return null;
}

/// Where a version of an image is read from.
pub const Source = union(enum) {
    /// The blob of the repository with this id.
    blob: []const u8,
    /// The file of the working tree at this absolute path.
    tree: []const u8,
};

/// The version of the image of `format` at `source`, at most `limit` bytes long; null where the
/// working tree has no regular file there, and `OutputTooLong` where it is longer.
pub fn read(r: *git.Run, format: t.ImageFormat, source: Source, limit: usize) !?t.Image {
    const bytes = switch (source) {
        .blob => |id| bytes: {
            const output = try r.execLimited(&.{ "cat-file", "blob", id }, limit);
            if (output.code != 0) return r.failed(&.{ "cat-file", "blob", id }, output);
            break :bytes output.stdout;
        },
        .tree => |path| bytes: {
            const cwd = Io.Dir.cwd();
            const stat = cwd.statFile(r.io, path, .{ .follow_symlinks = false }) catch return null;
            if (stat.kind != .file) return null;
            if (stat.size > limit) return error.OutputTooLong;
            const file = cwd.openFile(r.io, path, .{}) catch return null;
            defer file.close(r.io);
            const buffer = try r.arena.alloc(u8, @intCast(stat.size));
            break :bytes buffer[0 .. file.readPositionalAll(r.io, buffer, 0) catch return null];
        },
    };
    return try of(r.arena, format, bytes);
}

/// The image of `format` whose file holds `bytes`, its base64 in `a`.
pub fn of(a: std.mem.Allocator, format: t.ImageFormat, bytes: []const u8) !t.Image {
    const encoder = std.base64.standard.Encoder;
    const base64 = try a.alloc(u8, encoder.calcSize(bytes.len));
    return .{
        .format = format,
        .base64 = encoder.encode(base64, bytes),
        .bytes = bytes.len,
        .pixels = pixelsOf(format, bytes),
        .key = std.hash.Wyhash.hash(0, bytes),
    };
}

/// The width and the height of the image of `format` that `bytes` are, as its header says them;
/// null where the header is cut off or is not of that format. Of an icon, its largest image's; of
/// an AVIF, its largest image's too.
pub fn pixelsOf(format: t.ImageFormat, bytes: []const u8) ?t.Pixels {
    return switch (format) {
        .png => png(bytes),
        .jpeg => jpeg(bytes),
        .gif => gif(bytes),
        .ico => ico(bytes),
        .webp => webp(bytes),
        .bmp => bmp(bytes),
        .avif => avif(bytes),
    };
}

fn int(comptime T: type, bytes: []const u8, at: usize, endian: std.builtin.Endian) ?T {
    const n = @divExact(@typeInfo(T).int.bits, 8);
    if (at + n > bytes.len) return null;
    return std.mem.readInt(T, bytes[at..][0..n], endian);
}

fn pixels(width: u32, height: u32) ?t.Pixels {
    if (width == 0 or height == 0) return null;
    return .{ .width = width, .height = height };
}

/// The signature, then the chunk IHDR, which begins with the width and the height.
fn png(bytes: []const u8) ?t.Pixels {
    if (!std.mem.startsWith(u8, bytes, "\x89PNG\r\n\x1a\n") or bytes.len < 24) return null;
    if (!std.mem.eql(u8, bytes[12..16], "IHDR")) return null;
    return pixels(int(u32, bytes, 16, .big).?, int(u32, bytes, 20, .big).?);
}

/// The width and the height of the logical screen, after the signature.
fn gif(bytes: []const u8) ?t.Pixels {
    if (!std.mem.startsWith(u8, bytes, "GIF87a") and !std.mem.startsWith(u8, bytes, "GIF89a")) return null;
    return pixels(int(u16, bytes, 6, .little) orelse return null, int(u16, bytes, 8, .little) orelse return null);
}

/// The header of the bitmap after the file's: the old one of 12 bytes with sizes of 16 bits, any
/// other with sizes of 32 bits, a height below 0 for rows from the top.
fn bmp(bytes: []const u8) ?t.Pixels {
    if (!std.mem.startsWith(u8, bytes, "BM")) return null;
    const size = int(u32, bytes, 14, .little) orelse return null;
    if (size == 12) {
        const width = int(u16, bytes, 18, .little) orelse return null;
        return pixels(width, int(u16, bytes, 20, .little) orelse return null);
    }
    const width = int(i32, bytes, 18, .little) orelse return null;
    const height = int(i32, bytes, 22, .little) orelse return null;
    return pixels(@abs(width), @abs(height));
}

/// The entries of the directory after its header, each with a width and a height of a byte, 0 for
/// 256: the largest of them.
fn ico(bytes: []const u8) ?t.Pixels {
    if (int(u16, bytes, 0, .little) != 0 or int(u16, bytes, 2, .little) != 1) return null;
    const count = int(u16, bytes, 4, .little).?;
    var largest: ?t.Pixels = null;
    for (0..count) |i| {
        const at = 6 + i * 16;
        if (at + 2 > bytes.len) break;
        const width: u32 = if (bytes[at] == 0) 256 else bytes[at];
        const height: u32 = if (bytes[at + 1] == 0) 256 else bytes[at + 1];
        if (largest == null or width * height > largest.?.width * largest.?.height)
            largest = .{ .width = width, .height = height };
    }
    return largest;
}

/// The segments after the start of the image, up to the first start of a frame, which holds the
/// height and the width.
fn jpeg(bytes: []const u8) ?t.Pixels {
    if (!std.mem.startsWith(u8, bytes, "\xff\xd8")) return null;
    var at: usize = 2;
    while (at + 4 <= bytes.len) {
        if (bytes[at] != 0xff) return null;
        const marker = bytes[at + 1];
        // A byte of fill before a marker.
        if (marker == 0xff) {
            at += 1;
            continue;
        }
        // A marker without a length: a restart, or the start of the image again.
        if (marker == 0x01 or (marker >= 0xd0 and marker <= 0xd8)) {
            at += 2;
            continue;
        }
        const length = int(u16, bytes, at + 2, .big).?;
        const frame = marker >= 0xc0 and marker <= 0xcf and marker != 0xc4 and marker != 0xc8 and marker != 0xcc;
        if (frame) return pixels(
            int(u16, bytes, at + 7, .big) orelse return null,
            int(u16, bytes, at + 5, .big) orelse return null,
        );
        at += 2 + @as(usize, length);
    }
    return null;
}

/// The first chunk of the RIFF file: of a lossy image the frame's header, of a lossless one its
/// header of 14 bits each less one, of an extended one the canvas of 24 bits each less one.
fn webp(bytes: []const u8) ?t.Pixels {
    if (bytes.len < 30 or !std.mem.eql(u8, bytes[0..4], "RIFF") or !std.mem.eql(u8, bytes[8..12], "WEBP"))
        return null;
    const chunk = bytes[12..16];
    if (std.mem.eql(u8, chunk, "VP8 ")) {
        if (!std.mem.eql(u8, bytes[23..26], "\x9d\x01\x2a")) return null;
        return pixels(int(u16, bytes, 26, .little).? & 0x3fff, int(u16, bytes, 28, .little).? & 0x3fff);
    }
    if (std.mem.eql(u8, chunk, "VP8L")) {
        if (bytes[20] != 0x2f) return null;
        const bits = int(u32, bytes, 21, .little).?;
        return pixels((bits & 0x3fff) + 1, ((bits >> 14) & 0x3fff) + 1);
    }
    if (std.mem.eql(u8, chunk, "VP8X")) {
        return pixels(@as(u32, int(u24, bytes, 24, .little).?) + 1, @as(u32, int(u24, bytes, 27, .little).?) + 1);
    }
    return null;
}

/// The boxes of the file: in `meta`, `iprp`, then `ipco`, the properties of its images, each
/// `ispe` of which holds an image's width and height: the largest of them.
fn avif(bytes: []const u8) ?t.Pixels {
    const meta = box(bytes, "meta") orelse return null;
    // `meta` is a full box: a version and flags before its boxes.
    if (meta.len < 4) return null;
    const iprp = box(meta[4..], "iprp") orelse return null;
    const ipco = box(iprp, "ipco") orelse return null;
    var largest: ?t.Pixels = null;
    var rest = ipco;
    while (next(rest)) |found| : (rest = found.after) {
        if (!std.mem.eql(u8, found.kind, "ispe") or found.body.len < 12) continue;
        const size = pixels(int(u32, found.body, 4, .big).?, int(u32, found.body, 8, .big).?) orelse continue;
        if (largest == null or @as(u64, size.width) * size.height > @as(u64, largest.?.width) * largest.?.height)
            largest = size;
    }
    return largest;
}

const Box = struct { kind: []const u8, body: []const u8, after: []const u8 };

/// The box at the start of `bytes`: its type, what it holds, and the bytes after it.
fn next(bytes: []const u8) ?Box {
    const size = int(u32, bytes, 0, .big) orelse return null;
    if (bytes.len < 8) return null;
    const header: usize, const length: u64 = switch (size) {
        0 => .{ 8, bytes.len },
        1 => .{ 16, int(u64, bytes, 8, .big) orelse return null },
        else => .{ 8, size },
    };
    if (length < header or length > bytes.len) return null;
    const end: usize = @intCast(length);
    return .{ .kind = bytes[4..8], .body = bytes[header..end], .after = bytes[end..] };
}

/// What the first box of the type `kind` among `bytes` holds.
fn box(bytes: []const u8, kind: []const u8) ?[]const u8 {
    var rest = bytes;
    while (next(rest)) |found| : (rest = found.after) if (std.mem.eql(u8, found.kind, kind)) return found.body;
    return null;
}

const expectEqual = std.testing.expectEqual;

fn zeros(comptime n: usize) [n]u8 {
    return @splat(0);
}

test "an image's format is its file's extension, in any case" {
    try expectEqual(.png, formatOf("art/logo.png"));
    try expectEqual(.jpeg, formatOf("photo.JPG"));
    try expectEqual(.jpeg, formatOf("photo.jpeg"));
    try expectEqual(.avif, formatOf("a.b/c.avif"));
    try expectEqual(null, formatOf("icon.svg"));
    try expectEqual(null, formatOf("png"));
    try expectEqual(null, formatOf("image.bin"));
}

test "the width and the height of an image are read from its header" {
    const png_header = "\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR\x00\x00\x00\x78\x00\x00\x00\x50\x08\x06\x00\x00\x00";
    try expectEqual(t.Pixels{ .width = 120, .height = 80 }, pixelsOf(.png, png_header));
    try expectEqual(null, pixelsOf(.png, png_header[0..20]));
    try expectEqual(null, pixelsOf(.png, "GIF89a\x78\x00\x50\x00"));

    try expectEqual(t.Pixels{ .width = 120, .height = 80 }, pixelsOf(.gif, "GIF89a\x78\x00\x50\x00"));

    const bmp_header = "BM" ++ zeros(12) ++ "\x28\x00\x00\x00" ++ "\x78\x00\x00\x00" ++ "\xb0\xff\xff\xff";
    try expectEqual(t.Pixels{ .width = 120, .height = 80 }, pixelsOf(.bmp, bmp_header));
    const core_header = "BM" ++ zeros(12) ++ "\x0c\x00\x00\x00" ++ "\x78\x00\x50\x00";
    try expectEqual(t.Pixels{ .width = 120, .height = 80 }, pixelsOf(.bmp, core_header));

    // Two images of 16 and of 256 pixels a side.
    const icon = "\x00\x00\x01\x00\x02\x00" ++ "\x10\x10" ++ zeros(14) ++ "\x00\x00" ++ zeros(14);
    try expectEqual(t.Pixels{ .width = 256, .height = 256 }, pixelsOf(.ico, icon));

    // A segment APP0, then the start of a frame of 80 rows of 120.
    const jpeg_header = "\xff\xd8" ++ "\xff\xe0\x00\x04\x00\x00" ++ "\xff\xc0\x00\x11\x08\x00\x50\x00\x78\x03";
    try expectEqual(t.Pixels{ .width = 120, .height = 80 }, pixelsOf(.jpeg, jpeg_header));
    try expectEqual(null, pixelsOf(.jpeg, "\xff\xd8\xff\xe0\x00\x04\x00\x00"));

    const lossy = "RIFF\x00\x00\x00\x00WEBPVP8 \x00\x00\x00\x00" ++ "\x00\x00\x00\x9d\x01\x2a\x78\x00\x50\x00";
    try expectEqual(t.Pixels{ .width = 120, .height = 80 }, pixelsOf(.webp, lossy));
    // 119 and 79 in 14 bits each.
    const lossless = "RIFF\x00\x00\x00\x00WEBPVP8L\x00\x00\x00\x00\x2f" ++ "\x77\xc0\x13\x00" ++ zeros(5);
    try expectEqual(t.Pixels{ .width = 120, .height = 80 }, pixelsOf(.webp, lossless));
    const extended = "RIFF\x00\x00\x00\x00WEBPVP8X\x0a\x00\x00\x00\x00\x00\x00\x00" ++ "\x77\x00\x00\x4f\x00\x00";
    try expectEqual(t.Pixels{ .width = 120, .height = 80 }, pixelsOf(.webp, extended));

    const ispe = "\x00\x00\x00\x14ispe\x00\x00\x00\x00\x00\x00\x00\x78\x00\x00\x00\x50";
    const small = "\x00\x00\x00\x14ispe\x00\x00\x00\x00\x00\x00\x00\x10\x00\x00\x00\x10";
    const ipco = "\x00\x00\x00\x30ipco" ++ small ++ ispe;
    const iprp = "\x00\x00\x00\x38iprp" ++ ipco;
    const meta = "\x00\x00\x00\x4cmeta\x00\x00\x00\x00" ++ "\x00\x00\x00\x08hdlr" ++ iprp;
    const ftyp = "\x00\x00\x00\x10ftypavif\x00\x00\x00\x00";
    try expectEqual(t.Pixels{ .width = 120, .height = 80 }, pixelsOf(.avif, ftyp ++ meta));
    try expectEqual(null, pixelsOf(.avif, ftyp));
}

test "an image holds its bytes in base64, how many there are, and a key of them" {
    const a = std.testing.allocator;
    const image = try of(a, .gif, "GIF89a\x01\x00\x01\x00");
    defer a.free(image.base64);
    try std.testing.expectEqualStrings("R0lGODlhAQABAA==", image.base64);
    try expectEqual(10, image.bytes);
    try expectEqual(t.Pixels{ .width = 1, .height = 1 }, image.pixels);
    try expectEqual(std.hash.Wyhash.hash(0, "GIF89a\x01\x00\x01\x00"), image.key);
    try expectEqual("", t.Image.logged(image).base64);
}
