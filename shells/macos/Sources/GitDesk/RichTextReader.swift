// An issue's text as it is read: a document of the core drawn as the rich text editor draws it, in
// a text view that is selected and not edited (docs/ux/macos-conventions.md, "A text read as it was
// written"; docs/adr/0303-an-issues-text-is-a-document-read-from-markdown.md), each table a grid of
// its own in the text (RichTable.swift).

import AppKit
import CGitDesk

/// A document drawn with the editor's attributed text (`RichText.attributed`) and its layout
/// manager, which draws the markers of a list, a task's checkbox, a quote's bars and a code
/// block's fill, each table as a grid: as tall as its text at the width it is given, its text where
/// the editor's stands. The text can be selected and copied; a task's checkbox is drawn and not
/// clicked. Its links are drawn as AppKit draws a link, and a click on one, a cell's too, calls
/// `clicked` with the link's place among the links of the text, in the order of its blocks, a
/// table's cells in theirs, as the core counts them (`IssueLinkChoice`). Each reference is a chip
/// (ReferenceChip.swift), and a click on one the view offers calls `referred` with its run. Tab and
/// ⇧Tab select the next and the previous link or chip, Return follows the one selected; each is a
/// link to accessibility.
@MainActor
final class RichTextReader: NSTextView, NSTextViewDelegate {
    /// Where the text stands in the view: as in the editor's box, beside; over and under, the room
    /// a code block's fill takes past its text.
    static let inset = NSSize(width: RichTextEditor.inset.width, height: 4)

    var clicked: (UInt32) -> Void = { _ in } {
        didSet { tables.clicked = clicked }
    }

    var referred: (RichRun) -> Void = { _ in } {
        didSet { tables.referred = referred }
    }

    private var blocks: [RichBlock]?
    private var width: CGFloat = 0
    private let tables: TableHost
    /// The links and chips of the text to accessibility.
    private var links: [LinkElement] = []

