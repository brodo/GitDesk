// A table of an issue's text drawn as a grid, a view of its own that stands in the text at the place
// of one character (docs/adr/0304-a-table-of-an-issues-text-is-cells-of-the-document.md;
// docs/ux/macos-conventions.md, "A table in a text"). The character is a `TableAttachment` on a line
// of its own, whose cell reserves the table's size in the line; `TableHost`, the delegate of the
// text's layout manager, puts the table's view over the rect TextKit 1 gave that glyph after each
// layout, and takes it away when its character is gone. The table is a `TableGrid` of text views,
// one per cell, each on TextKit 1 with its cell's runs, in a `TableScroll` that scrolls it sideways
// where it is wider than the text.

import AppKit
import CGitDesk

/// A table of a document: its cells' blocks by row and column, and each column's alignment.
struct RichTableModel {
    /// The cells, a row of them each, as many in each row as the header has.
    var rows: [[RichBlock]]
    var aligns: [gd_ColumnAlign]

    /// The table of `cells`, the blocks of one table in the order of the text: a row or a column no
    /// cell names is left out but the header's, and a place no cell takes is an empty cell.
    init(_ cells: [RichBlock]) {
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

    /// The text of a cell: its runs drawn as the text around draws them, without its block's
    /// indent and spacing, aligned as its column; the header's bold.
    @MainActor
    static func text(of cell: RichBlock, align: gd_ColumnAlign) -> NSMutableAttributedString {
        let style = BlockStyle(cell)
        let out = NSMutableAttributedString()
        for run in cell.runs {
            let styles = RichText.styles(of: run)
            var looks = RichText.looks(style, styles, next: nil, first: true)
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = align == GD_ColumnAlign_right ? .right
                : align == GD_ColumnAlign_center ? .center : align == GD_ColumnAlign_left ? .left : .natural
            looks[.paragraphStyle] = paragraph
            out.append(NSAttributedString(string: run.text.replacingOccurrences(of: "\n", with: RichText.lineBreak),
                                          attributes: styles.merging(looks) { $1 }))
        }
        out.addAttribute(.richBlock, value: style, range: NSRange(location: 0, length: out.length))
        return out
    }

    /// `text` as it is copied: each table in it as its rows, a line each, its cells separated by
    /// tabs, as a spreadsheet copies cells; and a link to its address.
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
        let whole = NSRange(location: 0, length: out.length)
        out.removeAttribute(.link, range: whole)
        out.enumerateAttribute(.richLink, in: whole) { value, range, _ in
            if let address = value as? String { out.addAttribute(.link, value: address, range: range) }
        }
        return out
    }
}

/// The text view of one cell, which is selected and not edited.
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
        return cell
    }

    override func accessibilityParent() -> Any? {
        element
    }

    /// One selection at a time: a cell that takes the focus lets the text's go, and one that
    /// loses it lets its own go.
    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { grid?.attachment?.host?.cellFocused() }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { setSelectedRange(NSRange(location: 0, length: 0)) }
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
    let aligns: [gd_ColumnAlign]
    private(set) var cells: [[TableCellView]] = []
    private(set) var widths: [CGFloat] = []
    private(set) var heights: [CGFloat] = []
    private var measured: (width: CGFloat, size: NSSize)?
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
        super.init(frame: .zero)
        cells = model.rows.enumerated().map { row, blocks in
            blocks.enumerated().map { column, block in
                let cell = TableCellView.made(TableLooks.text(of: block, align: aligns[column]))
                cell.grid = self
                cell.row = row
                cell.column = column
                cell.delegate = self
                addSubview(cell)
                return cell
            }
        }
        // A table of rows of cells, each element told its parent, its children and its place; its
        // frame is set as the grid is laid out.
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

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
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
    weak var host: TableHost?
    /// The width of the text the table was last measured in.
    fileprivate(set) var width: CGFloat = 0

    @MainActor
    init(_ model: RichTableModel) {
        grid = TableGrid(model)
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
    private var placing = false

    init(identifier: String) {
        self.identifier = identifier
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
    private func rect(at location: Int, in text: NSTextView) -> NSRect {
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
            table.grid.apply(width: table.width)
            table.grid.setAccessibilityIdentifier("\(identifier).table:\(place)")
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

    /// A cell took the focus: the text's selection is let go.
    func cellFocused() {
        guard let text else { return }
        text.setSelectedRange(NSRange(location: text.selectedRange().location, length: 0))
    }

    /// The tables' views, as accessibility children of the text.
    var grids: [TableGrid] {
        tables().map(\.attachment.grid)
    }
}
