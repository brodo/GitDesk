// The window's content: while a repository is open, the sidebar of its areas at the window's full
// height, the list and the detail, the three items of an `NSSplitViewController`; while none is,
// the main view alone, which fills the window
// (docs/adr/0213-the-main-window-has-a-sidebar-that-navigates-and-three-panes.md). The sidebar
// collapses below the width of the three panes at their least, and comes back as the window
// widens unless the user hid it. Whether the user hid it and the widths of the sidebar and the
// list are kept in the user defaults as the user leaves them, and neither kept nor read while a
// UI script drives the app.

import AppKit
import CGitDesk

/// What a main view puts in the window: the whole of it, or a list and a detail beside the
/// sidebar, with the least width of each.
enum ScreenContent {
    case whole(NSView)
    case panes(list: NSView, detail: NSView, leastList: CGFloat = 260, leastDetail: CGFloat = 360)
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
    private var sidebarWidth: CGFloat = 200
    private var listWidth: CGFloat = 320
    /// The user hid the sidebar.
    private var hidden = false
    /// The shell collapsed the sidebar, as the window is narrower than the three panes.
    private var narrowed = false
    /// Where the user defaults keep what the user left: none while a UI script drives the app.
    private let keeps = ProcessInfo.processInfo.environment["GITDESK_UI_SCRIPT"] == nil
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
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// The window shows the sidebar and the panes.
    private var paned: Bool {
        splitViewItems.count == 3
    }

    /// Puts the views of a main view in the window: the list and the detail beside the sidebar,
    /// or the whole view alone.
    func show(_ content: ScreenContent) {
        shownViews.forEach { $0.removeFromSuperview() }
        switch content {
        case .whole(let view):
            if paned { splitViewItems = [detailItem] }
            detailItem.minimumThickness = 0
            put(view, in: detailHost)
            shownViews = [view]
        case let .panes(list, detail, leastList, leastDetail):
            if !paned {
                splitViewItems = [sidebarItem, listItem, detailItem]
                sidebarItem.isCollapsed = hidden || narrowed
                placing = true
            }
            // The sidebar collapses before the panes take least widths the window has no room for.
            fit(width: view.window?.frame.width ?? 1100, leastList: leastList, leastDetail: leastDetail)
            listItem.minimumThickness = leastList
            detailItem.minimumThickness = leastDetail
            put(list, in: listHost)
            put(detail, in: detailHost)
            shownViews = [list, detail]
        }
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
        fit(width: width, leastList: listItem.minimumThickness, leastDetail: detailItem.minimumThickness)
    }

    private func fit(width: CGFloat, leastList: CGFloat, leastDetail: CGFloat) {
        guard paned else { return }
        let panes = leastList + leastDetail + 2 * splitView.dividerThickness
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

    /// The split view was laid out: the first time with the panes, they take the widths they begin
    /// with.
    private func place() {
        guard placing, paned, splitView.bounds.width > 0, listHost.frame.height > 0 else { return }
        // AppKit begins the panes at their least widths: they begin where the user left them.
        placing = false
        // Once this layout is done: a position set while the split view lays out doesn't hold.
        DispatchQueue.main.async { [self] in
            if !sidebarItem.isCollapsed { splitView.setPosition(sidebarWidth, ofDividerAt: 0) }
            splitView.layoutSubtreeIfNeeded()
            let listStart = splitView.arrangedSubviews.count == 3 ? splitView.arrangedSubviews[1].frame.minX : 0
            splitView.setPosition(listStart + listWidth, ofDividerAt: 1)
        }
    }

    /// The button of the toolbar, the item of the View menu and ⌃⌘S: the user hides or shows the
    /// sidebar.
    override func toggleSidebar(_ sender: Any?) {
        guard paned else { return }
        hidden = !sidebarItem.isCollapsed
        narrowed = false
        if keeps { UserDefaults.standard.set(hidden, forKey: WindowContent.hiddenKey) }
        super.toggleSidebar(sender)
    }

    /// Show Sidebar or Hide Sidebar, as the sidebar is; disabled while no repository is open.
    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        guard item.action == #selector(toggleSidebar(_:)) else { return super.validateUserInterfaceItem(item) }
        (item as? NSMenuItem)?.title = sidebarItem.isCollapsed || !paned ? "Show Sidebar" : "Hide Sidebar"
        return paned
    }

