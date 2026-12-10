// An issue's text as it is read: a document of the core drawn as the rich text editor draws it, in
// a text view that is selected and not edited (docs/ux/macos-conventions.md, "A text read as it was
// written"; docs/adr/0303-an-issues-text-is-a-document-read-from-markdown.md).

import AppKit
import CGitDesk

/// A document drawn with the editor's attributed text (`RichText.attributed`) and its layout
/// manager, which draws the markers of a list, a task's checkbox, a quote's bars and a code
/// block's fill: as tall as its text at the width it is given, its text where the editor's stands.
/// The text can be selected and copied; a task's checkbox is drawn and not clicked. Its links are
/// drawn as AppKit draws a link, and a click on one calls `clicked` with the link's place among the
/// links of the text, in their order, as the core counts them (`IssueLinkChoice`).
@MainActor
final class RichTextReader: NSTextView, NSTextViewDelegate {
    /// Where the text stands in the view: as in the editor's box, beside; over and under, the room
    /// a code block's fill takes past its text.
    static let inset = NSSize(width: RichTextEditor.inset.width, height: 4)

    var clicked: (UInt32) -> Void = { _ in }
    private var blocks: [RichBlock]?
    private var width: CGFloat = 0

    init(identifier: String) {
        let storage = NSTextStorage()
        let layout = RichLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)
        super.init(frame: NSRect(x: 0, y: 0, width: 300, height: 20), textContainer: container)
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
        super.init(frame: frame, textContainer: textContainer)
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
        shown.enumerateAttribute(.richLink, in: NSRange(location: 0, length: shown.length)) { value, range, _ in
            guard value != nil else { return }
            shown.addAttribute(.link, value: NSNumber(value: place), range: range)
            place += 1
        }
        storage.setAttributedString(shown)
        invalidateIntrinsicContentSize()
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
        guard bounds.width != width else { return }
        width = bounds.width
        invalidateIntrinsicContentSize()
    }
}
