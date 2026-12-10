// A table of an issue's text edited in its grid, where the text around it is edited
// (docs/adr/0304-a-table-of-an-issues-text-is-cells-of-the-document.md; docs/ux/macos-conventions.md,
// "A table in a text"): the keys of a cell, the caret into and out of the table from the text, the
// table's commands, each a step of the window's one undo, the format commands of a cell, paste
// into a cell as one line, and a table copied and pasted as a table. Each cell is a block of the
// document, read back from its text view.

import AppKit
import CGitDesk

/// The commands of a table, in the Format menu's Table submenu and in a cell's context menu, each
/// on the row or the column of the cell with the focus.
enum TableCommand: Int, CaseIterable {
    case addRowAbove, addRowBelow, addColumnBefore, addColumnAfter, deleteRow, deleteColumn
    case alignLeft, alignCenter, alignRight

    var title: String {
        [GD_TEXT_add_row_above, GD_TEXT_add_row_below, GD_TEXT_add_column_before, GD_TEXT_add_column_after,
         GD_TEXT_delete_row, GD_TEXT_delete_column, GD_TEXT_align_column_left, GD_TEXT_align_column_center,
         GD_TEXT_align_column_right][rawValue]
    }

    var name: String {
        ["addRowAbove", "addRowBelow", "addColumnBefore", "addColumnAfter", "deleteRow", "deleteColumn",
         "alignLeft", "alignCenter", "alignRight"][rawValue]
    }

    /// The alignment a command sets.
    var align: gd_ColumnAlign? {
        switch self {
        case .alignLeft: GD_ColumnAlign_left
        case .alignCenter: GD_ColumnAlign_center
        case .alignRight: GD_ColumnAlign_right
        default: nil
        }
    }

    /// The commands as items, `prefix` before each identifier: those that add, those that delete,
    /// and those that align, each group apart.
    @MainActor
    static func items(prefix: String) -> [NSMenuItem] {
        var out: [NSMenuItem] = []
        for command in allCases {
            if command == .deleteRow || command == .alignLeft { out.append(.separator()) }
            let item = NSMenuItem(title: command.title, action: #selector(TableCellView.tableCommand(_:)),
                                  keyEquivalent: "")
            item.tag = command.rawValue
            item.identifier = NSUserInterfaceItemIdentifier("\(prefix)\(command.name)")
            out.append(item)
        }
        return out
    }

    /// The Format menu's Table: Insert Table, then the commands of a table.
    @MainActor
    static func submenu(prefix: String) -> NSMenuItem {
        let menu = NSMenu(title: GD_TEXT_table)
        let insert = NSMenuItem(title: GD_TEXT_insert_table, action: #selector(RichTextView.insertTable(_:)),
                                keyEquivalent: "")
        insert.identifier = NSUserInterfaceItemIdentifier("\(prefix)insert")
        menu.addItem(insert)
        menu.addItem(.separator())
        for item in items(prefix: prefix) { menu.addItem(item) }
        let item = NSMenuItem(title: GD_TEXT_table, action: nil, keyEquivalent: "")
        item.submenu = menu
        item.identifier = NSUserInterfaceItemIdentifier(String(prefix.dropLast()))
        return item
    }
}

/// Where the caret goes when it leaves a table: under `x`, in the window, on the line over or
/// under it, or to the text just before or after it.
enum TableExit {
    case up(CGFloat)
    case down(CGFloat)
    case before, after
}

// ---- the grid edited ----

extension TableGrid {
    /// The cells as blocks of the document, in the order of the text: the header row's from the
    /// left, then each row's, each with its runs and what the table shares.
    func blocks() -> [RichBlock] {
        cells.enumerated().flatMap { row, line in
            line.enumerated().map { column, cell in
                var block = style(row: row, column: column).shape
                if let storage = cell.textStorage {
                    block.runs = RichText.runs(of: storage, in: NSRange(location: 0, length: storage.length))
                }
                return block
            }
        }
    }

    /// The grid measured and laid out again: a table whose size changed lays its line out again.
    func relaid() {
        guard let attachment else { return }
        let old = measured?.size
        measured = nil
        let size = measure(width: attachment.width)
        if size != old, let host = attachment.host { host.resized(attachment) } else { apply(width: attachment.width) }
        needsDisplay = true
    }

    /// After a change of a cell or of the table: laid out again, and the text told.
    func contentChanged() {
        relaid()
        attachment?.host?.changed()
    }

    /// The cell that has the focus, if it is one of this table's.
    var focusedCell: TableCellView? {
        guard let cell = window?.firstResponder as? TableCellView, cell.grid === self else { return nil }
        return cell
    }

