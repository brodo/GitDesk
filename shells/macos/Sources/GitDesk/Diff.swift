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
    private let path = FileName(size: NSFont.smallSystemFontSize, weight: .medium)
    private let empty: NSStackView
    private let placeholder = label(size: NSFont.systemFontSize)

    init(core: Core) {
        list.core = core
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

    /// Shows `area`, which `shown` holds: the folder and the name of its file over its rows. The
    /// diff is of the file of `commit` where the history names one.
    func render(_ area: gd_DiffArea, of shown: Shown, commit: String? = nil) {
        let lines = area.lines?.pointee
        let file = lines.map { text($0.path) }
        list.render(lines, of: shown, path: file, commit: commit)
        list.scroll.isHidden = lines == nil
        if let lines, let file {
            path.show(folder: optional(lines.has_folder, lines.folder), name: text(lines.name), path: file,
                      prefix: "diff.name")
        }
        header.isHidden = lines == nil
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
///
/// Where the diff is `selectable`, the gutter of a row that `toggles` takes the gestures of the
/// next commit's lines, each while the event offers its action: a click on a line or a drag over
/// rows sends `diff.line.toggleInclude` with the rows, a click on a hunk's header
/// `diff.hunk.toggleInclude`, and a right click `diff.gutter.contextMenu`. The rows under the
/// pointer or the drag are highlighted. Over the diff of a commit's file, a right click in the
/// gutter of a row sends `commitDiff.gutter.contextMenu` with the commit and the row, while the
/// event offers it. A new event of the same file redraws the rows on screen where they are.
final class DiffList: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let scroll = NSScrollView()
    private let table = GutterTable()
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
    /// Whether the rows show the check column of the next commit's lines.
    private var selectable = false
    /// The width of the widest row drawn since the diff started at the top.
    private var widest: CGFloat = 0
    /// The file of the diff: another file, or another layout, starts at the top and the left.
    private var path: String?
    /// The commit the diff is of, in the history.
    private var commit: String?
    /// The row whose gutter is under the pointer, and the first and the last row of a drag in the
    /// gutter, by their index in the table.
    private var hover: Int?
    private var drag: (start: Int, end: Int)?
    /// The header of a hunk pressed in its gutter, whose click sends when the mouse goes up on it.
    private var pressedHunk: Int?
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
        table.gutter = self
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

    /// Shows `diff`, which `shown` holds, of the file at `shownPath` of `commit`, if it is a commit's.
    func render(_ diff: gd_DiffView?, of shown: Shown, path shownPath: String?, commit: String?) {
        self.shown = shown
        self.commit = commit
        let count = Int(diff?.lines.total ?? 0)
        let same = count == total
        total = count
        first = diff.map { list($0.lines.items, $0.lines.items_len) } ?? list(nil, 0)
        windows = [:]
        expandable = diff?.canExpand == 1
        canExpand = shown.can(GD_ACTION_diff_expand)
        let selectable = diff?.selectable == 1
        let split = diff?.layout == GD_Layout_split
        let restart = shownPath != path || split != self.split || selectable != self.selectable
        if restart {
            path = shownPath
            self.split = split
            self.selectable = selectable
            widest = 0
            hover = nil
            drag = nil
            pressedHunk = nil
            widen()
        }
        if !restart, same {
            // The rows on screen stay where they are, and show what the event says of them.
            redraw()
        } else {
            table.reloadData()
        }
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
        guard index >= 0, index < total else { return nil }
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
        show(index, in: cell)
        return cell
    }

    private func show(_ index: Int, in cell: DiffCell) {
        let shownRow = row(index)
        cell.show(shownRow, selectable: selectable, highlighted: highlighted(index, shownRow),
                  expandable: expandable, canExpand: canExpand) { [weak core] hunk, direction in
            core?.expand(hunk: hunk, direction: direction)
        }
        fit(DiffCell.width(of: shownRow, split: split, selectable: selectable))
    }

    /// Shows the rows on screen again, in the cells that show them.
    private func redraw() {
        let visible = table.rows(in: table.visibleRect)
        for index in visible.lowerBound ..< visible.upperBound {
            if let cell = table.view(atColumn: 0, row: index, makeIfNecessary: false) as? DiffCell {
                show(index, in: cell)
            }
        }
    }

    // ---- the gutter ----

    /// Whether the row's gutter is highlighted: under a drag, under the pointer, or of the hunk
    /// whose header is under the pointer.
    private func highlighted(_ index: Int, _ shownRow: gd_DiffRow?) -> Bool {
        if let drag { return (min(drag.start, drag.end) ... max(drag.start, drag.end)).contains(index) }
        guard let hover, let hovered = row(hover) else { return false }
        if hovered.kind == GD_DiffRowKind_hunk { return shownRow?.hunk == hovered.hunk }
        return index == hover
    }

    /// The action a click in the gutter of `shownRow` sends: the hunk's or the line's.
    private static func toggle(of shownRow: gd_DiffRow) -> gd_action_id {
        shownRow.kind == GD_DiffRowKind_hunk ? GD_ACTION_diff_hunk_toggleInclude : GD_ACTION_diff_line_toggleInclude
    }

    /// The commit the gutter's menu names, while the event offers that menu over a commit's diff.
    private var commitOfMenu: String? {
        shown?.can(GD_ACTION_commitDiff_gutter_contextMenu) == true ? commit : nil
    }

    /// Whether `point` of the table is in the gutter of its row, where the diff is selectable or a
    /// commit's whose gutter has a menu.
    fileprivate func inGutter(_ point: NSPoint) -> Bool {
        guard selectable || commitOfMenu != nil else { return false }
        let index = table.row(at: point)
        guard index >= 0, let cell = table.view(atColumn: 0, row: index, makeIfNecessary: false) as? DiffCell
        else { return false }
        return cell.inGutter(cell.convert(point, from: table).x)
    }

    /// The row whose gutter is at `point` of the table, if the row toggles and the event offers `action`,
    /// or its toggle where `action` is nil.
    private func gutterRow(at point: NSPoint, offering action: gd_action_id? = nil) -> Int? {
        let index = table.row(at: point)
        guard inGutter(point), let shown, let shownRow = row(index), shownRow.toggles != 0,
              shown.can(action ?? DiffList.toggle(of: shownRow))
        else { return nil }
        return index
    }

    /// Highlights the gutter under the pointer, at `point` of the table, or none where nil.
    fileprivate func hovered(_ point: NSPoint?) {
        let next = point.flatMap { gutterRow(at: $0) }
        guard next != hover else { return }
        hover = next
        redraw()
    }

    /// A press at `point` of the table: whether it starts a click or a drag in the gutter.
    fileprivate func pressed(_ point: NSPoint) -> Bool {
        guard let index = gutterRow(at: point), let shownRow = row(index) else { return false }
        if shownRow.kind == GD_DiffRowKind_hunk {
            pressedHunk = index
        } else {
            drag = (index, index)
            redraw()
        }
        return true
    }

    /// Whether a click or a drag in the gutter goes on.
    fileprivate var tracking: Bool {
        drag != nil || pressedHunk != nil
    }

    /// The pointer of a drag in the gutter at `point` of the table: the drag reaches the row there.
    fileprivate func dragged(_ point: NSPoint) {
        guard var current = drag, total > 0 else { return }
        let index = table.row(at: point)
        current.end = index >= 0 ? index : point.y < 0 ? 0 : total - 1
        guard current.end != drag?.end else { return }
        drag = current
        redraw()
    }

    /// The end of a click or a drag in the gutter, at `point` of the table.
    fileprivate func released(_ point: NSPoint) {
        if let current = drag, let path {
            drag = nil
            core?.send(lines: path, from: min(current.start, current.end) + 1, to: max(current.start, current.end) + 1,
                       gd_send_diff_line_toggleInclude)
            redraw()
        }
        if let index = pressedHunk, let path {
            pressedHunk = nil
            if table.row(at: point) == index, let shownRow = row(index) {
                core?.toggleInclude(hunk: shownRow.hunk, path: path)
            }
        }
    }

    /// A right click at `point` of the table: whether it asks for the menu of the gutter, of the
    /// rows of the drag that goes on or of the row clicked; over a commit's diff, of the row clicked.
    fileprivate func asksMenu(_ point: NSPoint) -> Bool {
        if let commit = commitOfMenu, let path {
            let index = table.row(at: point)
            guard index >= 0, inGutter(point) else { return false }
            core?.gutterMenu(commit: commit, path: path, from: index + 1, to: index + 1)
            return true
        }
        guard let index = gutterRow(at: point, offering: GD_ACTION_diff_gutter_contextMenu), let path else {
            return false
        }
        let rows = drag.map { (min($0.start, $0.end), max($0.start, $0.end)) } ?? (index, index)
        core?.send(lines: path, from: rows.0 + 1, to: rows.1 + 1, gd_send_diff_gutter_contextMenu)
        return true
    }
}

/// The table of a diff's rows, which hands what the mouse does in the gutter to its list.
private final class GutterTable: NSTableView {
    weak var gutter: DiffList?

    /// The gutter takes the mouse from the views of a row, but for the buttons of a hunk.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        if hit is NSButton { return hit }
        guard let superview, gutter?.inGutter(convert(point, from: superview)) == true else { return hit }
        return self
    }

    private func local(_ event: NSEvent) -> NSPoint {
        convert(event.locationInWindow, from: nil)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited,
                                                              .activeInKeyWindow, .inVisibleRect],
                                       owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        gutter?.hovered(local(event))
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        gutter?.hovered(nil)
    }

    override func mouseDown(with event: NSEvent) {
        if gutter?.pressed(local(event)) != true { super.mouseDown(with: event) }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let gutter, gutter.tracking else { return super.mouseDragged(with: event) }
        autoscroll(with: event)
        gutter.dragged(local(event))
    }

    override func mouseUp(with event: NSEvent) {
        guard let gutter, gutter.tracking else { return super.mouseUp(with: event) }
        gutter.released(local(event))
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        gutter?.asksMenu(local(event)) == true ? nil : super.menu(for: event)
    }
}

