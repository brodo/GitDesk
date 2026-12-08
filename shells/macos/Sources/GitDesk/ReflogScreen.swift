// `ReflogView`: where HEAD was, newest first, each entry with what moved HEAD there over its
// commit's short sha, summary and when; beside them the details of the commit of the entry
// selected and what moved HEAD to it, over the files of the commit and the diff of the file
// picked, as the history shows a commit, or a placeholder while none is selected. A right click on
// an entry asks for its menu. Everything shown is of the last event; a click sends an action and
// changes nothing here.

import AppKit
import CGitDesk

@MainActor
final class ReflogScreen: NSObject, Screen, NSTableViewDataSource, NSTableViewDelegate {
    /// The list: its title and count over the entries.
    private let listPane = NSView()
    /// The detail: the commit of the entry selected, or the placeholder.
    private let detailPane = NSView()
    private let core: Core
    /// The last event: what the list shows and which actions are offered.
    private var shown: Shown?
    private let scroll = NSScrollView()
    private let table = MenuTable()
    private let count: NSTextField = {
        let count = headerLabel("reflog.count")
        count.setContentCompressionResistancePriority(.required, for: .horizontal)
        return count
    }()
    /// The notice, which shows while the model has one.
    private let notice = NoticeBox(identifier: "reflog.notice")
    private let details: CommitDetailsView
    /// What moved HEAD to the entry selected, and when, under its commit.
    private let moved = label(size: NSFont.smallSystemFontSize)
    /// The line under the details and what moved HEAD, which shows with them.
    private let detailsLine = separator(vertical: false)
    private let filesLabel = headerLabel("reflog.filesLabel")
    private let files: CommittedFileList
    private let filesColumn = NSView()
    private let diff: DiffPane
    /// The files and the diff, side by side, as the history has them.
    private let bottom: SplitView
    /// The detail reaches the foot of the pane while an entry is selected, its files and diff
    /// taking the room under the details; with none, it is as tall as the notice.
    private var fills: NSLayoutConstraint!
    private let placeholder = label()
    private let placeholderView = NSView()
    /// The entries the event carries.
    private var rows: UnsafeBufferPointer<gd_ReflogRow> = list(nil, 0)
    /// What the rows drawn were made of: an event that says the same is not drawn again.
    private var rowsShown: UInt64?
    /// The selection of the rows is being set from an event, not by the user.
    private var applying = false

    init(core: Core) {
        self.core = core
        details = CommitDetailsView(core: core)
        diff = DiffPane(core: core)
        files = CommittedFileList(identifier: "reflog.files", prefix: "commitFile") { path in
            core.send(path, gd_send_commitFile_select)
        }
        bottom = SplitView("reflog.files", [filesColumn, diff.view], minimums: [180, 320], positions: [260])
        super.init()
        setUpList(table, in: scroll, column: "entry")
        table.tableColumns[0].resizingMask = .autoresizingMask
        table.rowHeight = 44
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.allowsEmptySelection = true
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityIdentifier("reflog.entries")
        table.asked = { [weak self] row in self?.openMenu(row) }
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: 4, left: 0, bottom: 8, right: 0)