    // ---- the cells' delegate ----

    @objc func textDidChange(_ notification: Notification) {
        guard let cell = notification.object as? TableCellView else { return }
        if !cell.hasMarkedText(), let storage = cell.textStorage {
            TableLooks.restyle(storage, style(row: cell.row, column: cell.column), align: aligns[cell.column])
            fixTyping(cell)
        }
        contentChanged()
    }

    @objc func textViewDidChangeSelection(_ notification: Notification) {
        guard let cell = notification.object as? TableCellView, editable, cell.grid === self, cell.window != nil
        else { return }
        if !cell.hasMarkedText() { fixTyping(cell) }
        attachment?.host?.moved()
    }

    @objc func textView(_ view: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard let cell = view as? TableCellView else { return false }
        if attachment?.host?.commands(selector) == true { return true }
        return editable && command(selector, in: cell)
    }

    /// What is typed in `cell` takes the styles of the character before the caret, and the cell's
    /// looks.
    func fixTyping(_ cell: TableCellView) {
        guard let storage = cell.textStorage, cell.row < cells.count, cell.column < aligns.count else { return }
        let at = cell.selectedRange().location
        var styles: [NSAttributedString.Key: Any]
        if at > 0, at <= storage.length {
            styles = storage.attributes(at: at - 1, effectiveRange: nil).filter { RichText.inline.contains($0.key) }
        } else {
            styles = cell.typingAttributes.filter { RichText.inline.contains($0.key) }
        }
        let style = style(row: cell.row, column: cell.column)
        styles[.richBlock] = style
        cell.typingAttributes = styles.merging(TableLooks.looks(style, styles, align: aligns[cell.column])) { $1 }
    }

    // ---- the keys of a cell ----

