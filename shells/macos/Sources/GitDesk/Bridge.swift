// The bridge to the core: the session owns the `gd_core`; its inbox receives the core's events
// and effects on the core thread, each in an object that owns it (Values.swift), and hands them
// to the main thread; a `Core` sends the shell's messages to one window, with the revision of the
// event that window rendered last, or to the app with none
// (docs/adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).
//
// - The session and each `Core` are the main actor's, and the rest of this file is used on the
//   main thread, but for the inbox and the log file, which the core thread uses, each under a
//   lock of its own, and the `Delivery` the inbox hands over. The inbox is the one place where
//   what the core hands over crosses from the core thread to the main thread.
// - A `shown` event is a complete snapshot, so of the events that wait for the main thread
//   every `shown` but the newest is dropped, which releases it. An effect is never dropped.
// - The typed `gd_send_<action>` and `gd_edit_<Form>_<field>` only queue a message. `gd_slice`
//   waits for the core thread: it is called on the main thread, never from inside a callback.

import AppKit
import CGitDesk
import Synchronization

/// What the core hands the main thread.
enum Delivery: Sendable {
    case event(Event)
    case effect(Effect)
}

/// The file the log of a recorded session is appended to: each line the core hands over, and a
/// newline, as it is handed over, on the core thread. A session that ends without quitting, such
/// as one that crashes, leaves every line but that of the message it ended in. A file that can't
/// be made or written is reported on the standard error once, and the app runs on without it.
/// The core thread appends to it and the main thread closes it, each under its lock.
final class LogFile: Sendable {
    private let path: String
    private let handle: Mutex<FileHandle?>

    init?(path: String) {
        self.path = path
        guard FileManager.default.createFile(atPath: path, contents: nil),
            let handle = FileHandle(forWritingAtPath: path)
        else {
            LogFile.report("the log can't be written to \(path)")
            return nil
        }
        self.handle = Mutex(handle)
    }

    /// Has the core hand this file each line of its log; before `gd_start`. The core holds the
    /// file without retaining it: the session holds it for longer than the core, which `destroy`
    /// stops.
    func record(_ core: OpaquePointer) {
        gd_record(
            core,
            { context, line, length in
                guard let context, let line else { return }
                Unmanaged<LogFile>.fromOpaque(context).takeUnretainedValue().append(line, length)
            },
            Unmanaged.passUnretained(self).toOpaque()
        )
    }

    /// On the core thread: `length` bytes of a line of the log.
    private func append(_ line: UnsafePointer<CChar>, _ length: Int) {
        var data = Data(bytes: line, count: length)
        data.append(0x0A)
        handle.withLock { handle in
            do {
                try handle?.write(contentsOf: data)
            } catch {
                LogFile.report("the log can't be written to \(path): \(error)")
                handle = nil
            }
        }
    }

    /// Once the core is destroyed, and hands over no more lines.
    func close() {
        handle.withLock { handle in
            try? handle?.close()
            handle = nil
        }
    }

    private static func report(_ what: String) {
        FileHandle.standardError.write(Data("GitDesk: \(what)\n".utf8))
    }
}

/// The C copies of Swift strings for the length of one call to the core: `lend` hands its body a
/// `CText`, each string the body passes to it is copied, and every copy is freed when the body
/// returns. A pointer it hands out is valid only inside that body.
final class CText {
    private var owned: [UnsafeMutablePointer<CChar>] = []

    private init() {}

    /// Runs `body` with a `CText`, and frees each copy it made when `body` returns.
    static func lend<Result>(_ body: (CText) throws -> Result) rethrows -> Result {
        let text = CText()
        defer { text.owned.forEach { free($0) } }
        return try body(text)
    }

    /// A C copy of `value`, NUL-terminated.
    func callAsFunction(_ value: String) -> UnsafePointer<CChar> {
        let copy = strdup(value)!
        owned.append(copy)
        return UnsafePointer(copy)
    }

    /// An optional string of the header: whether there is one, and its C copy or NULL.
    func optional(_ value: String?) -> (UInt8, UnsafePointer<CChar>?) {
        guard let value else { return (0, nil) }
        return (1, self(value))
    }
}