        // The list: the title and the count over the entries.
        let title = headerLabel("reflog.title")
        title.textColor = .labelColor
        title.stringValue = GD_TEXT_reflog
        let stack = column([paneHeader([title, count]), scroll], spacing: 0)
        for part in stack.arrangedSubviews {
            part.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        scroll.setContentHuggingPriority(.init(1), for: .vertical)
        stack.translatesAutoresizingMaskIntoConstraints = false
        listPane.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: listPane.safeAreaLayoutGuide.topAnchor),
            stack.leadingAnchor.constraint(equalTo: listPane.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: listPane.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: listPane.bottomAnchor),
        ])

        // The files of the commit, under their count, which lines up with the names of the files.
        files.files.scroll.automaticallyAdjustsContentInsets = false
        files.files.scroll.contentInsets = NSEdgeInsets(top: 4, left: 0, bottom: 8, right: 0)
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

        // The detail: the notice, the commit and what moved HEAD to it, over the files and the
        // diff; the placeholder in the middle while no entry is selected.
        moved.textColor = .secondaryLabelColor
        moved.lineBreakMode = .byTruncatingTail
        moved.setAccessibilityIdentifier("reflog.moved")
        let movedRow = row([symbol("arrow.counterclockwise", size: 11), moved], spacing: 4)
        movedRow.edgeInsets = NSEdgeInsets(top: 0, left: 16, bottom: 14, right: 16)
        let right = column([notice.view, details.view, movedRow, detailsLine, bottom], spacing: 0)
        for part in [notice.view, details.view, detailsLine, bottom] {
            part.widthAnchor.constraint(equalTo: right.widthAnchor).isActive = true
        }
        bottom.setContentHuggingPriority(.init(1), for: .vertical)
        // The files and the diff keep room under a description expanded, which scrolls in the rest.
        bottom.heightAnchor.constraint(greaterThanOrEqualToConstant: 160).isActive = true
        details.view.setContentHuggingPriority(.required, for: .vertical)
        fills = right.bottomAnchor.constraint(equalTo: detailPane.bottomAnchor)
        let image = NSImageView()
        image.image = SidebarIcon.reflog.image(.default)
        image.image?.size = NSSize(width: 44, height: 44)
        image.contentTintColor = .tertiaryLabelColor
        placeholder.textColor = .secondaryLabelColor
        placeholder.alignment = .center
        placeholder.setAccessibilityIdentifier("reflog.placeholder")
        let middle = column([image, placeholder], spacing: 12)
        middle.alignment = .centerX
        middle.translatesAutoresizingMaskIntoConstraints = false
        placeholderView.addSubview(middle)
        for part in [right, placeholderView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            detailPane.addSubview(part)
        }
        NSLayoutConstraint.activate([
            right.topAnchor.constraint(equalTo: detailPane.safeAreaLayoutGuide.topAnchor),
            right.leadingAnchor.constraint(equalTo: detailPane.leadingAnchor),
            right.trailingAnchor.constraint(equalTo: detailPane.trailingAnchor),
            right.bottomAnchor.constraint(lessThanOrEqualTo: detailPane.bottomAnchor),
            placeholderView.topAnchor.constraint(equalTo: detailPane.safeAreaLayoutGuide.topAnchor),
            placeholderView.leadingAnchor.constraint(equalTo: detailPane.leadingAnchor),
            placeholderView.trailingAnchor.constraint(equalTo: detailPane.trailingAnchor),
            placeholderView.bottomAnchor.constraint(equalTo: detailPane.bottomAnchor),
            middle.centerXAnchor.constraint(equalTo: placeholderView.centerXAnchor),
            middle.centerYAnchor.constraint(equalTo: placeholderView.centerYAnchor),
            middle.widthAnchor.constraint(lessThanOrEqualTo: placeholderView.widthAnchor, constant: -40),
        ])
    }

    var content: ScreenContent {
        .panes(list: listPane, detail: detailPane, leastList: 240, leastDetail: 420)
    }

    func render(_ shown: Shown) {
        guard let model = gd_shown_ReflogView(shown.window)?.pointee else { return }
        self.shown = shown
        notice.show(optional(model.has_notice, model.notice).map { text($0.text) })
        count.stringValue = text(model.count)
        rows = model.has_rows != 0 ? list(model.rows, model.rows_len) : list(nil, 0)
        let key: UInt64? = model.has_rows != 0 ? model.rowsKey : nil
        if key != rowsShown {
            rowsShown = key
            applying = true
            table.reloadData()
            applying = false
        }
        syncSelection()
        let commit = optional(model.has_commit, model.commit)
        details.render(commit, of: shown)
        let said = optional(model.has_moved, model.moved)
        moved.stringValue = said ?? ""
        moved.superview?.isHidden = said == nil
        detailsLine.isHidden = commit == nil
        // The files of the entry's commit and the diff of the one picked, as the history's.
        filesLabel.stringValue = optional(model.has_filesLabel, model.filesLabel) ?? ""
        files.render(model.has_files != 0 ? list(model.files, model.files_len) : list(nil, 0), of: shown,
                     canSelect: shown.can(GD_ACTION_commitFile_select))
        bottom.hide(0, model.has_files == 0 && model.has_filesLabel == 0)
        diff.render(model.diff, of: shown)
        bottom.isHidden = commit == nil
        fills.isActive = commit != nil
        placeholder.stringValue = text(model.placeholder)
        placeholderView.isHidden = commit != nil
    }

    /// Selects the row of the entry the model says is selected.
    private func syncSelection() {
        let selected = rows.firstIndex { $0.selected != 0 }
        let wanted = selected.map { IndexSet(integer: $0) } ?? IndexSet()
        guard wanted != table.selectedRowIndexes else { return }
        applying = true
        table.selectRowIndexes(wanted, byExtendingSelection: false)
        applying = false
        if let selected { table.scrollRowToVisible(selected) }
    }

    func numberOfRows(in _: NSTableView) -> Int {
        rows.count
    }

    func tableView(_: NSTableView, viewFor _: NSTableColumn?, row: Int) -> NSView? {
        let cell = table.makeView(withIdentifier: ReflogCell.id, owner: nil) as? ReflogCell ?? ReflogCell()
        if row < rows.count { cell.show(rows[row]) }
        return cell
    }

    func tableViewSelectionDidChange(_: Notification) {
        guard !applying else { return }
        let row = table.selectedRow
        if let shown, shown.can(GD_ACTION_reflog_entry_select), row >= 0, row < rows.count {
            core.send(gd_ReflogChoice(entry: rows[row].entry), gd_send_reflog_entry_select)
        } else {
            // A click on no entry sends nothing: what the model selects stays selected.
            syncSelection()
        }
    }

    private func openMenu(_ row: Int) {
        guard let shown, row >= 0, row < rows.count, shown.can(GD_ACTION_reflog_entry_contextMenu) else { return }
        core.send(text(rows[row].sha), gd_send_reflog_entry_contextMenu)
    }
}

