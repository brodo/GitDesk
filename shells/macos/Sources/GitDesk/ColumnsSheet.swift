// The sheet Edit Columns, `EditColumnsModel`: the board's columns as the workflow states the
// settings name, a row each, renamed in place, added and removed by + and − under the list, and
// moved by a drag, the row's menu or ⌥⌘↑ and ⌥⌘↓ (docs/ux/macos-conventions.md, "A list renamed in
// place and reordered"). The rows are the form's (`EditColumnsFields`); a name typed is sent as an
// edit of the whole list, each keystroke. Which row is selected is the shell's.

import AppKit
import CGitDesk

/// A row of the list, as the form holds it and the model says of it.
private struct ColumnEntry: Equatable {
    var name: String
    let was: String?
    let refused: String?
}

final class ColumnsSheet: DialogFrame, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    /// What a drag of a row carries: its place in the list.
    nonisolated static let dragged = NSPasteboard.PasteboardType("org.gitdesk.workflow-state")
    private static let rowHeight: CGFloat = 24
    /// How many rows the list shows without scrolling.
    private static let shownRows: CGFloat = 8

    private let table = ColumnsTable()
    private let scroll = NSScrollView()
    private let add: ActionButton
    private let remove: ActionButton
    /// The first row's refusal, under the list in red.
    private let refusal = errorLabel(identifier: "columns.error")
    /// The core's note on the states removed that issues are in, after a symbol of warning.
    private let noteText = label(size: NSFont.smallSystemFontSize)
    private let note: NSStackView
    private var entries: [ColumnEntry] = []
    /// − is offered by the model: the list has more than one row.
    private var removes = false
    /// What a change sent waits for of an event: the row to select once `ready` holds of the rows,
    /// and whether its name is then edited.
    private var pending: (row: Int, edits: Bool, ready: ([ColumnEntry]) -> Bool)?
    /// The name of the row being edited as its editing began, which Escape gives back.
    private var before: String?
    private var shown: Shown?

    init(core: Core) {
        add = ActionButton("", identifier: "columns.add", stands: GD_ACTION_issues_columns_add) {}
        remove = ActionButton("", identifier: "columns.remove", stands: GD_ACTION_issues_columns_remove) {}
        noteText.textColor = .secondaryLabelColor
        noteText.preferredMaxLayoutWidth = DialogFrame.width - 64
        noteText.setAccessibilityIdentifier("columns.note")
        note = row([symbol("exclamationmark.triangle.fill", color: .systemYellow), noteText], spacing: 4)
        note.alignment = .firstBaseline
        let buttons = row([add, remove, NSView()], spacing: 0)
        let list = column([scroll, buttons], spacing: 0)
        let body = column([list, refusal], spacing: 4)
        for part in [list, refusal] { part.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true }
        for part in [scroll, buttons] { part.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true }
        super.init(core: core, body: [body, note])
        add.run = { [unowned self] in addRow() }
        remove.run = { [unowned self] in removeRow(table.selectedRow) }
        for (button, image, words) in [(add, NSImage.addTemplateName, GD_TEXT_add_column),
                                       (remove, NSImage.removeTemplateName, GD_TEXT_remove_column)] {
            button.bezelStyle = .smallSquare
            button.image = NSImage(named: image)
            button.imagePosition = .imageOnly
            button.setAccessibilityLabel(words)
            button.help = words
            button.width(24)
            button.height(22)
        }
        let nameColumn = NSTableColumn(identifier: .init("name"))
        nameColumn.resizingMask = .autoresizingMask
        table.addTableColumn(nameColumn)
        table.headerView = nil
        table.style = .plain
        table.rowHeight = Self.rowHeight
        table.allowsEmptySelection = true
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityIdentifier("columns.list")
        table.setAccessibilityLabel(text(gd_EditColumnsDialog_label(GD_EditColumnsDialog_columns)))
        table.registerForDraggedTypes([Self.dragged])
        table.draggingDestinationFeedbackStyle = .regular
        table.setDraggingSourceOperationMask(.move, forLocal: true)
        table.moved = { [unowned self] up in moveRow(table.selectedRow, up: up) }
        table.menuOf = { [unowned self] in menu(of: $0) }
        table.tabbed = { [unowned self] in editSelected() }
        table.returned = { [unowned self] in if primary.isEnabled { primary.performClick(nil) } }
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        scroll.height(Self.shownRows * Self.rowHeight + 2)
        window.initialFirstResponder = table
    }

    override func render(_ shown: Shown) {
        guard let model = gd_model_as_EditColumnsModel(shown.top)?.pointee else { return }
        self.shown = shown
        let refusals = list(model.columns, model.columns_len).map { optional($0.has_refused, $0.refused) }
        let current = shown.form.map(core.includesEdits) ?? true
        if current, let fields = gd_form_EditColumnsDialog(shown.window)?.pointee {
            let rows = list(fields.columns, fields.has_columns != 0 ? fields.columns_len : 0)
            let given = rows.enumerated().map { place, row in
                ColumnEntry(name: text(row.name), was: optional(row.has_was, row.was),
                            refused: place < refusals.count ? refusals[place] : nil)
            }
            show(given)
        }
        removes = model.removes != 0
        add.enable(shown)
        enableRemove()
        let firstRefused = entries.lazy.compactMap(\.refused).first
        refusal.stringValue = firstRefused ?? ""
        refusal.isHidden = firstRefused == nil
        let said = optional(model.has_note, model.note)
        noteText.stringValue = said ?? ""
        note.isHidden = said == nil
        show(shown, title: text(model.title), message: nil, notice: optional(model.has_notice, model.notice),
             primary: text(model.primary), canSubmit: shown.can(GD_ACTION_dialog_submit))
    }

    /// Shows the rows `given`: the row being edited keeps its field, the others are drawn again
    /// where they changed; then the row a change waited for is selected.
    private func show(_ given: [ColumnEntry]) {
        let edited = editedField.map { table.row(for: $0) } ?? -1
        let others = { (rows: [ColumnEntry]) in rows.enumerated().filter { $0.offset != edited }.map(\.element.name) }
        if edited >= 0, given.count == entries.count, others(given) == others(entries) {
            entries = given
            for place in entries.indices {
                guard let cell = table.view(atColumn: 0, row: place, makeIfNecessary: false) as? ColumnCell else {
                    continue
                }
                cell.show(entries[place], place: place, keepsName: place == edited)
            }
        } else if given != entries {
            entries = given
            table.reloadData()
        }
        // The list has the focus after a change of its rows, the name of a row added edited.
        if let wait = pending, wait.row < entries.count, wait.ready(entries) {
            pending = nil
            window.makeFirstResponder(table)
            table.selectRowIndexes([wait.row], byExtendingSelection: false)
            table.scrollRowToVisible(wait.row)
            if wait.edits { table.editColumn(0, row: wait.row, with: nil, select: true) }
        }
    }

    /// − is enabled while the event offers it, the list has more than one row and one is selected.
    private func enableRemove() {
        guard let shown else { return }
        remove.enable(shown)
        remove.isEnabled = remove.isEnabled && removes && table.selectedRow >= 0
    }

    // ---- what the person does ----

    /// + adds a row last, which is selected and its name edited once the event has it.
    private func addRow() {
        window.makeFirstResponder(table)
        let count = entries.count
        pending = (count, true, { $0.count == count + 1 })
        core.send(gd_send_issues_columns_add)
    }

    /// − removes the row `place`, and the next is selected, else the one before.
    private func removeRow(_ place: Int) {
        guard entries.indices.contains(place), removes else { return }
        window.makeFirstResponder(table)
        let count = entries.count
        pending = (place < count - 1 ? place : place - 1, false, { $0.count == count - 1 })
        core.send(gd_ColumnChoice(column: UInt32(place)), gd_send_issues_columns_remove)
    }

    /// Moves the row `place` one up or down, as Move Up and Move Down do.
    private func moveRow(_ place: Int, up: Bool) {
        guard entries.indices.contains(place) else { return }
        if up {
            guard place > 0 else { return }
            move(place, before: place - 1)
        } else {
            guard place < entries.count - 1 else { return }
            move(place, before: place + 2)
        }
    }

    /// Moves the row `place` to the gap before the row `before`, or under the last row where it is
    /// their count; it stays selected where it lands.
    private func move(_ place: Int, before: Int) {
        guard shown?.can(GD_ACTION_issues_columns_move) == true, entries.indices.contains(place),
              before >= 0, before <= entries.count, before != place, before != place + 1 else { return }
        // A name being edited is sent first.
        window.makeFirstResponder(table)
        let lands = before > place ? before - 1 : before
        let name = entries[place].name
        pending = (lands, false, { $0[lands].name == name })
        let move = gd_ColumnMove(column: UInt32(place), has_beforeColumn: before < entries.count ? 1 : 0,
                                 beforeColumn: UInt32(before < entries.count ? before : 0))
        core.send(move, gd_send_issues_columns_move)
    }

    /// Sends the list with the name of the row `place` as typed.
    private func rename(_ place: Int, to name: String) {
        guard entries.indices.contains(place), entries[place].name != name else { return }
        entries[place].name = name
        core.edit(GD_FORM_EditColumnsDialog, columns: entries.map { ($0.name, $0.was) },
                  gd_edit_EditColumnsDialog_columns)
    }

    func controlTextDidBeginEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        let place = table.row(for: field)
        before = entries.indices.contains(place) ? entries[place].name : nil
    }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        rename(table.row(for: field), to: field.stringValue)
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        before = nil
        guard let field = notification.object as? NSTextField else { return }
        rename(table.row(for: field), to: field.stringValue)
    }

    /// The field of the name being edited, whose delegate the field editor is; none while no name is.
    private var editedField: NSTextField? {
        guard let field = (window.firstResponder as? NSTextView)?.delegate as? NSTextField,
              field.isDescendant(of: table) else { return nil }
        return field
    }

    /// Return saves, but while a name is edited it ends that edit and leaves the sheet open; a
    /// click on Save saves at once.
    override func submit() {
        if NSApp.currentEvent?.type == .keyDown, editedField != nil {
            window.makeFirstResponder(table)
            return
        }
        super.submit()
    }

    /// In a name: Escape gives back the name it had as its editing began, and Return ends the edit,
    /// each back to the list; Tab ends it and goes on to what follows the list, Shift-Tab back to
    /// the list.
    func control(_ control: NSControl, textView _: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard let field = control as? NSTextField else { return false }
        switch selector {
        case #selector(NSResponder.cancelOperation(_:)):
            if let before {
                field.stringValue = before
                rename(table.row(for: field), to: before)
            }
            window.makeFirstResponder(table)
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertBacktab(_:)):
            window.makeFirstResponder(table)
        case #selector(NSResponder.insertTab(_:)):
            window.makeFirstResponder(table)
            window.selectKeyView(following: table)
        default:
            return false
        }
        return true
    }

    /// Tab from the list edits the name of the row selected.
    private func editSelected() -> Bool {
        let place = table.selectedRow
        guard entries.indices.contains(place) else { return false }
        table.scrollRowToVisible(place)
        table.editColumn(0, row: place, with: nil, select: true)
        return true
    }

    // ---- the table ----

    func numberOfRows(in _: NSTableView) -> Int {
        entries.count
    }

    func tableView(_ table: NSTableView, viewFor _: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("column")
        let cell = table.makeView(withIdentifier: id, owner: nil) as? ColumnCell ?? {
            let made = ColumnCell()
            made.identifier = id
            made.name.delegate = self
            return made
        }()
        cell.show(entries[row], place: row, keepsName: false)
        return cell
    }

    func tableViewSelectionDidChange(_: Notification) {
        enableRemove()
    }

    func tableView(_: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard shown?.can(GD_ACTION_issues_columns_move) == true else { return nil }
        let item = NSPasteboardItem()
        item.setString(String(row), forType: Self.dragged)
        return item
    }

    /// The row dragged of this list, by its place.
    private func dragged(_ info: NSDraggingInfo) -> Int? {
        guard (info.draggingSource as? NSTableView) === table,
              let said = info.draggingPasteboard.string(forType: Self.dragged), let place = Int(said),
              entries.indices.contains(place) else { return nil }
        return place
    }

    /// A row is dropped between two rows, over the first or under the last, where it moves.
    func tableView(_ table: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                   proposedDropOperation operation: NSTableView.DropOperation) -> NSDragOperation {
        guard let place = dragged(info), shown?.can(GD_ACTION_issues_columns_move) == true else { return [] }
        if operation == .on { table.setDropRow(row, dropOperation: .above) }
        return row == place || row == place + 1 ? [] : .move
    }

    func tableView(_: NSTableView, acceptDrop info: NSDraggingInfo, row: Int,
                   dropOperation _: NSTableView.DropOperation) -> Bool {
        guard let place = dragged(info), row != place, row != place + 1 else { return false }
        move(place, before: row)
        return true
    }

    // ---- a row's menu ----

    /// Move Up, Move Down and Remove Column, of the row at `place`, each there where it applies, as
    /// a context menu hides what doesn't; none where none applies.
    private func menu(of place: Int) -> NSMenu? {
        guard let shown, entries.indices.contains(place) else { return nil }
        let menu = NSMenu()
        func item(_ title: String, _ id: String, _ run: @escaping () -> Void) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: #selector(MenuRun.picked(_:)), keyEquivalent: "")
            let runner = MenuRun(run)
            item.target = runner
            item.representedObject = runner
            item.identifier = .init(id)
            return item
        }
        if shown.can(GD_ACTION_issues_columns_move) {
            if place > 0 {
                menu.addItem(item(GD_TEXT_move_up, "columns.move.up") { [unowned self] in moveRow(place, up: true) })
            }
            if place < entries.count - 1 {
                menu.addItem(item(GD_TEXT_move_down, "columns.move.down") { [unowned self] in
                    moveRow(place, up: false)
                })
            }
        }
        if removes, shown.can(GD_ACTION_issues_columns_remove) {
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            menu.addItem(item(GD_TEXT_remove_column, "columns.menu.remove") { [unowned self] in removeRow(place) })
        }
        return menu.items.isEmpty ? nil : CardMenu.tracked(menu)
    }
}

