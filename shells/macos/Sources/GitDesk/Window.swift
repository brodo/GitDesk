// The window's content: while a repository is open, the sidebar of its areas and its branches at the window's full
// height, the list and the detail, the three items of an `NSSplitViewController`, or beside the
// sidebar one pane that fills the rest, as the board of the issues does; while none is,
// the main view alone, which fills the window
// (docs/adr/index.md#0213). The sidebar
// collapses below the width of the three panes at their least, and comes back as the window
// widens unless the user hid it. Whether the user hid it and the widths of the sidebar and the
// list are kept in the user defaults as the user leaves them, and neither kept nor read while a
// UI script drives the app.

import AppKit
import CGitDesk

/// What a main view puts in the window: the whole of it, a list and a detail beside the sidebar,
/// with the least width of each, or one pane beside the sidebar, which fills the rest of the
/// window, with its least width.
enum ScreenContent {
    case whole(NSView)
    case panes(list: NSView, detail: NSView, leastList: CGFloat = 260, leastDetail: CGFloat = 360)
    case wide(NSView, least: CGFloat)

    /// The views it puts in the window.
    var views: [NSView] {
        switch self {
        case .whole(let view), .wide(let view, _): [view]
        case let .panes(list, detail, _, _): [list, detail]
        }
    }
}

final class WindowContent: NSSplitViewController {
    let sidebar: Sidebar
    private let sidebarItem: NSSplitViewItem
    private let listItem: NSSplitViewItem
    private let detailItem: NSSplitViewItem
    private let listHost = NSView()
    /// The pane of the detail, which a main view of no repository fills alone.
    let detailHost = NSView()
    /// The views of the main view shown, in the hosts.
    private var shownViews: [NSView] = []
    /// The widths the sidebar and the list begin with, set once the panes are laid out.
    private var placing = true
    /// The panes have the widths they begin with.
    private(set) var placed = false
    private var sidebarWidth: CGFloat = 200
    private var listWidth: CGFloat = 320
    /// The user hid the sidebar.
    private var hidden = false
    /// The shell collapsed the sidebar, as the window is narrower than the three panes.
    private var narrowed = false
    /// Where the user defaults keep what the user left: none while a UI script drives the app.
    private let keeps = !UIScript.drives
    private static let hiddenKey = "sidebar.hidden"
    private static let widthsKey = "panes.widths"
    private static let sidebarLeast: CGFloat = 180

