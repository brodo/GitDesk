//! What git does when a remote over HTTP asks for a username and a password, against real git with
//! `GIT_TERMINAL_PROMPT=0`, as the executors run it
//! (docs/adr/proposed/git-asks-for-credentials-in-a-dialog.md):
//!
//! - git asks each credential helper first, and starts the program `GIT_ASKPASS` names only where
//!   none of them knows the answer: once for the username, with the question
//!   "Username for 'https://example.com': ", and once for the password, with
//!   "Password for 'https://ada@example.com': ". A username the URL names is not asked for.
//! - After the remote took the credentials git tells the helpers to `store` them, and after it
//!   refused them to `erase` them, with the username and the password typed.
//! - A program that exits with 1 makes git give up: it prints that it could not read the answer,
//!   and fails with 128 as it does with no program.
//!
//! `git credential fill`, `approve` and `reject` run the code a fetch runs, with no remote. A remote
//! of the test's, a few lines that answer 401 until a request carries the right password, shows the
//! same through `git ls-remote`.
//!
//! The helper and the program that answers are shell scripts the test writes into the sandbox; each
//! appends what git handed it to a file the test reads. They are not run on Windows.

const std = @import("std");
const builtin = @import("builtin");
const Io = std.Io;
const sandbox = @import("sandbox.zig");
const Sandbox = sandbox.Sandbox;
const Env = std.process.Environ.Map;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// The program `GIT_ASKPASS` names: it writes each question on a line of `asked`, and answers a
/// question for the username with `ada` and one for the password with what the file `password`
/// holds. Any other question it refuses.
const askpass_script =
    \\d=$(dirname "$0")
    \\printf '%s\n' "$1" >> "$d/asked"
    \\case "$1" in
    \\Username*) echo ada ;;
    \\Password*) cat "$d/password" ;;
    \\*) exit 1 ;;
    \\esac
;

/// A program that answers nothing: it writes the question and exits with 1.
const refusing_script =
    \\printf '%s\n' "$1" >> "$(dirname "$0")/asked"
    \\exit 1
;

/// A credential helper that knows nothing: it writes the operation and what git handed it to
/// `helped`, and answers nothing.
const forgetful_helper =
    \\d=$(dirname "$0")
    \\printf '%s\n' "$1" >> "$d/helped"
    \\cat >> "$d/helped"
;

/// A credential helper that knows the answer for every host.
const knowing_helper =
    \\d=$(dirname "$0")
    \\printf '%s\n' "$1" >> "$d/helped"
    \\cat >> "$d/helped"
    \\if [ "$1" = get ]; then printf 'username=ada\npassword=secret\n'; fi
;

fn writeScript(s: *Sandbox, sub: []const u8, body: []const u8) !void {
    try s.write(sub, try s.arena().print("#!/bin/sh\n{s}\n", .{body}));
    var file = try Io.Dir.cwd().openFile(s.io, try s.path(sub), .{ .mode = .read_write });
    defer file.close(s.io);
    try file.setPermissions(s.io, .executable_file);
}

/// The environment of git as the harness runs it, which has `GIT_TERMINAL_PROMPT=0` as the
/// executors set it, with `GIT_ASKPASS` naming the script `askpass` of the sandbox. The caller
/// owns it.
fn askingEnv(s: *Sandbox, askpass: []const u8) !std.process.Environ.Map {
    var env = try s.harness_env.clone(s.gpa);
    errdefer env.deinit();
    try expectEqualStrings("0", env.get("GIT_TERMINAL_PROMPT").?);
    try env.put("GIT_ASKPASS", try s.path(askpass));
    return env;
}

/// The lines of the file `sub`, or none where it is not there.
fn linesOf(s: *Sandbox, sub: []const u8) ![]const u8 {
    if (!try s.exists(sub)) return "";
    return s.read(sub);
}

