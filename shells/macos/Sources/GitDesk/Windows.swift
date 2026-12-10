// The windows of the app: one per window of the `shown` event, made when the event lists a window
// that shows a view, drawn from it, brought forward as its `front` grows, and closed when the
// event leaves it out. A close and a quit are reported to the core, never done by the shell: the
// core closes a window by leaving it out of the event, and ends the session with `finished`. The
// app stays with no window open, and the app's items of the menu bar send to the app then
// (docs/adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).

import AppKit
import CGitDesk

@MainActor
final class Windows: NSObject, NSMenuItemValidation {
    private let session: Session
    /// What sends to the app, with no window: the app's actions, and the shell's effects' reports.
    let app: Core
    /// The window of each window of the event, by its id.
    private(set) var open: [UInt64: WindowShell] = [:]
    /// The `front` of each window as it was drawn: one that grew since comes forward.
    private var front: [UInt64: UInt64] = [:]
    /// The app's actions the last `shown` event offers with no window.
    private var appActions: [gd_action_id] = []
    /// The part of a quit the core is in, as the last `shown` event says.
    private var quitPart = GD_QUIT_NONE
    /// How many quits the core withdrew in the session, as the last `shown` event says.
    private(set) var withdrawnCount: UInt32 = 0
    /// Called once the core has ended the session, or failed: the app destroys the core and ends.
    var ended: () -> Void = {}
    /// Called with the count of the quits withdrawn, where it grew.
    var withdrawn: (UInt32) -> Void = { _ in }

    init(session: Session) {
        self.session = session
        app = Core(session: session, window: 0)
        super.init()
    }

    func receive(_ delivery: Delivery) {
        guard case .event(let event) = delivery else {
            if case .effect(let effect) = delivery { Effects.run(effect, on: app) }
            return
        }
        switch event.type {
        case GD_EVENT_SHOWN:
            render(event)
        case GD_EVENT_REJECTED:
            // A stale message is an ordinary race; any other is a bug of this shell.
            guard let refused = event.c.pointee.rejected?.pointee, refused.reason != GD_REJECTED_STALE else { return }
            NSLog("GitDesk: message %u was refused (%@): %@", event.c.pointee.answers.message.rawValue,
                  text(gd_rejected_reason_name(refused.reason)), text(refused.detail))
        case GD_EVENT_FAILED:
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = GD_TEXT_core_failed_title
            alert.informativeText = text(event.c.pointee.failed?.pointee.cause)
            alert.runModal()
            end()
        case GD_EVENT_FINISHED:
            end()
        default:
            break
        }
    }

    /// Makes the windows the event lists that show a view, draws each, closes those it leaves out,
    /// and brings forward, in the order of their numbers, those whose `front` grew.
    private func render(_ event: Event) {
        guard let shown = event.c.pointee.shown?.pointee else { return }
        appActions = Array(list(shown.app_actions, shown.app_actions_len))
        quitPart = shown.quit
        if shown.withdrawn > withdrawnCount {
            withdrawnCount = shown.withdrawn
            withdrawn(withdrawnCount)
        }
        let listed = Array(list(shown.windows, shown.windows_len))
        for (id, window) in open where !listed.contains(where: { $0.id == id }) {
            window.close()
            open[id] = nil
            front[id] = nil
        }
        var forward: [(front: UInt64, window: WindowShell)] = []
        for listedWindow in listed {
            guard let drawn = Shown(event, window: listedWindow.id) else { continue }
            let window = open[listedWindow.id] ?? make(listedWindow)
            open[listedWindow.id] = window
            window.render(drawn)
            if listedWindow.front > front[listedWindow.id] ?? 0 { forward.append((listedWindow.front, window)) }
            front[listedWindow.id] = listedWindow.front
        }
        AppError.render(gd_app_error_model(event.c.pointee.shown)?.pointee, app: app)
        sendOutside()
        // Once a menu that tracks the pointer has closed: ordered while it tracks, a window goes
        // back behind the one of the menu.
        let ordered = forward.sorted(by: { $0.front < $1.front }).map(\.window.window)
        if ordered.isEmpty { return }
        RunLoop.performOnMain(inModes: [.default]) {
            for window in ordered { window.makeKeyAndOrderFront(nil) }
        }
    }

