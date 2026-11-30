// The diff of a file, as the changes, the history and the stash show it: a pane with the file's
// path over the text of the diff, or a placeholder that says why there are none.

import AppKit
import CGitDesk

/// A diff area, `DiffArea`: the path of the file over the text of a diff, its case `lines`, or a
/// placeholder that says why there are none.
@MainActor
final class DiffPane {
    let view = NSView()
    private let lines = DiffLines()
    private let header: NSView
    private let path = FileName(size: NSFont.smallSystemFontSize, weight: .medium)
    private let empty: NSStackView
    private let placeholder = label(size: NSFont.systemFontSize)
    /// The window's notice, between the path and the text, which it pushes down; the changes show
    /// it here, as the find bar takes its own room over the text.
    private let noticeBar: NoticeBar?
    private var linesUnderHeader: NSLayoutConstraint!
    private var linesUnderNotice: NSLayoutConstraint?

    /// `notice` names the notice's text where the pane shows one.
    init(core: Core, notice: String? = nil) {
        noticeBar = notice.map { NoticeBar(identifier: $0) }
        lines.core = core
        header = paneHeader([symbol("doc.text"), path], spacing: 6)
        placeholder.textColor = .secondaryLabelColor
        placeholder.alignment = .center
        placeholder.setAccessibilityIdentifier("diff.placeholder")
        let image = symbol("doc.text.magnifyingglass", size: 32, weight: .light, color: .tertiaryLabelColor)
        empty = column([image, placeholder], spacing: 12)
        empty.alignment = .centerX
        for part in [header, lines, empty] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            lines.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            lines.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            lines.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            empty.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            empty.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
            empty.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -48),
        ])
        linesUnderHeader = lines.topAnchor.constraint(equalTo: header.bottomAnchor)
        linesUnderHeader.isActive = true
        if let noticeBar {
            noticeBar.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(noticeBar)
            NSLayoutConstraint.activate([
                noticeBar.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
                noticeBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
                noticeBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
            ])
            linesUnderNotice = lines.topAnchor.constraint(equalTo: noticeBar.bottomAnchor, constant: 8)
        }
    }

    /// Shows the window's notice over the text, which moves down under it, or none.
    func show(notice: String?) {
        guard let noticeBar, let linesUnderNotice else { return }
        noticeBar.show(notice)
        linesUnderNotice.isActive = false
        linesUnderHeader.isActive = noticeBar.isHidden
        linesUnderNotice.isActive = !noticeBar.isHidden
    }

    /// Shows `area`, which `shown` holds: the folder and the name of its file over its text. The
    /// diff is of the file of `commit` where the history names one.
    func render(_ area: gd_DiffArea, of shown: Shown, commit: String? = nil) {
        let diff = area.lines?.pointee
        let file = diff.map { text($0.path) }
        lines.render(diff, of: shown, path: file, commit: commit)
        lines.isHidden = diff == nil
        if let diff, let file {
            path.show(folder: optional(diff.has_folder, diff.folder), name: text(diff.name), path: file,
                      prefix: "diff.name")
        }
        header.isHidden = diff == nil
        placeholder.stringValue = text(gd_DiffArea_text(area.tag))
        empty.isHidden = diff != nil
    }
}

