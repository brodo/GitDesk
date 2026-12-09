// A side of a diff: its text view in a scroll view that holds its find bar, laid out a row to a
// line.

import AppKit
import CGitDesk

/// A side of the diff: its text view in a scroll view, with its gutter as the scroll view's ruler.
@MainActor
final class DiffSideView {
    let side: DiffSide
    let scroll = DiffScrollView()
    let text: DiffTextView
    let gutter: DiffGutter
    /// How tall its lines are, and how wide the widest line laid out.
    var height: CGFloat = 0
    var widest: CGFloat = 0

    init(_ side: DiffSide) {
        self.side = side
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
        text = DiffTextView(side, container: container)
        scroll.automaticallyAdjustsContentInsets = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true
        scroll.backgroundColor = .textBackgroundColor
        scroll.documentView = text
        gutter = DiffGutter(scroll, side: side)
        scroll.verticalRulerView = gutter
        scroll.hasVerticalRuler = true
        scroll.rulersVisible = true
        scroll.findBarPosition = .aboveContent
    }
}

/// The scroll view of a side of a diff, or of the lines of a file of the area Files, which holds
/// the find bar of its text over the text and the gutter, and says when the bar shows, hides or
/// changes its height. The bar hides as a
/// person closes it, by Done or Escape: the focus goes back to the text, which the window would
/// give to the next view in its key view loop.
final class DiffScrollView: NSScrollView {
    var findBarChanged: (() -> Void)?
    /// It laid out its parts again, as its size changed.
    var tiled: (() -> Void)?

    override func tile() {
        super.tile()
        tiled?()
    }

    override var isFindBarVisible: Bool {
        willSet {
            guard !newValue, isFindBarVisible, !isHidden, let window else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, let text = documentView, !isHidden else { return }
                window.makeFirstResponder(text)
            }
        }
        didSet { findBarChanged?() }
    }

    override func findBarViewDidChangeHeight() {
        super.findBarViewDidChangeHeight()
        findBarChanged?()
    }

    /// How tall its find bar is where it shows, else 0.
    var findBarHeight: CGFloat {
        isFindBarVisible && !isHidden ? findBarView?.frame.height ?? 0 : 0
    }
}

/// Lays out a line of a diff's text as tall as a row, its baseline where the gutter's numbers have
/// theirs.
@MainActor
final class RowLayout: NSObject, @MainActor NSLayoutManagerDelegate {
    static let shared = RowLayout()

    func layoutManager(_: NSLayoutManager, shouldSetLineFragmentRect lineFragmentRect: UnsafeMutablePointer<NSRect>,
                       lineFragmentUsedRect: UnsafeMutablePointer<NSRect>,
                       baselineOffset: UnsafeMutablePointer<CGFloat>,
                       in _: NSTextContainer, forGlyphRange _: NSRange) -> Bool {
        lineFragmentRect.pointee.size.height = DiffLines.rowHeight
        lineFragmentUsedRect.pointee.size.height = DiffLines.rowHeight
        baselineOffset.pointee = DiffLines.baseline
        return true
    }

    /// More of a text is laid out, as it scrolls into view or while the app is idle: its view
    /// widens to the widest line, once this layout is done.
    func layoutManager(_ layoutManager: NSLayoutManager, didCompleteLayoutFor _: NSTextContainer?, atEnd _: Bool) {
        guard let text = layoutManager.firstTextView as? RowText else { return }
        DispatchQueue.main.async { [weak text] in
            text?.laidOut()
        }
    }
}

/// A text laid out a row to a line (`RowLayout`), which widens to the widest line laid out.
@MainActor
protocol RowText: NSTextView {
    func laidOut()
}

/// The text of a side of a diff, which can be selected and not edited. It sends what it selects to
/// its `lines`, and shows what they say the core holds; it hands Copy, Select All and its menu to
/// them, and draws under its text what they draw.
final class DiffTextView: NSTextView, RowText {
    weak var lines: DiffLines?
    let side: DiffSide
    /// While the core's selection is shown, or the text is replaced: what is selected then is not
    /// sent.
    var applying = false
    /// While the mouse makes a selection.
    private(set) var tracking = false

