// A table of an issue's text drawn as a grid, a view of its own that stands in the text at the place
// of one character (docs/adr/0304-a-table-of-an-issues-text-is-cells-of-the-document.md;
// docs/ux/macos-conventions.md, "A table in a text"). The character is a `TableAttachment` on a line
// of its own, whose cell reserves the table's size in the line; `TableHost`, the delegate of the
// text's layout manager, puts the table's view over the rect TextKit 1 gave that glyph after each
// layout, and takes it away when its character is gone. The table is a `TableGrid` of text views,
// one per cell, each on TextKit 1 with its cell's runs, in a `TableScroll` that scrolls it sideways
// where it is wider than the text. Where the text is edited, so are the cells (RichTableEdit.swift).

import AppKit
import CGitDesk

/// A table of a document: its cells' blocks by row and column, and each column's alignment.
struct RichTableModel {
    /// The cells, a row of them each, as many in each row as the header has.
    var rows: [[RichBlock]]
    var aligns: [gd_ColumnAlign]
    /// What every cell of the table shares: the block it was read from and its depths, the first
    /// cell's block without its runs.
    var base: RichBlock

    /// The table of `cells`, the blocks of one table in the order of the text: a row or a column no
    /// cell names is left out but the header's, and a place no cell takes is an empty cell.
    init(_ cells: [RichBlock]) {
        base = cells.first ?? RichBlock(kind: GD_BlockKind_tableCell)
        base.runs = []
        base.row = 0
        base.column = 0
        base.columnAlign = GD_ColumnAlign_none
        let columns = Int(cells.filter { $0.row == 0 }.map(\.column).max().map { $0 + 1 } ?? 0)
        var byRow: [UInt32: [RichBlock]] = [:]
        for cell in cells where Int(cell.column) < columns { byRow[cell.row, default: []].append(cell) }
        aligns = (0 ..< columns).map { column in
            cells.first { Int($0.column) == column }?.columnAlign ?? GD_ColumnAlign_none
        }
        rows = byRow.keys.sorted().map { row in
            (0 ..< columns).map { column in
                byRow[row]?.first { Int($0.column) == column }
                    ?? RichBlock(kind: GD_BlockKind_tableCell, row: row, column: UInt32(column))
            }
        }
    }
}

/// A piece of a document as a text shows it: a block, or a table of the cells that follow each
/// other, a cell at row 0 and column 0 starting each.
enum RichPiece {
    case block(RichBlock)
    case table([RichBlock])

    static func pieces(_ blocks: [RichBlock]) -> [RichPiece] {
        var out: [RichPiece] = []
        for block in blocks {
            guard block.kind == GD_BlockKind_tableCell else {
                out.append(.block(block))
                continue
            }
            if case .table(let cells) = out.last, block.row != 0 || block.column != 0 {
                out[out.count - 1] = .table(cells + [block])
            } else {
                out.append(.table([block]))
            }
        }
        return out
    }
}

/// How a table is drawn.
enum TableLooks {
    /// How far a cell's text stands in from its rules, beside and over and under.
    static let padX: CGFloat = 6
    static let padY: CGFloat = 4
    static let rule: CGFloat = 1
    /// A word longer than this may be broken: a column is never made narrower than its longest
    /// word, up to this.
    static let longestWord: CGFloat = 220
    /// The widest a column of a table that scrolls sideways is made, its longest word allowing.
    static let readable: CGFloat = 240
    /// How far a table's bottom stands under its line's baseline.
    static let drop: CGFloat = 4

    /// The attributes a text of a cell of `style` with `styles` is drawn with: as the text around
    /// draws it, without its block's indent and spacing, aligned as its column; the header's bold.
    @MainActor
    static func looks(_ style: BlockStyle, _ styles: [NSAttributedString.Key: Any],
                      align: gd_ColumnAlign) -> [NSAttributedString.Key: Any] {
        var looks = RichText.looks(style, styles, next: nil, first: true)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = align == GD_ColumnAlign_right ? .right
            : align == GD_ColumnAlign_center ? .center : align == GD_ColumnAlign_left ? .left : .natural
        looks[.paragraphStyle] = paragraph
        return looks
    }

