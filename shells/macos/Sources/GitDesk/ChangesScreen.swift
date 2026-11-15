// `ChangesView`: the changed files with what the next commit includes, the diff of the
// selected file and the commit form. Everything shown is of the last event, which the screen
// keeps and reads as the C structs it holds; a click sends an action and changes nothing here.

import AppKit
import CGitDesk

final class ChangesScreen: NSObject, Screen, NSTableViewDataSource, NSTableViewDelegate {
    let view: NSView
    private let core: Core
    /// The last event: what the tables list and which actions are offered.
    private var shown: Shown?
    /// The changed files of its view model, which it holds.
    private var changed: UnsafeBufferPointer<gd_FileChange> = list(nil, 0)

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
        let form = GD_FORM_CommitMessageForm
        summary = FormField(placeholder: "Summary (required)", identifier: "commit.summary") {
            core.edit(form, $0, gd_edit_CommitMessageForm_summary)
        }
        details = FormField(placeholder: "Description", identifier: "commit.description") {
            core.edit(form, $0, gd_edit_CommitMessageForm_description)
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
        guard let model = gd_shown_ChangesView(shown.event.c)?.pointee else { return }
        self.shown = shown
        changed = model.has_files != 0 ? list(model.files, model.files_len) : list(nil, 0)

        branch.stringValue = optional(model.has_branch, model.branch).map { "Branch: \($0)" } ?? ""
        notice.stringValue = model.has_notice != 0 ? "\(text(model.notice.op)) failed: \(text(model.notice.cause))" : ""

        applying = true
        files.table.reloadData()
        if let selected = changed.firstIndex(where: { $0.selected != 0 }) {
            files.table.selectRowIndexes([selected], byExtendingSelection: false)
        } else {
            files.table.deselectAll(nil)
        }
        applying = false

        let diff = optional(model.has_diff, model.diff)
        self.diff.render(diff, of: shown, canExpand: shown.can(GD_ACTION_diff_expand))
        self.diff.scroll.isHidden = model.diffArea != GD_DiffArea_lines
        placeholder.stringValue = ChangesScreen.placeholder(model.diffArea)

        if let form = shown.form, let fields = gd_form_CommitMessageForm(shown.event.c)?.pointee {
            let current = core.includesEdits(form)
            summary.show(optional(fields.has_summary, fields.summary) ?? "", current: current)
            details.show(optional(fields.has_description, fields.description) ?? "", current: current)
            formError.stringValue = [GD_CommitMessageForm_summary, GD_CommitMessageForm_description]
                .map { text(gd_CommitMessageForm_error(shown.c.form, $0)) }.filter { !$0.isEmpty }
                .joined(separator: "\n")
        }
        commit.title = optional(model.has_commitButton, model.commitButton) ?? "Commit"
        commit.isEnabled = shown.can(GD_ACTION_commit_submit)
        lastCommit.stringValue = optional(model.has_lastCommit, model.lastCommit).map { "Committed: \($0)" } ?? ""
    }

    /// What the diff pane says in place of the lines, as the core names it.
    private static func placeholder(_ area: gd_DiffArea) -> String {
        switch area {
        case GD_DiffArea_noChanges: return "No local changes"
        case GD_DiffArea_nothingSelected: return "Select a file to see its changes"
        case GD_DiffArea_lines: return ""
        case GD_DiffArea_binary: return "This is a binary file"
        case GD_DiffArea_tooLong: return "This diff is too long to show"
        case GD_DiffArea_noLinesChanged: return "No lines changed"
        // Swift takes a C enum as open; the header has no other case.
        default: return ""
        }
    }

    // ---- the file list ----

    func numberOfRows(in _: NSTableView) -> Int {
        changed.count
    }

    func tableView(_: NSTableView, viewFor _: NSTableColumn?, row: Int) -> NSView? {
        guard let shown, row < changed.count else { return nil }
        let file = changed[row]
        let cell = files.table.makeView(withIdentifier: FileCell.id, owner: nil) as? FileCell ?? FileCell()
        let path = text(file.path)
        cell.show(file, canToggle: shown.can(GD_ACTION_changes_file_toggleInclude)) { [core] in
            core.send(path: path, gd_send_changes_file_toggleInclude)
        }
        return cell
    }

    func tableViewSelectionDidChange(_: Notification) {
        guard !applying, let shown, shown.can(GD_ACTION_changes_file_select) else { return }
        let row = files.table.selectedRow
        if row >= 0, row < changed.count { core.send(path: text(changed[row].path), gd_send_changes_file_select) }
    }

