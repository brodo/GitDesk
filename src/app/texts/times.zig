//! The words of times and of who wrote a commit: a date in the author's zone,
//! how long ago something was, a row's byline, when the repository was last
//! fetched, and an author's initials.

const std = @import("std");
const Allocator = std.mem.Allocator;
const uim = @import("uim");
const core = @import("../../app.zig");
const t = core.t;
const must = uim.must;
const plural = @import("words.zig").plural;

/// When `author` wrote a commit, in their time zone: "2026-11-17 14:03", with the zone after it
/// if `zone`: "2026-11-17 14:03 +0100".
pub fn date(a: Allocator, author: t.Author, zone: bool) []const u8 {
    const shown = clock(a, author.time +| @as(i64, author.offset) * std.time.s_per_min);
    if (!zone) return shown;
    const east = author.offset >= 0;
    const minutes: u16 = @abs(author.offset);
    return must(a.print("{s} {s}{d:0>2}{d:0>2}", .{ shown, if (east) "+" else "-", minutes / 60, minutes % 60 }));
}

/// The date and the time of day a clock shows `there` seconds after 1970-01-01 00:00 by it:
/// "2026-11-17 14:03".
fn clock(a: Allocator, there: i64) []const u8 {
    const day_seconds = std.time.s_per_day;
    const seconds: u32 = @intCast(@mod(there, day_seconds));
    const year, const month, const day = civil(@divFloor(there, day_seconds));
    return must(a.print("{d}-{d:0>2}-{d:0>2} {d:0>2}:{d:0>2}", .{
        year, @as(u32, @intCast(month)), @as(u32, @intCast(day)), seconds / 3600, seconds % 3600 / 60,
    }));
}

/// The year, month and day of the day `days` after 1970-01-01, in the proleptic Gregorian
/// calendar (Howard Hinnant's `civil_from_days`). `std.time.epoch` counts unsigned seconds from
/// 1970 in a year of 16 bits, and a date in the author's zone can fall before 1970.
fn civil(days: i64) struct { i64, i64, i64 } {
    const z = days + 719468;
    const era = @divFloor(z, 146097);
    const of_era = z - era * 146097;
    const year_of_era = @divFloor(of_era - @divFloor(of_era, 1460) + @divFloor(of_era, 36524) -
        @divFloor(of_era, 146096), 365);
    const of_year = of_era - (365 * year_of_era + @divFloor(year_of_era, 4) - @divFloor(year_of_era, 100));
    const shifted = @divFloor(5 * of_year + 2, 153); // March is 0
    const day = of_year - @divFloor(153 * shifted + 2, 5) + 1;
    const month = if (shifted < 10) shifted + 3 else shifted - 9;
    const year = year_of_era + era * 400;
    return .{ if (month <= 2) year + 1 else year, month, day };
}

/// How long before a time `now` something was, as a time is worded by it
/// (docs/adr/index.md#0152): the whole minutes, hours or
/// days counted down, under a minute or after `now` none, and from seven days on no count.
const Age = union(enum) {
    justNow,
    minutes: u32,
    hours: u32,
    days: u32,
    /// Seven days or more: the date says it.
    dated,

    /// The age of the time `at`, in seconds since 1970-01-01 00:00 UTC as git keeps it, at the
    /// time `now` the model has, in milliseconds since then: a time after it is the present.
    fn of(at: i64, now: i64) Age {
        const ms_per_min = std.time.ms_per_min;
        const past = now -| (at *| std.time.ms_per_s);
        if (past < ms_per_min) return .justNow;
        if (past < std.time.ms_per_hour) return .{ .minutes = @intCast(@divFloor(past, ms_per_min)) };
        if (past < std.time.ms_per_day) return .{ .hours = @intCast(@divFloor(past, std.time.ms_per_hour)) };
        if (past < std.time.ms_per_week) return .{ .days = @intCast(@divFloor(past, std.time.ms_per_day)) };
        return .dated;
    }
};

/// How long before `now` the time `at` was, in words: "just now", "1 minute ago", "3 hours ago",
/// "6 days ago"; null from seven days on, where a date says it
/// (docs/adr/index.md#0158).
fn ago(a: Allocator, at: i64, now: i64) ?[]const u8 {
    return switch (Age.of(at, now)) {
        .justNow => "just now",
        .minutes => |n| must(a.print("{d} {s} ago", .{ n, plural(n, "minute", "minutes") })),
        .hours => |n| must(a.print("{d} {s} ago", .{ n, plural(n, "hour", "hours") })),
        .days => |n| must(a.print("{d} {s} ago", .{ n, plural(n, "day", "days") })),
        .dated => null,
    };
}

/// When `author` wrote a commit, an issue or a comment, as of `now`: how long ago, and from seven
/// days on the date in their time zone: "3 hours ago", "2026-11-17 14:03".
pub fn when(a: Allocator, author: t.Author, now: i64) []const u8 {
    return ago(a, author.time, now) orelse date(a, author, false);
}

