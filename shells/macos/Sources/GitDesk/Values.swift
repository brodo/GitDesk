// What the core hands the shell, and how a view reads it. An event, an effect and a range of a
// list are the shell's until it gives them back: each is held by an object here that releases it
// when it goes, on whichever thread that is. The views read the C structs of gitdesk.h, through
// the typed functions of the header, for as long as they keep the object.

import CGitDesk

/// An event of the core. It crosses from the core thread to the main thread, and is released on
/// whichever it goes on. Unchecked, on a rule of the C ABI (uim's docs/architecture.md, section 6.5,
/// "Memory"; uim's docs/shells.md, section 15): an event is one allocation the core no longer
/// touches once handed over, read only through `const` pointers here, and released once, from any
/// thread.
final class Event: @unchecked Sendable {
    let c: UnsafePointer<gd_event>

    init(_ c: UnsafePointer<gd_event>) {
        self.c = c
    }

    deinit {
        gd_release_event(c)
    }

    var type: gd_event_type { c.pointee.type }
}

/// The `shown` event a view draws, as one window of the shell shows it: the struct of the window,
/// with an entry for each open view, and the entry of the view it draws, the top one or one under
/// it (`drawing`). A view reads its entry with the header's `gd_model_<View>` and
/// `gd_model_as_<Type>` on `top`, and its controls and its form from the same entry, whatever
/// covers it; a main view, which is at the bottom under whatever is open over it, is drawn from
/// `drawing(main)`, and `gd_shown_<View>` on `window` finds an entry wherever it is in the stack.
final class Shown {
    let event: Event
    /// The window, and its struct.
    let window: UnsafePointer<gd_window>
    let c: gd_window
    /// What the event holds beside its windows: the calls in flight and whether a quit waits.
    private let all: gd_shown
    /// The entry of the view drawn: the top view, which takes the input, or the view under it that
    /// `drawing` names. And that of the main view at the bottom.
    let top: UnsafePointer<gd_open_view>
    let main: UnsafePointer<gd_open_view>

    /// The window `window` of `event`; nil for an event that is not `shown`, one that doesn't list
    /// the window, and while the window shows no view yet.
    init?(_ event: Event, window id: UInt64) {
        guard let shown = event.c.pointee.shown, let windows = shown.pointee.windows else { return nil }
        var found: UnsafePointer<gd_window>?
        for i in 0..<shown.pointee.windows_len where windows[i].id == id { found = windows + i }
        guard let window = found, let top = gd_top(window) else { return nil }
        self.event = event
        self.window = window
        c = window.pointee
        all = shown.pointee
        self.top = top
        main = window.pointee.stack
    }

    private init(_ shown: Shown, drawing entry: UnsafePointer<gd_open_view>) {
        event = shown.event
        window = shown.window
        c = shown.c
        all = shown.all
        top = entry
        main = shown.main
    }

    /// This event as the view of `entry`, an entry of its stack, draws it: what it shows and its
    /// controls, from its entry, whatever is over it (uim's docs/shells.md, section 6).
    func drawing(_ entry: UnsafePointer<gd_open_view>) -> Shown {
        Shown(self, drawing: entry)
    }

    /// The dialog nearest the top under the top view, which a menu or a popover over it leaves on
    /// screen; nil where none is.
    var dialogUnder: UnsafePointer<gd_open_view>? {
        var i = c.stack_len - 1
        while i > 0 {
            i -= 1
            if c.stack[i].kind == GD_KIND_DIALOG { return c.stack + i }
        }
        return nil
    }

    var revision: UInt64 { c.revision }
    /// The view drawn and its kind.
    var view: gd_view_id { top.pointee.view_id }
    var kind: gd_kind { top.pointee.kind }
    /// The view drawn is the top one, which takes the input: nothing covers it.
    var onTop: Bool { top.pointee.covered == GD_COVERED_NONE }
    /// The main view at the bottom of the stack.
    var mainView: gd_view_id { main.pointee.view_id }
    /// The form of the view drawn, as its entry has it.
    var form: gd_form? { top.pointee.form?.pointee }
    var formEntry: UnsafePointer<gd_form>? { top.pointee.form }
    /// The error that led to this view: its name and its cause.
    var error: (name: String, cause: String)? {
        c.error.map { (text(gd_error_name($0.pointee.error_id)), text($0.pointee.cause)) }
    }
    /// A quit waits for the calls of `running` to end, and the core ends the session after the last
    /// (docs/adr/index.md#0200).
    var quitting: Bool { all.quit == GD_QUIT_WAITING }

    /// What the window waits for, in the app's words, or nil while nothing blocks: the `doing`
    /// of its blocking request among the event's `running`; while quitting, that of every call,
    /// one a line.
    var busy: String? {
        if quitting {
            return list(all.running, all.running_len).map { text($0.doing) }.filter { !$0.isEmpty }
                .joined(separator: "\n")
        }
        return gd_blocking(event.c, c.id).map { text($0.pointee.doing) }
    }
    /// The latest progress of the blocking request, or of the first call while quitting, or nil if
    /// it reported none: the phase and the percent of any effect that reports a `gd_Progress`,
    /// read with the header's `gd_progress_as_Progress`.
    var busyProgress: (phase: String?, percent: Double?)? {
        if quitting { return list(all.running, all.running_len).first.flatMap { progress(of: $0) } }
        return gd_blocking(event.c, c.id).flatMap { progress(of: $0.pointee) }
    }