/// A typed send of the header, for an action without a payload: the core, the window and the
/// revision. It returns the number of its message, which this shell has no use for.
typealias Send = (OpaquePointer?, UInt64, UInt64) -> UInt64

/// A typed send of the header for an action whose payload is a `Payload`: the core, the window,
/// the revision and the payload.
typealias SendWith<Payload> = (OpaquePointer?, UInt64, UInt64, UnsafePointer<Payload>?) -> UInt64

/// A payload of the header that is one string, made from its C copy.
protocol TextPayload {
    init(_ text: UnsafePointer<CChar>)
}

extension gd_Path: TextPayload { init(_ text: UnsafePointer<CChar>) { self.init(path: text) } }
extension gd_Branch: TextPayload { init(_ text: UnsafePointer<CChar>) { self.init(branch: text) } }
extension gd_Repository: TextPayload { init(_ text: UnsafePointer<CChar>) { self.init(repository: text) } }
extension gd_Tag: TextPayload { init(_ text: UnsafePointer<CChar>) { self.init(tag: text) } }
extension gd_Remote: TextPayload { init(_ text: UnsafePointer<CChar>) { self.init(remote: text) } }
/// The absolute path of the worktree's folder.
extension gd_Worktree: TextPayload { init(_ text: UnsafePointer<CChar>) { self.init(worktree: text) } }
extension gd_Commit: TextPayload { init(_ text: UnsafePointer<CChar>) { self.init(sha: text) } }
extension gd_ChangesFilter: TextPayload { init(_ text: UnsafePointer<CChar>) { self.init(filter: text) } }
extension gd_RepositoryFilter: TextPayload { init(_ text: UnsafePointer<CChar>) { self.init(filter: text) } }
extension gd_IssueChoice: TextPayload { init(_ text: UnsafePointer<CChar>) { self.init(issue: text) } }
extension gd_IssueSearch: TextPayload { init(_ text: UnsafePointer<CChar>) { self.init(search: text) } }
/// The URL the command line tool sent.
extension gd_OutsideRequest: TextPayload { init(_ text: UnsafePointer<CChar>) { self.init(url: text) } }
extension gd_HistorySearch: TextPayload { init(_ text: UnsafePointer<CChar>) { self.init(search: text) } }
extension gd_MilestoneChoice: TextPayload { init(_ text: UnsafePointer<CChar>) { self.init(milestone: text) } }

extension gd_DiffTextSide {
    /// `side`, or every line for nil.
    init(side: gd_DiffSide?) {
        self.init(has_side: side == nil ? 0 : 1, side: side ?? GD_DiffSide_old)
    }
}

extension gd_DiffTextSelection {
    /// The text of the diff from `start` to before `end`, each a row of the unified rows and a byte
    /// of its text, of the lines of `side`, or of every line for nil.
    init(side: gd_DiffSide?, start: gd_TextPlace, end: gd_TextPlace) {
        self.init(has_side: side == nil ? 0 : 1, side: side ?? GD_DiffSide_old, start: start, end: end)
    }
}

extension gd_DeleteBranchChoice {
    /// Whether the branch of the remote goes too, nil where the dialog didn't ask.
    init(deleteRemote: Bool?) {
        self.init(has_deleteRemote: deleteRemote == nil ? 0 : 1, deleteRemote: deleteRemote == true ? 1 : 0)
    }
}

extension gd_RemoveRepositoryChoice {
    /// Whether the folder goes to the Trash.
    init(moveToTrash: Bool) {
        self.init(has_moveToTrash: 1, moveToTrash: moveToTrash ? 1 : 0)
    }
}

/// What sends the messages of one window, or of the app with none: every view of a window holds
/// the `Core` of its window, and the app's items of the menu bar the one of the app.
@MainActor
final class Core {
    let session: Session
    private var core: OpaquePointer { session.pointer }
    /// The window the messages go to, and the revision of the event it rendered last; 0 and 0 for
    /// the app's, which no revision checks.
    let window: UInt64
    private var revision: UInt64 = 0
    private var rendered = false
    /// The window, and the revision of the event it rendered last: what the user sees there. Nil
    /// once the core is destroyed, which no message reaches then.
    private var shown: (window: UInt64, revision: UInt64)? {
        guard !destroyed else { return nil }
        return window == 0 || rendered ? (window, revision) : nil
    }
    /// The edits of each form sent, by the form's id. The core counts every edit it receives for
    /// a form of the window, those it refuses too.
    private var edits: [UInt32: UInt64] = [:]
    private var destroyed: Bool { session.destroyed }