    /// The text of a cell: its runs drawn as `looks` draws them.
    @MainActor
    static func text(of cell: RichBlock, align: gd_ColumnAlign) -> NSMutableAttributedString {
        let style = BlockStyle(cell)
        let out = NSMutableAttributedString()
        for run in cell.runs {
            let piece = RichText.text(of: run)
            piece.addAttributes(looks(style, RichText.styles(of: run), align: align),
                                range: NSRange(location: 0, length: piece.length))
            out.append(piece)
        }
        out.addAttribute(.richBlock, value: style, range: NSRange(location: 0, length: out.length))
        return out
    }

    /// Draws each text of a cell's `storage` as its styles, the cell's block `style`, after an edit
    /// or a move of the cell to another row or column.
    @MainActor
    static func restyle(_ storage: NSTextStorage, _ style: BlockStyle, align: gd_ColumnAlign) {
        let whole = NSRange(location: 0, length: storage.length)
        storage.beginEditing()
        for key in RichText.drawn { storage.removeAttribute(key, range: whole) }
        storage.enumerateAttributes(in: whole) { attributes, part, _ in
            storage.addAttributes(looks(style, attributes, align: align), range: part)
        }
        storage.addAttribute(.richBlock, value: style, range: whole)
        storage.endEditing()
    }

    /// `text` as it is copied: each table in it as its rows, a line each, its cells separated by
    /// tabs, as a spreadsheet copies cells; each reference's chip as its words; and a link to its
    /// address.
    @MainActor
    static func copied(_ text: NSAttributedString) -> NSAttributedString {
        let out = NSMutableAttributedString(attributedString: text)
        var tables: [(NSRange, TableAttachment)] = []
        out.enumerateAttribute(.attachment, in: NSRange(location: 0, length: out.length)) { value, range, _ in
            if let table = value as? TableAttachment { tables.append((range, table)) }
        }
        for (range, attachment) in tables.reversed() {
            let rows = NSMutableAttributedString()
            for (place, row) in attachment.grid.cells.enumerated() {
                if place > 0 { rows.append(NSAttributedString(string: "\n")) }
                for (column, cell) in row.enumerated() {
                    if column > 0 { rows.append(NSAttributedString(string: "\t")) }
                    rows.append(cell.textStorage ?? NSAttributedString())
                }
            }
            out.replaceCharacters(in: range, with: rows)
        }
        var chips: [(NSRange, ReferenceChip)] = []
        out.enumerateAttribute(.attachment, in: NSRange(location: 0, length: out.length)) { value, range, _ in
            if let chip = value as? ReferenceChip { chips.append((range, chip)) }
        }
        for (range, chip) in chips.reversed() {
            var attributes = out.attributes(at: range.location, effectiveRange: nil)
            attributes[.attachment] = nil
            out.replaceCharacters(in: range, with: NSAttributedString(string: chip.run.text, attributes: attributes))
        }
        let whole = NSRange(location: 0, length: out.length)
        out.removeAttribute(.link, range: whole)
        out.enumerateAttribute(.richLink, in: whole) { value, range, _ in
            if let address = value as? String { out.addAttribute(.link, value: address, range: range) }
        }
        return out
    }
}

/// The text view of one cell, which is selected, and edited where the text around is.
final class TableCellView: NSTextView {
    weak var grid: TableGrid?
    var row = 0
    var column = 0
    /// The cell to accessibility: an AXCell of its row and column, holding this text.
    let element = NSAccessibilityElement()

    static func made(_ text: NSAttributedString) -> TableCellView {
        let storage = NSTextStorage(attributedString: text)
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 100, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.widthTracksTextView = false
        layout.addTextContainer(container)
        let cell = TableCellView(frame: NSRect(x: 0, y: 0, width: 100, height: 16), textContainer: container)
        cell.isEditable = false
        cell.isSelectable = true
        cell.isRichText = true
        cell.importsGraphics = false
        cell.drawsBackground = false
        cell.textContainerInset = .zero
        cell.isVerticallyResizable = false
        cell.isHorizontallyResizable = false
        cell.isAutomaticLinkDetectionEnabled = false
        // A link's color and underline are the text's own, and a chip draws its own.
        cell.linkTextAttributes = [.cursor: NSCursor.pointingHand]
        cell.usesFontPanel = false
        cell.usesRuler = false
        cell.allowsUndo = true
        return cell
    }

