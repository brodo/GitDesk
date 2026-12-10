// A reference of an issue's text as read or of a commit's message, to an issue, a person, a file or
// a commit, drawn as a chip (docs/ux/macos-conventions.md, "A reference in a text"): one character
// of the text, an
// attachment whose cell draws the kind's symbol and the words on a rounded fill. A character keeps
// the chip whole: it is never broken across lines, is selected whole and can be cut in its middle,
// as a range of drawn text could not; the copy puts its words (`TableLooks.copied`), and
// accessibility reads it by its words (`LinkElement`). The `.link` attribute carries the chip while
// the view offers its action, so the text view gives it the pointing hand and its click, as it does
// a link's.

import AppKit
import CGitDesk

/// A reference of a text read, as one character of it.
final class ReferenceChip: NSTextAttachment {
    /// The run that refers: its words, its kind and what a click sends.
    let run: RichRun
    /// What the core says of what it refers to, where it says more than `run.refersTo`: an
    /// issue's title, a commit's summary (`gd_MessagePart.help`).
    let told: String?
    /// Whether the view offers the kind's action, and why it doesn't, where it says; withheld
    /// until the view says it offers it.
    private(set) var offered = false
    private(set) var why: String?
    /// Whether the mouse is down on it.
    var pressed = false

    @MainActor
    init(_ run: RichRun, told: String? = nil) {
        self.run = run
        self.told = told
        super.init(data: nil, ofType: nil)
        attachmentCell = Cell()
    }

