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
/// table's cells in theirs, as the core counts them (`IssueLinkChoice`).
@MainActor
final class RichTextReader: NSTextView, NSTextViewDelegate {
    /// Where the text stands in the view: as in the editor's box, beside; over and under, the room
    /// a code block's fill takes past its text.
    static let inset = NSSize(width: RichTextEditor.inset.width, height: 4)

    var clicked: (UInt32) -> Void = { _ in } {
        didSet { tables.clicked = clicked }
    }

    private var blocks: [RichBlock]?
    private var width: CGFloat = 0
    private let tables: TableHost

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
        layout.delegate = tables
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
        let shown = RichText.attributed(blocks, tables: true)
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
    }

    func textView(_: NSTextView, clickedOnLink link: Any, at _: Int) -> Bool {
        if let place = (link as? NSNumber)?.uint32Value { clicked(place) }
        return true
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

    /// The text's own, and each table.
    override func accessibilityChildren() -> [Any]? {
        (super.accessibilityChildren() ?? []).filter { !($0 is TableScroll) } + tables.grids
    }
}
