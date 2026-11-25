//! What ssh, started by git with no terminal, asks the program `SSH_ASKPASS` names under
//! `SSH_ASKPASS_REQUIRE=force`, against an `sshd` of the test's
//! (docs/adr/proposed/git-asks-for-credentials-in-a-dialog.md):
//!
//! - For a host seen for the first time it asks, in four lines, whether to go on; the second line
//!   names the key's type and its fingerprint. `yes` or the fingerprint goes on, and ssh adds the
//!   host to its known hosts. Any other end, such as a program that exits with 1, fails as
//!   "Host key verification failed.".
//! - For a key with a passphrase it asks "Enter passphrase for key '<path>': ", with no more than
//!   the first 100 characters of the path. A passphrase that is wrong is asked for again, three
//!   times in all, and then ssh fails as "Permission denied (publickey).", as it does at once
//!   where the program exits with 1.
//!
//! The `sshd` runs as the person who runs the test, on a free port of the loopback, with a host key
//! and a key of the user's that the test makes in the sandbox, and lets in that key alone. ssh runs
//! with no config, no agent and no known hosts but the sandbox's, so neither touches `~/.ssh`. The
//! command `sshd` runs for git goes through the person's login shell, as every command over ssh does,
//! with no system or global git config. The test is skipped where there is no `sshd` or no
//! `ssh-keygen`, or the `sshd` doesn't take the config, and on Windows.

const std = @import("std");
const builtin = @import("builtin");
const Io = std.Io;
const Env = std.process.Environ.Map;
const sandbox = @import("sandbox.zig");
const Sandbox = sandbox.Sandbox;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

const passphrase = "pass phrase";

/// A folder whose path is longer than the 100 characters ssh names of a key.
const key_folder = "keys/a-folder-with-a-name-long-enough-that-the-path-of-the-key-in-it-is-longer-than-ssh-shows";

/// An `sshd` of the test's, and the ssh git runs to reach it.
const Server = struct {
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
    fn start(s: *Sandbox) !Server {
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

        const port = try freePort(s.io);
        var sshd_env: Env = .init(s.gpa);
        defer sshd_env.deinit();
        try sshd_env.put("PATH", s.git_environment.searchPath.?);
        const log = try Io.Dir.cwd().createFile(s.io, try s.path("sshd.log"), .{});
        defer log.close(s.io);
        var child = try std.process.spawn(s.io, .{
            .exe = .{ .path = Io.Dir.cwd() },
            .argv = &.{ sshd, "-D", "-e", "-f", config, "-p", try a.print("{d}", .{port}) },
            .cwd = .{ .path = s.root },
            .environ_map = &sshd_env,
            .stdin = .ignore,
            .stdout = .ignore,
            .stderr = .{ .file = log },
        });
        errdefer child.kill(s.io);
        try awaitListening(s);
        return .{
            .s = s,
            .child = child,
            .port = port,
            .host_fingerprint = try a.dupe(u8, fingerprint),
            .user_key = user_key,
            .url = try a.print("ssh://{s}@127.0.0.1:{d}{s}", .{ try userName(s), port, try s.path("r.git") }),
        };
    }

    fn stop(server: *Server) void {
        server.child.kill(server.s.io);
    }

    /// The environment of git as the executors make it, with `GIT_TERMINAL_PROMPT=0`, and ssh
    /// asking the script `askpass` of the sandbox. The caller owns it.
    fn env(server: *Server, askpass: []const u8) !Env {
        const s = server.s;
        var map = try s.harness_env.clone(s.gpa);
        errdefer map.deinit();
        try expectEqualStrings("0", map.get("GIT_TERMINAL_PROMPT").?);
        try expect(map.get("SSH_AUTH_SOCK") == null);
        try map.put("SSH_ASKPASS", try s.path(askpass));
        try map.put("SSH_ASKPASS_REQUIRE", "force");
        try map.put("GIT_SSH_COMMAND", try s.arena().print(
            "ssh -F /dev/null -o IdentityAgent=none -o IdentitiesOnly=yes -o IdentityFile='{s}' " ++
                "-o UserKnownHostsFile='{s}' -o GlobalKnownHostsFile=/dev/null -o UpdateHostKeys=no " ++
                "-o ControlMaster=no -o ControlPath=none -o PreferredAuthentications=publickey " ++
                "-o ConnectTimeout=10",
            .{ server.user_key, try s.path("known_hosts") },
        ));
        return map;
    }

    /// Lists the branches of the repository over ssh, with the script `askpass` answering.
    fn list(server: *Server, askpass: []const u8) !sandbox.exec.git.Output {
        var map = try server.env(askpass);
        defer map.deinit();
        return server.s.gitOutputWith("", &map, &.{ "ls-remote", server.url });
    }

    /// What ssh asks for a host seen for the first time.
    fn hostQuestion(server: *Server) ![]const u8 {
        return server.s.arena().print(
            "The authenticity of host '[127.0.0.1]:{d} ([127.0.0.1]:{d})' can't be established.\n" ++
                "ED25519 key fingerprint is: {s}\n" ++
                "This key is not known by any other names.\n" ++
                "Are you sure you want to continue connecting (yes/no/[fingerprint])? ",
            .{ server.port, server.port, server.host_fingerprint },
        );
    }

    /// What ssh asks for the passphrase of the user's key: the first 100 characters of its path.
    fn passphraseQuestion(server: *Server) ![]const u8 {
        try expect(server.user_key.len > 100);
        return server.s.arena().print("Enter passphrase for key '{s}': ", .{server.user_key[0..100]});
    }

    /// Writes the host's key into the sandbox's known hosts, as after a first `yes`.
    fn know(server: *Server) !void {
        const s = server.s;
        const key = try s.read("host_key.pub");
        const end = std.mem.findScalarLast(u8, key, ' ').?;
        try s.write("known_hosts", try s.arena().print("[127.0.0.1]:{d} {s}\n", .{ server.port, key[0..end] }));
    }
};

