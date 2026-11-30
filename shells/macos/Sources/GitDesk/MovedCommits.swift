// What the history draws of commits moved by the keyboard: the line where they would go, and
// their rows lifted under it.

import AppKit

/// The line a drop between two rows shows, as the table draws it during a drag, which it draws at
/// no other time: where commits moved by the keyboard would go. It takes no click.
final class PlaceLine: NSView {
    /// How far the line keeps from each side of the table: the inset of its rows.
    private static let inset: CGFloat = 10

    /// The line over the gap at `gap` of a table of `bounds`, as the table frames its own: across
    /// the rows, two points thick, the gap in its middle.
    static func frame(over gap: CGFloat, in bounds: NSRect) -> NSRect {
        NSRect(x: bounds.minX + inset, y: gap - 1, width: max(bounds.width - 2 * inset, 0), height: 2)
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityIdentifier("reorder.place")
        wantsLayer = true
        layer?.zPosition = 10
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// A bar of square ends in the color of a selection that has the focus, which follows the
    /// accent color, as the table's.
    override func draw(_: NSRect) {
        NSColor.selectedContentBackgroundColor.setFill()
        bounds.fill()
    }

    override func hitTest(_: NSPoint) -> NSView? {
        nil
    }
}

/// The commits moved by the keyboard, carried at the place they would go as rows lifted from the
/// list: on a backing of the list's color with the corners, the inset and the height of a row's
/// selection and a soft shadow, the dragging image of each row's cell, which draws it as a row not
/// selected, one row under another, and with several rows the system's badge with their count. It
/// hangs just under the line, which it leaves in sight, lies over the whole list, whose bounds
/// clip it, and takes no click.
final class CarriedRows: NSView {
    /// How far under the gap the rows hang: the line's lower half and room under it that the
    /// shadow, which reaches up less than it, leaves clear.
    static let drop: CGFloat = 4
    /// How far the shadow reaches under the rows.
    static let shadow: CGFloat = 8
    /// The rows on their backing, and the badge; the first row at its origin.
    private let content = Flipped()
    private let backing = Backing()
    private let badge = CountBadge()
    /// The images of the rows' cells.
    private var rows: [NSView] = []
    /// Called when the appearance changes, which the images of the rows were made in.
    var changedAppearance: () -> Void = {}

    /// It shows no row.
    var isEmpty: Bool {
        rows.isEmpty
    }

    override var isFlipped: Bool {
        true
    }

    init() {
        super.init(frame: .zero)
        setAccessibilityIdentifier("reorder.carried")
        wantsLayer = true
        layer?.masksToBounds = true
        content.wantsLayer = true
        // Nothing of the rows, their shadow neither, is drawn over their top edge: the line over
        // them stays as the table draws its own.
        content.layer?.masksToBounds = true
        addSubview(content)
        content.addSubview(backing)
        content.addSubview(badge)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// Shows the rows, each the frame of its cell from the first row's origin and the image
    /// components the cell gives a drag, on a backing of as many rows of the size of `row`, and
    /// the badge where they are `count` commits, more than one.
    func show(_ cells: [(frame: NSRect, parts: [NSDraggingImageComponent])], row: NSRect, count: Int) {
        rows.forEach { $0.removeFromSuperview() }
        rows = cells.flatMap { cell in
            cell.parts.map { part in
                let image = NSImageView(frame: part.frame.offsetBy(dx: cell.frame.minX, dy: cell.frame.minY))
                image.image = part.contents as? NSImage
                image.imageScaling = .scaleAxesIndependently
                return image
            }
        }
        for image in rows {
            content.addSubview(image, positioned: .below, relativeTo: badge)
        }
        // The rows' selection: inset from the sides of the row, as tall as the rows.
        let inset = PlaceLine.frame(over: 0, in: row)
        backing.frame = NSRect(x: inset.minX, y: 0, width: inset.width, height: row.height * CGFloat(cells.count))
        backing.isHidden = cells.isEmpty
        // On the corner of the first row's initials, as a count sits on an icon.
        badge.show(count)
        badge.isHidden = count < 2 || cells.isEmpty
        let initials = cells.first?.frame.minX ?? 0
        badge.setFrameOrigin(NSPoint(x: initials + 28 - badge.frame.width / 2, y: 10 - badge.frame.height / 2))
        let height = backing.frame.maxY + CarriedRows.shadow
        content.frame = NSRect(origin: content.frame.origin, size: NSSize(width: row.width, height: height))
    }

    /// Puts the first row's origin at `origin`.
    func place(_ origin: NSPoint) {
        content.setFrameOrigin(origin)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        changedAppearance()
    }

    override func hitTest(_: NSPoint) -> NSView? {
        nil
    }

    private final class Flipped: NSView {
        override var isFlipped: Bool {
            true
        }
    }

    /// The lifted rows' ground: the list's color, which follows light, dark and increased contrast,
    /// rounded as a row's selection, edged by a separator, with a soft shadow under it.
    private final class Backing: NSView {
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            let lift = NSShadow()
            lift.shadowColor = NSColor.shadowColor.withAlphaComponent(0.3)
            // Cast down and soft, under and beside the rows.
            lift.shadowBlurRadius = 4
            lift.shadowOffset = NSSize(width: 0, height: -3)
            shadow = lift
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder) {
            fatalError("not used")
        }

        override var wantsUpdateLayer: Bool {
            true
        }

        override func updateLayer() {
            layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
            layer?.borderColor = NSColor.separatorColor.cgColor
            layer?.borderWidth = 1
            layer?.cornerRadius = 7
        }
    }
}

/// The badge a drag of several items shows: their count, white on a red circle.
private final class CountBadge: NSView {
    private var count = ""

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 20, height: 20))
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    func show(_ count: Int) {
        self.count = count.formatted()
        let width = max(20, words.size().width + 12)
        setFrameSize(NSSize(width: width, height: 20))
        needsDisplay = true
    }

    private var words: NSAttributedString {
        NSAttributedString(string: count, attributes: [
            .font: NSFont.systemFont(ofSize: 13, weight: .bold), .foregroundColor: NSColor.white,
        ])
    }

    override func draw(_: NSRect) {
        NSColor.systemRed.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: bounds.height / 2, yRadius: bounds.height / 2).fill()
        let size = words.size()
        words.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
    }
}