/// A row of the reflog: the initials of the author of its commit, what moved HEAD there and the
/// commit's tags, over the commit's short sha, its summary and when HEAD moved.
final class ReflogCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("reflogEntry")
    private let avatar = Avatar(size: 24)
    private let subject = NSTextField(labelWithString: "")
    private let byline = NSTextField(labelWithString: "")
    private let tags = row([], spacing: 4)

    init() {
        super.init(frame: .zero)
        identifier = ReflogCell.id
        for text in [subject, byline] {
            text.lineBreakMode = .byTruncatingTail
            text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        subject.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        byline.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        byline.textColor = .secondaryLabelColor
        tags.setContentHuggingPriority(.required, for: .horizontal)
        tags.setContentCompressionResistancePriority(.required, for: .horizontal)
        let top = row([subject, tags], spacing: 6)
        let lines = column([top, byline], spacing: 2)
        top.widthAnchor.constraint(lessThanOrEqualTo: lines.widthAnchor).isActive = true
        byline.widthAnchor.constraint(lessThanOrEqualTo: lines.widthAnchor).isActive = true
        lines.setContentHuggingPriority(.init(1), for: .horizontal)
        lines.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let stack = row([avatar, lines], spacing: 10)
        stack.distribution = .fill
        // A commit without initials keeps their place, so the lines of the rows line up.
        stack.detachesHiddenViews = false
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 6, bottom: 0, right: 6)
        stack.pin(to: self)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// The initials and the tags turn white on the background of a selection that has the focus.
    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { emphasize() }
    }

    private func emphasize() {
        let emphasized = backgroundStyle == .emphasized
        avatar.emphasize(emphasized)
        for case let badge as Badge in tags.arrangedSubviews { badge.emphasize(emphasized) }
    }

    func show(_ entry: gd_ReflogRow) {
        subject.stringValue = text(entry.subject)
        subject.setAccessibilityIdentifier("entry:\(entry.entry)")
        byline.stringValue = text(entry.byline)
        byline.setAccessibilityIdentifier("entryByline:\(entry.entry)")
        avatar.show(optional(entry.has_initials, entry.initials))
        tags.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for name in list(entry.tags, entry.tags_len).map({ text($0) }) {
            tags.addArrangedSubview(TagBadge(name, identifier: "entryTag:\(name)"))
        }
        emphasize()
    }
}
