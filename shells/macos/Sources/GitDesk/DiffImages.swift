// The diff of an image, as the changes, the history and the stash show it: the old and the new
// version side by side, by a swipe, one over the other or by their difference, under the tabs
// that choose how, or the one version there is (docs/ux/macos-conventions.md, "An image compared").

import AppKit
import CGitDesk

/// The case `image` of a diff area, `ImageDiffView`: a segmented control of the ways to compare
/// over the images, a slider for a swipe and for one over the other, and the words of the core over
/// and under each image.
@MainActor
final class DiffImages: NSView {
    weak var core: Core?
    /// The ways to compare, in the order of their segments.
    private static let compares = [
        GD_ImageCompare_twoUp, GD_ImageCompare_swipe, GD_ImageCompare_onionSkin, GD_ImageCompare_difference,
    ]
    private let compare = NSSegmentedControl()
    private let slider = NSSlider(value: 0.5, minValue: 0, maxValue: 1, target: nil, action: nil)
    private let previous = ImageSide(identifier: "diff.image.previous")
    private let current = ImageSide(identifier: "diff.image.current")
    private let sides: NSStackView
    private let overlaid = OverlaidImages()
    private let sizeChange = label(size: NSFont.smallSystemFontSize)
    private let content: NSStackView
    private var shown: Shown?
    /// The images decoded, by the key of their bytes: those of the diff drawn.
    private var decoded: [UInt64: NSImage] = [:]

    init() {
        sides = row([previous, current], spacing: 16)
        sides.distribution = .fillEqually
        sides.alignment = .top
        content = column([compare, slider, sides, overlaid, sizeChange], spacing: 12, insets: 16)
        content.alignment = .centerX
        super.init(frame: .zero)
        compare.segmentCount = Self.compares.count
        for (segment, case_) in Self.compares.enumerated() {
            compare.setLabel(text(gd_ImageCompare_text(case_)), forSegment: segment)
        }
        compare.trackingMode = .selectOne
        compare.target = self
        compare.action = #selector(compareChosen)
        compare.setAccessibilityIdentifier("diff.image.compare")
        slider.target = self
        slider.action = #selector(slid)
        slider.isContinuous = true
        slider.setAccessibilityIdentifier("diff.image.slider")
        slider.widthAnchor.constraint(equalToConstant: 240).isActive = true
        sizeChange.alignment = .center
        sizeChange.setAccessibilityIdentifier("diff.image.sizeChange")
        overlaid.onSplit = { [weak self] split in
            self?.slider.doubleValue = split
        }
        content.pin(to: self)
        for part in [sides, overlaid] as [NSView] {
            part.widthAnchor.constraint(equalTo: content.widthAnchor, constant: -32).isActive = true
        }
        let fillOverlaid = overlaid.heightAnchor.constraint(equalTo: content.heightAnchor)
        fillOverlaid.priority = .defaultLow
        fillOverlaid.isActive = true
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// Shows `diff`, which `shown` holds: each version under its title, side by side with its
    /// caption, or the two over each other as `compare` says.
    func render(_ diff: gd_ImageDiffView, of shown: Shown) {
        self.shown = shown
        let old = optional(diff.has_previous, diff.previous)
        let new = optional(diff.has_current, diff.current)
        var kept: [UInt64: NSImage] = [:]
        let oldImage = old.map { image(of: $0.image, into: &kept) }
        let newImage = new.map { image(of: $0.image, into: &kept) }
        decoded = kept
        let way = optional(diff.has_compare, diff.compare)
        compare.isHidden = way == nil
        compare.isEnabled = shown.can(GD_ACTION_diff_image_compare)
        if let way, let segment = Self.compares.firstIndex(of: way) {
            compare.selectedSegment = segment
        }
        let together = way != nil && way != GD_ImageCompare_twoUp
        sides.isHidden = together
        overlaid.isHidden = !together
        slider.isHidden = way != GD_ImageCompare_swipe && way != GD_ImageCompare_onionSkin
        if let way {
            slider.setAccessibilityLabel(text(gd_ImageCompare_text(way)))
        }
        previous.isHidden = old == nil
        current.isHidden = new == nil
        if let old, let oldImage { previous.show(old, image: oldImage) }
        if let new, let newImage { current.show(new, image: newImage) }
        if together, let way, let oldImage, let newImage {
            overlaid.show(previous: oldImage, current: newImage, way: way, split: slider.doubleValue)
        }
        let change = optional(diff.has_sizeChange, diff.sizeChange).map { text($0) }
        sizeChange.isHidden = change == nil
        sizeChange.stringValue = change ?? ""
        sizeChange.textColor = switch diff.sizeChanged {
        case GD_SizeChange_grew: .systemGreen
        case GD_SizeChange_shrank: .systemRed
        default: .secondaryLabelColor
        }
    }

    /// The image `image` is, decoded once while a diff shows it, kept in `kept`.
    private func image(of image: gd_Image, into kept: inout [UInt64: NSImage]) -> NSImage {
        if let known = decoded[image.key] ?? kept[image.key] {
            kept[image.key] = known
            return known
        }
        let made = Data(base64Encoded: text(image.base64)).flatMap { NSImage(data: $0) } ?? NSImage()
        kept[image.key] = made
        return made
    }

    @objc private func compareChosen() {
        let segment = compare.selectedSegment
        guard segment >= 0, segment < Self.compares.count, shown?.can(GD_ACTION_diff_image_compare) == true else {
            return
        }
        core?.send(gd_ImageCompareChoice(compare: Self.compares[segment]), gd_send_diff_image_compare)
    }

    @objc private func slid() {
        overlaid.split = slider.doubleValue
    }
}

/// A version of an image: its title over it, the image as large as it fits and no larger, and its
/// caption under it where the core gives one.
@MainActor
final class ImageSide: NSStackView {
    private let title = label(size: NSFont.smallSystemFontSize, bold: true)
    private let picture = NSImageView()
    private let caption = label(size: NSFont.smallSystemFontSize)

