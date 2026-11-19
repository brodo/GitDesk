// The window's content: while a repository is open, the sidebar of its areas and its branches at the window's full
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
    /// The panes have the widths they begin with.
    private(set) var placed = false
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
        // The list gets its frame after the split view was laid out with the panes.
        listHost.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: listHost,
                                               queue: nil) { [unowned self] _ in place() }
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
                placed = false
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

    /// The split view was laid out, or the list got its frame: the first time with the panes, they
    /// take the widths they begin with.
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
            placed = true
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
/// symbol, its title and its badge; then the group Branches, the local branches as the core's
/// tree, its folders with disclosure triangles. The area shown or the branch shown is selected.
/// Selecting an area's row sends `area.select`, a branch's `branch.show`; a double click on a
/// branch sends `branch.checkout`, a right click `branch.contextMenu`, each with the branch the
/// core names the row by. A click on a folder opens or closes it, with Option everything under
/// it; which folders are open is the sidebar's own, kept by the row's id
/// (docs/adr/0215-the-sidebar-lists-the-branches-as-a-tree-and-selecting-one-shows-its-history.md).
final class Sidebar: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate {
    private let core: Core
    private let outline = Outline()
    /// The main view drawn: which rows it lists, and which actions are offered.
    private var shown: Shown?
    private var areas: [gd_AreaItem] = []
    /// The rows of the group Branches, as the model lists them.
    private var branches: [BranchEntry] = []
    /// The rows each row holds, by its index in `branches`, and those at the top under nil.
    private var held: [Int?: [Int]] = [:]
    /// A row's item, one object per area, per branch or folder by its id, and one for the group,
    /// kept between events as an outline view needs.
    private var rows: [UInt32: Row] = [:]
    private var nodes: [String: Node] = [:]
    private let group = Group()
    /// The folders that are open, by their id.
    private var expanded: Set<String> = []
    /// The branch checked out and the one selected when they were last drawn: a folder that
    /// holds either opens as it comes into the tree.
    private var marked: [String] = []
    /// The selection or the folders open are being set from an event, not by the user.
    private var applying = false

    private final class Row {
        let area: gd_Area
        init(_ area: gd_Area) {
            self.area = area
        }
    }

    /// The row of a branch or a folder: its id, the full ref the core names it by.
    private final class Node {
        let id: String
        init(_ id: String) {
            self.id = id
        }
    }

    /// The group's header.
    private final class Group {}

    /// A row of `gd_BranchRow`, read out of the event.
    private struct BranchEntry: Equatable {
        let kind: gd_BranchRowKind
        let id: String
        let name: String
        let parent: Int?
        let branch: String?
        let current: Bool
        let isDefault: Bool
        let published: Bool
        let worktree: String?
        let selected: Bool

        init(_ row: gd_BranchRow) {
            kind = row.kind
            id = text(row.id)
            name = text(row.name)
            parent = optional(row.has_parent, row.parent).map(Int.init)
            branch = optional(row.has_branch, row.branch)
            current = row.current != 0
            isDefault = row.isDefault != 0
            published = row.published != 0
            worktree = optional(row.has_worktree, row.worktree)
            selected = row.selected != 0
        }
    }

    /// The outline, which says which row a right click is on.
    private final class Outline: NSOutlineView {
        var asked: (Int) -> Void = { _ in }

        override func menu(for event: NSEvent) -> NSMenu? {
            asked(row(at: convert(event.locationInWindow, from: nil)))
            return nil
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
        outline.allowsTypeSelect = true
        outline.dataSource = self
        outline.delegate = self
        outline.target = self
        outline.action = #selector(clicked)
        outline.doubleAction = #selector(doubleClicked)
        outline.asked = { [unowned self] row in contextMenu(row) }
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
        let givenBranches = sidebar.map { list($0.branches, $0.branches_len).map(BranchEntry.init) } ?? []
        let same = given.map { ($0.area, optional($0.has_badge, $0.badge)) }
            .elementsEqual(areas.map { ($0.area, optional($0.has_badge, $0.badge)) }) { $0 == $1 }
            && givenBranches == branches
        areas = given
        branches = givenBranches
        held = Dictionary(grouping: branches.indices, by: { branches[$0].parent })
        applying = true
        if !same {
            outline.reloadData()
            open()
        }
        select()
        applying = false
        outline.isEnabled = main.can(GD_ACTION_area_select) || main.can(GD_ACTION_branch_show)
    }

