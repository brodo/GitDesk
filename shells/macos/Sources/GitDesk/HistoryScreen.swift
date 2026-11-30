// `HistoryView`: the commits of the current branch, or of the branch the sidebar shows, under a
// header that names it and counts them, newest first, loaded a page at a time, of which the user
// selects one or several; beside them the selected commit's details, the files
// of the selected commits and the diff of the file picked. Over the commits the field that
// compares the branch with another: while a comparison is shown, its tabs, the commits of the
// tab shown, and under them a bar of glass with the button that merges the compared branch.
// While commits are moved by the keyboard, the hint over the commits with its buttons, the place
// they would go as the line a drop there shows, and under it their rows, lifted; the arrows,
// Return and Escape are the move's while the list has the focus.
// Everything shown is of the last event, which the screen keeps and reads as the C structs it
// holds; a click, a key or a drag of commits sends an action and changes nothing here.

import AppKit
import CGitDesk

@MainActor
final class HistoryScreen: NSObject, Screen, NSTableViewDataSource, NSTableViewDelegate {
    /// The list: the comparison and the commits.
    private let listPane = NSView()
    /// The detail: the commit's details over its files and the diff.
    private let detailPane = NSView()
    private let core: Core
    /// The last event: what the list shows and which actions are offered.
    private var shown: Shown?
    private let scroll = NSScrollView()
    /// The commits. A right click on one asks for its menu.
    private let table = FileTable.MenuTable()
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
    private let notice = NoticeBar(identifier: "history.notice")
    /// The notice, inset, which shows while the model has one.
    private var noticeBox: NSView?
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
        details = CommitDetailsView()
        diff = DiffPane(core: core)
        files = CommittedFileList(identifier: "history.files", prefix: "commitFile") { path in
            core.send(path: path, gd_send_commitFile_select)
        }
        bottom = SplitView("history.files", [filesColumn, diff.view], minimums: [180, 320], positions: [260])
        comparison = CompareBar(core: core)
        moveDrop = ActionButton(GD_TEXT_move_here, identifier: "reorder.drop") { core.send(gd_send_reorder_drop) }
        moveDrop.stands = GD_ACTION_reorder_drop
        moveDrop.tintProminence = .primary
        moveCancel = ActionButton(GD_TEXT_cancel, identifier: "reorder.cancel") { core.send(gd_send_reorder_cancel) }
        moveCancel.stands = GD_ACTION_reorder_cancel
        for button in [moveCancel, moveDrop] {
            button.controlSize = .small
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        moveHint.textColor = .labelColor
        moveHint.setContentHuggingPriority(.init(1), for: .horizontal)
        super.init()
        files.contextMenu = { [weak self] path in
            guard let shown = self?.shown, shown.can(GD_ACTION_commitFile_contextMenu) else { return }
            core.send(path: path, gd_send_commitFile_contextMenu)
        }

        let commits = NSTableColumn(identifier: .init("commit"))
        commits.resizingMask = .autoresizingMask
        table.addTableColumn(commits)
        table.headerView = nil
        table.rowHeight = 44
        table.style = .inset
        table.backgroundColor = .clear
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
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: 4, left: 0, bottom: 8, right: 0)
        files.files.scroll.automaticallyAdjustsContentInsets = false
        files.files.scroll.contentInsets = NSEdgeInsets(top: 4, left: 0, bottom: 8, right: 0)

