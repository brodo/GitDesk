// The text of a diff, a side or two, with what it draws under the lines and in the gutters, and
// what it sends of the selection and of the gestures in a gutter.

import AppKit
import CGitDesk

/// The text of a diff, each side a text view of its own (docs/adr/0255-part-of-a-line-of-a-diff-
/// is-selected-each-side-a-text-view.md): the unified layout one, the old side, and the split
/// layout one per side, the old on the left and the new on the right, which scroll up and down
/// together. A side's text has a line for each row of the diff: of the unified layout a line or a
/// hunk's header; of the split layout a pair of the core's, of which a side shows its line, the
/// hunk's header, or an empty line where it has none; and last the row after the last hunk,
/// `end`, an empty line. Every line is as tall as a row, so a row is at the same height on both
/// sides. TextKit lays the text out as it scrolls into view; what is not text is drawn under it,
/// line by line: the tint of a line's kind, the sign before a changed line and the mark of a
/// missing line break, and in each side's gutter, the scroll view's ruler, its line numbers, its
/// check column and the controls of a hunk's header. A line's text is coloured by the parts its
/// language colours, each the colour of its scope (`DiffSyntax`); the part of a line that differs
/// is the text's colour over a stronger tint. The layout Words is one side, as the unified layout,
/// whose rows are those of `diffWords`: a changed line once, without its sign and its tint, its
/// removed words struck through over the stronger red and its added words over the stronger green,
/// in the text's colour (docs/ux/macos-conventions.md, "A diff by words").
///
/// The rows are read whole where the event's `rowsKey` differs from that of the rows shown, and
/// not at all where it is the same: the event carries the first, and `gd_slice` the others. The
/// shell keeps of them a copy of their text and of what it draws and sends of each (`Line`), and
/// lets the range go. A side's text is laid out anew only where its lines changed.
///
/// The selection is the core's: a selection of a text view is sent as `diff.text.select`, its
/// UTF-16 offsets as places of the unified rows, a row and a byte of its text, of the side it is
/// on in the split layout, or of the rows of `diffWords` in the layout Words; the text view shows
/// the selection the rows say they hold, `selected`, and tints it itself as the platform does.
/// Edit › Copy and Select All, ⌘C and ⌘A, send `diff.copy` and `diff.text.selectAll` of the side
/// that has the focus, and a right click on the text `diff.text.contextMenu`, each while the
/// event offers it. Edit › Find is the platform's
/// find bar of the side that has the focus, over that side alone, which selects the match it
/// marked as it closes, as the mouse selects; in the split layout the other side's text starts
/// as far down, so the rows stay level.
///
/// Where the diff is `selectable`, the gutter of a line that `toggles` takes the gestures of the
/// next commit's lines, each while the event offers its action: a click on a line or a drag over
/// rows sends `diff.line.toggleInclude` with the rows, a click on a hunk's header
/// `diff.hunk.toggleInclude`, and a right click `diff.gutter.contextMenu`. Each line names its
/// own row of the unified rows, so a click in a side's gutter of a pair names that side's line,
/// and a drag the rows from where it starts to the line of the side the pointer is over; a row of
/// the layout Words names the rows of its change (`lines`). The
/// lines under the pointer or the drag are highlighted. Over the diff of a commit's file, a right
/// click in the gutter of a line sends `commitDiff.gutter.contextMenu` with the commit and its
/// row, while the event offers it.
final class DiffLines: NSView {
    weak var core: Core?
    private let old = DiffSideView(.old)
    private let new = DiffSideView(.new)

    /// How tall a row is, the text's font, the numbers' and where the baseline of a row is.
    static let rowHeight: CGFloat = 20
    static let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    private static let numberFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    static let baseline = ((rowHeight - ceil(font.ascender - font.descender + font.leading)) / 2).rounded()
        + font.ascender
    /// The width of a column of line numbers, the space before a line's sign and the width of the
    /// sign with the space after it.
    private static let number: CGFloat = 48
    static let pad: CGFloat = 12
    static let sign = ("+ " as NSString).size(withAttributes: [.font: font]).width
    /// The width of the check column of a selectable diff.
    private static let check: CGFloat = 18
    private static let addedLine = NSColor.systemGreen.withAlphaComponent(0.12)
    private static let addedGutter = NSColor.systemGreen.withAlphaComponent(0.22)
    private static let addedPart = NSColor.systemGreen.withAlphaComponent(0.3)
    private static let removedLine = NSColor.systemRed.withAlphaComponent(0.12)
    private static let removedGutter = NSColor.systemRed.withAlphaComponent(0.22)
    private static let removedPart = NSColor.systemRed.withAlphaComponent(0.3)
    private static let excludedGutter = NSColor.systemGray.withAlphaComponent(0.16)
    private static let hunkFill = NSColor.systemBlue.withAlphaComponent(0.08)
    private static let highlightFill = NSColor.controlAccentColor.withAlphaComponent(0.18)
    private static let checkImage = DiffLines.image("checkmark")
    private static let someImage = DiffLines.image("minus")
    /// The attributes of a word a row of the layout Words marks removed, of a line break it marks
    /// removed, and of a word it marks added.
    private static let removedWord: [NSAttributedString.Key: Any] = [
        .backgroundColor: removedPart, .foregroundColor: NSColor.labelColor,
        .strikethroughStyle: NSUnderlineStyle.single.rawValue,
    ]
    private static let removedLineBreak: [NSAttributedString.Key: Any] = [
        .backgroundColor: removedPart, .foregroundColor: NSColor.labelColor,
    ]
    private static let addedWord: [NSAttributedString.Key: Any] = [
        .backgroundColor: addedPart, .foregroundColor: NSColor.labelColor,
    ]
    /// The attributes of the text: its font, its colour and a line as tall as a row.
    static let attributes: [NSAttributedString.Key: Any] = {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = rowHeight
        style.maximumLineHeight = rowHeight
        return [.font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: style]
    }()