    init(identifier: String) {
        let storage = NSTextStorage()
        let layout = RichLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)
        tables = TableHost(identifier: identifier)
        super.init(frame: NSRect(x: 0, y: 0, width: 300, height: 20), textContainer: container)
        tables.text = self
        tables.commands = { [unowned self] in command($0) }
        layout.delegate = tables
        // A link's color and underline are the text's own (`RichText.looks`), and a chip draws its
        // own: the text view adds the pointer alone.
        linkTextAttributes = [.cursor: NSCursor.pointingHand]
        isEditable = false
        isSelectable = true
        isRichText = true
        importsGraphics = false
        drawsBackground = false
        isAutomaticLinkDetectionEnabled = false
        isVerticallyResizable = false
        isHorizontallyResizable = false
        textContainerInset = RichTextReader.inset
        translatesAutoresizingMaskIntoConstraints = false
        setContentHuggingPriority(.required, for: .vertical)
        delegate = self
        // Read as a static text whose value is the text, as a label of the page is.
        setAccessibilityRole(.staticText)
        setAccessibilityIdentifier(identifier)
    }

    override init(frame: NSRect, textContainer: NSTextContainer?) {
        tables = TableHost(identifier: "")
        super.init(frame: frame, textContainer: textContainer)
        tables.text = self
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// Shows `blocks`, where they changed: each run of a link the core counts as one, the runs one
    /// after another of a block that link to the same address, is a link of its place.
    func show(_ blocks: [RichBlock]) {
        guard blocks != self.blocks, let storage = textStorage else { return }
        self.blocks = blocks
        let shown = RichText.attributed(blocks)
        var place: UInt32 = 0
        func number(_ text: NSMutableAttributedString, in range: NSRange) {
            text.enumerateAttribute(.richLink, in: range) { value, range, _ in
                guard value != nil else { return }
                text.addAttribute(.link, value: NSNumber(value: place), range: range)
                place += 1
            }
        }
        var at = 0
        for (table, location) in TableHost.tables(of: shown) {
            number(shown, in: NSRange(location: at, length: location - at))
            for cell in table.grid.cells.joined() {
                guard let text = cell.textStorage else { continue }
                number(text, in: NSRange(location: 0, length: text.length))
            }
            at = location + 1
        }
        number(shown, in: NSRange(location: at, length: shown.length - at))
        storage.setAttributedString(shown)
        invalidateIntrinsicContentSize()
        tables.place()
        relink()
    }

    /// Each chip offered as `offers` says of its kind, in the text and its cells: one withheld is
    /// drawn dimmed and does nothing. A chip is withheld until it is offered.
    func offer(_ offers: (gd_ReferenceKind) -> (can: Bool, why: String?)) {
        var changed = false
        for view in [self] + cells() {
            guard let storage = view.textStorage, ReferenceChip.offer(storage, offers) else { continue }
            changed = true
            view.needsDisplay = true
        }
        if changed { relink() }
    }

    /// The links and chips of the text and its cells to accessibility, made again.
    private func relink() {
        links = LinkElement.of(self)
        for cell in cells() { cell.links = LinkElement.of(cell) }
    }

    /// The text views of the tables' cells, each table's in rows.
    private func cells() -> [TableCellView] {
        tables.tables().flatMap { $0.attachment.grid.cells.joined() }
    }

    func textView(_: NSTextView, clickedOnLink link: Any, at _: Int) -> Bool {
        if let place = (link as? NSNumber)?.uint32Value { clicked(place) }
        if let chip = link as? ReferenceChip, chip.offered { referred(chip.run) }
        return true
    }

    override func mouseDown(with event: NSEvent) {
        pressingChip(event) { super.mouseDown(with: event) }
    }

    // ---- the keyboard through the links and chips ----

    func textView(_: NSTextView, doCommandBy selector: Selector) -> Bool {
        command(selector)
    }

    /// Tab and ⇧Tab of the text or of a cell to the next and the previous link or chip, and on out
    /// of the text past the last and the first; Return follows the one selected.
    private func command(_ selector: Selector) -> Bool {
        let stops = stops()
        let focused = window?.firstResponder as? NSTextView
        let current = stops.firstIndex { $0.view === focused && $0.range == focused?.selectedRange() }
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            guard let current else { return false }
            let (view, range) = stops[current]
            guard let target = view.textStorage?.attribute(.link, at: range.location, effectiveRange: nil)
            else { return false }
            view.clicked(onLink: target, at: range.location)
            return true
        case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertBacktab(_:)):
            let forward = selector == #selector(NSResponder.insertTab(_:))
            let place = focused.map { order(of: $0, $0.selectedRange()) } ?? []
            let next = if let current {
                forward ? current + 1 : current - 1
            } else if forward {
                stops.firstIndex { place.lexicographicallyPrecedes(order(of: $0.view, $0.range)) } ?? stops.count
            } else {
                stops.lastIndex { order(of: $0.view, $0.range).lexicographicallyPrecedes(place) } ?? -1
            }
            guard next >= 0, next < stops.count else {
                if forward { window?.selectKeyView(following: self) } else { window?.selectKeyView(preceding: self) }
                return true
            }
            let stop = stops[next]
            window?.makeFirstResponder(stop.view)
            stop.view.setSelectedRange(stop.range)
            stop.view.scrollRangeToVisible(stop.range)
            return true
        default:
            return false
        }
    }

    /// The links and the chips offered, each with its text view and its range, in the order of the
    /// text, a table's cells in theirs.
    private func stops() -> [(view: NSTextView, range: NSRange)] {
        var out: [(view: NSTextView, range: NSRange)] = []
        let views: [NSTextView] = [self] + cells()
        for view in views {
            guard let storage = view.textStorage else { continue }
            storage.enumerateAttribute(.link, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
                if value != nil { out.append((view, range)) }
            }
        }
        return out.sorted { order(of: $0.view, $0.range).lexicographicallyPrecedes(order(of: $1.view, $1.range)) }
    }

    /// Where `range` of `view`, this text or a cell of it, is in the order of the text: the place of
    /// the character, a cell's table's, then the cell's row, its column and its place in the cell.
    private func order(of view: NSTextView, _ range: NSRange) -> [Int] {
        guard let cell = view as? TableCellView, let grid = cell.grid else { return [range.location, -1, -1, -1] }
        let at = tables.tables().first { $0.attachment.grid === grid }?.at ?? 0
        return [at, cell.row, cell.column, range.location]
    }

    override var intrinsicContentSize: NSSize {
        guard let container = textContainer, let manager = layoutManager else { return super.intrinsicContentSize }
        manager.ensureLayout(for: container)
        return NSSize(width: NSView.noIntrinsicMetric,
                      height: ceil(manager.usedRect(for: container).height) + 2 * textContainerInset.height)
    }

    override func layout() {
        super.layout()
        tables.place()
        guard bounds.width != width else { return }
        width = bounds.width
        invalidateIntrinsicContentSize()
    }

    // ---- the selection through a table, and its copy ----

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        tables.selectionChanged()
    }

    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] {
        [.rtf, .string]
    }

    /// The text selected, each table it holds as its rows of cells separated by tabs.
    override func writeSelection(to board: NSPasteboard, types _: [NSPasteboard.PasteboardType]) -> Bool {
        guard let storage = textStorage else { return false }
        let selected = NSMutableAttributedString()
        for (place, range) in selectedRanges.map(\.rangeValue).enumerated() {
            if place > 0 { selected.append(NSAttributedString(string: "\n")) }
            selected.append(storage.attributedSubstring(from: range))
        }
        return TableGrid.write(TableLooks.copied(selected), to: board)
    }

    // ---- accessibility ----

    /// The text's own, each link and chip, and each table.
    override func accessibilityChildren() -> [Any]? {
        (super.accessibilityChildren() ?? []).filter { !($0 is TableScroll) } + links + tables.grids
    }

    /// The text, each chip its words.
    override func accessibilityValue() -> String? {
        textStorage.map(ReferenceChip.spoken)
    }
}