    private func make(_ listed: gd_window) -> WindowShell {
        let core = Core(session: session, window: listed.id)
        switch listed.kind {
        case GD_WINDOW_Repository: return Shell(core: core)
        default: return PanelShell(core: core, kind: listed.kind)
        }
    }

    /// The core is done: AppKit doesn't end an app whose window has a sheet, so each window goes
    /// first.
    private func end() {
        AppError.close()
        for window in open.values { window.close() }
        open = [:]
        ended()
    }

    /// The window in front, the key one, if it is one of the app's.
    var key: WindowShell? {
        open.values.first { $0.window === NSApp.keyWindow } ?? open.values.first { $0.window === NSApp.mainWindow }
    }

    /// Is a quit on its way: the core saves the windows open, or waits for the calls that run?
    var quitting: Bool { quitPart != GD_QUIT_NONE }

    /// Asks the core to quit, which it takes whatever runs, the start among it: it saves the
    /// windows open, and ends the session once the calls that run have ended, which it says with
    /// `finished`. A quit on its way is not asked for again
    /// (docs/adr/0265-a-quit-runs-the-machines-quit-operation-whatever-blocks.md).
    func quit() {
        if quitting { return }
        app.send(gd_send_app_quit)
    }

    /// What the system handed the app from outside, oldest first, until the core offers to take it:
    /// a folder, sent as `app.openFolder`, or a URL of the command line tool, as `app.openRequest`
    /// (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
    private var outside: [URL] = []

    /// `urls`, handed to the app by the Dock, `open` or the command line tool, are sent to the core
    /// once its event offers to take them: what comes during the start waits for its end.
    func open(_ urls: [URL]) {
        outside += urls
        sendOutside()
    }

    private func sendOutside() {
        while let url = outside.first {
            if url.isFileURL {
                guard appActions.contains(GD_ACTION_app_openFolder) else { return }
                app.send(url.path, gd_send_app_openFolder)
            } else {
                guard appActions.contains(GD_ACTION_app_openRequest) else { return }
                app.send(url.absoluteString, gd_send_app_openRequest)
            }
            outside.removeFirst()
        }
    }

    /// The app became active again: each window of a repository reads its working tree again.
    func activated() {
        for window in open.values { (window as? Shell)?.activated() }
    }

    // ---- the menu bar ----

    /// The window an item of the menu bar sends to and is enabled by: the key window, or the app
    /// with none, which offers the app's actions.
    private func target(of entry: MainMenu.Entry) -> Core? {
        if let window = key, let shown = window.shown { return MainMenu.enabled(entry, in: shown) ? window.core : nil }
        return appActions.contains(entry.action) ? app : nil
    }

    /// An item of the menu bar is enabled while the key window's event offers its action, and one
    /// of an area while the model's sidebar lists that area too (`MainMenu.enabled`); with no
    /// window, while the app offers it. One that shows or hides a part of the sidebar is checked
    /// while the key window's sidebar shows it, and an option of the history while the key window's
    /// history has it. One whose key the system's text editing uses is not
    /// while a text is being edited: a disabled item lets its key through, so ⌘⌫ deletes to the
    /// start of the line there, as the Finder's does while a name is edited. A disabled item whose
    /// action the key window's event withholds says why as its help.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let entry = MainMenu.entry(of: item) else { return true }
        if Windows.editsText(item), NSApp.keyWindow?.firstResponder is NSTextView { return false }
        MainMenu.render(key?.shown)
        if entry.checks { item.state = MainMenu.checked(entry, in: key?.shown) ? .on : .off }
        let enabled = target(of: entry) != nil
        item.explain(entry.action, in: enabled ? nil : key?.shown)
        return enabled
    }

    /// Whether the key of `item` is one the system's text editing uses: Delete with Command alone.
    private static func editsText(_ item: NSMenuItem) -> Bool {
        item.keyEquivalent == "\u{8}" && item.keyEquivalentModifierMask == .command
    }

    @objc func menuBarItem(_ item: NSMenuItem) {
        guard let entry = MainMenu.entry(of: item), let core = target(of: entry) else { return }
        if let focus = entry.focus {
            if let shell = key as? Shell { focus(shell) }
            return
        }
        if let pick = entry.pick { return pick(core, item) }
        if let act = entry.act, let shown = key?.shown { return act(core, shown) }
        entry.send(core)
    }
}