    init(identifier: String) {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .centerX
        spacing = 6
        for view in [title, picture, caption] as [NSView] {
            addArrangedSubview(view)
        }
        title.setAccessibilityIdentifier(identifier + ".title")
        caption.textColor = .secondaryLabelColor
        caption.alignment = .center
        caption.setAccessibilityIdentifier(identifier + ".caption")
        picture.imageScaling = .scaleProportionallyDown
        picture.imageFrameStyle = .none
        picture.setAccessibilityIdentifier(identifier)
        picture.setContentCompressionResistancePriority(.init(1), for: .vertical)
        picture.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        // As high as its image, which it scales down where the room is less, its caption right
        // under it.
        picture.setContentHuggingPriority(.defaultHigh, for: .vertical)
        picture.widthAnchor.constraint(equalTo: widthAnchor).isActive = true
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// Shows `side`, whose image is `image`.
    func show(_ side: gd_ImageSide, image: NSImage) {
        title.stringValue = text(side.title)
        picture.image = image
        picture.setAccessibilityLabel(text(side.title))
        let words = optional(side.has_caption, side.caption).map { text($0) }
        caption.isHidden = words == nil
        caption.stringValue = words ?? ""
    }
}

/// The two versions of an image one over the other, each as large as it fits and no larger, from
/// the top left of the room both take: by a swipe, the old one left of the split and the new one
/// right of it; one over the other, the new one as opaque as the slider says; or their difference.
@MainActor
final class OverlaidImages: NSView {
    private var previous: NSImage?
    private var current: NSImage?
    private var way = GD_ImageCompare_swipe
    /// The slider's place, from 0 to 1: where a swipe splits the two, how opaque the new image is.
    var split = 0.5 {
        didSet { needsDisplay = true }
    }

    /// Called with the place a click or a drag on a swipe splits the two at.
    var onSplit: ((Double) -> Void)?

    override var isFlipped: Bool {
        true
    }

    init() {
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityIdentifier("diff.image.overlaid")
        setContentCompressionResistancePriority(.init(1), for: .vertical)
        setContentCompressionResistancePriority(.init(1), for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// Shows `previous` and `current` compared as `way` says, split at `split`.
    func show(previous: NSImage, current: NSImage, way: gd_ImageCompare, split: Double) {
        self.previous = previous
        self.current = current
        self.way = way
        self.split = split
        setAccessibilityLabel(text(gd_ImageCompare_text(way)))
        needsDisplay = true
    }

    /// The size of `image` scaled down to fit `room`, keeping its shape; one that fits is not scaled.
    private static func fitted(_ image: NSSize, in room: NSSize) -> NSSize {
        guard image.width > 0, image.height > 0 else { return .zero }
        let scale = min(1, room.width / image.width, room.height / image.height)
        return NSSize(width: image.width * scale, height: image.height * scale)
    }

    /// The room both images take, centered: as wide as the wider of them fitted, as high as the
    /// higher.
    private var room: NSRect {
        guard let previous, let current else { return .zero }
        let old = Self.fitted(previous.size, in: bounds.size)
        let new = Self.fitted(current.size, in: bounds.size)
        let size = NSSize(width: max(old.width, new.width), height: max(old.height, new.height))
        return NSRect(x: (bounds.width - size.width) / 2, y: 0, width: size.width, height: size.height)
    }

    override func draw(_: NSRect) {
        guard let previous, let current else { return }
        let room = room
        let old = NSRect(origin: room.origin, size: Self.fitted(previous.size, in: room.size))
        let new = NSRect(origin: room.origin, size: Self.fitted(current.size, in: room.size))
        switch way {
        case GD_ImageCompare_swipe:
            let at = room.minX + room.width * split
            NSGraphicsContext.saveGraphicsState()
            NSRect(x: room.minX, y: room.minY, width: at - room.minX, height: room.height).clip()
            Self.draw(previous, in: old)
            NSGraphicsContext.restoreGraphicsState()
            NSGraphicsContext.saveGraphicsState()
            NSRect(x: at, y: room.minY, width: room.maxX - at, height: room.height).clip()
            Self.draw(current, in: new)
            NSGraphicsContext.restoreGraphicsState()
            NSColor.separatorColor.setFill()
            NSRect(x: at - 0.5, y: room.minY, width: 1, height: room.height).fill()
        case GD_ImageCompare_onionSkin:
            Self.draw(previous, in: old)
            Self.draw(current, in: new, fraction: split)
        default:
            Self.draw(previous, in: old)
            Self.draw(current, in: new, operation: .difference)
        }
    }

    private static func draw(_ image: NSImage, in rect: NSRect, operation: NSCompositingOperation = .sourceOver,
                             fraction: Double = 1) {
        image.draw(in: rect, from: .zero, operation: operation, fraction: fraction, respectFlipped: true, hints: nil)
    }

    override func mouseDown(with event: NSEvent) {
        moveSplit(to: event)
    }

    override func mouseDragged(with event: NSEvent) {
        moveSplit(to: event)
    }

    /// Moves the split of a swipe to where `event` is over the images.
    private func moveSplit(to event: NSEvent) {
        let room = room
        guard way == GD_ImageCompare_swipe, room.width > 0 else { return }
        let x = convert(event.locationInWindow, from: nil).x
        split = min(1, max(0, (x - room.minX) / room.width))
        onSplit?(split)
    }
}
