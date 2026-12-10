// A window of a repository and what it shows: the main view at the bottom of its stack in the
// `shown` event, beside the sidebar of the repository's areas, under a unified toolbar, all drawn
// from the main view's entry in every event, a sheet for a dialog, a menu for a menu or a foldout,
// a popover for the diff settings and the options of the filter of the changed files, a glass
// overlay while the core waits for a blocking call of the window, and a glass pill with the calls
// of the window that run beside the user. The window is titled by the repository open, and by the
// core's "No Repository" while none is. The content runs under the toolbar; the chrome over it is
// glass. Its close button and ⌘W ask the core to close it; the core closes it
// (`Windows`, docs/adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).

import AppKit
import CGitDesk

/// A main view of the machine.
@MainActor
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

/// A dialog of the machine, as a sheet; a panel (the settings, About, the keyboard shortcuts) is
/// drawn as the window of its own it is (`PanelShell`).
@MainActor
protocol Sheet: AnyObject {
    var window: SheetWindow { get }
    func render(_ shown: Shown)
}

/// A popover of the machine: what it shows.
@MainActor
protocol PopoverContent: AnyObject {
    var view: NSView { get }
    func render(_ shown: Shown)
}

/// What `Windows` asks of a window of the shell: draw the window of an event, come to the front,
/// close and say what it shows.
@MainActor
protocol WindowShell: AnyObject {
    var core: Core { get }
    var window: NSWindow { get }
    /// The event the window rendered last, for the menu bar.
    var shown: Shown? { get }
    func render(_ shown: Shown)
    /// The core closed the window: it goes, its sheet first.
    func close()
}