    init(core: Core) {
        sidebar = Sidebar(core: core)
        sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
        let list = NSViewController()
        list.view = listHost
        listItem = NSSplitViewItem(contentListWithViewController: list)
        let detail = NSViewController()
        detail.view = detailHost
        detailItem = NSSplitViewItem(viewController: detail)
        super.init(nibName: nil, bundle: nil)
        if keeps {
            hidden = UserDefaults.standard.bool(forKey: WindowContent.hiddenKey)
            if let kept = UserDefaults.standard.array(forKey: WindowContent.widthsKey) as? [Double], kept.count == 2 {
                sidebarWidth = CGFloat(kept[0])
                listWidth = CGFloat(kept[1])
            }
        }
        let split = DraggedSplitView()
        split.isVertical = true
        split.dividerStyle = .thin
        split.dragged = { [unowned self] in keep() }
        split.laidOut = { [unowned self] in place() }
        splitView = split
        sidebarItem.minimumThickness = WindowContent.sidebarLeast
        sidebarItem.maximumThickness = 280
        // The shell collapses the sidebar as the window narrows, by `fit`.
        sidebarItem.canCollapseFromWindowResize = false
        sidebarItem.isCollapsed = hidden
        listItem.maximumThickness = 480
        // The sidebar and the list keep their widths as the window resizes; the detail takes the change.
        sidebarItem.holdingPriority = .init(261)
        listItem.holdingPriority = .init(260)
        detailItem.holdingPriority = .init(250)
        splitViewItems = [detailItem]
        // The list gets its frame after the split view was laid out with the panes.
        listHost.postsFrameChangedNotifications = true
        // By selector: the observer goes with the content.
        NotificationCenter.default.addObserver(
            self, selector: #selector(listFramed), name: NSView.frameDidChangeNotification, object: listHost)
    }

    @objc private func listFramed() {
        place()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// The window shows the sidebar, the list and the detail.
    private var paned: Bool {
        splitViewItems.count == 3
    }

    /// The window shows the sidebar beside its content: the list and the detail, or one pane.
    private var sided: Bool {
        splitViewItems.first === sidebarItem
    }

    /// The least width of what stands beside the sidebar, its dividers included.
    private var leastPanes: CGFloat = 0

    /// Puts the views of a main view in the window: the list and the detail beside the sidebar,
    /// one pane beside it, or the whole view alone. The views shown already stay where they are,
    /// with the focus.
    func show(_ content: ScreenContent) {
        if shownViews.elementsEqual(content.views, by: ===) { return }
        // A view a main view has put elsewhere since, such as the detail of the issues beside
        // their board, stays there.
        for view in shownViews where view.superview === listHost || view.superview === detailHost {
            view.removeFromSuperview()
        }
        switch content {
        case .whole(let view):
            if sided { splitViewItems = [detailItem] }
            detailItem.minimumThickness = 0
            put(view, in: detailHost)
            shownViews = [view]
        case let .panes(list, detail, leastList, leastDetail):
            if !paned { side([sidebarItem, listItem, detailItem]) }
            // The sidebar collapses before the panes take least widths the window has no room for.
            leastPanes = leastList + leastDetail + 2 * splitView.dividerThickness
            fit(width: view.window?.frame.width ?? 1100)
            listItem.minimumThickness = leastList
            detailItem.minimumThickness = leastDetail
            put(list, in: listHost)
            put(detail, in: detailHost)
            shownViews = [list, detail]
        case let .wide(pane, least):
            if splitViewItems.count != 2 { side([sidebarItem, detailItem]) }
            leastPanes = least + splitView.dividerThickness
            fit(width: view.window?.frame.width ?? 1100)
            detailItem.minimumThickness = least
            put(pane, in: detailHost)
            shownViews = [pane]
        }
    }

    /// The sidebar and `items` beside it, which take the widths they begin with once laid out.
    private func side(_ items: [NSSplitViewItem]) {
        splitViewItems = items
        sidebarItem.isCollapsed = hidden || narrowed
        placing = true
        placed = false
    }

    private func put(_ view: NSView, in host: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(view, positioned: .below, relativeTo: nil)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            view.topAnchor.constraint(equalTo: host.topAnchor),
            view.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
    }

    /// The window is to be `width` points wide: below the width of the three panes at their least
    /// the sidebar collapses, and it comes back once the window has room for it at the width it
    /// had, unless the user hid it.
    func fit(width: CGFloat) {
        guard sided else { return }
        let panes = leastPanes
        if !sidebarItem.isCollapsed, width < WindowContent.sidebarLeast + panes {
            let shown = sidebar.view.frame.width
            if shown >= WindowContent.sidebarLeast { sidebarWidth = shown }
            narrowed = true
            sidebarItem.isCollapsed = true
        } else if narrowed, width >= sidebarWidth + panes {
            narrowed = false
            if !hidden { sidebarItem.isCollapsed = false }
        }
    }

    /// The split view was laid out, or the list got its frame: the first time with the panes, they
    /// take the widths they begin with.
    private func place() {
        guard placing, sided, splitView.bounds.width > 0, (paned ? listHost : detailHost).frame.height > 0 else {
            return
        }
        // AppKit begins the panes at their least widths: they begin where the user left them.
        placing = false
        // Once this layout is done: a position set while the split view lays out doesn't hold.
        DispatchQueue.main.async { [self] in
            if !sidebarItem.isCollapsed { splitView.setPosition(sidebarWidth, ofDividerAt: 0) }
            if paned {
                splitView.layoutSubtreeIfNeeded()
                let listStart = splitView.arrangedSubviews.count == 3 ? splitView.arrangedSubviews[1].frame.minX : 0
                splitView.setPosition(listStart + listWidth, ofDividerAt: 1)
            }
            placed = true
        }
    }

    /// The button of the toolbar, the item of the View menu and ⌃⌘S: the user hides or shows the
    /// sidebar.
    override func toggleSidebar(_ sender: Any?) {
        guard sided else { return }
        hidden = !sidebarItem.isCollapsed
        narrowed = false
        if keeps { UserDefaults.standard.set(hidden, forKey: WindowContent.hiddenKey) }
        super.toggleSidebar(sender)
    }

    /// Show Sidebar or Hide Sidebar, as the sidebar is; disabled while no repository is open.
    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        guard item.action == #selector(toggleSidebar(_:)) else { return super.validateUserInterfaceItem(item) }
        (item as? NSMenuItem)?.title = sidebarItem.isCollapsed || !sided ? "Show Sidebar" : "Hide Sidebar"
        return sided
    }

    /// A drag of a divider ended: the widths of the sidebar and the list are kept as the user left
    /// them.
    private func keep() {
        guard sided else { return }
        if !sidebarItem.isCollapsed, sidebar.view.frame.width > 0 { sidebarWidth = sidebar.view.frame.width }
        if paned, listHost.frame.width > 0 { listWidth = listHost.frame.width }
        if keeps {
            UserDefaults.standard.set([Double(sidebarWidth), Double(listWidth)], forKey: WindowContent.widthsKey)
        }
    }
}

/// The split view of the window, which says when it was laid out and when a drag of a divider ends.
private final class DraggedSplitView: NSSplitView {
    var dragged: () -> Void = {}
    var laidOut: () -> Void = {}

    override func layout() {
        super.layout()
        laidOut()
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        dragged()
    }
}