        // The list: the field that compares, the count of the commits or the tabs of a comparison,
        // the hint of a move, over the commits, which run under the bar of the merge while a
        // comparison is shown.
        let left = listPane
        let stack = column([comparison.field, countHeader, comparison.tabs, moveBar, scroll], spacing: 0)
        moveBar.isHidden = true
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
            comparison.mergeBar.leadingAnchor.constraint(equalTo: left.leadingAnchor, constant: 8),
            comparison.mergeBar.trailingAnchor.constraint(equalTo: left.trailingAnchor, constant: -8),
            comparison.mergeBar.bottomAnchor.constraint(equalTo: left.bottomAnchor, constant: -8),
        ])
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
        let noticeBox = column([notice], insets: 8)
        notice.widthAnchor.constraint(equalTo: noticeBox.widthAnchor, constant: -16).isActive = true
        let right = column([noticeBox, details.view, detailsLine, bottom], spacing: 0)
        for part in right.arrangedSubviews {
            part.widthAnchor.constraint(equalTo: right.widthAnchor).isActive = true
        }
        bottom.setContentHuggingPriority(.init(1), for: .vertical)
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
        noticeBox.isHidden = true
        self.noticeBox = noticeBox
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
        let same = key == rowsShown
        rowsShown = key
        if !same { ranges = [:] }
        notice.show(optional(model.has_notice, model.notice).map { text($0.text) })
        noticeBox?.isHidden = notice.isHidden
        title.stringValue = text(model.title)
        count.stringValue = text(model.commitsLabel)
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

        details.render(optional(model.has_commit, model.commit))
        detailsLine.isHidden = model.has_commit == 0
        filesLabel.stringValue = optional(model.has_filesLabel, model.filesLabel) ?? ""
        files.render(model.has_files != 0 ? list(model.files, model.files_len) : list(nil, 0),
                     canSelect: shown.can(GD_ACTION_commitFile_select))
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

    /// The commit at `index`, read with its neighbours if the event didn't carry it.
    private func commit(_ index: Int) -> gd_CommitInfo? {
        if index < first.count { return first[index] }
        let offset = index / HistoryScreen.chunk * HistoryScreen.chunk
        if ranges[offset] == nil { ranges[offset] = core.commitRows(offset: offset, limit: HistoryScreen.chunk) }
        guard let range = ranges[offset]?.c.pointee else { return nil }
        let rows = list(gd_items_commits(ranges[offset]?.c), range.items_len)
        return index - offset < rows.count ? rows[index - offset] : nil
    }

    func numberOfRows(in _: NSTableView) -> Int {
        loaded
    }

    func tableView(_: NSTableView, viewFor _: NSTableColumn?, row: Int) -> NSView? {
        let cell = table.makeView(withIdentifier: CommitCell.id, owner: nil) as? CommitCell ?? CommitCell()
        let shownCommit = commit(row)
        cell.show(shownCommit)
        if let shownCommit, (shownCommit.selected != 0) != table.isRowSelected(row), !syncPending {
            syncPending = true
            DispatchQueue.main.async { [weak self] in self?.syncSelection() }
        }
        // The last loaded commit scrolled into view: the next page, where the event offers it, and
        // not while a view over the history takes the input.
        if row == loaded - 1, askedMore != loaded, let shown, shown.kind == GD_KIND_MAIN,
           shown.can(GD_ACTION_history_loadMore) {
            askedMore = loaded
            core.send(gd_send_history_loadMore)
        }
        return cell
    }

    func tableViewSelectionDidChange(_: Notification) {
        guard !applying, let shown, shown.can(GD_ACTION_commit_select) else { return }
        let shas = table.selectedRowIndexes.compactMap { commit($0).map { text($0.sha) } }
        if !shas.isEmpty { core.select(commits: shas) }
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

    private func openMenu(_ row: Int) {
        guard let shown, row >= 0, row < loaded, shown.can(GD_ACTION_commit_contextMenu),
              let commit = commit(row) else { return }
        core.send(commit: text(commit.sha), gd_send_commit_contextMenu)
    }
}

/// The line a drop between two rows shows, as the table draws it during a drag, which it draws at
/// no other time: where commits moved by the keyboard would go. It takes no click.
final class PlaceLine: NSView {
    /// How far the line keeps from each side of the table: the inset of its rows.
    private static let inset: CGFloat = 10

