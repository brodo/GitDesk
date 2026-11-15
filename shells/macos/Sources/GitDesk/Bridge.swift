// The bridge to the core: it owns the `gd_core`, receives its events and effects on the core
// thread, copies each into Swift values there and hands the copy to the main thread, and sends
// the shell's messages with the revision and the view of the event that was rendered last.
//
// - A `shown` event is a complete snapshot, so of the events that wait for the main thread
//   every `shown` but the newest is dropped. An effect is never dropped.
// - `gd_send`, `gd_edit` and `gd_resolve` only queue a message. `gd_slice` waits for the core
//   thread: it is called on the main thread, never from inside a callback.

import AppKit
import CGitDesk

final class Core {
    private let core: OpaquePointer
    private let lock = NSLock()
    /// The events that wait for the main thread, in the order they came.
    private var waiting: [Event] = []
    private var scheduled = false
    /// Called on the main thread with each event.
    var receive: (Event) -> Void = { _ in }
    /// The revision and the view of the `shown` event handed to `receive` last: what the user sees.
    private var rendered: (revision: UInt64, view: UInt32)?

    /// Nil if the core can't be created.
    init?() {
        let box = Unmanaged.passRetained(Box())
        guard let core = gd_create(
            { context, event in
                guard let context, let event, let copy = Event(event.pointee) else { return }
                Unmanaged<Box>.fromOpaque(context).takeUnretainedValue().core?.post(copy)
            },
            { context, request, op, payload, _ in
                guard let context else { return }
                let effect = Event.effect(request: request, op: op, Effect(op: op, payload))
                Unmanaged<Box>.fromOpaque(context).takeUnretainedValue().core?.post(effect)
            },
            box.toOpaque()
        ) else {
            box.release()
            return nil
        }
        self.core = core
        self.box = box
        box.takeUnretainedValue().core = self
    }

    /// What the callbacks are handed: the core is created before `self` can be.
    private final class Box {
        weak var core: Core?
    }

    private var box: Unmanaged<Box>?

    /// Stops the core. No callback runs after it returns. Not from inside a callback.
    func destroy() {
        guard let box else { return }
        gd_destroy(core)
        box.release()
        self.box = nil
    }

    func start() {
        gd_start(core)
    }

    // ---- events, from the core thread to the main thread ----

    /// On the core thread.
    private func post(_ event: Event) {
        lock.lock()
        if case .shown = event {
            waiting.removeAll { if case .shown = $0 { return true } else { return false } }
        }
        waiting.append(event)
        let schedule = !scheduled
        scheduled = true
        lock.unlock()
        if schedule { DispatchQueue.main.async { self.deliver() } }
    }

    private func deliver() {
        lock.lock()
        let events = waiting
        waiting = []
        scheduled = false
        lock.unlock()
        for event in events {
            if case .shown(let shown) = event { rendered = (shown.revision, shown.view) }
            receive(event)
        }
    }

    // ---- messages ----

    func send(_ action: UInt32) {
        guard let rendered else { return }
        gd_send(core, rendered.revision, rendered.view, action, nil)
    }

    /// An action whose payload is a `gd_Path`.
    func send(_ action: UInt32, path: String) {
        guard let rendered else { return }
        path.withCString { path in
            var payload = gd_Path(path: path)
            gd_send(core, rendered.revision, rendered.view, action, &payload)
        }
    }

    /// `diff.expand`: the hunk, and the direction (a GD_Direction_ constant) or both ways.
    func expand(hunk: UInt32, direction: UInt32?) {
        guard let rendered else { return }
        var payload = gd_ExpandDiff(hunk: hunk, has_direction: direction == nil ? 0 : 1, direction: direction ?? 0)
        gd_send(core, rendered.revision, rendered.view, Action.diffExpand, &payload)
    }

    func submitCommit() {
        guard let rendered else { return }
        var payload = gd_CommitSubmit(has_hasChangesHiddenByFilter: 0, hasChangesHiddenByFilter: 0)
        gd_send(core, rendered.revision, rendered.view, Action.commitSubmit, &payload)
    }

    /// An edit of one text field of a form. `form` is a GD_FORM_ constant; it says which struct
    /// the fields are.
    func edit(form: Int, field: String, _ value: String) {
        guard let rendered else { return }
        value.withCString { value in
            switch (form, field) {
            case (GD_FORM_WelcomeConfigureGit, "name"):
                var fields = gd_IdentityFields(has_name: 1, name: value, has_email: 0, email: nil)
                gd_edit(core, rendered.revision, UInt32(form), &fields)
            case (GD_FORM_WelcomeConfigureGit, "email"):
                var fields = gd_IdentityFields(has_name: 0, name: nil, has_email: 1, email: value)
                gd_edit(core, rendered.revision, UInt32(form), &fields)
            case (GD_FORM_AddLocalRepositoryDialog, "path"):
                var fields = gd_PathFields(has_path: 1, path: value)
                gd_edit(core, rendered.revision, UInt32(form), &fields)
            case (GD_FORM_CommitMessageForm, "summary"):
                var fields = gd_CommitMessageFields(
                    has_summary: 1, summary: value, has_description: 0, description: nil)
                gd_edit(core, rendered.revision, UInt32(form), &fields)
            case (GD_FORM_CommitMessageForm, "description"):
                var fields = gd_CommitMessageFields(
                    has_summary: 0, summary: nil, has_description: 1, description: value)
                gd_edit(core, rendered.revision, UInt32(form), &fields)
            default:
                assertionFailure("the form \(form) has no field \(field)")
            }
        }
    }

    /// Reports that an effect is done, or failed because of `failure`. None of the effects this
    /// shell runs has a result.
    func resolve(request: UInt64, op: UInt32, failure: String? = nil) {
        guard let failure else {
            var outcome = gd_outcome(error: nil, result: nil)
            gd_resolve(core, request, op, &outcome)
            return
        }
        failure.withCString { cause in
            var error = gd_op_error(error_id: UInt32(GD_ERROR_Git_Failed), cause: cause, data: nil)
            withUnsafePointer(to: &error) { error in
                var outcome = gd_outcome(error: error, result: nil)
                gd_resolve(core, request, op, &outcome)
            }
        }
    }

    // ---- queries ----

    /// The rows `offset` to `offset + limit` of the diff that is shown. Nil if the view changed
    /// since the event that was rendered. On the main thread only.
    func diffRows(offset: Int, limit: Int) -> [DiffRow]? {
        dispatchPrecondition(condition: .onQueue(.main))
        guard let rendered else { return nil }
        guard let window = gd_slice(
            core, rendered.revision, UInt32(GD_LIST_diffLines), UInt32(offset), UInt32(limit)) else { return nil }
        defer { gd_free(core, window) }
        let rows = window.pointee.items?.assumingMemoryBound(to: gd_DiffRow.self)
        return items(rows, window.pointee.items_len, DiffRow.init)
    }
}
