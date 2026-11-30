// The window's content: while a repository is open, the sidebar of its areas and its branches at the window's full
// height, the list and the detail, the three items of an `NSSplitViewController`; while none is,
// the main view alone, which fills the window
// (docs/adr/index.md#0213). The sidebar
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
/// tree, its folders with disclosure triangles; then the group Remote Branches, a row for each
/// remote holding its branches as the same tree; then the group Worktrees while the model lists
/// worktrees. The area shown or the branch shown is selected. Selecting an area's row sends
/// `area.select`, a branch's `branch.show`, a remote's branch's `remoteBranch.show`; a double click
/// on a branch sends `branch.checkout` or `remoteBranch.checkout`, a right click
/// `branch.contextMenu` or `remoteBranch.contextMenu`, each with the branch the core names the row
/// by. Commits dragged from the history and dropped on a local branch's row send `commit.drag`
/// onto that branch; a remote's branch takes no drop. A click on a remote's or a folder's row opens
/// or closes it, with Option everything under it; which are open is the sidebar's own, kept by the
/// row's id
/// (docs/adr/index.md#0215). A group opens and closes by the disclosure control of its header,
/// and which are closed is the sidebar's own too, kept by the group's name.
/// A worktree's row is not selected: a double click sends `worktree.select`, a right click
/// `worktree.contextMenu`, each with its folder, and the button of the group's header
/// `worktree.new.open` (docs/adr/index.md#0225).
final class Sidebar: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate {
    private let core: Core
    private let outline = Outline()
    /// The main view drawn: which rows it lists, and which actions are offered.
    private var shown: Shown?
    /// The rows of the areas, as the model lists them.
    private var areas: [AreaEntry] = []
    /// The rows of the group Branches, as the model lists them.
    private var branches = Tree()
    /// The rows of the group Remote Branches, as the model lists them.
    private var remoteBranches = Tree()
    /// The rows of the group Worktrees, as the model lists them.
    private var worktrees: [WorktreeEntry] = []
    /// A row's item, one object per area, per remote, branch or folder by its id, per worktree by
    /// its folder, and one for each group, kept between events as an outline view needs.
    private var rows: [UInt32: Row] = [:]
    private var nodes: [String: Node] = [:]
    private var worktreeNodes: [String: WorktreeNode] = [:]
    /// The rows under each item, by the item, and the top's under nil, as `rowsUnder` made them
    /// for the rows drawn; emptied as rows are given.
    private var under: [ObjectIdentifier?: [Any]] = [:]
    private let group = Group("branches")
    private let remoteGroup = Group("remoteBranches")
    private let worktreeGroup = Group("worktrees")
    /// The repository whose rows are drawn, by its path in the list, which keeps its folders open
    /// and its groups closed across launches (docs/adr/index.md#0215).
    private var repository: String?
    /// The remotes and the folders that are open, by their id.
    private var expanded: Set<String> = []
    /// The groups the user closed, by their name; a group is open until then.
    private var closed: Set<String> = []
    /// The branch checked out and the one selected when they were last drawn: a folder that
    /// holds either opens as it comes into the tree.
    private var marked: [String] = []
    /// The selection or the folders open are being set from an event, not by the user.
    private var applying = false
    /// What the rows drawn are (`Sidebar.rowsKey`): an event that says the same has the same rows,
    /// which are neither read again nor drawn again.
    private var rowsShown: UInt64?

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

    /// The row of a worktree: its folder, which the core names it by.
    private final class WorktreeNode {
        let path: String
        init(_ path: String) {
            self.path = path
        }
    }

    /// A group's header, by the name of its identifier, `sidebar.<name>`, which keeps it closed.
    private final class Group {
        let name: String
        init(_ name: String) {
            self.name = name
        }
    }

    /// A row of `gd_AreaItem`, read out of the event.
    private struct AreaEntry {
        let area: gd_Area
        let selected: Bool
        let badge: String?

        init(_ item: gd_AreaItem) {
            area = item.area
            selected = item.selected != 0
            badge = optional(item.has_badge, item.badge)
        }
    }

    /// A row of `gd_WorktreeItem`, read out of the event.
    private struct WorktreeEntry {
        let path: String
        let name: String
        let checkedOut: String
        let current: Bool
        let locked: Bool
        let prunable: Bool

