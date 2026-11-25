//! Remotes of a test's that ask, for the tests of what git and ssh ask
//! (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md):
//!
//! - `HttpRemote`: a remote over HTTP on a port of the loopback, a few lines that answer 401 until
//!   a request carries the password `secret` of `ada`, and then serve the files of the bare
//!   repository `r.git` of the sandbox, as git's dumb protocol reads them.
//! - `SshServer`: an `sshd` on a free port of the loopback, run as the person who runs the test,
//!   with a host key and a key of the user's with a passphrase that the test makes in the sandbox,
//!   which lets in that key alone. ssh runs with no config, no agent and no known hosts but the
//!   sandbox's, so neither touches `~/.ssh`. The command `sshd` runs for git goes through the
//!   person's login shell, as every command over ssh does, with no system or global git config.
//!   A test is skipped where there is no `sshd` or no `ssh-keygen`, or the `sshd` doesn't take the
//!   config.
//!
//! Each is started and stopped by its test. Neither runs on Windows.

const std = @import("std");
const builtin = @import("builtin");
const Io = std.Io;
const Env = std.process.Environ.Map;
const sandbox = @import("sandbox.zig");
const Sandbox = sandbox.Sandbox;
const expect = std.testing.expect;
const expectEqualStrings = std.testing.expectEqualStrings;