/// Runs `git <args>` in the sandbox with `env`, `input` on its standard input, and returns what it
/// printed and its exit code. The input and the output go through files of the sandbox.
fn gitWithInput(s: *Sandbox, env: *const Env, args: []const []const u8, input: []const u8) !Output {
    try s.write("input", input);
    const cwd = Io.Dir.cwd();
    var stdin = try cwd.openFile(s.io, try s.path("input"), .{});
    defer stdin.close(s.io);
    var stdout = try cwd.createFile(s.io, try s.path("stdout"), .{});
    defer stdout.close(s.io);
    var stderr = try cwd.createFile(s.io, try s.path("stderr"), .{});
    defer stderr.close(s.io);
    const argv = try s.arena().alloc([]const u8, args.len + 1);
    argv[0] = s.git_program;
    @memcpy(argv[1..], args);
    var child = try std.process.spawn(s.io, .{
        .exe = .{ .path = cwd },
        .argv = argv,
        .cwd = .{ .path = s.root },
        .environ_map = env,
        .stdin = .{ .file = stdin },
        .stdout = .{ .file = stdout },
        .stderr = .{ .file = stderr },
    });
    const term = try child.wait(s.io);
    return .{
        .stdout = try s.read("stdout"),
        .stderr = try s.read("stderr"),
        .code = switch (term) {
            .exited => |code| code,
            else => 255,
        },
    };
}

const Output = sandbox.exec.git.Output;

/// Runs `git <args>` in the sandbox with `env`, nothing on its standard input.
fn gitIn(s: *Sandbox, env: *const Env, args: []const []const u8) !Output {
    return s.gitOutputWith("", env, args);
}

test "git asks a credential helper that knows the answer, and starts no askpass program" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    try writeScript(s, "askpass", askpass_script);
    try writeScript(s, "helper", knowing_helper);
    var env = try askingEnv(s, "askpass");
    defer env.deinit();

    const helper = try s.arena().print("credential.helper={s}", .{try s.path("helper")});
    const asking = "url=https://example.com/r.git\n\n";
    const out = try gitWithInput(s, &env, &.{ "-c", helper, "credential", "fill" }, asking);
    try expectEqual(0, out.code);
    try expectEqualStrings("protocol=https\nhost=example.com\nusername=ada\npassword=secret\n", out.stdout);
    try expectEqualStrings("", try linesOf(s, "asked"));
    try expectEqualStrings("get\nprotocol=https\nhost=example.com\n", try linesOf(s, "helped"));
}

test "with no helper that knows the answer git asks the askpass program for the username, then the password" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    try writeScript(s, "askpass", askpass_script);
    try s.write("password", "secret\n");
    try writeScript(s, "helper", forgetful_helper);
    var env = try askingEnv(s, "askpass");
    defer env.deinit();

    // A helper that knows nothing: it is asked first.
    const helper = try s.arena().print("credential.helper={s}", .{try s.path("helper")});
    var out = try gitWithInput(s, &env, &.{ "-c", helper, "credential", "fill" }, "url=https://example.com/r.git\n\n");
    try expectEqual(0, out.code);
    try expectEqualStrings("protocol=https\nhost=example.com\nusername=ada\npassword=secret\n", out.stdout);
    try expectEqualStrings("get\nprotocol=https\nhost=example.com\n", try linesOf(s, "helped"));
    try expectEqualStrings(
        "Username for 'https://example.com': \nPassword for 'https://ada@example.com': \n",
        try linesOf(s, "asked"),
    );

    // No helper at all; a username in the URL is not asked for.
    try s.remove("asked");
    out = try gitWithInput(s, &env, &.{ "credential", "fill" }, "url=https://bob@example.com/r.git\n\n");
    try expectEqual(0, out.code);
    try expectEqualStrings("protocol=https\nhost=example.com\nusername=bob\npassword=secret\n", out.stdout);
    try expectEqualStrings("Password for 'https://bob@example.com': \n", try linesOf(s, "asked"));

    // A port and a path: the question names the scheme, the host and the port, and no path.
    try s.remove("asked");
    out = try gitWithInput(s, &env, &.{ "credential", "fill" }, "url=http://127.0.0.1:8080/a/r.git\n\n");
    try expectEqual(0, out.code);
    try expectEqualStrings(
        "Username for 'http://127.0.0.1:8080': \nPassword for 'http://ada@127.0.0.1:8080': \n",
        try linesOf(s, "asked"),
    );
}

