// The bridge to the core: it owns the `gd_core`, receives its events and effects on the core
// thread, hands each to the main thread in an object that owns it (Values.swift), and sends the
// shell's messages with the revision and the view of the event that was rendered last.
//
// - A `shown` event is a complete snapshot, so of the events that wait for the main thread
//   every `shown` but the newest is dropped, which releases it. An effect is never dropped.
// - The typed `gd_send_<action>` and `gd_edit_<Form>_<field>` only queue a message. `gd_slice`
//   waits for the core thread: it is called on the main thread, never from inside a callback.

import AppKit
import CGitDesk

/// What the core hands the main thread.
enum Delivery {
    case event(Event)
    case effect(Effect)
}

/// A typed send of the header, for an action without a payload.
typealias Send = (OpaquePointer?, UInt64, gd_view_id) -> Void

final class Core {
    private let core: OpaquePointer
    private let lock = NSLock()
    /// What waits for the main thread, in the order it came.
    private var waiting: [Delivery] = []
    private var scheduled = false
    /// Called on the main thread with each event and effect.
    var receive: (Delivery) -> Void = { _ in }
    /// The revision and the view of the `shown` event handed to `receive` last: what the user sees.
    private var rendered: (revision: UInt64, view: gd_view_id)?
    /// The edits of each form sent and not refused, by the form's id. Main thread only.
    private var edits: [UInt32: UInt64] = [:]

    /// Nil if the core can't be created. The core reads nothing of the process: the bridge fills
    /// its settings from the environment of the shell (`Core.create`).
    init?() {
        guard let core = Core.create(ProcessInfo.processInfo.environment) else { return nil }
        self.core = core
    }

    /// A core, with settings filled from `environment`, the shell's:
    /// - The app's state lives in the folder `GITDESK_STATE_DIR` names, for a test or a run during
    ///   development, else in `GitDesk` in the Application Support folder of the user.
    /// - git is the first executable `git` in a folder of the shell's `PATH`, else `/usr/bin/git`.
    /// - git runs with the shell's `PATH`, `HOME`, `USER`, `TMPDIR`, `SSH_AUTH_SOCK` and
    ///   `XDG_CONFIG_HOME`, each left out if the shell has none.
    private static func create(_ environment: [String: String]) -> OpaquePointer? {
        guard let stateDir = environment["GITDESK_STATE_DIR"] ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("GitDesk").path
        else { return nil }
        var owned: [UnsafeMutablePointer<CChar>] = []
        defer { owned.forEach { free($0) } }
        func text(_ value: String) -> UnsafePointer<CChar> {
            let copy = strdup(value)!
            owned.append(copy)
            return UnsafePointer(copy)
        }
        func variable(_ name: String) -> (UInt8, UnsafePointer<CChar>?) {
            guard let value = environment[name] else { return (0, nil) }
            return (1, text(value))
        }
        var git = gd_GitEnvironment()
        (git.has_searchPath, git.searchPath) = variable("PATH")
        (git.has_home, git.home) = variable("HOME")
        (git.has_user, git.user) = variable("USER")
        (git.has_tempDir, git.tempDir) = variable("TMPDIR")
        (git.has_sshAgentSocket, git.sshAgentSocket) = variable("SSH_AUTH_SOCK")
        (git.has_xdgConfigHome, git.xdgConfigHome) = variable("XDG_CONFIG_HOME")
        var settings = gd_settings(
            stateDir: text(stateDir), git: text(program(searchPath: environment["PATH"])), gitEnvironment: git)
        return gd_create(&settings)
    }

    /// The first executable `git` in an absolute folder of `searchPath`, else `/usr/bin/git`.
    private static func program(searchPath: String?) -> String {
        for folder in (searchPath ?? "").split(separator: ":") where folder.hasPrefix("/") {
            let candidate = URL(fileURLWithPath: String(folder)).appendingPathComponent("git").path
            if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
        }
        return "/usr/bin/git"
    }

    /// What the callbacks are handed: the core holds the bridge from `start` until `destroy`.
    private var retained: Unmanaged<Core>?
    private var destroyed = false

    /// Begins the session.
    func start() {
        guard retained == nil, !destroyed else { return }
        let bridge = Unmanaged.passRetained(self)
        retained = bridge
        gd_start(
            core,
            { context, event in
                guard let context, let event else { return }
                Unmanaged<Core>.fromOpaque(context).takeUnretainedValue().post(.event(Event(event)))
            },
            { context, effect in
                guard let context, let effect else { return }
                Unmanaged<Core>.fromOpaque(context).takeUnretainedValue().post(.effect(Effect(effect)))
            },
            bridge.toOpaque()
        )
    }

