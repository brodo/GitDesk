//! What lets git ask the person through the executors
//! (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md). A command that talks to a remote runs
//! with `GIT_ASKPASS` and `SSH_ASKPASS` naming the askpass helper the settings name, and
//! `SSH_ASKPASS_REQUIRE=force`; the helper (`askpass/askpass.zig`) asks the executor that runs the
//! command through a socket in the temporary folder, by a number made for that command.
//!
//! Such a command runs on a task of its own, a `Command`, kept by the id of its call. The effect
//! that started it waits for it, and ends as it ends: with its result, its failure, or the question
//! the helper asks while git waits for the answer. The command lives on with git waiting, until
//! `Git.Answer` hands the answer to the helper and waits for the next end, or `Git.GiveUp` refuses
//! it: the helper exits with 1, and git ends. A command of a call that is cancelled refuses its
//! questions and kills its git where its effect is killed (`executors.stoppingOf`), and the
//! executors give up every command when they are destroyed.
//!
//! git asks for a username and then for a password, in two questions: the first ends the effect
//! with `credentials`, the answer hands git the username, and the command keeps the password for
//! git's second question of the same host, which it answers without ending an effect. A secret is
//! overwritten once the helper has it. A helper that names no command waiting, or connects while
//! its command asks nothing, is refused.
//!
//! The answers to a username, a password and a passphrase that a fetch, a pull or a push went
//! through with serve the next command of its call, the sync of the issues, which asks the same
//! remote the same questions: it answers them without ending an effect, so the person is asked
//! once for the call. They are kept from the end of the command until the next command of any call
//! begins, its call is given up, or the executors are destroyed, and overwritten then.

const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const Environ = std.process.Environ;
const uim = @import("uim");
const protocol = @import("gitdesk_askpass");
const shared = @import("shared.zig");
const M = shared.M;
const t = shared.t;
const Job = shared.Job;

/// How often a job that waits for its command looks whether it was cancelled.
const poll: Io.Timeout = .{ .duration = .{ .raw = .fromMilliseconds(50), .clock = .awake } };

/// The longest path of a socket the platform takes, with the NUL that ends it: macOS has room for
/// 104 bytes, where `Io.net.UnixAddress.max_len` says 108.
const max_socket_path = if (builtin.os.tag == .windows)
    Io.net.UnixAddress.max_len
else
    @typeInfo(@FieldType(std.posix.sockaddr.un, "path")).array.len - 1;