        init(_ item: gd_WorktreeItem) {
            path = text(item.path)
            name = text(item.name)
            checkedOut = text(item.checkedOut)
            current = item.current != 0
            locked = item.locked != 0
            prunable = item.prunable != 0
        }
    }

    /// A row of `gd_BranchRow`, read out of the event.
    private struct BranchEntry {
        let kind: gd_BranchRowKind
        let id: String
        let name: String
        let parent: Int?
        let branch: String?
        /// The remote of a remote's row and of its branches; nil for a local branch's row.
        let remote: String?
        let current: Bool
        let isDefault: Bool
        let published: Bool
        let worktree: String?
        let trackedBy: String?
        let selected: Bool

        init(_ row: gd_BranchRow) {
            kind = row.kind
            id = text(row.id)
            name = text(row.name)
            parent = optional(row.has_parent, row.parent).map(Int.init)
            branch = optional(row.has_branch, row.branch)
            remote = optional(row.has_remote, row.remote)
            current = row.current != 0
            isDefault = row.isDefault != 0
            published = row.published != 0
            worktree = optional(row.has_worktree, row.worktree)
            trackedBy = optional(row.has_trackedBy, row.trackedBy)
            selected = row.selected != 0
        }

        /// A remote's row or a folder: it holds rows, opens and closes, and is never selected.
        var holds: Bool {
            kind == GD_BranchRowKind_remote || kind == GD_BranchRowKind_folder
        }
    }

    /// The rows of a group of branches, as the model lists them, each with its parent by its index.
    private struct Tree {
        var rows: [BranchEntry] = []
        /// The rows each row holds, by its index in `rows`, and those at the top under nil.
        private(set) var held: [Int?: [Int]] = [:]
        /// The index in `rows` of each row, by its id.
        private(set) var index: [String: Int] = [:]

        init(_ rows: [BranchEntry] = []) {
            self.rows = rows
            held = Dictionary(grouping: rows.indices, by: { rows[$0].parent })
            index = Dictionary(rows.indices.map { (rows[$0].id, $0) }, uniquingKeysWith: { first, _ in first })
        }

        /// The row of the id `id`, if the tree has it.
        func row(_ id: String) -> BranchEntry? {
            index[id].map { rows[$0] }
        }