/// Who wrote a commit and when, as a row of the history says it as of `now`:
/// "Ada Lovelace · 3 hours ago", "Ada Lovelace · 2026-11-17 14:03".
pub fn byline(a: Allocator, author: t.Author, now: i64) []const u8 {
    return must(a.print("{s} \u{00b7} {s}", .{ author.name, when(a, author, now) }));
}

/// The year of the time `at`, in milliseconds since 1970-01-01 00:00 UTC, in a time zone
/// `utc_offset` seconds ahead of UTC: the year a new repository's license names
/// (docs/adr/0272-the-shell-passes-the-time-and-a-new-license-names-this-year.md).
pub fn yearOf(at: i64, utc_offset: i32) i64 {
    const there = @divFloor(at, std.time.ms_per_s) +| utc_offset;
    const shown, _, _ = civil(@divFloor(there, std.time.s_per_day));
    return shown;
}

/// When the repository was last fetched, as the remote's button says it as of `now`: "Last
/// fetched 5 minutes ago", from seven days on the date in the person's time zone, `utc_offset`
/// seconds ahead of UTC: "Last fetched 2026-11-10 15:03"; "Never fetched" for `fetched` null.
/// `fetched` is in seconds since 1970-01-01 00:00 UTC.
pub fn lastFetched(a: Allocator, fetched: ?i64, now: i64, utc_offset: i32) []const u8 {
    const at = fetched orelse return "Never fetched";
    if (ago(a, at, now)) |words| return must(a.print("Last fetched {s}", .{words}));
    return must(a.print("Last fetched {s}", .{clock(a, at +| utc_offset)}));
}

/// When the tip of a branch was committed, as a row of the review of the branches says it as of
/// `now`, as `lastFetched` words its time: "Last commit 3 days ago", "Last commit 2026-03-10 15:03".
/// `committed` is in seconds since 1970-01-01 00:00 UTC.
pub fn tipCommitted(a: Allocator, committed: i64, now: i64, utc_offset: i32) []const u8 {
    if (ago(a, committed, now)) |words| return must(a.print("Last commit {s}", .{words}));
    return must(a.print("Last commit {s}", .{clock(a, committed +| utc_offset)}));
}

/// The initials of a name, for an avatar: the first letter of its first word and of its last,
/// in capitals: "AL" of "Ada Lovelace", "G" of "grace". A letter outside ASCII is kept as it is.
/// Null for a name without a word.
pub fn initials(a: Allocator, name: []const u8) ?[]const u8 {
    var words = std.mem.tokenizeAny(u8, name, &std.ascii.whitespace);
    const first = words.next() orelse return null;
    var last = first;
    while (words.next()) |word| last = word;
    var out: std.ArrayList(u8) = .empty;
    must(out.appendSlice(a, initial(first)));
    if (last.ptr != first.ptr) must(out.appendSlice(a, initial(last)));
    for (out.items) |*c| c.* = std.ascii.toUpper(c.*);
    return out.items;
}

/// The first character of `word`, whole: the bytes of its first code point.
fn initial(word: []const u8) []const u8 {
    const len = std.unicode.utf8ByteSequenceLength(word[0]) catch 1;
    return word[0..@min(len, word.len)];
}

test "a date is the author's, in their time zone" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    // 2026-11-17 13:03 UTC, written at +0100.
    const ada: t.Author = .{ .name = "Ada Lovelace", .email = "ada@example.com", .time = 1794920580, .offset = 60 };
    try expectEqualStrings("2026-11-17 14:03", date(a, ada, false));
    try expectEqualStrings("2026-11-17 14:03 +0100", date(a, ada, true));
    // A row says the date from seven days on.
    const week_later = (ada.time + std.time.s_per_week) * std.time.ms_per_s;
    try expectEqualStrings("Ada Lovelace \u{00b7} 2026-11-17 14:03", byline(a, ada, week_later));
    const hours_later = (ada.time + 3 * std.time.s_per_hour) * std.time.ms_per_s;
    try expectEqualStrings("Ada Lovelace \u{00b7} 3 hours ago", byline(a, ada, hours_later));
    const west: t.Author = .{ .name = "B", .email = "b@x", .time = 1794920580, .offset = -330 };
    try expectEqualStrings("2026-11-17 07:33 -0530", date(a, west, true));
    try expectEqualStrings("1969-12-31 23:59", date(a, .{ .name = "", .email = "", .time = -5 }, false));
    try expectEqualStrings("2000-02-29 00:00", date(a, .{ .name = "", .email = "", .time = 951782400 }, false));
}