    /// The keys of `cell` the table takes: Tab and ⇧Tab to the next and the previous cell, a row
    /// added after the last; Return down a row, and from the last out of the table; ⇧Return and
    /// ⌃Return a line broken within the cell; an arrow at the cell's edge to the next cell or out of
    /// the table; Delete at the cell's start and forward Delete at its end nothing.
    func command(_ selector: Selector, in cell: TableCellView) -> Bool {
        let (row, column) = (cell.row, cell.column)
        let (rows, columns) = (cells.count, aligns.count)
        let selection = cell.selectedRange()
        let length = cell.textStorage?.length ?? 0
        switch selector {
        case #selector(NSResponder.insertTab(_:)):
            if column + 1 < columns {
                focus(row, column + 1, all: true)
            } else if row + 1 < rows {
                focus(row + 1, 0, all: true)
            } else {
                reshape(aligns: aligns, cells: cells + [(0 ..< columns).map { _ in made(NSAttributedString()) }],
                        name: GD_TEXT_add_row_below)
                focus(rows, 0)
            }
        case #selector(NSResponder.insertBacktab(_:)):
            if column > 0 {
                focus(row, column - 1, all: true)
            } else if row > 0 {
                focus(row - 1, columns - 1, all: true)
            } else {
                leave(.before)
            }
        case #selector(NSResponder.insertNewline(_:)):
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true { return command(
                #selector(NSResponder.insertLineBreak(_:)), in: cell) }
            if row + 1 < rows { focus(row + 1, column, end: true) } else { leave(.after) }
        case #selector(NSResponder.insertLineBreak(_:)):
            cell.insertText(RichText.lineBreak, replacementRange: cell.selectedRange())
        case #selector(NSResponder.moveUp(_:)):
            guard cell.caretOnLine(first: true) else { return false }
            let x = cell.caretX()
            if row > 0 { focus(row - 1, column, x: x, top: false) } else { leave(.up(x)) }
        case #selector(NSResponder.moveDown(_:)):
            guard cell.caretOnLine(first: false) else { return false }
            let x = cell.caretX()
            if row + 1 < rows { focus(row + 1, column, x: x, top: true) } else { leave(.down(x)) }
        case #selector(NSResponder.moveLeft(_:)):
            guard selection.length == 0, selection.location == 0 else { return false }
            if column > 0 {
                focus(row, column - 1, end: true)
            } else if row > 0 {
                focus(row - 1, columns - 1, end: true)
            } else {
                leave(.before)
            }
        case #selector(NSResponder.moveRight(_:)):
            guard selection.length == 0, selection.location == length else { return false }
            if column + 1 < columns {
                focus(row, column + 1)
            } else if row + 1 < rows {
                focus(row + 1, 0)
            } else {
                leave(.after)
            }
        case #selector(NSResponder.deleteBackward(_:)), #selector(NSResponder.deleteWordBackward(_:)):
            return selection.length == 0 && selection.location == 0
        case #selector(NSResponder.deleteForward(_:)), #selector(NSResponder.deleteWordForward(_:)):
            return selection.length == 0 && selection.location == length
        default:
            return false
        }
        return true
    }

    /// The focus in the cell at `row` and `column`: at its start, its end, all of it selected, or
    /// under `x`, in the window, on its top or bottom line.
    func focus(_ row: Int, _ column: Int, end: Bool = false, all: Bool = false, x: CGFloat? = nil, top: Bool = true) {
        guard row >= 0, row < cells.count, column >= 0, column < cells[row].count else { return }
        let cell = cells[row][column]
        window?.makeFirstResponder(cell)
        let length = cell.textStorage?.length ?? 0
        if all {
            cell.setSelectedRange(NSRange(location: 0, length: length))
        } else if let x {
            let point = cell.convert(NSPoint(x: x, y: 0), from: nil)
            let at = cell.characterIndexForInsertion(at: NSPoint(x: max(point.x, 0),
                                                                 y: top ? 1 : max(cell.bounds.height - 1, 1)))
            cell.setSelectedRange(NSRange(location: min(at, length), length: 0))
        } else {
            cell.setSelectedRange(NSRange(location: end ? length : 0, length: 0))
        }
        cell.scrollToVisible(cell.bounds.insetBy(dx: -TableLooks.padX, dy: -TableLooks.padY))
    }

    /// The caret out of the table, into the text around.
    func leave(_ exit: TableExit) {
        guard let attachment, let text = attachment.host?.text as? RichTextView else { return }
        text.leave(attachment, exit)
    }

    // ---- the table's commands, each one step of the window's undo ----

    /// The table made of `newAligns` and `newCells`, the cells' views kept so that an undo of what
    /// was typed in one finds it again; the table before registered as its undo, named `name`.
    func reshape(aligns newAligns: [gd_ColumnAlign], cells newCells: [[TableCellView]], name: String) {
        let old = (aligns, cells)
        let undo = attachment?.host?.text?.undoManager
        undo?.registerUndo(withTarget: self) { grid in
            MainActor.assumeIsolated { grid.reshape(aligns: old.0, cells: old.1, name: name) }
        }
        undo?.setActionName(name)
        let kept = Set(newCells.joined().map(ObjectIdentifier.init))
        if let focused = focusedCell, !kept.contains(ObjectIdentifier(focused)) {
            window?.makeFirstResponder(attachment?.host?.text)
        }
        for view in subviews where view is TableCellView && !kept.contains(ObjectIdentifier(view)) {
            view.removeFromSuperview()
        }
        aligns = newAligns
        cells = newCells
        renumbered()
        for line in cells {
            for cell in line {
                if let storage = cell.textStorage {
                    TableLooks.restyle(storage, style(row: cell.row, column: cell.column), align: aligns[cell.column])
                }
            }
        }
        floors = nil
        contentChanged()
        attachment?.host?.place()
    }

    /// Does `command` on the row or the column of `cell`.
    func perform(_ command: TableCommand, at cell: TableCellView) {
        let (row, column) = (cell.row, cell.column)
        func empty() -> TableCellView { made(NSAttributedString()) }
        switch command {
        case .addRowAbove, .addRowBelow:
            let at = command == .addRowAbove ? row : row + 1
            guard at > 0 else { return }
            var made = cells
            made.insert(aligns.indices.map { _ in empty() }, at: at)
            reshape(aligns: aligns, cells: made, name: command.title)
            focus(at, column)
        case .addColumnBefore, .addColumnAfter:
            let at = command == .addColumnBefore ? column : column + 1
            var made = aligns
            made.insert(GD_ColumnAlign_none, at: at)
            reshape(aligns: made, cells: cells.map { line in
                var line = line
                line.insert(empty(), at: at)
                return line
            }, name: command.title)
            focus(row, at)
        case .deleteRow:
            guard row > 0 else { return }
            var made = cells
            made.remove(at: row)
            reshape(aligns: aligns, cells: made, name: command.title)
            focus(min(row, made.count - 1), column)
        case .deleteColumn:
            guard aligns.count > 1 else { return }
            var made = aligns
            made.remove(at: column)
            reshape(aligns: made, cells: cells.map { line in
                var line = line
                line.remove(at: column)
                return line
            }, name: command.title)
            focus(row, min(column, made.count - 1))
        case .alignLeft, .alignCenter, .alignRight:
            guard let align = command.align else { return }
            var made = aligns
            made[column] = aligns[column] == align ? GD_ColumnAlign_none : align
            reshape(aligns: made, cells: cells, name: command.title)
            focus(row, column, end: true)
        }
    }

    /// Whether `command` can be done at `cell`: the header row is neither added above nor deleted,
    /// nor is a table's last column.
    func can(_ command: TableCommand, at cell: TableCellView) -> Bool {
        switch command {
        case .addRowAbove, .deleteRow: cell.row > 0
        case .deleteColumn: aligns.count > 1
        default: true
        }
    }
}

// ---- a cell edited ----

extension TableCellView {
    /// What the cell holds before its caret, a line broken within it a line feed: the cell is the
    /// block whose word the core completes.
    func beforeCaret() -> String {
        let string = self.string as NSString
        return string.substring(to: min(selectedRange().location, string.length))
            .replacingOccurrences(of: RichText.lineBreak, with: "\n")
    }

    /// The caret's x in the window: where a move up or down keeps it.
    func caretX() -> CGFloat {
        guard let manager = layoutManager, let container = textContainer else { return 0 }
        let at = selectedRange().location
        let length = (string as NSString).length
        var x: CGFloat = 0
        if length > 0, at < length {
            let glyph = manager.glyphIndexForCharacter(at: at)
            x = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minX
                + manager.location(forGlyphAt: glyph).x
        } else if length > 0 {
            let glyph = manager.glyphIndexForCharacter(at: length - 1)
            x = manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container).maxX
        }
        return convert(NSPoint(x: x + textContainerOrigin.x, y: 0), to: nil).x
    }

    /// Whether the caret is on the first, or the last, line of the cell.
    func caretOnLine(first: Bool) -> Bool {
        guard let manager = layoutManager, let container = textContainer else { return true }
        let length = (string as NSString).length
        guard length > 0 else { return true }
        let at = min(selectedRange().location, length)
        let glyph = manager.glyphIndexForCharacter(at: min(at, length - 1))
        let line = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let used = manager.usedRect(for: container)
        return first ? line.minY <= used.minY + 0.5 : line.maxY >= used.maxY - 0.5
    }

    // ---- the format commands, which reach a cell through the responder chain ----

    /// Whether the selection, or the typing where nothing is selected, has `style`.
    func holds(_ style: RichTextView.Style) -> Bool {
        let selection = selectedRange()
        guard selection.length > 0, let storage = textStorage else { return typingAttributes[style.key] != nil }
        var all = true
        storage.enumerateAttribute(style.key, in: selection) { value, _, stop in
            if value == nil {
                all = false
                stop.pointee = true
            }
        }
        return all
    }

    /// Turns `style` on over the selection, or off where all of it has it; with nothing selected,
    /// for what is typed next.
    func toggle(_ style: RichTextView.Style) {
        guard let grid, let storage = textStorage else { return }
        let selection = selectedRange()
        let on = !holds(style)
        guard selection.length > 0 else {
            var styles = typingAttributes.filter { RichText.inline.contains($0.key) }
            styles[style.key] = on ? true : nil
            let block = grid.style(row: row, column: column)
            styles[.richBlock] = block
            typingAttributes = styles.merging(TableLooks.looks(block, styles, align: grid.aligns[column])) { $1 }
            grid.attachment?.host?.moved()
            return
        }
        guard shouldChangeText(in: selection, replacementString: nil) else { return }
        storage.beginEditing()
        if on { storage.addAttribute(style.key, value: true, range: selection) } else {
            storage.removeAttribute(style.key, range: selection)
        }
        storage.endEditing()
        didChangeText()
    }

    @objc func formatStyle(_ sender: Any?) {
        guard isEditable, let tag = (sender as? NSMenuItem)?.tag, let style = RichTextView.Style(rawValue: tag)
        else { return }
        toggle(style)
    }

    @objc func formatLink(_: Any?) {
        guard isEditable else { return }
        LinkPopover.open(over: self)
    }

    /// A cell holds runs alone: the kinds of a paragraph are not offered in it.
    @objc func formatKind(_: Any?) {}

    @objc func tableCommand(_ sender: Any?) {
        guard isEditable, let tag = (sender as? NSMenuItem)?.tag, let command = TableCommand(rawValue: tag) else {
            return
        }
        grid?.perform(command, at: self)
    }

    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(formatStyle(_:)):
            item.state = isEditable && RichTextView.Style(rawValue: item.tag).map(holds) == true ? .on : .off
            return isEditable
        case #selector(formatLink(_:)):
            return isEditable
        case #selector(formatKind(_:)):
            item.state = .off
            return false
        case #selector(tableCommand(_:)):
            guard let command = TableCommand(rawValue: item.tag), let grid else { return false }
            item.state = command.align.map { grid.aligns[column] == $0 } == true ? .on : .off
            return isEditable && grid.can(command, at: self)
        default:
            return super.validateMenuItem(item)
        }
    }

    /// The text view's menu without its Font submenu, as the editor's, and the table's commands.
    override func menu(for event: NSEvent) -> NSMenu? {
        guard let menu = super.menu(for: event) else { return nil }
        guard isEditable else { return menu }
        RichTextView.withoutFonts(menu)
        menu.addItem(.separator())
        for item in TableCommand.items(prefix: "menu.table.") {
            item.target = self
            menu.addItem(item)
        }
        return menu
    }

    // ---- paste: a cell holds one line of runs ----

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        isEditable ? [.richBlocks] + super.readablePasteboardTypes : super.readablePasteboardTypes
    }

    /// `text` on one line: its tabs and line feeds spaces.
    static func oneLine(_ text: String) -> String {
        text.components(separatedBy: CharacterSet(charactersIn: "\t\r\n\u{2028}\u{2029}"))
            .filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// What is pasted or dropped into a cell is put on one line: the blocks of the editor's text
    /// their runs one after another, rich text what the editor knows of it, plain text as it is.
    override func readSelection(from board: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard isEditable, let grid else { return super.readSelection(from: board, type: type) }
        let rich: [NSPasteboard.PasteboardType] = [.rtf, .rtfd, .html, .init("com.apple.flat-rtfd")]
        let pasted = NSMutableAttributedString()
        if type == .richBlocks, let blocks = RichBlocks.read(board) {
            for block in blocks where !block.runs.isEmpty {
                if pasted.length > 0 { pasted.append(NSAttributedString(string: " ")) }
                for run in block.runs {
                    pasted.append(NSAttributedString(string: run.text, attributes: RichText.styles(of: run)))
                }
            }
        } else if rich.contains(type),
                  let read = board.readObjects(forClasses: [NSAttributedString.self])?.first as? NSAttributedString {
            pasted.append(RichText.reduced(read))
        } else if let plain = board.string(forType: .string) {
            pasted.append(NSAttributedString(string: plain))
        } else {
            return super.readSelection(from: board, type: type)
        }
        let line = NSMutableAttributedString()
        pasted.enumerateAttributes(in: NSRange(location: 0, length: pasted.length)) { attributes, range, _ in
            let words = TableCellView.oneLine((pasted.string as NSString).substring(with: range))
            var styles = attributes.filter { RichText.inline.contains($0.key) }
            let block = grid.style(row: row, column: column)
            styles[.richBlock] = block
            line.append(NSAttributedString(string: words, attributes: styles.merging(
                TableLooks.looks(block, styles, align: grid.aligns[column])) { $1 }))
        }
        let range = rangeForUserTextChange
        guard range.location != NSNotFound, shouldChangeText(in: range, replacementString: line.string) else {
            return false
        }
        textStorage?.replaceCharacters(in: range, with: line)
        didChangeText()
        setSelectedRange(NSRange(location: range.location + line.length, length: 0))
        return true
    }
}

