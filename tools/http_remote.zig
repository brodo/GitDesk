//! A remote over HTTP that asks for a password, for the tests of what git asks
//! (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md): it answers 401 to a request that
//! doesn't carry the password, and serves the files of a folder, as git's dumb protocol reads
//! them, to one that does.
//!
//! `answer` is what the tests' remote (`test/remotes_that_ask.zig`) answers each request with.
//! Run as a program, `http-remote <folder> <username> <password>` listens on a free port of the
//! loopback, writes the port and a line end to its output, and serves `<folder>` until it is
//! killed: the smoke test of the macOS shell starts it and stops it (`shells/macos/smoke.sh`).

const std = @import("std");
const Io = std.Io;

/// What a request was answered with.
pub const Answered = enum { refused, served, missing };

/// The line of a request that carries `username` and `password`, with its line end, in `buffer`.
pub fn authorization(buffer: []u8, username: []const u8, password: []const u8) ![]const u8 {
    var pair_buffer: [512]u8 = undefined;
    const pair = try std.fmt.bufPrint(&pair_buffer, "{s}:{s}", .{ username, password });
    var encoded: [1024]u8 = undefined;
    if (std.base64.standard.Encoder.calcSize(pair.len) > encoded.len) return error.NoSpaceLeft;
    const basic = std.base64.standard.Encoder.encode(&encoded, pair);
    return std.fmt.bufPrint(buffer, "Authorization: Basic {s}\r\n", .{basic});
}

/// Answers the request of `stream`: 401 unless it carries the line `signed`, else the file of
/// `root` at the request's path, or 404 where there is none.
pub fn answer(io: Io, stream: Io.net.Stream, root: []const u8, signed: []const u8) !Answered {
    var in_buffer: [4096]u8 = undefined;
    var reader = stream.reader(io, &in_buffer);
    var out_buffer: [4096]u8 = undefined;
    var writer = stream.writer(io, &out_buffer);
    const w = &writer.interface;
    // `GET /r.git/info/refs?service=git-upload-pack HTTP/1.1`
    const first = std.mem.trimEnd(u8, try reader.interface.takeDelimiterInclusive('\n'), "\r\n");
    var words = std.mem.tokenizeScalar(u8, first, ' ');
    _ = words.next();
    const target = words.next() orelse return error.Unreadable;
    var path_buffer: [1024]u8 = undefined;
    const path_only = target[0 .. std.mem.findScalar(u8, target, '?') orelse target.len];
    if (path_only.len > path_buffer.len or std.mem.find(u8, path_only, "..") != null) return error.Unreadable;
    const path = path_buffer[0..path_only.len];
    @memcpy(path, path_only);
    var carries = false;
    while (true) {
        const line = try reader.interface.takeDelimiterInclusive('\n');
        if (std.mem.eql(u8, line, "\r\n")) break;
        if (std.mem.eql(u8, line, signed)) carries = true;
    }
    if (!carries) {
        try w.writeAll("HTTP/1.1 401 Unauthorized\r\nWWW-Authenticate: Basic realm=\"r\"\r\n" ++
            "Content-Length: 0\r\nConnection: close\r\n\r\n");
        try w.flush();
        return .refused;
    }
    var file_buffer: [std.fs.max_path_bytes]u8 = undefined;
    const file = try std.fmt.bufPrint(&file_buffer, "{s}{s}", .{ root, path });
    var body_buffer: [1 << 16]u8 = undefined;
    const body = Io.Dir.cwd().readFile(io, file, &body_buffer) catch {
        try w.writeAll("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
        try w.flush();
        return .missing;
    };
    try w.print("HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Length: {d}\r\n" ++
        "Connection: close\r\n\r\n", .{body.len});
    try w.writeAll(body);
    try w.flush();
    return .served;
}

pub fn main(init: std.process.Init) !u8 {
    const io = init.io;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len != 4) {
        std.debug.print("usage: http-remote <folder> <username> <password>\n", .{});
        return 2;
    }
    var line_buffer: [1200]u8 = undefined;
    const signed = try authorization(&line_buffer, args[2], args[3]);
    const address: Io.net.IpAddress = .{ .ip4 = .loopback(0) };
    var server = try address.listen(io, .{});
    defer server.deinit(io);
    var out_buffer: [64]u8 = undefined;
    var out = Io.File.stdout().writer(io, &out_buffer);
    try out.interface.print("{d}\n", .{server.socket.address.getPort()});
    try out.interface.flush();
    while (true) {
        const stream = try server.accept(io);
        defer stream.close(io);
        // A request it can't read is left unanswered.
        _ = answer(io, stream, args[1], signed) catch {};
    }
}
