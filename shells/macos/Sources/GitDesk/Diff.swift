// The diff of a file, as the changes, the history and the stash show it: a pane with the file's
// path over the rows of the diff, or a placeholder that says why there are none.

import AppKit
import CGitDesk

/// A diff area, `DiffArea`: the path of the file over the rows of a diff, its case `lines`, or a
/// placeholder that says why there are none.
final class DiffPane {
    let view = NSView()
    private let list = DiffList()
    private let header: NSView
    private let path = NSTextField(labelWithString: "")
    private let empty: NSStackView
    private let placeholder = label(size: NSFont.systemFontSize)

    init(core: Core) {
        list.core = core
        path.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        path.lineBreakMode = .byTruncatingMiddle
        path.isSelectable = true
        path.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        path.setAccessibilityIdentifier("diff.path")
        header = paneHeader([symbol("doc.text"), path], spacing: 6)
        placeholder.textColor = .secondaryLabelColor
        placeholder.alignment = .center
        placeholder.setAccessibilityIdentifier("diff.placeholder")
        let image = symbol("doc.text.magnifyingglass", size: 32, weight: .light, color: .tertiaryLabelColor)
        empty = column([image, placeholder], spacing: 12)
        empty.alignment = .centerX
        list.scroll.automaticallyAdjustsContentInsets = false
        for part in [header, list.scroll, empty] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            list.scroll.topAnchor.constraint(equalTo: header.bottomAnchor),
            list.scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            list.scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            list.scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            empty.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            empty.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
            empty.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -48),
        ])
    }

    /// The bottom of the path's header, under which a notice floats.
    var top: NSLayoutYAxisAnchor {
        header.bottomAnchor
    }

    /// Shows `area`, which `shown` holds, of the file at `file`.
    func render(_ area: gd_DiffArea, of shown: Shown, path file: String?) {
        let lines = area.lines?.pointee
        list.render(lines, of: shown, path: file)
        list.scroll.isHidden = lines == nil
        path.stringValue = file ?? ""
        header.isHidden = lines == nil || file == nil
        placeholder.stringValue = text(gd_DiffArea_text(area.tag))
        empty.isHidden = lines != nil
    }
}

/// The rows of a diff in a table that makes views for the rows on screen only. It knows how
/// many rows the diff has and holds what it read them from: the first rows are of the event,
/// the others of the windows `Core.diffRows` returns when their row scrolls into view. The
/// diff's `layout` says whether a row is one line or the old and the new side by side. The
/// table is as wide as the widest row drawn so far, and scrolls sideways when that is wider
/// than the view.
final class DiffList: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let scroll = NSScrollView()
    private let table = NSTableView()
    private let column = NSTableColumn(identifier: .init("line"))
    weak var core: Core?
    private var total = 0
    /// The event whose first rows are shown, and those rows.
    private var shown: Shown?
    private var first: UnsafeBufferPointer<gd_DiffRow> = list(nil, 0)
    /// The windows read since, by the index of their first row.
    private var windows: [Int: Window] = [:]
    /// Whether the diff's hunks have lines to show around them, and whether the event offers it.
    private var expandable = false
    private var canExpand = false
    private var split = false
    /// The width of the widest row drawn since the diff started at the top.
    private var widest: CGFloat = 0
    /// The file of the diff: another file, or another layout, starts at the top and the left.
    private var path: String?
    /// How many rows are read at once.
    private static let chunk = 200

    override init() {
        super.init()
        column.resizingMask = []
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = DiffCell.height
        table.intercellSpacing = .zero
        table.columnAutoresizingStyle = .noColumnAutoresizing
        // No inset beside the column, which would make the table wider than the view.
        table.style = .plain
        table.selectionHighlightStyle = .none
        table.backgroundColor = .textBackgroundColor
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityIdentifier("diff.lines")
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(widen), name: NSView.frameDidChangeNotification, object: scroll.contentView)
    }

    /// Shows `diff`, which `shown` holds, of the file at `shownPath`.
    func render(_ diff: gd_DiffView?, of shown: Shown, path shownPath: String?) {
        self.shown = shown
        total = Int(diff?.lines.total ?? 0)
        first = diff.map { list($0.lines.items, $0.lines.items_len) } ?? list(nil, 0)
        windows = [:]
        expandable = diff?.canExpand == 1
        canExpand = shown.can(GD_ACTION_diff_expand)
        let split = diff?.layout == GD_Layout_split
        let restart = shownPath != path || split != self.split
        if restart {
            path = shownPath
            self.split = split
            widest = 0
            widen()
        }
        table.reloadData()
        if restart {
            // The top of the content is above the origin by the inset of the clip view.
            scroll.contentView.scroll(to: NSPoint(x: 0, y: -scroll.contentView.contentInsets.top))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }

    /// Widens the table to `width` if it is narrower, once the row being drawn is drawn.
    private func fit(_ width: CGFloat) {
        guard width > widest else { return }
        widest = width
        DispatchQueue.main.async { [weak self] in self?.widen() }
    }

    /// Makes the column as wide as the widest row, and at least as wide as the view.
    @objc private func widen() {
        let width = max(widest, scroll.contentSize.width)
        if column.width != width { column.width = width }
    }

    func numberOfRows(in _: NSTableView) -> Int {
        total
    }

    /// The row at `index`, read with its neighbours if the event didn't carry it.
    private func row(_ index: Int) -> gd_DiffRow? {
        if index < first.count { return first[index] }
        let offset = index / DiffList.chunk * DiffList.chunk
        if windows[offset] == nil { windows[offset] = core?.diffRows(offset: offset, limit: DiffList.chunk) }
        guard let window = windows[offset]?.c.pointee else { return nil }
        let rows = list(gd_items_diffLines(windows[offset]?.c), window.items_len)
        return index - offset < rows.count ? rows[index - offset] : nil
    }

    func tableView(_: NSTableView, viewFor _: NSTableColumn?, row index: Int) -> NSView? {
        let id = split ? DiffCell.splitId : DiffCell.id
        let cell = table.makeView(withIdentifier: id, owner: nil) as? DiffCell ?? DiffCell(split: split)
        let shownRow = row(index)
        cell.show(shownRow, expandable: expandable, canExpand: canExpand) { [weak core] hunk, direction in
            core?.expand(hunk: hunk, direction: direction)
        }
        fit(DiffCell.width(of: shownRow, split: split))
        return cell
    }
}