    /// The line over the gap at `gap` of a table of `bounds`, as the table frames its own: across
    /// the rows, two points thick, the gap in its middle.
    static func frame(over gap: CGFloat, in bounds: NSRect) -> NSRect {
        NSRect(x: bounds.minX + inset, y: gap - 1, width: max(bounds.width - 2 * inset, 0), height: 2)
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityIdentifier("reorder.place")
        wantsLayer = true
        layer?.zPosition = 10
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// A bar of square ends in the color of a selection that has the focus, which follows the
    /// accent color, as the table's.
    override func draw(_: NSRect) {
        NSColor.selectedContentBackgroundColor.setFill()
        bounds.fill()
    }

    override func hitTest(_: NSPoint) -> NSView? {
        nil
    }
}

/// The commits moved by the keyboard, carried at the place they would go as rows lifted from the
/// list: on a backing of the list's color with the corners, the inset and the height of a row's
/// selection and a soft shadow, the dragging image of each row's cell, which draws it as a row not
/// selected, one row under another, and with several rows the system's badge with their count. It
/// hangs just under the line, which it leaves in sight, lies over the whole list, whose bounds
/// clip it, and takes no click.
final class CarriedRows: NSView {
    /// How far under the gap the rows hang: the line's lower half and room under it that the
    /// shadow, which reaches up less than it, leaves clear.
    static let drop: CGFloat = 4
    /// How far the shadow reaches under the rows.
    static let shadow: CGFloat = 8
    /// The rows on their backing, and the badge; the first row at its origin.
    private let content = Flipped()
    private let backing = Backing()
    private let badge = CountBadge()
    /// The images of the rows' cells.
    private var rows: [NSView] = []
    /// Called when the appearance changes, which the images of the rows were made in.
    var changedAppearance: () -> Void = {}

    /// It shows no row.
    var isEmpty: Bool {
        rows.isEmpty
    }

    override var isFlipped: Bool {
        true
    }

    init() {
        super.init(frame: .zero)
        setAccessibilityIdentifier("reorder.carried")
        wantsLayer = true
        layer?.masksToBounds = true
        content.wantsLayer = true
        // Nothing of the rows, their shadow neither, is drawn over their top edge: the line over
        // them stays as the table draws its own.
        content.layer?.masksToBounds = true
        addSubview(content)
        content.addSubview(backing)
        content.addSubview(badge)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// Shows the rows, each the frame of its cell from the first row's origin and the image
    /// components the cell gives a drag, on a backing of as many rows of the size of `row`, and
    /// the badge where they are `count` commits, more than one.
    func show(_ cells: [(frame: NSRect, parts: [NSDraggingImageComponent])], row: NSRect, count: Int) {
        rows.forEach { $0.removeFromSuperview() }
        rows = cells.flatMap { cell in
            cell.parts.map { part in
                let image = NSImageView(frame: part.frame.offsetBy(dx: cell.frame.minX, dy: cell.frame.minY))
                image.image = part.contents as? NSImage
                image.imageScaling = .scaleAxesIndependently
                return image
            }
        }
        for image in rows {
            content.addSubview(image, positioned: .below, relativeTo: badge)
        }
        // The rows' selection: inset from the sides of the row, as tall as the rows.
        let inset = PlaceLine.frame(over: 0, in: row)
        backing.frame = NSRect(x: inset.minX, y: 0, width: inset.width, height: row.height * CGFloat(cells.count))
        backing.isHidden = cells.isEmpty
        // On the corner of the first row's initials, as a count sits on an icon.
        badge.show(count)
        badge.isHidden = count < 2 || cells.isEmpty
        let initials = cells.first?.frame.minX ?? 0
        badge.setFrameOrigin(NSPoint(x: initials + 28 - badge.frame.width / 2, y: 10 - badge.frame.height / 2))
        let height = backing.frame.maxY + CarriedRows.shadow
        content.frame = NSRect(origin: content.frame.origin, size: NSSize(width: row.width, height: height))
    }

    /// Puts the first row's origin at `origin`.
    func place(_ origin: NSPoint) {
        content.setFrameOrigin(origin)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        changedAppearance()
    }

    override func hitTest(_: NSPoint) -> NSView? {
        nil
    }

    private final class Flipped: NSView {
        override var isFlipped: Bool {
            true
        }
    }

    /// The lifted rows' ground: the list's color, which follows light, dark and increased contrast,
    /// rounded as a row's selection, edged by a separator, with a soft shadow under it.
    private final class Backing: NSView {
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            let lift = NSShadow()
            lift.shadowColor = NSColor.shadowColor.withAlphaComponent(0.3)
            // Cast down and soft, under and beside the rows.
            lift.shadowBlurRadius = 4
            lift.shadowOffset = NSSize(width: 0, height: -3)
            shadow = lift
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder) {
            fatalError("not used")
        }

        override var wantsUpdateLayer: Bool {
            true
        }

        override func updateLayer() {
            layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
            layer?.borderColor = NSColor.separatorColor.cgColor
            layer?.borderWidth = 1
            layer?.cornerRadius = 7
        }
    }
}

/// The badge a drag of several items shows: their count, white on a red circle.
private final class CountBadge: NSView {
    private var count = ""

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 20, height: 20))
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    func show(_ count: Int) {
        self.count = count.formatted()
        let width = max(20, words.size().width + 12)
        setFrameSize(NSSize(width: width, height: 20))
        needsDisplay = true
    }

    private var words: NSAttributedString {
        NSAttributedString(string: count, attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .bold), .foregroundColor: NSColor.white,
        ])
    }

    override func draw(_: NSRect) {
        NSColor.systemRed.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        let size = words.size()
        words.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
    }
}