        /// The ids of the rows that hold `row`, the nearest first.
        func holders(of row: BranchEntry) -> [String] {
            var ids: [String] = []
            var parent = row.parent
            while let index = parent {
                ids.append(rows[index].id)
                parent = rows[index].parent
            }
            return ids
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
        outline.registerForDraggedTypes([HistoryScreen.commitType])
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

    private static func help(_ area: gd_Area) -> String { text(gd_Area_help(area)) }

    /// Draws the rows of the sidebar of the main view `main` draws, as its model lists them.
    func render(_ main: Shown) {
        shown = main
        let sidebar = RepositoryModel(main.main)?.sidebar
        // The areas, which are few, are read in every event: the one selected is not in the key.
        areas = sidebar.map { list($0.areas, $0.areas_len).map(AreaEntry.init) } ?? []
        // Another repository: its folders open are those it had.
        let givenRepository: String? = sidebar.flatMap { optional($0.has_repository, $0.repository) }
        let sameRepository = givenRepository == repository
        if !sameRepository {
            repository = givenRepository
            expanded = Set(Self.key(repository).flatMap { UserDefaults.standard.stringArray(forKey: $0) } ?? [])
            closed = Set(Self.key(repository, of: "groups").flatMap { UserDefaults.standard.stringArray(forKey: $0) }
                ?? [])
            marked = []
        }
        // The rows are read and drawn again only where the core says they may differ: an area or its
        // badge, a row of a group, not which area is selected.
        let key = sidebar?.rowsKey
        let same = sameRepository && key == rowsShown
        rowsShown = key
        under = [:]
        applying = true
        if !same {
            branches = Tree(sidebar.map { list($0.branches, $0.branches_len).map(BranchEntry.init) } ?? [])
            remoteBranches = Tree(
                sidebar.map { list($0.remoteBranches, $0.remoteBranches_len).map(BranchEntry.init) } ?? [])
            worktrees = sidebar.map { list($0.worktrees, $0.worktrees_len).map(WorktreeEntry.init) } ?? []
            outline.reloadData()
            open()
            keep()
        }
        select()
        applying = false
        outline.isEnabled = main.can(GD_ACTION_area_select) || main.can(GD_ACTION_branch_show)
        // The button of the group Worktrees, whose header is drawn again only when its rows change.
        let header = outline.row(forItem: worktreeGroup)
        if header >= 0, let cell = outline.view(atColumn: 0, row: header, makeIfNecessary: false) as? GroupCell {
            cell.enable(main)
        }
    }

    /// Opens the groups the user didn't close, the remotes and folders the user left open, and
    /// those that hold the branch checked out or the one selected where it is new in the tree; the
    /// group of the branch selected opens too, as a selection stays in sight.
    private func open() {
        let trees = [branches, remoteBranches]
        for (header, tree) in zip([group, remoteGroup], trees) {
            for row in tree.rows where (row.current || row.selected) && !marked.contains(row.id) {
                expanded.formUnion(tree.holders(of: row))
                if row.selected { closed.remove(header.name) }
            }
        }
        for (header, rows) in [(worktreeGroup, worktrees.count), (group, branches.rows.count),
                               (remoteGroup, remoteBranches.rows.count)] where rows > 0 {
            if closed.contains(header.name) {
                outline.collapseItem(header)
            } else {
                outline.expandItem(header)
            }
        }
        marked = trees.flatMap { $0.rows.filter { $0.current || $0.selected }.map(\.id) }
        expanded.formIntersection(trees.flatMap { $0.rows.filter(\.holds).map(\.id) })
        // A row before what it holds, as the model lists them, where the rows over it are open.
        for tree in trees {
            var opened: Set<String> = []
            for row in tree.rows where row.holds && expanded.contains(row.id) {
                if let parent = row.parent, !opened.contains(tree.rows[parent].id) { continue }
                outline.expandItem(node(row.id))
                opened.insert(row.id)
            }
        }
    }

    /// Selects the row of the area shown or of the branch shown, as the model says.
    private func select() {
        let branch = branches.rows.first(where: \.selected) ?? remoteBranches.rows.first(where: \.selected)
        if let area = areas.first(where: \.selected), let row = rows[area.area.rawValue] {
            outline.selectRowIndexes([outline.row(forItem: row)], byExtendingSelection: false)
        } else if let branch, let node = nodes[branch.id], outline.row(forItem: node) >= 0 {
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

    /// The row of `item`, of either group of branches: their ids, full refs, never meet.
    private func entry(of item: Any?) -> BranchEntry? {
        guard let node = item as? Node else { return nil }
        return branches.row(node.id) ?? remoteBranches.row(node.id)
    }

    private func worktreeNode(_ path: String) -> WorktreeNode {
        if let node = worktreeNodes[path] { return node }
        let node = WorktreeNode(path)
        worktreeNodes[path] = node
        return node
    }

    private func worktree(of item: Any?) -> WorktreeEntry? {
        guard let node = item as? WorktreeNode else { return nil }
        return worktrees.first { $0.path == node.path }
    }

    /// The rows under `item`, made once per item for the rows drawn: the outline asks for each
    /// child by its index.
    private func rowsUnder(_ item: Any?) -> [Any] {
        let key = item.map { ObjectIdentifier($0 as AnyObject) }
        if let made = under[key] { return made }
        let made = makeRowsUnder(item)
        under[key] = made
        return made
    }

    /// The rows under `item`: the areas and the groups at the top, the rows at the top of a group
    /// of branches, a remote's or a folder's own, and the worktrees.
    private func makeRowsUnder(_ item: Any?) -> [Any] {
        if item == nil {
            let areaRows: [Any] = areas.map { area in
                if let row = rows[area.area.rawValue] { return row }
                let row = Row(area.area)
                rows[area.area.rawValue] = row
                return row
            }
            return areaRows + (branches.rows.isEmpty ? [] : [group])
                + (remoteBranches.rows.isEmpty ? [] : [remoteGroup]) + (worktrees.isEmpty ? [] : [worktreeGroup])
        }
        if (item as? Group) === worktreeGroup {
            return worktrees.map { worktreeNode($0.path) }
        }
        for (header, tree) in [(group, branches), (remoteGroup, remoteBranches)] {
            let under: [Int]?
            if let asked = item as? Group {
                under = asked === header ? tree.held[nil] ?? [] : nil
            } else if let node = item as? Node, let index = tree.index[node.id] {
                under = tree.held[index] ?? []
            } else {
                under = nil
            }
            if let under { return under.map { node(tree.rows[$0].id) } }
        }
        return []
    }

    func outlineView(_: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        rowsUnder(item).count
    }

    func outlineView(_: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        rowsUnder(item)[index]
    }

    func outlineView(_: NSOutlineView, isItemExpandable item: Any) -> Bool {
        item is Group || entry(of: item)?.holds == true
    }

    func outlineView(_: NSOutlineView, isGroupItem item: Any) -> Bool {
        item is Group
    }

    /// A group opens and closes by the disclosure control the sidebar style draws at the trailing
    /// end of its header while the pointer is over it, as Finder's and Mail's do.
    func outlineView(_: NSOutlineView, shouldShowOutlineCellForItem _: Any) -> Bool {
        true
    }

    /// The group's button stands before the control that opens and closes the group, which AppKit
    /// makes for its header within the header's cell.
    func outlineView(_ outline: NSOutlineView, didAdd rowView: NSTableRowView, forRow row: Int) {
        guard outline.item(atRow: row) is Group else { return }
        (rowView.view(atColumn: 0) as? GroupCell)?.stand(before: Sidebar.disclosure(of: rowView))
    }

    /// The control of a row that opens and closes it, which AppKit makes: a group's in the sidebar
    /// style, a triangle otherwise.
    static func disclosure(of rowView: NSTableRowView) -> NSButton? {
        let keys: Set<NSUserInterfaceItemIdentifier> = [NSOutlineView.showHideButtonIdentifier,
                                                        NSOutlineView.disclosureButtonIdentifier]
        return rowView.subviews.first { view in view.identifier.map(keys.contains) == true } as? NSButton
    }

    /// An area and a branch are selected; a group, a remote, a folder and a worktree are not.
    func outlineView(_: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        item is Row || entry(of: item)?.kind == GD_BranchRowKind_branch
    }

    func outlineView(_: NSOutlineView, typeSelectStringFor _: NSTableColumn?, item: Any) -> String? {
        if let row = item as? Row { return text(gd_Area_text(row.area)) }
        guard let entry = entry(of: item), entry.kind == GD_BranchRowKind_branch else { return nil }
        return entry.name
    }

    func outlineView(_ outline: NSOutlineView, viewFor _: NSTableColumn?, item: Any) -> NSView? {
        if let header = item as? Group {
            let cell = outline.makeView(withIdentifier: GroupCell.id, owner: nil) as? GroupCell
                ?? GroupCell(core: core)
            let title = header === worktreeGroup ? GD_TEXT_worktrees
                : header === remoteGroup ? GD_TEXT_remote_branches : GD_TEXT_branches
            cell.show(title, identifier: "sidebar.\(header.name)", adds: header === worktreeGroup)
            if let shown { cell.enable(shown) }
            return cell
        }
        if let entry = worktree(of: item) {
            let cell = outline.makeView(withIdentifier: BranchCell.id, owner: nil) as? BranchCell ?? BranchCell()
            // The branch it has checked out, or the commit, then whether git keeps it locked and
            // whether its folder is gone; its folder is its help.
            cell.show("tree", title: entry.name, help: entry.path, current: entry.current,
                      currentWords: GD_TEXT_current_worktree,
                      marks: [("checkedOut", entry.checkedOut), entry.locked ? ("locked", GD_TEXT_locked) : nil,
                              entry.prunable ? ("missing", GD_TEXT_folder_missing) : nil].compactMap { $0 },
                      identifier: "sidebar.worktree:\(entry.path)")
            return cell
        }
        if let entry = entry(of: item) {
            let cell = outline.makeView(withIdentifier: BranchCell.id, owner: nil) as? BranchCell ?? BranchCell()
            let symbol = switch entry.kind {
            case GD_BranchRowKind_remote: "network"
            case GD_BranchRowKind_folder: "folder"
            default: "arrow.triangle.branch"
            }
            cell.show(symbol, title: entry.name, help: entry.branch, current: entry.current,
                      currentWords: GD_TEXT_current_branch,
                      marks: [entry.isDefault ? ("default", GD_TEXT_default_branch) : nil,
                              entry.published ? nil : ("notPublished", GD_TEXT_not_published),
                              entry.worktree.map { ("worktree", $0) },
                              entry.trackedBy.map { ("trackedBy", $0) }].compactMap { $0 },
                      identifier: "sidebar.\(entry.id)")
            return cell
        }
        guard let row = item as? Row, let area = areas.first(where: { $0.area == row.area }) else { return nil }
        let cell = outline.makeView(withIdentifier: AreaCell.id, owner: nil) as? AreaCell ?? AreaCell()
        cell.show(title: text(gd_Area_text(area.area)), badge: area.badge,
                  symbol: Sidebar.symbol(area.area), help: Sidebar.help(area.area),
                  identifier: "sidebar.\(Sidebar.name(area.area))")
        return cell
    }

    func outlineViewSelectionDidChange(_: Notification) {
        guard !applying else { return }
        let item = outline.item(atRow: outline.selectedRow)
        if let row = item as? Row, let picked = areas.first(where: { $0.area == row.area }), !picked.selected,
           shown?.can(GD_ACTION_area_select) == true {
            core.send(gd_AreaChoice(area: picked.area), gd_send_area_select)
        } else if let picked = entry(of: item), let branch = picked.branch, !picked.selected,
                  shown?.can(picked.remote == nil ? GD_ACTION_branch_show : GD_ACTION_remoteBranch_show) == true {
            if let remote = picked.remote {
                core.send(gd_send_remoteBranch_show) { gd_RemoteBranch(remote: $0(remote), branch: $0(branch)) }
            } else {
                core.send(branch, gd_send_branch_show)
            }
        } else {
            // What is shown stays selected until an event says otherwise.
            applying = true
            select()
            applying = false
        }
    }

    func outlineViewItemDidExpand(_ notification: Notification) {
        guard !applying else { return }
        let item = notification.userInfo?["NSObject"]
        if let node = item as? Node { expanded.insert(node.id) }
        if let header = item as? Group { closed.remove(header.name) }
        keep()
    }

    func outlineViewItemDidCollapse(_ notification: Notification) {
        guard !applying else { return }
        let item = notification.userInfo?["NSObject"]
        if let node = item as? Node { expanded.remove(node.id) }
        if let header = item as? Group { closed.insert(header.name) }
        keep()
    }

    /// Where the user defaults keep the folders open, or the groups closed, of the repository
    /// `repository`; none while a UI script drives the app, whose sessions start with every folder
    /// closed and every group open (ADR 0154).
    private static func key(_ repository: String?, of kept: String = "folders") -> String? {
        guard let repository, !UIScript.drives else { return nil }
        return "sidebar.\(kept)." + repository
    }

    /// Writes the folders open and the groups closed of the repository drawn.
    private func keep() {
        if let key = Self.key(repository) { UserDefaults.standard.set(Array(expanded).sorted(), forKey: key) }
        if let key = Self.key(repository, of: "groups") {
            UserDefaults.standard.set(Array(closed).sorted(), forKey: key)
        }
    }

    /// A click on a remote's or a folder's row, not on its triangle, which opens or closes it by
    /// itself: opens or closes the row, and with Option everything under it.
    @objc private func clicked() {
        let row = outline.clickedRow
        guard row >= 0, let item = outline.item(atRow: row), entry(of: item)?.holds == true else { return }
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

    /// A double click on a branch checks it out; on a worktree it switches to it.
    @objc private func doubleClicked() {
        let item = outline.clickedRow >= 0 ? outline.item(atRow: outline.clickedRow) : nil
        if let picked = worktree(of: item) {
            if shown?.can(GD_ACTION_worktree_select) == true {
                core.send(picked.path, gd_send_worktree_select)
            }
            return
        }
        guard let picked = entry(of: item), let branch = picked.branch else { return }
        if let remote = picked.remote {
            if shown?.can(GD_ACTION_remoteBranch_checkout) == true {
                core.send(gd_send_remoteBranch_checkout) { gd_RemoteBranch(remote: $0(remote), branch: $0(branch)) }
            }
        } else if shown?.can(GD_ACTION_branch_checkout) == true {
            core.send(branch, gd_send_branch_checkout)
        }
    }

    /// A right click on a branch or a worktree asks for its menu, which opens where the pointer is.
    private func contextMenu(_ row: Int) {
        guard row >= 0 else { return }
        let item = outline.item(atRow: row)
        if let picked = worktree(of: item) {
            if shown?.can(GD_ACTION_worktree_contextMenu) == true {
                core.send(picked.path, gd_send_worktree_contextMenu)
            }
            return
        }
        guard let picked = entry(of: item), let branch = picked.branch else { return }
        if let remote = picked.remote {
            if shown?.can(GD_ACTION_remoteBranch_contextMenu) == true {
                core.send(gd_send_remoteBranch_contextMenu) {
                    gd_RemoteBranch(remote: $0(remote), branch: $0(branch))
                }
            }
        } else if shown?.can(GD_ACTION_branch_contextMenu) == true {
            core.send(branch, gd_send_branch_contextMenu)
        }
    }

    // ---- commits dropped on a branch: the history's drag cherry-picks them onto it ----

    /// The local branch of the row `item` that commits dragged from the history drop on, where the
    /// view offers the drag: a remote's branch, a remote and a folder take none. A drop on the
    /// branch the history lists is the core's to leave.
    private func dropBranch(_ info: any NSDraggingInfo, on item: Any?, child index: Int) -> String? {
        guard index == NSOutlineViewDropOnItemIndex, shown?.can(GD_ACTION_commit_drag) == true,
              info.draggingPasteboard.canReadItem(withDataConformingToTypes: [HistoryScreen.commitType.rawValue]),
              let picked = entry(of: item), picked.kind == GD_BranchRowKind_branch, picked.remote == nil
        else { return nil }
        return picked.branch
    }

    func outlineView(_: NSOutlineView, validateDrop info: any NSDraggingInfo, proposedItem item: Any?,
                     proposedChildIndex index: Int) -> NSDragOperation {
        dropBranch(info, on: item, child: index) == nil ? [] : .copy
    }

    /// Sends `commit.drag` of the commits dropped onto the branch of the row.
    func outlineView(_: NSOutlineView, acceptDrop info: any NSDraggingInfo, item: Any?, childIndex index: Int) -> Bool {
        let shas = info.draggingPasteboard.pasteboardItems?.compactMap { $0.string(forType: HistoryScreen.commitType) }
        guard let branch = dropBranch(info, on: item, child: index), let shas, !shas.isEmpty else { return false }
        core.drag(commits: shas, onto: branch)
        return true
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

/// The header of a group, as the sidebar style draws a group's: its title, and for the group
/// Worktrees the button that adds one, a symbol at its trailing end before the control that opens
/// and closes the group, with the core's words as its help, which sends `worktree.new.open`. The
/// button shows while the pointer is over the header, as the disclosure control does and as
/// Mail's header shows Add Mailbox; it is there for VoiceOver and a click all the while.
private final class GroupCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("group")
    private let add: ActionButton
    /// The button at the cell's trailing end, while no disclosure control is beside it.
    private var atEnd: NSLayoutConstraint?
    /// The button just before the disclosure control of the row.
    private var beforeDisclosure: NSLayoutConstraint?
    private var hover: NSTrackingArea?

    init(core: Core) {
        add = ActionButton("", identifier: "", stands: GD_ACTION_worktree_new_open) {
            core.send(gd_send_worktree_new_open)
        }
        super.init(frame: .zero)
        identifier = GroupCell.id
        let title = NSTextField(labelWithString: "")
        title.lineBreakMode = .byTruncatingTail
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        textField = title
        add.isBordered = false
        add.image = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)
        add.imagePosition = .imageOnly
        add.contentTintColor = .secondaryLabelColor
        add.help = GD_TEXT_new_worktree_ellipsis
        add.setAccessibilityLabel(GD_TEXT_new_worktree_ellipsis)
        add.setContentHuggingPriority(.required, for: .horizontal)
        add.setContentCompressionResistancePriority(.required, for: .horizontal)
        add.alphaValue = 0
        for part in [title, add] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        let atEnd = add.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6)
        self.atEnd = atEnd
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            title.centerYAnchor.constraint(equalTo: centerYAnchor),
            add.leadingAnchor.constraint(greaterThanOrEqualTo: title.trailingAnchor, constant: 6),
            atEnd,
            add.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// Puts the button just before `disclosure`, the control of the row that opens and closes the
    /// group, or at the cell's trailing end without one.
    func stand(before disclosure: NSView?) {
        beforeDisclosure?.isActive = false
        beforeDisclosure = nil
        guard let disclosure else {
            atEnd?.isActive = true
            return
        }
        atEnd?.isActive = false
        let before = add.trailingAnchor.constraint(equalTo: disclosure.leadingAnchor, constant: -2)
        before.isActive = true
        beforeDisclosure = before
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hover { removeTrackingArea(hover) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                  owner: self)
        addTrackingArea(area)
        hover = area
    }

    override func mouseEntered(with _: NSEvent) {
        add.animator().alphaValue = 1
    }

    override func mouseExited(with _: NSEvent) {
        add.animator().alphaValue = 0
    }

    /// Shows the title, its identifier `identifier`, and where `adds` the button, `<identifier>.new`.
    func show(_ title: String, identifier: String, adds: Bool) {
        textField?.stringValue = title
        textField?.setAccessibilityIdentifier(identifier)
        add.isHidden = !adds
        add.alphaValue = 0
        add.setAccessibilityIdentifier("\(identifier).new")
    }

    /// Enables the button while `shown` offers its action.
    func enable(_ shown: Shown) {
        add.enable(shown)
    }
}

/// A row of a branch, a remote, a folder or a worktree: its symbol, in the accent color, or a
/// checkmark in its place where it is checked out, as GitHub Desktop marks the current branch;
/// its title; and the core's marks in secondary text at its trailing end.
private final class BranchCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("branch")
    private let marks = NSStackView()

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
        imageView = image
        textField = title
        for part in [image, title, marks] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        NSLayoutConstraint.activate([
            image.leadingAnchor.constraint(equalTo: leadingAnchor, constant: BranchCell.leading),
            image.centerYAnchor.constraint(equalTo: centerYAnchor),
            image.widthAnchor.constraint(equalToConstant: BranchCell.symbolWidth),
            title.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: BranchCell.gap),
            title.centerYAnchor.constraint(equalTo: centerYAnchor),
            marks.leadingAnchor.constraint(greaterThanOrEqualTo: title.trailingAnchor, constant: BranchCell.gap),
            marks.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -BranchCell.gap),
            marks.centerYAnchor.constraint(equalTo: centerYAnchor),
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
    private func fit() {
        guard let title = textField else { return }
        let words = marks.arrangedSubviews
        // The symbol, the title and the space after the last mark; the first mark stands a gap
        // after the title, the others a spacing after the one before.
        var room = frame.width - BranchCell.leading - BranchCell.symbolWidth - 2 * BranchCell.gap
            - ceil(title.intrinsicContentSize.width)
        var before = BranchCell.gap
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
    /// `<identifier>.<name>`; the checkmark, in the symbol's place, is `<identifier>.current`, and
    /// VoiceOver says `currentWords` of it, where the symbol is no more than decoration.
    func show(_ symbol: String, title: String, help: String?, current checkedOut: Bool, currentWords: String,
              marks given: [(String, String)], identifier: String) {
        imageView?.image = NSImage(systemSymbolName: checkedOut ? "checkmark" : symbol, accessibilityDescription: nil)
        imageView?.setAccessibilityIdentifier(checkedOut ? "\(identifier).current" : "\(identifier).symbol")
        imageView?.setAccessibilityElement(checkedOut)
        imageView?.setAccessibilityLabel(checkedOut ? currentWords : nil)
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
        setAccessibilityIdentifier(identifier)
        fit()
    }
}