/// A remote over HTTP that asks for a password, serving the bare repository `r.git` of the
/// sandbox by git's dumb protocol to a request that carries it.
pub const HttpRemote = struct {
    server: Io.net.Server,
    /// The sandbox, whose `r.git` it serves.
    root: []const u8,
    /// The requests it answered with 401 and with a file; read once it stopped.
    refused: usize = 0,
    served: usize = 0,

    const authorization = "Authorization: Basic YWRhOnNlY3JldA==\r\n";

    /// Listens on a free port of the loopback, for the repository `r.git` of `s`, which
    /// `makeRepository` makes.
    pub fn listen(s: *Sandbox) !HttpRemote {
        if (builtin.os.tag == .windows) return error.SkipZigTest;
        const address: Io.net.IpAddress = .{ .ip4 = .loopback(0) };
        return .{ .server = try address.listen(s.io, .{}), .root = s.root };
    }

    pub fn deinit(r: *HttpRemote, io: Io) void {
        r.server.deinit(io);
    }

    pub fn port(r: *const HttpRemote) u16 {
        return r.server.socket.address.getPort();
    }

    /// The URL of `r.git` on it.
    pub fn url(r: *const HttpRemote, s: *Sandbox) ![]const u8 {
        return s.arena().print("http://127.0.0.1:{d}/r.git", .{r.port()});
    }

    /// Makes `r.git`, a bare repository with a commit on `main`, as the dumb protocol serves it;
    /// the sha of the commit.
    pub fn makeRepository(s: *Sandbox) ![]const u8 {
        _ = try s.init("source");
        try s.commitFile("source", "a.txt", "a\n", "Add a");
        _ = try s.git("", &.{ "clone", "--quiet", "--bare", "source", "r.git" });
        _ = try s.git("r.git", &.{"update-server-info"});
        return std.mem.trimEnd(u8, try s.git("r.git", &.{ "rev-parse", "main" }), "\n");
    }

    /// Answers each request until it is cancelled.
    pub fn serve(r: *HttpRemote, io: Io) Io.Cancelable!void {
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

    fn answer(r: *HttpRemote, io: Io, stream: Io.net.Stream) !void {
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
            return w.flush();
        }
        var file_buffer: [std.fs.max_path_bytes]u8 = undefined;
        const file = try std.fmt.bufPrint(&file_buffer, "{s}{s}", .{ r.root, path });
        var body_buffer: [1 << 16]u8 = undefined;
        const body = Io.Dir.cwd().readFile(io, file, &body_buffer) catch {
            try w.writeAll("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
            return w.flush();
        };
        r.served += 1;
        try w.print("HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Length: {d}\r\n" ++
            "Connection: close\r\n\r\n", .{body.len});
        try w.writeAll(body);
        try w.flush();
    }
};

/// The passphrase of the user's key.
pub const passphrase = "pass phrase";

/// A folder whose path is longer than the 100 characters ssh names of a key.
const key_folder = "keys/a-folder-with-a-name-long-enough-that-the-path-of-the-key-in-it-is-longer-than-ssh-shows";

/// An `sshd` of the test's, and the ssh git runs to reach it.
pub const SshServer = struct {
    s: *Sandbox,
    child: std.process.Child,
    port: u16,
    /// The key's fingerprint, as ssh prints it: `SHA256:…`.
    host_fingerprint: []const u8,
    /// The absolute path of the user's key, which has the passphrase `passphrase`.
    user_key: []const u8,
    /// The URL of the bare repository `r.git` of the sandbox over ssh.
    url: []const u8,

    /// Makes the keys and starts `sshd`, or skips the test where it can't run.
    pub fn start(s: *Sandbox) !SshServer {
        if (builtin.os.tag == .windows) return error.SkipZigTest;
        const a = s.arena();
        const search = try a.print("{s}:/usr/sbin:/usr/local/sbin", .{s.git_environment.searchPath.?});
        const sshd = try sandbox.findProgram(a, s.io, search, "sshd") orelse return error.SkipZigTest;
        const keygen = try sandbox.findProgram(a, s.io, search, "ssh-keygen") orelse return error.SkipZigTest;

        try Io.Dir.cwd().createDirPath(s.io, try s.path(key_folder));
        const host_key = try s.path("host_key");
        const user_key = try s.path(key_folder ++ "/id_ed25519");
        _ = try run(s, &.{ keygen, "-q", "-t", "ed25519", "-N", "", "-C", "host", "-f", host_key });
        _ = try run(s, &.{ keygen, "-q", "-t", "ed25519", "-N", passphrase, "-C", "user", "-f", user_key });
        try s.write("authorized_keys", try s.read(key_folder ++ "/id_ed25519.pub"));
        // `256 SHA256:… host (ED25519)`
        const listed = try run(s, &.{ keygen, "-l", "-f", try a.print("{s}.pub", .{host_key}) });
        var fields = std.mem.tokenizeScalar(u8, listed, ' ');
        _ = fields.next();
        const fingerprint = fields.next().?;

        _ = try s.git("", &.{ "init", "--quiet", "--bare", "r.git" });
        try s.write("sshd_config", try a.print(
            \\HostKey {s}
            \\AuthorizedKeysFile {s}
            \\ListenAddress 127.0.0.1
            \\PidFile none
            \\StrictModes no
            \\UsePAM no
            \\PasswordAuthentication no
            \\KbdInteractiveAuthentication no
            \\PubkeyAuthentication yes
            \\PermitUserRC no
            \\PerSourcePenalties no
            \\SetEnv GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
            \\
        , .{ host_key, try s.path("authorized_keys") }));
        const config = try s.path("sshd_config");
        if ((try runCode(s, &.{ sshd, "-t", "-f", config })) != 0) {
            std.debug.print("{s} doesn't take the config of the test: {s}\n", .{ sshd, try s.read("stderr") });
            return error.SkipZigTest;
        }

        const free = try freePort(s.io);
        var sshd_env: Env = .init(s.gpa);
        defer sshd_env.deinit();
        try sshd_env.put("PATH", s.git_environment.searchPath.?);
        const log = try Io.Dir.cwd().createFile(s.io, try s.path("sshd.log"), .{});
        defer log.close(s.io);
        // `sshd -D` outlives the process that started it. A shell holds it, and kills it once its
        // input ends: when `stop` closes it, and when the test's process ends however it ends,
        // a test that panics or a run that is killed among them.
        const port_text = try a.print("{d}", .{free});
        var child = try std.process.spawn(s.io, .{
            .exe = .{ .path = Io.Dir.cwd() },
            .argv = &.{ "/bin/sh", "-c", watchdog, "sh", sshd, "-D", "-e", "-f", config, "-p", port_text },
            .cwd = .{ .path = s.root },
            .environ_map = &sshd_env,
            .stdin = .pipe,
            .stdout = .ignore,
            .stderr = .{ .file = log },
        });
        errdefer endShell(s.io, &child);
        try awaitListening(s);
        return .{
            .s = s,
            .child = child,
            .port = free,
            .host_fingerprint = try a.dupe(u8, fingerprint),
            .user_key = user_key,
            .url = try a.print("ssh://{s}@127.0.0.1:{d}{s}", .{ try userName(s), free, try s.path("r.git") }),
        };
    }

    /// Ends `sshd`, and waits for it.
    pub fn stop(server: *SshServer) void {
        endShell(server.s.io, &server.child);
    }

    /// Runs its arguments, the command of `sshd`, until the input of the shell ends, and then
    /// kills it and waits for it.
    const watchdog = "\"$@\" & read -r _; kill $!; wait $!";

    /// Ends the input of the shell that holds `sshd`, and waits for both.
    fn endShell(io: Io, child: *std.process.Child) void {
        if (child.stdin) |input| input.close(io);
        child.stdin = null;
        _ = child.wait(io) catch {};
    }

    /// The ssh git runs, as `GIT_SSH_COMMAND` or `core.sshCommand` names it: with no config, no
    /// agent, the user's key alone and the sandbox's known hosts.
    pub fn sshCommand(server: *const SshServer) ![]const u8 {
        const s = server.s;
        return s.arena().print(
            "ssh -F /dev/null -o IdentityAgent=none -o IdentitiesOnly=yes -o IdentityFile='{s}' " ++
                "-o UserKnownHostsFile='{s}' -o GlobalKnownHostsFile=/dev/null -o UpdateHostKeys=no " ++
                "-o ControlMaster=no -o ControlPath=none -o PreferredAuthentications=publickey " ++
                "-o ConnectTimeout=10",
            .{ server.user_key, try s.path("known_hosts") },
        );
    }

    /// The environment of git as the executors make it, with `GIT_TERMINAL_PROMPT=0`, and ssh
    /// asking the script `askpass` of the sandbox. The caller owns it.
    pub fn env(server: *SshServer, askpass: []const u8) !Env {
        const s = server.s;
        var map = try s.harness_env.clone(s.gpa);
        errdefer map.deinit();
        try expectEqualStrings("0", map.get("GIT_TERMINAL_PROMPT").?);
        try expect(map.get("SSH_AUTH_SOCK") == null);
        try map.put("SSH_ASKPASS", try s.path(askpass));
        try map.put("SSH_ASKPASS_REQUIRE", "force");
        try map.put("GIT_SSH_COMMAND", try server.sshCommand());
        return map;
    }

    /// Lists the branches of the repository over ssh, with the script `askpass` answering.
    pub fn list(server: *SshServer, askpass: []const u8) !sandbox.exec.git.Output {
        var map = try server.env(askpass);
        defer map.deinit();
        return server.s.gitOutputWith("", &map, &.{ "ls-remote", server.url });
    }

    /// What ssh asks for a host seen for the first time.
    pub fn hostQuestion(server: *SshServer) ![]const u8 {
        return server.s.arena().print(
            "The authenticity of host '[127.0.0.1]:{d} ([127.0.0.1]:{d})' can't be established.\n" ++
                "ED25519 key fingerprint is: {s}\n" ++
                "This key is not known by any other names.\n" ++
                "Are you sure you want to continue connecting (yes/no/[fingerprint])? ",
            .{ server.port, server.port, server.host_fingerprint },
        );
    }

    /// The first 100 characters of the user's key's path, which is all ssh names of it.
    pub fn namedKey(server: *SshServer) ![]const u8 {
        try expect(server.user_key.len > 100);
        return server.user_key[0..100];
    }

    /// What ssh asks for the passphrase of the user's key.
    pub fn passphraseQuestion(server: *SshServer) ![]const u8 {
        return server.s.arena().print("Enter passphrase for key '{s}': ", .{try server.namedKey()});
    }

    /// Writes the host's key into the sandbox's known hosts, as after a first `yes`.
    pub fn know(server: *SshServer) !void {
        const s = server.s;
        const key = try s.read("host_key.pub");
        const end = std.mem.findScalarLast(u8, key, ' ').?;
        try s.write("known_hosts", try s.arena().print("[127.0.0.1]:{d} {s}\n", .{ server.port, key[0..end] }));
    }
};

/// A credential helper that knows the answer for every host: it writes the operation and what git
/// handed it to `helped`, and answers `get` with `ada` and `secret`.
pub const knowing_helper =
    \\d=$(dirname "$0")
    \\printf '%s\n' "$1" >> "$d/helped"
    \\cat >> "$d/helped"
    \\if [ "$1" = get ]; then printf 'username=ada\npassword=secret\n'; fi
;

/// Writes the shell script `sub` of the sandbox with `body`, as a program that runs.
pub fn writeScript(s: *Sandbox, sub: []const u8, body: []const u8) !void {
    try s.write(sub, try s.arena().print("#!/bin/sh\n{s}\n", .{body}));
    var file = try Io.Dir.cwd().openFile(s.io, try s.path(sub), .{ .mode = .read_write });
    defer file.close(s.io);
    try file.setPermissions(s.io, .executable_file);
}

/// Runs `argv` in the sandbox and returns what it printed, failing where it failed.
pub fn run(s: *Sandbox, argv: []const []const u8) ![]const u8 {
    if ((try runCode(s, argv)) != 0) {
        std.debug.print("{s} failed: {s}\n", .{ argv[0], try s.read("stderr") });
        return error.CommandFailed;
    }
    return s.read("stdout");
}

/// Runs `argv` in the sandbox with nothing but `PATH`, and returns its exit code; what it printed
/// is in the files `stdout` and `stderr` of the sandbox.
pub fn runCode(s: *Sandbox, argv: []const []const u8) !u8 {
    const cwd = Io.Dir.cwd();
    var env: Env = .init(s.gpa);
    defer env.deinit();
    try env.put("PATH", s.git_environment.searchPath.?);
    const stdout = try cwd.createFile(s.io, try s.path("stdout"), .{});
    defer stdout.close(s.io);
    const stderr = try cwd.createFile(s.io, try s.path("stderr"), .{});
    defer stderr.close(s.io);
    var child = try std.process.spawn(s.io, .{
        .exe = .{ .path = cwd },
        .argv = argv,
        .cwd = .{ .path = s.root },
        .environ_map = &env,
        .stdin = .ignore,
        .stdout = .{ .file = stdout },
        .stderr = .{ .file = stderr },
    });
    return switch (try child.wait(s.io)) {
        .exited => |code| code,
        else => 255,
    };
}

/// A port of the loopback no one listens on now.
fn freePort(io: Io) !u16 {
    const address: Io.net.IpAddress = .{ .ip4 = .loopback(0) };
    var server = try address.listen(io, .{});
    defer server.deinit(io);
    return server.socket.address.getPort();
}

/// Waits until `sshd` says it listens, some ten seconds at most.
fn awaitListening(s: *Sandbox) !void {
    var tries: usize = 0;
    while (tries < 1000) : (tries += 1) {
        const log = try s.read("sshd.log");
        if (std.mem.find(u8, log, "Server listening") != null) return;
        try s.io.sleep(.fromMilliseconds(10), .awake);
    }
    std.debug.print("sshd didn't start: {s}\n", .{try s.read("sshd.log")});
    return error.SshdNeverListened;
}

/// The name of the person who runs the test, which `sshd` lets in.
pub fn userName(s: *Sandbox) ![]const u8 {
    const id = try sandbox.findProgram(s.arena(), s.io, s.git_environment.searchPath.?, "id") orelse
        return error.SkipZigTest;
    const out = try run(s, &.{ id, "-un" });
    return std.mem.trimEnd(u8, out, "\n");
}