/// A row of a diff: the header of a hunk, with the buttons that show more lines around it in
/// the gutter, or a line with its numbers. In the split layout the old side is on the left and
/// the new on the right: a removed line on the left only, an added one on the right only, and a
/// line of context on both. A changed line is tinted, its numbers a shade more.
final class DiffCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("line")
    static let splitId = NSUserInterfaceItemIdentifier("split")
    static let height: CGFloat = 20
    private static let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    private static let numberFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
    private static let lineHeight = ceil(font.ascender - font.descender + font.leading)
    /// The width of a column of line numbers, and the space before and after a line's text.
    private static let number: CGFloat = 48
    private static let pad: CGFloat = 12
    private static let addedLine = NSColor.systemGreen.withAlphaComponent(0.12)
    private static let addedGutter = NSColor.systemGreen.withAlphaComponent(0.22)
    private static let removedLine = NSColor.systemRed.withAlphaComponent(0.12)
    private static let removedGutter = NSColor.systemRed.withAlphaComponent(0.22)
    private static let hunkFill = NSColor.systemBlue.withAlphaComponent(0.08)
    private let split: Bool
    private var isHunk = false
    private let oldGutter = Fill(nil)
    private let newGutter = Fill(nil)
    private let lineFill = Fill(nil)
    private let rightFill = Fill(nil)
    private let old = DiffCell.field(DiffCell.numberFont)
    private let new = DiffCell.field(DiffCell.numberFont)
    /// The line, or in the split layout its old side.
    private let line = DiffCell.field(DiffCell.font)
    /// The new side of the line in the split layout.
    private let right = DiffCell.field(DiffCell.font)
    private let up = DiffCell.button("arrow.up.to.line", help: GD_TEXT_show_more_above)
    private let down = DiffCell.button("arrow.down.to.line", help: GD_TEXT_show_more_below)
    private var hunk: UInt32 = 0
    private var expand: (UInt32, gd_Direction?) -> Void = { _, _ in }

    init(split: Bool) {
        self.split = split
        super.init(frame: .zero)
        identifier = split ? DiffCell.splitId : DiffCell.id
        for number in [old, new] { number.alignment = .right }
        right.setAccessibilityIdentifier("diff.right")
        right.isHidden = !split
        up.target = self
        up.action = #selector(expandUp)
        down.target = self
        down.action = #selector(expandDown)
        for part in [oldGutter, newGutter, lineFill, rightFill, old, new, line, right, up, down] as [NSView] {
            addSubview(part)
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    private static func field(_ font: NSFont) -> NSTextField {
        let text = NSTextField(labelWithString: "")
        text.font = font
        text.lineBreakMode = .byClipping
        return text
    }

    private static func button(_ name: String, help: String) -> NSButton {
        let button = NSButton()
        button.isBordered = false
        button.image = NSImage(systemSymbolName: name, accessibilityDescription: help)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        button.imagePosition = .imageOnly
        button.contentTintColor = .secondaryLabelColor
        button.toolTip = help
        return button
    }

    /// The text of `row` as a side shows it: the sign, the line and the mark of a missing line break.
    private static func line(of row: gd_DiffRow?) -> String {
        let sign: String
        switch row?.kind {
        case GD_DiffRowKind_added?: sign = "+ "
        case GD_DiffRowKind_removed?: sign = "- "
        case GD_DiffRowKind_hunk?: sign = ""
        default: sign = "  "
        }
        return sign + text(row?.text) + (row?.noNewline == 1 ? "  ⏎̸" : "")
    }

    /// The text of `row` with its sign in the colour of its kind.
    private static func styled(_ row: gd_DiffRow?) -> NSAttributedString {
        let kind = row?.kind
        let string = NSMutableAttributedString(string: line(of: row), attributes: [
            .font: font, .foregroundColor: kind == GD_DiffRowKind_hunk ? NSColor.secondaryLabelColor : .labelColor,
        ])
        let sign: NSColor? = switch kind {
        case GD_DiffRowKind_added?: .systemGreen
        case GD_DiffRowKind_removed?: .systemRed
        default: nil
        }
        if let sign { string.addAttribute(.foregroundColor, value: sign, range: NSRange(location: 0, length: 1)) }
        return string
    }

    /// How wide a row has to be to show all of the text of `row`.
    static func width(of row: gd_DiffRow?, split: Bool) -> CGFloat {
        let text = (line(of: row) as NSString).size(withAttributes: [.font: font]).width + 2 * pad
        return split ? 2 * (number + text) : 2 * number + text
    }

    /// Shows `row`; a row that could not be read is blank until the next event. The buttons of a
    /// hunk show where the diff has more lines around it, and are enabled where the event offers it.
    func show(_ row: gd_DiffRow?, expandable: Bool, canExpand: Bool,
              expand: @escaping (UInt32, gd_Direction?) -> Void) {
        self.expand = expand
        hunk = row?.hunk ?? 0
        let kind = row?.kind
        isHunk = kind == GD_DiffRowKind_hunk
        for button in [up, down] {
            button.isHidden = !isHunk || !expandable
            button.isEnabled = canExpand
        }
        up.setAccessibilityIdentifier("expand.up:\(hunk)")
        down.setAccessibilityIdentifier("expand.down:\(hunk)")
        old.stringValue = row.flatMap { optional($0.has_oldLine, $0.oldLine) }.map(String.init) ?? ""
        new.stringValue = row.flatMap { optional($0.has_newLine, $0.newLine) }.map(String.init) ?? ""
        let added = kind == GD_DiffRowKind_added
        let removed = kind == GD_DiffRowKind_removed
        for number in [old, new] { number.textColor = added || removed ? .secondaryLabelColor : .tertiaryLabelColor }
        let styled = DiffCell.styled(row)
        let none = NSAttributedString()
        if isHunk {
            for fill in [oldGutter, newGutter, lineFill, rightFill] { fill.color = DiffCell.hunkFill }
            line.attributedStringValue = styled
            right.attributedStringValue = none
        } else if split {
            line.attributedStringValue = added ? none : styled
            right.attributedStringValue = removed ? none : styled
            oldGutter.color = removed ? DiffCell.removedGutter : nil
            lineFill.color = removed ? DiffCell.removedLine : nil
            newGutter.color = added ? DiffCell.addedGutter : nil
            rightFill.color = added ? DiffCell.addedLine : nil
        } else {
            line.attributedStringValue = styled
            let gutter = added ? DiffCell.addedGutter : removed ? DiffCell.removedGutter : nil
            oldGutter.color = gutter
            newGutter.color = gutter
            lineFill.color = added ? DiffCell.addedLine : removed ? DiffCell.removedLine : nil
            rightFill.color = nil
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let (width, height, number, pad) = (bounds.width, bounds.height, DiffCell.number, DiffCell.pad)
        let y = ((height - DiffCell.lineHeight) / 2).rounded()
        func place(_ text: NSTextField, at x: CGFloat, width: CGFloat) {
            text.frame = NSRect(x: x, y: y, width: max(0, width), height: DiffCell.lineHeight)
        }
        if split {
            let half = ((width - 2 * number) / 2).rounded(.down)
            oldGutter.frame = NSRect(x: 0, y: 0, width: number, height: height)
            lineFill.frame = NSRect(x: number, y: 0, width: half, height: height)
            newGutter.frame = NSRect(x: number + half, y: 0, width: number, height: height)
            rightFill.frame = NSRect(x: 2 * number + half, y: 0, width: width - 2 * number - half, height: height)
            place(old, at: 0, width: number - 8)
            place(new, at: number + half, width: number - 8)
            place(right, at: 2 * number + half + pad, width: width - 2 * number - half - 2 * pad)
            // The header of a hunk runs across both sides.
            place(line, at: number + pad, width: (isHunk ? width - number : half) - 2 * pad)
        } else {
            oldGutter.frame = NSRect(x: 0, y: 0, width: number, height: height)
            newGutter.frame = NSRect(x: number, y: 0, width: number, height: height)
            lineFill.frame = NSRect(x: 2 * number, y: 0, width: width - 2 * number, height: height)
            rightFill.frame = .zero
            place(old, at: 0, width: number - 8)
            place(new, at: number, width: number - 8)
            place(line, at: 2 * number + pad, width: width - 2 * number - 2 * pad)
        }
        // The buttons of a hunk sit in the middle of the gutter, where its numbers would be.
        let gutter = split ? number : 2 * number
        up.frame = NSRect(x: gutter / 2 - 23, y: 0, width: 22, height: height)
        down.frame = NSRect(x: gutter / 2 + 1, y: 0, width: 22, height: height)
    }

    @objc private func expandUp() {
        expand(hunk, GD_Direction_up)
    }

    @objc private func expandDown() {
        expand(hunk, GD_Direction_down)
    }
}