    /// The event whose rows are shown, and what the rows past its first were read from.
    private var shown: Shown?
    private var read: ListRange?
    /// The line of the old side and of the new side in each row; in the unified layout the old
    /// side has the rows, and in the split layout a hunk's header is on both sides. Nil where a
    /// side has no line, or the row could not be read.
    private var oldLines: [Line?] = []
    private var newLines: [Line?] = []
    /// The rows of the core read for the event being rendered, until their lines are made.
    private var oldRows: [gd_DiffRow?] = []
    private var newRows: [gd_DiffRow?] = []
    /// What the rows shown were made of (`DiffView.rowsKey`), and their layout: an event that says
    /// the same has the same rows, which are not read again.
    private var rowsShown: (rows: UInt64, layout: gd_Layout)?
    /// Where each line of a side's text starts, as UTF-16 offsets, and after the last where the
    /// text would go on; and what the lines were made of, which says whether they changed.
    private var oldStarts: [Int] = [0]
    private var newStarts: [Int] = [0]
    private var oldMade = DiffText()
    private var newMade = DiffText()
    /// The row after the last hunk, which a side's text has after the rows, where lines are
    /// hidden below it.
    private var end: Line?
    private var lineCount: UInt32 = 0
    /// Whether the event offers to grow a hunk; each header says which controls it has.
    private var canExpand = false
    /// The layout shown: unified, split, or Words, whose rows are those of `diffWords`.
    private var shownLayout = GD_Layout_unified
    private var split: Bool {
        shownLayout == GD_Layout_split
    }
    /// Whether the rows show the check column of the next commit's lines.
    private var selectable = false
    /// The file of the diff: another file, or another layout, starts at the top and the left.
    private var path: String?
    /// The commit the diff is of, in the history.
    private var commit: String?
    /// The side of a row whose gutter is under the pointer, and the first and the last row of a
    /// drag in the gutter, as the unified rows number them: the rows each stands for (`Line.span`).
    private var hover: Place?
    private var drag: (start: ClosedRange<UInt32>, end: ClosedRange<UInt32>)?

    /// The rows of `diffLines` the drag in the gutter runs over, from those of the line it starts
    /// at to those of the line it reaches.
    private var dragRows: ClosedRange<UInt32>? {
        drag.map { min($0.start.lowerBound, $0.end.lowerBound) ... max($0.start.upperBound, $0.end.upperBound) }
    }

    /// The header of a hunk pressed in its gutter, whose click sends when the mouse goes up on it.
    private var pressedHunk: Int?
    /// The side of the text selected, clicked or whose menu opened last: the one that shows a
    /// selection of the core's that holds no line of a side's own, a hunk's header only.
    private var textSide: DiffSide = .old
    /// The selection sent last, or the core's last shown: one the same is not sent again.
    private var sent: Selection?
    /// While one side scrolls the other to the same height.
    private var syncing = false

    /// A side of the row at `index`.
    private struct Place: Equatable {
        let index: Int
        let side: DiffSide
    }

    /// A selection of the text as `diff.text.select` names it.
    private struct Selection: Equatable {
        let side: DiffSide?
        let start: (row: UInt32, offset: UInt32)
        let end: (row: UInt32, offset: UInt32)

        static func == (a: Selection, b: Selection) -> Bool {
            a.side == b.side && a.start == b.start && a.end == b.end
        }
    }