    /// Stops the core. No callback runs after it returns. Not from inside a callback.
    func destroy() {
        guard !destroyed else { return }
        destroyed = true
        gd_destroy(core)
        retained?.release()
        retained = nil
    }

    // ---- from the core thread to the main thread ----

    /// On the core thread. An event or an effect the core never hands on is released.
    private func post(_ delivery: Delivery) {
        lock.lock()
        if case .event(let event) = delivery, event.type == GD_EVENT_SHOWN {
            waiting.removeAll { if case .event(let old) = $0 { return old.type == GD_EVENT_SHOWN } else { return false } }
        }
        waiting.append(delivery)
        let schedule = !scheduled
        scheduled = true
        lock.unlock()
        if schedule { DispatchQueue.main.async { self.deliver() } }
    }

    private func deliver() {
        lock.lock()
        let deliveries = waiting
        waiting = []
        scheduled = false
        lock.unlock()
        for delivery in deliveries {
            if case .event(let event) = delivery {
                if let shown = event.c.pointee.shown { rendered = (shown.pointee.revision, shown.pointee.view_id) }
                // A refused edit is one the form will never include.
                if let refused = event.c.pointee.rejected?.pointee, refused.message == GD_MESSAGE_EDIT,
                   refused.has_id != 0, let sent = edits[UInt32(refused.id)], sent > 0 {
                    edits[UInt32(refused.id)] = sent - 1
                }
            }
            receive(delivery)
        }
    }

    // ---- messages ----

    /// Sends an action of the view shown with `send`, the typed function of the action.
    func send(_ send: Send) {
        guard let rendered else { return }
        send(core, rendered.revision, rendered.view)
    }

    /// An action whose payload is a `gd_Path`.
    func send(path: String, _ send: (OpaquePointer?, UInt64, gd_view_id, UnsafePointer<gd_Path>?) -> Void) {
        guard let rendered else { return }
        path.withCString { path in
            var payload = gd_Path(path: path)
            send(core, rendered.revision, rendered.view, &payload)
        }
    }

    /// `diff.expand`: the hunk, and the direction or both ways.
    func expand(hunk: UInt32, direction: gd_Direction?) {
        guard let rendered else { return }
        var payload = gd_ExpandDiff(hunk: hunk, has_direction: direction == nil ? 0 : 1,
                                    direction: direction ?? GD_Direction_up)
        gd_send_diff_expand(core, rendered.revision, rendered.view, &payload)
    }

    func submitCommit() {
        guard let rendered else { return }
        var payload = gd_CommitSubmit(has_hasChangesHiddenByFilter: 0, hasChangesHiddenByFilter: 0)
        gd_send_commit_submit(core, rendered.revision, rendered.view, &payload)
    }

    /// An edit of one text field of `form` with `edit`, the typed function of the field.
    func edit(_ form: gd_form_id, _ value: String, _ edit: (OpaquePointer?, UInt64, UnsafePointer<CChar>?) -> Void) {
        guard let rendered else { return }
        edits[form.rawValue, default: 0] += 1
        value.withCString { edit(core, rendered.revision, $0) }
    }

    /// Whether `form` includes every edit sent and not refused, so its values are those to show.
    func includesEdits(_ form: gd_form) -> Bool {
        form.edits >= edits[form.form_id.rawValue, default: 0]
    }

    /// Reports that an effect is done, or failed because of `failure`. None of the effects this
    /// shell runs has a result.
    func resolve(_ effect: Effect, failure: String? = nil) {
        let request = effect.c.pointee.request_id, op = effect.c.pointee.op_id
        guard let failure else {
            var outcome = gd_outcome(error: nil, result: nil)
            gd_resolve(core, request, op, &outcome)
            return
        }
        failure.withCString { cause in
            var error = gd_op_error(error_id: GD_ERROR_Git_Failed, cause: cause, data: nil)
            withUnsafePointer(to: &error) { error in
                var outcome = gd_outcome(error: error, result: nil)
                gd_resolve(core, request, op, &outcome)
            }
        }
    }

    // ---- queries ----

    /// The rows `offset` to `offset + limit` of the diff that is shown. Nil if the view changed
    /// since the event that was rendered. On the main thread only.
    func diffRows(offset: Int, limit: Int) -> Window? {
        dispatchPrecondition(condition: .onQueue(.main))
        guard let rendered else { return nil }
        return gd_slice(core, rendered.revision, GD_LIST_diffLines, UInt32(offset), UInt32(limit)).map(Window.init)
    }
}