@MainActor
final class Shell: NSObject, NSPopoverDelegate, NSWindowDelegate, NSMenuItemValidation, WindowShell {
    let core: Core
    let window: NSWindow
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
    /// The menu view that is open, and the menu that draws it, for the script that drives the app.
    private var menuView: gd_view_id?
    private(set) var openedMenu: NSMenu?
    /// The items of the menu of `menuView`, which a menu that follows what is typed into it draws
    /// again from each event.
    private var menuItems: Menus.Open?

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
        window.isReleasedWhenClosed = false
        // The core opens the windows a quit saved: the system restores none.
        window.isRestorable = false
        activity.place(in: content.detailHost)
        // Each window opens a little below and right of the one before it.
        window.center()
        window.setFrameTopLeftPoint(Shell.cascade.topLeft(of: window))
    }

    /// Where the next window opens: a little below and right of the last one opened.
    static let cascade = Cascade()

    /// The close button and ⌘W ask the core to close the window, which it takes on every view; the
    /// window stays until the event leaves it out (`Windows`).
    func windowShouldClose(_: NSWindow) -> Bool {
        if shown?.can(GD_ACTION_window_close) ?? true { core.send(gd_send_window_close) }
        return false
    }

    /// The core closed the window.
    func close() {
        closeSheet()
        closePopover()
        openedMenu?.cancelTracking()
        window.delegate = nil
        window.close()
    }

    /// A drag of the window's edge, before AppKit holds the window to the least widths of its panes:
    /// below the width of the three, the sidebar collapses, and it comes back as the window widens.
    func windowWillResize(_: NSWindow, to frameSize: NSSize) -> NSSize {
        content.fit(width: frameSize.width)
        return frameSize
    }

    /// The app became active again: the core reads the status of the window again, where it offers
    /// to.
    func activated() {
        if shown?.can(GD_ACTION_app_activated) == true { core.send(gd_send_app_activated) }
    }

    func render(_ shown: Shown) {
        self.shown = shown
        core.rendered(revision: shown.revision)
        if NSApp.keyWindow === window { MainMenu.render(shown) }
        draw(shown)
    }

    private func draw(_ shown: Shown) {
        // The main view and the toolbar over it are drawn from the main view's entry in every
        // event, under a dialog, a menu or a popover too: they show what its model says now, and
        // their controls what it offers now.
        let main = shown.drawing(shown.main)
        toolbar.render(shown, main: main)
        activity.render(shown)
        if menuView != shown.view { openedMenu?.cancelTracking() }
        if shown.view != popover?.view { closePopover() }
        if shown.view != closedByUser?.view { closedByUser = nil }
        renderMain(main)
        switch shown.kind {
        case GD_KIND_MAIN:
            closeSheet()
        case GD_KIND_MENU where Menus.draws(shown.view), GD_KIND_FOLDOUT where Menus.draws(shown.view):
            // A sheet under the menu stays open, drawn from its entry.
            if let dialog = shown.dialogUnder { showSheet(shown.drawing(dialog)) } else { closeSheet() }
            openMenu(shown)
        case GD_KIND_POPOVER where shown.view == GD_VIEW_DiffSettingsPopover,
             GD_KIND_POPOVER where shown.view == GD_VIEW_ChangesFilterPopover:
            if let dialog = shown.dialogUnder { showSheet(shown.drawing(dialog)) } else { closeSheet() }
            if let closed = closedByUser {
                // One the user closed stays closed while its dismiss is on its way. The click on
                // its own control that closed it opened it again in the core: the control closes
                // its popover, so that one is dismissed too.
                if closed.revision != shown.revision, shown.can(GD_ACTION_dismiss) {
                    closedByUser = (shown.view, shown.revision)
                    core.send(gd_send_dismiss)
                }
            } else {
                openPopover(shown)
            }
        default:
            showSheet(shown)
        }
        busy.show(shown, over: sheet?.sheet.window.contentView ?? content.view)
    }

    /// Shows the sheet of the dialog `dialog` draws, opening it where another or none is open.
    private func showSheet(_ dialog: Shown) {
        if sheet?.view != dialog.view {
            closeSheet()
            let next = Dialogs.make(dialog, core: core)
            sheet = (dialog.view, next)
            // The sheet is drawn and laid out before it shows, so that it opens at its size: one
            // that changes its size after it showed is seen changing, and moves the window it is on.
            next.render(dialog)
            next.window.layoutIfNeeded()
            window.beginSheet(next.window)
        } else {
            sheet?.sheet.render(dialog)
        }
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
        // A main view that lays itself out another way, as the issues on their board, puts its
        // views in the window again.
        if let screen { content.show(screen.screen.content) }
        window.title = RepositoryModel(main.main)?.repository ?? GD_TEXT_no_repository
    }

    /// Edit › Find › Search Issues: the focus goes to the search field of the issues, where they are
    /// shown.
    func focusSearch() {
        (screen?.screen as? IssuesScreen)?.focusSearch()
    }

    /// Edit › Find › Find…, where no text with a find bar of its own has the focus, as the window's
    /// delegate is last in the responder chain: the focus goes to the search field of the history,
    /// its text selected, while the history is shown and offers its search
    /// (docs/ux/macos-conventions.md, "A search field and a filter over a list"). The other items of
    /// Find have nothing to act on there.
    @objc func performTextFinderAction(_ sender: Any?) {
        guard findsHistory((sender as? NSValidatedUserInterfaceItem)?.tag) else { return }
        (screen?.screen as? HistoryScreen)?.focusSearch()
    }

    private func findsHistory(_ tag: Int?) -> Bool {
        tag == NSTextFinder.Action.showFindInterface.rawValue && screen?.screen is HistoryScreen
            && shown?.can(GD_ACTION_history_search) == true
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.action != #selector(performTextFinderAction(_:)) || findsHistory(item.tag)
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
        case GD_VIEW_ReflogView: return ReflogScreen(core: core)
        case GD_VIEW_FilesView: return FilesScreen(core: core)
        case GD_VIEW_IssuesView: return IssuesScreen(core: core)
        case GD_VIEW_StartErrorView: return StartErrorScreen(core: core)
        case GD_VIEW_MissingRepositoryView: return MissingRepositoryScreen(core: core)
        default: return UnbuiltScreen(view: view)
        }
    }

    // ---- menus and foldouts ----

    /// Opens the menu of a menu view or a foldout: where the pointer is, or under the control of
    /// the main view or of the toolbar that opened it; the main view's first, as the blank slate's
    /// button opens the list of repositories where the toolbar has no controls, and where the
    /// pointer is while the toolbar's control is in its overflow menu. Closing it without
    /// a choice dismisses the view. One that is open already is drawn again where its items follow
    /// what is typed into it, as the list of repositories follows its filter.
    private func openMenu(_ shown: Shown) {
        if menuView == shown.view {
            menuItems?.refresh?(shown)
            return
        }
        // The list of the branches to compare with opens under its button alone: while the button
        // is in the toolbar's overflow menu, whose item offers the branches as its submenu, Compare
        // to Branch shows the History and leaves the list closed. Where the History came in the
        // same event, the button joins the window as the toolbar lays its items out again.
        if shown.view == GD_VIEW_CompareListFoldout, toolbar.anchor(for: shown.view) == nil {
            window.layoutIfNeeded()
            if toolbar.anchor(for: shown.view) == nil {
                RunLoop.performOnMain {
                    if self.shown?.view == GD_VIEW_CompareListFoldout { self.core.send(gd_send_dismiss) }
                }
                return
            }
        }
        let menu = Menus.make(shown, core: core)
        menuView = shown.view
        menuItems = menu
        let anchor = screen?.screen.anchor(for: shown.view) ?? toolbar.anchor(for: shown.view)
        // The menu runs its own event loop until it closes. It is opened from the run loop, not
        // from a block of the main queue, which would hold up the core's events meanwhile.
        let view = shown.view
        RunLoop.performOnMain {
            self.openedMenu = menu.menu
            if let anchor {
                menu.menu.popUp(positioning: nil, at: NSPoint(x: 0, y: anchor.bounds.height + 6), in: anchor)
            } else {
                let at = self.content.view.convert(self.window.mouseLocationOutsideOfEventStream, from: nil)
                menu.menu.popUp(positioning: nil, at: at, in: self.content.view)
            }
            // A menu an item of this one asked for may be open already: it stays the one open.
            if self.openedMenu === menu.menu { self.openedMenu = nil }
            if self.menuView == view {
                self.menuView = nil
                self.menuItems = nil
            }
            // The action of a chosen item has run by now. A view the core has left needs no dismiss.
            if !menu.chosen, self.shown?.view == view { self.core.send(gd_send_dismiss) }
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
        closingPopover = open.popover
        open.popover.close()
    }

    /// The popover last closed, by the core or by a click outside it, until it is released: it is
    /// shown until its animation of closing ends.
    private weak var closingPopover: NSPopover?

    /// Whether a popover is still closing, for the script that drives the app: its click waits for
    /// that, as it waits for a sheet that is still closing.
    var popoverClosing: Bool {
        closingPopover?.isShown == true
    }

    func popoverWillClose(_ notification: Notification) {
        closingPopover = notification.object as? NSPopover
    }

    /// The popover the user closed, with the revision of the event it showed in, while the core
    /// may still show it: it is not opened again until an event shows another view on top.
    private var closedByUser: (view: gd_view_id, revision: UInt64)?

    /// The user closed the popover: the view is dismissed, if it is still the one shown. A click
    /// that closed it may be on a control of the view under it, which the platform lets through:
    /// its action goes as the mouse goes up, and the core takes it there, closing the popover first
    /// (uim's docs/shells.md, section 7). So the dismiss waits until the run loop is back from
    /// tracking the click; where the click's action closed the popover meanwhile, the core refuses
    /// it as stale.
    func popoverDidClose(_: Notification) {
        guard let closed = popover else { return }
        popover = nil
        if let shown { closedByUser = (closed.view, shown.revision) }
        RunLoop.performOnMain(inModes: [.default]) {
            guard self.shown?.view == closed.view, self.shown?.can(GD_ACTION_dismiss) == true else { return }
            self.core.send(gd_send_dismiss)
        }
    }

    /// The popover that is open, for the script that drives the app.
    var openedPopover: NSPopover? {
        popover?.popover
    }

}

