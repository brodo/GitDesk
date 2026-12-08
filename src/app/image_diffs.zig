//! The diff of an image, as a view shows it: its old and its new version, each with its title
//! and its size, and how they are compared, in GitHub Desktop's words (`app/src/ui/diff/image-diffs/`,
//! docs/decisions.md).

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const t = @import("../app.zig").t;
const must = uim.must;

/// The diff of the image of `file` that `loaded` holds, its two versions compared as `compare`
/// says: side by side, each has its size under it, and the change of the size is under both. One
/// version alone has its size under it, and is compared with nothing.
pub fn view(a: Allocator, file: t.Path, loaded: t.LoadedDiff, compare: t.ImageCompare) t.ImageDiffView {
    const both = loaded.oldImage != null and loaded.newImage != null;
    const captions = !both or compare == .twoUp;
    var shown: t.ImageDiffView = .{
        .path = file.path,
        .folder = file.folder(),
        .name = file.name(),
        .previous = if (loaded.oldImage) |image| side(a, image, "Deleted", captions) else null,
        .current = if (loaded.newImage) |image| side(a, image, "Added", captions) else null,
        .compare = if (both) compare else null,
    };
    if (both and compare == .twoUp) {
        const old = loaded.oldImage.?.bytes;
        const new = loaded.newImage.?.bytes;
        shown.sizeChanged = if (new > old) .grew else if (new < old) .shrank else .same;
        shown.sizeChange = sizeChange(a, old, new);
    }
    return shown;
}

fn side(a: Allocator, image: t.Image, title: []const u8, caption: bool) t.ImageSide {
    return .{ .image = image, .title = title, .caption = if (caption) captionOf(a, image) else null };
}

/// "W: 120px | H: 80px | Size: 4.2 KiB", as GitHub Desktop's 2-up words it, or the size alone
/// where the image's header gives no width and height.
fn captionOf(a: Allocator, image: t.Image) []const u8 {
    var size: [32]u8 = undefined;
    const bytes = formatBytes(&size, @intCast(image.bytes));
    const pixels = image.pixels orelse return must(a.print("Size: {s}", .{bytes}));
    return must(a.print("W: {d}px | H: {d}px | Size: {s}", .{ pixels.width, pixels.height, bytes }));
}

/// "Diff: +1.5 KiB (150%)", the new size against the old as a share of it, or "Diff: No size
/// difference", as GitHub Desktop's 2-up words it. A share of an old image of no bytes is left out.
fn sizeChange(a: Allocator, old: u64, new: u64) []const u8 {
    if (old == new) return "Diff: No size difference";
    const change = @as(i64, @intCast(new)) - @as(i64, @intCast(old));
    var size: [32]u8 = undefined;
    const bytes = formatBytes(&size, change);
    const sign = if (change > 0) "+" else "";
    if (old == 0) return must(a.print("Diff: {s}{s}", .{ sign, bytes }));
    const share = (new * 100 + old / 2) / old;
    return must(a.print("Diff: {s}{s} ({d}%)", .{ sign, bytes, share }));
}

/// `bytes` with the unit of 1024s it is at least one of, to two places without the zeros that end
/// them, as GitHub Desktop's `formatBytes(bytes, 2)` words a size: "512 B", "4.2 KiB", "-1.25 MiB".
pub fn formatBytes(buffer: []u8, bytes: i64) []const u8 {
    const units = [_][]const u8{ "B", "KiB", "MiB", "GiB", "TiB", "PiB", "EiB" };
    const magnitude = @abs(bytes);
    var unit: usize = 0;
    var scale: u64 = 1;
    while (unit + 1 < units.len and magnitude >= scale * 1024) : (unit += 1) scale *= 1024;
    // Hundredths of the unit, rounded half away from zero.
    const hundredths = (@as(u128, magnitude) * 100 + scale / 2) / scale;
    const sign = if (bytes < 0) "-" else "";
    const whole = hundredths / 100;
    const part = hundredths % 100;
    return (if (part == 0)
        std.fmt.bufPrint(buffer, "{s}{d} {s}", .{ sign, whole, units[unit] })
    else if (part % 10 == 0)
        std.fmt.bufPrint(buffer, "{s}{d}.{d} {s}", .{ sign, whole, part / 10, units[unit] })
    else
        std.fmt.bufPrint(buffer, "{s}{d}.{d:0>2} {s}", .{ sign, whole, part, units[unit] })) catch unreachable;
}

const expectEqualStrings = std.testing.expectEqualStrings;
const expectEqual = std.testing.expectEqual;

test "a size is worded in units of 1024 to two places, as GitHub Desktop words it" {
    var buffer: [32]u8 = undefined;
    try expectEqualStrings("0 B", formatBytes(&buffer, 0));
    try expectEqualStrings("512 B", formatBytes(&buffer, 512));
    try expectEqualStrings("1023 B", formatBytes(&buffer, 1023));
    try expectEqualStrings("1 KiB", formatBytes(&buffer, 1024));
    try expectEqualStrings("1.5 KiB", formatBytes(&buffer, 1536));
    try expectEqualStrings("4.21 KiB", formatBytes(&buffer, 4311));
    try expectEqualStrings("-1.25 MiB", formatBytes(&buffer, -1310720));
}

fn imageOf(bytes: u64, pixels: ?t.Pixels) t.Image {
    return .{ .format = .png, .base64 = "", .bytes = bytes, .pixels = pixels, .key = bytes };
}

test "two versions side by side have their sizes, and the change of the size under both" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const loaded: t.LoadedDiff = .{
        .path = "art/logo.png",
        .content = .image,
        .oldImage = imageOf(1024, .{ .width = 120, .height = 80 }),
        .newImage = imageOf(1536, null),
    };
    const two_up = view(a, .{ .path = "art/logo.png" }, loaded, .twoUp);
    try expectEqualStrings("logo.png", two_up.name);
    try expectEqualStrings("Deleted", two_up.previous.?.title);
    try expectEqualStrings("W: 120px | H: 80px | Size: 1 KiB", two_up.previous.?.caption.?);
    try expectEqualStrings("Added", two_up.current.?.title);
    try expectEqualStrings("Size: 1.5 KiB", two_up.current.?.caption.?);
    try expectEqual(.twoUp, two_up.compare);
    try expectEqualStrings("Diff: +512 B (150%)", two_up.sizeChange.?);
    try expectEqual(.grew, two_up.sizeChanged);

    // A swipe shows no sizes.
    const swipe = view(a, .{ .path = "art/logo.png" }, loaded, .swipe);
    try expectEqual(null, swipe.previous.?.caption);
    try expectEqual(null, swipe.sizeChange);

    var smaller = loaded;
    smaller.newImage = imageOf(512, null);
    try expectEqualStrings("Diff: -512 B (50%)", view(a, .{ .path = "a.png" }, smaller, .twoUp).sizeChange.?);
    smaller.newImage = imageOf(1024, null);
    try expectEqualStrings("Diff: No size difference", view(a, .{ .path = "a.png" }, smaller, .twoUp).sizeChange.?);

    // An image added is compared with nothing, and has its size.
    const added = view(a, .{ .path = "a.png" }, .{ .content = .image, .newImage = imageOf(10, null) }, .swipe);
    try expectEqual(null, added.previous);
    try expectEqual(null, added.compare);
    try expectEqualStrings("Size: 10 B", added.current.?.caption.?);
    try expectEqual(null, added.sizeChange);
}
