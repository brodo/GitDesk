// `HistoryView`: the commits of the current branch, or of the branch the sidebar shows, under a
// header that names it and counts them, newest first, loaded a page at a time, of which the user
// selects one or several; beside them the selected commit's details, the files
// of the selected commits and the diff of the file picked. Over the commits the search field,
// whose text lists the commits of the whole history it finds. While a comparison, which the
// toolbar's field picks, is shown: its tabs, the commits of the tab shown, and under them a bar of
// glass with the button that merges the compared branch.
// While the list holds the commits that changed a file, a bar names the file, with the button
// Show All Commits; one commit selected shows that file's diff alone. While it holds the commits of
// one person, a bar of the same kind names them, with the button Show Everyone's Commits.
// While commits are moved by the keyboard, the hint over the commits with its buttons, the place
// they would go as the line a drop there shows, and under it their rows, lifted; the arrows,
// Return and Escape are the move's while the list has the focus.
// Everything shown is of the last event, which the screen keeps and reads as the C structs it
// holds; a click, a key or a drag of commits sends an action and changes nothing here.

import AppKit
import CGitDesk

@MainActor
final class HistoryScreen: NSObject, Screen, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    /// The list: the comparison and the commits.
    private let listPane = NSView()
    /// The detail: the commit's details over its files and the diff.
    private let detailPane = NSView()
    private let core: Core
    /// The last event: what the list shows and which actions are offered.
    private var shown: Shown?
    private let scroll = NSScrollView()
    /// The commits. A right click on one asks for its menu.
    private let table = MenuTable()
    /// What the list is the history of: the branch shown, or the detached HEAD.
    private let title: NSTextField = {
        let title = headerLabel("history.title")
        title.textColor = .labelColor
        return title
    }()
    private let count: NSTextField = {
        let count = headerLabel("history.count")
        count.setContentCompressionResistancePriority(.required, for: .horizontal)
        return count
    }()
    /// The title and the count of the commits of the history, which the tabs of a comparison take
    /// the place of.
    private lazy var countHeader = paneHeader([title, count])
    private let comparison: CompareBar
    /// The search of the history, whose text each keystroke sends.
    private let search = NSSearchField()
    /// The text of the search sent last, or the model's.
    private var searchSent = ""
    /// The text of the search the last event drawn has.
    private var searchShown = ""
    /// What file the list is the history of, with the button that lists every commit again, which
    /// shows while the list holds the commits that changed a file.
    private let fileLabel = headerLabel("history.fileHistory")
    private let fileEnd: ActionButton
    private lazy var fileBar = paneHeader([symbol("doc.text"), fileLabel, fileEnd])
    /// Whose commits the list holds, with the button that lists everyone's again, which shows while
    /// the list holds the commits of one person. The name wraps to a second line in the bar's
    /// height beside the button, as the sentence of a branch behind its parent does.
    private let authorLabel: NSTextField = {
        let label = WidthWrappedLabel(wrappingLabelWithString: "")
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        label.textColor = .labelColor
        label.isSelectable = false
        label.maximumNumberOfLines = 2
        label.cell?.truncatesLastVisibleLine = true
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.setContentHuggingPriority(.init(1), for: .horizontal)
        label.setAccessibilityIdentifier("history.authorFilter")
        return label
    }()
    private let authorEnd: ActionButton
    private lazy var authorBar = paneHeader([symbol("person"), authorLabel, authorEnd])
    /// How far the branch is behind its parent, with the button that restacks it, which shows
    /// while the current branch is behind its parent. The sentence wraps to a second line in the
    /// bar's height, as a sentence is not cut in its middle; past two lines its end gives way, and
    /// its tooltip holds it whole.
    private let behindLabel: NSTextField = {
        let label = WidthWrappedLabel(wrappingLabelWithString: "")
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        label.textColor = .labelColor
        label.isSelectable = false
        label.maximumNumberOfLines = 2
        label.cell?.truncatesLastVisibleLine = true
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        label.setContentHuggingPriority(.init(1), for: .horizontal)
        label.setAccessibilityIdentifier("history.behindParent")
        return label
    }()
    private let restack: ActionButton
    private lazy var behindBar = paneHeader([symbol("arrow.triangle.branch"), behindLabel, restack])
    /// What commits moved by the keyboard are, with the buttons that drop them and end the move,
    /// which shows while a move goes on.
    private let moveHint = headerLabel("reorder.hint")
    private let moveDrop: ActionButton
    private let moveCancel: ActionButton
    private lazy var moveBar = paneHeader([symbol("arrow.up.arrow.down"), moveHint, moveCancel, moveDrop])
    /// Where the commits moved would go, over the rows of the list.
    private let placeLine = PlaceLine()
    /// The commits moved, their rows lifted, just under the place; over the list.
    private let carried = CarriedRows()
    /// The commits moved the carried image shows, newest first.
    private var carriedShas: [String] = []
    /// Where the gap of the place is in the list, while commits are moved.
    private var placeGap: CGFloat?
    /// Commits are moved by the keyboard: the event says where they would go.
    private var moving = false
    /// The row the place was drawn over last.
    private var placeRow: Int?
    /// The notice, which shows while the model has one.
    private let notice = NoticeBox(identifier: "history.notice")
    private let details: CommitDetailsView
    /// The line under the details, which shows with them.
    private let detailsLine = separator(vertical: false)
    private let filesLabel = headerLabel("history.filesLabel")
    private let files: CommittedFileList
    private let filesColumn = NSView()
    private let diff: DiffPane
    /// The files and the diff, side by side.
    private let bottom: SplitView
    /// How many commits are loaded: the rows of the list.
    private var loaded = 0
    /// How many lanes the graph beside the commits has, the width of its column; 0 for none.
    private var lanes = 0
    /// The first commits, which the event carries.
    private var first: UnsafeBufferPointer<gd_CommitInfo> = list(nil, 0)
    /// The ranges read since, by the index of their first row.
    private var ranges: [Int: ListRange] = [:]
    /// What the rows of the list drawn were made of (`CommitList.rowsKey`): an event that says the
    /// same has the same rows, which are neither read again nor drawn again.
    private var rowsShown: UInt64?
    /// The number of loaded commits `history.loadMore` was sent at: once for each page.
    private var askedMore: Int?
    /// The selection of the rows is being set from an event, not by the user.
    private var applying = false
    /// A row drawn shows a commit whose selection the table doesn't have yet.
    private var syncPending = false
    /// How many commits are read at once.
    private static let chunk = 200
    /// The sha of a dragged commit, one per row dragged, which the sidebar's branches take too.
    static let commitType = NSPasteboard.PasteboardType("org.gitdesk.commit")
    /// Beside its sha, whether the model says a reorder or a squash can write the commit again.
    private static let rewritableType = NSPasteboard.PasteboardType("org.gitdesk.commit.rewritable")

    init(core: Core) {
        self.core = core
        details = CommitDetailsView(core: core)
        diff = DiffPane(core: core)
        files = CommittedFileList(identifier: "history.files", prefix: "commitFile") { path in
            core.send(path, gd_send_commitFile_select)
        }
        bottom = SplitView("history.files", [filesColumn, diff.view], minimums: [180, 320], positions: [260])
        comparison = CompareBar(core: core)
        moveDrop = ActionButton(GD_TEXT_move_here, identifier: "reorder.drop", stands: GD_ACTION_reorder_drop) {
            core.send(gd_send_reorder_drop)
        }
        moveDrop.tintProminence = .primary
        moveCancel = ActionButton(GD_TEXT_cancel, identifier: "reorder.cancel", stands: GD_ACTION_reorder_cancel) {
            core.send(gd_send_reorder_cancel)
        }
        fileEnd = ActionButton(GD_TEXT_show_all_commits, identifier: "fileHistory.end",
                               stands: GD_ACTION_fileHistory_end) {
            core.send(gd_send_fileHistory_end)
        }
        authorEnd = ActionButton(GD_TEXT_show_everyones_commits, identifier: "history.author.clear",
                                 stands: GD_ACTION_history_author_clear) {
            core.send(gd_send_history_author_clear)
        }
        restack = ActionButton(GD_TEXT_restack, identifier: "history.restack", stands: GD_ACTION_branch_restack) {
            core.send(gd_send_branch_restack)
        }
        for button in [moveCancel, moveDrop, fileEnd, authorEnd, restack] {
            button.controlSize = .small
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        moveHint.textColor = .labelColor
        moveHint.setContentHuggingPriority(.init(1), for: .horizontal)
        // The path keeps its file's name in sight: its middle gives way.
        fileLabel.textColor = .labelColor
        fileLabel.lineBreakMode = .byTruncatingMiddle
        fileLabel.setContentHuggingPriority(.init(1), for: .horizontal)
        super.init()
        files.contextMenu = { [weak self] path in
            guard let shown = self?.shown, shown.can(GD_ACTION_commitFile_contextMenu) else { return }
            core.send(path, gd_send_commitFile_contextMenu)
        }
        search.placeholderString = GD_TEXT_search_history
        search.sendsSearchStringImmediately = true
        search.delegate = self
        search.target = self
        search.action = #selector(searchAction)
        search.setAccessibilityIdentifier("history.search")
        search.setAccessibilityLabel(GD_TEXT_search_history)
        search.setContentHuggingPriority(.init(1), for: .horizontal)

        setUpList(table, in: scroll, column: "commit")
        table.tableColumns[0].resizingMask = .autoresizingMask
        table.rowHeight = 44
        // Rows that touch, so the lines of the graph go on from one to the next.
        table.intercellSpacing = NSSize(width: table.intercellSpacing.width, height: 0)
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.allowsMultipleSelection = true
        table.allowsEmptySelection = true
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityIdentifier("history.commits")
        table.asked = { [weak self] row in self?.openMenu(row) }
        table.keys = { [weak self] event in self?.moveKey(event) ?? false }
        placeLine.isHidden = true
        placeLine.autoresizingMask = [.width]
        table.addSubview(placeLine)
        table.registerForDraggedTypes([HistoryScreen.commitType])
        // Moved within the list, copied onto a branch of the sidebar.
        table.setDraggingSourceOperationMask([.move, .copy], forLocal: true)
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: 4, left: 0, bottom: 8, right: 0)
        files.files.scroll.automaticallyAdjustsContentInsets = false
        files.files.scroll.contentInsets = NSEdgeInsets(top: 4, left: 0, bottom: 8, right: 0)

        // The list: the search, the person whose commits it holds, the file whose history it is, the
        // count of the commits or the tabs of a comparison, the hint of a move, over the commits,
        // which run under the bar of the merge while a comparison is shown. The button that
        // compares is the toolbar's.
        let left = listPane
        let searchBar = row([search], spacing: 6)
        searchBar.edgeInsets = NSEdgeInsets(top: 8, left: Metrics.inset, bottom: 0, right: Metrics.inset)
        let stack = column([searchBar, authorBar, fileBar, behindBar, countHeader, comparison.tabs, moveBar,
                            scroll], spacing: 0)
        moveBar.isHidden = true
        authorBar.isHidden = true
        fileBar.isHidden = true
        behindBar.isHidden = true
        for part in stack.arrangedSubviews {
            part.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        scroll.setContentHuggingPriority(.init(1), for: .vertical)
        for part in [stack, comparison.empty, comparison.mergeBar, carried] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            left.addSubview(part)
        }
        carried.isHidden = true
        NSLayoutConstraint.activate([
            carried.topAnchor.constraint(equalTo: left.topAnchor),
            carried.leadingAnchor.constraint(equalTo: left.leadingAnchor),
            carried.trailingAnchor.constraint(equalTo: left.trailingAnchor),
            carried.bottomAnchor.constraint(equalTo: left.bottomAnchor),
            stack.topAnchor.constraint(equalTo: left.safeAreaLayoutGuide.topAnchor),
            stack.leadingAnchor.constraint(equalTo: left.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: left.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: left.bottomAnchor),
            comparison.empty.topAnchor.constraint(equalTo: scroll.topAnchor, constant: 24),
            comparison.empty.leadingAnchor.constraint(equalTo: left.leadingAnchor, constant: 24),
            comparison.empty.trailingAnchor.constraint(equalTo: left.trailingAnchor, constant: -24),
        ] + comparison.mergeBar.floating(over: left))
        comparison.mergeBar.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(inset),
                                               name: NSView.frameDidChangeNotification, object: comparison.mergeBar)
        // The carried image keeps to the place as the list scrolls, and is made again for rows of
        // another width or in another appearance.
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(placeCarried),
                                               name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        table.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(carryAgain),
                                               name: NSView.frameDidChangeNotification, object: table)
        carried.changedAppearance = { [weak self] in self?.carryAgain() }

        // The files of the commit, under their count.
        // The count lines up with the names of the files under it.
        let filesHeader = paneHeader([filesLabel], leading: 24)
        for part in [filesHeader, files.files.scroll] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            filesColumn.addSubview(part)
        }
        NSLayoutConstraint.activate([
            filesHeader.topAnchor.constraint(equalTo: filesColumn.topAnchor),
            filesHeader.leadingAnchor.constraint(equalTo: filesColumn.leadingAnchor),
            filesHeader.trailingAnchor.constraint(equalTo: filesColumn.trailingAnchor),
            files.files.scroll.topAnchor.constraint(equalTo: filesHeader.bottomAnchor),
            files.files.scroll.leadingAnchor.constraint(equalTo: filesColumn.leadingAnchor),
            files.files.scroll.trailingAnchor.constraint(equalTo: filesColumn.trailingAnchor),
            files.files.scroll.bottomAnchor.constraint(equalTo: filesColumn.bottomAnchor),
        ])

        // The detail: the notice and the details over the files and the diff.
        let right = column([notice.view, details.view, detailsLine, bottom], spacing: 0)
        for part in right.arrangedSubviews {
            part.widthAnchor.constraint(equalTo: right.widthAnchor).isActive = true
        }
        bottom.setContentHuggingPriority(.init(1), for: .vertical)
        // The files and the diff keep room under a description expanded, which scrolls in the rest.
        bottom.heightAnchor.constraint(greaterThanOrEqualToConstant: 160).isActive = true
        details.view.setContentHuggingPriority(.required, for: .vertical)
        let rightView = detailPane
        right.translatesAutoresizingMaskIntoConstraints = false
        rightView.addSubview(right)
        NSLayoutConstraint.activate([
            right.topAnchor.constraint(equalTo: rightView.safeAreaLayoutGuide.topAnchor),
            right.leadingAnchor.constraint(equalTo: rightView.leadingAnchor),
            right.trailingAnchor.constraint(equalTo: rightView.trailingAnchor),
            right.bottomAnchor.constraint(equalTo: rightView.bottomAnchor),
        ])
    }

    var content: ScreenContent {
        .panes(list: listPane, detail: detailPane, leastList: 240, leastDetail: 520)
    }

    func render(_ shown: Shown) {
        guard let model = gd_shown_HistoryView(shown.window)?.pointee else { return }
        self.shown = shown
        let commits = optional(model.has_commits, model.commits)
        loaded = Int(commits?.loaded ?? 0)
        first = commits.map { list($0.items, $0.items_len) } ?? list(nil, 0)
        // Rows made of the same as those drawn are the same: the ranges read are kept, and the
        // rows are drawn again only where the core says they may differ.
        let key = commits?.rowsKey
        let width = Int(model.graphLanes)
        let same = key == rowsShown && width == lanes
        lanes = width
        rowsShown = key
        if !same { ranges = [:] }
        notice.show(optional(model.has_notice, model.notice).map { text($0.text) })
        title.stringValue = text(model.title)
        count.stringValue = text(model.commitsLabel)
        // The text the core holds, unless the field is being typed into: the core has each keystroke.
        if search.currentEditor() == nil, search.stringValue != text(model.search) {
            search.stringValue = text(model.search)
        }
        // Another search lists other commits, whose next page is asked for once again.
        if text(model.search) != searchShown { askedMore = nil }
        searchShown = text(model.search)
        searchSent = searchShown
        search.enable(GD_ACTION_history_search, in: shown)
        // The file whose history the list holds, and the button that ends it.
        let fileHistory = optional(model.has_fileHistory, model.fileHistory).map { text($0) }
        fileBar.isHidden = fileHistory == nil
        fileLabel.stringValue = fileHistory ?? ""
        fileEnd.enable(shown)
        // The person whose commits the list holds, and the button that lists everyone's.
        let author = optional(model.has_authorFilter, model.authorFilter).map { text($0) }
        authorBar.isHidden = author == nil
        authorLabel.stringValue = author ?? ""
        authorLabel.toolTip = author
        authorEnd.enable(shown)
        // The branch behind its parent, and the button that restacks it.
        let behind = optional(model.has_behindParent, model.behindParent).map { text($0.text) }
        behindBar.isHidden = behind == nil
        behindLabel.stringValue = behind ?? ""
        behindLabel.toolTip = behind
        restack.enable(shown)
        let comparing = comparison.render(optional(model.has_compare, model.compare), of: shown)
        countHeader.isHidden = comparing
        inset()

        if !same {
            applying = true
            table.reloadData()
            applying = false
        }
        syncSelection()
        showMove(optional(model.has_moving, model.moving), of: shown)

        details.render(optional(model.has_commit, model.commit), of: shown)
        detailsLine.isHidden = model.has_commit == 0
        filesLabel.stringValue = optional(model.has_filesLabel, model.filesLabel) ?? ""
        files.render(model.has_files != 0 ? list(model.files, model.files_len) : list(nil, 0), of: shown,
                     canSelect:shown.can(GD_ACTION_commitFile_select))
        bottom.hide(0, model.has_files == 0 && model.has_filesLabel == 0)
        // The diff is of the commit selected, which the menu of its gutter names.
        diff.render(model.diff, of: shown, commit: optional(model.has_commit, model.commit).map { text($0.sha) })
    }

    func anchor(for view: gd_view_id) -> NSView? {
        view == GD_VIEW_MergeStrategyMenu ? comparison.strategy : nil
    }

    /// The last commit can scroll out from under the bar of the merge, while it shows, and while
    /// commits are moved in a list that scrolls, the image carried under the last row into sight; a
    /// list that fits stays as it is, the image in the room under its rows.
    @objc private func inset() {
        let bar = comparison.mergeBar
        let scrolls = table.frame.height > scroll.contentView.bounds.height
        let carriedRoom = CarriedRows.drop + table.rowHeight + CarriedRows.shadow
        let room = (bar.isHidden ? 8 : bar.frame.height + 16) + (moving && scrolls ? carriedRoom : 0)
        scroll.contentInsets = NSEdgeInsets(top: 4, left: 0, bottom: room, right: 0)
    }

    /// Selects the rows of the commits the model says are selected: those the event carries, those
    /// on screen and those selected so far. A row read later is set when it is drawn.
    private func syncSelection() {
        syncPending = false
        let visible = table.rows(in: table.visibleRect)
        var rows = IndexSet(integersIn: 0 ..< min(first.count, loaded))
        rows.formUnion(IndexSet(integersIn: visible.location ..< visible.location + visible.length))
        rows.formUnion(table.selectedRowIndexes)
        var selected = table.selectedRowIndexes
        for row in rows where row < loaded {
            guard let commit = commit(row) else { continue }
            if commit.selected != 0 { selected.insert(row) } else { selected.remove(row) }
        }
        guard selected != table.selectedRowIndexes else { return }
        applying = true
        table.selectRowIndexes(selected, byExtendingSelection: false)
        applying = false
    }

    /// The commit at `index`, read with its neighbours if the event didn't carry it. A read the core
    /// refuses, as the view changed since the event rendered, leaves the row blank, and the next
    /// event draws the rows again whatever its key.
    private func commit(_ index: Int) -> gd_CommitInfo? {
        if index < first.count { return first[index] }
        let offset = index / HistoryScreen.chunk * HistoryScreen.chunk
        if ranges[offset] == nil { ranges[offset] = core.commitRows(offset: offset, limit: HistoryScreen.chunk) }
        guard let range = ranges[offset]?.c.pointee else {
            rowsShown = nil
            return nil
        }
        let rows = list(gd_items_commits(ranges[offset]?.c), range.items_len)
        return index - offset < rows.count ? rows[index - offset] : nil
    }

    func numberOfRows(in _: NSTableView) -> Int {
        loaded
    }

    func tableView(_: NSTableView, viewFor _: NSTableColumn?, row: Int) -> NSView? {
        let cell = table.makeView(withIdentifier: CommitCell.id, owner: nil) as? CommitCell ?? CommitCell()
        let shownCommit = commit(row)
        cell.show(shownCommit, lanes: lanes)
        if let shownCommit, (shownCommit.selected != 0) != table.isRowSelected(row), !syncPending {
            syncPending = true
            DispatchQueue.main.async { [weak self] in self?.syncSelection() }
        }
        // The last loaded commit scrolled into view: the next page, where the event offers it, and
        // not while a view over the history takes the input.
        if row == loaded - 1, askedMore != loaded, let shown, shown.onTop,
           shown.can(GD_ACTION_history_loadMore) {
            askedMore = loaded
            core.send(gd_send_history_loadMore)
        }
        return cell
    }

    func tableViewSelectionDidChange(_: Notification) {
        guard !applying else { return }
        let shas = table.selectedRowIndexes.compactMap { commit($0).map { text($0.sha) } }
        if let shown, shown.can(GD_ACTION_commit_select), !shas.isEmpty {
            core.select(commits: shas)
        } else {
            // A click on no commit sends nothing: what the model selects stays selected.
            syncSelection()
        }
    }

    // ---- dragging commits: a drop between two rows moves them, a drop on a row squashes them, a
    // drop on a branch of the sidebar picks them onto it ----

    /// The commit of `row`, dragged with the other selected rows if it is selected, and whether the
    /// model says a reorder or a squash can write it again (`rewritable`).
    func tableView(_: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        guard let shown, shown.can(GD_ACTION_commit_drag), let dragged = commit(row) else { return nil }
        let item = NSPasteboardItem()
        item.setString(text(dragged.sha), forType: HistoryScreen.commitType)
        item.setString(dragged.rewritable != 0 ? "1" : "0", forType: HistoryScreen.rewritableType)
        return item
    }

    /// The commit a drop at `row` names: on a row, its own; between two rows or under the last, the
    /// one of the row above; none over the first row, the newest end.
    private func dropTarget(_ row: Int, _ operation: NSTableView.DropOperation) -> gd_CommitInfo? {
        operation == .on ? (row < loaded ? commit(row) : nil) : (row > 0 && row <= loaded ? commit(row - 1) : nil)
    }

    /// A drop of commits of this list, each of which can be written again, between two loaded rows,
    /// over the first or under the last, or on one: the row it names can be written again too.
    func tableView(_: NSTableView, validateDrop info: any NSDraggingInfo, proposedRow row: Int,
                   proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
        guard (info.draggingSource as? NSTableView) === table, let shown, shown.can(GD_ACTION_commit_drag),
              row <= loaded, !(operation == .on && row == loaded) else { return [] }
        let items = info.draggingPasteboard.pasteboardItems ?? []
        guard items.allSatisfy({ $0.string(forType: HistoryScreen.rewritableType) == "1" }) else { return [] }
        let target = dropTarget(row, operation)
        if operation == .on || row > 0 { guard let target, target.rewritable != 0 else { return [] } }
        return .move
    }

    /// Sends `commit.drag`: between two rows or under the last, the commits go right before the
    /// commit of the row above, so under it, and over the first row to the newest end; on a row,
    /// they are squashed into its commit.
    func tableView(_: NSTableView, acceptDrop info: any NSDraggingInfo, row: Int,
                   dropOperation operation: NSTableView.DropOperation) -> Bool {
        let shas = info.draggingPasteboard.pasteboardItems?.compactMap { $0.string(forType: HistoryScreen.commitType) }
        guard let shas, !shas.isEmpty, row <= loaded else { return false }
        let target = dropTarget(row, operation)
        if operation == .on || row > 0 { guard target != nil else { return false } }
        core.drag(commits: shas, operation == .on ? GD_DropTarget_commit : GD_DropTarget_commitList,
                  sha: target.map { text($0.sha) })
        return true
    }

    // ---- commits moved by the keyboard: the core holds which and where, and this draws them ----

    /// Shows the hint and the place of commits moved by the keyboard, or neither while none are.
    /// A move that starts gives the list the focus, which takes its keys.
    private func showMove(_ move: gd_Moving?, of shown: Shown) {
        let started = move != nil && !moving
        moving = move != nil
        moveBar.isHidden = move == nil
        placeLine.isHidden = move == nil
        carried.isHidden = move == nil
        inset()
        guard let move else {
            carriedShas = []
            placeGap = nil
            return
        }
        moveHint.stringValue = text(move.hint)
        moveDrop.enable(shown)
        moveCancel.enable(shown)
        // Just under the row of the commit the place is right before, so over the next row or
        // under the last; over the first at the newest end.
        let before = optional(move.place.has_sha, move.place.sha)
        let above = before.flatMap { sha in (0 ..< loaded).first { commit($0).map { text($0.sha) } == sha } }
        let row = above.map { min($0 + 1, loaded - 1) } ?? 0
        let gap = loaded == 0 ? 0 : above.map { table.rect(ofRow: $0).maxY } ?? table.rect(ofRow: 0).minY
        placeGap = gap
        placeLine.frame = PlaceLine.frame(over: gap, in: table.bounds)
        table.addSubview(placeLine, positioned: .above, relativeTo: nil)
        carry(list(move.shas, move.shas_len).map { text($0) })
        // The place and what is carried there show; another event leaves the list where it is
        // scrolled.
        if loaded != 0, started || row != placeRow { table.scrollToVisible(carriedSight(gap)) }
        placeRow = row
        if started { table.window?.makeFirstResponder(table) }
    }

    /// Makes the image carried of the commits `shas`, the rows of those loaded, unless it shows them.
    private func carry(_ shas: [String]) {
        if shas == carriedShas, !carried.isEmpty {
            placeCarried()
            return
        }
        carriedShas = shas
        let moved = Set(shas)
        let rows = (0 ..< loaded).filter { row in commit(row).map { moved.contains(text($0.sha)) } ?? false }
        guard let first = rows.first else {
            carried.show([], row: .zero, count: 0)
            return
        }
        let row = table.rect(ofRow: first)
        // What the table carries of a row it drags: the dragging image of its cell, which a cell
        // draws as a row that is not selected; the rows one under another, from the first one's.
        let images = rows.enumerated().compactMap { index, moved -> (NSRect, [NSDraggingImageComponent])? in
            guard let shown = commit(moved) else { return nil }
            let frame = table.frameOfCell(atColumn: 0, row: moved)
            let rect = table.rect(ofRow: moved)
            let cell = CommitCell()
            cell.appearance = table.effectiveAppearance
            cell.frame = NSRect(origin: .zero, size: frame.size)
            cell.show(shown)
            cell.layoutSubtreeIfNeeded()
            let at = NSPoint(x: frame.minX - rect.minX, y: CGFloat(index) * rect.height + frame.minY - rect.minY)
            return (NSRect(origin: at, size: frame.size), cell.draggingImageComponents)
        }
        carried.show(images, row: NSRect(origin: .zero, size: row.size), count: shas.count)
        placeCarried()
    }

    /// The image carried of the same commits, made again: the rows are of another width, or the
    /// appearance changed.
    @objc private func carryAgain() {
        guard moving, !carriedShas.isEmpty else { return }
        let shas = carriedShas
        carriedShas = []
        carry(shas)
    }

    /// Puts the rows carried just under the line, which stays in sight over the gap: they cover
    /// the row under the place, not the row above it that names it.
    @objc private func placeCarried() {
        guard moving, let gap = placeGap, loaded != 0 else { return }
        let row = table.rect(ofRow: 0)
        carried.place(carried.convert(NSPoint(x: row.minX, y: gap + CarriedRows.drop), from: table))
    }

    /// The line at `gap` and the first row carried under it with its shadow, which the list
    /// scrolls to show.
    private func carriedSight(_ gap: CGFloat) -> NSRect {
        let row = table.rect(ofRow: 0)
        return NSRect(x: row.minX, y: gap - 1, width: row.width,
                      height: 1 + CarriedRows.drop + row.height + CarriedRows.shadow)
    }

    /// While commits are moved, the arrows send the place up or down, Return drops them there and
    /// Escape ends the move; each is the move's whether the event offers its action or not. Any
    /// other key, and every key while none are moved, is the list's.
    private func moveKey(_ event: NSEvent) -> Bool {
        guard moving, let shown, let key = event.charactersIgnoringModifiers?.unicodeScalars.first?.value else {
            return false
        }
        let action: gd_action_id, send: Send
        switch Int(key) {
        case NSUpArrowFunctionKey: (action, send) = (GD_ACTION_reorder_up, gd_send_reorder_up)
        case NSDownArrowFunctionKey: (action, send) = (GD_ACTION_reorder_down, gd_send_reorder_down)
        case 0x0D, 0x03: (action, send) = (GD_ACTION_reorder_drop, gd_send_reorder_drop)
        case 0x1B: (action, send) = (GD_ACTION_reorder_cancel, gd_send_reorder_cancel)
        default: return false
        }
        if shown.can(action) { core.send(send) }
        return true
    }

    // ---- the search ----

    /// Edit › Find › Find…: the field takes the focus, its text selected.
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
        guard let shown, shown.can(GD_ACTION_history_search), search.stringValue != searchSent else { return }
        searchSent = search.stringValue
        core.send(search.stringValue, gd_send_history_search)
    }

    private func openMenu(_ row: Int) {
        guard let shown, row >= 0, row < loaded, shown.can(GD_ACTION_commit_contextMenu),
              let commit = commit(row) else { return }
        core.send(text(commit.sha), gd_send_commit_contextMenu)
    }
}