    init(session: Session, window: UInt64) {
        self.session = session
        self.window = window
    }

    /// The window rendered the event of `revision`: what the user acts on.
    func rendered(revision: UInt64) {
        self.revision = revision
        rendered = true
    }
}

/// What the core thread hands the main thread: the one place where an event or an effect crosses
/// threads. The callbacks `start` passes to `gd_start` run on the core thread and post to it; it
/// keeps what they post in the order it came, under its lock, and hands it to the main thread.
/// Of the `shown` events that wait, the newest is kept.
final class Inbox: Sendable {
    private struct Waiting {
        var deliveries: [Delivery] = []
        var scheduled = false
    }

    private let waiting = Mutex(Waiting())
    /// Called on the main thread with what waited, in the order it came.
    private let deliver: @MainActor @Sendable ([Delivery]) -> Void

    init(deliver: @escaping @MainActor @Sendable ([Delivery]) -> Void) {
        self.deliver = deliver
    }

    /// Starts `core` with the callbacks, whose context is `context`, the inbox retained until
    /// `gd_destroy`.
    func start(_ core: OpaquePointer, context: UnsafeMutableRawPointer) {
        gd_start(
            core,
            { context, event in
                guard let context, let event else { return }
                Unmanaged<Inbox>.fromOpaque(context).takeUnretainedValue().post(.event(Event(event)))
            },
            { context, effect in
                guard let context, let effect else { return }
                Unmanaged<Inbox>.fromOpaque(context).takeUnretainedValue().post(.effect(Effect(effect)))
            },
            // No effect of the shell's can be cancelled or replaced, and none of the platform's calls
            // can be stopped: the shell runs each effect to its end, and hears of no stop.
            nil,
            // Every source of the machine runs in the core: the shell runs none.
            nil,
            context
        )
    }

    /// On the core thread. An event the main thread never sees is released here.
    private func post(_ delivery: Delivery) {
        let schedule = waiting.withLock { waiting in
            if case .event(let event) = delivery, event.type == GD_EVENT_SHOWN {
                waiting.deliveries.removeAll {
                    if case .event(let old) = $0 { return old.type == GD_EVENT_SHOWN } else { return false }
                }
            }
            waiting.deliveries.append(delivery)
            defer { waiting.scheduled = true }
            return !waiting.scheduled
        }
        if schedule { DispatchQueue.main.async { self.drain() } }
    }

    @MainActor
    private func drain() {
        let deliveries = waiting.withLock { waiting in
            defer { waiting = Waiting() }
            return waiting.deliveries
        }
        deliver(deliveries)
    }
}

/// The session of the core: it owns the `gd_core`, starts and destroys it, and receives on the
/// main thread what its inbox hands over.
@MainActor
final class Session {
    let pointer: OpaquePointer
    /// Called on the main thread with each event and effect.
    var receive: (Delivery) -> Void = { _ in }

    /// The file the log of the session goes to, if the session is recorded.
    private let logFile: LogFile?

    /// Nil if the core can't be created, and then `why` says why where the core says it. The core
    /// reads nothing of the process: the bridge fills its settings from the environment of the
    /// shell (`Session.create`). When `GITDESK_RECORD` names a file, the core records the session,
    /// and each line of its log is appended to the file as the core hands it over, on the core
    /// thread.
    init?(why: inout gd_create_failure) {
        let environment = ProcessInfo.processInfo.environment
        guard let core = Session.create(environment, &why) else { return nil }
        pointer = core
        logFile = environment["GITDESK_RECORD"].flatMap { $0.isEmpty ? nil : LogFile(path: $0) }
        logFile?.record(core)
    }

