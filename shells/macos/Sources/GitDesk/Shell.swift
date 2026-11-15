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
    private var screen: (view: UInt32, screen: Screen)?
    private var sheet: (view: UInt32, sheet: Sheet)?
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
        if shown?.can(Action.activated) == true { core.send(Action.activated) }
    }

    func receive(_ event: Event) {
        switch event {
        case .shown(let shown):
            self.shown = shown
            render(shown)
        case .effect(let request, let op, let effect):
            core.resolve(request: request, op: op, failure: Effects.run(effect, op: op))
        case .rejected(let message, let reason, let detail):
            // A stale message is an ordinary race; any other is a bug of this shell.
            if reason != UInt32(GD_REJECTED_STALE) {
                NSLog("GitDesk: message %u was refused (%u): %@", message, reason, detail)
            }
        case .failed(let cause):
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = "GitDesk stopped working"
            alert.informativeText = cause
            alert.runModal()
            quit()
        case .finished:
            quit()
        }
    }

    private func render(_ shown: Shown) {
        switch shown.kind {
        case UInt32(GD_KIND_MAIN):
            closeSheet()
            if screen?.view != shown.view {
                let next = makeScreen(shown.view)
                screen?.screen.view.removeFromSuperview()
                next.view.pin(to: content)
                screen = (shown.view, next)
            }
            screen?.screen.render(shown)
        case UInt32(GD_KIND_MENU) where shown.view == View.changedFileMenu:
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
        busy.show(shown.busy.map { name(in: gd_op_names, of: $0) }, over: sheet?.sheet.window.contentView ?? content)
    }

    private func closeSheet() {
        guard let open = sheet else { return }
        window.endSheet(open.sheet.window)
        sheet = nil
    }

    private func makeScreen(_ view: UInt32) -> Screen {
        switch view {
        case View.welcome: return WelcomeScreen(core: core)
        case View.noRepositories: return NoRepositoriesScreen(core: core)
        case View.changes: return ChangesScreen(core: core)
        case View.startError: return StartErrorScreen(core: core)
        default: return UnbuiltScreen(view: view)
        }
    }

    private func makeSheet(_ view: UInt32) -> Sheet {
        switch view {
        case View.addLocalRepository: return AddLocalRepositorySheet(core: core)
        case View.errorDialog: return ErrorSheet(core: core)
        default: return UnbuiltSheet(core: core, view: view)
        }
    }

    // ---- the menu of a changed file ----

    private static let menuItems: [(action: UInt32, title: String)] = [
        (Action.fileReveal, "Reveal in Finder"),
        (Action.fileOpenInEditor, "Open in Editor"),
        (Action.fileOpenDefault, "Open with Default Program"),
        (Action.fileCopyPath, "Copy File Path"),
        (Action.fileCopyRelativePath, "Copy Relative File Path"),
    ]

    /// Opens the menu where the pointer is. Closing it without a choice dismisses the view.
    private func openMenu(_ shown: Shown) {
        if menuOpen { return }
        let menu = NSMenu()
        for entry in Shell.menuItems where shown.can(entry.action) {
            let item = NSMenuItem(title: entry.title, action: #selector(picked(_:)), keyEquivalent: "")
            item.target = self
            item.tag = Int(entry.action)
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
            if !self.chosen { self.core.send(Action.dismiss) }
        }
    }

    private var chosen = false

    @objc private func picked(_ item: NSMenuItem) {
        chosen = true
        core.send(UInt32(item.tag))
    }
}

/// Covers a view while the core waits for a blocking operation, and says which.
final class BusyView: NSView {
    private let spinner = NSProgressIndicator()
    private let text = label()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.withAlphaComponent(0.7).cgColor
        spinner.style = .spinning
        spinner.controlSize = .small
        let stack = row([spinner, text])
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setAccessibilityIdentifier("busy")
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// Shows the overlay over `parent` while `operation` runs, and takes it away without one.
    func show(_ operation: String?, over parent: NSView) {
        guard let operation else {
            spinner.stopAnimation(nil)
            removeFromSuperview()
            return
        }
        text.stringValue = "Working… (\(operation))"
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