/// The socket of the executors, and the commands that may ask through it.
pub const Asking = struct {
    gpa: Allocator,
    io: Io,
    /// The helper, absolute; owned.
    helper: []const u8,
    /// The path of the socket; owned.
    socket_path: []const u8,
    server: Io.net.Server,
    /// The task that accepts the helpers, those that read what each asks, and the commands.
    tasks: Io.Group = .init,
    /// Guards `commands` and what a command shares with the jobs that wait for it.
    mutex: Io.Mutex = .init,
    /// Told when a command asks or ends.
    changed: Io.Condition = .init,
    commands: std.ArrayList(*Command) = .empty,
    /// The answers a command that carries them went through with, for the next command of its
    /// call. One call asks at a time: a concurrent call's commands ask nothing. Under `mutex`.
    carried: ?Carried = null,

    const Carried = struct {
        call: u64,
        answers: Answers,
    };

    /// Listens on a socket of its own in `folder`. Null where the platform has no sockets of the
    /// kind, or the socket can't be made there: git then asks nothing.
    pub fn create(gpa: Allocator, io: Io, helper: []const u8, folder: []const u8) Allocator.Error!?*Asking {
        if (!Io.net.has_unix_sockets) return null;
        // A short name: the address of a socket holds a path of some hundred bytes.
        var random: [4]u8 = undefined;
        io.random(&random);
        const name = try std.fmt.allocPrint(gpa, "gd{x}", .{random});
        defer gpa.free(name);
        var made: ?*Asking = null;
        const path = try std.fs.path.join(gpa, &.{ folder, name });
        defer if (made == null) gpa.free(path);
        // A path too long for a socket's address leaves git asking nothing.
        if (path.len > max_socket_path) return null;
        const address = Io.net.UnixAddress.init(path) catch return null;
        var server = address.listen(io, .{}) catch return null;
        errdefer server.deinit(io);
        errdefer Io.Dir.cwd().deleteFile(io, path) catch {};
        const a = try gpa.create(Asking);
        errdefer gpa.destroy(a);
        const own_helper = try gpa.dupe(u8, helper);
        errdefer gpa.free(own_helper);
        a.* = .{ .gpa = gpa, .io = io, .helper = own_helper, .socket_path = path, .server = server };
        a.tasks.concurrent(io, acceptAll, .{a}) catch {
            Io.Dir.cwd().deleteFile(io, path) catch {};
            server.deinit(io);
            gpa.free(own_helper);
            gpa.destroy(a);
            return null;
        };
        made = a;
        return a;
    }

    /// Gives up every command, ends their git and every task, and removes the socket.
    pub fn destroy(a: *Asking) void {
        const io = a.io;
        {
            a.mutex.lockUncancelable(io);
            defer a.mutex.unlock(io);
            for (a.commands.items) |command| command.stopLocked(.given_up);
            a.dropCarried();
        }
        a.tasks.cancel(io);
        a.server.deinit(io);
        Io.Dir.cwd().deleteFile(io, a.socket_path) catch {};
        for (a.commands.items) |command| command.destroy();
        a.commands.deinit(a.gpa);
        a.gpa.free(a.socket_path);
        a.gpa.free(a.helper);
        a.gpa.destroy(a);
    }

    /// A new command for the call of `job`. One of the call that still waits is given up first. It
    /// answers from what the call's command before it carried, and carries the answers it goes
    /// through with where `carries`: those of a command a sync of the issues follows.
    pub fn begin(a: *Asking, job: *Job, carries: bool) !*Command {
        a.giveUpCommand(job.id, .keep);
        const command = try Command.create(a, job, carries);
        errdefer command.destroy();
        a.mutex.lockUncancelable(a.io);
        defer a.mutex.unlock(a.io);
        try a.commands.append(a.gpa, command);
        if (a.carried) |*carried| if (carried.call == job.id) {
            command.inherited = carried.answers;
            carried.answers = .empty;
        };
        a.dropCarried();
        return command;
    }

    /// Overwrites and forgets the answers carried. Under `mutex`.
    fn dropCarried(a: *Asking) void {
        if (a.carried) |*carried| carried.answers.forget(a.gpa);
        a.carried = null;
    }

    /// Starts `function` with `args`, the work of a command, on a task of its own.
    pub fn run(a: *Asking, function: anytype, args: anytype) Io.ConcurrentError!void {
        try a.tasks.concurrent(a.io, function, args);
    }

    /// Waits for the command of `job`'s call, `command`, as the effect of `job`: its end, or the
    /// question its helper asks. A command that ended leaves. `job` cancelled, the command refuses
    /// its questions and its work is told to stop.
    pub fn wait(a: *Asking, command: *Command, job: *Job) !t.RemoteEnd {
        const io = a.io;
        a.mutex.lockUncancelable(io);
        defer a.mutex.unlock(io);
        command.current = job;
        while (true) {
            if (command.end) |end| {
                a.forget(command);
                command.current = null;
                const cancelled = command.stop == .cancelled;
                // The cause is copied into the job's arena before the command goes.
                const ended = end.of(job, cancelled);
                command.destroy();
                return ended;
            }
            if (job.isCancelled() and command.stop == .asking) command.stopLocked(.cancelled);
            if (command.stop == .asking) if (command.pending) |*pending| if (!pending.handed) {
                pending.handed = true;
                command.current = null;
                return .{ .prompt = try command.promptOf(job.arena, pending.question) };
            };
            a.changed.waitTimeout(io, &a.mutex, poll) catch |e| switch (e) {
                error.Timeout => {},
                // The host stops: the command is given up when the executors are destroyed.
                error.Canceled => {
                    command.current = null;
                    command.stopLocked(.cancelled);
                    return error.Canceled;
                },
            };
        }
    }

    /// Hands `answer` to the question the command of `job`'s call waits on, and waits for it as
    /// `wait` does. The secret of `answer` is overwritten once the helper has it.
    pub fn answer(a: *Asking, job: *Job, given: t.Answer) !t.RemoteEnd {
        defer forgetSecret(given);
        const command = found: {
            a.mutex.lockUncancelable(a.io);
            defer a.mutex.unlock(a.io);
            const command = a.of(job.id) orelse break :found null;
            // An answer cancelled before it was handed on hands nothing: the command is stopped.
            if (job.isCancelled()) {
                if (command.stop == .asking) command.stopLocked(.cancelled);
            } else if (command.end == null) if (command.pending) |pending| if (pending.handed) {
                try command.hand(given);
            };
            break :found command;
        } orelse return job.fail(.@"Git.Failed", "no command of git waits for an answer");
        return a.wait(command, job);
    }

    /// Refuses the question the command of the call `id` waits on, and any after it, and waits until
    /// its git ended. Nothing waits where the call has no command.
    pub fn giveUp(a: *Asking, id: u64) void {
        a.giveUpCommand(id, .drop);
    }

    /// `giveUp`, which leaves the answers the call carries where `carried` says `.keep`.
    fn giveUpCommand(a: *Asking, id: u64, carried: enum { keep, drop }) void {
        const io = a.io;
        a.mutex.lockUncancelable(io);
        defer a.mutex.unlock(io);
        if (carried == .drop) if (a.carried) |kept| if (kept.call == id) a.dropCarried();
        const command = a.of(id) orelse return;
        command.stopLocked(.given_up);
        while (command.end == null) a.changed.waitTimeout(io, &a.mutex, poll) catch |e| switch (e) {
            error.Timeout => {},
            // The host stops: the executors end the command when they are destroyed.
            error.Canceled => return,
        };
        a.forget(command);
        command.destroy();
    }

    /// The command of the call `id`. Under `mutex`.
    fn of(a: *Asking, id: u64) ?*Command {
        for (a.commands.items) |command| if (command.call == id) return command;
        return null;
    }

    /// The command whose helper's number is `number`. Under `mutex`.
    fn byNumber(a: *Asking, number: []const u8) ?*Command {
        for (a.commands.items) |command| if (std.mem.eql(u8, &command.number, number)) return command;
        return null;
    }

    /// Takes `command` out of those kept. Under `mutex`.
    fn forget(a: *Asking, command: *Command) void {
        for (a.commands.items, 0..) |kept, i| if (kept == command) {
            _ = a.commands.swapRemove(i);
            return;
        };
    }

    /// Accepts each helper that connects, and reads what it asks on a task of its own.
    fn acceptAll(a: *Asking) Io.Cancelable!void {
        while (true) {
            const stream = a.server.accept(a.io) catch |e| switch (e) {
                error.Canceled => return error.Canceled,
                error.ConnectionAborted => continue,
                else => return,
            };
            a.tasks.concurrent(a.io, serve, .{ a, stream }) catch stream.close(a.io);
        }
    }

    /// Reads what a helper asks, and hands it to its command; a helper no command waits for is
    /// refused.
    fn serve(a: *Asking, stream: Io.net.Stream) Io.Cancelable!void {
        const io = a.io;
        var kept = false;
        defer if (!kept) stream.close(io);
        const buffer = a.gpa.alloc(u8, protocol.max_number + protocol.max_question + 2) catch return;
        defer a.gpa.free(buffer);
        var reader = stream.reader(io, buffer);
        var number_buffer: [protocol.max_number]u8 = undefined;
        const number_read = (reader.interface.takeDelimiter('\n') catch return) orelse return;
        if (number_read.len > number_buffer.len) return;
        const number = number_buffer[0..number_read.len];
        @memcpy(number, number_read);
        const question = (reader.interface.takeDelimiter(0) catch return) orelse "";

        a.mutex.lockUncancelable(io);
        defer a.mutex.unlock(io);
        const command = a.byNumber(number) orelse return;
        if (command.end != null or command.stop != .asking or command.pending != null) return;
        // A question the call's command before it went through with.
        if (command.inherited.find(question)) |text| {
            command.given.put(a.gpa, question, text) catch {};
            reply(io, stream, text);
            return;
        }
        // git's second question, for the password of the username it was handed.
        if (command.kept) |password| if (readQuestion(question).password) |asked| {
            if (std.mem.eql(u8, asked.host, password.host)) {
                command.given.put(a.gpa, question, password.text) catch {};
                reply(io, stream, password.text);
                command.forgetPassword();
                return;
            }
        };
        command.asks(stream, question, &kept);
    }
};

