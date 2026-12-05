//! The executors with the askpass helper the build makes, against real git and the remotes of
//! `remotes_that_ask.zig` (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md): a command that
//! talks to a remote ends its effect with git's question while git waits; `Git.Answer` hands the
//! answer on and ends as the command ends, and `Git.GiveUp` refuses it. The effects of one call
//! are jobs of one id, as a host makes them. Nothing of git or of the helper is left once a
//! command is given up, its answer cancelled, or the executors destroyed. Not run on Windows,
//! where the helper and its socket are not built yet.

const std = @import("std");
const builtin = @import("builtin");
const Io = std.Io;
const sandbox = @import("sandbox.zig");
const Sandbox = sandbox.Sandbox;
const t = sandbox.t;
const remotes = @import("remotes_that_ask.zig");
const HttpRemote = remotes.HttpRemote;
const SshServer = remotes.SshServer;
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;

/// A sandbox whose executors ask through the helper, with the remote over HTTP serving `r.git`.
const Http = struct {
    s: *Sandbox,
    remote: HttpRemote,
    serving: Io.Future(Io.Cancelable!void),
    /// The sha of the commit of `r.git`.
    sha: []const u8,

    fn start(h: *Http) !void {
        if (builtin.os.tag == .windows) return error.SkipZigTest;
        h.s = try Sandbox.create();
        errdefer h.s.destroy();
        try h.s.askThroughHelper();
        h.remote = try HttpRemote.listen(h.s);
        errdefer h.remote.deinit(h.s.io);
        h.sha = try HttpRemote.makeRepository(h.s);
        h.serving = try h.s.io.concurrent(HttpRemote.serve, .{ &h.remote, h.s.io });
    }

    /// Stops the remote; its counts may be read after.
    fn stopServing(h: *Http) void {
        h.serving.cancel(h.s.io) catch {};
    }

    fn stop(h: *Http) void {
        h.stopServing();
        h.remote.deinit(h.s.io);
        h.s.destroy();
    }

    /// The host git names in its questions.
    fn host(h: *Http) ![]const u8 {
        return h.s.arena().print("127.0.0.1:{d}", .{h.remote.port()});
    }

    /// A clone of `r.git` into `clone` by a call that can ask, as its effect ends.
    fn clone(h: *Http) !t.RemoteEnd {
        const s = h.s;
        const request: t.CloneRequest = .{
            .source = try h.remote.url(s),
            .path = try s.path("clone"),
            .mayAsk = true,
        };
        return s.runAsked(.@"Git.Clone", s.job(.@"Git.Clone", null, request));
    }
};

/// How `Git.Answer` ended, and its job, with its copy of the request.
const Answered = struct {
    ended: anyerror!t.RemoteEnd,
    job: *sandbox.Host.TestJob(.@"Git.Answer"),
};

/// `Git.Answer` with `given`, in the call of the effect before.
fn answer(s: *Sandbox, given: t.Answer) !Answered {
    const job = s.job(.@"Git.Answer", null, given);
    return .{ .ended = s.runAsked(.@"Git.Answer", job), .job = job };
}

/// A secret of the sandbox's arena with the text `text`, which the executors may overwrite.
fn secret(s: *Sandbox, text: []const u8) !t.Answer {
    return .{ .secret = .{ .text = try s.arena().dupe(u8, text) } };
}

fn credentials(s: *Sandbox, username: []const u8, password: []const u8) !t.Answer {
    return .{ .credentials = .{ .username = username, .password = .{ .text = try s.arena().dupe(u8, password) } } };
}

/// No command waits for an answer in the executors.
fn expectNoneWaits(s: *Sandbox) !void {
    const asking = s.executors.asking.?;
    try expectEqual(0, asking.commands.items.len);
}