/// The selected commit, `CommitDetails`: its summary, its description, and under them who wrote
/// it, with the initials of the author, the name and the email, when, its short sha and its tags.
@MainActor
final class CommitDetailsView {
    let view: NSStackView
    private let summary = label(size: 15)
    private let details = label()
    private let avatar = Avatar(size: 20)
    private let author = NSTextField(labelWithString: "")
    private let email = NSTextField(labelWithString: "")
    private let authorItem: NSStackView
    private let date = NSTextField(labelWithString: "")
    private let dateItem: NSStackView
    private let sha = NSTextField(labelWithString: "")
    private let tags = row([], spacing: 4)

    init() {
        summary.font = .systemFont(ofSize: 15, weight: .semibold)
        summary.isSelectable = true
        details.isSelectable = true
        details.maximumNumberOfLines = 8
        details.textColor = .secondaryLabelColor
        author.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        email.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        email.textColor = .secondaryLabelColor
        email.isSelectable = true
        email.lineBreakMode = .byTruncatingTail
        email.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        avatar.text.setAccessibilityIdentifier("history.initials")
        date.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        date.textColor = .secondaryLabelColor
        sha.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        sha.textColor = .secondaryLabelColor
        sha.isSelectable = true
        for (text, id) in [(summary, "history.summary"), (details, "history.description"), (author, "history.author"),
                           (email, "history.email"), (date, "history.date"), (sha, "history.sha")] {
            text.setAccessibilityIdentifier(id)
        }
        authorItem = row([avatar, author, email], spacing: 6)
        dateItem = row([symbol("clock", size: 11), date], spacing: 4)
        let shaItem = row([symbol("number", size: 11), sha], spacing: 3)
        let meta = row([authorItem, dateItem, shaItem, tags], spacing: 16)
        // The items keep to each other, the tags too, whatever width the details have.
        meta.setHuggingPriority(.defaultHigh, for: .horizontal)
        email.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        view = column([summary, details, meta], spacing: 6)
        view.setCustomSpacing(10, after: details)
        view.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        for part in [summary, details] {
            part.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            part.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -32).isActive = true
        }
    }

    /// Shows `commit`, nil while not one commit is selected.
    func render(_ commit: gd_CommitDetails?) {
        view.isHidden = commit == nil
        guard let commit else { return }
        summary.stringValue = text(commit.summary)
        let description = optional(commit.has_description, commit.description)
        details.stringValue = description ?? ""
        details.isHidden = description == nil
        let name = optional(commit.has_authorName, commit.authorName)
        let address = optional(commit.has_authorEmail, commit.authorEmail)
        author.stringValue = name ?? ""
        author.isHidden = name == nil
        email.stringValue = address ?? ""
        email.isHidden = address == nil
        avatar.show(optional(commit.has_initials, commit.initials))
        authorItem.isHidden = name == nil && address == nil
        let when = optional(commit.has_date, commit.date)
        date.stringValue = when ?? ""
        dateItem.isHidden = when == nil
        sha.stringValue = text(commit.shortSha)
        tags.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for name in list(commit.tags, commit.tags_len).map({ text($0) }) {
            tags.addArrangedSubview(TagBadge(name, identifier: "detailTag:\(name)"))
        }
    }
}