    /// A core, with settings filled from `environment`, the shell's:
    /// - The app's state lives in the folder `GITDESK_STATE_DIR` names, for a test or a run during
    ///   development, else in `GitDesk` in the Application Support folder of the user.
    /// - git is the first executable `git` in a folder of the shell's `PATH`, else `/usr/bin/git`.
    /// - git runs with the shell's `PATH`, `HOME`, `USER`, `TMPDIR`, `SSH_AUTH_SOCK`,
    ///   `XDG_CONFIG_HOME` and `GIT_CONFIG_NOSYSTEM`, each left out if the shell has none; `PATH`
    ///   ends with `Contents/Helpers/lfs` of the bundle where it holds Git LFS, so that git runs the
    ///   person's Git LFS where they have one, else the app's
    ///   (docs/adr/0301-git-lfs-is-shipped-with-the-app.md).
    /// - The core starts at the time of the clock, in whole milliseconds, and the system's time
    ///   zone, by how many seconds it is ahead of UTC now
    ///   (docs/adr/0272-the-shell-passes-the-time-and-a-new-license-names-this-year.md).
    /// - Of `gd_ShellCan`, the shell names the chooser of a program (`chooseProgram`), its one
    ///   case.
    /// - The askpass helper is `Contents/Helpers/gitdesk-askpass` of the app's bundle, by its
    ///   absolute path, so that git asks the person in a dialog; where the file isn't there, as in
    ///   a run of the executable outside the bundle, the shell names none, git asks nothing and a
    ///   remote that asks fails (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md).
    /// - The command line tool is `Contents/Helpers/gitdesk` of the bundle, where it is there, and
    ///   its link is `GITDESK_COMMAND_LINE_LINK`, for a test, else `/usr/local/bin/gitdesk`
    ///   (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
    /// - Where it makes no core, `gd_create` writes why to `why`.
    private static func create(_ environment: [String: String], _ why: inout gd_create_failure) -> OpaquePointer? {
        guard let stateDir = environment["GITDESK_STATE_DIR"] ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("GitDesk").path
        else { return nil }
        return CText.lend { text in
            func variable(_ name: String) -> (UInt8, UnsafePointer<CChar>?) { text.optional(environment[name]) }
            var git = gd_GitEnvironment()
            (git.has_searchPath, git.searchPath) = text.optional(searchPath(environment["PATH"]))
            (git.has_home, git.home) = variable("HOME")
            (git.has_user, git.user) = variable("USER")
            (git.has_tempDir, git.tempDir) = variable("TMPDIR")
            (git.has_sshAgentSocket, git.sshAgentSocket) = variable("SSH_AUTH_SOCK")
            (git.has_xdgConfigHome, git.xdgConfigHome) = variable("XDG_CONFIG_HOME")
            (git.has_noSystemConfig, git.noSystemConfig) = variable("GIT_CONFIG_NOSYSTEM")
            let (hasAskpass, askpass) = text.optional(askpassHelper())
            let tool = commandLineTool()
            let link = environment["GITDESK_COMMAND_LINE_LINK"] ?? "/usr/local/bin/gitdesk"
            let can: [gd_ShellCan] = [GD_ShellCan_chooseProgram]
            return can.withUnsafeBufferPointer { can in
                var settings = gd_settings(
                    stateDir: text(stateDir), git: text(program(searchPath: environment["PATH"])),
                    gitEnvironment: git, started: Int64((Date().timeIntervalSince1970 * 1000).rounded(.down)),
                    utcOffset: Int32(TimeZone.current.secondsFromGMT()), can: can.baseAddress, can_len: can.count,
                    has_askpass: hasAskpass, askpass: askpass,
                    has_commandLineTool: tool == nil ? 0 : 1,
                    commandLineTool: gd_CommandLineTool(tool: text(tool ?? ""), link: text(link)))
                return gd_create(&settings, &why)
            }
        }
    }

    /// The absolute path of the askpass helper in the app's bundle, or nil where it isn't there.
    private static func askpassHelper() -> String? {
        helper("gitdesk-askpass")
    }

    /// The absolute path of the command line tool in the app's bundle, or nil where it isn't there.
    private static func commandLineTool() -> String? {
        helper("gitdesk")
    }

    /// The search path git runs with: the shell's, and after it the folder of Git LFS in the app's
    /// bundle, where it is there.
    private static func searchPath(_ shells: String?) -> String? {
        guard let lfs = helper("lfs/git-lfs") else { return shells }
        let folder = (lfs as NSString).deletingLastPathComponent
        return ((shells.map { [$0] } ?? []) + [folder]).joined(separator: ":")
    }

