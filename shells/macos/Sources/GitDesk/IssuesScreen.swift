// `IssuesView`: the issues the repository keeps (docs/adr/0286-issues-are-an-area-of-the-window.md),
// laid out as a list or as a board, as the model says (docs/ux/macos-conventions.md, "A board of
// cards"). The list: a search field, Open and Closed, the pop-up of the labels, and under a header
// that names what it lists and counts it, the issues as an outline, a sub-issue under its parent;
// beside it the issue selected (`IssueDetailView`). The board (`IssueBoard`): the same filter and
// header over a column per workflow state and done work, beside the sidebar, the issue of the card
// selected in a pane at its trailing side. Everything shown is of the last event; a click or a
// keystroke sends an action and changes nothing here, but which parents are open, which the shell
// keeps as the sidebar keeps its folders.

import AppKit
import CGitDesk

@MainActor
final class IssuesScreen: NSObject, Screen, NSOutlineViewDataSource, NSOutlineViewDelegate {
    private let listPane = NSView()
    private let core: Core
    /// The last event: what the list shows and which actions are offered.
    private var shown: Shown?
    /// The search, the filter, the header and the status lines over and under the list, and those
    /// over and under the board: one of them is in the window.
    private let listFilter: IssuesFilter
    private let boardFilter: IssuesFilter
    /// Why the list shows no issue, while the model says.
    private let empty = label(size: NSFont.smallSystemFontSize)
    private let scroll = NSScrollView()
    private let outline = NSOutlineView()
    private let detail: IssueDetailView
    private let board: IssueBoard
    /// The board, under its filter, beside the detail of the issue selected.
    private let boardPane: IssueBoardPane
    /// How the issues are laid out, as the last event says.
    private var layout = GD_IssuesLayout_list
    /// The rows drawn, as the model lists them, a parent before its sub-issues.
    private var rows: [IssueEntry] = []
    /// The rows each row holds, by its index in `rows`, and those at the top under nil.
    private var held: [Int?: [Int]] = [:]
    /// A row's item, one object per issue by its id, kept between events as an outline view needs.
    private var nodes: [String: Node] = [:]
    /// The repository whose issues are drawn, by its path, which keeps the parents open across
    /// launches, as the sidebar keeps its folders.
    private var repository: String?
    /// The parents that are open, by their ids.
    private var expanded: Set<String> = []
    /// The issue selected when it was last drawn: the parents of one newly selected open.
    private var marked: String?
    /// The selection or the parents open are being set from an event, not by the user.
    private var applying = false

    /// The row of an issue: its id, which the core names it by.
    private final class Node {
        let id: String
        init(_ id: String) {
            self.id = id
        }
    }

    init(core: Core) {
        self.core = core
        detail = IssueDetailView(core: core)
        listFilter = IssuesFilter(core: core, wide: false)
        boardFilter = IssuesFilter(core: core, wide: true)
        board = IssueBoard(core: core)
        boardPane = IssueBoardPane(filter: boardFilter, board: board)
        super.init()
        empty.textColor = .secondaryLabelColor
        empty.alignment = .center
        empty.setAccessibilityIdentifier("issues.empty")

        setUpList(outline, in: scroll, column: "issue")
        outline.outlineTableColumn = outline.tableColumns.first
        outline.tableColumns[0].resizingMask = .autoresizingMask
        outline.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        outline.autoresizesOutlineColumn = false
        outline.rowHeight = 44
        outline.indentationPerLevel = 16
        outline.allowsEmptySelection = true
        outline.dataSource = self
        outline.delegate = self
        outline.setAccessibilityIdentifier("issues.list")
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: 4, left: 0, bottom: 8, right: 0)