    /// The chip of the words `words` referring as `reference` to `refersTo`, and it as one
    /// character with `attributes`, which give it the font of the text where it stands.
    @MainActor
    static func made(_ words: String, _ reference: gd_ReferenceKind, _ refersTo: String, told: String?,
                     attributes: [NSAttributedString.Key: Any]) -> (chip: ReferenceChip, text: NSAttributedString) {
        let chip = ReferenceChip(RichRun(text: words, reference: reference, refersTo: refersTo), told: told)
        let out = NSMutableAttributedString(attachment: chip)
        out.addAttributes(attributes, range: NSRange(location: 0, length: out.length))
        return (chip, out)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// The core's word for the kind.
    var kind: String {
        switch run.reference {
        case GD_ReferenceKind_issue: GD_TEXT_reference_issue
        case GD_ReferenceKind_person: GD_TEXT_reference_person
        case GD_ReferenceKind_path: GD_TEXT_reference_path
        default: GD_TEXT_reference_commit
        }
    }

    /// Its help: what the core says of what it refers to, else what it refers to whole, the issue,
    /// the person's address, the path, the sha; why the view withholds its action, where it does
    /// and says.
    var help: String {
        let said = told ?? run.refersTo
        return offered ? said : why ?? said
    }

    /// The symbol of the kind, as the window draws it elsewhere: the sidebar's Issues; the list
    /// that completes a person and a file; for a commit, a dot on a line, as the history's graph
    /// draws one.
    @MainActor
    func symbol(size: CGFloat, bold: Bool) -> NSImage? {
        if run.reference == GD_ReferenceKind_issue {
            let image = SidebarIcon.issues.image(.medium)
            image?.size = NSSize(width: size, height: size)
            return image
        }
        let name = switch run.reference {
        case GD_ReferenceKind_person: "person"
        case GD_ReferenceKind_path: "doc"
        default: "circle.and.line.horizontal"
        }
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: bold ? .semibold : .regular))
    }

    /// The chips of `text`, each with its range.
    static func chips(of text: NSAttributedString) -> [(chip: ReferenceChip, range: NSRange)] {
        var out: [(ReferenceChip, NSRange)] = []
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            if let chip = value as? ReferenceChip { out.append((chip, range)) }
        }
        return out
    }

    /// Each chip of `storage` offered as `offers` says of its kind: one offered carries itself as
    /// its link, and each has its help. Returns whether a chip changed.
    @MainActor
    @discardableResult
    static func offer(_ storage: NSTextStorage, _ offers: (gd_ReferenceKind) -> (can: Bool, why: String?)) -> Bool {
        var changed = false
        for (chip, range) in chips(of: storage) {
            (chip.offered, chip.why) = offers(chip.run.reference)
            let linked = storage.attribute(.link, at: range.location, effectiveRange: nil) != nil
            let help = storage.attribute(.toolTip, at: range.location, effectiveRange: nil) as? String
            guard linked != chip.offered || help != chip.help else { continue }
            if chip.offered { storage.addAttribute(.link, value: chip, range: range) } else {
                storage.removeAttribute(.link, range: range)
            }
            storage.addAttribute(.toolTip, value: chip.help, range: range)
            changed = true
        }
        return changed
    }

    /// The text of `storage` as it is read: each chip its words.
    static func spoken(_ storage: NSAttributedString) -> String {
        let out = NSMutableString(string: storage.string)
        for (chip, range) in chips(of: storage).reversed() { out.replaceCharacters(in: range, with: chip.run.text) }
        return out as String
    }

    /// The chip's look: its kind's symbol and its words in the font of the text where it stands,
    /// on a rounded fill of the link color's tint, as tall as the font's ascender and descender on
    /// the baseline, so its line is no taller; past `widest`, its words cut in their middle.
    final class Cell: NSTextAttachmentCell {
        nonisolated static let widest: CGFloat = 240
        nonisolated static let margin: CGFloat = 1
        nonisolated static let lead: CGFloat = 4
        nonisolated static let trail: CGFloat = 5
        nonisolated static let gap: CGFloat = 3
        nonisolated static let radius: CGFloat = 4

        private var chip: ReferenceChip? {
            attachment as? ReferenceChip
        }

        /// The font of the text at `index` of `storage`, where it has one.
        private nonisolated static func font(_ storage: NSTextStorage?, _ index: Int) -> NSFont? {
            guard let storage, index < storage.length else { return nil }
            return storage.attribute(.font, at: index, effectiveRange: nil) as? NSFont
        }

        /// The font of the chip's run in a paragraph, where the text gives none: as a string is
        /// measured with no layout manager, the width of a table's column.
        private var runFont: NSFont {
            guard let chip else { return .systemFont(ofSize: RichText.bodySize) }
            return RichText.font(.paragraph(), bold: chip.run.bold, italic: chip.run.italic, code: chip.run.code)
        }

        /// The width of the chip and of its words at `font`, those cut to fit `most`, and its symbol.
        private func measure(_ font: NSFont, most: CGFloat) -> (width: CGFloat, words: CGFloat, symbol: NSImage?) {
            // A heading's bold, and a commit's summary's semibold.
            let traits = font.fontDescriptor.object(forKey: .traits) as? [NSFontDescriptor.TraitKey: Any]
            let weight = traits?[.weight] as? CGFloat ?? 0
            let bold = font.fontDescriptor.symbolicTraits.contains(.bold) || weight >= NSFont.Weight.semibold.rawValue
            let symbol = chip?.symbol(size: (font.pointSize * 0.8).rounded(), bold: bold)
            let symbolWidth = symbol.map { $0.size.width + Self.gap } ?? 0
            let words = ceil(NSAttributedString(string: chip?.run.text ?? "", attributes: [.font: font]).size().width)
            let room = most - 2 * Self.margin - Self.lead - Self.trail - symbolWidth
            let cut = max(min(words, room), 0)
            return (ceil(2 * Self.margin + Self.lead + symbolWidth + cut + Self.trail), cut, symbol)
        }

        override func cellFrame(for container: NSTextContainer, proposedLineFragment line: NSRect,
                                glyphPosition _: NSPoint, characterIndex index: Int) -> NSRect {
            nonisolated(unsafe) let found = Self.font(container.layoutManager?.textStorage, index)
            let most = min(Self.widest, max(line.width - 2 * container.lineFragmentPadding, 40))
            // TextKit 1 lays out on the main thread, as the text view it serves.
            return MainActor.assumeIsolated {
                let font = found ?? runFont
                return NSRect(x: 0, y: font.descender, width: measure(font, most: most).width,
                              height: ceil(font.ascender - font.descender))
            }
        }

        override func draw(withFrame frame: NSRect, in _: NSView?, characterIndex index: Int,
                           layoutManager manager: NSLayoutManager) {
            nonisolated(unsafe) let found = Self.font(manager.textStorage, index)
            MainActor.assumeIsolated {
                guard let chip else { return }
                let font = found ?? runFont
                let shape = frame.insetBy(dx: Self.margin, dy: 0)
                let tint: NSColor = chip.offered ? .linkColor : .secondaryLabelColor
                let fill: NSColor = chip.offered ? NSColor.linkColor.withAlphaComponent(chip.pressed ? 0.32 : 0.16)
                    : .quaternarySystemFill
                let path = NSBezierPath(roundedRect: shape, xRadius: Self.radius, yRadius: Self.radius)
                fill.setFill()
                path.fill()
                let contrast: [NSAppearance.Name] = [.accessibilityHighContrastAqua,
                                                     .accessibilityHighContrastDarkAqua]
                let appearance = NSAppearance.currentDrawing()
                if let best = appearance.bestMatch(from: contrast + [.aqua, .darkAqua]), contrast.contains(best) {
                    tint.setStroke()
                    let outline = NSBezierPath(roundedRect: shape.insetBy(dx: 0.5, dy: 0.5), xRadius: Self.radius,
                                               yRadius: Self.radius)
                    outline.lineWidth = 1
                    outline.stroke()
                }
                let (_, words, symbol) = measure(font, most: frame.width + 1)
                var x = shape.minX + Self.lead
                if let symbol {
                    let size = symbol.size
                    let place = NSRect(x: x, y: (shape.midY - size.height / 2).rounded(), width: size.width,
                                       height: size.height)
                    NSImage(size: size, flipped: false) { rect in
                        symbol.draw(in: rect)
                        tint.set()
                        rect.fill(using: .sourceAtop)
                        return true
                    }.draw(in: place, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true,
                           hints: nil)
                    x += size.width + Self.gap
                }
                let cut = NSMutableParagraphStyle()
                cut.lineBreakMode = .byTruncatingMiddle
                let text = NSAttributedString(string: chip.run.text,
                                              attributes: [.font: font, .foregroundColor: tint, .paragraphStyle: cut])
                // The words' baseline on the line's: the frame's top is the font's ascender over it.
                text.draw(with: NSRect(x: x, y: shape.minY, width: words + 1, height: shape.height),
                          options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            }
        }

        /// Its size in a paragraph, as a string measured with no text container takes it.
        override func cellSize() -> NSSize {
            MainActor.assumeIsolated {
                let font = runFont
                return NSSize(width: measure(font, most: Self.widest).width,
                              height: ceil(font.ascender - font.descender))
            }
        }

        override func cellBaselineOffset() -> NSPoint {
            MainActor.assumeIsolated { NSPoint(x: 0, y: runFont.descender) }
        }

        override func draw(withFrame _: NSRect, in _: NSView?) {}

        override func wantsToTrackMouse() -> Bool {
            false
        }

        /// The text's link elements say what the chip is (`LinkElement`).
        override func isAccessibilityElement() -> Bool {
            false
        }
    }
}