    init(_ side: DiffSide, container: NSTextContainer) {
        self.side = side
        super.init(frame: .zero, textContainer: container)
        isEditable = false
        isSelectable = true
        isRichText = false
        importsGraphics = false
        allowsUndo = false
        usesRuler = false
        // The platform's find bar, in its scroll view over its text, which finds as a person types;
        // a text that is not editable offers no Replace.
        usesFindBar = true
        isIncrementalSearchingEnabled = true
        drawsBackground = true
        backgroundColor = .textBackgroundColor
        // The sign of a changed line stands before its text, and as much space after the text.
        textContainerInset = NSSize(width: DiffLines.pad + DiffLines.sign, height: 0)
        // Its lines set its size (`DiffLines.fit`): sizing itself would lay all of them out.
        isHorizontallyResizable = false
        isVerticallyResizable = false
        typingAttributes = DiffLines.attributes
        autoresizingMask = []
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    func laidOut() {
        lines?.laidOut(self)
    }

    /// What is selected is sent once the selecting ends: a drag of the mouse sends where it let go,
    /// not each step.
    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        guard !applying, !stillSelecting, let range = ranges.first?.rangeValue else { return }
        lines?.textViewSelected(side, range)
    }

    /// A press selects text as a text view does, but on the row after the last hunk; it gives the
    /// side the focus.
    override func mouseDown(with event: NSEvent) {
        guard let lines else { return super.mouseDown(with: event) }
        if event.modifierFlags.contains(.control) {
            _ = menu(for: event)
            return
        }
        guard lines.selectsText(at: convert(event.locationInWindow, from: nil), side) else {
            window?.makeFirstResponder(self)
            return
        }
        tracking = true
        super.mouseDown(with: event)
        tracking = false
        lines.tracked()
    }

    /// The I-beam over the text that shows, not under the gutter that stands over the clip view's
    /// leading edge.
    override func resetCursorRects() {
        guard let scroll = enclosingScrollView, let gutter = scroll.verticalRulerView else {
            return super.resetCursorRects()
        }
        var shown = visibleRect
        let start = scroll.contentView.bounds.minX + gutter.ruleThickness
        if shown.minX < start {
            shown.size.width -= start - shown.minX
            shown.origin.x = start
        }
        if shown.width > 0 { addCursorRect(shown, cursor: .iBeam) }
    }

    /// The text selected is dragged nowhere: it is copied as the core words it.
    override func dragSelection(with _: NSEvent, offset _: NSSize, slideBack _: Bool) -> Bool {
        false
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        _ = lines?.asksTextMenu(convert(event.locationInWindow, from: nil), side)
        return nil
    }

    override func rightMouseDown(with event: NSEvent) {
        _ = menu(for: event)
    }

    // ---- Edit › Copy and Select All, while the side has the focus ----

    override func copy(_: Any?) {
        lines?.copyText()
    }

    override func selectAll(_: Any?) {
        lines?.selectAllText(side)
    }

    /// Copy and Select All while the event offers them; Find is the text view's own, its find
    /// bar's.
    private func validates(_ action: Selector?) -> Bool? {
        switch action {
        case #selector(copy(_:)): lines?.can(GD_ACTION_diff_copy) == true
        case #selector(selectAll(_:)): lines?.can(GD_ACTION_diff_text_selectAll) == true
        default: nil
        }
    }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        validates(item.action) ?? super.validateUserInterfaceItem(item)
    }

    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        validates(item.action) ?? super.validateMenuItem(item)
    }

    // ---- drawing ----

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        // A rect outside the text, as the find bar's indicator asks for, intersects it in nothing.
        let shown = rect.intersection(bounds)
        guard !shown.isEmpty else { return }
        lines?.drawLines(side, in: shown, of: self)
    }

    /// Where the character at the UTF-16 offset `location` starts.
    func characterX(_ location: Int) -> CGFloat {
        guard let layoutManager, let textContainer else { return textContainerOrigin.x }
        let glyph = layoutManager.glyphIndexForCharacter(at: location)
        return textContainerOrigin.x + layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1),
                                                                  in: textContainer).minX
    }

    /// Where the text of the line that starts at the UTF-16 offset `start` and is `length` long
    /// ends.
    func lineEnd(_ start: Int, length: Int) -> CGFloat {
        guard length > 0, let layoutManager, let textContainer else { return textContainerOrigin.x }
        let glyphs = layoutManager.glyphRange(forCharacterRange: NSRange(location: start, length: length),
                                              actualCharacterRange: nil)
        return textContainerOrigin.x + layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer).maxX
    }
}