    init() {
        super.init(frame: .zero)
        setAccessibilityIdentifier("diff.lines")
        old.text.setAccessibilityIdentifier("diff.text")
        new.text.setAccessibilityIdentifier("diff.right")
        for side in [old, new] {
            side.text.lines = self
            side.gutter.lines = self
            addSubview(side.scroll)
            let clip = side.scroll.contentView
            clip.postsBoundsChangedNotifications = true
            clip.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(
                self, selector: #selector(scrolled(_:)), name: NSView.boundsDidChangeNotification, object: clip)
            NotificationCenter.default.addObserver(
                self, selector: #selector(resized), name: NSView.frameDidChangeNotification, object: clip)
            side.scroll.findBarChanged = { [weak self, weak side] in
                guard let self, let side else { return }
                placeFindBars(changed: side)
            }
        }
        new.scroll.isHidden = true
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    private static func image(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 9, weight: .bold)
                .applying(NSImage.SymbolConfiguration(paletteColors: [.white])))
    }

    /// The view of `side`; in the unified layout the old side's.
    private func view(_ side: DiffSide) -> DiffSideView {
        split && side == .new ? new : old
    }

    /// The sides shown.
    private var sides: [DiffSideView] {
        split ? [old, new] : [old]
    }

    /// How many rows the diff has, the row after the last hunk too.
    var rowCount: Int {
        oldLines.count + (end == nil ? 0 : 1)
    }

    /// Shows `diff`, which `shown` holds, of the file at `shownPath` of `commit`, if it is a commit's.
    func render(_ diff: gd_DiffView?, of shown: Shown, path shownPath: String?, commit: String?) {
        self.shown = shown
        self.commit = commit
        let layout = diff?.layout ?? GD_Layout_unified
        let selectable = diff?.selectable == 1
        let restart = shownPath != path || layout != shownLayout || selectable != self.selectable
        end = diff.flatMap { optional($0.has_end, $0.end) }.map { Line($0, at: 0, length: 0) }
        lineCount = diff?.lines.total ?? 0
        canExpand = shown.can(GD_ACTION_diff_expand)
        shownLayout = layout
        // Rows made of the same as those shown are the same: they are read again only where the
        // core says they may differ.
        let key = diff.map { (rows: $0.rowsKey, layout: layout) }
        let same = !restart && key != nil && key?.rows == rowsShown?.rows && key?.layout == rowsShown?.layout
        rowsShown = key
        guard !same else { return redraw() }
        readRows(diff)
        if restart {
            path = shownPath
            self.selectable = selectable
            hover = nil
            drag = nil
            pressedHunk = nil
            textSide = .old
            new.scroll.isHidden = !split
            for side in [old, new] {
                side.scroll.hasVerticalScroller = !split || side.side == .new
                side.gutter.thickness((selectable ? DiffLines.check : 0)
                    + (split ? DiffLines.number : 2 * DiffLines.number))
            }
            placeFindBars(changed: old)
            needsLayout = true
            layoutSubtreeIfNeeded()
        }
        oldLines = showText(of: old, oldRows, starts: &oldStarts, made: &oldMade)
        newLines = split ? showText(of: new, newRows, starts: &newStarts, made: &newMade) : []
        // What the text views and the gutters draw is the shell's own now: the range goes.
        oldRows = []
        newRows = []
        read = nil
        showSelection()
        if restart {
            for side in [old, new] {
                // The top and the leading edge of the text, which the gutter over the clip view puts
                // left of the origin.
                let clip = side.scroll.contentView
                let far = NSPoint(x: -1e7, y: -1e7)
                clip.scroll(to: clip.constrainBoundsRect(NSRect(origin: far, size: clip.bounds.size)).origin)
                side.scroll.reflectScrolledClipView(clip)
            }
        }
        redraw()
    }

    /// Reads the rows of `diff`: those of its event, or all of them at once where it carries only
    /// the first.
    private func readRows(_ diff: gd_DiffView?) {
        read = nil
        oldRows = []
        newRows = []
        guard let diff else { return }
        if split {
            var pairs = list(diff.pairs.items, diff.pairs.items_len)
            let total = Int(diff.pairs.total)
            if pairs.count < total, let range = core?.diffPairs(offset: 0, limit: total) {
                read = range
                pairs = list(gd_items_diffPairs(range.c), range.c.pointee.items_len)
            }
            // Rows not all read are read again at the next event.
            if pairs.count < total { rowsShown = nil }
            oldRows.reserveCapacity(pairs.count)
            newRows.reserveCapacity(pairs.count)
            for pair in pairs {
                let header = optional(pair.has_header, pair.header)
                oldRows.append(header ?? optional(pair.has_left, pair.left))
                newRows.append(header ?? optional(pair.has_right, pair.right))
            }
        } else {
            // The unified rows, or those of the layout Words.
            let words = shownLayout == GD_Layout_words
            let first = words ? diff.words : diff.lines
            var rows = list(first.items, first.items_len)
            let total = Int(first.total)
            if rows.count < total,
               let range = words ? core?.diffWords(offset: 0, limit: total) : core?.diffRows(offset: 0, limit: total) {
                read = range
                rows = list(words ? gd_items_diffWords(range.c) : gd_items_diffLines(range.c),
                            range.c.pointee.items_len)
            }
            if rows.count < total { rowsShown = nil }
            oldRows = rows.map { $0 }
        }
    }

    /// The lines of `side`'s text.
    private func lines(_ side: DiffSide) -> [Line?] {
        split && side == .new ? newLines : oldLines
    }

    private func starts(_ side: DiffSide) -> [Int] {
        split && side == .new ? newStarts : oldStarts
    }

    /// The line `side` shows in the row at `index`, nil past the rows and on a side without one;
    /// with `end`, the row after the last hunk too.
    private func line(_ index: Int, _ side: DiffSide, end withEnd: Bool = false) -> Line? {
        let shown = lines(side)
        if index >= 0, index < shown.count { return shown[index] }
        return withEnd && index == shown.count ? end : nil
    }

    // ---- the text ----

    /// Shows `rows` as the text of `side`, where they changed since the text was made: a line of
    /// each row's text, and an empty one after them for the row after the last hunk. The lines of
    /// the rows, as the shell keeps them.
    private func showText(of side: DiffSideView, _ rows: [gd_DiffRow?], starts: inout [Int],
                          made: inout DiffText) -> [Line?] {
        let lineCount = rows.count + (end == nil ? 0 : 1)
        side.height = CGFloat(lineCount) * DiffLines.rowHeight
        let (next, shownLines) = DiffText.read(rows, end: end != nil)
        let holds = next.sameText(made)
        made = next
        guard !holds else {
            fit(side)
            return shownLines
        }
        let texts = shownLines.map { $0.map(next.text) ?? "" } + (end == nil ? [] : [""])
        var at = 0
        var longest = 0
        starts = texts.map { line in
            let length = line.utf16.count
            longest = max(longest, length)
            defer { at += length + 1 }
            return at
        }
        starts.append(at)
        // As wide as the longest line in characters of the font to begin with; as wide as the widest
        // line once it is laid out.
        side.widest = CGFloat(longest) * DiffLines.sign / 2
        let styled = NSMutableAttributedString(string: texts.joined(separator: "\n"), attributes: DiffLines.attributes)
        for (index, shownLine) in shownLines.enumerated() {
            guard let shownLine else { continue }
            if shownLine.kind == GD_DiffRowKind_hunk {
                let length = starts[index + 1] - starts[index] - 1
                styled.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor,
                                    range: NSRange(location: starts[index], length: length))
            }
            for part in next.syntax(shownLine) {
                styled.addAttribute(.foregroundColor, value: DiffSyntax.color(part.scope),
                                    range: NSRange(location: starts[index] + part.units.lowerBound,
                                                   length: part.units.count))
            }
            if let part = shownLine.changed {
                let from = next.units(shownLine, upTo: part.start)
                let to = next.units(shownLine, upTo: part.end)
                let tint = shownLine.kind == GD_DiffRowKind_added ? DiffLines.addedPart : DiffLines.removedPart
                // The part that differs is the text's colour over its tint, as GitHub Desktop draws it.
                styled.addAttributes([.backgroundColor: tint, .foregroundColor: NSColor.labelColor],
                                     range: NSRange(location: starts[index] + from, length: to - from))
            }
            // A word removed is struck through over the red of a part that differs, one added over its
            // green, and a removed line break over the red unstruck, a strike hiding its glyph; each in
            // the text's colour, as the part that differs is.
            for word in next.words(shownLine) {
                let range = NSRange(location: starts[index] + word.units.lowerBound, length: word.units.count)
                let attributes = switch word.kind {
                case GD_WordKind_removed: DiffLines.removedWord
                case GD_WordKind_removedLineBreak: DiffLines.removedLineBreak
                default: DiffLines.addedWord
                }
                styled.addAttributes(attributes, range: range)
            }
        }
        side.text.applying = true
        side.text.textStorage?.setAttributedString(styled)
        side.text.applying = false
        fit(side)
        return shownLines
    }

    /// The text of `side`, as its lines are made of.
    private func made(_ side: DiffSide) -> DiffText {
        split && side == .new ? newMade : oldMade
    }

    /// Makes the text of `side` as tall as its lines and as wide as the widest laid out, at least
    /// as wide as its scroll view shows. The text view sizes nothing itself, which would lay out
    /// all of its text.
    private func fit(_ side: DiffSideView) {
        let inset = 2 * side.text.textContainerInset.width
        let size = NSSize(width: max(side.scroll.contentSize.width, (side.widest + inset).rounded(.up)),
                          height: side.height)
        if side.text.frame.size != size { side.text.setFrameSize(size) }
    }