// ---- the text around a table ----

extension RichTextView {
    private var text16: NSString { string as NSString }

    private func char(_ at: Int) -> String? {
        at >= 0 && at < text16.length ? text16.substring(with: NSRange(location: at, length: 1)) : nil
    }

    /// The table whose character is at `at`.
    func table(at: Int) -> TableAttachment? {
        guard at >= 0, at < text16.length else { return nil }
        return textStorage?.attribute(.attachment, at: at, effectiveRange: nil) as? TableAttachment
    }

    /// The characters of the caret's line.
    private func caretLine() -> NSRange {
        guard let manager = layoutManager, text16.length > 0 else { return NSRange(location: 0, length: 0) }
        let at = min(selectedRange().location, text16.length - 1)
        var glyphs = NSRange()
        _ = manager.lineFragmentRect(forGlyphAt: manager.glyphIndexForCharacter(at: at), effectiveRange: &glyphs)
        return manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
    }

    /// The caret's x in the window.
    private func caretX() -> CGFloat {
        guard let manager = layoutManager, let container = textContainer else { return 0 }
        let at = selectedRange().location
        var x: CGFloat = 0
        if at < text16.length {
            let glyph = manager.glyphIndexForCharacter(at: at)
            x = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minX
                + manager.location(forGlyphAt: glyph).x
        } else if at > 0 {
            let glyph = manager.glyphIndexForCharacter(at: at - 1)
            x = manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container).maxX
        }
        return convert(NSPoint(x: x + textContainerOrigin.x, y: 0), to: nil).x
    }

    /// Whether the caret is beside a table, in its line: what is typed there is a paragraph of its own.
    var besideTable: Bool {
        let selection = selectedRange()
        return selection.length == 0 && (table(at: selection.location) != nil
            || table(at: selection.location - 1) != nil)
    }

    /// The keys of the text a table changes: an arrow into the table from the line over or under it,
    /// or beside it; Delete after it, and forward Delete before it, select it first, and delete it
    /// once it is selected.
    func tableCommand(_ selector: Selector) -> Bool {
        let selection = selectedRange()
        let at = selection.location
        let empty = selection.length == 0
        let selectedTable = selection.length == 1 ? table(at: at) : nil
        switch selector {
        case #selector(NSResponder.moveDown(_:)):
            guard empty else { return false }
            if table(at: at) != nil || table(at: at - 1) != nil {
                setSelectedRange(NSRange(location: min((table(at: at) != nil ? at : at - 1) + 2, text16.length),
                                         length: 0))
                return true
            }
            guard let found = table(at: NSMaxRange(caretLine())) else { return false }
            enter(found, row: 0, x: caretX(), top: true)
        case #selector(NSResponder.moveUp(_:)):
            guard empty else { return false }
            if table(at: at) != nil || table(at: at - 1) != nil {
                setSelectedRange(NSRange(location: max((table(at: at) != nil ? at : at - 1) - 1, 0), length: 0))
                return true
            }
            let start = at == text16.length && char(at - 1) == "\n" ? at : caretLine().location
            let above = char(start - 1) == "\n" && table(at: start - 2) != nil ? start - 2 : start - 1
            guard let found = table(at: above) else { return false }
            enter(found, row: found.grid.cells.count - 1, x: caretX(), top: false)
        case #selector(NSResponder.moveRight(_:)):
            guard empty, let found = table(at: at) ?? (char(at) == "\n" ? table(at: at + 1) : nil) else {
                return false
            }
            enter(found, row: 0, column: 0)
        case #selector(NSResponder.moveLeft(_:)):
            guard empty, let found = table(at: at - 1) ?? (char(at - 1) == "\n" ? table(at: at - 2) : nil) else {
                return false
            }
            enter(found, row: found.grid.cells.count - 1, column: found.grid.aligns.count - 1, end: true)
        case #selector(NSResponder.deleteBackward(_:)), #selector(NSResponder.deleteWordBackward(_:)):
            if selectedTable != nil { return deleteTable(at: at) }
            guard empty else { return false }
            if table(at: at - 1) != nil {
                setSelectedRange(NSRange(location: at - 1, length: 1))
            } else if char(at - 1) == "\n", table(at: at - 2) != nil {
                setSelectedRange(NSRange(location: at - 2, length: 1))
            } else {
                return false
            }
        case #selector(NSResponder.deleteForward(_:)), #selector(NSResponder.deleteWordForward(_:)):
            if selectedTable != nil { return deleteTable(at: at) }
            guard empty else { return false }
            if table(at: at) != nil {
                setSelectedRange(NSRange(location: at, length: 1))
            } else if char(at) == "\n", table(at: at + 1) != nil {
                setSelectedRange(NSRange(location: at + 1, length: 1))
            } else {
                return false
            }
        default:
            return false
        }
        return true
    }

    /// The table at `at` taken away with the line feed that ends its line.
    private func deleteTable(at: Int) -> Bool {
        let range = NSRange(location: at, length: char(at + 1) == "\n" ? 2 : 1)
        guard shouldChangeText(in: range, replacementString: "") else { return true }
        textStorage?.replaceCharacters(in: range, with: "")
        didChangeText()
        setSelectedRange(NSRange(location: min(at, text16.length), length: 0))
        return true
    }

    /// The focus into a cell of `table`'s `row`: of `column`, at its start or its end, or of the
    /// column under `x`, in the window, on the cell's top or bottom line.
    func enter(_ table: TableAttachment, row: Int, column: Int? = nil, x: CGFloat? = nil, top: Bool = true,
               end: Bool = false) {
        let grid = table.grid
        guard let x, column == nil else { return grid.focus(row, column ?? 0, end: end) }
        let inside = grid.convert(NSPoint(x: x, y: 0), from: nil).x
        var edge: CGFloat = 0
        var under = grid.widths.count - 1
        for (place, width) in grid.widths.enumerated() {
            edge += width + TableLooks.rule
            if inside < edge {
                under = place
                break
            }
        }
        grid.focus(row, max(under, 0), x: x, top: top)
    }

    /// The caret out of `table`, to the text before or after it; Return out of its last row makes a
    /// paragraph after it where there is none.
    func leave(_ table: TableAttachment, _ exit: TableExit) {
        guard let tables, let at = tables.tables().first(where: { $0.attachment === table })?.at else { return }
        window?.makeFirstResponder(self)
        let rect = tables.rect(at: at, in: self)
        let location: Int
        switch exit {
        case .before:
            location = at > 0 ? at - 1 : at
        case .after:
            if at + 2 > text16.length {
                let end = NSRange(location: text16.length, length: 0)
                if shouldChangeText(in: end, replacementString: "\n") {
                    textStorage?.replaceCharacters(in: end, with: NSAttributedString(
                        string: "\n", attributes: RichText.typing(table.style.next, [:], first: false)))
                    didChangeText()
                }
            }
            location = min(at + 2, text16.length)
        case .up(let x):
            let point = convert(NSPoint(x: x, y: 0), from: nil)
            location = at == 0 ? 0
                : min(characterIndexForInsertion(at: NSPoint(x: point.x, y: rect.minY - 3)), at - 1)
        case .down(let x):
            let point = convert(NSPoint(x: x, y: 0), from: nil)
            location = max(characterIndexForInsertion(at: NSPoint(x: point.x, y: rect.maxY + 6)),
                           min(at + 2, text16.length))
        }
        setSelectedRange(NSRange(location: location, length: 0))
    }

    /// A table the selection holds is drawn as selected.
    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        tables?.selectionChanged()
    }

    /// What is typed beside a table, in its line, is a paragraph of its own: before the table, or
    /// after it.
    override func insertText(_ typed: Any, replacementRange: NSRange) {
        let words = (typed as? NSAttributedString)?.string ?? typed as? String ?? ""
        let range = replacementRange.location == NSNotFound ? selectedRange() : replacementRange
        guard !hasMarkedText(), range.length == 0, !words.isEmpty, words != "\n",
              let beside = table(at: range.location) ?? table(at: range.location - 1)
        else { return super.insertText(typed, replacementRange: replacementRange) }
        let before = table(at: range.location) != nil
        let paragraph = RichText.typing(beside.style.next, typingAttributes, first: false)
        let made = NSMutableAttributedString(string: before ? words + "\n" : "\n" + words, attributes: paragraph)
        guard shouldChangeText(in: range, replacementString: made.string) else { return }
        textStorage?.replaceCharacters(in: range, with: made)
        didChangeText()
        setSelectedRange(NSRange(location: range.location + (words as NSString).length + (before ? 0 : 1),
                                 length: 0))
    }

    // ---- Insert Table ----

    /// A table of two columns, its header row and one row, at the caret: in place of an empty
    /// paragraph, else on a line of its own after the text before the caret; the focus in its first
    /// cell.
    @objc func insertTable(_: Any?) {
        guard canInsertTable else { return }
        let around = caretStyle.shape
        let base = RichBlock(kind: GD_BlockKind_tableCell, listDepth: around.listDepth, quoteDepth: around.quoteDepth)
        let cells = (0 ..< 2).flatMap { row in
            (0 ..< 2).map { column in base.with(row: UInt32(row), column: UInt32(column)) }
        }
        guard let at = putOnLines(RichText.attributed(cells), in: selectedRange()) else { return }
        undoManager?.setActionName(GD_TEXT_insert_table)
        guard let made = table(at: at), let container = textContainer else { return }
        layoutManager?.ensureLayout(for: container)
        tables?.place()
        made.grid.focus(0, 0)
    }

    /// `blocks` that hold a table pasted in place of the selection, on lines of their own.
    func paste(_ blocks: [RichBlock]) -> Bool {
        let range = rangeForUserTextChange
        let made = RichText.attributed(blocks)
        guard range.location != NSNotFound, let at = putOnLines(made, in: range) else { return false }
        setSelectedRange(NSRange(location: min(at + made.length, text16.length), length: 0))
        return true
    }

    /// `made`, paragraphs of their own, in place of `range`: after a line feed where the text before
    /// it in its paragraph stays, and before one where the text after it does, as one change that
    /// undo takes back. Where `made` starts in the text, nil where it was not put.
    private func putOnLines(_ made: NSAttributedString, in range: NSRange) -> Int? {
        guard let storage = textStorage else { return nil }
        let paragraph = text16.paragraphRange(for: NSRange(location: range.location, length: 0))
        var contentEnd = 0
        text16.getParagraphStart(nil, end: nil, contentsEnd: &contentEnd, for: NSRange(location: range.location,
                                                                                         length: 0))
        let put = NSMutableAttributedString(attributedString: made)
        let after = range.location > paragraph.location
        if after { put.insert(NSAttributedString(string: "\n"), at: 0) }
        if NSMaxRange(range) < contentEnd { put.append(NSAttributedString(string: "\n")) }
        guard shouldChangeText(in: range, replacementString: put.string) else { return nil }
        storage.replaceCharacters(in: range, with: put)
        didChangeText()
        return range.location + (after ? 1 : 0)
    }

    /// Whether a table can be put at the caret: the text has the focus, and the caret is not in a
    /// code block or in what the editor doesn't know.
    var canInsertTable: Bool {
        isEditable && window?.firstResponder === self && !selectedParagraphs().contains { $0.style.multiline }
    }

    // ---- copy and paste of the editor's blocks ----

    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] {
        [.richBlocks, .rtf, .string]
    }

    /// The selection as its blocks, which a paste into an editor makes again, a table a table; and as
    /// rich and plain text, each table as its rows of cells separated by tabs.
    override func writeSelection(to board: NSPasteboard, types _: [NSPasteboard.PasteboardType]) -> Bool {
        guard let storage = textStorage else { return false }
        let selected = NSMutableAttributedString()
        for (place, range) in selectedRanges.map(\.rangeValue).enumerated() {
            if place > 0 { selected.append(NSAttributedString(string: "\n")) }
            selected.append(storage.attributedSubstring(from: range))
        }
        guard TableGrid.write(TableLooks.copied(selected), to: board) else { return false }
        board.addTypes([.richBlocks], owner: nil)
        return RichBlocks.write(RichText.blocks(of: selected, trailing: nil), to: board)
    }
}