/// A side of a row of a diff: the old file's or the new file's. A row of the unified layout is one
/// line, whose gutter is the old side's.
enum DiffSide {
    case old, new
}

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
/// check column and the controls of a hunk's header.
///
/// The rows are read whole where the event's `rowsKey` differs from that of the rows shown, and
/// not at all where it is the same: the event carries the first, and `gd_slice` the others. The
/// shell keeps of them a copy of their text and of what it draws and sends of each (`Line`), and
/// lets the range go. A side's text is laid out anew only where its lines changed.
///
/// The selection is the core's: a selection of a text view is sent as `diff.text.select`, its
/// UTF-16 offsets as places of the unified rows, a row and a byte of its text, of the side it is
/// on in the split layout; the text view shows the selection the rows say they hold, `selected`,
/// and tints it itself as the platform does. Edit › Copy and Select All, ⌘C and ⌘A, send
/// `diff.copy` and `diff.text.selectAll` of the side that has the focus, and a right click on the
/// text `diff.text.contextMenu`, each while the event offers it. Edit › Find is the platform's
/// find bar of the side that has the focus, over that side alone, which selects the match it
/// marked as it closes, as the mouse selects; in the split layout the other side's text starts
/// as far down, so the rows stay level.
///
/// Where the diff is `selectable`, the gutter of a line that `toggles` takes the gestures of the
/// next commit's lines, each while the event offers its action: a click on a line or a drag over
/// rows sends `diff.line.toggleInclude` with the rows, a click on a hunk's header
/// `diff.hunk.toggleInclude`, and a right click `diff.gutter.contextMenu`. Each line names its
/// own row of the unified rows, so a click in a side's gutter of a pair names that side's line,
/// and a drag the rows from where it starts to the line of the side the pointer is over. The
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
    fileprivate static let pad: CGFloat = 12
    fileprivate static let sign = ("+ " as NSString).size(withAttributes: [.font: font]).width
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
    /// The attributes of the text: its font, its colour and a line as tall as a row.
    fileprivate static let attributes: [NSAttributedString.Key: Any] = {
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
    /// What the rows shown were made of (`DiffView.rowsKey`), and whether they were pairs: an event
    /// that says the same has the same rows, which are not read again.
    private var rowsShown: (rows: UInt64, split: Bool)?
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
    private var split = false
    /// Whether the rows show the check column of the next commit's lines.
    private var selectable = false
    /// The file of the diff: another file, or another layout, starts at the top and the left.
    private var path: String?
    /// The commit the diff is of, in the history.
    private var commit: String?
    /// The side of a row whose gutter is under the pointer, and the first and the last row of a
    /// drag in the gutter, as the unified rows number them.
    private var hover: Place?
    private var drag: (start: UInt32, end: UInt32)?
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
        let split = diff?.layout == GD_Layout_split
        let selectable = diff?.selectable == 1
        let restart = shownPath != path || split != self.split || selectable != self.selectable
        end = diff.flatMap { optional($0.has_end, $0.end) }.map { Line($0, at: 0, length: 0) }
        lineCount = diff?.lines.total ?? 0
        canExpand = shown.can(GD_ACTION_diff_expand)
        self.split = split
        // Rows made of the same as those shown are the same: they are read again only where the
        // core says they may differ.
        let key = diff.map { (rows: $0.rowsKey, split: split) }
        let same = !restart && key != nil && key?.rows == rowsShown?.rows && key?.split == rowsShown?.split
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
            var rows = list(diff.lines.items, diff.lines.items_len)
            let total = Int(diff.lines.total)
            if rows.count < total, let range = core?.diffRows(offset: 0, limit: total) {
                read = range
                rows = list(gd_items_diffLines(range.c), range.c.pointee.items_len)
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
            if let part = shownLine.changed {
                let from = next.units(shownLine, upTo: part.start)
                let to = next.units(shownLine, upTo: part.end)
                let tint = shownLine.kind == GD_DiffRowKind_added ? DiffLines.addedPart : DiffLines.removedPart
                styled.addAttribute(.backgroundColor, value: tint,
                                    range: NSRange(location: starts[index] + from, length: to - from))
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
    fileprivate func laidOut(_ text: DiffTextView) {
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
    fileprivate func textSelected(_ side: DiffSide, _ range: NSRange) {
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
    fileprivate func tracked() {
        showSelection()
    }

    /// Whether a press at `point` of the text of `side` selects text: on a row of the diff but
    /// the row after the last hunk, while the event offers it.
    fileprivate func selectsText(at point: NSPoint, _ side: DiffSide) -> Bool {
        let index = Int(floor(point.y / DiffLines.rowHeight))
        return shown?.can(GD_ACTION_diff_text_select) == true && index >= 0 && index < lines(side).count
    }

    /// A right click at `point` of the text of `side`: whether it asks for the menu of the text,
    /// of that side, on a row of the diff but the row after the last hunk.
    fileprivate func asksTextMenu(_ point: NSPoint, _ side: DiffSide) -> Bool {
        let index = Int(floor(point.y / DiffLines.rowHeight))
        guard shown?.can(GD_ACTION_diff_text_contextMenu) == true, index >= 0, index < lines(side).count else {
            return false
        }
        textSide = side
        core?.send(gd_DiffTextSide(side: split ? DiffLines.cSide(side) : nil), gd_send_diff_text_contextMenu)
        return true
    }

    /// Whether the event offers `action`.
    fileprivate func can(_ action: gd_action_id) -> Bool {
        shown?.can(action) == true
    }

    /// Edit › Copy: the text selected.
    fileprivate func copyText() {
        core?.send(gd_send_diff_copy)
    }

    /// Edit › Select All: every line of `side`.
    fileprivate func selectAllText(_ side: DiffSide) {
        textSide = side
        core?.send(gd_DiffTextSide(side: split ? DiffLines.cSide(side) : nil), gd_send_diff_text_selectAll)
    }

    // ---- drawing ----

    /// Draws what is not text under the lines of `side` in `rect` of its text view: the tint of
    /// each line's kind across the side, the sign before a changed line and the mark of a missing
    /// line break after its text.
    fileprivate func drawLines(_ side: DiffSide, in rect: NSRect, of text: DiffTextView) {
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

    /// The tint of the gutter of `shownLine`: of its kind, or grey where the next commit leaves it
    /// out.
    private static func gutterTint(_ shownLine: Line) -> NSColor? {
        let added = shownLine.kind == GD_DiffRowKind_added
        let removed = shownLine.kind == GD_DiffRowKind_removed
        if (added || removed) && shownLine.inclusion == GD_Inclusion_none {
            return excludedGutter
        }
        return added ? addedGutter : removed ? removedGutter : nil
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
    fileprivate func drawGutter(_ side: DiffSide, in rect: NSRect) {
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
            let changed = shownLine.kind == GD_DiffRowKind_added || shownLine.kind == GD_DiffRowKind_removed
            let color: NSColor = changed ? .secondaryLabelColor : .tertiaryLabelColor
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
    fileprivate func markHelp(at point: NSPoint, _ side: DiffSide) -> String {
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
        if let drag { return (min(drag.start, drag.end) ... max(drag.start, drag.end)).contains(shownLine.row) }
        guard let hover, let hovered = line(hover.index, hover.side) else { return false }
        if hovered.kind == GD_DiffRowKind_hunk { return shownLine.hunk == hovered.hunk }
        return shownLine.row == hovered.row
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
    fileprivate func hovered(_ point: NSPoint?) {
        let next = point.flatMap { gutterLine(at: $0)?.0 }
        guard next != hover else { return }
        hover = next
        for side in sides { side.gutter.needsDisplay = true }
    }

    /// A press at `point` of the window in a gutter: whether it starts a click or a drag there.
    fileprivate func pressed(_ point: NSPoint) -> Bool {
        guard let (place, shownLine) = gutterLine(at: point) else { return false }
        if shownLine.kind == GD_DiffRowKind_hunk {
            pressedHunk = place.index
        } else {
            drag = (shownLine.row, shownLine.row)
            for side in sides { side.gutter.needsDisplay = true }
        }
        return true
    }

    /// Whether a click or a drag in the gutter goes on.
    fileprivate var tracking: Bool {
        drag != nil || pressedHunk != nil
    }

    /// The pointer of a drag in the gutter at `point` of the window: the drag reaches the line of
    /// the side under it, or the other side's where that side has none; the first line above the
    /// rows and the last below them.
    fileprivate func dragged(_ point: NSPoint, with event: NSEvent) {
        guard var current = drag, !oldLines.isEmpty else { return }
        let place = row(at: point)
        view(place.side).text.autoscroll(with: event)
        if place.index < 0 {
            current.end = 1
        } else if place.index >= lines(place.side).count {
            current.end = lineCount
        } else {
            let other: DiffSide = place.side == .old ? .new : .old
            guard let reached = line(place.index, place.side) ?? line(place.index, other) else { return }
            current.end = reached.row
        }
        guard current.end != drag?.end else { return }
        drag = current
        for side in sides { side.gutter.needsDisplay = true }
    }

    /// The end of a click or a drag in the gutter, at `point` of the window.
    fileprivate func released(_ point: NSPoint) {
        if let current = drag, let path {
            drag = nil
            let (from, to) = (min(current.start, current.end), max(current.start, current.end))
            core?.send(gd_send_diff_line_toggleInclude) { gd_LineRange(path: $0(path), from: from, to: to) }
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
    fileprivate func asksMenu(_ point: NSPoint) -> Bool {
        if let commit = commitOfMenu, let path {
            // The menu is the commit's: on a side without a line it names the other side's.
            guard let place = gutter(at: point),
                  let clicked = line(place.index, place.side) ?? line(place.index, place.side == .old ? .new : .old)
            else { return false }
            core?.send(gd_send_commitDiff_gutter_contextMenu) {
                gd_CommitLines(sha: $0(commit), path: $0(path), from: clicked.row, to: clicked.row)
            }
            return true
        }
        guard let (_, clicked) = gutterLine(at: point, offering: GD_ACTION_diff_gutter_contextMenu), let path else {
            return false
        }
        let rows = drag.map { (min($0.start, $0.end), max($0.start, $0.end)) } ?? (clicked.row, clicked.row)
        core?.send(gd_send_diff_gutter_contextMenu) { gd_LineRange(path: $0(path), from: rows.0, to: rows.1) }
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

/// What the lines of a side's text are made of: their bytes, a line break after each, the kind and
/// the changed part of each, and whether the row after the last hunk follows them.
/// The bytes are the shell's own copy of the core's text: the lines of a side point into them.
private struct DiffText {
    private var stored: [UInt8] = []
    private var kinds: [UInt64] = []
    private var end = false

    init() {}

    /// What `rows` are made of, and `end`, and the line of each row, which points into it.
    static func read(_ rows: [gd_DiffRow?], end: Bool) -> (DiffText, [Line?]) {
        var made = DiffText()
        made.end = end
        made.kinds.reserveCapacity(rows.count)
        var lines: [Line?] = []
        lines.reserveCapacity(rows.count)
        for row in rows {
            let start = made.stored.count
            var length = 0
            if let text = row?.text {
                length = strlen(text)
                made.stored.append(contentsOf: UnsafeBufferPointer(
                    start: UnsafeRawPointer(text).assumingMemoryBound(to: UInt8.self), count: length))
            }
            made.stored.append(0x0A)
            made.kinds.append(DiffText.kind(row))
            lines.append(row.map { Line($0, at: start, length: length) })
        }
        return (made, lines)
    }

    /// The kind of `row` and its part that changed, or that it is none.
    private static func kind(_ row: gd_DiffRow?) -> UInt64 {
        let changed = row.flatMap { optional($0.has_changed, $0.changed) }
        return UInt64(row?.kind.rawValue ?? 0xFFFF) << 48 | UInt64(changed?.start ?? 0) << 24
            | UInt64(changed?.end ?? 0)
    }

    /// Whether `other` has the same text: what a text view shows of it is the same.
    func sameText(_ other: DiffText) -> Bool {
        end == other.end && kinds == other.kinds && stored == other.stored
    }

    /// The text of `line`, as the text view shows it.
    func text(_ line: Line) -> String {
        stored.withUnsafeBufferPointer { all in
            String(decoding: UnsafeBufferPointer(rebasing: all[Int(line.start) ..< Int(line.start + line.length)]),
                   as: UTF8.self)
        }
    }

    /// Walks the UTF-8 text of `line` a character at a time, as the text view shows it, an invalid
    /// sequence one replacement character, until `done` says: how many bytes and how many UTF-16
    /// units it walked.
    private func walk(_ line: Line, until done: (Int, Int) -> Bool) -> (bytes: Int, units: Int) {
        stored.withUnsafeBufferPointer { all in
            let bytes = UnsafeBufferPointer(rebasing: all[Int(line.start) ..< Int(line.start + line.length)])
            var iterator = bytes.makeIterator()
            var parser = Unicode.UTF8.ForwardParser()
            var walked = (bytes: 0, units: 0)
            while !done(walked.bytes, walked.units) {
                switch parser.parseScalar(from: &iterator) {
                case let .valid(scalar):
                    walked.bytes += scalar.count
                    walked.units += Unicode.UTF8.decode(scalar).utf16.count
                case let .error(length):
                    walked.bytes += length
                    walked.units += 1
                case .emptyInput:
                    return walked
                }
            }
            return walked
        }
    }

    /// The UTF-16 units of the first `bytes` bytes of the text of `line`.
    func units(_ line: Line, upTo bytes: UInt32) -> Int {
        walk(line) { walked, _ in walked >= bytes }.units
    }

    /// The bytes of the characters of the text of `line` within its first `units` UTF-16 units.
    func bytes(_ line: Line, upTo units: Int) -> UInt32 {
        UInt32(walk(line) { _, walked in walked >= units }.bytes)
    }
}

/// A line of a side's text, as the shell keeps a row of the core's (`gd_DiffRow`) once it is read:
/// what the side draws and sends of it, and where its text is in the side's bytes (`DiffText`).
private struct Line {
    let kind: gd_DiffRowKind
    let hunk: UInt32
    let expansion: gd_HunkExpansion
    let above: UInt32
    let row: UInt32
    let oldLine: UInt32?
    let newLine: UInt32?
    let noNewline: Bool
    let inclusion: gd_Inclusion?
    let toggles: Bool
    let changed: gd_TextSpan?
    let selected: gd_TextSpan?
    /// The first byte of its text and how many it has.
    let start: UInt32
    let length: UInt32

    init(_ row: gd_DiffRow, at start: Int, length: Int) {
        kind = row.kind
        hunk = row.hunk
        expansion = row.expansion
        above = row.above
        self.row = row.row
        oldLine = optional(row.has_oldLine, row.oldLine)
        newLine = optional(row.has_newLine, row.newLine)
        noNewline = row.noNewline == 1
        inclusion = optional(row.has_inclusion, row.inclusion)
        toggles = row.toggles == 1
        changed = optional(row.has_changed, row.changed)
        selected = optional(row.has_selected, row.selected)
        self.start = UInt32(start)
        self.length = UInt32(length)
    }
}

/// A side of the diff: its text view in a scroll view, with its gutter as the scroll view's ruler.
@MainActor
private final class DiffSideView {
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

/// The scroll view of a side of a diff, which holds the find bar of its text over the text and
/// the gutter, and says when the bar shows, hides or changes its height. The bar hides as a
/// person closes it, by Done or Escape: the focus goes back to the text, which the window would
/// give to the next view in its key view loop.
private final class DiffScrollView: NSScrollView {
    var findBarChanged: (() -> Void)?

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
private final class RowLayout: NSObject, @MainActor NSLayoutManagerDelegate {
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
        guard let text = layoutManager.firstTextView as? DiffTextView else { return }
        DispatchQueue.main.async { [weak text] in
            guard let text else { return }
            text.lines?.laidOut(text)
        }
    }
}

/// The text of a side of a diff, which can be selected and not edited. It sends what it selects to
/// its `lines`, and shows what they say the core holds; it hands Copy, Select All and its menu to
/// them, and draws under its text what they draw.
private final class DiffTextView: NSTextView {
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

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        guard !applying, let range = ranges.first?.rangeValue else { return }
        lines?.textSelected(side, range)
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

/// The gutter of a side of a diff, the ruler of its scroll view: what its `lines` draw beside the
/// text, which stays as the text scrolls sideways, and the controls of the hunks' headers. It
/// hands what the mouse does in it to its `lines`.
private final class DiffGutter: NSRulerView, NSViewToolTipOwner {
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
private final class ExpandButton: NSButton {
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