        // The list: the search over the filter, over the header and the issues.
        let left = listPane
        let stack = column(listFilter.bars + [listFilter.header, scroll, listFilter.status], spacing: 8)
        stack.setCustomSpacing(4, after: listFilter.bars[listFilter.bars.count - 1])
        stack.setCustomSpacing(0, after: listFilter.header)
        stack.setCustomSpacing(0, after: scroll)
        for part in stack.arrangedSubviews {
            part.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        scroll.setContentHuggingPriority(.init(1), for: .vertical)
        for part in [stack, empty] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            left.addSubview(part)
        }
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: left.safeAreaLayoutGuide.topAnchor, constant: 8),
            stack.leadingAnchor.constraint(equalTo: left.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: left.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: left.bottomAnchor),
            empty.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 24),
            empty.leadingAnchor.constraint(equalTo: left.leadingAnchor, constant: 24),
            empty.trailingAnchor.constraint(equalTo: left.trailingAnchor, constant: -24),
        ])
    }

    /// The list beside the detail, or the board, which fills the window beside the sidebar and
    /// holds the detail itself; the sidebar collapses at the same width for either.
    var content: ScreenContent {
        layout == GD_IssuesLayout_board ? .wide(boardPane.view, least: IssueBoardPane.least)
            : .panes(list: listPane, detail: detail.view)
    }

    func render(_ shown: Shown) {
        guard let model = gd_shown_IssuesView(shown.window)?.pointee else { return }
        self.shown = shown
        layout = model.layout
        listFilter.render(model, of: shown)
        boardFilter.render(model, of: shown)
        let labelNames = listFilter.labelNames
        let none = optional(model.has_empty, model.empty)
        empty.stringValue = none ?? ""
        empty.isHidden = none == nil

        let given = model.has_rows != 0
            ? list(model.rows, model.rows_len).map { IssueEntry($0, labels: labelNames) } : []
        let givenRepository = RepositoryModel(shown.main).flatMap {
            optional($0.sidebar.has_repository, $0.sidebar.repository)
        }
        applying = true
        if givenRepository != repository {
            repository = givenRepository
            expanded = KeptRows.read(Self.key(repository))
            marked = nil
            rows = []
        }
        if given != rows {
            rows = given
            held = Dictionary(grouping: rows.indices, by: { rows[$0].parent })
            outline.reloadData()
            open()
        }
        select()
        applying = false
        outline.isEnabled = shown.can(GD_ACTION_issue_select)
        board.render(list(model.columns, model.columns_len).map { IssueColumn($0, labels: labelNames) }, of: shown)
        detail.render(model, of: shown)
        // On the board, the detail shows beside it while an issue is selected.
        if layout == GD_IssuesLayout_board {
            boardPane.show(model.has_issue != 0 ? detail.view : nil)
        }
    }

    /// Opens the parents the user left open, and those that hold the issue selected where it is
    /// newly selected, a parent before what it holds.
    private func open() {
        let selected = rows.first(where: \.selected)
        if let selected, selected.id != marked {
            var parent = selected.parent
            while let index = parent {
                expanded.insert(rows[index].id)
                parent = rows[index].parent
            }
        }
        marked = selected?.id
        for row in rows where row.folder && expanded.contains(row.id) {
            if let parent = row.parent, !outline.isItemExpanded(node(rows[parent].id)) { continue }
            outline.expandItem(node(row.id))
        }
    }

    /// Selects the row of the issue selected, as the model says.
    private func select() {
        guard let selected = rows.first(where: \.selected) else {
            outline.deselectAll(nil)
            return
        }
        if selected.id != marked { open() }
        let row = outline.row(forItem: node(selected.id))
        if row >= 0 {
            outline.selectRowIndexes([row], byExtendingSelection: false)
            outline.scrollRowToVisible(row)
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

    private func entry(of item: Any?) -> IssueEntry? {
        guard let node = item as? Node else { return nil }
        return rows.first { $0.id == node.id }
    }

    /// Where the user defaults keep the parents open of the repository `repository`; none while a
    /// UI script drives the app, whose sessions start with every parent closed.
    private static func key(_ repository: String?) -> String? {
        guard let repository, !UIScript.drives else { return nil }
        return "issues.folders." + repository
    }

    private func keep() {
        KeptRows.write(expanded, Self.key(repository))
    }

    // ---- the outline ----

    func outlineView(_: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        under(item).count
    }

    func outlineView(_: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        node(rows[under(item)[index]].id)
    }

    /// The rows under `item`, by their indexes in `rows`, and those at the top under nil.
    private func under(_ item: Any?) -> [Int] {
        guard let item else { return held[nil] ?? [] }
        guard let node = item as? Node, let index = rows.firstIndex(where: { $0.id == node.id }) else { return [] }
        return held[index] ?? []
    }

    func outlineView(_: NSOutlineView, isItemExpandable item: Any) -> Bool {
        entry(of: item)?.folder == true
    }

    func outlineView(_ outline: NSOutlineView, viewFor _: NSTableColumn?, item: Any) -> NSView? {
        guard let entry = entry(of: item) else { return nil }
        let cell = outline.makeView(withIdentifier: IssueCell.id, owner: nil) as? IssueCell ?? IssueCell()
        cell.show(entry)
        return cell
    }

    func outlineView(_: NSOutlineView, typeSelectStringFor _: NSTableColumn?, item: Any) -> String? {
        entry(of: item)?.title
    }

    func outlineViewSelectionDidChange(_: Notification) {
        guard !applying else { return }
        if let picked = entry(of: outline.item(atRow: outline.selectedRow)), !picked.selected,
           shown?.can(GD_ACTION_issue_select) == true {
            core.send(picked.id, gd_send_issue_select)
        } else {
            // The issue selected stays selected until an event says otherwise.
            applying = true
            select()
            applying = false
        }
    }

    func outlineViewItemDidExpand(_ notification: Notification) {
        guard !applying, let node = notification.userInfo?["NSObject"] as? Node else { return }
        expanded.insert(node.id)
        keep()
    }

    func outlineViewItemDidCollapse(_ notification: Notification) {
        guard !applying, let node = notification.userInfo?["NSObject"] as? Node else { return }
        expanded.remove(node.id)
        keep()
    }

    /// Edit › Find › Search Issues: the field over the list or over the board takes the focus, its
    /// text selected.
    func focusSearch() {
        (layout == GD_IssuesLayout_board ? boardFilter : listFilter).focusSearch()
    }
}

/// The search, Open and Closed and the pop-up of the labels over the issues, the header that names
/// what they are and counts them, and the lines under them of what is not in step with the remote
/// (docs/ux/macos-conventions.md, "A status line under a list"). Over the list the search stands
/// over the filter, each the list's width; over the board they are one row, the search a column's
/// width.
@MainActor
final class IssuesFilter: NSObject, NSSearchFieldDelegate {
    private let core: Core
    /// The last event: which actions are offered.
    private var shown: Shown?
    /// The text of the search, which each keystroke sends.
    private let search = NSSearchField()
    /// The text of the search sent last, or the model's.
    private var searchSent = ""
    /// Open and Closed, in the order of their segments.
    private static let states = [GD_IssueState_open, GD_IssueState_closed]
    private let state = NSSegmentedControl()
    /// All Labels, then the labels the issues have.
    private let labelMenu = NSPopUpButton(frame: .zero, pullsDown: false)
    /// The names of the labels the pop-up lists after All Labels, as the model lists them.
    private(set) var labelNames: [String] = []
    /// What is listed, and how many issues are shown.
    private let title: NSTextField = {
        let title = headerLabel("issues.title")
        title.textColor = .labelColor
        return title
    }()
    private let count: NSTextField = {
        let count = headerLabel("issues.count")
        count.setContentCompressionResistancePriority(.required, for: .horizontal)
        return count
    }()
    /// How many issues are not pushed, and how many could not be merged, each while the model says it.
    private let notPushed = IssuesFilter.statusText("issues.notPushed")
    private let unmerged = IssuesFilter.statusText("issues.unmerged")
    private let notPushedLine: NSStackView
    private let unmergedLine: NSStackView
    /// The board's button that opens the dialog Edit Columns; none over the list.
    private let editColumns: ActionButton?
    /// The bars over the issues, the header under them, and the status under the issues.
    let bars: [NSView]
    let header: NSView
    let status: NSStackView

    init(core: Core, wide: Bool) {
        self.core = core
        notPushedLine = row([symbol("arrow.up.circle", size: 11), notPushed], spacing: 4)
        unmergedLine = row([symbol("exclamationmark.triangle.fill", size: 11, color: .systemYellow), unmerged],
                           spacing: 4)
        for line in [notPushedLine, unmergedLine] { line.alignment = .firstBaseline }
        let rule = separator(vertical: false)
        status = column([rule, notPushedLine, unmergedLine], spacing: 6)
        status.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 10, right: 0)
        // The lines inset from the pane's edges as the header's text is, the rule across it.
        status.alignment = .centerX
        rule.widthAnchor.constraint(equalTo: status.widthAnchor).isActive = true
        for line in [notPushedLine, unmergedLine] {
            line.widthAnchor.constraint(equalTo: status.widthAnchor, constant: -2 * Metrics.inset).isActive = true
        }
        status.setCustomSpacing(8, after: rule)
        header = paneHeader([title, count])
        let insets = NSEdgeInsets(top: 0, left: Metrics.inset, bottom: 0, right: Metrics.inset)
        if wide {
            // The search as wide as a column of the board, the filter after it; on a narrow board
            // the search gives way before the labels' pop-up does.
            let wide = search.widthAnchor.constraint(equalToConstant: IssueBoard.columnWidth)
            wide.priority = .init(700)
            wide.isActive = true
            search.widthAnchor.constraint(greaterThanOrEqualToConstant: 120).isActive = true
            // At the bar's trailing end, the board's Edit Columns…, a quiet button of a symbol.
            let edit = ActionButton("", identifier: "issues.columns.open", stands: GD_ACTION_issues_columns_open) {
                core.send(gd_send_issues_columns_open)
            }
            edit.isBordered = false
            edit.bezelStyle = .accessoryBarAction
            edit.image = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: nil)
            edit.imagePosition = .imageOnly
            edit.help = GD_TEXT_edit_columns_item
            edit.setAccessibilityLabel(GD_TEXT_edit_columns)
            editColumns = edit
            let bar = row([search, state, labelMenu, NSView(), edit], spacing: 8)
            bar.setCustomSpacing(12, after: search)
            bar.edgeInsets = insets
            bars = [bar]
        } else {
            editColumns = nil
            search.setContentHuggingPriority(.init(1), for: .horizontal)
            let searchBar = row([search], spacing: 6)
            searchBar.edgeInsets = insets
            let filterBar = row([state, NSView(), labelMenu], spacing: 8)
            filterBar.edgeInsets = insets
            bars = [searchBar, filterBar]
        }
        super.init()
        search.placeholderString = GD_TEXT_search_issues
        search.sendsSearchStringImmediately = true
        search.delegate = self
        search.target = self
        search.action = #selector(searchAction)
        search.setAccessibilityIdentifier("issues.search")
        search.setAccessibilityLabel(GD_TEXT_search_issues)
        state.segmentCount = Self.states.count
        for (segment, case_) in Self.states.enumerated() {
            state.setLabel(text(gd_IssueState_text(case_)), forSegment: segment)
            state.setToolTip(text(gd_IssueState_help(case_)), forSegment: segment)
        }
        state.trackingMode = .selectOne
        state.segmentDistribution = .fillEqually
        state.target = self
        state.action = #selector(stateChosen)
        state.setAccessibilityIdentifier("issues.state")
        labelMenu.target = self
        labelMenu.action = #selector(labelChosen)
        labelMenu.setAccessibilityIdentifier("issues.label")
        labelMenu.setAccessibilityLabel(GD_TEXT_label)
        labelMenu.toolTip = GD_TEXT_label
        if !wide { labelMenu.setContentCompressionResistancePriority(.defaultLow, for: .horizontal) }
    }

    func render(_ model: gd_IssuesModel, of shown: Shown) {
        self.shown = shown
        title.stringValue = text(model.title)
        count.stringValue = text(model.rowsLabel)
        // The text the core holds, unless the field is being typed into: the core has each keystroke.
        if search.currentEditor() == nil, search.stringValue != text(model.search) {
            search.stringValue = text(model.search)
        }
        searchSent = text(model.search)
        search.enable(GD_ACTION_issues_search, in: shown)
        state.selectedSegment = Self.states.firstIndex(of: model.state) ?? 0
        state.enable(GD_ACTION_issues_state, in: shown)
        let labels = list(model.labels, model.labels_len)
        showLabels(labels.map { text($0.name) }, picked: labels.firstIndex { $0.selected != 0 })
        labelMenu.enable(GD_ACTION_issues_label, in: shown)
        editColumns?.enable(shown)
        let notPushedSaid = optional(model.has_notPushed, model.notPushed)
        let unmergedSaid = optional(model.has_unmerged, model.unmerged)
        notPushed.stringValue = notPushedSaid ?? ""
        unmerged.stringValue = unmergedSaid ?? ""
        notPushedLine.isHidden = notPushedSaid == nil
        unmergedLine.isHidden = unmergedSaid == nil
        status.isHidden = notPushedSaid == nil && unmergedSaid == nil
    }

    /// A line of the status under the issues, in small secondary text that wraps at their width.
    private static func statusText(_ identifier: String) -> NSTextField {
        let text = WidthWrappedLabel(wrappingLabelWithString: "")
        text.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        text.textColor = .secondaryLabelColor
        text.isSelectable = true
        text.setContentHuggingPriority(.init(1), for: .horizontal)
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        text.setAccessibilityIdentifier(identifier)
        return text
    }

    /// The pop-up lists All Labels and `names`, the one at `picked` shown, All Labels for none.
    private func showLabels(_ names: [String], picked: Int?) {
        if names != labelNames || labelMenu.numberOfItems == 0 {
            labelNames = names
            // Items made one by one: a pop-up given titles keeps one item of a title.
            labelMenu.removeAllItems()
            for (index, name) in ([GD_TEXT_all_labels] + names).enumerated() {
                let item = NSMenuItem(title: name, action: nil, keyEquivalent: "")
                item.identifier = .init(index == 0 ? "issues.label.all" : "issues.label:\(name)")
                labelMenu.menu?.addItem(item)
            }
        }
        labelMenu.selectItem(at: picked.map { $0 + 1 } ?? 0)
    }

    /// The field takes the focus, its text selected.
    func focusSearch() {
        search.window?.makeFirstResponder(search)
    }

    func controlTextDidChange(_: Notification) {
        sendSearch()
    }

    /// The field's action: the clear button and Escape empty the field and send it, which a
    /// keystroke does too, as the field sends its text at once (`sendsSearchStringImmediately`).
    @objc private func searchAction() {
        sendSearch()
    }

    /// Sends the text of the field, unless it was sent last or is the model's.
    private func sendSearch() {
        guard let shown, shown.can(GD_ACTION_issues_search), search.stringValue != searchSent else { return }
        searchSent = search.stringValue
        core.send(search.stringValue, gd_send_issues_search)
    }

    @objc private func stateChosen() {
        let segment = state.selectedSegment
        guard segment >= 0, segment < Self.states.count, shown?.can(GD_ACTION_issues_state) == true else { return }
        core.send(gd_IssueStateChoice(state: Self.states[segment]), gd_send_issues_state)
    }

    /// All Labels sends none, a label its place in the model's labels.
    @objc private func labelChosen() {
        let index = labelMenu.indexOfSelectedItem
        guard index >= 0, shown?.can(GD_ACTION_issues_label) == true else { return }
        let choice = index == 0 ? gd_LabelChoice(has_label: 0, label: 0)
            : gd_LabelChoice(has_label: 1, label: UInt32(index - 1))
        core.send(choice, gd_send_issues_label)
    }
}

