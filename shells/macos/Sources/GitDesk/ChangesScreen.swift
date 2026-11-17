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
    /// Whether the next commit includes every file, none, or some, as the model says.
    private let includeAll = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let notice = label()
    private let noticePill: GlassPanel
    /// The banner of an operation that waits, and the button that shows its conflicts.
    private let banner = label()
    private let conflicts: ActionButton
    private let bannerRow: NSStackView
    private let files = FileTable()
    private let diff = DiffList()
    private let placeholder = label(size: 15)
    private let summary: FormField
    private let details: FormTextView
    private let formError = errorLabel(identifier: "commit.error")
    private let commit: ActionButton
    private let lastCommit = label(size: NSFont.smallSystemFontSize)
    private let undo: ActionButton
    /// The selection of the file table is being set from an event, not by the user.
    private var applying = false

    init(core: Core) {
        self.core = core
        let form = GD_FORM_CommitMessageForm
        summary = FormField(placeholder: GD_TEXT_commit_summary, identifier: "commit.summary") {
            core.edit(form, $0, gd_edit_CommitMessageForm_summary)
        }
        details = FormTextView(placeholder: GD_TEXT_commit_description, identifier: "commit.description") {
            core.edit(form, $0, gd_edit_CommitMessageForm_description)
        }
        commit = ActionButton("", identifier: "commit.submit") { core.submitCommit() }
        commit.stands = GD_ACTION_commit_submit
        undo = ActionButton(GD_TEXT_undo, identifier: "commit.undo") { core.send(gd_send_commit_undo) }
        undo.stands = GD_ACTION_commit_undo
        conflicts = ActionButton(GD_TEXT_view_conflicts, identifier: "banner.conflicts") {
            core.send(gd_send_conflicts_view)
        }
        conflicts.stands = GD_ACTION_conflicts_view
        bannerRow = row([banner, conflicts])
        noticePill = GlassPanel(notice, shape: .capsule, padding: NSEdgeInsets(top: 8, left: 14, bottom: 8, right: 14))
        view = NSView()
        super.init()

        files.table.dataSource = self
        files.table.delegate = self
        files.contextMenu = { [weak self] row in self?.openMenu(row) }
        diff.core = core
        branch.setAccessibilityIdentifier("changes.branch")
        lastCommit.setAccessibilityIdentifier("commit.last")
        lastCommit.textColor = .secondaryLabelColor
        lastCommit.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        placeholder.textColor = .secondaryLabelColor
        placeholder.alignment = .center
        placeholder.setAccessibilityIdentifier("diff.placeholder")
        notice.textColor = .systemRed
        notice.setAccessibilityIdentifier("changes.notice")
        banner.setAccessibilityIdentifier("changes.banner")
        banner.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        includeAll.allowsMixedState = true
        includeAll.target = self
        includeAll.action = #selector(toggleAll)
        includeAll.setAccessibilityIdentifier("changes.includeAll")
        commit.bezelStyle = .glass
        commit.tintProminence = .primary
        undo.bezelStyle = .glass

        // The left: the files, which run under the commit form, a bar of glass at the bottom.
        let left = NSView()
        let header = column([row([includeAll, branch], spacing: 6), bannerRow], insets: 10)
        let formBox = column([summary.field, details.scroll, formError, commit, row([lastCommit, NSView(), undo])])
        for control in formBox.arrangedSubviews {
            control.widthAnchor.constraint(equalTo: formBox.widthAnchor).isActive = true
        }
        details.scroll.heightAnchor.constraint(equalToConstant: 72).isActive = true
        let commitBar = GlassPanel(formBox, shape: .concentric(16),
                                   padding: NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12))
        for part in [header, files.scroll, commitBar] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            left.addSubview(part)
        }
        files.scroll.automaticallyAdjustsContentInsets = false
        let scrollsUnder = files.scroll.bottomAnchor.constraint(equalTo: left.bottomAnchor)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: left.safeAreaLayoutGuide.topAnchor),
            header.leadingAnchor.constraint(equalTo: left.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: left.trailingAnchor),
            files.scroll.topAnchor.constraint(equalTo: header.bottomAnchor),
            files.scroll.leadingAnchor.constraint(equalTo: left.leadingAnchor),
            files.scroll.trailingAnchor.constraint(equalTo: left.trailingAnchor),
            scrollsUnder,
            commitBar.leadingAnchor.constraint(equalTo: left.leadingAnchor, constant: 10),
            commitBar.trailingAnchor.constraint(equalTo: left.trailingAnchor, constant: -10),
            commitBar.bottomAnchor.constraint(equalTo: left.bottomAnchor, constant: -10),
        ])
        files.underBar = commitBar
        left.width(320)

        // The right: the diff, which runs under the toolbar.
        let right = NSView()
        diff.scroll.pin(to: right)
        for part in [placeholder, noticePill] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            right.addSubview(part)
        }
        NSLayoutConstraint.activate([
            placeholder.centerXAnchor.constraint(equalTo: right.centerXAnchor),
            placeholder.centerYAnchor.constraint(equalTo: right.centerYAnchor),
            noticePill.centerXAnchor.constraint(equalTo: right.centerXAnchor),
            noticePill.widthAnchor.constraint(lessThanOrEqualTo: right.widthAnchor, constant: -40),
            noticePill.topAnchor.constraint(equalTo: right.safeAreaLayoutGuide.topAnchor, constant: 10),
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

        branch.stringValue = optional(model.has_branchLabel, model.branchLabel) ?? ""
        notice.stringValue = model.has_notice != 0 ? text(model.notice.text) : ""
        noticePill.isHidden = model.has_notice == 0
        banner.stringValue = model.has_banner != 0 ? text(model.banner.text) : ""
        bannerRow.isHidden = model.has_banner == 0
        conflicts.enable(shown)
        conflicts.isHidden = !shown.can(GD_ACTION_conflicts_view)

        applying = true
        files.table.reloadData()
        if let selected = changed.firstIndex(where: { $0.selected != 0 }) {
            files.table.selectRowIndexes([selected], byExtendingSelection: false)
        } else {
            files.table.deselectAll(nil)
        }
        applying = false
        includeAll.isEnabled = shown.can(GD_ACTION_changes_includeAll_toggle)
        includeAll.state = ChangesScreen.state(of: model.includeAll)

        // The diff area is the rows of a diff, its case `lines`, or why there are none.
        let diff = model.diff.lines?.pointee
        self.diff.render(diff, of: shown, canExpand: shown.can(GD_ACTION_diff_expand))
        self.diff.scroll.isHidden = diff == nil
        placeholder.stringValue = text(gd_DiffArea_text(model.diff.tag))

        if let form = shown.form, let fields = gd_form_CommitMessageForm(shown.event.c)?.pointee {
            let current = core.includesEdits(form)
            summary.show(optional(fields.has_summary, fields.summary) ?? "", current: current)
            details.show(optional(fields.has_description, fields.description) ?? "", current: current)
            formError.stringValue = [GD_CommitMessageForm_summary, GD_CommitMessageForm_description]
                .map { text(gd_CommitMessageForm_error(shown.c.form, $0)) }.filter { !$0.isEmpty }
                .joined(separator: "\n")
        }
        commit.title = text(model.commitButton)
        commit.enable(shown)
        lastCommit.stringValue = optional(model.has_lastCommit, model.lastCommit) ?? ""
        undo.isHidden = !shown.can(GD_ACTION_commit_undo)
    }

    // ---- the file list ----

    private static func state(of includeAll: gd_IncludeAll) -> NSControl.StateValue {
        switch includeAll {
        case GD_IncludeAll_on: .on
        case GD_IncludeAll_off: .off
        default: .mixed
        }
    }

    @objc private func toggleAll() {
        // The checkbox shows what the next event says, not what the click made of it.
        if let model = shown.flatMap({ gd_shown_ChangesView($0.event.c)?.pointee }) {
            includeAll.state = ChangesScreen.state(of: model.includeAll)
        }
        guard let shown, shown.can(GD_ACTION_changes_includeAll_toggle) else { return }
        core.send(gd_send_changes_includeAll_toggle)
    }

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

/// A table of files: those changed, those of a commit or of the stash. A right click asks for the
/// menu of the row under it.
final class FileTable: NSObject {
    let scroll = NSScrollView()
    let table = MenuTable()
    var contextMenu: (Int) -> Void = { _ in }
    /// The bar of glass the rows scroll under: the last row can scroll out from under it.
    weak var underBar: NSView? {
        didSet {
            underBar?.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(
                self, selector: #selector(inset), name: NSView.frameDidChangeNotification, object: underBar)
        }
    }

    @objc private func inset() {
        guard let bar = underBar else { return }
        scroll.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: bar.frame.height + 20, right: 0)
    }

    final class MenuTable: NSTableView {
        var asked: (Int) -> Void = { _ in }

        override func menu(for event: NSEvent) -> NSMenu? {
            asked(row(at: convert(event.locationInWindow, from: nil)))
            return nil
        }
    }

    init(identifier: String = "changes.files") {
        super.init()
        let column = NSTableColumn(identifier: .init("file"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 24
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.allowsMultipleSelection = false
        table.allowsEmptySelection = true
        table.setAccessibilityIdentifier(identifier)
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
        (kind.stringValue, kind.textColor) = FileCell.mark(of: file.kind)
        self.toggled = toggled
    }

    /// The mark of a kind of change, and its colour.
    static func mark(of kind: gd_ChangeKind) -> (String, NSColor) {
        switch kind {
        case GD_ChangeKind_new: ("+", .systemGreen)
        case GD_ChangeKind_deleted: ("−", .systemRed)
        default: ("●", .systemOrange)
        }
    }

    @objc private func clicked() {
        // The checkbox shows what the next event says, not what the click made of it.
        include.state = include.state == .on ? .off : .on
        toggled()
    }
}

/// The rows of a diff in a table that makes views for the rows on screen only. It knows how
/// many rows the diff has and holds what it read them from: the first rows are of the event,
/// the others of the windows `Core.diffRows` returns when their row scrolls into view. The
/// diff's `layout` says whether a row is one line or the old and the new side by side. The
/// table is as wide as the widest row drawn so far, and scrolls sideways when that is wider
/// than the view.
final class DiffList: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let scroll = NSScrollView()
    private let table = NSTableView()
    private let column = NSTableColumn(identifier: .init("line"))
    weak var core: Core?
    private var total = 0
    /// The event whose first rows are shown, and those rows.
    private var shown: Shown?
    private var first: UnsafeBufferPointer<gd_DiffRow> = list(nil, 0)
    /// The windows read since, by the index of their first row.
    private var windows: [Int: Window] = [:]
    private var canExpand = false
    private var split = false
    /// The width of the widest row drawn since the diff started at the top.
    private var widest: CGFloat = 0
    /// The file of the diff: another file, or another layout, starts at the top and the left.
    private var path: String?
    /// How many rows are read at once.
    private static let chunk = 200

    override init() {
        super.init()
        column.resizingMask = []
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 18
        table.intercellSpacing = .zero
        table.columnAutoresizingStyle = .noColumnAutoresizing
        // No inset beside the column, which would make the table wider than the view.
        table.style = .plain
        table.selectionHighlightStyle = .none
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityIdentifier("diff.lines")
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(widen), name: NSView.frameDidChangeNotification, object: scroll.contentView)
    }

    /// Shows `diff`, which `shown` holds.
    func render(_ diff: gd_DiffView?, of shown: Shown, canExpand: Bool) {
        self.shown = shown
        total = Int(diff?.lines.total ?? 0)
        first = diff.map { list($0.lines.items, $0.lines.items_len) } ?? list(nil, 0)
        windows = [:]
        self.canExpand = canExpand
        let shownPath = diff.flatMap { optional($0.has_path, $0.path) }
        let split = diff?.layout == GD_Layout_split
        let restart = shownPath != path || split != self.split
        if restart {
            path = shownPath
            self.split = split
            widest = 0
            widen()
        }
        table.reloadData()
        if restart {
            scroll.contentView.scroll(to: .zero)
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }

    /// Widens the table to `width` if it is narrower, once the row being drawn is drawn.
    private func fit(_ width: CGFloat) {
        guard width > widest else { return }
        widest = width
        DispatchQueue.main.async { [weak self] in self?.widen() }
    }

    /// Makes the column as wide as the widest row, and at least as wide as the view.
    @objc private func widen() {
        let width = max(widest, scroll.contentSize.width)
        if column.width != width { column.width = width }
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
        let id = split ? DiffCell.splitId : DiffCell.id
        let cell = table.makeView(withIdentifier: id, owner: nil) as? DiffCell ?? DiffCell(split: split)
        let shownRow = row(index)
        cell.show(shownRow, canExpand: canExpand) { [weak core] hunk, direction in
            core?.expand(hunk: hunk, direction: direction)
        }
        fit(DiffCell.width(of: shownRow, split: split))
        return cell
    }
}

/// A row of a diff: the header of a hunk with its buttons, or a line with its numbers. In the
/// split layout the old side is on the left and the new on the right: a removed line on the
/// left only, an added one on the right only, and a line of context on both.
final class DiffCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("line")
    static let splitId = NSUserInterfaceItemIdentifier("split")
    private static let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
    /// The width of a row besides its text: the numbers, the buttons and the spacing.
    private static let frame: CGFloat = 170
    private static let added = NSColor.systemGreen.withAlphaComponent(0.18)
    private static let removed = NSColor.systemRed.withAlphaComponent(0.18)
    private static let header = NSColor.systemBlue.withAlphaComponent(0.12)
    private let split: Bool
    private let old = NSTextField(labelWithString: "")
    private let new = NSTextField(labelWithString: "")
    /// The line, or in the split layout its old side.
    private let line = NSTextField(labelWithString: "")
    /// The new side of the line in the split layout.
    private let right = NSTextField(labelWithString: "")
    private let up = NSButton(title: "▲", target: nil, action: nil)
    private let down = NSButton(title: "▼", target: nil, action: nil)
    private var hunk: UInt32 = 0
    private var expand: (UInt32, gd_Direction?) -> Void = { _, _ in }

    init(split: Bool) {
        self.split = split
        super.init(frame: .zero)
        identifier = split ? DiffCell.splitId : DiffCell.id
        wantsLayer = true
        for number in [old, new] {
            number.font = DiffCell.font
            number.textColor = .secondaryLabelColor
            number.alignment = .right
            number.width(44)
        }
        for side in [line, right] {
            side.font = DiffCell.font
            side.lineBreakMode = .byClipping
            side.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            // The sides take the room the numbers and the buttons leave.
            side.setContentHuggingPriority(.init(1), for: .horizontal)
        }
        right.setAccessibilityIdentifier("diff.right")
        for (button, help) in [(up, GD_TEXT_show_more_above), (down, GD_TEXT_show_more_below)] {
            button.isBordered = false
            button.font = .systemFont(ofSize: 9)
            button.toolTip = help
            button.target = self
            button.setContentHuggingPriority(.required, for: .horizontal)
        }
        up.action = #selector(expandUp)
        down.action = #selector(expandDown)
        // The buttons of a hunk are in the gutter, which keeps its width on the other rows.
        let stack = row(split ? [up, down, old, line, new, right] : [up, down, old, new, line], spacing: 6)
        stack.detachesHiddenViews = false
        if split { right.widthAnchor.constraint(equalTo: line.widthAnchor).isActive = true }
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 4, bottom: 0, right: 8)
        stack.pin(to: self)
    }

    /// The text of `row` as a side shows it: the sign, the line and the mark of a missing line break.
    private static func line(of row: gd_DiffRow?) -> String {
        let sign: String
        switch row?.kind {
        case GD_DiffRowKind_added?: sign = "+ "
        case GD_DiffRowKind_removed?: sign = "- "
        case GD_DiffRowKind_hunk?: sign = ""
        default: sign = "  "
        }
        return sign + text(row?.text) + (row?.noNewline == 1 ? "  ⏎̸" : "")
    }

    /// How wide a row has to be to show all of the text of `row`.
    static func width(of row: gd_DiffRow?, split: Bool) -> CGFloat {
        let text = (line(of: row) as NSString).size(withAttributes: [.font: font]).width + 8
        return frame + (split ? 2 * text : text)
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
        let shown = DiffCell.line(of: row)
        line.textColor = header ? .secondaryLabelColor : .labelColor
        guard split else {
            line.stringValue = shown
            switch row?.kind {
            case GD_DiffRowKind_added?: layer?.backgroundColor = DiffCell.added.cgColor
            case GD_DiffRowKind_removed?: layer?.backgroundColor = DiffCell.removed.cgColor
            case GD_DiffRowKind_hunk?: layer?.backgroundColor = DiffCell.header.cgColor
            default: layer?.backgroundColor = NSColor.clear.cgColor
            }
            return
        }
        // The header spans the row; each line is on its side, coloured there.
        layer?.backgroundColor = (header ? DiffCell.header : .clear).cgColor
        let added = row?.kind == GD_DiffRowKind_added
        let removed = row?.kind == GD_DiffRowKind_removed
        line.stringValue = added ? "" : shown
        right.stringValue = header || removed ? "" : shown
        for (side, color) in [(line, removed ? DiffCell.removed : nil), (right, added ? DiffCell.added : nil)] {
            side.drawsBackground = color != nil
            side.backgroundColor = color ?? .clear
        }
    }

    @objc private func expandUp() {
        expand(hunk, GD_Direction_up)
    }

    @objc private func expandDown() {
        expand(hunk, GD_Direction_down)
    }
}