/// Where the next window opens: each a little below and right of the one opened before it, as
/// AppKit cascades the windows of a document.
@MainActor
final class Cascade {
    private var last: NSPoint?

    func topLeft(of window: NSWindow) -> NSPoint {
        let at = window.cascadeTopLeft(from: last ?? .zero)
        last = at
        return at
    }
}

/// Covers a view while the core waits for a blocking call: glass in the middle that says what
/// it is doing and, once its effect reports progress, the phase and the percent, with Cancel
/// where the call can be cancelled, disabled while it is being cancelled.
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
        // Cancel shows disabled while the call is being cancelled: the click was taken.
        let blocking = shown.cancellableBlocking
        call = blocking?.id
        cancel.isHidden = blocking == nil
        cancel.isEnabled = blocking?.cancelling == 0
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
@MainActor
final class ActivityView {
    private let core: Core
    private let rows = column([], spacing: 6)
    private let panel: GlassPanel
    /// The calls of the last event, by id, and since when this view has seen each.
    private var seen: [UInt64: Date] = [:]
    /// The row of each call drawn, by its id.
    private var made: [UInt64: CallRow] = [:]
    private var shown: Shown?
    private static let delay = 0.4

    init(core: Core) {
        self.core = core
        panel = GlassPanel(rows, shape: .capsule, padding: NSEdgeInsets(top: 8, left: 14, bottom: 8, right: 14))
        panel.setAccessibilityIdentifier("activity")
        // The glass sizes its content to itself and has no size of its own: the pill takes its
        // size from the rows and its padding.
        NSLayoutConstraint.activate([
            panel.widthAnchor.constraint(equalTo: rows.widthAnchor, constant: 28),
            panel.heightAnchor.constraint(equalTo: rows.heightAnchor, constant: 16),
        ])
    }