/// The name of a tag on a tinted capsule. Its identifier is that of its text.
final class TagBadge: Badge {
    init(_ name: String, identifier: String) {
        super.init(name, tint: .systemBlue, symbolName: "tag.fill")
        text.setAccessibilityIdentifier(identifier)
    }
}

/// A row of the history: the initials of its author, the summary of a commit and its tags over
/// its byline, the mark of a merge, and an arrow while the core marks it as not pushed, each mark
/// with the core's words as its help and its accessibility label.
final class CommitCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("commit")
    private let avatar = Avatar(size: 24)
    private let summary = NSTextField(labelWithString: "")
    private let byline = NSTextField(labelWithString: "")
    private let tags = row([], spacing: 4)
    private let merge = symbol("arrow.triangle.merge", size: 12)
    private let unpushed = symbol("arrow.up.circle", size: 13)

    init() {
        super.init(frame: .zero)
        identifier = CommitCell.id
        merge.toolTip = GD_TEXT_merge_commit_help
        merge.setAccessibilityLabel(GD_TEXT_merge_commit_help)
        unpushed.toolTip = GD_TEXT_unpushed_commit_help
        unpushed.setAccessibilityLabel(GD_TEXT_unpushed_commit_help)
        for text in [summary, byline] {
            text.lineBreakMode = .byTruncatingTail
            text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        summary.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        byline.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        byline.textColor = .secondaryLabelColor
        // The tags follow the summary, so the byline under them keeps the width of the row.
        tags.setContentHuggingPriority(.required, for: .horizontal)
        tags.setContentCompressionResistancePriority(.required, for: .horizontal)
        let top = row([summary, tags], spacing: 6)
        let lines = column([top, byline], spacing: 2)
        top.widthAnchor.constraint(lessThanOrEqualTo: lines.widthAnchor).isActive = true
        byline.widthAnchor.constraint(lessThanOrEqualTo: lines.widthAnchor).isActive = true
        lines.setContentHuggingPriority(.init(1), for: .horizontal)
        lines.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        // The marks take room only while they show, so a summary is cut no sooner than it must.
        let marks = row([merge, unpushed], spacing: 6)
        marks.setHuggingPriority(.required, for: .horizontal)
        let stack = row([avatar, lines, marks], spacing: 6)
        // The lines take the width the others leave, however short their text.
        stack.distribution = .fill
        stack.setCustomSpacing(10, after: avatar)
        // A commit without initials keeps their place, so the summaries line up.
        stack.detachesHiddenViews = false
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 6, bottom: 0, right: 6)
        stack.pin(to: self)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// The row's labels and marks turn white on the background of a selection that has the focus;
    /// so do the initials and the tags, which have colours of their own.
    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { emphasize() }
    }

    private func emphasize() {
        let emphasized = backgroundStyle == .emphasized
        avatar.emphasize(emphasized)
        for case let badge as Badge in tags.arrangedSubviews { badge.emphasize(emphasized) }
    }

    /// Shows `commit`; a commit that could not be read is blank until the next event.
    func show(_ commit: gd_CommitInfo?) {
        let sha = text(commit?.sha)
        summary.stringValue = text(commit?.summary)
        summary.setAccessibilityIdentifier("commit:\(sha)")
        let said = commit.flatMap { optional($0.has_byline, $0.byline) }
        byline.stringValue = said ?? ""
        byline.isHidden = said == nil
        byline.setAccessibilityIdentifier("byline:\(sha)")
        avatar.show(commit.flatMap { optional($0.has_initials, $0.initials) })
        avatar.text.setAccessibilityIdentifier("initials:\(sha)")
        tags.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for name in list(commit?.tags, commit?.tags_len ?? 0).map({ text($0) }) {
            tags.addArrangedSubview(TagBadge(name, identifier: "tag:\(name)"))
        }
        emphasize()
        merge.isHidden = commit?.merge != 1
        merge.setAccessibilityIdentifier("merge:\(sha)")
        unpushed.isHidden = commit?.unpushed != 1
        unpushed.setAccessibilityIdentifier("unpushed:\(sha)")
    }
}