/// A link or a chip of a text to accessibility: a link within the text, its frame where its
/// characters are laid out, pressed as it is clicked.
final class LinkElement: NSAccessibilityElement {
    private weak var text: NSTextView?
    let range: NSRange
    /// What the text view's link attribute holds, which a press follows.
    private let target: Any?

    /// A link of `text` at `range` following `target`: `label` is the words of a link, the kind of
    /// a chip, whose words are its `value`, so VoiceOver says "Issue, #40, link".
    @MainActor
    init(_ text: NSTextView, range: NSRange, target: Any?, label: String, value: String?, enabled: Bool) {
        self.text = text
        self.range = range
        self.target = target
        super.init()
        setAccessibilityRole(.link)
        setAccessibilityLabel(label)
        if let value { setAccessibilityValue(value) }
        setAccessibilityEnabled(enabled)
        setAccessibilityParent(text)
    }

    /// The links and the chips of `text`, in its order: a link by its words, a chip by its kind
    /// and its words, one withheld disabled.
    @MainActor
    static func of(_ text: NSTextView) -> [LinkElement] {
        guard let storage = text.textStorage else { return [] }
        var out = ReferenceChip.chips(of: storage).map { chip, range in
            LinkElement(text, range: range, target: chip.offered ? chip : nil, label: chip.kind, value: chip.run.text,
                        enabled: chip.offered)
        }
        storage.enumerateAttribute(.link, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard let value, !(value is ReferenceChip) else { return }
            out.append(LinkElement(text, range: range, target: value,
                                   label: storage.attributedSubstring(from: range).string, value: nil, enabled: true))
        }
        return out.sorted { $0.range.location < $1.range.location }
    }