/// Runs `argv` in the sandbox and returns what it printed, failing where it failed.
fn run(s: *Sandbox, argv: []const []const u8) ![]const u8 {
    if ((try runCode(s, argv)) != 0) {
        std.debug.print("{s} failed: {s}\n", .{ argv[0], try s.read("stderr") });
        return error.CommandFailed;
    }
    return s.read("stdout");
}

/// Runs `argv` in the sandbox with nothing but `PATH`, and returns its exit code; what it printed
/// is in the files `stdout` and `stderr` of the sandbox.
fn runCode(s: *Sandbox, argv: []const []const u8) !u8 {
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
fn userName(s: *Sandbox) ![]const u8 {
    const id = try sandbox.findProgram(s.arena(), s.io, s.git_environment.searchPath.?, "id") orelse
        return error.SkipZigTest;
    const out = try run(s, &.{ id, "-un" });
    return std.mem.trimEnd(u8, out, "\n");
}

/// Writes the script `name`: it writes each question to `asked`, followed by a line `--`, and
/// answers with what `answers` says for the start of the question.
fn writeAskpass(s: *Sandbox, name: []const u8, cases: []const u8) !void {
    const body = try s.arena().print(
        \\#!/bin/sh
        \\printf '%s\n--\n' "$1" >> "$(dirname "$0")/asked"
        \\case "$1" in
        \\{s}
        \\*) exit 1 ;;
        \\esac
        \\
    , .{cases});
    try s.write(name, body);
    var file = try Io.Dir.cwd().openFile(s.io, try s.path(name), .{ .mode = .read_write });
    defer file.close(s.io);
    try file.setPermissions(s.io, .executable_file);
}

fn asked(s: *Sandbox) ![]const u8 {
    if (!try s.exists("asked")) return "";
    return s.read("asked");
}

test "ssh asks the askpass program whether to trust a new host, then for the key's passphrase" {
    const s = try Sandbox.create();
    defer s.destroy();
    var server = try Server.start(s);
    defer server.stop();
    try writeAskpass(s, "askpass",
        \\The\ authenticity*) echo yes ;;
        \\Enter\ passphrase*) echo 'pass phrase' ;;
    );

    const out = try server.list("askpass");
    errdefer std.debug.print("{s}\n", .{out.stderr});
    try expectEqual(0, out.code);
    try expectEqualStrings(try s.arena().print(
        "Warning: Permanently added '[127.0.0.1]:{d}' (ED25519) to the list of known hosts.\r\n",
        .{server.port},
    ), out.stderr);
    try expectEqualStrings(
        try s.arena().print("{s}\n--\n{s}\n--\n", .{ try server.hostQuestion(), try server.passphraseQuestion() }),
        try asked(s),
    );
    const known = try s.arena().print("[127.0.0.1]:{d} ", .{server.port});
    try expect(std.mem.startsWith(u8, try s.read("known_hosts"), known));
}

test "ssh takes the fingerprint for yes, and a host refused fails the command" {
    const s = try Sandbox.create();
    defer s.destroy();
    var server = try Server.start(s);
    defer server.stop();

    // The fingerprint for yes.
    try writeAskpass(s, "by-fingerprint", try s.arena().print(
        \\The\ authenticity*) echo '{s}' ;;
        \\Enter\ passphrase*) echo 'pass phrase' ;;
    , .{server.host_fingerprint}));
    try expectEqual(0, (try server.list("by-fingerprint")).code);
    try expect(try s.exists("known_hosts"));

    // A program that exits with 1 at the question.
    try s.remove("known_hosts");
    try s.remove("asked");
    try writeAskpass(s, "refusing", "");
    const out = try server.list("refusing");
    try expectEqual(128, out.code);
    try expectEqualStrings("Host key verification failed.\r\n" ++ could_not_read, out.stderr);
    try expectEqualStrings(try s.arena().print("{s}\n--\n", .{try server.hostQuestion()}), try asked(s));
    try expect(!try s.exists("known_hosts"));
}

/// What git adds to a failure of ssh.
const could_not_read = "fatal: Could not read from remote repository.\n\n" ++
    "Please make sure you have the correct access rights\nand the repository exists.\n";

test "a wrong passphrase is asked for three times, and no answer fails the command at once" {
    const s = try Sandbox.create();
    defer s.destroy();
    var server = try Server.start(s);
    defer server.stop();
    try server.know();
    const denied = try s.arena().print("{s}@127.0.0.1: Permission denied (publickey).\r\n" ++ could_not_read, .{
        try userName(s),
    });
    const question = try s.arena().print("{s}\n--\n", .{try server.passphraseQuestion()});

    try writeAskpass(s, "wrong", "Enter\\ passphrase*) echo wrong ;;");
    var out = try server.list("wrong");
    try expectEqual(128, out.code);
    try expectEqualStrings(denied, out.stderr);
    try expectEqualStrings(try std.mem.concat(s.arena(), u8, &.{ question, question, question }), try asked(s));

    try s.remove("asked");
    try writeAskpass(s, "refusing", "");
    out = try server.list("refusing");
    try expectEqual(128, out.code);
    try expectEqualStrings(denied, out.stderr);
    try expectEqualStrings(question, try asked(s));
}
