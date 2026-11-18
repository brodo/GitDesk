// `HistoryView`: the commits of the current branch, newest first, loaded a page at a time, of
// which the user selects one or several; beside them the selected commit's details, the files
// of the selected commits and the diff of the file picked. Over the commits the field that
// compares the branch with another: while a comparison is shown, its tabs, the commits of the
// tab shown, and under them a bar of glass with the button that merges the compared branch.
// Everything shown is of the last event, which the screen keeps and reads as the C structs it
// holds; a click or a drag of commits sends an action and changes nothing here.

import AppKit
import CGitDesk

final class HistoryScreen: NSObject, Screen, NSTableViewDataSource, NSTableViewDelegate {
    let view: NSView
    private let core: Core
    /// The last event: what the list shows and which actions are offered.
    private var shown: Shown?
    private let scroll = NSScrollView()
    /// The commits. A right click on one asks for its menu.
    private let table = FileTable.MenuTable()
    private let count = headerLabel("history.count")
    /// The count of the commits of the history, which the tabs of a comparison take the place of.
    private lazy var countHeader = paneHeader([count])
    private let comparison: CompareBar
    private let notice = errorLabel(identifier: "history.notice")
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
    /// The windows read since, by the index of their first row.
    private var windows: [Int: Window] = [:]
    /// The number of loaded commits `history.loadMore` was sent at: once for each page.
    private var askedMore: Int?
    /// The selection of the rows is being set from an event, not by the user.
    private var applying = false
    /// A row drawn shows a commit whose selection the table doesn't have yet.
    private var syncPending = false
    /// How many commits are read at once.
    private static let chunk = 200
    /// The sha of a dragged commit, one per row dragged.
    private static let commitType = NSPasteboard.PasteboardType("org.gitdesk.commit")

    init(core: Core) {
        self.core = core
        details = CommitDetailsView()
        diff = DiffPane(core: core)
        files = CommittedFileList(identifier: "history.files", prefix: "commitFile") { path in
            core.send(path: path, gd_send_commitFile_select)
        }
        bottom = SplitView("history.files", [filesColumn, diff.view], minimums: [180, 320], positions: [260])
        comparison = CompareBar(core: core)
        view = NSView()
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
        table.registerForDraggedTypes([HistoryScreen.commitType])
        table.setDraggingSourceOperationMask(.move, forLocal: true)
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: 4, left: 0, bottom: 8, right: 0)
        files.files.scroll.automaticallyAdjustsContentInsets = false
        files.files.scroll.contentInsets = NSEdgeInsets(top: 4, left: 0, bottom: 8, right: 0)

        // The left: the field that compares, the count of the commits or the tabs of a comparison,
        // over the commits, which run under the bar of the merge while a comparison is shown.
        let left = NSView()
        let stack = column([comparison.field, countHeader, comparison.tabs, scroll], spacing: 0)
        for part in stack.arrangedSubviews {
            part.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        scroll.setContentHuggingPriority(.init(1), for: .vertical)
        for part in [stack, comparison.empty, comparison.mergeBar] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            left.addSubview(part)
        }
        NSLayoutConstraint.activate([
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

        // The right: the notice and the details over the files and the diff.
        let noticeBox = column([notice], insets: Metrics.inset)
        let right = column([noticeBox, details.view, detailsLine, bottom], spacing: 0)
        for part in right.arrangedSubviews {
            part.widthAnchor.constraint(equalTo: right.widthAnchor).isActive = true
        }
        bottom.setContentHuggingPriority(.init(1), for: .vertical)
        details.view.setContentHuggingPriority(.required, for: .vertical)
        let rightView = NSView()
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

        SplitView("history", [left, rightView], minimums: [240, 520], positions: [300]).pin(to: view)
    }

    func render(_ shown: Shown) {
        guard let model = gd_shown_HistoryView(shown.event.c)?.pointee else { return }
        self.shown = shown
        let commits = optional(model.has_commits, model.commits)
        loaded = Int(commits?.loaded ?? 0)
        first = commits.map { list($0.items, $0.items_len) } ?? list(nil, 0)
        windows = [:]
        notice.stringValue = model.has_notice != 0 ? text(model.notice.text) : ""
        noticeBox?.isHidden = model.has_notice == 0
        count.stringValue = text(model.commitsLabel)
        let comparing = comparison.render(optional(model.has_compare, model.compare), of: shown)
        countHeader.isHidden = comparing
        inset()

        applying = true
        table.reloadData()
        applying = false
        syncSelection()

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

    /// The last commit can scroll out from under the bar of the merge, while it shows.
    @objc private func inset() {
        let bar = comparison.mergeBar
        scroll.contentInsets = NSEdgeInsets(top: 4, left: 0, bottom: bar.isHidden ? 8 : bar.frame.height + 16, right: 0)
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
        if windows[offset] == nil { windows[offset] = core.commitRows(offset: offset, limit: HistoryScreen.chunk) }
        guard let window = windows[offset]?.c.pointee else { return nil }
        let rows = list(gd_items_commits(windows[offset]?.c), window.items_len)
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

    // ---- dragging commits: a drop between two rows moves them, a drop on a row squashes them ----

    /// The commit of `row`, dragged with the other selected rows if it is selected. Only commits the
    /// model says a reorder or a squash can write again are dragged (`rewritable`).
    func tableView(_: NSTableView, pasteboardWriterForRow row: Int) -> (any NSPasteboardWriting)? {
        guard let shown, shown.can(GD_ACTION_commit_drag), let dragged = commit(row) else { return nil }
        let rows = table.isRowSelected(row) ? table.selectedRowIndexes : IndexSet(integer: row)
        guard rows.allSatisfy({ commit($0)?.rewritable == 1 }) else { return nil }
        let item = NSPasteboardItem()
        item.setString(text(dragged.sha), forType: HistoryScreen.commitType)
        return item
    }

    /// A drop of commits of this list just above a loaded row, or on one that can be written again.
    func tableView(_: NSTableView, validateDrop info: any NSDraggingInfo, proposedRow row: Int,
                   proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
        guard (info.draggingSource as? NSTableView) === table, let shown, shown.can(GD_ACTION_commit_drag),
              row < loaded, let target = commit(row) else { return [] }
        if operation == .on, target.rewritable == 0 { return [] }
        return .move
    }

    /// Sends `commit.drag`: above a row, the commits go just after the row's commit, their new
    /// parent; on a row, they are squashed into its commit.
    func tableView(_: NSTableView, acceptDrop info: any NSDraggingInfo, row: Int,
                   dropOperation operation: NSTableView.DropOperation) -> Bool {
        let shas = info.draggingPasteboard.pasteboardItems?.compactMap { $0.string(forType: HistoryScreen.commitType) }
        guard let shas, !shas.isEmpty, row < loaded, let target = commit(row) else { return false }
        core.drag(commits: shas, operation == .on ? GD_DropTarget_commit : GD_DropTarget_commitList,
                  sha: text(target.sha))
        return true
    }

    private func openMenu(_ row: Int) {
        guard let shown, row >= 0, row < loaded, shown.can(GD_ACTION_commit_contextMenu),
              let commit = commit(row) else { return }
        core.send(commit: text(commit.sha), gd_send_commit_contextMenu)
    }
}

/// The selected commit, `CommitDetails`: its summary, its description, and under them who wrote
/// it, with the initials of the author, the name and the email, when, its short sha and its tags.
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
/// its byline, the mark of a merge, and an arrow while the core marks it as not pushed.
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