/// A command that may ask, on a task of its own, and what the jobs that wait for it share with it.
pub const Command = struct {
    asking: *Asking,
    /// The id of the call it is a step of.
    call: u64,
    /// The number its helper names, made for it.
    number: [32]u8,
    /// Where its work allocates, as long as it lives.
    arena_state: std.heap.ArenaAllocator,
    /// The job its work runs on, in place of the jobs of the effects that wait for it: what the
    /// work reports goes to `current`, and it is cancelled where the command stops.
    proxy: Job,
    /// The job of the effect that waits for it now, if one does. Under `mutex`.
    current: ?*Job = null,
    /// The URL of the remote the command talks to, where the work knows it: a host's question names
    /// its host. Under `mutex`.
    url: ?[]const u8 = null,
    /// The question its helper waits on. Under `mutex`.
    pending: ?Pending = null,
    /// The password for git's second question. Under `mutex`.
    kept: ?Password = null,
    /// What the call's command before it went through with, which answers the same questions.
    /// Under `mutex`.
    inherited: Answers = .empty,
    /// The answers to a username, a password and a passphrase its git was handed. Under `mutex`.
    given: Answers = .empty,
    /// Its answers serve the next command of its call where it goes through (`Asking.begin`).
    carries: bool,
    stop: Stop = .asking,
    /// How its work ended. Under `mutex`.
    end: ?End = null,

    const Stop = enum {
        /// Its questions are asked.
        asking,
        /// Its call was cancelled: its questions are refused, and its work is told to stop.
        cancelled,
        /// It is given up: its questions are refused, and its work is told to stop.
        given_up,
    };

    const Pending = struct {
        stream: Io.net.Stream,
        /// Owned.
        question: []const u8,
        /// An effect ended with it.
        handed: bool = false,
    };

    const Password = struct {
        host: []const u8,
        text: []u8,
    };

    fn create(a: *Asking, job: *Job, carries: bool) Allocator.Error!*Command {
        const command = try a.gpa.create(Command);
        errdefer a.gpa.destroy(command);
        var random: [16]u8 = undefined;
        a.io.random(&random);
        command.* = .{
            .asking = a,
            .call = job.id,
            .number = std.fmt.bytesToHex(random, .lower),
            .arena_state = .init(a.gpa),
            .proxy = undefined,
            .carries = carries,
        };
        // The command outlives the job: what its work reads of the job is copied.
        command.proxy = .{
            .id = job.id,
            .step = job.step,
            .effect = job.effect,
            .payload = uim.typed.clone(command.arena(), job.payload),
            .subject = uim.typed.clone(command.arena(), job.subject),
            .arena = command.arena(),
            .io = a.io,
            .reporter = .{ .ptr = command, .progress = forwardProgress },
        };
        return command;
    }

    fn destroy(command: *Command) void {
        command.forgetPassword();
        command.inherited.forget(command.asking.gpa);
        command.given.forget(command.asking.gpa);
        if (command.pending) |pending| {
            pending.stream.close(command.asking.io);
            command.asking.gpa.free(pending.question);
        }
        command.arena_state.deinit();
        command.asking.gpa.destroy(command);
    }

    /// Where the work of the command allocates.
    pub fn arena(command: *Command) Allocator {
        return command.arena_state.allocator();
    }

    /// `base`, the environment of git in a repository, with the helper named and the socket and
    /// the number it asks by. Allocated in the command's arena.
    pub fn environment(command: *Command, base: *const Environ.Map) Allocator.Error!*const Environ.Map {
        const a = command.asking;
        const map = try command.arena().create(Environ.Map);
        map.* = try base.clone(command.arena());
        try map.put("GIT_ASKPASS", a.helper);
        try map.put("SSH_ASKPASS", a.helper);
        try map.put("SSH_ASKPASS_REQUIRE", "force");
        try map.put(protocol.socket_variable, a.socket_path);
        try map.put(protocol.number_variable, &command.number);
        return map;
    }

    /// The command talks to the remote at `url`.
    pub fn talksTo(command: *Command, url: []const u8) void {
        const a = command.asking;
        const copy = command.arena().dupe(u8, url) catch return;
        a.mutex.lockUncancelable(a.io);
        defer a.mutex.unlock(a.io);
        command.url = copy;
    }

    /// The work ended with `end`: the jobs that wait are told. The work touches the command no more.
    pub fn ended(command: *Command, end: End) void {
        const a = command.asking;
        a.mutex.lockUncancelable(a.io);
        defer a.mutex.unlock(a.io);
        command.end = end;
        command.refuse();
        command.forgetPassword();
        command.inherited.forget(a.gpa);
        // The answers it went through with wait for the next command of its call.
        if (end == .done and command.carries and command.stop == .asking and command.given.list.items.len != 0) {
            a.dropCarried();
            a.carried = .{ .call = command.call, .answers = command.given };
            command.given = .empty;
        } else command.given.forget(a.gpa);
        a.changed.broadcast(a.io);
    }

    /// Its questions are refused from now on, the one its helper waits on too, and its work is told
    /// to stop. Under `mutex`.
    fn stopLocked(command: *Command, how: Stop) void {
        if (command.stop == .asking or how == .given_up) command.stop = how;
        command.proxy.cancelled.store(true, .release);
        command.refuse();
        command.forgetPassword();
    }

    /// The helper that waits is refused: it exits with 1. Under `mutex`.
    fn refuse(command: *Command) void {
        const pending = command.pending orelse return;
        pending.stream.close(command.asking.io);
        command.asking.gpa.free(pending.question);
        command.pending = null;
    }

    /// The helper on `stream` waits on `question`. Under `mutex`.
    fn asks(command: *Command, stream: Io.net.Stream, question: []const u8, kept: *bool) void {
        const a = command.asking;
        const copy = a.gpa.dupe(u8, question) catch return;
        command.pending = .{ .stream = stream, .question = copy };
        kept.* = true;
        a.changed.broadcast(a.io);
    }

    /// Hands `given` to the helper that waits; a username goes to git's first question, and the
    /// password is kept for its second. Under `mutex`.
    fn hand(command: *Command, given: t.Answer) Allocator.Error!void {
        const a = command.asking;
        const pending = command.pending.?;
        const asked = readQuestion(pending.question);
        const text = switch (given) {
            .credentials => |both| if (asked.username) |host| text: {
                command.forgetPassword();
                command.kept = .{
                    .host = try command.arena().dupe(u8, host),
                    .text = try a.gpa.dupe(u8, both.password.text),
                };
                break :text both.username;
            } else both.password.text,
            .secret => |secret| secret.text,
            .trust => "yes",
        };
        // A host trusted is in ssh's known hosts after the yes, and the answer to another question,
        // such as a code, serves once.
        if (asked.username != null or asked.password != null or asked.passphrase != null)
            command.given.put(a.gpa, pending.question, text) catch {};
        reply(a.io, pending.stream, text);
        pending.stream.close(a.io);
        a.gpa.free(pending.question);
        command.pending = null;
    }

    fn forgetPassword(command: *Command) void {
        const password = command.kept orelse return;
        std.crypto.secureZero(u8, password.text);
        command.asking.gpa.free(password.text);
        command.kept = null;
    }

    /// What `question` asks, as an effect ends with it. Under `mutex`.
    fn promptOf(command: *Command, arena_: Allocator, question: []const u8) Allocator.Error!t.GitPrompt {
        const read = readQuestion(question);
        const dupe = struct {
            fn of(a: Allocator, text: []const u8) Allocator.Error![]const u8 {
                return a.dupe(u8, text);
            }
        }.of;
        if (read.username) |host| return .{ .credentials = .{ .host = try dupe(arena_, host) } };
        if (read.password) |asked| return .{ .credentials = .{
            .host = try dupe(arena_, asked.host),
            .username = if (asked.username) |name| try dupe(arena_, name) else null,
        } };
        if (read.passphrase) |key| return .{ .passphrase = .{ .key = try dupe(arena_, key) } };
        if (read.host) |host| return .{ .host = .{
            .host = try dupe(arena_, if (command.url) |url| hostOf(url) orelse host.named else host.named),
            .keyType = try dupe(arena_, host.key_type),
            .fingerprint = try dupe(arena_, host.fingerprint),
        } };
        return .{ .other = .{ .text = try dupe(arena_, question) } };
    }

    /// Tells the job of the effect that waits of the progress of the work, as its own.
    fn forwardProgress(ptr: ?*anyopaque, _: *Job, data: M.Progress) void {
        const command: *Command = @ptrCast(@alignCast(ptr.?));
        const progress: t.Progress = switch (data) {
            inline else => |p| if (@TypeOf(p) == t.Progress) p else return,
        };
        const a = command.asking;
        a.mutex.lockUncancelable(a.io);
        defer a.mutex.unlock(a.io);
        const job = command.current orelse return;
        switch (job.effect) {
            inline else => |effect| if (M.ProgressOf(effect) == t.Progress) {
                job.progress(@unionInit(M.Progress, @tagName(effect), progress));
            },
        }
    }
};