    private static func helper(_ name: String) -> String? {
        let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/\(name)").path
        return FileManager.default.isExecutableFile(atPath: helper) ? helper : nil
    }

    /// The first executable `git` in an absolute folder of `searchPath`, else `/usr/bin/git`.
    private static func program(searchPath: String?) -> String {
        for folder in (searchPath ?? "").split(separator: ":") where folder.hasPrefix("/") {
            let candidate = URL(fileURLWithPath: String(folder)).appendingPathComponent("git").path
            if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
        }
        return "/usr/bin/git"
    }

    /// What the callbacks are handed: the core holds the inbox, and the inbox the session, from
    /// `start` until `destroy`.
    private var inbox: Unmanaged<Inbox>?
    private(set) var destroyed = false

    /// Begins the session.
    func start() {
        guard inbox == nil, !destroyed else { return }
        let inbox = Unmanaged.passRetained(Inbox { deliveries in self.deliver(deliveries) })
        self.inbox = inbox
        inbox.takeUnretainedValue().start(pointer, context: inbox.toOpaque())
    }

    /// Stops the core, then closes the log of a recorded session. No callback runs after it
    /// returns. Not from inside a callback.
    func destroy() {
        guard !destroyed else { return }
        destroyed = true
        gd_destroy(pointer)
        logFile?.close()
        inbox?.release()
        inbox = nil
    }

    private func deliver(_ deliveries: [Delivery]) {
        for delivery in deliveries {
            // Receiving one may destroy the core: the rest is released unseen.
            if destroyed { break }
            receive(delivery)
        }
    }
}

extension Core {
    // ---- messages ----

    /// Sends an action of the view shown with `send`, the typed function of the action.
    func send(_ send: Send) {
        guard case let (window, revision)? = shown else { return }
        _ = send(core, window, revision)
    }

    /// An action of the view shown whose payload `payload` makes, with `send`, the typed function
    /// of the action: each string the payload holds is a copy its `CText` lends, valid while the
    /// action is sent.
    func send<Payload>(_ send: SendWith<Payload>, _ payload: (CText) -> Payload) {
        guard case let (window, revision)? = shown else { return }
        CText.lend { text in
            var made = payload(text)
            _ = send(core, window, revision, &made)
        }
    }

    /// An action whose payload is `payload`, which holds no string.
    func send<Payload>(_ payload: Payload, _ send: SendWith<Payload>) {
        self.send(send) { _ in payload }
    }

    /// An action whose payload is one string, `value`: a path, the name of a branch, a sha.
    func send<Payload: TextPayload>(_ value: String, _ send: SendWith<Payload>) {
        self.send(send) { text in Payload(text(value)) }
    }

    /// `commit.drag` of the commits `shas` dropped in the list of commits: with `tag`
    /// `GD_DropTarget_commitList` right before the commit `sha`, the one of the row above, or at
    /// the newest end without one; with `GD_DropTarget_commit` onto it.
    func drag(commits shas: [String], _ tag: gd_DropTarget_tag, sha: String?) {
        drag(commits: shas) { text, send in
            let named = sha.map { text($0) }
            withUnsafePointer(to: gd_MaybeSha(has_sha: sha == nil ? 0 : 1, sha: named)) { place in
                withUnsafePointer(to: gd_Commit(sha: named)) { commit in
                    send(gd_DropTarget(tag: tag, commitList: tag == GD_DropTarget_commitList ? place : nil,
                                       commit: tag == GD_DropTarget_commit ? commit : nil, branch: nil))
                }
            }
        }
    }

    /// `commit.drag` of the commits `shas` dropped on the row of the local branch `branch`, which
    /// picks them onto it.
    func drag(commits shas: [String], onto branch: String) {
        drag(commits: shas) { text, send in
            withUnsafePointer(to: gd_Branch(branch: text(branch))) { branch in
                send(gd_DropTarget(tag: GD_DropTarget_branch, commitList: nil, commit: nil, branch: branch))
            }
        }
    }

