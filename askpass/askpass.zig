//! GitDesk's askpass helper: the program `GIT_ASKPASS` and `SSH_ASKPASS` name for a command of git
//! the executors run (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md). git or ssh starts it
//! with its question as its one argument and reads the answer from its output.
//!
//! It asks the executor that runs the command: it connects to the socket `GITDESK_ASKPASS_SOCKET`
//! names, sends the number `GITDESK_ASKPASS_NUMBER` holds, which the executor made for that
//! command, and the question, and waits. It writes the answer it is handed and a line end to its
//! output and exits with 0; where the executor refuses, by closing the connection with nothing
//! handed, or is gone, it exits with 1, and git or ssh gives up the question. It reads nothing
//! else of its process, keeps nothing, and overwrites the answer once it is written.
//!
//! The executors import this file as the module `gitdesk_askpass` for what the two say to each
//! other (`src/exec/askpass.zig`).

const std = @import("std");
const Io = std.Io;

/// The variable that names the socket of the executors.
pub const socket_variable = "GITDESK_ASKPASS_SOCKET";
/// The variable that holds the number the executor made for the command.
pub const number_variable = "GITDESK_ASKPASS_NUMBER";
/// The byte an answer starts with. A refusal hands nothing.
pub const answered = '=';
/// The most bytes a number may have, and a question.
pub const max_number = 64;
pub const max_question = 64 * 1024;
/// The most bytes of an answer, after `answered`.
pub const max_answer = 64 * 1024;

/// What the helper sends: the number, a line end, the question and a NUL, which no argument holds.
pub fn writeAsking(w: *Io.Writer, number: []const u8, question: []const u8) Io.Writer.Error!void {
    try w.writeAll(number);
    try w.writeByte('\n');
    try w.writeAll(question);
    try w.writeByte(0);
    try w.flush();
}

pub fn main(init: std.process.Init) u8 {
    return ask(init) catch 1;
}

fn ask(init: std.process.Init) !u8 {
    const io = init.io;
    const socket = init.environ_map.get(socket_variable) orelse return 1;
    const number = init.environ_map.get(number_variable) orelse return 1;
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const question = if (args.len > 1) args[1] else "";
    if (number.len > max_number or question.len > max_question) return 1;

    const address = try Io.net.UnixAddress.init(socket);
    const stream = try address.connect(io);
    defer stream.close(io);
    var out: [4096]u8 = undefined;
    var writer = stream.writer(io, &out);
    try writeAsking(&writer.interface, number, question);

    var in: [4096]u8 = undefined;
    defer std.crypto.secureZero(u8, &in);
    var reader = stream.reader(io, &in);
    const reply = try reader.interface.allocRemaining(init.gpa, .limited(max_answer + 1));
    defer {
        std.crypto.secureZero(u8, reply);
        init.gpa.free(reply);
    }
    if (reply.len == 0 or reply[0] != answered) return 1;
    const stdout = Io.File.stdout();
    try stdout.writeStreamingAll(io, reply[1..]);
    try stdout.writeStreamingAll(io, "\n");
    return 0;
}