/// Answers to a username, a password and a passphrase, by the question each answered; each text a
/// secret, overwritten when it goes.
const Answers = struct {
    list: std.ArrayList(Given) = .empty,

    const empty: Answers = .{};

    const Given = struct {
        /// Owned.
        question: []u8,
        /// Owned.
        text: []u8,
    };

    fn find(answers: *const Answers, question: []const u8) ?[]const u8 {
        for (answers.list.items) |given| if (std.mem.eql(u8, given.question, question)) return given.text;
        return null;
    }

    /// Keeps `text` as the answer to `question`, in place of one kept before.
    fn put(answers: *Answers, gpa: Allocator, question: []const u8, text: []const u8) Allocator.Error!void {
        const own_text = try gpa.dupe(u8, text);
        errdefer forgetText(gpa, own_text);
        for (answers.list.items) |*given| if (std.mem.eql(u8, given.question, question)) {
            forgetText(gpa, given.text);
            given.text = own_text;
            return;
        };
        const own_question = try gpa.dupe(u8, question);
        errdefer gpa.free(own_question);
        try answers.list.append(gpa, .{ .question = own_question, .text = own_text });
    }

    fn forget(answers: *Answers, gpa: Allocator) void {
        for (answers.list.items) |given| {
            gpa.free(given.question);
            forgetText(gpa, given.text);
        }
        answers.list.deinit(gpa);
        answers.* = .empty;
    }

    fn forgetText(gpa: Allocator, text: []u8) void {
        std.crypto.secureZero(u8, text);
        gpa.free(text);
    }
};