    /// `commit.drag` of the commits `shas` to the target `target` makes, with the C copies of its
    /// `CText`, and hands to its `send`, which is valid inside it alone.
    private func drag(commits shas: [String], _ target: (CText, (gd_DropTarget) -> Void) -> Void) {
        guard case let (window, revision)? = shown else { return }
        CText.lend { text in
            let pointers: [UnsafePointer<CChar>?] = shas.map { text($0) }
            pointers.withUnsafeBufferPointer { buffer in
                target(text) { drop in
                    var payload = gd_CommitDrag(shas: buffer.baseAddress, shas_len: buffer.count, dropTarget: drop)
                    gd_send_commit_drag(core, window, revision, &payload)
                }
            }
        }
    }

    /// An action of the view shown by its id, without a payload: for the UI script, which drives
    /// an action no control of this shell sends.
    func send(action: gd_action_id) {
        guard case let (window, revision)? = shown else { return }
        gd_send(core, window, revision, action, nil)
    }

    /// Asks the core to cancel the call `id`, an entry of an event's `running`.
    func cancel(_ id: UInt64) {
        guard !destroyed else { return }
        gd_cancel(core, id)
    }

    /// `commit.select`: the shas of the selected commits, in the order of the list.
    func select(commits shas: [String]) {
        guard case let (window, revision)? = shown else { return }
        CText.lend { text in
            let pointers: [UnsafePointer<CChar>?] = shas.map { text($0) }
            pointers.withUnsafeBufferPointer { buffer in
                var payload = gd_Shas(shas: buffer.baseAddress, shas_len: buffer.count)
                gd_send_commit_select(core, window, revision, &payload)
            }
        }
    }

    /// `issue.labels`: the labels the issue selected is to have, by their places in the model's
    /// labels.
    func send(labels places: [UInt32]) {
        guard case let (window, revision)? = shown else { return }
        places.withUnsafeBufferPointer { buffer in
            var payload = gd_IssueLabels(labels: buffer.baseAddress, labels_len: buffer.count, newLabels: nil,
                                         newLabels_len: 0)
            _ = gd_send_issue_labels(core, window, revision, &payload)
        }
    }

    /// `issue.blockedBy`: the issues that are to block the issue selected, by their ids.
    func send(blockers ids: [String]) {
        guard case let (window, revision)? = shown else { return }
        CText.lend { text in
            let pointers: [UnsafePointer<CChar>?] = ids.map { text($0) }
            pointers.withUnsafeBufferPointer { buffer in
                var payload = gd_IssueBlockers(blockedBy: buffer.baseAddress, blockedBy_len: buffer.count)
                _ = gd_send_issue_blockedBy(core, window, revision, &payload)
            }
        }
    }

    /// An edit of a field of `form` that is a list of numbers, such as places in a list of the
    /// model, with `edit`.
    func edit(_ form: gd_form_id, numbers: [UInt32],
              _ edit: (OpaquePointer?, UInt64, UInt64, UnsafePointer<UInt32>?, Int) -> UInt64) {
        guard case let (window, revision)? = shown else { return }
        edits[form.rawValue, default: 0] += 1
        numbers.withUnsafeBufferPointer { _ = edit(core, window, revision, $0.baseAddress, $0.count) }
    }

    /// An edit of a field of `form` that is a list of texts, such as names or ids, with `edit`.
    func edit(_ form: gd_form_id, texts: [String],
              _ edit: (OpaquePointer?, UInt64, UInt64, UnsafePointer<UnsafePointer<CChar>?>?, Int) -> UInt64) {
        guard case let (window, revision)? = shown else { return }
        edits[form.rawValue, default: 0] += 1
        CText.lend { text in
            let pointers: [UnsafePointer<CChar>?] = texts.map { text($0) }
            pointers.withUnsafeBufferPointer { _ = edit(core, window, revision, $0.baseAddress, $0.count) }
        }
    }

    /// An edit of one text field of `form` with `edit`, the typed function of the field.
    func edit(_ form: gd_form_id, _ value: String,
              _ edit: (OpaquePointer?, UInt64, UInt64, UnsafePointer<CChar>?) -> UInt64) {
        guard case let (window, revision)? = shown else { return }
        edits[form.rawValue, default: 0] += 1
        CText.lend { text in _ = edit(core, window, revision, text(value)) }
    }