    /// The links and chips of the cell of a text read, to accessibility (`RichTextReader.offer`).
    var links: [LinkElement] = []

    override func accessibilityParent() -> Any? {
        element
    }

    override func accessibilityChildren() -> [Any]? {
        (super.accessibilityChildren() ?? []) + links
    }

    /// The cell's text, each chip its words.
    override func accessibilityValue() -> String? {
        textStorage.map(ReferenceChip.spoken)
    }

    override func mouseDown(with event: NSEvent) {
        pressingChip(event) { super.mouseDown(with: event) }
    }

    /// One selection at a time: a cell that takes the focus lets the text's go, and one that
    /// loses it lets its own go.
    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { grid?.attachment?.host?.cellFocused(self) }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned {
            // Once the window names another first responder, or the cell draws a caret at the start.
            DispatchQueue.main.async { [weak self] in
                // A cell taken from its table, by a row or a column deleted, is left as it is.
                guard let self, let window, window.firstResponder !== self else { return }
                setSelectedRange(NSRange(location: 0, length: 0))
            }
            grid?.attachment?.host?.cellLeft(self)
        }
        return resigned
    }

    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] {
        [.rtf, .string]
    }

    override func writeSelection(to board: NSPasteboard, types _: [NSPasteboard.PasteboardType]) -> Bool {
        guard let storage = textStorage else { return false }
        return TableGrid.write(TableLooks.copied(storage.attributedSubstring(from: selectedRange())), to: board)
    }
}

/// The grid: the cells' text views in their columns and rows, the header's fill and the rules.
final class TableGrid: NSView, NSTextViewDelegate {
    /// Each column's alignment, and the cells by row; changed as the table is edited
    /// (RichTableEdit.swift).
    var aligns: [gd_ColumnAlign]
    var cells: [[TableCellView]] = []
    /// What every cell shares: the block the table was read from and its depths.
    let base: RichBlock
    private(set) var widths: [CGFloat] = []
    private(set) var heights: [CGFloat] = []
    var measured: (width: CGFloat, size: NSSize)?
    /// The widths no column is made narrower than while a cell of the table has the focus, so that
    /// the grid doesn't move under the caret as a cell's text is taken away; nil otherwise.
    var floors: [CGFloat]?
    /// Whether its cells are edited.
    private(set) var editable = false
    weak var attachment: TableAttachment?
    /// The rows to accessibility, AXRows of their cells' elements.
    private(set) var rowElements: [NSAccessibilityElement] = []
    /// Whether the selection of the text around holds the table.
    var selectedInText = false {
        didSet { if oldValue != selectedInText { needsDisplay = true } }
    }

    override var isFlipped: Bool {
        true
    }

