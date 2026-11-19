// The window and what it shows: the main view at the bottom of the `shown` event, beside the
// sidebar of the repository's areas, under a unified toolbar, all drawn from the main view's entry
// in every event, a sheet for a dialog, a menu for a menu or a foldout, a popover for the diff
// settings and the options of the filter of the changed files, a glass overlay while the core
// waits for a blocking call, and a glass pill with the calls that run beside the user. The window
// is titled by the repository open. The content runs under the toolbar; the chrome over it is
// glass.

import AppKit
import CGitDesk

/// A main view of the machine.
protocol Screen: AnyObject {
    /// What it puts in the window: a list and a detail beside the sidebar, or the whole of it.
    var content: ScreenContent { get }
    func render(_ shown: Shown)
    /// The control a menu of `view` opens under, if the screen has it.
    func anchor(for view: gd_view_id) -> NSView?
}

extension Screen {
    func anchor(for _: gd_view_id) -> NSView? {
        nil
    }
}

/// A dialog of the machine, as a sheet.
protocol Sheet: AnyObject {
    var window: SheetWindow { get }
    func render(_ shown: Shown)
}

/// A popover of the machine: what it shows.
protocol PopoverContent: AnyObject {
    var view: NSView { get }
    func render(_ shown: Shown)
}

final class Shell: NSObject, NSMenuItemValidation, NSPopoverDelegate, NSWindowDelegate {
    private let core: Core
    /// Called once the core has ended the session, or failed: the app destroys the core and ends.
    var ended: () -> Void = {}
    private let window: NSWindow
    private let content: WindowContent
    private let toolbar: Toolbar
    private let busy: BusyView
    private let activity: ActivityView
    /// The main view on screen, with the view it draws.
    private var screen: (view: gd_view_id, screen: Screen)?
    private var sheet: (view: gd_view_id, sheet: Sheet)?
    private var popover: (view: gd_view_id, popover: NSPopover, content: PopoverContent)?
    /// The event that was rendered last: what the user sees and acts on.
    private(set) var shown: Shown?
    /// The last event whose top view was a main view: the controls of the main view and of the
    /// toolbar are enabled as it says while a view is over them, which takes the input.
    private var mainOnTop: Shown?
    /// The menu view that is open, and the menu that draws it, for the script that drives the app.
    private var menuView: gd_view_id?
    private(set) var openedMenu: NSMenu?

    init(core: Core) {
        self.core = core
        toolbar = Toolbar(core: core)
        busy = BusyView(core: core)
        activity = ActivityView(core: core)
        content = WindowContent(core: core)
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        super.init()
        window.title = "GitDesk"
        // The repository's button names the repository the window is titled by.
        window.titleVisibility = .hidden
        // Below the width of the three panes at their least, the sidebar collapses (`windowWillResize`).
        window.minSize = NSSize(width: 800, height: 560)
        window.contentViewController = content
        window.setContentSize(NSSize(width: 1100, height: 700))
        window.toolbar = toolbar.toolbar
        window.toolbarStyle = .unified
        window.delegate = self
        activity.place(in: content.detailHost)
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    /// Asks the core to quit, where it offers to: the Quit item, its key, closing the window and
    /// the system asking the app to end all come here. The core ends the session once the calls
    /// that run have ended, and says so with `finished` (`receive`). Whether it can quit before it
    /// shows a view: false while no view is shown yet.
    @discardableResult
    func quit() -> Bool {
        guard let shown else { return false }
        if shown.can(GD_ACTION_app_quit) { core.send(gd_send_app_quit) }
        return true
    }

    /// Closing the window asks the core to quit: the window stays until the core is done.
    func windowShouldClose(_: NSWindow) -> Bool {
        quit()
        return shown == nil
    }

    /// A drag of the window's edge, before AppKit holds the window to the least widths of its panes:
    /// below the width of the three, the sidebar collapses, and it comes back as the window widens.
    func windowWillResize(_: NSWindow, to frameSize: NSSize) -> NSSize {
        content.fit(width: frameSize.width)
        return frameSize
    }

    /// The core is done: AppKit doesn't end an app whose window has a sheet, so the sheet goes first.
    private func end() {
        closeSheet()
        ended()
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
            NSLog("GitDesk: message %u was refused (%u): %@", event.c.pointee.answers.message.rawValue,
                  refused.reason.rawValue, text(refused.detail))
        case GD_EVENT_FAILED:
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = "GitDesk stopped working"
            alert.informativeText = text(event.c.pointee.failed?.pointee.cause)
            alert.runModal()
            end()
        case GD_EVENT_FINISHED:
            end()
        default:
            break
        }
    }