    /// The text of `text` was laid out further: it widens to the widest line laid out.
    func laidOut(_ text: DiffTextView) {
        guard let shownSide = [old, new].first(where: { $0.text === text }), let layoutManager = text.layoutManager,
              let container = text.textContainer
        else { return }
        let width = layoutManager.usedRect(for: container).width
        guard width > shownSide.widest else { return }
        shownSide.widest = width
        fit(shownSide)
    }

    /// The index of the line of `side`'s text that holds the UTF-16 offset `location`.
    private func lineIndex(_ location: Int, _ side: DiffSide) -> Int {
        let shownStarts = starts(side)
        var (low, high) = (0, max(0, shownStarts.count - 2))
        while low < high {
            let middle = (low + high + 1) / 2
            if shownStarts[middle] <= location { low = middle } else { high = middle - 1 }
        }
        return low
    }

    /// The place of the unified rows at the UTF-16 offset `location` of `side`'s text: its line's
    /// row and the byte of its text there, past the end of its text at its end. On a line without
    /// a row, a side's gap or the row after the last hunk, the start of the next line that has
    /// one, or with `forward` false the end of the line before.
    private func place(_ location: Int, _ side: DiffSide, forward: Bool) -> (row: UInt32, offset: UInt32)? {
        let shownLines = lines(side)
        let shownStarts = starts(side)
        var index = lineIndex(location, side)
        var moved = false
        while index >= 0, index < shownLines.count {
            if let shownLine = shownLines[index] {
                if moved {
                    return (shownLine.row, forward ? 0 : shownLine.length)
                }
                let length = shownStarts[index + 1] - shownStarts[index] - 1
                let units = min(max(0, location - shownStarts[index]), length)
                return (shownLine.row, made(side).bytes(shownLine, upTo: units))
            }
            index += forward ? 1 : -1
            moved = true
        }
        return nil
    }

    /// The text view of `side` selected `range`: sends it as the text selected, of that side in
    /// the split layout, unless it is what the core holds or was sent last.
    func textViewSelected(_ side: DiffSide, _ range: NSRange) {
        guard shown?.can(GD_ACTION_diff_text_select) == true else { return }
        let first = place(range.location, side, forward: true)
        let last = place(range.location + range.length, side, forward: false)
        guard var start = first ?? last, var stop = last ?? first else { return }
        if start.row > stop.row || (start.row == stop.row && start.offset > stop.offset) {
            // Only rows without a line of this side are selected: nothing is.
            if first == nil { start = stop } else { stop = start }
        }
        textSide = side
        let selection = Selection(side: split ? side : nil, start: start, end: stop)
        guard selection != sent else { return }
        sent = selection
        core?.send(gd_DiffTextSelection(side: selection.side.map(DiffLines.cSide),
                                        start: gd_TextPlace(row: start.row, offset: start.offset),
                                        end: gd_TextPlace(row: stop.row, offset: stop.offset)),
                   gd_send_diff_text_select)
    }

    private static func cSide(_ side: DiffSide) -> gd_DiffSide {
        side == .old ? GD_DiffSide_old : GD_DiffSide_new
    }

    /// The core's selection as `side` shows it: the range of its text from where the first line
    /// it reaches says to where the last says, and whether it holds a line of the side's own,
    /// more than a hunk's header. Nil where it reaches no line of the side.
    private func selection(on side: DiffSide) -> (range: NSRange, selection: Selection, ofSide: Bool)? {
        let shownLines = lines(side)
        let shownStarts = starts(side)
        guard let first = shownLines.firstIndex(where: { $0?.selected != nil }),
              let last = shownLines.lastIndex(where: { $0?.selected != nil }),
              let from = shownLines[first], let to = shownLines[last],
              let fromPart = from.selected, let toPart = to.selected
        else { return nil }
        let text = made(side)
        let start = shownStarts[first] + text.units(from, upTo: fromPart.start)
        let stop = shownStarts[last] + text.units(to, upTo: toPart.end)
        let ofSide = shownLines[first ... last].contains { $0?.selected != nil && $0?.kind != GD_DiffRowKind_hunk }
        let selection = Selection(side: split ? side : nil, start: (from.row, fromPart.start),
                                  end: (to.row, toPart.end))
        return (NSRange(location: start, length: max(0, stop - start)), selection, ofSide)
    }

    /// Shows the core's selection in the text views: in the split layout on the side whose lines
    /// it holds, on both where it holds lines of both, and where it holds a hunk's header alone on
    /// the side selected last. A side that shows none keeps its insertion point. A text view
    /// whose selection a mouse is making shows the core's once the mouse goes up.
    private func showSelection() {
        let old = selection(on: .old)
        let new = split ? selection(on: .new) : nil
        var shows: [DiffSide: (range: NSRange, selection: Selection, ofSide: Bool)] = [:]
        if !split || old?.ofSide == true { shows[.old] = old }
        if new?.ofSide == true { shows[.new] = new }
        if shows.isEmpty, let held = textSide == .new ? new : old { shows[split ? textSide : .old] = held }
        sent = shows[textSide]?.selection ?? shows.values.first?.selection
        for side in sides where !side.text.tracking {
            let current = side.text.selectedRange()
            let next = shows[side.side]?.range ?? NSRange(location: current.location, length: 0)
            guard next != current else { continue }
            side.text.applying = true
            side.text.setSelectedRange(next)
            side.text.applying = false
        }
    }

    /// The mouse made a selection in the text of `side`: it shows the core's.
    func tracked() {
        showSelection()
    }

    /// Whether a press at `point` of the text of `side` selects text: on a row of the diff but
    /// the row after the last hunk, while the event offers it.
    func selectsText(at point: NSPoint, _ side: DiffSide) -> Bool {
        let index = Int(floor(point.y / DiffLines.rowHeight))
        return shown?.can(GD_ACTION_diff_text_select) == true && index >= 0 && index < lines(side).count
    }

    /// A right click at `point` of the text of `side`: whether it asks for the menu of the text,
    /// of that side, on a row of the diff but the row after the last hunk.
    func asksTextMenu(_ point: NSPoint, _ side: DiffSide) -> Bool {
        let index = Int(floor(point.y / DiffLines.rowHeight))
        guard shown?.can(GD_ACTION_diff_text_contextMenu) == true, index >= 0, index < lines(side).count else {
            return false
        }
        textSide = side
        core?.send(gd_DiffTextSide(side: split ? DiffLines.cSide(side) : nil), gd_send_diff_text_contextMenu)
        return true
    }

