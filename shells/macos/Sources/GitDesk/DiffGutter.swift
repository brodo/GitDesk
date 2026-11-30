// The gutter of a side of a diff, and the controls of a hunk's header in it.

import AppKit
import CGitDesk

/// The gutter of a side of a diff, the ruler of its scroll view: what its `lines` draw beside the
/// text, which stays as the text scrolls sideways, and the controls of the hunks' headers. It
/// hands what the mouse does in it to its `lines`.
final class DiffGutter: NSRulerView, NSViewToolTipOwner {
    weak var lines: DiffLines?
    let side: DiffSide
    private var controls: [ExpandButton] = []

    init(_ scroll: NSScrollView, side: DiffSide) {
        self.side = side
        super.init(scrollView: scroll, orientation: .verticalRuler)
        reservedThicknessForMarkers = 0
        reservedThicknessForAccessoryView = 0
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

    /// Makes the gutter `width` wide, and its scroll view lays it out again.
    func thickness(_ width: CGFloat) {
        guard ruleThickness != width else { return }
        ruleThickness = width
        scrollView?.tile()
    }

    override func draw(_ rect: NSRect) {
        let shown = rect.intersection(bounds)
        guard !shown.isEmpty else { return }
        NSColor.textBackgroundColor.setFill()
        shown.fill()
        drawHashMarksAndLabels(in: shown)
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        lines?.drawGutter(side, in: rect)
    }

    /// The arrow over the gutter, whose clicks are no text's.
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .arrow)
    }

    /// The control at `index`, made where there are fewer.
    func control(_ index: Int, target: AnyObject, action: Selector) -> ExpandButton {
        while controls.count <= index {
            let button = ExpandButton()
            button.target = target
            button.action = action
            addSubview(button)
            controls.append(button)
        }
        controls[index].isHidden = false
        return controls[index]
    }

    /// Hides the controls from `index` on.
    func hideControls(from index: Int) {
        for button in controls.dropFirst(index) { button.isHidden = true }
    }

    func view(_: NSView, stringForToolTip _: NSView.ToolTipTag, point: NSPoint,
              userData _: UnsafeMutableRawPointer?) -> String {
        lines?.markHelp(at: point, side) ?? ""
    }

    // ---- the mouse ----

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited,
                                                              .activeInKeyWindow, .inVisibleRect],
                                       owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        lines?.hovered(event.locationInWindow)
    }

    override func mouseExited(with _: NSEvent) {
        lines?.hovered(nil)
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            _ = menu(for: event)
            return
        }
        _ = lines?.pressed(event.locationInWindow)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let lines, lines.tracking else { return }
        lines.dragged(event.locationInWindow, with: event)
    }

    override func mouseUp(with event: NSEvent) {
        guard let lines, lines.tracking else { return }
        lines.released(event.locationInWindow)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        _ = lines?.asksMenu(event.locationInWindow)
        return nil
    }

    override func rightMouseDown(with event: NSEvent) {
        _ = menu(for: event)
    }
}

/// A control of a hunk's header or of the row after the last hunk (`HunkExpansion`): a borderless
/// button with a symbol, the hunk it grows and the way.
final class ExpandButton: NSButton {
    /// Grow the hunk up, grow the hunk above down, or show all the lines between the two.
    enum Kind {
        case up, down, all
    }

    private(set) var hunk: UInt32 = 0
    private(set) var direction = GD_Direction_up
    private var kind: Kind?

    init() {
        super.init(frame: .zero)
        isBordered = false
        imagePosition = .imageOnly
        contentTintColor = .secondaryLabelColor
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// Shows the control of `kind` on the header `row`, enabled where the event offers to expand:
    /// one that grows a hunk up names the row's hunk, one that grows a hunk down the hunk above.
    func show(_ kind: Kind, row: Line, enabled: Bool) {
        hunk = kind == .down ? row.above : row.hunk
        direction = kind == .down ? GD_Direction_down : GD_Direction_up
        isEnabled = enabled
        let (name, help, id) = switch kind {
        case .up: ("arrow.up.to.line", GD_TEXT_expand_up, "expand.up")
        case .down: ("arrow.down.to.line", GD_TEXT_expand_down, "expand.down")
        case .all: ("arrow.up.and.line.horizontal.and.arrow.down", GD_TEXT_expand_all, "expand.all")
        }
        setAccessibilityIdentifier("\(id):\(hunk)")
        guard kind != self.kind else { return }
        self.kind = kind
        image = NSImage(systemSymbolName: name, accessibilityDescription: help)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        toolTip = help
    }
}