    private func render(_ shown: Shown) {
        // The main view and the toolbar over it are drawn from the main view's entry in every
        // event, under a dialog, a menu or a popover too: they show what its model says now.
        if shown.kind == GD_KIND_MAIN { mainOnTop = shown }
        let main = shown.kind == GD_KIND_MAIN ? shown : shown.under(enabledAs: mainOnTop ?? shown)
        toolbar.render(shown, main: main)
        MainMenu.render(shown)
        activity.render(shown)
        if menuView != shown.view { openedMenu?.cancelTracking() }
        if shown.view != popover?.view { closePopover() }
        renderMain(main)
        switch shown.kind {
        case GD_KIND_MAIN:
            closeSheet()
        case GD_KIND_MENU where Menus.draws(shown.view), GD_KIND_FOLDOUT where Menus.draws(shown.view):
            closeSheet()
            openMenu(shown)
        case GD_KIND_POPOVER where shown.view == GD_VIEW_DiffSettingsPopover,
             GD_KIND_POPOVER where shown.view == GD_VIEW_ChangesFilterPopover:
            closeSheet()
            openPopover(shown)
        default:
            if sheet?.view != shown.view {
                closeSheet()
                let next = Dialogs.make(shown, core: core)
                sheet = (shown.view, next)
                // The sheet is drawn and laid out before it shows, so that it opens at its size: one
                // that changes its size after it showed is seen changing, and moves the window it is
                // on.
                next.render(shown)
                next.window.layoutIfNeeded()
                window.beginSheet(next.window)
            } else {
                sheet?.sheet.render(shown)
            }
        }
        busy.show(shown, over: sheet?.sheet.window.contentView ?? content.view)
    }