    /// The calls in flight that the window doesn't wait for: what runs beside the user, a task
    /// among them. A call the core has no words for runs unseen, such as one that waits for a
    /// change from outside. While quitting, the overlay shows every call, and none runs beside.
    var beside: [gd_running] {
        if quitting { return [] }
        return list(all.running, all.running_len).filter {
            $0.window == c.id && $0.mode != GD_MODE_BLOCKING && !text($0.doing).isEmpty
        }
    }

    /// Whether a call of the operation `op` that the window made is in flight, as a control that
    /// stands for it shows it running.
    func runs(_ op: gd_op_id) -> Bool {
        list(all.running, all.running_len).contains { $0.window == c.id && $0.op == op }
    }

    /// The blocking call the window waits for, if it can be cancelled, whether or not it is being
    /// cancelled; none while quitting, whose overlay has no Cancel.
    var cancellableBlocking: gd_running? {
        if quitting { return nil }
        return gd_blocking(event.c, c.id).map(\.pointee).flatMap { $0.cancellable != 0 ? $0 : nil }
    }

    /// Does the view drawn offer `action` now, as its entry says? Under a menu or a popover a click
    /// on its control is sent, and the core closes them first; under a sheet the window takes no
    /// click.
    func can(_ action: gd_action_id) -> Bool {
        list(top.pointee.actions, top.pointee.actions_len).contains(action)
    }

    /// Why `action` is withheld, in the app's words, or nil while it is not withheld for a reason:
    /// the `why` of its entry in the `withheld` of the view drawn, the help of its disabled control.
    func why(_ action: gd_action_id) -> String? {
        list(top.pointee.withheld, top.pointee.withheld_len).first { $0.action_id == action }.map { text($0.why) }
    }
}

/// What every main view of a repository carries in its model beside its own, the `chrome` of
/// `ChangesModel`, `HistoryModel`, `StashModel` and `IssuesModel`: the sidebar, the repository open, the remote's
/// button and the items of the Branch menu the model words. It points into the event it is read
/// from, and is read for as long as the `Shown` that keeps the event.
struct RepositoryModel {
    let sidebar: gd_Sidebar
    let repository: String?
    let remote: gd_RemoteButton
    let updateFromDefault: String
    let checkoutSelected: String
    let parentBranches: [ParentPick]
    /// Branch › Git-Flow's Finish of the branch checked out, which names it; nil for a branch of
    /// no kind of git-flow's.
    let gitFlowFinish: String?

    /// Of the main view of `entry`; nil for a main view of no repository.
    init?(_ entry: UnsafePointer<gd_open_view>) {
        guard let chrome = gd_model_ChangesView(entry)?.pointee.chrome
            ?? gd_model_HistoryView(entry)?.pointee.chrome
            ?? gd_model_StashView(entry)?.pointee.chrome
            ?? gd_model_IssuesView(entry)?.pointee.chrome
            ?? gd_model_ReflogView(entry)?.pointee.chrome
            ?? gd_model_FilesView(entry)?.pointee.chrome
        else { return nil }
        sidebar = chrome.sidebar
        repository = optional(chrome.has_repository, chrome.repository)
        remote = chrome.remote
        updateFromDefault = text(chrome.updateFromDefault)
        checkoutSelected = text(chrome.checkoutSelected)
        parentBranches = list(chrome.parentBranches, chrome.parentBranches_len).map(ParentPick.init)
        gitFlowFinish = optional(chrome.has_gitFlowFinish, chrome.gitFlowFinish)
    }
}

/// The phase and the percent of a call's latest progress, if it reported a `gd_Progress`.
func progress(of running: gd_running) -> (phase: String?, percent: Double?)? {
    withUnsafePointer(to: running) { pointer in
        gd_progress_as_Progress(pointer).map { p in
            (optional(p.pointee.has_phase, p.pointee.phase), optional(p.pointee.has_percent, p.pointee.percent))
        }
    }
}

/// A shell effect to run. It crosses from the core thread to the main thread as an event does, and
/// is unchecked on the same rule of the C ABI: one allocation the core no longer touches once
/// handed over, read only through `const` pointers here, and released once, from any thread.
final class Effect: @unchecked Sendable {
    let c: UnsafePointer<gd_effect>

    init(_ c: UnsafePointer<gd_effect>) {
        self.c = c
    }

    deinit {
        gd_release_effect(c)
    }
}

/// A range of a long list, from `gd_slice`.
final class ListRange {
    let c: UnsafeMutablePointer<gd_range>

    init(_ c: UnsafeMutablePointer<gd_range>) {
        self.c = c
    }

    deinit {
        gd_release_range(c)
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

/// The Markdown a plain text view shows of a document a form holds: the text of the one opaque
/// block the view reported (`Core.edit(_:document:_:)`), or empty for no block; nil for a document
/// the core read from Markdown, whose text is the model's
/// (docs/adr/0303-an-issues-text-is-a-document-read-from-markdown.md).
func plainText(_ document: gd_Document) -> String? {
    let blocks = list(document.blocks, document.blocks_len)
    guard let block = blocks.first else { return "" }
    guard blocks.count == 1, block.kind == GD_BlockKind_opaque, block.has_readFrom == 0 else { return nil }
    return list(block.runs, block.runs_len).map { text($0.text) }.joined()
}

/// The items of a C array; the pointer is not read when the count is 0.
func list<T>(_ pointer: UnsafePointer<T>?, _ count: Int) -> UnsafeBufferPointer<T> {
    guard count != 0, let pointer else { return UnsafeBufferPointer(start: nil, count: 0) }
    return UnsafeBufferPointer(start: pointer, count: count)
}