/// A row of `gd_IssueRow`, read out of the event, its labels by their names.
struct IssueEntry: Equatable {
    let id: String
    let shortId: String
    let forgeIds: String?
    let title: String
    let labels: [String]
    let parent: Int?
    let folder: Bool
    let progress: String?
    let blocked: Bool
    let selected: Bool

    init(_ row: gd_IssueRow, labels names: [String]) {
        id = text(row.id)
        shortId = text(row.shortId)
        forgeIds = optional(row.has_forgeIds, row.forgeIds)
        title = text(row.title)
        labels = list(row.labels, row.labels_len).compactMap { Int($0) < names.count ? names[Int($0)] : nil }
        parent = optional(row.has_parent, row.parent).map(Int.init)
        folder = row.folder != 0
        progress = optional(row.has_progress, row.progress)
        blocked = row.blocked != 0
        selected = row.selected != 0
    }
}

/// The pieces a row of the issues and a card of the board both draw: the short id and the forge
/// ids in a small monospaced secondary font, how many sub-issues are done, and the marks, an issue's
/// labels and "Blocked".
@MainActor
enum IssueMarks {
    /// The text of a short id or the forge ids.
    static func idText() -> NSTextField {
        let id = NSTextField(labelWithString: "")
        id.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        id.textColor = .secondaryLabelColor
        id.setContentCompressionResistancePriority(.required, for: .horizontal)
        return id
    }