/// How the work of a command ended.
pub const End = union(enum) {
    /// It ended with no error, as it says: in the command's arena.
    done: t.RemoteEnd,
    /// It failed with an error of the machine, and why.
    failed: struct { name: M.Error, cause: []const u8 },
    /// It failed with an error of Zig's: `error.Canceled` is a cancel, any other `Internal`.
    err: anyerror,

    /// How the effect of `job` ends with it. A command whose call was cancelled ends as a cancel.
    fn of(end: End, job: *Job, cancelled: bool) !t.RemoteEnd {
        return switch (end) {
            // Copied into the job's arena before the command goes.
            .done => |ended| uim.typed.clone(job.arena, ended),
            .failed => |failure| if (cancelled)
                error.Canceled
            else
                job.fail(failure.name, try job.arena.dupe(u8, failure.cause)),
            .err => |e| e,
        };
    }
};

/// Writes `text` to the helper on `stream` as its answer; the helper takes it once the stream is
/// closed.
fn reply(io: Io, stream: Io.net.Stream, text: []const u8) void {
    var buffer: [1024]u8 = undefined;
    defer std.crypto.secureZero(u8, &buffer);
    var writer = stream.writer(io, &buffer);
    const w = &writer.interface;
    w.writeByte(protocol.answered) catch return;
    w.writeAll(text) catch return;
    w.flush() catch return;
}