test "git asks for a username and a password once, and the clone ends with the answer" {
    var h: Http = undefined;
    try h.start();
    defer h.stop();
    const s = h.s;

    const asked = (try h.clone()).prompt.?.credentials;
    try expectEqualStrings(try h.host(), asked.host);
    try expectEqual(null, asked.username);
    // git's second question, for the password, is answered with the password kept.
    const answered = try answer(s, try credentials(s, "ada", "secret"));
    try expectEqual(null, (try answered.ended).prompt);
    try expectEqualStrings(h.sha, std.mem.trimEnd(u8, try s.git("clone", &.{ "rev-parse", "HEAD" }), "\n"));
    // The executors overwrote their copy of the password once git had it.
    for (answered.job.job.payload.@"Git.Answer".credentials.password.text) |c| try expectEqual(0, c);
    try expectNoneWaits(s);
    h.stopServing();
    try expectEqual(1, h.remote.refused);
}

test "a credential helper of the person's that knows the answer leaves git asking nothing" {
    var h: Http = undefined;
    try h.start();
    defer h.stop();
    const s = h.s;
    try s.writeScript("helper", remotes.knowing_helper);
    _ = try s.git("", &.{ "config", "--global", "credential.helper", try s.path("helper") });
    const repo = try s.init("work");
    _ = try s.git("work", &.{ "remote", "add", "origin", try h.remote.url(s) });

    // `call` fails where git asks.
    try s.call(.@"Git.Fetch", repo, .{ .branch = "main", .mayAsk = true });
    try expectEqualStrings(h.sha, std.mem.trimEnd(u8, try s.git("work", &.{ "rev-parse", "origin/main" }), "\n"));
    try expectNoneWaits(s);
}

test "a password the remote refuses ends the answer as Remote.Failed, with git's words" {
    var h: Http = undefined;
    try h.start();
    defer h.stop();
    const s = h.s;

    _ = (try h.clone()).prompt.?.credentials;
    const answered = try answer(s, try credentials(s, "ada", "wrong"));
    try std.testing.expectError(error.OpFailed, answered.ended);
    try expectEqual(.@"Remote.Failed", s.failure.?.name);
    try expect(std.mem.find(u8, s.failure.?.cause, "Authentication failed") != null);
    try expect(!try s.exists("clone"));
    try expectNoneWaits(s);
}

test "a command given up ends its git, and the clone leaves nothing" {
    var h: Http = undefined;
    try h.start();
    defer h.stop();
    const s = h.s;

    _ = (try h.clone()).prompt.?.credentials;
    try s.call(.@"Git.GiveUp", null, {});
    try expectNoneWaits(s);
    try expect(!try s.exists("clone"));
    // Given up again, nothing waits.
    try s.call(.@"Git.GiveUp", null, {});
    h.stopServing();
    try expectEqual(0, h.remote.served);
}

test "a sync of the issues asks as a fetch does, goes on with the answer, and ends its git given up" {
    var h: Http = undefined;
    try h.start();
    defer h.stop();
    const s = h.s;
    const repo = try s.init("work");
    _ = try s.git("work", &.{ "remote", "add", "origin", try h.remote.url(s) });
    const request: t.FetchRequest = .{ .branch = "main", .mayAsk = true };

    // The library's fetch asks; with the answer it merges what the remote has, none, and pushes
    // nothing, having none to push.
    const asked = (try s.runAsked(.@"Git.SyncIssues", s.job(.@"Git.SyncIssues", repo, request))).prompt.?;
    try expectEqualStrings(try h.host(), asked.credentials.host);
    const answered = try answer(s, try credentials(s, "ada", "secret"));
    try expectEqual(null, (try answered.ended).prompt);
    try expectNoneWaits(s);

    // Given up as it asks, its git ends, and nothing waits.
    _ = (try s.runAsked(.@"Git.SyncIssues", s.job(.@"Git.SyncIssues", repo, request))).prompt.?.credentials;
    try s.call(.@"Git.GiveUp", null, {});
    try expectNoneWaits(s);
}