    init(_ model: RichTableModel) {
        aligns = model.aligns
        base = model.base
        super.init(frame: .zero)
        cells = model.rows.enumerated().map { row, blocks in
            blocks.enumerated().map { column, block in
                let cell = made(TableLooks.text(of: block, align: aligns[column]))
                cell.row = row
                cell.column = column
                return cell
            }
        }
        renumbered()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// A cell of this grid that shows `text`.
    func made(_ text: NSAttributedString) -> TableCellView {
        let cell = TableCellView.made(text)
        cell.grid = self
        cell.delegate = self
        cell.isEditable = editable
        addSubview(cell)
        return cell
    }

    /// The cells edited, or only selected.
    func setEditable(_ edited: Bool) {
        guard edited != editable else { return }
        editable = edited
        for cell in cells.joined() { cell.isEditable = edited }
    }

    /// The block of the cell at `row` and `column`, without its runs.
    func style(row: Int, column: Int) -> BlockStyle {
        var shape = base
        shape.row = UInt32(row)
        shape.column = UInt32(column)
        shape.columnAlign = column < aligns.count ? aligns[column] : GD_ColumnAlign_none
        return BlockStyle(shape)
    }

    /// Each cell told its place, and the rows to accessibility made again: a table of rows of
    /// cells, each element told its parent, its children and its place; its frame is set as the
    /// grid is laid out.
    func renumbered() {
        for (row, line) in cells.enumerated() {
            for (column, cell) in line.enumerated() {
                cell.row = row
                cell.column = column
                if cell.superview !== self { addSubview(cell) }
            }
        }
        rowElements = cells.enumerated().map { index, line in
            let row = NSAccessibilityElement()
            row.setAccessibilityRole(.row)
            row.setAccessibilityParent(self)
            row.setAccessibilityIndex(index)
            row.setAccessibilityChildren(line.map(\.element))
            for cell in line {
                cell.element.setAccessibilityRole(.cell)
                cell.element.setAccessibilityParent(row)
                cell.element.setAccessibilityChildren([cell])
                cell.element.setAccessibilityRowIndexRange(NSRange(location: cell.row, length: 1))
                cell.element.setAccessibilityColumnIndexRange(NSRange(location: cell.column, length: 1))
            }
            return row
        }
    }

    // ---- layout ----

    /// The size of a cell's text laid out `width` wide.
    private func textSize(_ cell: TableCellView, width: CGFloat) -> NSSize {
        guard let manager = cell.layoutManager, let container = cell.textContainer else { return .zero }
        container.size = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
        manager.ensureLayout(for: container)
        var used = manager.usedRect(for: container)
        if cell.textStorage?.length ?? 0 == 0 {
            used.size.height = manager.defaultLineHeight(for: NSFont.systemFont(ofSize: RichText.bodySize))
        }
        return NSSize(width: ceil(used.width), height: ceil(used.height))
    }

    /// The width of a cell's text on one line, each line it breaks itself its own.
    private func naturalWidth(_ cell: TableCellView) -> CGFloat {
        guard let storage = cell.textStorage else { return 0 }
        let text = NSMutableAttributedString(attributedString: storage)
        text.addAttribute(.paragraphStyle, value: NSParagraphStyle.default,
                          range: NSRange(location: 0, length: text.length))
        return ceil(text.boundingRect(with: NSSize(width: 1e6, height: 1e6), options: [.usesLineFragmentOrigin])
            .width)
    }

    /// The width of the cell's longest word, up to `TableLooks.longestWord`.
    private func longestWord(_ cell: TableCellView) -> CGFloat {
        guard let storage = cell.textStorage else { return 0 }
        let string = storage.string as NSString
        var longest: CGFloat = 0
        let whole = NSRange(location: 0, length: string.length)
        string.enumerateSubstrings(in: whole, options: .byWords) { _, range, _, _ in
            longest = max(longest, ceil(storage.attributedSubstring(from: range).size().width))
        }
        return min(longest, TableLooks.longestWord)
    }

    /// The table's size in a text `width` wide: each column as wide as its widest cell on one
    /// line; where they don't fit, the widest made narrower, down to their longest word, so that
    /// they fit; where even that doesn't, each up to a width that reads, and the table is wider
    /// than the text.
    @discardableResult
    func measure(width: CGFloat) -> NSSize {
        if let measured, measured.width == width { return measured.size }
        let count = aligns.count
        let pad = 2 * TableLooks.padX
        var natural = [CGFloat](repeating: pad + 8, count: count)
        var least = natural
        for row in cells {
            for (column, cell) in row.enumerated() {
                natural[column] = max(natural[column], naturalWidth(cell) + pad)
                least[column] = max(least[column], longestWord(cell) + pad)
            }
        }
        let available = width - TableLooks.rule * CGFloat(count + 1)
        var shown = natural
        if natural.reduce(0, +) > available {
            if least.reduce(0, +) >= available {
                shown = zip(natural, least).map { min($0, max($1, TableLooks.readable)) }
            } else {
                // The greatest width each column is cut to that fits, each no narrower than its
                // longest word.
                func fit(_ most: CGFloat) -> [CGFloat] { zip(natural, least).map { min($0, max(most, $1)) } }
                var low: CGFloat = 0
                var high = natural.max() ?? 0
                for _ in 0 ..< 40 {
                    let middle = (low + high) / 2
                    if fit(middle).reduce(0, +) > available { high = middle } else { low = middle }
                }
                shown = fit(low).map { floor($0) }
            }
        }
        if let floors, floors.count == shown.count { shown = zip(shown, floors).map { max($0, $1) } }
        heights = cells.map { row in
            row.enumerated().map { column, cell in textSize(cell, width: shown[column] - pad).height }
                .max().map { $0 + 2 * TableLooks.padY } ?? 0
        }
        widths = shown
        let size = NSSize(width: shown.reduce(0, +) + TableLooks.rule * CGFloat(count + 1),
                          height: heights.reduce(0, +) + TableLooks.rule * CGFloat(heights.count + 1))
        measured = (width, size)
        return size
    }

    /// The cells put in their places for a text `width` wide.
    func apply(width: CGFloat) {
        let size = measure(width: width)
        var y = TableLooks.rule
        for (row, line) in cells.enumerated() {
            var x = TableLooks.rule
            for (column, cell) in line.enumerated() {
                let frame = NSRect(x: x + TableLooks.padX, y: y + TableLooks.padY,
                                   width: widths[column] - 2 * TableLooks.padX,
                                   height: heights[row] - 2 * TableLooks.padY)
                cell.textContainer?.size = NSSize(width: frame.width, height: CGFloat.greatestFiniteMagnitude)
                if cell.frame != frame { cell.frame = frame }
                cell.element.setAccessibilityFrameInParentSpace(
                    NSRect(x: x, y: y, width: widths[column], height: heights[row]))
                x += widths[column] + TableLooks.rule
            }
            rowElements[row].setAccessibilityFrameInParentSpace(
                NSRect(x: 0, y: y, width: size.width, height: heights[row]))
            y += heights[row] + TableLooks.rule
        }
        if frame.size != size {
            setFrameSize(size)
            needsDisplay = true
        }
    }

    // ---- drawing ----

    override func draw(_: NSRect) {
        guard let header = heights.first else { return }
        NSColor.quaternarySystemFill.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: header + TableLooks.rule).fill()
        NSColor.separatorColor.setFill()
        var y: CGFloat = 0
        NSRect(x: 0, y: 0, width: bounds.width, height: TableLooks.rule).fill()
        for height in heights {
            y += TableLooks.rule + height
            NSRect(x: 0, y: y, width: bounds.width, height: TableLooks.rule).fill()
        }
        var x: CGFloat = 0
        NSRect(x: 0, y: 0, width: TableLooks.rule, height: bounds.height).fill()
        for width in widths {
            x += TableLooks.rule + width
            NSRect(x: x, y: 0, width: TableLooks.rule, height: bounds.height).fill()
        }
        // Selected in the text, as an object: the text's selection shows behind the table, which
        // is outlined, as Notes outlines a table it selected.
        if selectedInText {
            NSColor.selectedContentBackgroundColor.setStroke()
            let outline = NSBezierPath(rect: bounds.insetBy(dx: 1, dy: 1))
            outline.lineWidth = 2
            outline.stroke()
        }
    }