    /// The view the pill floats in while a call shows.
    private weak var parent: NSView?

    /// Floats the pill at the bottom of `parent`, the detail's pane, in the middle, while a call
    /// shows.
    func place(in parent: NSView) {
        self.parent = parent
        panel.translatesAutoresizingMaskIntoConstraints = false
        panel.widthAnchor.constraint(lessThanOrEqualToConstant: 460).isActive = true
        draw()
    }

    /// The pill in its parent, over what else it holds, while a call shows, and out of it while
    /// none does: glass that is hidden is still drawn into a picture of the window.
    private func show(_ shows: Bool) {
        guard shows, let parent else { return panel.removeFromSuperview() }
        if panel.superview !== parent {
            parent.addSubview(panel)
            NSLayoutConstraint.activate([
                panel.centerXAnchor.constraint(equalTo: parent.centerXAnchor),
                panel.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -14),
            ])
        } else if parent.subviews.last !== panel {
            parent.addSubview(panel, positioned: .above, relativeTo: nil)
        }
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

    /// A row per call that has run for a moment: the row of a call made once, and drawn from each
    /// event.
    private func draw() {
        guard let shown else { return }
        let now = Date()
        let calls = shown.beside.filter { now.timeIntervalSince(seen[$0.id] ?? now) >= ActivityView.delay }
        let ids = calls.map(\.id)
        made = made.filter { ids.contains($0.key) }
        for call in calls {
            let row = made[call.id] ?? CallRow(core: core, id: call.id)
            made[call.id] = row
            row.show(call)
        }
        let views = ids.compactMap { made[$0]?.view }
        if rows.arrangedSubviews != views {
            rows.arrangedSubviews.forEach { $0.removeFromSuperview() }
            for view in views { rows.addArrangedSubview(view) }
        }
        show(!calls.isEmpty)
    }

    /// The row of a call: what it is doing, its progress where its effect reported a percent, and
    /// Cancel while it can be cancelled, disabled while it is being cancelled.
    @MainActor
    private final class CallRow {
        let view: NSStackView
        private let doing = NSTextField(labelWithString: "")
        private let bar = NSProgressIndicator()
        private let cancel: ActionButton

        init(core: Core, id: UInt64) {
            let spinner = NSProgressIndicator()
            spinner.style = .spinning
            spinner.controlSize = .small
            spinner.startAnimation(nil)
            doing.setAccessibilityIdentifier("activity.doing")
            bar.style = .bar
            bar.isIndeterminate = false
            bar.widthAnchor.constraint(equalToConstant: 120).isActive = true
            cancel = ActionButton("Cancel", identifier: "activity.cancel") { core.cancel(id) }
            cancel.bezelStyle = .glass
            view = GitDesk.row([spinner, doing, bar, cancel])
        }

        func show(_ call: gd_running) {
            let said = text(call.doing)
            if doing.stringValue != said { doing.stringValue = said }
            let percent = progress(of: call)?.percent
            bar.isHidden = percent == nil
            if let percent, bar.doubleValue != percent { bar.doubleValue = percent }
            cancel.isHidden = call.cancellable == 0
            cancel.isEnabled = call.cancelling == 0
        }
    }
}