extension RichBlock {
    /// This cell at `row` and `column`.
    func with(row: UInt32, column: UInt32) -> RichBlock {
        var block = self
        block.row = row
        block.column = column
        return block
    }
}

extension NSPasteboard.PasteboardType {
    /// The blocks of an editor's text, as `RichBlocks` writes them.
    static let richBlocks = NSPasteboard.PasteboardType("org.gitdesk.blocks")
}

/// The blocks of a document on a pasteboard, as a list of their fields, each enum its number.
enum RichBlocks {
    private struct Run: Codable {
        var text: String
        var bold, italic, strike, code: Bool
        var link: String
    }

    private struct Block: Codable {
        var kind, level, listDepth, quoteDepth, marker, number, row, column, columnAlign: UInt32
        var language: String
        var runs: [Run]
    }

    static func write(_ blocks: [RichBlock], to board: NSPasteboard) -> Bool {
        let written = blocks.map { block in
            Block(kind: block.kind.rawValue, level: block.level, listDepth: block.listDepth,
                  quoteDepth: block.quoteDepth, marker: block.marker.rawValue, number: block.number, row: block.row,
                  column: block.column, columnAlign: block.columnAlign.rawValue, language: block.language,
                  runs: block.runs.map {
                      Run(text: $0.text, bold: $0.bold, italic: $0.italic, strike: $0.strike, code: $0.code,
                          link: $0.link)
                  })
        }
        guard let data = try? JSONEncoder().encode(written) else { return false }
        return board.setData(data, forType: .richBlocks)
    }

    /// The blocks on `board`, read from none: what is pasted was made by the person.
    static func read(_ board: NSPasteboard) -> [RichBlock]? {
        guard let data = board.data(forType: .richBlocks),
              let read = try? JSONDecoder().decode([Block].self, from: data) else { return nil }
        return read.map { block in
            RichBlock(kind: gd_BlockKind(rawValue: block.kind), level: block.level, listDepth: block.listDepth,
                      quoteDepth: block.quoteDepth, marker: gd_ListMarker(rawValue: block.marker),
                      number: block.number, language: block.language, row: block.row, column: block.column,
                      columnAlign: gd_ColumnAlign(rawValue: block.columnAlign),
                      runs: block.runs.map {
                          RichRun(text: $0.text, bold: $0.bold, italic: $0.italic, strike: $0.strike, code: $0.code,
                                  link: $0.link)
                      })
        }
    }
}
