// The lines of a file of the area Files: one text view of them, a line to a row, which selects
// across lines and copies what it selects as a text view does, with the platform's find bar; beside
// it the gutter of the commits that last changed them and of their numbers, the ruler of its scroll
// view, which stays as the text scrolls sideways.

import AppKit

/// The lines of the file shown: their text in a text view, and their gutter in its ruler.
@MainActor
final class FileLinesView {
    let scroll = DiffScrollView()
    let text: FileTextView
    let gutter: FileGutter
    /// How wide the widest line laid out is.
    private var widest: CGFloat = 0

    init() {
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        layout.delegate = RowLayout.shared
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: CGFloat.greatestFiniteMagnitude,
                                                     height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = false
        container.heightTracksTextView = false
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        text = FileTextView(container: container)
        scroll.automaticallyAdjustsContentInsets = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.backgroundColor = .textBackgroundColor
        scroll.documentView = text
        gutter = FileGutter(scroll)
        scroll.verticalRulerView = gutter
        scroll.hasVerticalRuler = true
        scroll.rulersVisible = true
        scroll.findBarPosition = .aboveContent
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.gutter.place() }
        }
        scroll.tiled = { [weak self] in self?.fit() }
        text.widened = { [weak self] in self?.laidOut() }
    }

    /// Shows `lines`, nothing of them selected; where only their gutter changed, as the commits of
    /// the lines are read after them, what is selected stays.
    func show(_ lines: [FilesScreen.FileLine]) {
        let joined = NSMutableAttributedString()
        let newline = NSAttributedString(string: "\n", attributes: DiffLines.attributes)
        for (index, line) in lines.enumerated() {
            if index > 0 { joined.append(newline) }
            joined.append(line.text)
        }
        gutter.lines = lines
        if let storage = text.textStorage, storage.isEqual(to: joined) {
            gutter.place()
            return
        }
        text.textStorage?.setAttributedString(joined)
        text.setSelectedRange(NSRange(location: 0, length: 0))
        widest = 0
        fit()
        gutter.place()
    }

    /// Scrolls to the first line and the leading edge of the text, which the gutter over the clip
    /// view puts left of the origin.
    func top() {
        let clip = scroll.contentView
        let far = NSPoint(x: -1e7, y: -1e7)
        clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: far, size: clip.bounds.size)).origin)
        scroll.reflectScrolledClipView(clip)
        gutter.place()
    }

    /// Makes the text as tall as its lines and as wide as the widest laid out, at least as large as
    /// its scroll view shows. The text view sizes nothing itself, which would lay out all of it.
    private func fit() {
        let inset = 2 * text.textContainerInset.width
        let shown = scroll.contentSize
        let size = NSSize(width: max(shown.width, (widest + inset).rounded(.up)),
                          height: max(shown.height, CGFloat(gutter.lines.count) * DiffLines.rowHeight))
        if text.frame.size != size { text.setFrameSize(size) }
        gutter.place()
    }

    /// The text was laid out further: it widens to the widest line laid out.
    private func laidOut() {
        guard let layoutManager = text.layoutManager, let container = text.textContainer else { return }
        let width = layoutManager.usedRect(for: container).width
        guard width > widest else { return }
        widest = width
        fit()
    }
}

/// The text of a file's lines, which can be selected and not edited: Copy copies what is selected,
/// Select All selects every line, and Edit › Find finds in its find bar, as any text view does.
final class FileTextView: NSTextView, RowText {
    /// More of the text was laid out.
    var widened: (() -> Void)?

    init(container: NSTextContainer) {
        super.init(frame: .zero, textContainer: container)
        isEditable = false
        isSelectable = true
        isRichText = false
        importsGraphics = false
        allowsUndo = false
        usesRuler = false
        // The platform's find bar, in its scroll view over the text, which finds as a person types; a
        // text that is not editable offers no Replace.
        usesFindBar = true
        isIncrementalSearchingEnabled = true
        drawsBackground = true
        backgroundColor = .textBackgroundColor
        textContainerInset = NSSize(width: DiffLines.pad, height: 0)
        isHorizontallyResizable = false
        isVerticallyResizable = false
        typingAttributes = DiffLines.attributes
        autoresizingMask = []
        setAccessibilityIdentifier("files.lines")
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    func laidOut() {
        widened?()
    }

    /// The text selected is dragged nowhere: it is copied.
    override func dragSelection(with _: NSEvent, offset _: NSSize, slideBack _: Bool) -> Bool {
        false
    }
}

/// The gutter of a file's lines, the ruler of their scroll view: for each line shown, the commit
/// that last changed it (`BlameCell`) and its number (`NumberCell`), views placed beside its row as
/// the text scrolls, made for the rows in sight alone.
final class FileGutter: NSRulerView {
    /// The lines whose gutter it shows.
    var lines: [FilesScreen.FileLine] = []
    /// Shows the commit of a line's gutter clicked.
    var picked: (String) -> Void = { _ in }
    private var blames: [BlameCell] = []
    private var numbers: [NumberCell] = []
    static let numberWidth: CGFloat = 44

    init(_ scroll: NSScrollView) {
        super.init(scrollView: scroll, orientation: .verticalRuler)
        reservedThicknessForMarkers = 0
        reservedThicknessForAccessoryView = 0
        ruleThickness = BlameCell.width + FileGutter.numberWidth
        clipsToBounds = true
    }

    @available(*, unavailable)
    required init(coder _: NSCoder) {
        fatalError("not used")
    }

    override var isFlipped: Bool {
        true
    }

    override var requiredThickness: CGFloat {
        ruleThickness
    }

    override func draw(_ rect: NSRect) {
        let shown = rect.intersection(bounds)
        guard !shown.isEmpty else { return }
        NSColor.textBackgroundColor.setFill()
        shown.fill()
    }

    override func drawHashMarksAndLabels(in _: NSRect) {}

    /// The arrow over the gutter, whose clicks are no text's.
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .arrow)
    }

    /// Places a cell of the commit and of the number beside each line in sight, and hides the rest.
    func place() {
        guard let text = scrollView?.documentView as? NSTextView else { return }
        let row = DiffLines.rowHeight
        let shown = text.visibleRect
        let first = max(0, Int((shown.minY / row).rounded(.down)))
        let last = min(lines.count, Int((shown.maxY / row).rounded(.up)))
        let count = max(0, last - first)
        while blames.count < count {
            let blame = BlameCell()
            let number = NumberCell()
            addSubview(blame)
            addSubview(number)
            blames.append(blame)
            numbers.append(number)
        }
        for slot in 0 ..< blames.count {
            let index = first + slot
            let hidden = slot >= count
            blames[slot].isHidden = hidden
            numbers[slot].isHidden = hidden
            guard !hidden else { continue }
            let line = lines[index]
            let top = convert(NSPoint(x: 0, y: CGFloat(index) * row), from: text).y
            blames[slot].frame = NSRect(x: 0, y: top, width: BlameCell.width, height: row)
            numbers[slot].frame = NSRect(x: BlameCell.width, y: top, width: FileGutter.numberWidth, height: row)
            blames[slot].show(line.blame, line: line.number, picked: picked)
            numbers[slot].show(line.number)
        }
    }
}