test "the answers a fetch went through with serve the sync of its call, and no other command" {
    var h: Http = undefined;
    try h.start();
    defer h.stop();
    const s = h.s;
    const repo = try s.init("work");
    _ = try s.git("work", &.{ "remote", "add", "origin", try h.remote.url(s) });
    const request: t.FetchRequest = .{ .branch = "main", .mayAsk = true };

    _ = (try s.runAsked(.@"Git.Fetch", s.job(.@"Git.Fetch", repo, request))).prompt.?.credentials;
    const answered = try answer(s, try credentials(s, "ada", "secret"));
    try expectEqual(null, (try answered.ended).prompt);
    try expectEqualStrings(h.sha, std.mem.trimEnd(u8, try s.git("work", &.{ "rev-parse", "origin/main" }), "\n"));
    // The sync that follows in the call asks the same questions, and they are answered.
    const synced = try s.runAsked(.@"Git.SyncIssues", s.job(.@"Git.SyncIssues", repo, request));
    try expectEqual(null, synced.prompt);
    try expectNoneWaits(s);
    try expectEqual(null, s.executors.asking.?.carried);
    // The sync carries nothing on: the next command asks.
    _ = (try s.runAsked(.@"Git.SyncIssues", s.job(.@"Git.SyncIssues", repo, request))).prompt.?.credentials;
    try s.call(.@"Git.GiveUp", null, {});

    // A fetch given up after an answer carries nothing.
    _ = (try s.runAsked(.@"Git.Fetch", s.job(.@"Git.Fetch", repo, request))).prompt.?.credentials;
    try s.call(.@"Git.GiveUp", null, {});
    try expectEqual(null, s.executors.asking.?.carried);
    try expectNoneWaits(s);
}

test "an answer cancelled hands nothing on, and ends git as a cancel" {
    var h: Http = undefined;
    try h.start();
    defer h.stop();
    const s = h.s;

    _ = (try h.clone()).prompt.?.credentials;
    const job = s.job(.@"Git.Answer", null, try credentials(s, "ada", "secret"));
    job.cancel(try s.executor(.@"Git.Answer"));
    try std.testing.expectError(error.OpFailed, s.runAsked(.@"Git.Answer", job));
    try expectEqual(.Cancelled, s.failure.?.name);
    try expectNoneWaits(s);
    try expect(!try s.exists("clone"));
    h.stopServing();
    try expectEqual(0, h.remote.served);
}

test "the executors destroyed end the git that waits for an answer" {
    var h: Http = undefined;
    try h.start();
    defer h.stop();
    const s = h.s;

    _ = (try h.clone()).prompt.?.credentials;
    try s.restart();
    try expect(!try s.exists("clone"));
    try expectNoneWaits(s);
}

test "an answer with no command that waits fails, and git asks nothing for a call that can't ask" {
    var h: Http = undefined;
    try h.start();
    defer h.stop();
    const s = h.s;

    const answered = try answer(s, try secret(s, "secret"));
    try std.testing.expectError(error.OpFailed, answered.ended);
    try expectEqual(.@"Git.Failed", s.failure.?.name);

    // A clone of a call that can't ask, such as a task's, gets no helper: it fails as git does in no
    // terminal, and nothing waits.
    const plain: t.CloneRequest = .{ .source = try h.remote.url(s), .path = try s.path("clone") };
    const refused = try s.expectError(.@"Git.Clone", .@"Remote.Failed", null, plain);
    try expect(std.mem.find(u8, refused, "terminal prompts disabled") != null);
    try expectNoneWaits(s);

    // Without the helper the clone fails so too, though its call could ask.
    s.askpass = null;
    try s.restart();
    try expectEqual(null, s.executors.asking);
    var request = plain;
    request.mayAsk = true;
    const cause = try s.expectError(.@"Git.Clone", .@"Remote.Failed", null, request);
    try expect(std.mem.find(u8, cause, "terminal prompts disabled") != null);
}