    // ---- the cells' delegate ----

    func textView(_: NSTextView, clickedOnLink link: Any, at _: Int) -> Bool {
        if let place = (link as? NSNumber)?.uint32Value { attachment?.host?.clicked(place) }
        if let chip = link as? ReferenceChip, chip.offered { attachment?.host?.referred(chip.run) }
        return true
    }

    // ---- accessibility: a table of rows of cells ----

    override func isAccessibilityElement() -> Bool {
        true
    }

    override func accessibilityRole() -> NSAccessibility.Role? {
        .table
    }

    override func accessibilityRows() -> [Any]? {
        rowElements
    }

    override func accessibilityChildren() -> [Any]? {
        rowElements
    }

    override func accessibilityColumnHeaderUIElements() -> [Any]? {
        cells.first?.map { $0.element }
    }

    /// VoiceOver says the table's size from these, in its own words.
    override func accessibilityRowCount() -> Int {
        cells.count
    }

    override func accessibilityColumnCount() -> Int {
        aligns.count
    }

    /// Writes `text` to `board` as rich and as plain text.
    static func write(_ text: NSAttributedString, to board: NSPasteboard) -> Bool {
        let whole = NSRange(location: 0, length: text.length)
        board.declareTypes([.rtf, .string], owner: nil)
        if let rtf = text.rtf(from: whole, documentAttributes: [:]) { board.setData(rtf, forType: .rtf) }
        return board.setString(text.string, forType: .string)
    }
}

/// The table's scroll view, which scrolls it sideways where it is wider than the text; a scroll
/// mostly up or down goes on to the page around.
final class TableScroll: NSScrollView {
    override func scrollWheel(with event: NSEvent) {
        if abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) {
            nextResponder?.scrollWheel(with: event)
        } else {
            super.scrollWheel(with: event)
        }
    }
}