    /// Opens the group, the folders the user left open, and those that hold the branch checked out
    /// or the one selected where it is new in the tree.
    private func open() {
        guard !branches.isEmpty else { return }
        outline.expandItem(group)
        for row in branches where (row.current || row.selected) && !marked.contains(row.id) {
            var parent = row.parent
            while let folder = parent {
                expanded.insert(branches[folder].id)
                parent = branches[folder].parent
            }
        }
        marked = branches.filter { $0.current || $0.selected }.map(\.id)
        let folders = branches.filter { $0.kind == GD_BranchRowKind_folder }
        expanded.formIntersection(folders.map(\.id))
        // A folder before what it holds, as the model lists them, where the folders over it are open.
        var opened: Set<String> = []
        for row in folders where expanded.contains(row.id) {
            if let parent = row.parent, !opened.contains(branches[parent].id) { continue }
            outline.expandItem(node(row.id))
            opened.insert(row.id)
        }
    }

    /// Selects the row of the area shown or of the branch shown, as the model says.
    private func select() {
        if let area = areas.first(where: { $0.selected != 0 }), let row = rows[area.area.rawValue] {
            outline.selectRowIndexes([outline.row(forItem: row)], byExtendingSelection: false)
        } else if let branch = branches.first(where: { $0.selected }), let node = nodes[branch.id],
                  outline.row(forItem: node) >= 0 {
            outline.selectRowIndexes([outline.row(forItem: node)], byExtendingSelection: false)
        } else {
            outline.deselectAll(nil)
        }
    }

    private func node(_ id: String) -> Node {
        if let node = nodes[id] { return node }
        let node = Node(id)
        nodes[id] = node
        return node
    }

    private func entry(of item: Any?) -> BranchEntry? {
        guard let node = item as? Node else { return nil }
        return branches.first { $0.id == node.id }
    }

    /// The rows under `item`: the areas and the group at the top, the group's rows at the top of
    /// the tree, and a folder's own.
    private func rowsUnder(_ item: Any?) -> [Any] {
        if item == nil {
            let areaRows: [Any] = areas.map { area in
                if let row = rows[area.area.rawValue] { return row }
                let row = Row(area.area)
                rows[area.area.rawValue] = row
                return row
            }
            return branches.isEmpty ? areaRows : areaRows + [group]
        }
        let under: [Int]
        if item is Group {
            under = held[nil] ?? []
        } else if let node = item as? Node, let index = branches.firstIndex(where: { $0.id == node.id }) {
            under = held[index] ?? []
        } else {
            under = []
        }
        return under.map { node(branches[$0].id) }
    }

    func outlineView(_: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        rowsUnder(item).count
    }

    func outlineView(_: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        rowsUnder(item)[index]
    }

    func outlineView(_: NSOutlineView, isItemExpandable item: Any) -> Bool {
        item is Group || entry(of: item)?.kind == GD_BranchRowKind_folder
    }

    func outlineView(_: NSOutlineView, isGroupItem item: Any) -> Bool {
        item is Group
    }

    /// The group is always open: it has no triangle, and doesn't close.
    func outlineView(_: NSOutlineView, shouldShowOutlineCellForItem item: Any) -> Bool {
        !(item is Group)
    }

    func outlineView(_: NSOutlineView, shouldCollapseItem item: Any) -> Bool {
        !(item is Group)
    }

    /// An area and a branch are selected; the group and a folder are not.
    func outlineView(_: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        item is Row || entry(of: item)?.kind == GD_BranchRowKind_branch
    }

    func outlineView(_: NSOutlineView, typeSelectStringFor _: NSTableColumn?, item: Any) -> String? {
        if let row = item as? Row { return text(gd_Area_text(row.area)) }
        guard let entry = entry(of: item), entry.kind == GD_BranchRowKind_branch else { return nil }
        return entry.name
    }