    /// Draws the main view at the bottom of the stack from its entry, making its screen if another
    /// main view was on screen, and the sidebar and the window's title from its model.
    private func renderMain(_ main: Shown) {
        if screen?.view != main.mainView {
            let next = makeScreen(main.mainView)
            content.show(next.content)
            screen = (main.mainView, next)
        }
        content.sidebar.render(main)
        screen?.screen.render(main)
        let entry = main.main
        let repository = gd_model_ChangesView(entry).flatMap { optional($0.pointee.has_repository, $0.pointee.repository) }
            ?? gd_model_HistoryView(entry).flatMap { optional($0.pointee.has_repository, $0.pointee.repository) }
            ?? gd_model_StashView(entry).flatMap { optional($0.pointee.has_repository, $0.pointee.repository) }
        window.title = repository ?? "GitDesk"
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
        case GD_VIEW_StashView: return StashScreen(core: core)
        case GD_VIEW_StartErrorView: return StartErrorScreen(core: core)
        default: return UnbuiltScreen(view: view)
        }
    }

    // ---- menus and foldouts ----

    /// Opens the menu of a menu view or a foldout: where the pointer is, or under the control of
    /// the main view or of the toolbar that opened it; the main view's first, as the blank slate's
    /// button opens the list of repositories where the toolbar has no controls, and where the
    /// pointer is while the toolbar's control is in its overflow menu. Closing it without
    /// a choice dismisses the view.
    private func openMenu(_ shown: Shown) {
        if menuView == shown.view { return }
        let menu = Menus.make(shown, core: core)
        menuView = shown.view
        let anchor = screen?.screen.anchor(for: shown.view) ?? toolbar.anchor(for: shown.view)
        // The menu runs its own event loop until it closes. It is opened from the run loop, not
        // from a block of the main queue, which would hold up the core's events meanwhile.
        RunLoop.main.perform {
            self.openedMenu = menu.menu
            if let anchor {
                menu.menu.popUp(positioning: nil, at: NSPoint(x: 0, y: anchor.bounds.height + 6), in: anchor)
            } else {
                let at = self.content.view.convert(self.window.mouseLocationOutsideOfEventStream, from: nil)
                menu.menu.popUp(positioning: nil, at: at, in: self.content.view)
            }
            // A menu an item of this one asked for may be open already: it stays the one open.
            if self.openedMenu === menu.menu { self.openedMenu = nil }
            if self.menuView == shown.view { self.menuView = nil }
            // The action of a chosen item has run by now. A view the core has left needs no dismiss.
            if !menu.chosen, self.shown?.view == shown.view { self.core.send(gd_send_dismiss) }
        }
    }

    // ---- the popovers: the diff settings, and the options of the filter of the changed files ----

    private func openPopover(_ shown: Shown) {
        if let popover {
            popover.content.render(shown)
            return
        }
        let content: PopoverContent = shown.view == GD_VIEW_ChangesFilterPopover
            ? ChangesFilterView(core: core) : DiffSettingsView(core: core)
        let controller = NSViewController()
        controller.view = content.view
        let next = NSPopover()
        next.contentViewController = controller
        next.behavior = .transient
        next.delegate = self
        popover = (shown.view, next, content)
        content.render(shown)
        // The popover is as large as what it shows once it has its choices.
        controller.preferredContentSize = content.view.fittingSize
        // Under its control, or where the pointer is while the control is in the toolbar's overflow
        // menu.
        if let anchor = screen?.screen.anchor(for: shown.view) ?? toolbar.anchor(for: shown.view) {
            next.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
        } else {
            let window = self.content.view
            let at = window.convert(self.window.mouseLocationOutsideOfEventStream, from: nil)
            next.show(relativeTo: NSRect(origin: at, size: .zero), of: window, preferredEdge: .minY)
        }
    }

    /// Closes the popover for an event that shows another view.
    private func closePopover() {
        guard let open = popover else { return }
        popover = nil
        open.popover.close()
    }

    /// The user closed the popover: the view is dismissed, if it is still the one shown.
    func popoverDidClose(_: Notification) {
        guard let closed = popover else { return }
        popover = nil
        if shown?.view == closed.view, shown?.can(GD_ACTION_dismiss) == true {
            core.send(gd_send_dismiss)
        }
    }

    /// The popover that is open, for the script that drives the app.
    var openedPopover: NSPopover? {
        popover?.popover
    }

    // ---- the menu bar ----

    /// An item of the menu bar is enabled while the event offers its action, and one of an area while
    /// the model's sidebar lists that area too (`MainMenu.enabled`). One whose key the
    /// system's text editing uses is not while a text is being edited: a disabled item lets its key
    /// through, so ⌘⌫ deletes to the start of the line there, as the Finder's does while a name is
    /// edited.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let entry = MainMenu.entry(of: item) else { return true }
        if Shell.editsText(item), NSApp.keyWindow?.firstResponder is NSTextView { return false }
        guard let shown else { return false }
        return MainMenu.enabled(entry, in: shown)
    }

    /// Whether the key of `item` is one the system's text editing uses: Delete with Command alone.
    private static func editsText(_ item: NSMenuItem) -> Bool {
        item.keyEquivalent == "\u{8}" && item.keyEquivalentModifierMask == .command
    }

    @objc func menuBarItem(_ item: NSMenuItem) {
        guard let entry = MainMenu.entry(of: item), let shown, MainMenu.enabled(entry, in: shown) else { return }
        entry.send(core)
    }
}

/// Covers a view while the core waits for a blocking call: glass in the middle that says what
/// it is doing and, once its effect reports progress, the phase and the percent, with Cancel
/// where the call can be cancelled.
final class BusyView: NSView {
    private let spinner = NSProgressIndicator()
    private let text = label()
    private let bar = NSProgressIndicator()
    private let phase = label()
    private let cancel: ActionButton
    /// The blocking call Cancel cancels.
    private var call: UInt64?