/// A table in the text: one character, whose cell is as large as the table at the text's width.
final class TableAttachment: NSTextAttachment {
    let grid: TableGrid
    let scroll: TableScroll
    /// The block of the table's paragraph in the text, the same object while it is there.
    let style: BlockStyle
    weak var host: TableHost?
    /// The width of the text the table was last measured in.
    fileprivate(set) var width: CGFloat = 0

    @MainActor
    init(_ model: RichTableModel) {
        grid = TableGrid(model)
        style = BlockStyle(model.base)
        scroll = TableScroll()
        super.init(data: nil, ofType: nil)
        grid.attachment = self
        attachmentCell = TableAttachmentCell()
        scroll.documentView = grid
        scroll.hasHorizontalScroller = true
        scroll.hasVerticalScroller = false
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.verticalScrollElasticity = .none
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// The size the table takes in a text `width` wide: never wider than the text.
    @MainActor
    func size(for width: CGFloat) -> NSSize {
        self.width = width
        let size = grid.measure(width: width)
        return NSSize(width: min(size.width, width), height: size.height)
    }

    final class TableAttachmentCell: NSTextAttachmentCell {
        override func cellFrame(for container: NSTextContainer, proposedLineFragment line: NSRect,
                                glyphPosition position: NSPoint, characterIndex _: Int) -> NSRect {
            let width = max(line.width - position.x - container.lineFragmentPadding, 40)
            // TextKit 1 lays out on the main thread, as the text view it serves.
            let size = MainActor.assumeIsolated { (attachment as? TableAttachment)?.size(for: width) } ?? .zero
            return NSRect(x: 0, y: -TableLooks.drop, width: size.width, height: size.height)
        }

        override func cellBaselineOffset() -> NSPoint {
            NSPoint(x: 0, y: -TableLooks.drop)
        }

        /// The table's view draws it, over the cell.
        override func draw(withFrame _: NSRect, in _: NSView?) {}

        override func wantsToTrackMouse() -> Bool {
            false
        }
    }
}

/// Puts each table's view over the rect its glyph was given, after each layout of `text`, and
/// takes it away when its character is gone; tells the text which tables its selection holds.
@MainActor
final class TableHost: NSObject, NSLayoutManagerDelegate {
    /// The text the tables stand in, whose layout manager's delegate this is.
    weak var text: NSTextView?
    /// The identifier of the text, after which each table's is named, `<text>.table:<n>`.
    let identifier: String
    /// A link of a cell clicked, by its place among the links of the text.
    var clicked: (UInt32) -> Void = { _ in }
    /// A reference's chip of a cell clicked, by its run.
    var referred: (RichRun) -> Void = { _ in }
    /// Whether the cells are edited, as the text is.
    let editable: Bool
    /// What the text does after a cell or the table changed, and after the focus or the selection
    /// of a cell moved.
    var changed: () -> Void = {}
    var moved: () -> Void = {}
    /// Takes a command of a cell before the table does, as the text's delegate takes the text's.
    var commands: (Selector) -> Bool = { _ in false }
    /// What the text does once a cell is left for a view that is neither the text nor a cell.
    var ended: () -> Void = {}
    /// The cell that took the focus last.
    private weak var entered: TableCellView?
    /// The cell that has the focus: a cell hidden or taken from the window with the focus loses it
    /// without being told.
    var focused: TableCellView? {
        entered.flatMap { $0.window?.firstResponder === $0 ? $0 : nil }
    }
    private var placing = false

    init(identifier: String, editable: Bool = false) {
        self.identifier = identifier
        self.editable = editable
    }

    /// TextKit 1 lays out on the main thread, as the text view it serves.
    nonisolated func layoutManager(_: NSLayoutManager, didCompleteLayoutFor _: NSTextContainer?, atEnd: Bool) {
        MainActor.assumeIsolated { if atEnd { place() } }
    }

    /// The tables of `text`, each with its character's place.
    static func tables(of text: NSAttributedString) -> [(attachment: TableAttachment, at: Int)] {
        var out: [(TableAttachment, Int)] = []
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            if let table = value as? TableAttachment { out.append((table, range.location)) }
        }
        return out
    }