    /// Whether the event offers `action`.
    func can(_ action: gd_action_id) -> Bool {
        shown?.can(action) == true
    }

    /// Edit › Copy: the text selected.
    func copyText() {
        core?.send(gd_send_diff_copy)
    }

    /// Edit › Select All: every line of `side`.
    func selectAllText(_ side: DiffSide) {
        textSide = side
        core?.send(gd_DiffTextSide(side: split ? DiffLines.cSide(side) : nil), gd_send_diff_text_selectAll)
    }

    // ---- drawing ----

    /// Draws what is not text under the lines of `side` in `rect` of its text view: the tint of
    /// each line's kind across the side, the sign before a changed line and the mark of a missing
    /// line break after its text.
    func drawLines(_ side: DiffSide, in rect: NSRect, of text: DiffTextView) {
        let height = DiffLines.rowHeight
        let first = max(0, Int(floor(rect.minY / height)))
        let last = min(rowCount - 1, Int(ceil(rect.maxY / height)))
        guard first <= last else { return }
        for index in first ... last {
            guard let shownLine = line(index, side, end: true) else { continue }
            let top = CGFloat(index) * height
            let tint: NSColor? = switch shownLine.kind {
            case GD_DiffRowKind_hunk: DiffLines.hunkFill
            case GD_DiffRowKind_added: DiffLines.addedLine
            case GD_DiffRowKind_removed: DiffLines.removedLine
            default: nil
            }
            if let tint {
                tint.setFill()
                NSRect(x: rect.minX, y: top, width: rect.width, height: height).fill(using: .sourceOver)
            }
            let baseline = top + DiffLines.baseline
            let sign: (String, NSColor)? = switch shownLine.kind {
            case GD_DiffRowKind_added: ("+", .systemGreen)
            case GD_DiffRowKind_removed: ("-", .systemRed)
            default: nil
            }
            if let sign {
                DiffLines.draw(sign.0, at: NSPoint(x: DiffLines.pad, y: baseline), font: DiffLines.font, color: sign.1)
            }
            if shownLine.noNewline, index < lines(side).count {
                let x = text.lineEnd(starts(side)[index], length: starts(side)[index + 1] - starts(side)[index] - 1)
                DiffLines.draw("⏎̸", at: NSPoint(x: x + DiffLines.sign, y: baseline), font: DiffLines.font,
                               color: .secondaryLabelColor)
            }
        }
    }

    /// Draws `string` with its baseline at `point`.
    private static func draw(_ string: String, at point: NSPoint, font: NSFont, color: NSColor) {
        (string as NSString).draw(with: NSRect(origin: point, size: .zero), options: [],
                                  attributes: [.font: font, .foregroundColor: color])
    }

    /// The top of the row at `index` in `gutter`, which is level with its text.
    private func top(_ index: Int, in side: DiffSideView) -> CGFloat {
        side.gutter.convert(NSPoint(x: 0, y: CGFloat(index) * DiffLines.rowHeight), from: side.text).y
    }

    /// The rows the text of `side` shows in `rect` of its gutter.
    private func rows(in rect: NSRect, of side: DiffSideView) -> ClosedRange<Int>? {
        let offset = top(0, in: side)
        let first = max(0, Int(floor((rect.minY - offset) / DiffLines.rowHeight)))
        let last = min(rowCount - 1, Int(ceil((rect.maxY - offset) / DiffLines.rowHeight)))
        return first <= last ? first ... last : nil
    }

    /// Whether `shownLine` is of a change: a line added or removed, or a row of the layout Words
    /// that marks the words of a change.
    private static func changes(_ shownLine: Line) -> Bool {
        [GD_DiffRowKind_added, GD_DiffRowKind_removed, GD_DiffRowKind_changed].contains(shownLine.kind)
    }

    /// The tint of the gutter of `shownLine`: of its kind, none for a row of the layout Words that
    /// marks words, or grey where the next commit leaves it out.
    private static func gutterTint(_ shownLine: Line) -> NSColor? {
        if changes(shownLine) && shownLine.inclusion == GD_Inclusion_none {
            return excludedGutter
        }
        return switch shownLine.kind {
        case GD_DiffRowKind_added: addedGutter
        case GD_DiffRowKind_removed: removedGutter
        default: nil
        }
    }

    /// The line whose mark the check column of `side` shows in the row at `index`: where the diff
    /// is selectable, the row's line, of the split layout the old side's header but not the new's.
    private func marked(_ index: Int, _ side: DiffSide) -> Line? {
        guard selectable, let shownLine = line(index, side) else { return nil }
        return split && side == .new && shownLine.kind == GD_DiffRowKind_hunk ? nil : shownLine
    }

