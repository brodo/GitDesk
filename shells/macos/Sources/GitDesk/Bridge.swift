// The bridge to the core: the session owns the `gd_core`; its inbox receives the core's events
// and effects on the core thread, each in an object that owns it (Values.swift), and hands them
// to the main thread; a `Core` sends the shell's messages to one window, with the revision of the
// event that window rendered last, or to the app with none
// (docs/adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).
//
// - Everything but the inbox and the log file is the main actor's. The inbox is the one place
//   where what the core hands over crosses from the core thread to the main thread.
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
    ///   `XDG_CONFIG_HOME` and `GIT_CONFIG_NOSYSTEM`, each left out if the shell has none.
    /// - The core starts at the time of the clock, in whole milliseconds, and the system's time
    ///   zone, by how many seconds it is ahead of UTC now
    ///   (docs/adr/0272-the-shell-passes-the-time-and-a-new-license-names-this-year.md).
    /// - Of `gd_ShellCan`, the shell names the chooser of a program (`chooseProgram`), its one
    ///   case.
    /// - The askpass helper is `Contents/Helpers/gitdesk-askpass` of the app's bundle, by its
    ///   absolute path, so that git asks the person in a dialog; where the file isn't there, as in
    ///   a run of the executable outside the bundle, the shell names none, git asks nothing and a
    ///   remote that asks fails (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md).
    /// - Where it makes no core, `gd_create` writes why to `why`.
    private static func create(_ environment: [String: String], _ why: inout gd_create_failure) -> OpaquePointer? {
        guard let stateDir = environment["GITDESK_STATE_DIR"] ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("GitDesk").path
        else { return nil }
        return CText.lend { text in
            func variable(_ name: String) -> (UInt8, UnsafePointer<CChar>?) { text.optional(environment[name]) }
            var git = gd_GitEnvironment()
            (git.has_searchPath, git.searchPath) = variable("PATH")
            (git.has_home, git.home) = variable("HOME")
            (git.has_user, git.user) = variable("USER")
            (git.has_tempDir, git.tempDir) = variable("TMPDIR")
            (git.has_sshAgentSocket, git.sshAgentSocket) = variable("SSH_AUTH_SOCK")
            (git.has_xdgConfigHome, git.xdgConfigHome) = variable("XDG_CONFIG_HOME")
            (git.has_noSystemConfig, git.noSystemConfig) = variable("GIT_CONFIG_NOSYSTEM")
            let (hasAskpass, askpass) = text.optional(askpassHelper())
            let can: [gd_ShellCan] = [GD_ShellCan_chooseProgram]
            return can.withUnsafeBufferPointer { can in
                var settings = gd_settings(
                    stateDir: text(stateDir), git: text(program(searchPath: environment["PATH"])),
                    gitEnvironment: git, started: Int64((Date().timeIntervalSince1970 * 1000).rounded(.down)),
                    utcOffset: Int32(TimeZone.current.secondsFromGMT()), can: can.baseAddress, can_len: can.count,
                    has_askpass: hasAskpass, askpass: askpass)
                return gd_create(&settings, &why)
            }
        }
    }

    /// The absolute path of the askpass helper in the app's bundle, or nil where it isn't there.
    private static func askpassHelper() -> String? {
        let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/gitdesk-askpass").path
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

    /// An action whose payload is a `gd_Path`.
    func send(path: String, _ send: (OpaquePointer?, UInt64, UInt64, UnsafePointer<gd_Path>?) -> UInt64) {
        guard case let (window, revision)? = shown else { return }
        CText.lend { text in
            var payload = gd_Path(path: text(path))
            _ = send(core, window, revision, &payload)
        }
    }

    /// An action whose payload is a `gd_Branch`.
    func send(branch: String, _ send: (OpaquePointer?, UInt64, UInt64, UnsafePointer<gd_Branch>?) -> UInt64) {
        guard case let (window, revision)? = shown else { return }
        CText.lend { text in
            var payload = gd_Branch(branch: text(branch))
            _ = send(core, window, revision, &payload)
        }
    }

    /// An action whose payload is a `gd_RemoteBranch`: the remote, and the name it gives the branch.
    func send(remote: String, branch: String,
              _ send: (OpaquePointer?, UInt64, UInt64, UnsafePointer<gd_RemoteBranch>?) -> UInt64) {
        guard case let (window, revision)? = shown else { return }
        CText.lend { text in
            var payload = gd_RemoteBranch(remote: text(remote), branch: text(branch))
            _ = send(core, window, revision, &payload)
        }
    }

    /// An action whose payload is a `gd_Repository`.
    func send(repository: String, _ send: (OpaquePointer?, UInt64, UInt64, UnsafePointer<gd_Repository>?) -> UInt64) {
        guard case let (window, revision)? = shown else { return }
        CText.lend { text in
            var payload = gd_Repository(repository: text(repository))
            _ = send(core, window, revision, &payload)
        }
    }

    /// An action whose payload is a `gd_Tag`.
    func send(tag: String, _ send: (OpaquePointer?, UInt64, UInt64, UnsafePointer<gd_Tag>?) -> UInt64) {
        guard case let (window, revision)? = shown else { return }
        CText.lend { text in
            var payload = gd_Tag(tag: text(tag))
            _ = send(core, window, revision, &payload)
        }
    }

    /// An action whose payload is a `gd_Worktree`: the absolute path of its folder.
    func send(worktree path: String, _ send: (OpaquePointer?, UInt64, UInt64, UnsafePointer<gd_Worktree>?) -> UInt64) {
        guard case let (window, revision)? = shown else { return }
        CText.lend { text in
            var payload = gd_Worktree(worktree: text(path))
            _ = send(core, window, revision, &payload)
        }
    }

    /// `merge.strategy.select`: the strategy the merge button of a comparison merges with.
    func selectStrategy(_ strategy: gd_MergeStrategy) {
        guard case let (window, revision)? = shown else { return }
        var payload = gd_MergeStrategyChoice(strategy: strategy)
        gd_send_merge_strategy_select(core, window, revision, &payload)
    }

    /// An action whose payload is a `gd_Commit`.
    func send(commit sha: String, _ send: (OpaquePointer?, UInt64, UInt64, UnsafePointer<gd_Commit>?) -> UInt64) {
        guard case let (window, revision)? = shown else { return }
        CText.lend { text in
            var payload = gd_Commit(sha: text(sha))
            _ = send(core, window, revision, &payload)
        }
    }

    /// `commit.drag` of the commits `shas` dropped in the list of commits: with `tag`
    /// `GD_DropTarget_commitList` right before the commit `sha`, the one of the row above, or at
    /// the newest end without one; with `GD_DropTarget_commit` onto it.
    func drag(commits shas: [String], _ tag: gd_DropTarget_tag, sha: String?) {
        guard case let (window, revision)? = shown else { return }
        CText.lend { text in
            let pointers: [UnsafePointer<CChar>?] = shas.map { text($0) }
            let named = sha.map { text($0) }
            let place = gd_MaybeSha(has_sha: sha == nil ? 0 : 1, sha: named)
            let commit = gd_Commit(sha: named)
            withUnsafePointer(to: place) { place in
                withUnsafePointer(to: commit) { commit in
                    pointers.withUnsafeBufferPointer { buffer in
                        let target = gd_DropTarget(
                            tag: tag, commitList: tag == GD_DropTarget_commitList ? place : nil,
                            commit: tag == GD_DropTarget_commit ? commit : nil, branch: nil)
                        var payload = gd_CommitDrag(
                            shas: buffer.baseAddress, shas_len: buffer.count, dropTarget: target)
                        gd_send_commit_drag(core, window, revision, &payload)
                    }
                }
            }
        }
    }

    /// `commit.drag` of the commits `shas` dropped on the row of the local branch `branch`, which
    /// picks them onto it.
    func drag(commits shas: [String], onto branch: String) {
        guard case let (window, revision)? = shown else { return }
        CText.lend { text in
            let pointers: [UnsafePointer<CChar>?] = shas.map { text($0) }
            let target = gd_Branch(branch: text(branch))
            withUnsafePointer(to: target) { target in
                pointers.withUnsafeBufferPointer { buffer in
                    let drop = gd_DropTarget(tag: GD_DropTarget_branch, commitList: nil, commit: nil, branch: target)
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

    /// `branch.switch.submit`: whether the changes stay on the branch or come along.
    func switchBranch(_ changes: gd_LeaveOrBring) {
        guard case let (window, revision)? = shown else { return }
        var payload = gd_SwitchBranchChoice(changes: changes)
        gd_send_branch_switch_submit(core, window, revision, &payload)
    }

    /// `branch.delete.submit`: whether the branch of the remote goes too, if the dialog asked.
    func deleteBranch(remote: Bool?) {
        guard case let (window, revision)? = shown else { return }
        var payload = gd_DeleteBranchChoice(has_deleteRemote: remote == nil ? 0 : 1,
                                            deleteRemote: remote == true ? 1 : 0)
        gd_send_branch_delete_submit(core, window, revision, &payload)
    }

    /// `repository.remove.submit`: whether the folder goes to the Trash.
    func removeRepository(moveToTrash: Bool) {
        guard case let (window, revision)? = shown else { return }
        var payload = gd_RemoveRepositoryChoice(has_moveToTrash: 1, moveToTrash: moveToTrash ? 1 : 0)
        gd_send_repository_remove_submit(core, window, revision, &payload)
    }

    /// `area.select`: the area of the repository open to show.
    func select(area: gd_Area) {
        guard case let (window, revision)? = shown else { return }
        var payload = gd_AreaChoice(area: area)
        gd_send_area_select(core, window, revision, &payload)
    }

    /// `help.open`, an action of the app sent from any window or none: the core names the page of
    /// the topic.
    func openHelp(_ topic: gd_HelpTopic) {
        guard case let (window, revision)? = shown else { return }
        var payload = gd_HelpOpen(topic: topic)
        gd_send_help_open(core, window, revision, &payload)
    }

    /// `settings.apply`: the field of the settings a control applies, after its edit.
    func apply(setting field: gd_SettingsField) {
        guard case let (window, revision)? = shown else { return }
        var payload = gd_SettingsApply(field: field)
        gd_send_settings_apply(core, window, revision, &payload)
    }

    /// `settings.pane.select`: the pane of the settings to show.
    func show(pane: gd_SettingsPane) {
        guard case let (window, revision)? = shown else { return }
        var payload = gd_SettingsPanePick(pane: pane)
        gd_send_settings_pane_select(core, window, revision, &payload)
    }

    /// `diffSettings.layout.set`.
    func setLayout(_ layout: gd_Layout) {
        guard case let (window, revision)? = shown else { return }
        var payload = gd_DiffLayout(layout: layout)
        gd_send_diffSettings_layout_set(core, window, revision, &payload)
    }

    /// Asks the core to cancel the call `id`, an entry of an event's `running`.
    func cancel(_ id: UInt64) {
        guard !destroyed else { return }
        gd_cancel(core, id)
    }

    /// `diff.expand`: the hunk, and the direction.
    func expand(hunk: UInt32, direction: gd_Direction) {
        guard case let (window, revision)? = shown else { return }
        var payload = gd_ExpandDiff(hunk: hunk, direction: direction)
        gd_send_diff_expand(core, window, revision, &payload)
    }

    /// `diff.text.select`: the text of the diff from `start` to before `end`, each a row of the
    /// unified rows and a byte of its text, of the lines of `side`, or of every line for nil.
    func selectText(side: gd_DiffSide?, start: gd_TextPlace, end: gd_TextPlace) {
        guard case let (window, revision)? = shown else { return }
        var payload = gd_DiffTextSelection(has_side: side == nil ? 0 : 1, side: side ?? GD_DiffSide_old,
                                           start: start, end: end)
        gd_send_diff_text_select(core, window, revision, &payload)
    }

    /// An action whose payload is a `gd_DiffTextSide`: `diff.text.selectAll` or
    /// `diff.text.contextMenu`, on `side`, or on every line for nil.
    func send(side: gd_DiffSide?,
              _ send: (OpaquePointer?, UInt64, UInt64, UnsafePointer<gd_DiffTextSide>?) -> UInt64) {
        guard case let (window, revision)? = shown else { return }
        var payload = gd_DiffTextSide(has_side: side == nil ? 0 : 1, side: side ?? GD_DiffSide_old)
        _ = send(core, window, revision, &payload)
    }

    /// An action whose payload is a `gd_LineRange`: the rows `from` to `to` of the diff of the file
    /// at `path`, the first row being 1.
    func send(lines path: String, from: Int, to: Int,
              _ send: (OpaquePointer?, UInt64, UInt64, UnsafePointer<gd_LineRange>?) -> UInt64) {
        guard case let (window, revision)? = shown else { return }
        CText.lend { text in
            var payload = gd_LineRange(path: text(path), from: UInt32(from), to: UInt32(to))
            _ = send(core, window, revision, &payload)
        }
    }

    /// `commitDiff.gutter.contextMenu`: the rows `from` to `to` of the diff of the file at `path` of
    /// the commit `sha`, as `send(lines:)` names them.
    func gutterMenu(commit sha: String, path: String, from: Int, to: Int) {
        guard case let (window, revision)? = shown else { return }
        CText.lend { text in
            var payload = gd_CommitLines(sha: text(sha), path: text(path), from: UInt32(from), to: UInt32(to))
            gd_send_commitDiff_gutter_contextMenu(core, window, revision, &payload)
        }
    }

    /// `diff.hunk.toggleInclude`: the hunk `hunk` of the diff of the file at `path`.
    func toggleInclude(hunk: UInt32, path: String) {
        guard case let (window, revision)? = shown else { return }
        CText.lend { text in
            var payload = gd_Hunk(path: text(path), hunk: hunk)
            gd_send_diff_hunk_toggleInclude(core, window, revision, &payload)
        }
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

    /// `changes.filter`: the text of the filter of the changed files, as the field holds it.
    func filter(_ value: String) {
        guard case let (window, revision)? = shown else { return }
        CText.lend { text in
            var payload = gd_ChangesFilter(filter: text(value))
            gd_send_changes_filter(core, window, revision, &payload)
        }
    }

    /// `changesFilter.toggle`: the option of the filter it turns on or off.
    func toggle(filterOption: gd_FilterOption) {
        guard case let (window, revision)? = shown else { return }
        var payload = gd_FilterOptionToggle(filterOption: filterOption)
        gd_send_changesFilter_toggle(core, window, revision, &payload)
    }

    /// `commitOptions.toggle`: the option of the next commit it turns on or off.
    func toggle(commitOption: gd_CommitOption) {
        guard case let (window, revision)? = shown else { return }
        var payload = gd_CommitOptionToggle(option: commitOption)
        gd_send_commitOptions_toggle(core, window, revision, &payload)
    }

    /// An edit of one text field of `form` with `edit`, the typed function of the field.
    func edit(_ form: gd_form_id, _ value: String,
              _ edit: (OpaquePointer?, UInt64, UInt64, UnsafePointer<CChar>?) -> UInt64) {
        guard case let (window, revision)? = shown else { return }
        edits[form.rawValue, default: 0] += 1
        CText.lend { text in _ = edit(core, window, revision, text(value)) }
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

    /// The commits `offset` to `offset + limit` of the history that is shown. Nil if the view
    /// changed since the event that was rendered. On the main thread only.
    func commitRows(offset: Int, limit: Int) -> ListRange? {
        dispatchPrecondition(condition: .onQueue(.main))
        guard case let (window, revision)? = shown else { return nil }
        return gd_slice(core, window, revision, GD_LIST_commits, UInt32(offset), UInt32(limit)).map(ListRange.init)
    }
}