    init(core: Core) {
        cancel = ActionButton("Cancel", identifier: "busy.cancel") {}
        super.init(frame: .zero)
        cancel.run = { [unowned self] in if let call { core.cancel(call) } }
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.12).cgColor
        spinner.style = .spinning
        spinner.controlSize = .small
        bar.style = .bar
        bar.isIndeterminate = false
        bar.minValue = 0
        bar.maxValue = 100
        bar.widthAnchor.constraint(equalToConstant: 240).isActive = true
        let stack = column([row([spinner, text]), bar, phase, cancel])
        stack.alignment = .centerX
        let card = GlassPanel(stack, shape: .concentric(20),
                              padding: NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24))
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)
        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: centerXAnchor),
            card.centerYAnchor.constraint(equalTo: centerYAnchor),
            card.widthAnchor.constraint(greaterThanOrEqualToConstant: 280),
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

    /// Shows the overlay over `parent` with what the blocking call of `shown` is doing and the
    /// progress its effect reported, and takes it away while nothing blocks.
    func show(_ shown: Shown, over parent: NSView) {
        guard let doing = shown.busy else {
            spinner.stopAnimation(nil)
            removeFromSuperview()
            return
        }
        let progress = shown.busyProgress
        text.stringValue = doing
        bar.isHidden = progress?.percent == nil
        bar.doubleValue = progress?.percent ?? 0
        phase.isHidden = progress?.phase == nil
        phase.stringValue = progress?.phase ?? ""
        call = shown.cancellableBlocking?.id
        cancel.isHidden = call == nil
        if superview !== parent {
            removeFromSuperview()
            pin(to: parent)
        }
        spinner.startAnimation(nil)
    }

    // Clicks stop here, but for those on the card's controls.
    override func mouseDown(with _: NSEvent) {}
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard frame.contains(point) else { return nil }
        return super.hitTest(point) ?? self
    }
}

/// The calls that run beside the user, a pill of glass at the bottom of the window: what each
/// is doing, its progress, and Cancel where it can be cancelled. A call shows once it has run
/// for a moment, so a quick read doesn't flash.
final class ActivityView {
    private let core: Core
    private let rows = column([], spacing: 6)
    private let panel: GlassPanel
    /// The calls of the last event, by id, and since when this view has seen each.
    private var seen: [UInt64: Date] = [:]
    private var shown: Shown?
    private static let delay = 0.4

    init(core: Core) {
        self.core = core
        panel = GlassPanel(rows, shape: .capsule, padding: NSEdgeInsets(top: 8, left: 14, bottom: 8, right: 14))
        panel.isHidden = true
        panel.setAccessibilityIdentifier("activity")
    }

    /// Floats the pill at the bottom of `parent`, the detail's pane, in the middle.
    func place(in parent: NSView) {
        panel.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(panel)
        NSLayoutConstraint.activate([
            panel.centerXAnchor.constraint(equalTo: parent.centerXAnchor),
            panel.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -14),
            panel.widthAnchor.constraint(lessThanOrEqualToConstant: 460),
        ])
    }

    func render(_ shown: Shown) {
        self.shown = shown
        let now = Date()
        let calls = shown.beside
        seen = Dictionary(uniqueKeysWithValues: calls.map { ($0.id, seen[$0.id] ?? now) })
        draw()
        if calls.contains(where: { now.timeIntervalSince(seen[$0.id] ?? now) < ActivityView.delay }) {
            DispatchQueue.main.asyncAfter(deadline: .now() + ActivityView.delay) { [weak self] in self?.draw() }
        }
    }

    /// A row per call that has run for a moment.
    private func draw() {
        guard let shown else { return }
        let now = Date()
        let calls = shown.beside.filter { now.timeIntervalSince(seen[$0.id] ?? now) >= ActivityView.delay }
        rows.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for call in calls { rows.addArrangedSubview(row(of: call)) }
        panel.isHidden = calls.isEmpty
        panel.superview?.addSubview(panel, positioned: .above, relativeTo: nil)
    }

    private func row(of call: gd_running) -> NSView {
        let spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.startAnimation(nil)
        let doing = NSTextField(labelWithString: text(call.doing))
        doing.setAccessibilityIdentifier("activity.doing")
        var parts: [NSView] = [spinner, doing]
        if let percent = progress(of: call)?.percent {
            let bar = NSProgressIndicator()
            bar.style = .bar
            bar.isIndeterminate = false
            bar.doubleValue = percent
            bar.widthAnchor.constraint(equalToConstant: 120).isActive = true
            parts.append(bar)
        }
        if call.cancellable != 0, call.cancelling == 0 {
            let core = self.core
            let id = call.id
            let cancel = ActionButton("Cancel", identifier: "activity.cancel") { core.cancel(id) }
            cancel.bezelStyle = .glass
            parts.append(cancel)
        }
        return GitDesk.row(parts)
    }
}