/// Starts the helper as git would, with `number` and the socket of the executors, and returns its
/// exit code.
fn startHelper(s: *Sandbox, number: []const u8) !u8 {
    var env: std.process.Environ.Map = .init(s.gpa);
    defer env.deinit();
    try env.put("GITDESK_ASKPASS_SOCKET", s.executors.asking.?.socket_path);
    try env.put("GITDESK_ASKPASS_NUMBER", number);
    var child = try std.process.spawn(s.io, .{
        .exe = .{ .path = Io.Dir.cwd() },
        .argv = &.{ s.askpass.?, "Username for 'https://example.com': " },
        .cwd = .{ .path = s.root },
        .environ_map = &env,
        .stdin = .ignore,
        .stdout = .ignore,
        .stderr = .ignore,
    });
    return switch (try child.wait(s.io)) {
        .exited => |code| code,
        else => 255,
    };
}

test "the socket refuses a helper of no command, and one whose command asks already" {
    var h: Http = undefined;
    try h.start();
    defer h.stop();
    const s = h.s;
    const stranger = "0123456789abcdef0123456789abcdef";

    try expectEqual(1, try startHelper(s, stranger));
    _ = (try h.clone()).prompt.?.credentials;
    const number = try s.arena().dupe(u8, &s.executors.asking.?.commands.items[0].number);
    try expectEqual(1, try startHelper(s, stranger));
    try expectEqual(1, try startHelper(s, number));
    // The question the clone asked still waits, and is answered.
    const answered = try answer(s, try credentials(s, "ada", "secret"));
    try expectEqual(null, (try answered.ended).prompt);
    try expect(try s.exists("clone/a.txt"));
}

/// A sandbox whose executors ask through the helper, with an `sshd` and a repository `work` whose
/// remote is the server's `r.git`; ssh runs as the server says, by git's global config.
fn startSsh(s: *Sandbox) !struct { server: SshServer, repo: []const u8 } {
    var server = try SshServer.start(s);
    errdefer server.stop();
    try s.askThroughHelper();
    _ = try s.git("", &.{ "config", "--global", "core.sshCommand", try server.sshCommand() });
    const repo = try s.init("work");
    _ = try s.git("work", &.{ "remote", "add", "origin", server.url });
    return .{ .server = server, .repo = repo };
}

test "ssh asks whether to trust a new host, then for the passphrase, and the fetch ends with the answers" {
    const s = try Sandbox.create();
    defer s.destroy();
    var started = try startSsh(s);
    defer started.server.stop();
    const server = &started.server;

    const fetch: t.FetchRequest = .{ .branch = "main", .mayAsk = true };
    const first = try s.runAsked(.@"Git.Fetch", s.job(.@"Git.Fetch", started.repo, fetch));
    const host = first.prompt.?.host;
    // The host is the URL's, with its port.
    try expectEqualStrings(try s.arena().print("127.0.0.1:{d}", .{server.port}), host.host);
    try expectEqualStrings("ED25519", host.keyType);
    try expectEqualStrings(server.host_fingerprint, host.fingerprint);
    const trusted = try answer(s, .trust);
    try expectEqualStrings(try server.namedKey(), (try trusted.ended).prompt.?.passphrase.key);
    const unlocked = try answer(s, try secret(s, remotes.passphrase));
    try expectEqual(null, (try unlocked.ended).prompt);
    for (unlocked.job.job.payload.@"Git.Answer".secret.text) |c| try expectEqual(0, c);
    try expect(try s.exists("known_hosts"));
    try expectNoneWaits(s);
}

test "ssh asks again for a passphrase that is wrong, and a fetch given up ends" {
    const s = try Sandbox.create();
    defer s.destroy();
    var started = try startSsh(s);
    defer started.server.stop();
    const server = &started.server;
    try server.know();

    const fetch: t.FetchRequest = .{ .branch = "main", .mayAsk = true };
    const first = try s.runAsked(.@"Git.Fetch", s.job(.@"Git.Fetch", started.repo, fetch));
    try expectEqualStrings(try server.namedKey(), first.prompt.?.passphrase.key);
    const wrong = try answer(s, try secret(s, "wrong"));
    try expectEqualStrings(try server.namedKey(), (try wrong.ended).prompt.?.passphrase.key);
    try s.call(.@"Git.GiveUp", null, {});
    try expectNoneWaits(s);
}