    /// The text of how many sub-issues are done, in digits of one width.
    static func progressText() -> NSTextField {
        let progress = NSTextField(labelWithString: "")
        progress.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        progress.textColor = .secondaryLabelColor
        progress.setContentHuggingPriority(.required, for: .horizontal)
        progress.setContentCompressionResistancePriority(.required, for: .horizontal)
        return progress
    }

    /// Fills `marks` with the labels `labels` on grey and "Blocked" on orange where `blocked`, each
    /// text identified under `id`, drawn as on an emphasized selection where `emphasized`.
    static func show(_ labels: [String], blocked: Bool, in marks: NSStackView, id: String, emphasized: Bool) {
        marks.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for name in labels {
            let badge = Badge(name, tint: .systemGray)
            badge.text.setAccessibilityIdentifier("\(id).label:\(name)")
            marks.addArrangedSubview(badge)
        }
        if blocked {
            let badge = Badge(GD_TEXT_blocked, tint: .systemOrange)
            badge.text.setAccessibilityIdentifier("\(id).blocked")
            marks.addArrangedSubview(badge)
        }
        emphasize(marks, emphasized)
    }

    /// Draws the marks of `marks` on an emphasized selection, or not.
    static func emphasize(_ marks: NSStackView, _ emphasized: Bool) {
        for case let badge as Badge in marks.arrangedSubviews { badge.emphasize(emphasized) }
    }
}