    /// An edit of a field of `form` that is a document, an issue's text, from a plain text view
    /// with `edit`: the Markdown typed as one opaque block, which the core writes as its text, or
    /// no block where nothing is typed (docs/adr/0303-an-issues-text-is-a-document-read-from-markdown.md).
    func edit(_ form: gd_form_id, document value: String,
              _ edit: (OpaquePointer?, UInt64, UInt64, UnsafePointer<gd_Document>?) -> UInt64) {
        guard case let (window, revision)? = shown else { return }
        edits[form.rawValue, default: 0] += 1
        CText.lend { text in
            var run = gd_Run(text: text(value), bold: 0, italic: 0, strike: 0, code: 0, link: text(""))
            withUnsafePointer(to: &run) { runs in
                var block = gd_Block(kind: GD_BlockKind_opaque, level: 0, listDepth: 0, quoteDepth: 0,
                                     marker: GD_ListMarker_bullet, number: 0, language: text(""), has_readFrom: 0,
                                     readFrom: 0, runs: runs, runs_len: 1)
                withUnsafePointer(to: &block) { blocks in
                    var document = gd_Document(blocks: blocks, blocks_len: value.isEmpty ? 0 : 1)
                    _ = edit(core, window, revision, &document)
                }
            }
        }
    }

    /// An edit of a field of `form` that is a document, an issue's text, from the rich text editor
    /// with `edit`: its blocks, each with the block it was read from where it has one.
    func edit(_ form: gd_form_id, blocks: [RichBlock],
              _ edit: (OpaquePointer?, UInt64, UInt64, UnsafePointer<gd_Document>?) -> UInt64) {
        guard case let (window, revision)? = shown else { return }
        edits[form.rawValue, default: 0] += 1
        CText.lend { text in
            let runs = blocks.map { block in
                let runs = UnsafeMutableBufferPointer<gd_Run>.allocate(capacity: max(block.runs.count, 1))
                _ = runs.initialize(from: block.runs.map {
                    gd_Run(text: text($0.text), bold: $0.bold ? 1 : 0, italic: $0.italic ? 1 : 0,
                           strike: $0.strike ? 1 : 0, code: $0.code ? 1 : 0, link: text($0.link))
                })
                return runs
            }
            defer { runs.forEach { $0.deallocate() } }
            let made = zip(blocks, runs).map { block, runs in
                gd_Block(kind: block.kind, level: block.level, listDepth: block.listDepth,
                         quoteDepth: block.quoteDepth, marker: block.marker, number: block.number,
                         language: text(block.language), has_readFrom: block.readFrom == nil ? 0 : 1,
                         readFrom: block.readFrom ?? 0, runs: UnsafePointer(runs.baseAddress),
                         runs_len: block.runs.count)
            }
            made.withUnsafeBufferPointer { made in
                var document = gd_Document(blocks: made.baseAddress, blocks_len: made.count)
                _ = edit(core, window, revision, &document)
            }
        }
    }

    /// An edit of a secret field of `form`, a password or a passphrase, with `edit`. The core is
    /// handed a C copy of the field's text, which is overwritten once the core has taken it: the
    /// shell keeps the secret nowhere but in the field (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md).
    func edit(_ form: gd_form_id, secret value: String,
              _ edit: (OpaquePointer?, UInt64, UInt64, UnsafePointer<gd_Secret>?) -> UInt64) {
        guard case let (window, revision)? = shown else { return }
        edits[form.rawValue, default: 0] += 1
        guard let copy = strdup(value) else { return }
        let size = strlen(copy) + 1
        defer {
            _ = memset_s(copy, size, 0, size)
            free(copy)
        }
        var secret = gd_Secret(text: copy)
        _ = edit(core, window, revision, &secret)
    }

    /// An edit of one field of `form` that is not a text, such as a flag or an enum, with `edit`.
    func edit<Value>(_ form: gd_form_id, _ value: Value, _ edit: (OpaquePointer?, UInt64, UInt64, Value) -> UInt64) {
        guard case let (window, revision)? = shown else { return }
        edits[form.rawValue, default: 0] += 1
        _ = edit(core, window, revision, value)
    }

    /// Whether `form` includes every edit sent, so its values are those to show.
    func includesEdits(_ form: gd_form) -> Bool {
        form.edits >= edits[form.form_id.rawValue, default: 0]
    }