/// What an item of a row's menu runs.
@MainActor
private final class MenuRun: NSObject {
    private let run: () -> Void
    init(_ run: @escaping () -> Void) {
        self.run = run
    }

    @objc func picked(_: NSMenuItem) {
        run()
    }
}

/// The table of the rows, which moves the row selected by ⌥⌘↑ and ⌥⌘↓ while it has the focus, and
/// has a menu of each row.
final class ColumnsTable: NSTableView {
    /// The row selected is moved, up where true.
    var moved: (Bool) -> Void = { _ in }
    /// The context menu of the row at a place.
    var menuOf: (Int) -> NSMenu? = { _ in nil }
    /// Tab: the name of the row selected is edited; false where none is, and Tab goes on.
    var tabbed: () -> Bool = { false }

    /// Return while the list has the focus: the sheet's default button, which a table would take
    /// to edit the row selected.
    var returned: () -> Void = {}

    override func keyDown(with event: NSEvent) {
        let keys = event.modifierFlags.intersection([.command, .option, .shift, .control])
        if event.charactersIgnoringModifiers == "\t", keys.isEmpty, tabbed() { return }
        if event.charactersIgnoringModifiers == "\r", keys.isEmpty {
            returned()
            return
        }
        super.keyDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let place = row(at: convert(event.locationInWindow, from: nil))
        return place >= 0 ? menuOf(place) : nil
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let keys = event.modifierFlags.intersection([.command, .option, .shift, .control])
        if window?.firstResponder === self, keys.isEmpty, event.charactersIgnoringModifiers == "\r" {
            returned()
            return true
        }
        guard window?.firstResponder === self, keys == [.command, .option],
              event.specialKey == .upArrow || event.specialKey == .downArrow else {
            return super.performKeyEquivalent(with: event)
        }
        moved(event.specialKey == .upArrow)
        return true
    }
}