test "git tells the helpers to store credentials the remote took, and to erase those it refused" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    try writeScript(s, "helper", forgetful_helper);
    var env = try askingEnv(s, "askpass");
    defer env.deinit();
    const helper = try s.arena().print("credential.helper={s}", .{try s.path("helper")});
    const typed = "protocol=https\nhost=example.com\nusername=ada\npassword=secret\n";

    try expectEqual(0, (try gitWithInput(s, &env, &.{ "-c", helper, "credential", "approve" }, typed ++ "\n")).code);
    try expectEqualStrings("store\n" ++ typed, try linesOf(s, "helped"));
    try s.remove("helped");
    try expectEqual(0, (try gitWithInput(s, &env, &.{ "-c", helper, "credential", "reject" }, typed ++ "\n")).code);
    try expectEqualStrings("erase\n" ++ typed, try linesOf(s, "helped"));
}

test "an askpass program that exits with 1 makes git give up, as with no program" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    try writeScript(s, "refusing", refusing_script);
    var env = try askingEnv(s, "refusing");
    defer env.deinit();

    var out = try gitWithInput(s, &env, &.{ "credential", "fill" }, "url=https://example.com/r.git\n\n");
    try expectEqual(128, out.code);
    try expectEqualStrings("", out.stdout);
    try expectEqualStrings(try s.arena().print(
        "error: unable to read askpass response from '{s}'\n" ++
            "fatal: could not read Username for 'https://example.com': terminal prompts disabled\n",
        .{try s.path("refusing")},
    ), out.stderr);
    // Asked once: git gives up at the first question it has no answer to.
    try expectEqualStrings("Username for 'https://example.com': \n", try linesOf(s, "asked"));

    _ = env.swapRemove("GIT_ASKPASS");
    out = try gitWithInput(s, &env, &.{ "credential", "fill" }, "url=https://example.com/r.git\n\n");
    try expectEqual(128, out.code);
    try expectEqualStrings(
        "fatal: could not read Username for 'https://example.com': terminal prompts disabled\n",
        out.stderr,
    );
}

// ---- A remote that asks ----

/// A remote over HTTP on a port of the loopback that answers 401 to a request without the
/// password `secret` for `ada`, and serves one branch, by git's dumb protocol, to one with it.
const Remote = struct {
    server: Io.net.Server,
    /// The requests it answered with 401 and with 200; read once it stopped.
    refused: usize = 0,
    served: usize = 0,

    const authorization = "Authorization: Basic YWRhOnNlY3JldA==\r\n";
    const sha = "1111111111111111111111111111111111111111";

    fn serve(r: *Remote, io: Io) Io.Cancelable!void {
        while (true) {
            const stream = r.server.accept(io) catch |e| switch (e) {
                error.Canceled => return error.Canceled,
                else => return,
            };
            defer stream.close(io);
            // A request it can't read is left unanswered; a cancel ends the next `accept`.
            r.answer(io, stream) catch {};
        }
    }

    fn answer(r: *Remote, io: Io, stream: Io.net.Stream) !void {
        var in_buffer: [4096]u8 = undefined;
        var reader = stream.reader(io, &in_buffer);
        var out_buffer: [1024]u8 = undefined;
        var writer = stream.writer(io, &out_buffer);
        const w = &writer.interface;
        const first = try reader.interface.takeDelimiterInclusive('\n');
        const head = std.mem.endsWith(u8, std.mem.trimEnd(u8, first, "\r\n"), "/HEAD HTTP/1.1");
        var signed = false;
        while (true) {
            const line = try reader.interface.takeDelimiterInclusive('\n');
            if (std.mem.eql(u8, line, "\r\n")) break;
            if (std.mem.eql(u8, line, authorization)) signed = true;
        }
        if (!signed) {
            r.refused += 1;
            try w.writeAll("HTTP/1.1 401 Unauthorized\r\nWWW-Authenticate: Basic realm=\"r\"\r\n" ++
                "Content-Length: 0\r\nConnection: close\r\n\r\n");
        } else {
            r.served += 1;
            const body = if (head) "ref: refs/heads/main\n" else sha ++ "\trefs/heads/main\n";
            try w.print("HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: {d}\r\n" ++
                "Connection: close\r\n\r\n{s}", .{ body.len, body });
        }
        try w.flush();
    }
};