    /// Reports that an effect is done with `resolve`, the typed function of the effect, which
    /// has no result; or that it failed with `failure`. Each names the call and the step of it
    /// the effect was handed as. An effect that ends after the core is destroyed reports nothing.
    func finish(_ effect: Effect, failure: Failure?, _ resolve: (OpaquePointer?, UInt64, UInt32) -> UInt64) {
        guard !destroyed else { return }
        guard let failure else {
            _ = resolve(core, effect.c.pointee.request_id, effect.c.pointee.step)
            return
        }
        fail(effect, failure)
    }

    /// Reports that an effect is done with `result`, through `resolve`, the typed function of the
    /// effect, which names the call and the step of it the effect was handed as. An effect that
    /// ends after the core is destroyed reports nothing.
    func finish<Result>(_ effect: Effect, result: UnsafePointer<Result>,
                        _ resolve: (OpaquePointer?, UInt64, UInt32, UnsafePointer<Result>?) -> UInt64) {
        guard !destroyed else { return }
        _ = resolve(core, effect.c.pointee.request_id, effect.c.pointee.step, result)
    }

    /// Reports that an effect failed with the error of `failure`, and what the platform said.
    func fail(_ effect: Effect, _ failure: Failure) {
        guard !destroyed else { return }
        let call = effect.c.pointee
        CText.lend { text in _ = gd_fail(core, call.request_id, call.step, failure.error, text(failure.said)) }
    }

    // ---- queries ----

    /// The rows `offset` to `offset + limit` of the diff that is shown. Nil if the view changed
    /// since the event that was rendered. On the main thread only.
    func diffRows(offset: Int, limit: Int) -> ListRange? {
        dispatchPrecondition(condition: .onQueue(.main))
        guard case let (window, revision)? = shown else { return nil }
        return gd_slice(core, window, revision, GD_LIST_diffLines, UInt32(offset), UInt32(limit)).map(ListRange.init)
    }

    /// The rows `offset` to `offset + limit` of the split layout of the diff that is shown, each a
    /// pair. Nil if the view changed since the event that was rendered. On the main thread only.
    func diffPairs(offset: Int, limit: Int) -> ListRange? {
        dispatchPrecondition(condition: .onQueue(.main))
        guard case let (window, revision)? = shown else { return nil }
        return gd_slice(core, window, revision, GD_LIST_diffPairs, UInt32(offset), UInt32(limit)).map(ListRange.init)
    }

    /// The rows `offset` to `offset + limit` of the layout Words of the diff that is shown. Nil if
    /// the view changed since the event that was rendered. On the main thread only.
    func diffWords(offset: Int, limit: Int) -> ListRange? {
        dispatchPrecondition(condition: .onQueue(.main))
        guard case let (window, revision)? = shown else { return nil }
        return gd_slice(core, window, revision, GD_LIST_diffWords, UInt32(offset), UInt32(limit)).map(ListRange.init)
    }

    /// The commits `offset` to `offset + limit` of the history that is shown. Nil if the view
    /// changed since the event that was rendered. On the main thread only.
    func commitRows(offset: Int, limit: Int) -> ListRange? {
        dispatchPrecondition(condition: .onQueue(.main))
        guard case let (window, revision)? = shown else { return nil }
        return gd_slice(core, window, revision, GD_LIST_commits, UInt32(offset), UInt32(limit)).map(ListRange.init)
    }

    /// The rows `offset` to `offset + limit` of the tree of the area Files. Nil if the view
    /// changed since the event that was rendered. On the main thread only.
    func fileTreeRows(offset: Int, limit: Int) -> ListRange? {
        dispatchPrecondition(condition: .onQueue(.main))
        guard case let (window, revision)? = shown else { return nil }
        return gd_slice(core, window, revision, GD_LIST_fileTree, UInt32(offset), UInt32(limit)).map(ListRange.init)
    }

    /// The lines `offset` to `offset + limit` of the file the area Files shows. Nil if the view
    /// changed since the event that was rendered. On the main thread only.
    func fileLineRows(offset: Int, limit: Int) -> ListRange? {
        dispatchPrecondition(condition: .onQueue(.main))
        guard case let (window, revision)? = shown else { return nil }
        return gd_slice(core, window, revision, GD_LIST_fileLines, UInt32(offset), UInt32(limit)).map(ListRange.init)
    }
}