    /// The tables of the text, each with its character's place.
    func tables() -> [(attachment: TableAttachment, at: Int)] {
        text?.textStorage.map(TableHost.tables(of:)) ?? []
    }

    /// The rect the glyph of the table at `location` was given, in the text view.
    func rect(at location: Int, in text: NSTextView) -> NSRect {
        guard let manager = text.layoutManager else { return .zero }
        let glyph = manager.glyphIndexForCharacter(at: location)
        let line = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let at = manager.location(forGlyphAt: glyph)
        let size = manager.attachmentSize(forGlyphAt: glyph)
        let origin = text.textContainerOrigin
        return NSRect(x: origin.x + line.minX + at.x, y: origin.y + line.minY + at.y + TableLooks.drop - size.height,
                      width: size.width, height: size.height)
    }

    /// Each table's view over its glyph, laid out at the width it was measured for.
    func place() {
        guard !placing, let text else { return }
        placing = true
        defer { placing = false }
        var present = Set<ObjectIdentifier>()
        for (place, (table, at)) in tables().enumerated() {
            table.host = self
            present.insert(ObjectIdentifier(table.scroll))
            table.grid.setEditable(editable)
            table.grid.apply(width: table.width)
            let named = "\(identifier).table:\(place)"
            table.grid.setAccessibilityIdentifier(named)
            for cell in table.grid.cells.joined() {
                cell.setAccessibilityIdentifier("\(named).cell:\(cell.row).\(cell.column)")
            }
            let frame = rect(at: at, in: text)
            if table.scroll.superview !== text { text.addSubview(table.scroll) }
            if table.scroll.frame != frame { table.scroll.frame = frame }
        }
        for view in text.subviews where view is TableScroll && !present.contains(ObjectIdentifier(view)) {
            view.removeFromSuperview()
        }
        selectionChanged()
    }

    /// Each table drawn as selected where the text's selection holds its character.
    func selectionChanged() {
        let ranges = text?.selectedRanges.map(\.rangeValue) ?? []
        for (table, at) in tables() {
            table.grid.selectedInText = ranges.contains { $0.length > 0 && NSLocationInRange(at, $0) }
        }
    }

    /// A cell took the focus: the text's selection is let go, and an edited table keeps its
    /// columns' widths while one of its cells has the focus.
    func cellFocused(_ cell: TableCellView) {
        entered = cell
        if editable, let grid = cell.grid, grid.floors == nil { grid.floors = grid.widths }
        if let text { text.setSelectedRange(NSRange(location: text.selectedRange().location, length: 0)) }
        if editable { MainMenu.italicTakesKey(true) }
        // Once the window names the cell its first responder.
        DispatchQueue.main.async { [weak self] in self?.moved() }
    }

    /// A cell lost the focus: where it went to no cell of its table, the table fits its columns to
    /// their content again; where it went to neither the text nor a cell, the text was left.
    func cellLeft(_ cell: TableCellView) {
        if entered === cell { entered = nil }
        guard editable else { return }
        MainMenu.italicTakesKey(false)
        // The window names the responder that takes the focus once this one let it go.
        DispatchQueue.main.async { [weak self, weak cell] in
            guard let self, let cell, let grid = cell.grid else { return }
            let now = cell.window?.firstResponder
            if (now as? TableCellView)?.grid !== grid, grid.floors != nil {
                grid.floors = nil
                grid.relaid()
            }
            if now !== text, !(now is TableCellView && (now as? TableCellView)?.grid?.attachment?.host === self) {
                ended()
            }
            moved()
        }
    }

    /// The table of `attachment` changed its size: its line is laid out again, and the views
    /// placed over their glyphs.
    func resized(_ attachment: TableAttachment) {
        guard let text, let manager = text.layoutManager, let container = text.textContainer,
              let at = tables().first(where: { $0.attachment === attachment })?.at else { return }
        let length = text.textStorage?.length ?? 0
        manager.invalidateLayout(forCharacterRange: NSRange(location: at, length: 1), actualCharacterRange: nil)
        manager.invalidateDisplay(forCharacterRange: NSRange(location: at, length: length - at))
        manager.ensureLayout(for: container)
        text.sizeToFit()
        place()
    }

    /// The tables' views, as accessibility children of the text.
    var grids: [TableGrid] {
        tables().map(\.attachment.grid)
    }
}