test "a time is worded by how long ago it was, counted down, and from seven days on by its date" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    // 2026-11-17 13:03 UTC, written at +0100; `now` is in milliseconds.
    const at: i64 = 1794920580;
    const now = struct {
        fn after(seconds: i64) i64 {
            return (at + seconds) * std.time.ms_per_s;
        }
    }.after;
    const ada: t.Author = .{ .name = "Ada", .email = "ada@example.com", .time = at, .offset = 60 };
    const cases = [_]struct { i64, []const u8 }{
        .{ 0, "just now" },
        .{ 59, "just now" },
        .{ 60, "1 minute ago" },
        .{ 119, "1 minute ago" },
        .{ 59 * 60, "59 minutes ago" },
        .{ 59 * 60 + 59, "59 minutes ago" },
        .{ 3600, "1 hour ago" },
        .{ 2 * 3600, "2 hours ago" },
        .{ 23 * 3600, "23 hours ago" },
        .{ 24 * 3600 - 1, "23 hours ago" },
        .{ 24 * 3600, "1 day ago" },
        .{ 2 * 24 * 3600, "2 days ago" },
        .{ 6 * 24 * 3600, "6 days ago" },
        .{ 7 * 24 * 3600 - 1, "6 days ago" },
        .{ 7 * 24 * 3600, "2026-11-17 14:03" },
        .{ 400 * 24 * 3600, "2026-11-17 14:03" },
        // A time after now, as a clock set wrong has it.
        .{ -1, "just now" },
        .{ -3 * 24 * 3600, "just now" },
    };
    for (cases) |case| try expectEqualStrings(case[1], when(a, ada, now(case[0])));
    // A millisecond under the minute is not yet one.
    try expectEqualStrings("just now", when(a, ada, now(60) - 1));
    try std.testing.expectEqual(Age{ .minutes = 1 }, Age.of(at, now(60)));
    // Times far apart don't overflow.
    try std.testing.expectEqual(Age.dated, Age.of(std.math.minInt(i64), std.math.maxInt(i64)));
    try std.testing.expectEqual(Age.justNow, Age.of(std.math.maxInt(i64), std.math.minInt(i64)));

    try expectEqualStrings("Never fetched", lastFetched(a, null, now(0), 0));
    try expectEqualStrings("Last fetched just now", lastFetched(a, at, now(30), 3600));
    try expectEqualStrings("Last fetched 1 hour ago", lastFetched(a, at, now(3600), 3600));
    // From seven days on, the date in the person's zone, whatever the zone of the fetch.
    try expectEqualStrings("Last fetched 2026-11-17 13:03", lastFetched(a, at, now(7 * 24 * 3600), 0));
    try expectEqualStrings("Last fetched 2026-11-17 14:03", lastFetched(a, at, now(7 * 24 * 3600), 3600));
    try expectEqualStrings("Last commit 3 days ago", tipCommitted(a, at, now(3 * 24 * 3600), 3600));
    try expectEqualStrings("Last commit 2026-11-17 14:03", tipCommitted(a, at, now(200 * 24 * 3600), 3600));
    try expectEqualStrings("Last fetched 2026-11-17 07:33", lastFetched(a, at, now(7 * 24 * 3600), -330 * 60));
    // An hour ahead of midnight UTC, it is the next day.
    try expectEqualStrings("Last fetched 2026-11-18 00:30", lastFetched(a, at + 37620, now(8 * 24 * 3600), 3600));
    // The far ends don't overflow.
    _ = lastFetched(a, std.math.minInt(i64), std.math.maxInt(i64), std.math.minInt(i32));
    _ = lastFetched(a, std.math.minInt(i64), std.math.maxInt(i64), std.math.maxInt(i32));
}

test "the year of a time is the year of its time zone" {
    const expectEqual = std.testing.expectEqual;
    // 2026-12-31 23:30 UTC.
    const new_year_eve: i64 = 1798759800 * std.time.ms_per_s;
    try expectEqual(2026, yearOf(new_year_eve, 0));
    // An hour ahead it is New Year already, and an hour behind still the old one.
    try expectEqual(2027, yearOf(new_year_eve, 3600));
    try expectEqual(2026, yearOf(new_year_eve, -3600));
    // 2027-01-01 00:30 UTC, and an hour behind it is New Year's Eve still.
    const new_year: i64 = new_year_eve + std.time.ms_per_hour;
    try expectEqual(2027, yearOf(new_year, 0));
    try expectEqual(2026, yearOf(new_year, -3600));
    // A millisecond before 1970 is in 1969, and the far ends don't overflow.
    try expectEqual(1969, yearOf(-1, 0));
    _ = yearOf(std.math.maxInt(i64), std.math.maxInt(i32));
    _ = yearOf(std.math.minInt(i64), std.math.minInt(i32));
}

test "the initials of an author are those of the first and the last word of the name" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const expectEqualStrings = std.testing.expectEqualStrings;
    try expectEqualStrings("AL", initials(a, "Ada Lovelace").?);
    try expectEqualStrings("AL", initials(a, " ada  augusta lovelace ").?);
    try expectEqualStrings("G", initials(a, "grace").?);
    try expectEqualStrings("\u{00e9}B", initials(a, "\u{00e9}mile Borel").?);
    try std.testing.expectEqual(null, initials(a, "  "));
}