    /// A drag of a divider ended: the widths of the sidebar and the list are kept as the user left
    /// them.
    private func keep() {
        guard paned else { return }
        if !sidebarItem.isCollapsed, sidebar.view.frame.width > 0 { sidebarWidth = sidebar.view.frame.width }
        if listHost.frame.width > 0 { listWidth = listHost.frame.width }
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

/// The sidebar: a row for each area of the repository the model of the main view lists, with its
/// symbol, its title and its badge, the area shown selected. Selecting a row sends `area.select`.
final class Sidebar: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate {
    private let core: Core
    private let outline = NSOutlineView()
    /// The main view drawn: which rows it lists, and whether `area.select` is offered.
    private var shown: Shown?
    private var areas: [gd_AreaItem] = []
    /// A row's item, one object per area, as an outline view needs.
    private var rows: [UInt32: Row] = [:]
    /// The selection is being set from an event, not by the user.
    private var applying = false

    private final class Row {
        let area: gd_Area
        init(_ area: gd_Area) {
            self.area = area
        }
    }

    init(core: Core) {
        self.core = core
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    override func loadView() {
        let column = NSTableColumn(identifier: .init("area"))
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.headerView = nil
        outline.style = .sourceList
        // The rows' size follows the sidebar icon size of the system's settings.
        outline.rowSizeStyle = .default
        outline.floatsGroupRows = false
        outline.allowsEmptySelection = true
        outline.dataSource = self
        outline.delegate = self
        outline.setAccessibilityIdentifier("sidebar")
        let scroll = NSScrollView()
        scroll.documentView = outline
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        view = scroll
    }

    /// The name of an area in the identifiers of its row: `sidebar.<name>`.
    static func name(_ area: gd_Area) -> String {
        switch area {
        case GD_Area_history: "history"
        case GD_Area_stash: "stash"
        default: "changes"
        }
    }

    private static func symbol(_ area: gd_Area) -> String {
        switch area {
        case GD_Area_history: "clock"
        case GD_Area_stash: "archivebox"
        default: "pencil.and.list.clipboard"
        }
    }

    private static func help(_ area: gd_Area) -> String {
        switch area {
        case GD_Area_history: GD_TEXT_history_help
        case GD_Area_stash: GD_TEXT_stash_help
        default: GD_TEXT_changes_help
        }
    }

    /// Draws the rows of the sidebar of the main view `main` draws, as its model lists them.
    func render(_ main: Shown) {
        shown = main
        let entry = main.main
        let sidebar = gd_model_ChangesView(entry)?.pointee.sidebar ?? gd_model_HistoryView(entry)?.pointee.sidebar
            ?? gd_model_StashView(entry)?.pointee.sidebar
        let given = sidebar.map { Array(list($0.areas, $0.areas_len)) } ?? []
        let same = given.map { ($0.area, optional($0.has_badge, $0.badge)) }
            .elementsEqual(areas.map { ($0.area, optional($0.has_badge, $0.badge)) }) { $0 == $1 }
        areas = given
        applying = true
        if !same { outline.reloadData() }
        if let selected = areas.firstIndex(where: { $0.selected != 0 }) {
            outline.selectRowIndexes([selected], byExtendingSelection: false)
        } else {
            outline.deselectAll(nil)
        }
        applying = false
        outline.isEnabled = main.can(GD_ACTION_area_select)
    }

    func outlineView(_: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        item == nil ? areas.count : 0
    }

    func outlineView(_: NSOutlineView, child index: Int, ofItem _: Any?) -> Any {
        let area = areas[index].area
        if let row = rows[area.rawValue] { return row }
        let row = Row(area)
        rows[area.rawValue] = row
        return row
    }

    func outlineView(_: NSOutlineView, isItemExpandable _: Any) -> Bool {
        false
    }

    func outlineView(_ outline: NSOutlineView, viewFor _: NSTableColumn?, item: Any) -> NSView? {
        guard let row = item as? Row, let area = areas.first(where: { $0.area == row.area }) else { return nil }
        let cell = outline.makeView(withIdentifier: AreaCell.id, owner: nil) as? AreaCell ?? AreaCell()
        cell.show(title: text(gd_Area_text(area.area)), badge: optional(area.has_badge, area.badge),
                  symbol: Sidebar.symbol(area.area), help: Sidebar.help(area.area),
                  identifier: "sidebar.\(Sidebar.name(area.area))")
        return cell
    }

    func outlineViewSelectionDidChange(_: Notification) {
        guard !applying else { return }
        let index = outline.selectedRow
        guard index >= 0, index < areas.count else { return }
        let picked = areas[index]
        if picked.selected == 0, shown?.can(GD_ACTION_area_select) == true {
            core.select(area: picked.area)
        } else if let selected = areas.firstIndex(where: { $0.selected != 0 }) {
            // The area shown stays selected until an event says otherwise.
            applying = true
            outline.selectRowIndexes([selected], byExtendingSelection: false)
            applying = false
        }
    }
}

/// A row of the sidebar: the area's symbol, in the accent color, its title, and its badge.
private final class AreaCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("area")
    private let badge = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        identifier = AreaCell.id
        let image = NSImageView()
        let title = NSTextField(labelWithString: "")
        title.lineBreakMode = .byTruncatingTail
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        badge.textColor = .secondaryLabelColor
        badge.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        badge.setContentHuggingPriority(.required, for: .horizontal)
        badge.setContentCompressionResistancePriority(.required, for: .horizontal)
        imageView = image
        textField = title
        for part in [image, title, badge] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        NSLayoutConstraint.activate([
            image.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            image.centerYAnchor.constraint(equalTo: centerYAnchor),
            image.widthAnchor.constraint(equalToConstant: 20),
            title.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 6),
            title.centerYAnchor.constraint(equalTo: centerYAnchor),
            badge.leadingAnchor.constraint(greaterThanOrEqualTo: title.trailingAnchor, constant: 6),
            badge.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            badge.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    func show(title: String, badge said: String?, symbol: String, help: String, identifier: String) {
        imageView?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        textField?.stringValue = title
        badge.stringValue = said ?? ""
        badge.isHidden = said == nil
        toolTip = help
        setAccessibilityIdentifier(identifier)
        badge.setAccessibilityIdentifier("\(identifier).badge")
    }
}