/// Overwrites the secret of `given`, the job's copy, once the helper has it.
fn forgetSecret(given: t.Answer) void {
    const text = switch (given) {
        .credentials => |both| both.password.text,
        .secret => |secret| secret.text,
        .trust => return,
    };
    std.crypto.secureZero(u8, @constCast(text));
}

/// What a question of git or ssh asks, as far as its words say.
pub const Question = struct {
    /// `Username for 'https://example.com': `: the host, with its port.
    username: ?[]const u8 = null,
    /// `Password for 'https://ada@example.com': `.
    password: ?struct { host: []const u8, username: ?[]const u8 } = null,
    /// `Enter passphrase for key '/home/ada/.ssh/id_ed25519': `: the key's path.
    passphrase: ?[]const u8 = null,
    /// ssh's four lines for a host seen for the first time.
    host: ?struct { named: []const u8, key_type: []const u8, fingerprint: []const u8 } = null,
};

/// What `question` asks; none of the fields where it is another question.
pub fn readQuestion(question: []const u8) Question {
    const text = std.mem.trimEnd(u8, question, "\r\n");
    if (quoted(text, "Username for '")) |url| {
        const host = namedHost(url) orelse return .{};
        return .{ .username = host.host };
    }
    if (quoted(text, "Password for '")) |url| {
        const host = namedHost(url) orelse return .{};
        return .{ .password = .{ .host = host.host, .username = host.username } };
    }
    if (quoted(text, "Enter passphrase for key '")) |key| return .{ .passphrase = key };
    if (std.mem.startsWith(u8, text, "The authenticity of host '")) {
        var lines = std.mem.tokenizeAny(u8, text, "\r\n");
        const first = lines.next() orelse return .{};
        const second = lines.next() orelse return .{};
        // `The authenticity of host '[127.0.0.1]:2222 ([127.0.0.1]:2222)' can't be established.`
        const start = "The authenticity of host '".len;
        const close = std.mem.findScalarPos(u8, first, start, '\'') orelse return .{};
        const named = first[start..close];
        const host = named[0 .. std.mem.find(u8, named, " (") orelse named.len];
        // `ED25519 key fingerprint is: SHA256:…`, or `… is SHA256:….` of an older ssh.
        var words = std.mem.tokenizeScalar(u8, second, ' ');
        const key_type = words.next() orelse return .{};
        var last: []const u8 = key_type;
        while (words.next()) |word| last = word;
        if (std.mem.find(u8, second, "fingerprint is") == null) return .{};
        return .{ .host = .{
            .named = host,
            .key_type = key_type,
            .fingerprint = std.mem.trimEnd(u8, last, "."),
        } };
    }
    return .{};
}