/// A window of the settings, of About or of the keyboard shortcuts: the view of the window drawn as
/// the dialog it is, in a window of its own, which takes the size of what it shows and is neither
/// minimized nor zoomed; a dialog over it is a sheet. The settings draw their toolbar of panes and
/// title the window by the pane shown (`SettingsPanel`); About and the keyboard shortcuts have no
/// toolbar. Its close button, ⌘W and Escape ask the
/// core to close it, once a field being edited ended its editing, which applies a field of the
/// settings.
@MainActor
final class PanelShell: NSObject, NSWindowDelegate, WindowShell {
    let core: Core
    let window: NSWindow
    private(set) var shown: Shown?
    private var main: (view: gd_view_id, sheet: Sheet)?
    private var sheet: (view: gd_view_id, sheet: Sheet)?
    private let busy: BusyView

    init(core: Core, kind: gd_window_kind_id) {
        self.core = core
        busy = BusyView(core: core)
        window = PanelWindow(contentRect: NSRect(x: 0, y: 0, width: DialogFrame.width, height: 200),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        // The settings are titled by their pane once it shows, and before by what the platform calls
        // them, a word of the platform's (ADR 0229), as under the error of a start that failed.
        switch kind {
        case GD_WINDOW_Settings: window.title = "Settings"
        case GD_WINDOW_KeyboardShortcuts: window.title = GD_TEXT_keyboard_shortcuts
        default: window.title = GD_TEXT_about_title
        }
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.delegate = self
    }

    func render(_ shown: Shown) {
        self.shown = shown
        core.rendered(revision: shown.revision)
        let bottom = shown.mainView
        if main?.view != bottom {
            let made = Dialogs.make(shown, core: core)
            main = (bottom, made)
            if let settings = made as? SettingsPanel {
                // It draws in this window, and sizes it to its pane.
                settings.attach(to: window)
                made.render(shown)
            } else {
                made.render(shown)
                made.window.layoutIfNeeded()
                // As large as the content of the sheet's window, without its title bar.
                let size = made.window.contentRect(forFrameRect: made.window.frame).size
                window.contentView = made.window.contentView
                window.setContentSize(size)
            }
            window.center()
        } else if shown.view == bottom {
            main?.sheet.render(shown)
        }
        if shown.view == bottom {
            closeSheet()
        } else if sheet?.view != shown.view {
            closeSheet()
            let next = Dialogs.make(shown, core: core)
            sheet = (shown.view, next)
            next.render(shown)
            next.window.layoutIfNeeded()
            window.beginSheet(next.window)
        } else {
            sheet?.sheet.render(shown)
        }
        busy.show(shown, over: sheet?.sheet.window.contentView ?? window.contentView ?? NSView())
    }

    private func closeSheet() {
        guard let open = sheet else { return }
        window.endSheet(open.sheet.window)
        sheet = nil
    }

    /// The close button and ⌘W ask the core to close the window.
    func windowShouldClose(_: NSWindow) -> Bool {
        window.makeFirstResponder(nil)
        if shown?.can(GD_ACTION_window_close) ?? true { core.send(gd_send_window_close) }
        return false
    }

    /// Escape: the dialog's Cancel, or the settings' close, which closes the window.
    @objc func cancelOperation(_: Any?) {
        window.makeFirstResponder(nil)
        main?.sheet.window.cancelled()
    }

    func close() {
        closeSheet()
        window.delegate = nil
        window.close()
    }
}

/// The window of a `PanelShell`: Escape, which no view in it takes, is its shell's. The toolbar of
/// the settings' panes always shows: View › Hide Toolbar hides nothing here.
private final class PanelWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) {
        (delegate as? PanelShell)?.cancelOperation(sender)
    }

    override func toggleToolbarShown(_: Any?) {}

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(toggleToolbarShown(_:)) { return false }
        return super.validateUserInterfaceItem(item)
    }
}