    func outlineView(_ outline: NSOutlineView, viewFor _: NSTableColumn?, item: Any) -> NSView? {
        if item is Group {
            let cell = outline.makeView(withIdentifier: GroupCell.id, owner: nil) as? GroupCell ?? GroupCell()
            cell.textField?.stringValue = GD_TEXT_branches
            return cell
        }
        if let entry = entry(of: item) {
            let cell = outline.makeView(withIdentifier: BranchCell.id, owner: nil) as? BranchCell ?? BranchCell()
            cell.show(entry.kind == GD_BranchRowKind_folder ? "folder" : "arrow.triangle.branch", title: entry.name,
                      help: entry.branch, current: entry.current,
                      marks: [entry.isDefault ? ("default", GD_TEXT_default_branch) : nil,
                              entry.published ? nil : ("notPublished", GD_TEXT_not_published),
                              entry.worktree.map { ("worktree", $0) }].compactMap { $0 },
                      identifier: "sidebar.\(entry.id)")
            return cell
        }
        guard let row = item as? Row, let area = areas.first(where: { $0.area == row.area }) else { return nil }
        let cell = outline.makeView(withIdentifier: AreaCell.id, owner: nil) as? AreaCell ?? AreaCell()
        cell.show(title: text(gd_Area_text(area.area)), badge: optional(area.has_badge, area.badge),
                  symbol: Sidebar.symbol(area.area), help: Sidebar.help(area.area),
                  identifier: "sidebar.\(Sidebar.name(area.area))")
        return cell
    }

    func outlineViewSelectionDidChange(_: Notification) {
        guard !applying else { return }
        let item = outline.item(atRow: outline.selectedRow)
        if let row = item as? Row, let picked = areas.first(where: { $0.area == row.area }), picked.selected == 0,
           shown?.can(GD_ACTION_area_select) == true {
            core.select(area: picked.area)
        } else if let picked = entry(of: item), let branch = picked.branch, !picked.selected,
                  shown?.can(GD_ACTION_branch_show) == true {
            core.send(branch: branch, gd_send_branch_show)
        } else {
            // What is shown stays selected until an event says otherwise.
            applying = true
            select()
            applying = false
        }
    }

    func outlineViewItemDidExpand(_ notification: Notification) {
        if !applying, let node = notification.userInfo?["NSObject"] as? Node { expanded.insert(node.id) }
    }

    func outlineViewItemDidCollapse(_ notification: Notification) {
        if !applying, let node = notification.userInfo?["NSObject"] as? Node { expanded.remove(node.id) }
    }

    /// A click on a folder's row, not on its triangle, which opens or closes it by itself: opens or
    /// closes the folder, and with Option everything under it.
    @objc private func clicked() {
        let row = outline.clickedRow
        guard row >= 0, let item = outline.item(atRow: row), entry(of: item)?.kind == GD_BranchRowKind_folder else {
            return
        }
        if let event = NSApp.currentEvent,
           outline.frameOfOutlineCell(atRow: row).contains(outline.convert(event.locationInWindow, from: nil)) {
            return
        }
        let all = NSApp.currentEvent?.modifierFlags.contains(.option) == true
        if outline.isItemExpanded(item) {
            outline.collapseItem(item, collapseChildren: all)
        } else {
            outline.expandItem(item, expandChildren: all)
        }
    }

    /// A double click on a branch checks it out.
    @objc private func doubleClicked() {
        guard let picked = entry(of: outline.item(atRow: outline.clickedRow)), let branch = picked.branch,
              shown?.can(GD_ACTION_branch_checkout) == true else { return }
        core.send(branch: branch, gd_send_branch_checkout)
    }

    /// A right click on a branch asks for its menu, which opens where the pointer is.
    private func contextMenu(_ row: Int) {
        guard row >= 0, let picked = entry(of: outline.item(atRow: row)), let branch = picked.branch,
              shown?.can(GD_ACTION_branch_contextMenu) == true else { return }
        core.send(branch: branch, gd_send_branch_contextMenu)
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

/// The header of the group Branches, as the sidebar style draws a group's.
private final class GroupCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("group")

    init() {
        super.init(frame: .zero)
        identifier = GroupCell.id
        let title = NSTextField(labelWithString: "")
        title.translatesAutoresizingMaskIntoConstraints = false
        textField = title
        addSubview(title)
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            title.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            title.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        title.setAccessibilityIdentifier("sidebar.branches")
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }
}

/// A row of a branch or a folder: its symbol, in the accent color, its title, the core's marks of
/// a branch in secondary text, and a checkmark where it is checked out.
private final class BranchCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("branch")
    private let marks = NSStackView()
    private let current = NSImageView()