/// What is between `prefix` and the quote that ends it, where `text` starts with `prefix` and
/// ends with `': `.
fn quoted(text: []const u8, prefix: []const u8) ?[]const u8 {
    if (!std.mem.startsWith(u8, text, prefix)) return null;
    const rest = std.mem.trimEnd(u8, text[prefix.len..], " ");
    if (!std.mem.endsWith(u8, rest, "':")) return null;
    return rest[0 .. rest.len - 2];
}

/// The host and the username of a URL as git names it in a question: `https://ada@example.com`.
fn namedHost(url: []const u8) ?struct { host: []const u8, username: ?[]const u8 } {
    const scheme = std.mem.find(u8, url, "://") orelse return null;
    var rest = url[scheme + 3 ..];
    rest = rest[0 .. std.mem.findScalar(u8, rest, '/') orelse rest.len];
    const at = std.mem.findScalarLast(u8, rest, '@') orelse return .{ .host = rest, .username = null };
    return .{ .host = rest[at + 1 ..], .username = rest[0..at] };
}

/// The host of the remote at `url`, with its port where it names one: `example.com`,
/// `127.0.0.1:2222`. Null for a local path.
pub fn hostOf(url: []const u8) ?[]const u8 {
    if (std.mem.find(u8, url, "://")) |scheme| {
        if (std.mem.startsWith(u8, url, "file://")) return null;
        var rest = url[scheme + 3 ..];
        rest = rest[0 .. std.mem.findScalar(u8, rest, '/') orelse rest.len];
        if (std.mem.findScalarLast(u8, rest, '@')) |at| rest = rest[at + 1 ..];
        return if (rest.len == 0) null else rest;
    }
    // scp's `ada@example.com:r.git`: a colon before any slash.
    const colon = std.mem.findScalar(u8, url, ':') orelse return null;
    if (std.mem.findScalar(u8, url[0..colon], '/') != null) return null;
    // A drive of Windows, `C:\r`, is a path.
    if (colon == 1) return null;
    const host = url[0..colon];
    const at = std.mem.findScalarLast(u8, host, '@');
    const named = if (at) |i| host[i + 1 ..] else host;
    return if (named.len == 0) null else named;
}