/// A row of the issues: its title, and under it its short id, its ids on the forges, its labels and
/// "Blocked" where an open issue blocks it; at its trailing end how many of its sub-issues are
/// done, for a parent.
final class IssueCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("issue")
    private let title = NSTextField(labelWithString: "")
    private let shortId = IssueMarks.idText()
    private let forgeIds = IssueMarks.idText()
    private let marks = row([], spacing: 4)
    private let progress = IssueMarks.progressText()

    init() {
        super.init(frame: .zero)
        identifier = IssueCell.id
        title.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        title.lineBreakMode = .byTruncatingTail
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let byline = row([shortId, forgeIds, marks], spacing: 6)
        let lines = column([title, byline], spacing: 3)
        title.widthAnchor.constraint(lessThanOrEqualTo: lines.widthAnchor).isActive = true
        byline.widthAnchor.constraint(lessThanOrEqualTo: lines.widthAnchor).isActive = true
        // The labels follow the short id one after another, the free width after the last of
        // them; on a row too narrow for them the byline cuts them off at its trailing end.
        for stack in [marks, byline] { stack.setHuggingPriority(.defaultHigh, for: .horizontal) }
        byline.setClippingResistancePriority(.defaultLow, for: .horizontal)
        byline.clipsToBounds = true
        lines.setContentHuggingPriority(.init(1), for: .horizontal)
        lines.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let stack = row([lines, progress], spacing: 6)
        // The lines take the width the count leaves, which stands at the trailing end.
        stack.distribution = .fill
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 2, bottom: 0, right: 6)
        stack.pin(to: self)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// The labels on the background of a selection that has the focus turn white, as its text does.
    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { IssueMarks.emphasize(marks, backgroundStyle == .emphasized) }
    }

    func show(_ issue: IssueEntry) {
        let named = issue.shortId
        let id = "issue:\(named)"
        setAccessibilityIdentifier(id)
        title.stringValue = issue.title
        title.setAccessibilityIdentifier("\(id).title")
        shortId.stringValue = issue.shortId
        forgeIds.stringValue = issue.forgeIds ?? ""
        forgeIds.isHidden = issue.forgeIds == nil
        forgeIds.setAccessibilityIdentifier("\(id).forgeIds")
        progress.stringValue = issue.progress ?? ""
        progress.isHidden = issue.progress == nil
        progress.setAccessibilityIdentifier("\(id).progress")
        IssueMarks.show(issue.labels, blocked: issue.blocked, in: marks, id: id,
                        emphasized: backgroundStyle == .emphasized)
    }
}
