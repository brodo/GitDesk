// The window and what it shows: the main view of the top `shown` event, a sheet for a dialog,
// a menu for a menu, and an overlay while the core waits for a blocking operation.

import AppKit
import CGitDesk

/// A main view of the machine.
protocol Screen: AnyObject {
    var view: NSView { get }
    func render(_ shown: Shown)
}

/// A dialog of the machine, as a sheet.
protocol Sheet: AnyObject {
    var window: NSWindow { get }
    func render(_ shown: Shown)
}

final class Shell: NSObject {
    private let core: Core
    private let window: NSWindow
    private let content = NSView()
    private let busy = BusyView()
    /// The main view on screen, with the view it draws.
    private var screen: (view: gd_view_id, screen: Screen)?
    private var sheet: (view: gd_view_id, sheet: Sheet)?
    /// The event that was rendered last: what the user sees and acts on.
    private var shown: Shown?
    private var menuOpen = false
    /// The menu that is open, for the script that drives the app.
    private(set) var openedMenu: NSMenu?

    init(core: Core) {
        self.core = core
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false)
        super.init()
        window.title = "GitDesk"
        window.minSize = NSSize(width: 800, height: 500)
        window.contentView = content
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    /// Ends the app. AppKit doesn't end an app whose window has a sheet, so the sheet goes first.
    func quit() {
        closeSheet()
        NSApp.terminate(nil)
    }

    /// The app became active again: the core reads the status again, where it offers to.
    func activated() {
        if shown?.can(GD_ACTION_app_activated) == true { core.send(gd_send_app_activated) }
    }

    func receive(_ delivery: Delivery) {
        guard case .event(let event) = delivery else {
            if case .effect(let effect) = delivery { Effects.run(effect, on: core) }
            return
        }
        switch event.type {
        case GD_EVENT_SHOWN:
            guard let shown = Shown(event) else { return }
            self.shown = shown
            render(shown)
        case GD_EVENT_REJECTED:
            // A stale message is an ordinary race; any other is a bug of this shell.
            guard let refused = event.c.pointee.rejected?.pointee, refused.reason != GD_REJECTED_STALE else { return }
            NSLog("GitDesk: message %u was refused (%u): %@", refused.message.rawValue, refused.reason.rawValue,
                  text(refused.detail))
        case GD_EVENT_FAILED:
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = "GitDesk stopped working"
            alert.informativeText = text(event.c.pointee.failed?.pointee.cause)
            alert.runModal()
            quit()
        case GD_EVENT_FINISHED:
            quit()
        default:
            break
        }
    }

    private func render(_ shown: Shown) {
        switch shown.kind {
        case GD_KIND_MAIN:
            closeSheet()
            if screen?.view != shown.view {
                let next = makeScreen(shown.view)
                screen?.screen.view.removeFromSuperview()
                next.view.pin(to: content)
                screen = (shown.view, next)
            }
            screen?.screen.render(shown)
        case GD_KIND_MENU where shown.view == GD_VIEW_ChangedFileContextMenu:
            closeSheet()
            openMenu(shown)
        default:
            if sheet?.view != shown.view {
                closeSheet()
                let next = makeSheet(shown.view)
                sheet = (shown.view, next)
                window.beginSheet(next.window)
            }
            sheet?.sheet.render(shown)
        }
        busy.show(shown.busy, progress: shown.busyProgress, over: sheet?.sheet.window.contentView ?? content)
    }

    private func closeSheet() {
        guard let open = sheet else { return }
        window.endSheet(open.sheet.window)
        sheet = nil
    }

    private func makeScreen(_ view: gd_view_id) -> Screen {
        switch view {
        case GD_VIEW_WelcomeConfigureGit: return WelcomeScreen(core: core)
        case GD_VIEW_NoRepositoriesView: return NoRepositoriesScreen(core: core)
        case GD_VIEW_ChangesView: return ChangesScreen(core: core)
        case GD_VIEW_HistoryView: return HistoryScreen(core: core)
        case GD_VIEW_StartErrorView: return StartErrorScreen(core: core)
        default: return UnbuiltScreen(view: view)
        }
    }

