// The sidebar of a window of a repository: its areas, its branches, its remotes' branches, its
// worktrees and its submodules, in an outline of the source list's style.

import AppKit
import CGitDesk

/// The sidebar: a row for each area of the repository the model of the main view lists, with its
/// symbol, its title and its badge; then the group Milestones while the model lists milestones,
/// each with how many of its issues are done, a click sending `milestone.select`, the one whose
/// issues are shown selected (docs/adr/0286-issues-are-an-area-of-the-window.md); then the group
/// Pinned while the model lists branches pinned, each a row titled by its whole name, as a row of
/// Branches is otherwise (docs/adr/0293-a-branch-is-pinned-to-the-top-of-the-sidebar.md); then the
/// group Branches, the local branches as the core's
/// tree, its folders with disclosure triangles; then the group Remote Branches, a row for each
/// remote holding its branches as the same tree; then the group Worktrees while the model lists
/// worktrees; then the group Submodules while the model lists submodules. The area shown or the
/// branch shown is selected. Selecting an area's row sends `area.select`, a branch's
/// `branch.show`, a remote's branch's `remoteBranch.show`; a double click on a branch sends
/// `branch.checkout` or `remoteBranch.checkout`, a right click `branch.contextMenu` or
/// `remoteBranch.contextMenu`, each with the branch the core names the row by. Commits dragged
/// from the history and dropped on a local branch's row send `commit.drag` onto that branch; a
/// remote's branch takes no drop. A click on a remote's or a folder's row opens
/// or closes it, with Option everything under it; a right click on a remote's row sends
/// `remote.contextMenu` with the remote, and the button of the group's header `remote.add.open`;
/// which are open is the sidebar's own, kept by the row's id
/// (docs/adr/index.md#0215). A group opens and closes by the disclosure control of its header,
/// and which are closed is the sidebar's own too, kept by the group's name.
/// A worktree's row is not selected: a double click sends `worktree.select`, a right click
/// `worktree.contextMenu`, each with its folder, and the button of the group's header
/// `worktree.new.open` (docs/adr/index.md#0225). A submodule's row is not selected either: a
/// double click sends `submodule.select`, a right click `submodule.contextMenu`, each with its path
/// and its folder.
final class Sidebar: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate {
    private let core: Core
    private let outline = Outline()
    /// The main view drawn: which rows it lists, and which actions are offered.
    private var shown: Shown?
    /// The rows of the areas, as the model lists them.
    private var areas: [AreaEntry] = []
    /// The rows of the group Pinned, as the model lists them, none of which holds another.
    private var pinned = Tree()
    /// The rows of the group Branches, as the model lists them.
    private var branches = Tree()
    /// The rows of the group Remote Branches, as the model lists them.
    private var remoteBranches = Tree()
    /// The rows of the group Worktrees, as the model lists them.
    private var worktrees: [WorktreeEntry] = []
    /// The rows of the group Submodules, as the model lists them.
    private var submodules: [SubmoduleEntry] = []
    /// The rows of the group Milestones, as the model lists them.
    private var milestones: [MilestoneEntry] = []
    /// A row's item, one object per area, per remote, branch or folder by its id, per worktree by
    /// its folder, per submodule by its path, per milestone by its id, and one for each group, kept
    /// between events as an outline view needs.
    private var rows: [UInt32: Row] = [:]
    private var nodes: [String: Node] = [:]
    private var worktreeNodes: [String: WorktreeNode] = [:]
    private var submoduleNodes: [String: SubmoduleNode] = [:]
    private var milestoneNodes: [String: MilestoneNode] = [:]
    /// The rows under each item, by the item, and the top's under nil, as `rowsUnder` made them
    /// for the rows drawn; emptied as rows are given.
    private var under: [ObjectIdentifier?: [Any]] = [:]
    private let pinnedGroup = Group("pinned")
    private let group = Group("branches")
    private let remoteGroup = Group("remoteBranches")
    private let worktreeGroup = Group("worktrees")
    private let submoduleGroup = Group("submodules")
    private let milestoneGroup = Group("milestones")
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

    /// The row of a submodule: its path, which the core names it by.
    private final class SubmoduleNode {
        let path: String
        init(_ path: String) {
            self.path = path
        }
    }