test "a question of git or ssh is read by its words" {
    const expectEqualStrings = std.testing.expectEqualStrings;
    const expectEqual = std.testing.expectEqual;
    try expectEqualStrings("example.com", readQuestion("Username for 'https://example.com': ").username.?);
    try expectEqualStrings("127.0.0.1:8080", readQuestion("Username for 'http://127.0.0.1:8080': ").username.?);
    const password = readQuestion("Password for 'https://ada@example.com': ").password.?;
    try expectEqualStrings("example.com", password.host);
    try expectEqualStrings("ada", password.username.?);
    try expectEqual(null, readQuestion("Password for 'https://example.com': ").password.?.username);
    try expectEqualStrings(
        "/home/ada/.ssh/id_ed25519",
        readQuestion("Enter passphrase for key '/home/ada/.ssh/id_ed25519': ").passphrase.?,
    );
    const host = readQuestion(
        "The authenticity of host '[127.0.0.1]:2222 ([127.0.0.1]:2222)' can't be established.\n" ++
            "ED25519 key fingerprint is: SHA256:abcDEF+12/x\n" ++
            "This key is not known by any other names.\n" ++
            "Are you sure you want to continue connecting (yes/no/[fingerprint])? ",
    ).host.?;
    try expectEqualStrings("[127.0.0.1]:2222", host.named);
    try expectEqualStrings("ED25519", host.key_type);
    try expectEqualStrings("SHA256:abcDEF+12/x", host.fingerprint);
    // An older ssh ends the line with a period.
    const older = readQuestion(
        "The authenticity of host 'example.com (93.184.216.34)' can't be established.\n" ++
            "ECDSA key fingerprint is SHA256:abc.\n" ++
            "Are you sure you want to continue connecting (yes/no)? ",
    ).host.?;
    try expectEqualStrings("example.com", older.named);
    try expectEqualStrings("ECDSA", older.key_type);
    try expectEqualStrings("SHA256:abc", older.fingerprint);
    const other = readQuestion("Verification code: ");
    try expectEqual(null, other.username);
    try expectEqual(null, other.password);
    try expectEqual(null, other.passphrase);
    try expectEqual(null, other.host);
}

test "the host of a remote is read from its URL" {
    const expectEqualStrings = std.testing.expectEqualStrings;
    const expectEqual = std.testing.expectEqual;
    try expectEqualStrings("example.com", hostOf("https://example.com/ada/r.git").?);
    try expectEqualStrings("127.0.0.1:2222", hostOf("ssh://ada@127.0.0.1:2222/tmp/r.git").?);
    try expectEqualStrings("github.com", hostOf("git@github.com:ada/r.git").?);
    try expectEqualStrings("example.com", hostOf("example.com:r.git").?);
    try expectEqual(null, hostOf("/tmp/r.git"));
    try expectEqual(null, hostOf("file:///tmp/r.git"));
    try expectEqual(null, hostOf("../r.git"));
    try expectEqual(null, hostOf("C:\\r.git"));
}
