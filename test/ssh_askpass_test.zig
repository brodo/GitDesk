//! What ssh, started by git with no terminal, asks the program `SSH_ASKPASS` names under
//! `SSH_ASKPASS_REQUIRE=force`, against an `sshd` of the test's (`remotes_that_ask.zig`)
//! (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md):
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
//! The tests are skipped where there is no `sshd` or no `ssh-keygen`, or the `sshd` doesn't take
//! the config, and on Windows.

const std = @import("std");
const Io = std.Io;
const sandbox = @import("sandbox.zig");
const Sandbox = sandbox.Sandbox;
const remotes = @import("remotes_that_ask.zig");
const Server = remotes.SshServer;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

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
        try remotes.userName(s),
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