    /// The row of a milestone: its id, which the core names it by.
    private final class MilestoneNode {
        let id: String
        init(_ id: String) {
            self.id = id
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

    /// A row of `gd_SubmoduleItem`, read out of the event.
    private struct SubmoduleEntry {
        let path: String
        let folder: String
        let commit: String
        let state: gd_SubmoduleState

        init(_ item: gd_SubmoduleItem) {
            path = text(item.path)
            folder = text(item.folder)
            commit = text(item.commit)
            state = item.state
        }

        /// The mark of where it stands against the commit recorded, with the name of its
        /// identifier; none where it is at that commit.
        var stateMark: (String, String)? {
            switch state {
            case GD_SubmoduleState_notInitialized: ("notInitialized", GD_TEXT_not_initialized)
            case GD_SubmoduleState_newCommits: ("newCommits", GD_TEXT_new_commits)
            case GD_SubmoduleState_conflicted: ("conflicted", GD_TEXT_submodule_conflicted)
            default: nil
            }
        }
    }

    /// A row of `gd_MilestoneItem`, read out of the event.
    private struct MilestoneEntry {
        let id: String
        let name: String
        let progress: String
        let selected: Bool

        init(_ item: gd_MilestoneItem) {
            id = text(item.id)
            name = text(item.name)
            progress = text(item.progress)
            selected = item.selected != 0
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
        let merged: Bool
        let stale: Bool
        let behindParent: Bool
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
            merged = row.merged != 0
            stale = row.stale != 0
            behindParent = row.behindParent != 0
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

        // In a driven session a row opens and closes without the animation that slides the rows
        // under it: after a click of the driver on a triangle, with its pointer over the outline,
        // the rows under the one opened can stay where they were, drawn over those it adds, until
        // the outline is drawn again.
        override func expandItem(_ item: Any?, expandChildren: Bool) {
            NSAnimationContext.runAnimationGroup { context in
                if UIScript.driven { context.duration = 0 }
                super.expandItem(item, expandChildren: expandChildren)
            }
        }

        override func collapseItem(_ item: Any?, collapseChildren: Bool) {
            NSAnimationContext.runAnimationGroup { context in
                if UIScript.driven { context.duration = 0 }
                super.collapseItem(item, collapseChildren: collapseChildren)
            }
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
        let scroll = NSScrollView()
        setUpList(outline, in: scroll, column: "area", style: .sourceList)
        outline.outlineTableColumn = outline.tableColumns.first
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
        view = scroll
    }

    /// The name of an area in the identifiers of its row: `sidebar.<name>`.
    static func name(_ area: gd_Area) -> String {
        switch area {
        case GD_Area_history: "history"
        case GD_Area_issues: "issues"
        case GD_Area_stash: "stash"
        case GD_Area_reflog: "reflog"
        case GD_Area_files: "files"
        default: "changes"
        }
    }

    private static func symbol(_ area: gd_Area) -> SidebarIcon {
        switch area {
        case GD_Area_history: .history
        case GD_Area_issues: .issues
        case GD_Area_stash: .stash
        case GD_Area_reflog: .reflog
        case GD_Area_files: .files
        default: .changes
        }
    }

    private static func help(_ area: gd_Area) -> String { text(gd_Area_help(area)) }

    /// Draws the rows of the sidebar of the main view `main` draws, as its model lists them.
    func render(_ main: Shown) {
        shown = main
        let sidebar = RepositoryModel(main.main)?.sidebar
        // The areas and the milestones, which are few, are read in every event: the one selected is
        // not in the key.
        areas = sidebar.map { list($0.areas, $0.areas_len).map(AreaEntry.init) } ?? []
        milestones = sidebar.map { list($0.milestones, $0.milestones_len).map(MilestoneEntry.init) } ?? []
        // Another repository: its folders open are those it had.
        let givenRepository: String? = sidebar.flatMap { optional($0.has_repository, $0.repository) }
        let sameRepository = givenRepository == repository
        if !sameRepository {
            repository = givenRepository
            expanded = KeptRows.read(Self.key(repository))
            closed = KeptRows.read(Self.key(repository, of: "groups"))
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
            pinned = Tree(sidebar.map { list($0.pinnedBranches, $0.pinnedBranches_len).map(BranchEntry.init) } ?? [])
            branches = Tree(sidebar.map { list($0.branches, $0.branches_len).map(BranchEntry.init) } ?? [])
            remoteBranches = Tree(
                sidebar.map { list($0.remoteBranches, $0.remoteBranches_len).map(BranchEntry.init) } ?? [])
            worktrees = sidebar.map { list($0.worktrees, $0.worktrees_len).map(WorktreeEntry.init) } ?? []
            submodules = sidebar.map { list($0.submodules, $0.submodules_len).map(SubmoduleEntry.init) } ?? []
            outline.reloadData()
            open()
            keep()
        }
        select()
        applying = false
        outline.isEnabled = main.can(GD_ACTION_area_select) || main.can(GD_ACTION_branch_show)
            || main.can(GD_ACTION_milestone_select)
        // The buttons of the groups Worktrees and Remote Branches, whose headers are drawn again
        // only when their rows change.
        for group in [worktreeGroup, remoteGroup] {
            let header = outline.row(forItem: group)
            if header >= 0, let cell = outline.view(atColumn: 0, row: header, makeIfNecessary: false) as? GroupCell {
                cell.enable(main)
            }
        }
    }

    /// Opens the groups the user didn't close, the remotes and folders the user left open, and
    /// those that hold the branch checked out or the one selected where it is new in the tree; the
    /// group of the branch or the milestone selected opens too, as a selection stays in sight.
    private func open() {
        let trees = [pinned, branches, remoteBranches]
        for (header, tree) in zip([pinnedGroup, group, remoteGroup], trees) {
            for row in tree.rows where (row.current || row.selected) && !marked.contains(row.id) {
                expanded.formUnion(tree.holders(of: row))
                if row.selected { closed.remove(header.name) }
            }
        }
        if milestones.contains(where: \.selected) { closed.remove(milestoneGroup.name) }
        let groups = [(milestoneGroup, milestones.count), (worktreeGroup, worktrees.count),
                      (submoduleGroup, submodules.count),
                      (pinnedGroup, pinned.rows.count), (group, branches.rows.count),
                      (remoteGroup, remoteBranches.rows.count)]
        for (header, rows) in groups where rows > 0 {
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

    /// Selects the row of the area shown, of the milestone shown or of the branch shown, as the
    /// model says.
    private func select() {
        let branch = pinned.rows.first(where: \.selected) ?? branches.rows.first(where: \.selected)
            ?? remoteBranches.rows.first(where: \.selected)
        let milestone = milestones.first(where: \.selected).flatMap { milestoneNodes[$0.id] }
        if let area = areas.first(where: \.selected), let row = rows[area.area.rawValue] {
            outline.selectRowIndexes([outline.row(forItem: row)], byExtendingSelection: false)
        } else if let milestone, outline.row(forItem: milestone) >= 0 {
            outline.selectRowIndexes([outline.row(forItem: milestone)], byExtendingSelection: false)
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

    /// The row of `item`, of any group of branches: their ids, full refs, never meet, as a branch
    /// pinned is not in Branches.
    private func entry(of item: Any?) -> BranchEntry? {
        guard let node = item as? Node else { return nil }
        return pinned.row(node.id) ?? branches.row(node.id) ?? remoteBranches.row(node.id)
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

    private func submoduleNode(_ path: String) -> SubmoduleNode {
        if let node = submoduleNodes[path] { return node }
        let node = SubmoduleNode(path)
        submoduleNodes[path] = node
        return node
    }

    private func submodule(of item: Any?) -> SubmoduleEntry? {
        guard let node = item as? SubmoduleNode else { return nil }
        return submodules.first { $0.path == node.path }
    }

    private func milestoneNode(_ id: String) -> MilestoneNode {
        if let node = milestoneNodes[id] { return node }
        let node = MilestoneNode(id)
        milestoneNodes[id] = node
        return node
    }

    private func milestone(of item: Any?) -> MilestoneEntry? {
        guard let node = item as? MilestoneNode else { return nil }
        return milestones.first { $0.id == node.id }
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

    /// The rows under `item`: the areas and the groups at the top, the milestones, the rows at the
    /// top of a group of branches, a remote's or a folder's own, and the worktrees.
    private func makeRowsUnder(_ item: Any?) -> [Any] {
        if item == nil {
            let areaRows: [Any] = areas.map { area in
                if let row = rows[area.area.rawValue] { return row }
                let row = Row(area.area)
                rows[area.area.rawValue] = row
                return row
            }
            return areaRows + (milestones.isEmpty ? [] : [milestoneGroup]) + (pinned.rows.isEmpty ? [] : [pinnedGroup])
                + (branches.rows.isEmpty ? [] : [group]) + (remoteBranches.rows.isEmpty ? [] : [remoteGroup])
                + (worktrees.isEmpty ? [] : [worktreeGroup]) + (submodules.isEmpty ? [] : [submoduleGroup])
        }
        if (item as? Group) === worktreeGroup {
            return worktrees.map { worktreeNode($0.path) }
        }
        if (item as? Group) === submoduleGroup {
            return submodules.map { submoduleNode($0.path) }
        }
        if (item as? Group) === milestoneGroup {
            return milestones.map { milestoneNode($0.id) }
        }
        for (header, tree) in [(pinnedGroup, pinned), (group, branches), (remoteGroup, remoteBranches)] {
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

    /// An area, a milestone and a branch are selected; a group, a remote, a folder and a worktree
    /// are not.
    func outlineView(_: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        item is Row || item is MilestoneNode || entry(of: item)?.kind == GD_BranchRowKind_branch
    }

    func outlineView(_: NSOutlineView, typeSelectStringFor _: NSTableColumn?, item: Any) -> String? {
        if let row = item as? Row { return text(gd_Area_text(row.area)) }
        if let milestone = milestone(of: item) { return milestone.name }
        guard let entry = entry(of: item), entry.kind == GD_BranchRowKind_branch else { return nil }
        return entry.name
    }

    func outlineView(_ outline: NSOutlineView, viewFor _: NSTableColumn?, item: Any) -> NSView? {
        if let header = item as? Group {
            let cell = outline.makeView(withIdentifier: GroupCell.id, owner: nil) as? GroupCell
                ?? GroupCell(core: core)
            let title = header === worktreeGroup ? GD_TEXT_worktrees
                : header === submoduleGroup ? GD_TEXT_submodules
                : header === milestoneGroup ? GD_TEXT_milestones
                : header === remoteGroup ? GD_TEXT_remote_branches
                : header === pinnedGroup ? GD_TEXT_pinned : GD_TEXT_branches
            let adds: GroupCell.Adds? = header === worktreeGroup
                ? .init(action: GD_ACTION_worktree_new_open, send: gd_send_worktree_new_open,
                        help: GD_TEXT_new_worktree_ellipsis)
                : header === remoteGroup
                ? .init(action: GD_ACTION_remote_add_open, send: gd_send_remote_add_open,
                        help: GD_TEXT_add_remote_ellipsis)
                : header === submoduleGroup
                ? .init(action: GD_ACTION_submodule_add_open, send: gd_send_submodule_add_open,
                        help: GD_TEXT_add_submodule_ellipsis)
                : nil
            cell.show(title, identifier: "sidebar.\(header.name)", adds: adds)
            if let shown { cell.enable(shown) }
            return cell
        }
        if let entry = milestone(of: item) {
            // Its name, and how many of its issues are done as its badge.
            let cell = outline.makeView(withIdentifier: AreaCell.id, owner: nil) as? AreaCell ?? AreaCell()
            cell.show(title: entry.name, badge: entry.progress, symbol: .milestone, help: entry.name,
                      identifier: "sidebar.milestone:\(entry.id)")
            return cell
        }
        if let entry = worktree(of: item) {
            let cell = outline.makeView(withIdentifier: BranchCell.id, owner: nil) as? BranchCell ?? BranchCell()
            // The branch it has checked out, or the commit, then whether git keeps it locked and
            // whether its folder is gone; its folder is its help.
            cell.show(.worktree, title: entry.name, help: entry.path, current: entry.current,
                      currentWords: GD_TEXT_current_worktree,
                      marks: [("checkedOut", entry.checkedOut), entry.locked ? ("locked", GD_TEXT_locked) : nil,
                              entry.prunable ? ("missing", GD_TEXT_folder_missing) : nil].compactMap { $0 },
                      identifier: "sidebar.worktree:\(entry.path)")
            return cell
        }
        if let entry = submodule(of: item) {
            let cell = outline.makeView(withIdentifier: BranchCell.id, owner: nil) as? BranchCell ?? BranchCell()
            // Its path, the commit it has checked out, then where it stands against the commit
            // recorded; its folder is its help.
            cell.show(.submodule, title: entry.path, help: entry.folder, current: false, currentWords: "",
                      marks: [("commit", entry.commit), entry.stateMark].compactMap { $0 },
                      identifier: "sidebar.submodule:\(entry.path)")
            return cell
        }
        if let entry = entry(of: item) {
            let cell = outline.makeView(withIdentifier: BranchCell.id, owner: nil) as? BranchCell ?? BranchCell()
            let symbol: SidebarIcon = switch entry.kind {
            case GD_BranchRowKind_remote: .remote
            case GD_BranchRowKind_folder: .folder
            default: .branch
            }
            cell.show(symbol, title: entry.name, help: entry.branch, current: entry.current,
                      currentWords: GD_TEXT_current_branch,
                      marks: [entry.isDefault ? ("default", GD_TEXT_default_branch) : nil,
                              entry.published ? nil : ("notPublished", GD_TEXT_not_published),
                              entry.merged ? ("merged", GD_TEXT_fully_merged) : nil,
                              entry.stale ? ("stale", GD_TEXT_stale) : nil,
                              entry.behindParent ? ("behindParent", GD_TEXT_behind_parent) : nil,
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
        } else if let picked = milestone(of: item), !picked.selected, shown?.can(GD_ACTION_milestone_select) == true {
            core.send(picked.id, gd_send_milestone_select)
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
        KeptRows.write(expanded, Self.key(repository))
        KeptRows.write(closed, Self.key(repository, of: "groups"))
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

    /// A double click on a branch checks it out; on a worktree it switches to it; on a submodule it
    /// opens it in a window of its own.
    @objc private func doubleClicked() {
        let item = outline.clickedRow >= 0 ? outline.item(atRow: outline.clickedRow) : nil
        if let picked = worktree(of: item) {
            if shown?.can(GD_ACTION_worktree_select) == true {
                core.send(picked.path, gd_send_worktree_select)
            }
            return
        }
        if let picked = submodule(of: item) {
            if shown?.can(GD_ACTION_submodule_select) == true {
                core.send(gd_send_submodule_select) {
                    gd_Submodule(submodule: $0(picked.path), repository: $0(picked.folder))
                }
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

    /// A right click on a branch, a remote, a worktree or a submodule asks for its menu, which opens
    /// where the pointer is.
    private func contextMenu(_ row: Int) {
        guard row >= 0 else { return }
        let item = outline.item(atRow: row)
        if let picked = worktree(of: item) {
            if shown?.can(GD_ACTION_worktree_contextMenu) == true {
                core.send(picked.path, gd_send_worktree_contextMenu)
            }
            return
        }
        if let picked = submodule(of: item) {
            if shown?.can(GD_ACTION_submodule_contextMenu) == true {
                core.send(gd_send_submodule_contextMenu) {
                    gd_Submodule(submodule: $0(picked.path), repository: $0(picked.folder))
                }
            }
            return
        }
        if let picked = entry(of: item), picked.kind == GD_BranchRowKind_remote, let remote = picked.remote {
            if shown?.can(GD_ACTION_remote_contextMenu) == true {
                core.send(remote, gd_send_remote_contextMenu)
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

/// The rows of an outline a person opened or closed, by their ids, kept in the user defaults under
/// a key of the outline's, as an outline view's autosave of its expanded items keeps them: the
/// sidebar's folders and groups, and the parents of the issues. None is kept or read without a
/// key, as while a UI script drives the app.
enum KeptRows {
    static func read(_ key: String?) -> Set<String> {
        Set(key.flatMap { UserDefaults.standard.stringArray(forKey: $0) } ?? [])
    }

    static func write(_ rows: Set<String>, _ key: String?) {
        if let key { UserDefaults.standard.set(Array(rows).sorted(), forKey: key) }
    }
}