    private func openMenu(_ row: Int) {
        guard let shown, row >= 0, row < changed.count, shown.can(GD_ACTION_changes_file_contextMenu) else { return }
        core.send(path: text(changed[row].path), gd_send_changes_file_contextMenu)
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

    func show(_ file: gd_FileChange, canToggle: Bool, toggled: @escaping () -> Void) {
        let name = text(file.path)
        include.state = file.included != 0 ? .on : .off
        include.isEnabled = canToggle
        include.setAccessibilityIdentifier("include:\(name)")
        path.stringValue = name
        path.setAccessibilityIdentifier("file:\(name)")
        switch file.kind {
        case GD_ChangeKind_new: (kind.stringValue, kind.textColor) = ("+", .systemGreen)
        case GD_ChangeKind_deleted: (kind.stringValue, kind.textColor) = ("−", .systemRed)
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
/// many rows the diff has and holds what it read them from: the first rows are of the event,
/// the others of the windows `Core.diffRows` returns when their row scrolls into view.
final class DiffList: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let scroll = NSScrollView()
    private let table = NSTableView()
    weak var core: Core?
    private var total = 0
    /// The event whose first rows are shown, and those rows.
    private var shown: Shown?
    private var first: UnsafeBufferPointer<gd_DiffRow> = list(nil, 0)
    /// The windows read since, by the index of their first row.
    private var windows: [Int: Window] = [:]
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

    /// Shows `diff`, which `shown` holds.
    func render(_ diff: gd_DiffView?, of shown: Shown, canExpand: Bool) {
        self.shown = shown
        total = Int(diff?.lines.total ?? 0)
        first = diff.map { list($0.lines.items, $0.lines.items_len) } ?? list(nil, 0)
        windows = [:]
        self.canExpand = canExpand
        table.reloadData()
        let shownPath = diff.flatMap { optional($0.has_path, $0.path) }
        if shownPath != path {
            path = shownPath
            table.scrollRowToVisible(0)
        }
    }

    func numberOfRows(in _: NSTableView) -> Int {
        total
    }

    /// The row at `index`, read with its neighbours if the event didn't carry it.
    private func row(_ index: Int) -> gd_DiffRow? {
        if index < first.count { return first[index] }
        let offset = index / DiffList.chunk * DiffList.chunk
        if windows[offset] == nil { windows[offset] = core?.diffRows(offset: offset, limit: DiffList.chunk) }
        guard let window = windows[offset]?.c.pointee else { return nil }
        let rows = list(gd_items_diffLines(windows[offset]?.c), window.items_len)
        return index - offset < rows.count ? rows[index - offset] : nil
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
    private var expand: (UInt32, gd_Direction?) -> Void = { _, _ in }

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
    func show(_ row: gd_DiffRow?, canExpand: Bool, expand: @escaping (UInt32, gd_Direction?) -> Void) {
        self.expand = expand
        hunk = row?.hunk ?? 0
        let header = row?.kind == GD_DiffRowKind_hunk
        up.isHidden = !header
        down.isHidden = !header
        up.isEnabled = canExpand
        down.isEnabled = canExpand
        up.setAccessibilityIdentifier("expand.up:\(hunk)")
        down.setAccessibilityIdentifier("expand.down:\(hunk)")
        old.stringValue = row.flatMap { optional($0.has_oldLine, $0.oldLine) }.map(String.init) ?? ""
        new.stringValue = row.flatMap { optional($0.has_newLine, $0.newLine) }.map(String.init) ?? ""
        let sign: String
        let color: NSColor
        switch row?.kind {
        case GD_DiffRowKind_added?: (sign, color) = ("+", NSColor.systemGreen.withAlphaComponent(0.18))
        case GD_DiffRowKind_removed?: (sign, color) = ("-", NSColor.systemRed.withAlphaComponent(0.18))
        case GD_DiffRowKind_hunk?: (sign, color) = ("", NSColor.systemBlue.withAlphaComponent(0.12))
        default: (sign, color) = (" ", .clear)
        }
        line.stringValue = sign + (header ? "" : " ") + text(row?.text) + (row?.noNewline == 1 ? "  ⏎̸" : "")
        line.textColor = header ? .secondaryLabelColor : .labelColor
        layer?.backgroundColor = color.cgColor
    }

    @objc private func expandUp() {
        expand(hunk, GD_Direction_up)
    }

    @objc private func expandDown() {
        expand(hunk, GD_Direction_down)
    }
}