/// Lists the branches of a remote of the test's that asks for a password, with `password` in the
/// file the askpass program answers from, and returns what git printed and its exit code.
fn listAsked(s: *Sandbox, remote: *Remote, password: []const u8) !Output {
    try writeScript(s, "askpass", askpass_script);
    try writeScript(s, "helper", forgetful_helper);
    try s.write("password", password);
    var env = try askingEnv(s, "askpass");
    defer env.deinit();
    const helper = try s.arena().print("credential.helper={s}", .{try s.path("helper")});
    const url = try s.arena().print("http://127.0.0.1:{d}/r.git", .{remote.server.socket.address.getPort()});
    var serving = try s.io.concurrent(Remote.serve, .{ remote, s.io });
    defer serving.cancel(s.io) catch {};
    return gitIn(s, &env, &.{ "-c", helper, "-c", "http.lowSpeedTime=10", "ls-remote", url });
}

fn listen(s: *Sandbox) !Remote {
    const address: Io.net.IpAddress = .{ .ip4 = .loopback(0) };
    return .{ .server = try address.listen(s.io, .{}) };
}

test "against a remote that asks: the helper, then the program, then the helper told to store" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    var remote = try listen(s);
    defer remote.server.deinit(s.io);
    const port = remote.server.socket.address.getPort();

    const out = try listAsked(s, &remote, "secret\n");
    errdefer std.debug.print("{s}", .{out.stderr});
    try expectEqual(0, out.code);
    try expectEqualStrings(Remote.sha ++ "\tHEAD\n" ++ Remote.sha ++ "\trefs/heads/main\n", out.stdout);
    try expectEqual(1, remote.refused);
    try expectEqualStrings(try s.arena().print(
        "Username for 'http://127.0.0.1:{d}': \nPassword for 'http://ada@127.0.0.1:{d}': \n",
        .{ port, port },
    ), try linesOf(s, "asked"));
    // The helper is asked first, with what the remote's 401 said; after the remote took the
    // password, it is told to store it. git adds lines of its capabilities to `get`, which differ
    // between versions.
    const helped = try linesOf(s, "helped");
    try expect(std.mem.startsWith(u8, helped, "get\n"));
    try expect(std.mem.find(u8, helped, "\nwwwauth[]=Basic realm=\"r\"\nstore\n") != null);
    try expect(std.mem.endsWith(u8, helped, try s.arena().print(
        "store\nprotocol=http\nhost=127.0.0.1:{d}\nusername=ada\npassword=secret\n",
        .{port},
    )));
}

test "against a remote that asks: a password it refuses, and the helper told to erase it" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    var remote = try listen(s);
    defer remote.server.deinit(s.io);
    const port = remote.server.socket.address.getPort();

    const out = try listAsked(s, &remote, "wrong\n");
    try expectEqual(128, out.code);
    try expectEqualStrings(
        try s.arena().print("fatal: Authentication failed for 'http://127.0.0.1:{d}/r.git/'\n", .{port}),
        out.stderr,
    );
    try expectEqual(0, remote.served);
    // Asked once for each: git gives up after the remote refused what was typed.
    try expectEqualStrings(try s.arena().print(
        "Username for 'http://127.0.0.1:{d}': \nPassword for 'http://ada@127.0.0.1:{d}': \n",
        .{ port, port },
    ), try linesOf(s, "asked"));
    const helped = try linesOf(s, "helped");
    try expect(std.mem.find(u8, helped, try s.arena().print(
        "\nerase\nprotocol=http\nhost=127.0.0.1:{d}\nusername=ada\npassword=wrong\n",
        .{port},
    )) != null);
    try expect(std.mem.find(u8, helped, "store\n") == null);
}

test "against a remote that asks: a program that exits with 1, and git gives up" {
    if (builtin.os.tag == .windows) return error.SkipZigTest;
    const s = try Sandbox.create();
    defer s.destroy();
    var remote = try listen(s);
    defer remote.server.deinit(s.io);
    const port = remote.server.socket.address.getPort();
    try writeScript(s, "refusing", refusing_script);
    var env = try askingEnv(s, "refusing");
    defer env.deinit();
    const url = try s.arena().print("http://127.0.0.1:{d}/r.git", .{port});
    var serving = try s.io.concurrent(Remote.serve, .{ &remote, s.io });
    defer serving.cancel(s.io) catch {};

    const out = try gitIn(s, &env, &.{ "ls-remote", url });
    try expectEqual(128, out.code);
    try expectEqualStrings(try s.arena().print(
        "error: unable to read askpass response from '{s}'\n" ++
            "fatal: could not read Username for 'http://127.0.0.1:{d}': terminal prompts disabled\n",
        .{ try s.path("refusing"), port },
    ), out.stderr);
}
