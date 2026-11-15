// What the core hands the shell, and how a view reads it. An event, an effect and a window of a
// list are the shell's until it gives them back: each is held by an object here that releases it
// when it goes, on whichever thread that is. The views read the C structs of gitdesk.h, through
// the typed functions of the header, for as long as they keep the object.

import CGitDesk

/// An event of the core.
final class Event {
    let c: UnsafePointer<gd_event>

    init(_ c: UnsafePointer<gd_event>) {
        self.c = c
    }

    deinit {
        gd_release_event(c)
    }

    var type: gd_event_type { c.pointee.type }
}

/// The `shown` event a view draws: the struct of the event, and the view model and form it
/// carries, which the header's `gd_shown_<View>` and `gd_form_<Form>` read.
final class Shown {
    let event: Event
    let c: gd_shown

    /// Nil for an event that is not `shown`.
    init?(_ event: Event) {
        guard let shown = event.c.pointee.shown else { return nil }
        self.event = event
        c = shown.pointee
    }

    var revision: UInt64 { c.revision }
    var view: gd_view_id { c.view_id }
    var kind: gd_kind { c.kind }
    /// The form of the top view.
    var form: gd_form? { c.form?.pointee }
    /// The error that led to this view: its name and its cause.
    var error: (name: String, cause: String)? {
        c.error.map { (text(gd_error_name($0.pointee.error_id)), text($0.pointee.cause)) }
    }
    /// What the machine waits for, in the app's words, or nil while nothing blocks: the `doing`
    /// of the blocking request among the event's `running`.
    var busy: String? {
        gd_blocking(event.c).map { text($0.pointee.doing) }
    }
    /// The latest progress of the blocking request, or nil if it reported none: the phase and the
    /// percent its effect reports, each read with the header's `gd_progress_<Effect>`.
    var busyProgress: (phase: String?, percent: Double?)? {
        guard let running = gd_blocking(event.c),
              let progress = gd_progress_Git_Clone(running) ?? gd_progress_Git_Fetch(running)
              ?? gd_progress_Git_Pull(running) ?? gd_progress_Git_Push(running)
        else { return nil }
        let p = progress.pointee
        return (optional(p.has_phase, p.phase), optional(p.has_percent, p.percent))
    }

    func can(_ action: gd_action_id) -> Bool {
        list(c.actions, c.actions_len).contains(action)
    }
}

/// A shell effect to run.
final class Effect {
    let c: UnsafePointer<gd_effect>

    init(_ c: UnsafePointer<gd_effect>) {
        self.c = c
    }

    deinit {
        gd_release_effect(c)
    }
}

/// A window of a long list, from `gd_slice`.
final class Window {
    let c: UnsafeMutablePointer<gd_window>

    init(_ c: UnsafeMutablePointer<gd_window>) {
        self.c = c
    }

    deinit {
        gd_release_window(c)
    }
}

// ---- reading a C struct ----

func text(_ pointer: UnsafePointer<CChar>?) -> String {
    pointer.map { String(cString: $0) } ?? ""
}

/// A `?T` of the core, which is a flag `has_x` and the value `x`.
func optional(_ has: UInt8, _ pointer: UnsafePointer<CChar>?) -> String? {
    has != 0 ? text(pointer) : nil
}

func optional<T>(_ has: UInt8, _ value: T) -> T? {
    has != 0 ? value : nil
}

/// The items of a C array; the pointer is not read when the count is 0.
func list<T>(_ pointer: UnsafePointer<T>?, _ count: Int) -> UnsafeBufferPointer<T> {
    guard count != 0, let pointer else { return UnsafeBufferPointer(start: nil, count: 0) }
    return UnsafeBufferPointer(start: pointer, count: count)
}