    /// Where the characters are laid out now, on the screen.
    override func accessibilityFrame() -> NSRect {
        let (text, range) = (text, range)
        // Accessibility asks on the main thread, as the text view it is of.
        return MainActor.assumeIsolated {
            guard let text, let manager = text.layoutManager, let container = text.textContainer,
                  let window = text.window else { return .zero }
            let glyphs = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            var box = manager.boundingRect(forGlyphRange: glyphs, in: container)
            box.origin.x += text.textContainerOrigin.x
            box.origin.y += text.textContainerOrigin.y
            return window.convertToScreen(text.convert(box, to: nil))
        }
    }

    override func accessibilityPerformPress() -> Bool {
        guard isAccessibilityEnabled() else { return false }
        let (text, at) = (text, range.location)
        nonisolated(unsafe) let target = target
        return MainActor.assumeIsolated {
            guard let text, let target else { return false }
            text.clicked(onLink: target, at: at)
            return true
        }
    }
}

extension NSTextView {
    /// The chip under `event`'s point, with its range.
    func chip(under event: NSEvent) -> (chip: ReferenceChip, range: NSRange)? {
        guard let manager = layoutManager, let container = textContainer, let storage = textStorage else { return nil }
        let at = convert(event.locationInWindow, from: nil)
        let point = NSPoint(x: at.x - textContainerOrigin.x, y: at.y - textContainerOrigin.y)
        var fraction: CGFloat = 0
        let glyph = manager.glyphIndex(for: point, in: container, fractionOfDistanceThroughGlyph: &fraction)
        guard glyph < manager.numberOfGlyphs,
              manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container).contains(point)
        else { return nil }
        let index = manager.characterIndexForGlyph(at: glyph)
        guard index < storage.length, let chip = storage.attribute(.attachment, at: index, effectiveRange: nil)
            as? ReferenceChip else { return nil }
        return (chip, NSRange(location: index, length: 1))
    }

    /// A link or a chip offered of a text, a place Tab stops at: its text view and its range.
    typealias LinkStop = (view: NSTextView, range: NSRange)

    /// The links and the chips offered of `views`, in the order `order` gives them.
    static func linkStops(of views: [NSTextView], order: (NSTextView, NSRange) -> [Int]) -> [LinkStop] {
        var out: [LinkStop] = []
        for view in views {
            guard let storage = view.textStorage else { continue }
            storage.enumerateAttribute(.link, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
                if value != nil { out.append((view, range)) }
            }
        }
        return out.sorted { order($0.view, $0.range).lexicographicallyPrecedes(order($1.view, $1.range)) }
    }

    /// Takes `selector` of the keyboard through `stops`, the links and chips of this text, those of
    /// the text views it holds too, in `order`: Tab and ⇧Tab select the next and the previous of
    /// them, and move the focus on out of this text past the last and the first; Return follows
    /// the one selected. Says whether it took it.
    func followLinks(_ selector: Selector, _ stops: [LinkStop], order: (NSTextView, NSRange) -> [Int]) -> Bool {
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
            let place = focused.map { order($0, $0.selectedRange()) } ?? []
            let next = if let current {
                forward ? current + 1 : current - 1
            } else if forward {
                stops.firstIndex { place.lexicographicallyPrecedes(order($0.view, $0.range)) } ?? stops.count
            } else {
                stops.lastIndex { order($0.view, $0.range).lexicographicallyPrecedes(place) } ?? -1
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

    /// Runs `down`, the text view's own handling of the mouse down `event`, with the chip under it
    /// drawn pressed while it is offered.
    func pressingChip(_ event: NSEvent, _ down: () -> Void) {
        guard let (chip, range) = chip(under: event), chip.offered else { return down() }
        chip.pressed = true
        layoutManager?.invalidateDisplay(forCharacterRange: range)
        displayIfNeeded()
        down()
        chip.pressed = false
        layoutManager?.invalidateDisplay(forCharacterRange: range)
    }
}