    init() {
        super.init(frame: .zero)
        identifier = BranchCell.id
        let image = NSImageView()
        let title = NSTextField(labelWithString: "")
        // Cut in the middle, keeping its start and end, once no mark is left beside it.
        title.lineBreakMode = .byTruncatingMiddle
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        marks.orientation = .horizontal
        marks.spacing = BranchCell.spacing
        marks.setContentHuggingPriority(.required, for: .horizontal)
        marks.setContentCompressionResistancePriority(.required, for: .horizontal)
        current.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)
        current.contentTintColor = .secondaryLabelColor
        current.setContentHuggingPriority(.required, for: .horizontal)
        current.setContentCompressionResistancePriority(.required, for: .horizontal)
        imageView = image
        textField = title
        let trailing = NSStackView(views: [marks, current])
        trailing.orientation = .horizontal
        trailing.spacing = BranchCell.spacing
        trailing.setContentHuggingPriority(.required, for: .horizontal)
        for part in [image, title, trailing] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        NSLayoutConstraint.activate([
            image.leadingAnchor.constraint(equalTo: leadingAnchor, constant: BranchCell.leading),
            image.centerYAnchor.constraint(equalTo: centerYAnchor),
            image.widthAnchor.constraint(equalToConstant: BranchCell.symbolWidth),
            title.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: BranchCell.gap),
            title.centerYAnchor.constraint(equalTo: centerYAnchor),
            trailing.leadingAnchor.constraint(greaterThanOrEqualTo: title.trailingAnchor, constant: BranchCell.gap),
            trailing.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -BranchCell.gap),
            trailing.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    private static let leading: CGFloat = 2
    private static let symbolWidth: CGFloat = 20
    private static let gap: CGFloat = 6
    private static let spacing: CGFloat = 4

    override func setFrameSize(_ size: NSSize) {
        let widthChanged = size.width != frame.width
        super.setFrameSize(size)
        if widthChanged { fit() }
    }

    /// Shows the marks while the row has room for the whole title beside them: they give way one
    /// by one from the trailing side, the last first, and the title is cut only once none is left.
    /// The checkmark stays.
    private func fit() {
        guard let title = textField else { return }
        let words = marks.arrangedSubviews
        // The symbol, the title and the space after the last of the trailing parts; the first of
        // them stands a gap after the title, the others a spacing after the one before.
        var room = frame.width - BranchCell.leading - BranchCell.symbolWidth - 2 * BranchCell.gap
            - ceil(title.intrinsicContentSize.width)
        var before = BranchCell.gap
        if !current.isHidden {
            room -= before + ceil(current.intrinsicContentSize.width)
            before = BranchCell.spacing
        }
        var fits = true
        for mark in words {
            room -= before + ceil(mark.intrinsicContentSize.width)
            before = BranchCell.spacing
            fits = fits && room >= 0
            mark.isHidden = !fits
        }
        marks.isHidden = !words.contains { !$0.isHidden }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// Shows the row: `marks` are the core's words, each with the name of its identifier,
    /// `<identifier>.<name>`; the checkmark is `<identifier>.current`.
    func show(_ symbol: String, title: String, help: String?, current checkedOut: Bool,
              marks given: [(String, String)], identifier: String) {
        imageView?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        textField?.stringValue = title
        toolTip = help
        marks.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (name, words) in given {
            let mark = NSTextField(labelWithString: words)
            mark.textColor = .secondaryLabelColor
            mark.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            mark.setContentCompressionResistancePriority(.required, for: .horizontal)
            mark.setAccessibilityIdentifier("\(identifier).\(name)")
            marks.addArrangedSubview(mark)
        }
        current.isHidden = !checkedOut
        current.setAccessibilityIdentifier("\(identifier).current")
        setAccessibilityIdentifier(identifier)
        fit()
    }
}
