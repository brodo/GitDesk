// `HistoryView`: the commits of the current branch, newest first, loaded a page at a time, of
// which the user selects one or several; and the tabs that switch between the changes and the
// history. Everything shown is of the last event, which the screen keeps and reads as the C
// structs it holds; a click sends an action and changes nothing here.

import AppKit
import CGitDesk

final class HistoryScreen: NSObject, Screen, NSTableViewDataSource, NSTableViewDelegate {
    let view: NSView
    private let core: Core
    /// The last event: what the list shows and which actions are offered.
    private var shown: Shown?
    private let tabs: ViewTabs
    private let scroll = NSScrollView()
    /// The commits. The core has no words for the items of a commit's menu, so a right click
    /// asks for none.
    private let table = NSTableView()
    private let notice = errorLabel(identifier: "history.notice")
    /// How many commits are loaded: the rows of the list.
    private var loaded = 0
    /// The first commits, which the event carries.
    private var first: UnsafeBufferPointer<gd_CommitInfo> = list(nil, 0)
    /// The windows read since, by the index of their first row.
    private var windows: [Int: Window] = [:]
    /// The number of loaded commits `history.loadMore` was sent at: once for each page.
    private var askedMore: Int?
    /// The rows are being reloaded from an event, not selected by the user.
    private var applying = false
    /// How many commits are read at once.
    private static let chunk = 200

    init(core: Core) {
        self.core = core
        tabs = ViewTabs(core: core)
        view = NSView()
        super.init()

        let commits = NSTableColumn(identifier: .init("commit"))
        commits.resizingMask = .autoresizingMask
        table.addTableColumn(commits)
        table.headerView = nil
        table.rowHeight = 28
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.allowsMultipleSelection = true
        table.allowsEmptySelection = true
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityIdentifier("history.commits")
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder

        let header = column([tabs.view], insets: 10)
        let left = NSStackView(views: [header, scroll])
        left.orientation = .vertical
        left.spacing = 0
        left.alignment = .leading
        for part in [header, scroll] as [NSView] {
            part.widthAnchor.constraint(equalTo: left.widthAnchor).isActive = true
        }
        left.width(320)

        let right = NSView()
        notice.translatesAutoresizingMaskIntoConstraints = false
        right.addSubview(notice)
        NSLayoutConstraint.activate([
            notice.leadingAnchor.constraint(equalTo: right.leadingAnchor, constant: 10),
            notice.trailingAnchor.constraint(equalTo: right.trailingAnchor, constant: -10),
            notice.bottomAnchor.constraint(equalTo: right.bottomAnchor, constant: -8),
        ])

        let line = NSBox()
        line.boxType = .separator
        for part in [left, line, right] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
            part.topAnchor.constraint(equalTo: view.topAnchor).isActive = true
            part.bottomAnchor.constraint(equalTo: view.bottomAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            left.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            line.leadingAnchor.constraint(equalTo: left.trailingAnchor),
            right.leadingAnchor.constraint(equalTo: line.trailingAnchor),
            right.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
    }

    func render(_ shown: Shown) {
        guard let model = gd_shown_HistoryView(shown.event.c)?.pointee else { return }
        self.shown = shown
        tabs.render(shown)
        let commits = optional(model.has_commits, model.commits)
        loaded = Int(commits?.loaded ?? 0)
        first = commits.map { list($0.items, $0.items_len) } ?? list(nil, 0)
        windows = [:]
        notice.stringValue = model.has_notice != 0 ? text(model.notice.text) : ""
        // The model doesn't say which commits are selected, so the table keeps the rows the user
        // selected: it is told the rows changed, which keeps its selection, not reloaded.
        applying = true
        table.noteNumberOfRowsChanged()
        table.reloadData(forRowIndexes: IndexSet(integersIn: 0 ..< loaded), columnIndexes: [0])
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
        cell.show(commit(row))
        // The last loaded commit scrolled into view: the next page, where the event offers it.
        if row == loaded - 1, askedMore != loaded, let shown, shown.can(GD_ACTION_history_loadMore) {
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
}

/// A row of the history: the summary of a commit, its tags, and an arrow while it is not pushed.
final class CommitCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("commit")
    private let summary = NSTextField(labelWithString: "")
    private let tags = row([], spacing: 4)
    private let unpushed = NSImageView()

    init() {
        super.init(frame: .zero)
        identifier = CommitCell.id
        summary.lineBreakMode = .byTruncatingTail
        summary.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        summary.setContentHuggingPriority(.init(1), for: .horizontal)
        unpushed.image = NSImage(systemSymbolName: "arrow.up.circle", accessibilityDescription: nil)
        unpushed.contentTintColor = .secondaryLabelColor
        unpushed.setContentHuggingPriority(.required, for: .horizontal)
        tags.setContentHuggingPriority(.required, for: .horizontal)
        let stack = row([summary, tags, unpushed], spacing: 6)
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
        stack.pin(to: self)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// Shows `commit`; a commit that could not be read is blank until the next event.
    func show(_ commit: gd_CommitInfo?) {
        let sha = text(commit?.sha)
        summary.stringValue = text(commit?.summary)
        summary.setAccessibilityIdentifier("commit:\(sha)")
        tags.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for name in list(commit?.tags, commit?.tags_len ?? 0).map({ text($0) }) {
            let badge = NSTextField(labelWithString: name)
            badge.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            badge.drawsBackground = true
            badge.backgroundColor = NSColor.systemBlue.withAlphaComponent(0.15)
            badge.setAccessibilityIdentifier("tag:\(name)")
            tags.addArrangedSubview(badge)
        }
        unpushed.isHidden = commit == nil || commit?.pushed != 0
        unpushed.setAccessibilityIdentifier("unpushed:\(sha)")
    }
}

/// The tabs of the main views: the changes and the history. A tab is enabled while the event
/// offers its action, and pressed while its view is shown. The core has no words for them, so
/// each shows a symbol.
final class ViewTabs {
    let view: NSStackView
    private let changes: ActionButton
    private let history: ActionButton

    init(core: Core) {
        changes = ActionButton("", identifier: "tab.changes") { core.send(gd_send_view_changes) }
        history = ActionButton("", identifier: "tab.history") { core.send(gd_send_view_history) }
        for (button, symbol) in [(changes, "square.and.pencil"), (history, "clock")] {
            button.setButtonType(.pushOnPushOff)
            button.bezelStyle = .rounded
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            button.imagePosition = .imageOnly
        }
        view = row([changes, history], spacing: 4)
    }

    func render(_ shown: Shown) {
        changes.isEnabled = shown.can(GD_ACTION_view_changes)
        history.isEnabled = shown.can(GD_ACTION_view_history)
        changes.state = shown.view == GD_VIEW_ChangesView ? .on : .off
        history.state = shown.view == GD_VIEW_HistoryView ? .on : .off
    }
}