/// A row of a diff: the header of a hunk, with the buttons that show more lines around it in
/// the gutter, or a line with its numbers. In the split layout the old side is on the left and
/// the new on the right: a removed line on the left only, an added one on the right only, and a
/// line of context on both. A changed line is tinted, its numbers a shade more.
///
/// Where the diff is selectable, a narrow check column at the left edge of the gutter marks what
/// the next commit includes: a check on the accent colour for a line included and a hunk included
/// whole, a dash for a hunk included in part, nothing for what is left out, whose numbers are grey.
/// A row that doesn't toggle shows its mark faded; the mark of one that does has the help
/// `gd_Inclusion_text` words.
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
    /// The width of the check column of a selectable diff.
    private static let check: CGFloat = 18
    private static let addedLine = NSColor.systemGreen.withAlphaComponent(0.12)
    private static let addedGutter = NSColor.systemGreen.withAlphaComponent(0.22)
    private static let removedLine = NSColor.systemRed.withAlphaComponent(0.12)
    private static let removedGutter = NSColor.systemRed.withAlphaComponent(0.22)
    private static let excludedGutter = NSColor.systemGray.withAlphaComponent(0.16)
    private static let hunkFill = NSColor.systemBlue.withAlphaComponent(0.08)
    private static let highlightFill = NSColor.controlAccentColor.withAlphaComponent(0.18)
    private static let checkImage = DiffCell.image("checkmark")
    private static let someImage = DiffCell.image("minus")
    private let split: Bool
    private var isHunk = false
    /// The width of the check column: none where the diff is not selectable.
    private var checkWidth: CGFloat = 0
    private let oldGutter = Fill(nil)
    private let newGutter = Fill(nil)
    private let lineFill = Fill(nil)
    private let rightFill = Fill(nil)
    private let checkFill = Fill(nil)
    private let mark = NSImageView()
    /// The highlight of the gutter, and in the split layout of the new side's gutter.
    private let highlight = Fill(nil)
    private let rightHighlight = Fill(nil)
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
    /// The mark of the check column: on, mixed or off, nil for a row without one.
    private(set) var markState: NSControl.StateValue?
    /// The help of the mark, nil for a row that doesn't toggle.
    var markHelp: String? {
        mark.toolTip
    }

    init(split: Bool) {
        self.split = split
        super.init(frame: .zero)
        identifier = split ? DiffCell.splitId : DiffCell.id
        for number in [old, new] { number.alignment = .right }
        right.setAccessibilityIdentifier("diff.right")
        right.isHidden = !split
        mark.imageScaling = .scaleNone
        mark.contentTintColor = .white
        up.target = self
        up.action = #selector(expandUp)
        down.target = self
        down.action = #selector(expandDown)
        for part in [oldGutter, newGutter, lineFill, rightFill, highlight, rightHighlight, checkFill, mark, old, new,
                     line, right, up, down] as [NSView] {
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

    private static func image(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 9, weight: .bold))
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
    static func width(of row: gd_DiffRow?, split: Bool, selectable: Bool) -> CGFloat {
        let text = (line(of: row) as NSString).size(withAttributes: [.font: font]).width + 2 * pad
        return (selectable ? check : 0) + (split ? 2 * (number + text) : 2 * number + text)
    }

    /// The width of a side of the split layout.
    private var half: CGFloat {
        ((bounds.width - checkWidth - 2 * DiffCell.number) / 2).rounded(.down)
    }

    /// Whether `x` of the cell is in its gutter: the check column and the numbers of a line.
    func inGutter(_ x: CGFloat) -> Bool {
        let number = DiffCell.number
        guard split else { return x >= 0 && x < checkWidth + 2 * number }
        let newSide = checkWidth + number + half
        return (x >= 0 && x < checkWidth + number) || (x >= newSide && x < newSide + number)
    }

    /// Shows `row`; a row that could not be read is blank until the next event. The buttons of a
    /// hunk show where the diff has more lines around it, and are enabled where the event offers it.
    func show(_ row: gd_DiffRow?, selectable: Bool, highlighted: Bool, expandable: Bool, canExpand: Bool,
              expand: @escaping (UInt32, gd_Direction?) -> Void) {
        self.expand = expand
        hunk = row?.hunk ?? 0
        let kind = row?.kind
        isHunk = kind == GD_DiffRowKind_hunk
        checkWidth = selectable ? DiffCell.check : 0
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
        let inclusion = row.flatMap { optional($0.has_inclusion, $0.inclusion) }
        let excluded = (added || removed) && inclusion == GD_Inclusion_none
        let styled = DiffCell.styled(row)
        let none = NSAttributedString()
        if isHunk {
            for fill in [oldGutter, newGutter, lineFill, rightFill] { fill.color = DiffCell.hunkFill }
            line.attributedStringValue = styled
            right.attributedStringValue = none
        } else if split {
            line.attributedStringValue = added ? none : styled
            right.attributedStringValue = removed ? none : styled
            oldGutter.color = removed ? excluded ? DiffCell.excludedGutter : DiffCell.removedGutter : nil
            lineFill.color = removed ? DiffCell.removedLine : nil
            newGutter.color = added ? excluded ? DiffCell.excludedGutter : DiffCell.addedGutter : nil
            rightFill.color = added ? DiffCell.addedLine : nil
        } else {
            line.attributedStringValue = styled
            let gutter = excluded ? DiffCell.excludedGutter
                : added ? DiffCell.addedGutter : removed ? DiffCell.removedGutter : nil
            oldGutter.color = gutter
            newGutter.color = gutter
            lineFill.color = added ? DiffCell.addedLine : removed ? DiffCell.removedLine : nil
            rightFill.color = nil
        }
        showMark(selectable ? inclusion : nil, toggles: row?.toggles == 1)
        highlight.color = highlighted ? DiffCell.highlightFill : nil
        rightHighlight.color = highlighted && split ? DiffCell.highlightFill : nil
        needsLayout = true
    }

    /// The mark of `inclusion` in the check column, faded where the row doesn't toggle, and its help
    /// where it does: what it says and what a click does, the core's words of the case.
    private func showMark(_ inclusion: gd_Inclusion?, toggles: Bool) {
        mark.toolTip = toggles ? inclusion.map { text(gd_Inclusion_text($0)) } : nil
        let accent = NSColor.controlAccentColor.withAlphaComponent(toggles ? 1 : 0.4)
        switch inclusion {
        case GD_Inclusion_all?:
            markState = .on
            checkFill.color = accent
            mark.image = DiffCell.checkImage
        case GD_Inclusion_some?:
            markState = .mixed
            checkFill.color = accent
            mark.image = DiffCell.someImage
        case GD_Inclusion_none?:
            markState = .off
            checkFill.color = nil
            mark.image = nil
        default:
            markState = nil
            checkFill.color = nil
            mark.image = nil
        }
    }

    override func layout() {
        super.layout()
        let (width, height, number, pad) = (bounds.width, bounds.height, DiffCell.number, DiffCell.pad)
        let check = checkWidth
        let y = ((height - DiffCell.lineHeight) / 2).rounded()
        func place(_ text: NSTextField, at x: CGFloat, width: CGFloat) {
            text.frame = NSRect(x: x, y: y, width: max(0, width), height: DiffCell.lineHeight)
        }
        checkFill.frame = NSRect(x: 0, y: 0, width: check, height: height)
        mark.frame = checkFill.frame
        if split {
            let half = half
            oldGutter.frame = NSRect(x: check, y: 0, width: number, height: height)
            lineFill.frame = NSRect(x: check + number, y: 0, width: half, height: height)
            newGutter.frame = NSRect(x: check + number + half, y: 0, width: number, height: height)
            rightFill.frame = NSRect(x: check + 2 * number + half, y: 0, width: width - check - 2 * number - half,
                                     height: height)
            highlight.frame = NSRect(x: 0, y: 0, width: check + number, height: height)
            rightHighlight.frame = newGutter.frame
            place(old, at: check, width: number - 8)
            place(new, at: check + number + half, width: number - 8)
            place(right, at: check + 2 * number + half + pad, width: width - check - 2 * number - half - 2 * pad)
            // The header of a hunk runs across both sides.
            place(line, at: check + number + pad, width: (isHunk ? width - check - number : half) - 2 * pad)
        } else {
            oldGutter.frame = NSRect(x: check, y: 0, width: number, height: height)
            newGutter.frame = NSRect(x: check + number, y: 0, width: number, height: height)
            lineFill.frame = NSRect(x: check + 2 * number, y: 0, width: width - check - 2 * number, height: height)
            rightFill.frame = .zero
            highlight.frame = NSRect(x: 0, y: 0, width: check + 2 * number, height: height)
            rightHighlight.frame = .zero
            place(old, at: check, width: number - 8)
            place(new, at: check + number, width: number - 8)
            place(line, at: check + 2 * number + pad, width: width - check - 2 * number - 2 * pad)
        }
        // The buttons of a hunk sit in the middle of the gutter, where its numbers would be.
        let gutter = check + (split ? number : 2 * number) / 2
        up.frame = NSRect(x: gutter - 23, y: 0, width: 22, height: height)
        down.frame = NSRect(x: gutter + 1, y: 0, width: 22, height: height)
    }

    @objc private func expandUp() {
        expand(hunk, GD_Direction_up)
    }

    @objc private func expandDown() {
        expand(hunk, GD_Direction_down)
    }
}