    private func makeSheet(_ view: gd_view_id) -> Sheet {
        switch view {
        case GD_VIEW_AddLocalRepositoryDialog: return AddLocalRepositorySheet(core: core)
        case GD_VIEW_ErrorDialog: return ErrorSheet(core: core)
        default: return UnbuiltSheet(core: core, view: view)
        }
    }

    // ---- the menu of a changed file ----

    private static let menuItems: [(action: gd_action_id, title: String, send: Send)] = [
        (GD_ACTION_file_reveal, "Reveal in Finder", gd_send_file_reveal),
        (GD_ACTION_file_openInEditor, GD_TEXT_open_in_editor, gd_send_file_openInEditor),
        (GD_ACTION_file_openDefault, "Open with Default Program", gd_send_file_openDefault),
        (GD_ACTION_file_copyPath, GD_TEXT_copy_path, gd_send_file_copyPath),
        (GD_ACTION_file_copyRelativePath, GD_TEXT_copy_relative_path, gd_send_file_copyRelativePath),
    ]

    /// Opens the menu where the pointer is. Closing it without a choice dismisses the view.
    private func openMenu(_ shown: Shown) {
        if menuOpen { return }
        let menu = NSMenu()
        for (index, entry) in Shell.menuItems.enumerated() where shown.can(entry.action) {
            let item = NSMenuItem(title: entry.title, action: #selector(picked(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            menu.addItem(item)
        }
        menuOpen = true
        // The menu runs its own event loop until it closes. It is opened from the run loop, not
        // from a block of the main queue, which would hold up the core's events meanwhile.
        RunLoop.main.perform {
            self.chosen = false
            let at = self.content.convert(self.window.mouseLocationOutsideOfEventStream, from: nil)
            self.openedMenu = menu
            menu.popUp(positioning: nil, at: at, in: self.content)
            self.openedMenu = nil
            self.menuOpen = false
            // The action of a chosen item has run by now.
            if !self.chosen { self.core.send(gd_send_dismiss) }
        }
    }

    private var chosen = false

    @objc private func picked(_ item: NSMenuItem) {
        chosen = true
        core.send(Shell.menuItems[item.tag].send)
    }
}

/// Covers a view while the core waits for a blocking operation, and says what it is doing and,
/// once its effect reports progress, the phase and the percent.
final class BusyView: NSView {
    private let spinner = NSProgressIndicator()
    private let text = label()
    private let bar = NSProgressIndicator()
    private let phase = label()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.7).cgColor
        spinner.style = .spinning
        spinner.controlSize = .small
        bar.style = .bar
        bar.isIndeterminate = false
        bar.minValue = 0
        bar.maxValue = 100
        bar.widthAnchor.constraint(equalToConstant: 240).isActive = true
        let stack = column([row([spinner, text]), bar, phase])
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setAccessibilityIdentifier("busy")
        text.setAccessibilityIdentifier("busy.doing")
        bar.setAccessibilityIdentifier("busy.percent")
        phase.setAccessibilityIdentifier("busy.phase")
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// Shows the overlay over `parent` with what the core says it is `doing` and the `progress`
    /// its effect reported, and takes it away while it does nothing that blocks.
    func show(_ doing: String?, progress: (phase: String?, percent: Double?)?, over parent: NSView) {
        guard let doing else {
            spinner.stopAnimation(nil)
            removeFromSuperview()
            return
        }
        text.stringValue = doing
        bar.isHidden = progress?.percent == nil
        bar.doubleValue = progress?.percent ?? 0
        phase.isHidden = progress?.phase == nil
        phase.stringValue = progress?.phase ?? ""
        if superview !== parent {
            removeFromSuperview()
            pin(to: parent)
        }
        spinner.startAnimation(nil)
    }

    // Clicks stop here.
    override func mouseDown(with _: NSEvent) {}
    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }
}