/// A row: the state's name, edited in place, and a red exclamation mark at its trailing end
/// while it is refused, the refusal its help.
private final class ColumnCell: NSTableCellView {
    let name = NSTextField(string: "")
    private let mark = symbol("exclamationmark.circle.fill", color: .systemRed)

    init() {
        super.init(frame: .zero)
        name.isBordered = false
        name.drawsBackground = false
        name.isEditable = true
        name.focusRingType = .none
        name.lineBreakMode = .byTruncatingTail
        name.cell?.isScrollable = true
        name.cell?.wraps = false
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        textField = name
        let line = row([name, mark], spacing: 4)
        line.edgeInsets = NSEdgeInsets(top: 0, left: 4, bottom: 0, right: 6)
        line.alignment = .centerY
        line.pin(to: self)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// Shows `entry` as the row at `place`; the name stays as typed where `keepsName`.
    func show(_ entry: ColumnEntry, place: Int, keepsName: Bool) {
        if !keepsName, name.stringValue != entry.name { name.stringValue = entry.name }
        name.setAccessibilityIdentifier("columns.name:\(place)")
        mark.setAccessibilityIdentifier("columns.refused:\(place)")
        mark.isHidden = entry.refused == nil
        mark.toolTip = entry.refused
        mark.setAccessibilityLabel(entry.refused)
        setAccessibilityIdentifier("columns.row:\(place)")
    }
}
