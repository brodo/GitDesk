// `ChangesView`: the changed files with what the next commit includes, the diff of the
// selected file and the commit form. Everything shown is of the last event; a click sends an
// action and changes nothing here.

import AppKit
import CGitDesk

final class ChangesScreen: NSObject, Screen, NSTableViewDataSource, NSTableViewDelegate {
    let view: NSView
    private let core: Core
    /// The last event: what the tables list and which actions are offered.
    private var shown: Shown?
    private var model: ChangesModel?

    private let branch = label(bold: true)
    private let notice = errorLabel(identifier: "changes.notice")
    private let files = FileTable()
    private let diff = DiffList()
    private let placeholder = label(size: 15)
    private let summary: FormField
    private let details: FormField
    private let formError = errorLabel(identifier: "commit.error")
    private let commit: ActionButton
    private let lastCommit = label(size: NSFont.smallSystemFontSize)
    /// The selection of the file table is being set from an event, not by the user.
    private var applying = false

    init(core: Core) {
        self.core = core
        let form = Int(GD_FORM_CommitMessageForm)
        summary = FormField(placeholder: "Summary (required)", identifier: "commit.summary") {
            core.edit(form: form, field: "summary", $0)
        }
        details = FormField(placeholder: "Description", identifier: "commit.description") {
            core.edit(form: form, field: "description", $0)
        }
        commit = ActionButton("Commit", identifier: "commit.submit") { core.submitCommit() }
        view = NSView()
        super.init()

        files.table.dataSource = self
        files.table.delegate = self
        files.contextMenu = { [weak self] row in self?.openMenu(row) }
        diff.core = core
        branch.setAccessibilityIdentifier("changes.branch")
        lastCommit.setAccessibilityIdentifier("commit.last")
        lastCommit.textColor = .secondaryLabelColor
        placeholder.textColor = .secondaryLabelColor
        placeholder.alignment = .center
        placeholder.setAccessibilityIdentifier("diff.placeholder")

        let form_box = column([summary.field, details.field, formError, commit, lastCommit], insets: 10)
        for control in [summary.field, details.field, commit] as [NSView] {
            control.widthAnchor.constraint(equalTo: form_box.widthAnchor, constant: -20).isActive = true
        }
        let header = column([branch], insets: 10)
        let left = NSStackView(views: [header, files.scroll, form_box])
        left.orientation = .vertical
        left.spacing = 0
        left.alignment = .leading
        for part in [header, files.scroll, form_box] as [NSView] {
            part.widthAnchor.constraint(equalTo: left.widthAnchor).isActive = true
        }
        left.width(320)

        let right = NSView()
        diff.scroll.pin(to: right)
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        right.addSubview(placeholder)
        notice.translatesAutoresizingMaskIntoConstraints = false
        right.addSubview(notice)
        NSLayoutConstraint.activate([
            placeholder.centerXAnchor.constraint(equalTo: right.centerXAnchor),
            placeholder.centerYAnchor.constraint(equalTo: right.centerYAnchor),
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
        guard case .changes(let model) = shown.model else { return }
        self.shown = shown
        self.model = model

        branch.stringValue = model.branch.map { "Branch: \($0)" } ?? ""
        notice.stringValue = model.notice.map { "\($0.op) failed: \($0.cause)" } ?? ""

        applying = true
        files.table.reloadData()
        if let selected = model.files.firstIndex(where: \.selected) {
            files.table.selectRowIndexes([selected], byExtendingSelection: false)
        } else {
            files.table.deselectAll(nil)
        }
        applying = false

        diff.render(model.diff, canExpand: shown.can(Action.diffExpand))
        diff.scroll.isHidden = model.diff == nil || model.diff?.total == 0
        placeholder.stringValue = ChangesScreen.placeholder(model)

        if let form = model.form {
            summary.show(form.values["summary"] ?? "")
            details.show(form.values["description"] ?? "")
            formError.stringValue = [form.errors["summary"], form.errors["description"]].compactMap { $0 }
                .joined(separator: "\n")
        }
        commit.title = model.commitButton ?? "Commit"
        commit.isEnabled = shown.can(Action.commitSubmit)
        lastCommit.stringValue = model.lastCommit.map { "Committed: \($0)" } ?? ""
    }

    /// What the diff pane says when it lists no lines.
    private static func placeholder(_ model: ChangesModel) -> String {
        guard let diff = model.diff else {
            return model.files.isEmpty ? "No local changes" : "Select a file to see its changes"
        }
        if diff.total != 0 { return "" }
        switch diff.content {
        case UInt32(GD_DiffContent_binary): return "This is a binary file"
        case UInt32(GD_DiffContent_tooLong): return "This diff is too long to show"
        default: return "No lines changed"
        }
    }

    // ---- the file list ----

    func numberOfRows(in _: NSTableView) -> Int {
        model?.files.count ?? 0
    }

    func tableView(_: NSTableView, viewFor _: NSTableColumn?, row: Int) -> NSView? {
        guard let model, let shown, row < model.files.count else { return nil }
        let file = model.files[row]
        let cell = files.table.makeView(withIdentifier: FileCell.id, owner: nil) as? FileCell ?? FileCell()
        cell.show(file, canToggle: shown.can(Action.fileToggleInclude)) { [core] in
            core.send(Action.fileToggleInclude, path: file.path)
        }
        return cell
    }

    func tableViewSelectionDidChange(_: Notification) {
        guard !applying, let model, let shown, shown.can(Action.fileSelect) else { return }
        let row = files.table.selectedRow
        if row >= 0, row < model.files.count { core.send(Action.fileSelect, path: model.files[row].path) }
    }

    private func openMenu(_ row: Int) {
        guard let model, let shown, row >= 0, row < model.files.count, shown.can(Action.fileContextMenu) else {
            return
        }
        core.send(Action.fileContextMenu, path: model.files[row].path)
    }
}

/// The table of the changed files. A right click asks for the menu of the row under it.
final class FileTable {
    let scroll = NSScrollView()
    let table = MenuTable()
    var contextMenu: (Int) -> Void = { _ in }

    final class MenuTable: NSTableView {
        var asked: (Int) -> Void = { _ in }

        override func menu(for event: NSEvent) -> NSMenu? {
            asked(row(at: convert(event.locationInWindow, from: nil)))
            return nil
        }
    }

    init() {
        let column = NSTableColumn(identifier: .init("file"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 24
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.allowsMultipleSelection = false
        table.allowsEmptySelection = true
        table.setAccessibilityIdentifier("changes.files")
        table.asked = { [weak self] row in self?.contextMenu(row) }
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
    }
}

/// A row of the file list: whether the next commit includes the file, its kind and its path.
final class FileCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("file")
    private let include = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let kind = label(bold: true)
    private let path = NSTextField(labelWithString: "")
    private var toggled: () -> Void = {}

    init() {
        super.init(frame: .zero)
        identifier = FileCell.id
        include.target = self
        include.action = #selector(clicked)
        path.lineBreakMode = .byTruncatingHead
        path.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        kind.setContentHuggingPriority(.required, for: .horizontal)
        let stack = row([include, path, kind], spacing: 4)
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 6, bottom: 0, right: 8)
        stack.pin(to: self)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    func show(_ file: FileChange, canToggle: Bool, toggled: @escaping () -> Void) {
        include.state = file.included ? .on : .off
        include.isEnabled = canToggle
        include.setAccessibilityIdentifier("include:\(file.path)")
        path.stringValue = file.path
        path.setAccessibilityIdentifier("file:\(file.path)")
        switch file.kind {
        case UInt32(GD_ChangeKind_new): (kind.stringValue, kind.textColor) = ("+", .systemGreen)
        case UInt32(GD_ChangeKind_deleted): (kind.stringValue, kind.textColor) = ("−", .systemRed)
        default: (kind.stringValue, kind.textColor) = ("●", .systemOrange)
        }
        self.toggled = toggled
    }

    @objc private func clicked() {
        // The checkbox shows what the next event says, not what the click made of it.
        include.state = include.state == .on ? .off : .on
        toggled()
    }
}

/// The rows of a diff in a table that makes views for the rows on screen only. It knows how
/// many rows the diff has and holds the rows it has read: the first come with the event, the
/// others from `Core.diffRows` when their row scrolls into view.
final class DiffList: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let scroll = NSScrollView()
    private let table = NSTableView()
    weak var core: Core?
    private var total = 0
    private var rows: [Int: DiffRow] = [:]
    private var canExpand = false
    /// The file of the diff: another file starts at the top.
    private var path: String?
    /// How many rows are read at once.
    private static let chunk = 200

    override init() {
        super.init()
        let column = NSTableColumn(identifier: .init("line"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 18
        table.intercellSpacing = .zero
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.selectionHighlightStyle = .none
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityIdentifier("diff.lines")
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
    }

    func render(_ diff: Diff?, canExpand: Bool) {
        total = diff?.total ?? 0
        rows = [:]
        for (index, row) in (diff?.rows ?? []).enumerated() { rows[index] = row }
        self.canExpand = canExpand
        table.reloadData()
        if diff?.path != path {
            path = diff?.path
            table.scrollRowToVisible(0)
        }
    }

    func numberOfRows(in _: NSTableView) -> Int {
        total
    }

    /// The row at `index`, read with its neighbours if the event didn't carry it.
    private func row(_ index: Int) -> DiffRow? {
        if let row = rows[index] { return row }
        let offset = index / DiffList.chunk * DiffList.chunk
        guard let more = core?.diffRows(offset: offset, limit: DiffList.chunk) else { return nil }
        for (at, row) in more.enumerated() { rows[offset + at] = row }
        return rows[index]
    }

    func tableView(_: NSTableView, viewFor _: NSTableColumn?, row index: Int) -> NSView? {
        let cell = table.makeView(withIdentifier: DiffCell.id, owner: nil) as? DiffCell ?? DiffCell()
        cell.show(row(index), canExpand: canExpand) { [weak core] hunk, direction in
            core?.expand(hunk: hunk, direction: direction)
        }
        return cell
    }
}

/// A row of a diff: the header of a hunk with its buttons, or a line with its numbers.
final class DiffCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("line")
    private static let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
    private let old = NSTextField(labelWithString: "")
    private let new = NSTextField(labelWithString: "")
    private let line = NSTextField(labelWithString: "")
    private let up = NSButton(title: "▲", target: nil, action: nil)
    private let down = NSButton(title: "▼", target: nil, action: nil)
    private var hunk: UInt32 = 0
    private var expand: (UInt32, UInt32?) -> Void = { _, _ in }

    init() {
        super.init(frame: .zero)
        identifier = DiffCell.id
        wantsLayer = true
        for number in [old, new] {
            number.font = DiffCell.font
            number.textColor = .secondaryLabelColor
            number.alignment = .right
            number.width(44)
        }
        line.font = DiffCell.font
        line.lineBreakMode = .byClipping
        line.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        line.setContentHuggingPriority(.defaultLow, for: .horizontal)
        for (button, help) in [(up, "Show more lines above"), (down, "Show more lines below")] {
            button.isBordered = false
            button.font = .systemFont(ofSize: 9)
            button.toolTip = help
            button.target = self
            button.setContentHuggingPriority(.required, for: .horizontal)
        }
        up.action = #selector(expandUp)
        down.action = #selector(expandDown)
        let stack = row([old, new, line, up, down], spacing: 6)
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 8)
        stack.pin(to: self)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// Shows `row`; a row that could not be read is blank until the next event.
    func show(_ row: DiffRow?, canExpand: Bool, expand: @escaping (UInt32, UInt32?) -> Void) {
        self.expand = expand
        hunk = row?.hunk ?? 0
        let header = row?.kind == UInt32(GD_DiffRowKind_hunk)
        up.isHidden = !header
        down.isHidden = !header
        up.isEnabled = canExpand
        down.isEnabled = canExpand
        up.setAccessibilityIdentifier("expand.up:\(hunk)")
        down.setAccessibilityIdentifier("expand.down:\(hunk)")
        old.stringValue = row?.oldLine.map(String.init) ?? ""
        new.stringValue = row?.newLine.map(String.init) ?? ""
        let sign: String
        let color: NSColor
        switch row?.kind {
        case UInt32(GD_DiffRowKind_added)?: (sign, color) = ("+", NSColor.systemGreen.withAlphaComponent(0.18))
        case UInt32(GD_DiffRowKind_removed)?: (sign, color) = ("-", NSColor.systemRed.withAlphaComponent(0.18))
        case UInt32(GD_DiffRowKind_hunk)?: (sign, color) = ("", NSColor.systemBlue.withAlphaComponent(0.12))
        default: (sign, color) = (" ", .clear)
        }
        line.stringValue = sign + (header ? "" : " ") + (row?.text ?? "") + (row?.noNewline == true ? "  ⏎̸" : "")
        line.textColor = header ? .secondaryLabelColor : .labelColor
        layer?.backgroundColor = color.cgColor
    }

    @objc private func expandUp() {
        expand(hunk, UInt32(GD_Direction_up))
    }

    @objc private func expandDown() {
        expand(hunk, UInt32(GD_Direction_down))
    }
}