    /// Draws the gutter of `side` in `rect`: for each row its tint, the check column with the mark
    /// of what the next commit includes, a check on the accent colour for a line included and a
    /// hunk included whole, a dash for a hunk included in part, nothing for what is left out,
    /// faded where the line doesn't toggle; the highlight under the pointer or a drag, and the
    /// line numbers, the old and the new in the unified layout, those of the side in the split
    /// one, a shade darker on a changed line.
    func drawGutter(_ side: DiffSide, in rect: NSRect) {
        let shownSide = view(side)
        guard let rows = rows(in: rect, of: shownSide) else { return }
        let height = DiffLines.rowHeight
        let check = selectable ? DiffLines.check : 0
        let width = shownSide.gutter.ruleThickness
        for index in rows {
            guard let shownLine = line(index, side, end: true) else { continue }
            let top = top(index, in: shownSide)
            let mark = marked(index, side)
            let inclusion = mark?.inclusion
            if shownLine.kind == GD_DiffRowKind_hunk {
                DiffLines.hunkFill.setFill()
                let from = inclusion == nil ? 0 : check
                NSRect(x: from, y: top, width: width - from, height: height).fill(using: .sourceOver)
            } else if let tint = DiffLines.gutterTint(shownLine) {
                tint.setFill()
                NSRect(x: check, y: top, width: width - check, height: height).fill(using: .sourceOver)
            }
            if let inclusion, inclusion != GD_Inclusion_none {
                NSColor.controlAccentColor.withAlphaComponent(mark?.toggles == true ? 1 : 0.4).setFill()
                let column = NSRect(x: 0, y: top, width: check, height: height)
                column.fill()
                if let image = inclusion == GD_Inclusion_all ? DiffLines.checkImage : DiffLines.someImage {
                    let size = image.size
                    image.draw(in: NSRect(x: column.midX - size.width / 2, y: column.midY - size.height / 2,
                                          width: size.width, height: size.height),
                               from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                }
            }
            if highlighted(index, side), !(split && side == .new && shownLine.kind == GD_DiffRowKind_hunk) {
                DiffLines.highlightFill.setFill()
                NSRect(x: 0, y: top, width: width, height: height).fill(using: .sourceOver)
            }
            guard shownLine.kind != GD_DiffRowKind_hunk else { continue }
            let color: NSColor = DiffLines.changes(shownLine) ? .secondaryLabelColor : .tertiaryLabelColor
            let numbers: [(UInt32?, CGFloat)] = split
                ? [(side == .old ? shownLine.oldLine : shownLine.newLine, check)]
                : [(shownLine.oldLine, check), (shownLine.newLine, check + DiffLines.number)]
            for case let (value?, x) in numbers {
                let string = String(value)
                let size = (string as NSString).size(withAttributes: [.font: DiffLines.numberFont])
                let at = NSPoint(x: x + DiffLines.number - 8 - size.width, y: top + DiffLines.baseline)
                DiffLines.draw(string, at: at, font: DiffLines.numberFont, color: color)
            }
        }
    }

    /// Draws the text views and the gutters again, and places the controls of the rows shown.
    private func redraw() {
        for side in sides {
            side.text.needsDisplay = true
            side.gutter.needsDisplay = true
        }
        placeControls()
    }

    /// Places the controls of the hunks' headers on the rows shown, in the old side's gutter, and
    /// the help of each mark that toggles.
    private func placeControls() {
        var used = 0
        let check = selectable ? DiffLines.check : 0
        let middle = check + (split ? DiffLines.number : 2 * DiffLines.number) / 2
        for index in rows(in: old.gutter.bounds, of: old).map(Array.init) ?? [] {
            guard let shownLine = line(index, .old, end: true), shownLine.kind == GD_DiffRowKind_hunk else { continue }
            // As GitHub Desktop has them: the one that grows the hunk above down before the one that
            // grows this one up.
            let controls: [ExpandButton.Kind] = switch shownLine.expansion {
            case GD_HunkExpansion_up: [.up]
            case GD_HunkExpansion_down: [.down]
            case GD_HunkExpansion_both: [.down, .up]
            case GD_HunkExpansion_short: [.all]
            default: []
            }
            let start = middle - CGFloat(controls.count) * 11
            for (i, kind) in controls.enumerated() {
                let button = old.gutter.control(used, target: self, action: #selector(expandClicked(_:)))
                used += 1
                button.show(kind, row: shownLine, enabled: canExpand)
                button.frame = NSRect(x: start + CGFloat(i) * 22, y: top(index, in: old), width: 22,
                                      height: DiffLines.rowHeight)
            }
        }
        old.gutter.hideControls(from: used)
        for side in [old, new] {
            side.gutter.removeAllToolTips()
            guard side.side == .old || split, let shownRows = self.rows(in: side.gutter.bounds, of: side) else {
                continue
            }
            for index in shownRows where marked(index, side.side)?.toggles == true {
                side.gutter.addToolTip(NSRect(x: 0, y: top(index, in: side), width: check, height: DiffLines.rowHeight),
                                       owner: side.gutter, userData: nil)
            }
        }
    }

    @objc private func expandClicked(_ button: ExpandButton) {
        core?.send(gd_ExpandDiff(hunk: button.hunk, direction: button.direction), gd_send_diff_expand)
    }

    /// The help of the mark of `side` at `point` of its gutter: what it says and what a click does,
    /// the core's words of the case, for a line that toggles.
    func markHelp(at point: NSPoint, _ side: DiffSide) -> String {
        let index = Int(floor((point.y - top(0, in: view(side))) / DiffLines.rowHeight))
        return markHelp(row: index, side: side) ?? ""
    }

    // ---- scrolling ----

    override func layout() {
        super.layout()
        if split {
            let half = (bounds.width / 2).rounded(.down)
            old.scroll.frame = NSRect(x: 0, y: 0, width: half, height: bounds.height)
            new.scroll.frame = NSRect(x: half, y: 0, width: bounds.width - half, height: bounds.height)
        } else {
            old.scroll.frame = bounds
        }
    }

    /// A side's clip view scrolled: the other side scrolls to the same height, and the controls
    /// follow the rows.
    @objc private func scrolled(_ note: Notification) {
        guard let clip = note.object as? NSClipView else { return }
        if split, !syncing {
            level(with: clip === old.scroll.contentView ? old : new)
        }
        for side in sides { side.gutter.needsDisplay = true }
        placeControls()
    }

    /// Scrolls the other side of the split layout up or down so that its rows stand level with
    /// those of `side`, its text's top at the same height in the window.
    private func level(with side: DiffSideView) {
        let other = side === old ? new : old
        let otherClip = other.scroll.contentView
        let offset = other.text.convert(side.text.convert(NSPoint.zero, to: nil), from: nil).y
        guard abs(offset) >= 0.5 else { return }
        syncing = true
        otherClip.scroll(to: NSPoint(x: otherClip.bounds.origin.x, y: otherClip.bounds.origin.y - offset))
        other.scroll.reflectScrolledClipView(otherClip)
        syncing = false
    }

    /// A side's find bar showed, hid or changed its height: in the split layout the other side's
    /// text starts as far down, below as much space as the taller bar, so that the rows stay
    /// level; the rows stay where they were on the side whose bar changed.
    private func placeFindBars(changed side: DiffSideView) {
        let tallest = sides.map(\.scroll.findBarHeight).max() ?? 0
        for shownSide in [old, new] {
            let shown = sides.contains { $0 === shownSide }
            var insets = shownSide.scroll.contentInsets
            let top = shown ? tallest - shownSide.scroll.findBarHeight : 0
            guard insets.top != top else { continue }
            insets.top = top
            shownSide.scroll.contentInsets = insets
        }
        if split { level(with: side.scroll.isHidden ? old : side) }
        placeControls()
    }

    /// A side's clip view changed its size: its text is at least as wide, and the controls follow.
    @objc private func resized() {
        for side in [old, new] { fit(side) }
        placeControls()
    }

    // ---- the gutter ----

    /// Whether the gutter of `side` of the row at `index` is highlighted: its line under a drag,
    /// under the pointer, or of the hunk whose header is under the pointer.
    private func highlighted(_ index: Int, _ side: DiffSide) -> Bool {
        guard let shownLine = line(index, side) else { return false }
        if let dragRows { return dragRows.overlaps(shownLine.span) }
        guard let hover, let hovered = line(hover.index, hover.side) else { return false }
        if hovered.kind == GD_DiffRowKind_hunk { return shownLine.hunk == hovered.hunk }
        return shownLine.span == hovered.span
    }

    /// The action a click in the gutter of `shownLine` sends: the hunk's or the line's.
    private static func toggle(of shownLine: Line) -> gd_action_id {
        shownLine.kind == GD_DiffRowKind_hunk ? GD_ACTION_diff_hunk_toggleInclude : GD_ACTION_diff_line_toggleInclude
    }

    /// The commit the gutter's menu names, while the event offers that menu over a commit's diff.
    private var commitOfMenu: String? {
        shown?.can(GD_ACTION_commitDiff_gutter_contextMenu) == true ? commit : nil
    }

    /// The side at `point` of the window, the side whose scroll view it is over, and the row at
    /// its height, which may be past the rows.
    private func row(at point: NSPoint) -> Place {
        let side: DiffSide = split && convert(point, from: nil).x >= new.scroll.frame.minX ? .new : .old
        let y = view(side).text.convert(point, from: nil).y
        return Place(index: Int(floor(y / DiffLines.rowHeight)), side: side)
    }

    /// The side of the row whose gutter is at `point` of the window, where the diff is selectable
    /// or a commit's whose gutter has a menu.
    private func gutter(at point: NSPoint) -> Place? {
        guard selectable || commitOfMenu != nil else { return nil }
        let place = row(at: point)
        let gutter = view(place.side).gutter
        guard gutter.bounds.contains(gutter.convert(point, from: nil)), place.index >= 0,
              place.index < lines(place.side).count
        else { return nil }
        return place
    }

    /// The side whose gutter is at `point` of the window and its line, if the line toggles and the
    /// event offers `action`, or its toggle where `action` is nil.
    private func gutterLine(at point: NSPoint, offering action: gd_action_id? = nil) -> (Place, Line)? {
        guard let place = gutter(at: point), let shown, let shownLine = line(place.index, place.side),
              shownLine.toggles, shown.can(action ?? DiffLines.toggle(of: shownLine))
        else { return nil }
        return (place, shownLine)
    }

    /// Highlights the gutter under the pointer, at `point` of the window, or none where nil.
    func hovered(_ point: NSPoint?) {
        let next = point.flatMap { gutterLine(at: $0)?.0 }
        guard next != hover else { return }
        hover = next
        for side in sides { side.gutter.needsDisplay = true }
    }

    /// A press at `point` of the window in a gutter: whether it starts a click or a drag there.
    func pressed(_ point: NSPoint) -> Bool {
        guard let (place, shownLine) = gutterLine(at: point) else { return false }
        if shownLine.kind == GD_DiffRowKind_hunk {
            pressedHunk = place.index
        } else {
            drag = (shownLine.span, shownLine.span)
            for side in sides { side.gutter.needsDisplay = true }
        }
        return true
    }

    /// Whether a click or a drag in the gutter goes on.
    var tracking: Bool {
        drag != nil || pressedHunk != nil
    }

    /// The pointer of a drag in the gutter at `point` of the window: the drag reaches the line of
    /// the side under it, or the other side's where that side has none; the first line above the
    /// rows and the last below them.
    func dragged(_ point: NSPoint, with event: NSEvent) {
        guard var current = drag, !oldLines.isEmpty else { return }
        let place = row(at: point)
        view(place.side).text.autoscroll(with: event)
        if place.index < 0 {
            current.end = 1 ... 1
        } else if place.index >= lines(place.side).count {
            current.end = lineCount ... lineCount
        } else {
            let other: DiffSide = place.side == .old ? .new : .old
            guard let reached = line(place.index, place.side) ?? line(place.index, other) else { return }
            current.end = reached.span
        }
        guard current.end != drag?.end else { return }
        drag = current
        for side in sides { side.gutter.needsDisplay = true }
    }

    /// The end of a click or a drag in the gutter, at `point` of the window.
    func released(_ point: NSPoint) {
        if let rows = dragRows, let path {
            drag = nil
            core?.send(gd_send_diff_line_toggleInclude) {
                gd_LineRange(path: $0(path), from: rows.lowerBound, to: rows.upperBound)
            }
            for side in sides { side.gutter.needsDisplay = true }
        }
        if let index = pressedHunk, let path {
            pressedHunk = nil
            if row(at: point).index == index, let header = line(index, .old) {
                core?.send(gd_send_diff_hunk_toggleInclude) { gd_Hunk(path: $0(path), hunk: header.hunk) }
            }
        }
    }

    /// A right click at `point` of the window in a gutter: whether it asks for the menu of the
    /// gutter, of the rows of the drag that goes on or of the line clicked; over a commit's diff,
    /// of the line clicked, or of the other side's line beside a side without one.
    func asksMenu(_ point: NSPoint) -> Bool {
        if let commit = commitOfMenu, let path {
            // The menu is the commit's: on a side without a line it names the other side's.
            guard let place = gutter(at: point),
                  let clicked = line(place.index, place.side) ?? line(place.index, place.side == .old ? .new : .old)
            else { return false }
            core?.send(gd_send_commitDiff_gutter_contextMenu) {
                gd_CommitLines(sha: $0(commit), path: $0(path), from: clicked.span.lowerBound,
                               to: clicked.span.upperBound)
            }
            return true
        }
        guard let (_, clicked) = gutterLine(at: point, offering: GD_ACTION_diff_gutter_contextMenu), let path else {
            return false
        }
        let rows = dragRows ?? clicked.span
        core?.send(gd_send_diff_gutter_contextMenu) {
            gd_LineRange(path: $0(path), from: rows.lowerBound, to: rows.upperBound)
        }
        return true
    }

    // ---- what the UI script reads and where it clicks ----

    /// Scrolls the row at `index` into view.
    func scroll(toRow index: Int) {
        let text = old.text
        text.scrollToVisible(NSRect(x: text.visibleRect.minX, y: CGFloat(index) * DiffLines.rowHeight, width: 1,
                                    height: DiffLines.rowHeight))
    }

    /// Whether the text of a side is wider than its scroll view shows, which scrolls sideways.
    var wider: Bool {
        sides.contains { $0.text.frame.width > $0.scroll.contentSize.width }
    }

    /// The point of the window of the row at `index` of `side`, where it is shown: near the leading
    /// edge of its gutter, or in its text before the character `column`, after its text where it
    /// has fewer.
    func point(row index: Int, side: DiffSide, inText: Bool, column: Int) -> NSPoint? {
        let shownSide = view(side)
        let text = shownSide.text
        let y = (CGFloat(index) + 0.5) * DiffLines.rowHeight
        guard index >= 0, index < rowCount, text.visibleRect.minY <= y, y < text.visibleRect.maxY else { return nil }
        guard inText else {
            return shownSide.gutter.convert(NSPoint(x: 4, y: top(index, in: shownSide) + DiffLines.rowHeight / 2),
                                            to: nil)
        }
        let shownStarts = starts(side)
        let length = index + 1 < shownStarts.count ? shownStarts[index + 1] - shownStarts[index] - 1 : 0
        let x = column < length ? text.characterX(shownStarts[index] + column) + 1
            : text.lineEnd(shownStarts[index], length: length) + 2
        // The gutter stands over the leading edge of the clip view.
        let clip = shownSide.scroll.contentView.bounds
        guard clip.minX + shownSide.gutter.ruleThickness <= x, x < clip.maxX else { return nil }
        return text.convert(NSPoint(x: x, y: y), to: nil)
    }

    /// The mark of the check column of `side` in the row at `index`: on, mixed, off, or none.
    func markState(row index: Int, side: DiffSide) -> String {
        switch marked(index, side)?.inclusion {
        case GD_Inclusion_all?: "on"
        case GD_Inclusion_some?: "mixed"
        case GD_Inclusion_none?: "off"
        default: "none"
        }
    }

    /// The help of the mark of `side` in the row at `index`, nil for a line that doesn't toggle.
    func markHelp(row index: Int, side: DiffSide) -> String? {
        guard let mark = marked(index, side), mark.toggles, let inclusion = mark.inclusion else { return nil }
        return text(gd_Inclusion_text(inclusion))
    }

    /// The sides whose find bar shows.
    var findBars: [DiffSide] {
        sides.filter { $0.scroll.findBarHeight > 0 }.map(\.side)
    }

    /// Where each find bar that shows is in the window, and the part of the window that shows its
    /// side's text, inside the insets the bar leaves above it.
    var findBarFrames: [(side: DiffSide, bar: NSRect, text: NSRect)] {
        sides.compactMap { side in
            guard side.scroll.findBarHeight > 0, let bar = side.scroll.findBarView else { return nil }
            let clip = side.scroll.contentView
            let insets = clip.contentInsets
            let shown = NSRect(x: clip.bounds.minX, y: clip.bounds.minY + insets.top, width: clip.bounds.width,
                               height: clip.bounds.height - insets.top - insets.bottom)
            return (side.side, bar.convert(bar.bounds, to: nil), clip.convert(shown, to: nil))
        }
    }

    /// The height in the window of the top of each side's text shown, the old side's first.
    var textTops: [CGFloat] {
        sides.map { $0.text.convert(NSPoint.zero, to: nil).y }
    }

    /// The colour the text of `side` is drawn in at the UTF-16 offset `column` of the line in the
    /// row at `index`, and the appearance it is drawn in; nil where the line has no such character.
    func textColor(row index: Int, side: DiffSide, column: Int) -> (NSColor, NSAppearance)? {
        let text = view(side).text
        guard line(index, side) != nil, let storage = text.textStorage else { return nil }
        let shownStarts = starts(side)
        guard column >= 0, column < shownStarts[index + 1] - shownStarts[index] - 1,
              let color = storage.attribute(.foregroundColor, at: shownStarts[index] + column,
                                            effectiveRange: nil) as? NSColor
        else { return nil }
        return (color, text.effectiveAppearance)
    }

    /// The mark of a word the text of `side` draws at the UTF-16 offset `column` of the line in the
    /// row at `index`: removed, struck through over the red of a part that differs, linebreak, a
    /// removed line break over that red unstruck, in the diff's own font, whose glyph is one
    /// character wide as every other, added, over its green, or none; nil where the line has no
    /// such character.
    func textMark(row index: Int, side: DiffSide, column: Int) -> String? {
        guard line(index, side) != nil, let storage = view(side).text.textStorage else { return nil }
        let shownStarts = starts(side)
        guard column >= 0, column < shownStarts[index + 1] - shownStarts[index] - 1 else { return nil }
        let at = storage.attributes(at: shownStarts[index] + column, effectiveRange: nil)
        let struck = (at[.strikethroughStyle] as? Int ?? 0) != 0
        let tint = at[.backgroundColor] as? NSColor
        if struck && tint == DiffLines.removedPart { return "removed" }
        // The text system puts a font that has the glyph in place of one that lacks it.
        if !struck && tint == DiffLines.removedPart && at[.font] as? NSFont == DiffLines.font { return "linebreak" }
        if !struck && tint == DiffLines.addedPart { return "added" }
        return struck || tint != nil ? "other" : "none"
    }

    /// Whether the core says the selection reaches the line of `side` in the row at `index`.
    func textSelected(row index: Int, side: DiffSide) -> Bool {
        line(index, side)?.selected != nil
    }

    /// The text a side selects, the side that has the focus first: what its text view shows
    /// selected, the lines of the other side's rows empty.
    var selectedText: String {
        let focused = sides.first { $0.text.window?.firstResponder === $0.text }
        for side in (focused.map { [$0] } ?? []) + sides {
            let range = side.text.selectedRange()
            if range.length > 0 { return (side.text.string as NSString).substring(with: range) }
        }
        return ""
    }
}
