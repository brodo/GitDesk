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

/// A side of a row of a diff: the old file's or the new file's. A row of the unified layout is one
/// line, whose gutter is the old side's.
enum DiffSide {
    case old, new
}

/// The rows of a diff in a table that makes views for the rows on screen only. It knows how
/// many rows the diff has and holds what it read them from: the first rows are of the event,
/// the others of the ranges `Core.diffRows` or `Core.diffPairs` returns when their row scrolls
/// into view. The diff's `layout` says whether a row is one line, or a pair of the core's: the
/// line of the old file beside the line of the new one, or a hunk's header across both. The
/// table is as wide as the widest row drawn so far, and scrolls sideways when that is wider than
/// the view.
///
/// Where the diff is `selectable`, the gutter of a line that `toggles` takes the gestures of the
/// next commit's lines, each while the event offers its action: a click on a line or a drag over
/// rows sends `diff.line.toggleInclude` with the rows, a click on a hunk's header
/// `diff.hunk.toggleInclude`, and a right click `diff.gutter.contextMenu`. Each line names its
/// own row of the unified rows, so a click in a side's gutter of a pair names that side's line,
/// and a drag the rows from where it starts to the line of the side the pointer is over. The
/// lines under the pointer or the drag are highlighted. Over the diff of a commit's file, a right
/// click in the gutter of a line sends `commitDiff.gutter.contextMenu` with the commit and its
/// row, while the event offers it. A new event of the same file redraws the rows on screen where
/// they are.
///
/// The text of the lines is selected whole lines at a time, on the side a click is on in the
/// split layout: a click on a line's text sends `diff.text.select` with that line, a drag the
/// lines from where it starts to the line under the pointer, and a click with Shift the lines
/// from where the last selection started. The rows the core says are `selected` are tinted with
/// the selection's colour. Edit › Copy and Select All, ⌘C and ⌘A, send `diff.copy` and
/// `diff.text.selectAll` of the side last clicked while the diff has the focus, and a right click
/// on the text `diff.text.contextMenu`, each while the event offers it.
final class DiffList: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let scroll = NSScrollView()
    private let table = GutterTable()
    private let column = NSTableColumn(identifier: .init("line"))
    weak var core: Core?
    /// How many rows of the event's list the table has, and how many rows the unified layout has,
    /// which a drag names.
    private var total = 0
    /// The row after the last hunk, which the table has after those of the list, where lines are
    /// hidden below it.
    private var end: gd_DiffRow?
    private var lineCount: UInt32 = 0
    /// The event whose first rows are shown, and those rows: of the unified layout, or the pairs
    /// of the split one.
    private var shown: Shown?
    private var first: UnsafeBufferPointer<gd_DiffRow> = list(nil, 0)
    private var firstPairs: UnsafeBufferPointer<gd_DiffPair> = list(nil, 0)
    /// The ranges read since, by the index of their first row.
    private var ranges: [Int: ListRange] = [:]
    /// Whether the event offers to grow a hunk; each header says which controls it has.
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
    /// The side of a row whose gutter is under the pointer, and the first and the last row of a
    /// drag in the gutter, as the unified rows number them.
    private var hover: Place?
    private var drag: (start: UInt32, end: UInt32)?
    /// The header of a hunk pressed in its gutter, whose click sends when the mouse goes up on it.
    private var pressedHunk: Int?
    /// The lines of the text selected last: the side, nil in the unified layout, the line it
    /// started on and the one it reached. While `selecting`, a drag over the text goes on.
    private var textLines: (side: DiffSide?, anchor: TextEnd, end: TextEnd)?
    fileprivate private(set) var selecting = false
    /// The side of the text clicked last in the split layout, whose lines Select All selects.
    private var textSide: DiffSide = .old
    /// How many rows are read at once.
    private static let chunk = 200

    /// A side of the row at `index` of the table.
    private struct Place: Equatable {
        let index: Int
        let side: DiffSide
    }

    /// A line of the text, by its row of the unified rows, and how many bytes its text has: where
    /// a selection of whole lines ends on it.
    private struct TextEnd: Equatable {
        let row: UInt32
        let length: UInt32

        init(_ line: gd_DiffRow) {
            row = line.row
            length = UInt32(line.text.map { strlen($0) } ?? 0)
        }
    }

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
        let split = diff?.layout == GD_Layout_split
        let count = Int((split ? diff?.pairs.total : diff?.lines.total) ?? 0)
        let shownEnd = diff.flatMap { optional($0.has_end, $0.end) }
        let same = count == total && (shownEnd == nil) == (end == nil)
        total = count
        end = shownEnd
        lineCount = diff?.lines.total ?? 0
        first = diff.map { list($0.lines.items, $0.lines.items_len) } ?? list(nil, 0)
        firstPairs = diff.map { list($0.pairs.items, $0.pairs.items_len) } ?? list(nil, 0)
        ranges = [:]
        canExpand = shown.can(GD_ACTION_diff_expand)
        let selectable = diff?.selectable == 1
        let restart = shownPath != path || split != self.split || selectable != self.selectable
        if restart {
            path = shownPath
            self.split = split
            self.selectable = selectable
            widest = 0
            hover = nil
            drag = nil
            pressedHunk = nil
            textLines = nil
            selecting = false
            textSide = .old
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
        total + (end == nil ? 0 : 1)
    }

    /// The item at `index` of the table, of `first` or read with its neighbours by `items` if the
    /// event didn't carry it.
    private func item<T>(_ index: Int, _ first: UnsafeBufferPointer<T>,
                         _ items: (UnsafePointer<gd_range>?) -> UnsafePointer<T>?) -> T? {
        guard index >= 0, index < total else { return nil }
        if index < first.count { return first[index] }
        let offset = index / DiffList.chunk * DiffList.chunk
        if ranges[offset] == nil {
            ranges[offset] = split ? core?.diffPairs(offset: offset, limit: DiffList.chunk)
                : core?.diffRows(offset: offset, limit: DiffList.chunk)
        }
        guard let range = ranges[offset] else { return nil }
        let read = list(items(range.c), range.c.pointee.items_len)
        return index - offset < read.count ? read[index - offset] : nil
    }

    /// The row at `index` of the unified layout.
    private func row(_ index: Int) -> gd_DiffRow? {
        item(index, first) { gd_items_diffLines($0) }
    }

    /// The pair at `index` of the split layout.
    private func pair(_ index: Int) -> gd_DiffPair? {
        item(index, firstPairs) { gd_items_diffPairs($0) }
    }

    /// The line `side` of the row at `index` shows: in the split layout the header of a hunk on
    /// either side, and nil on a side that has no line.
    private func line(_ index: Int, _ side: DiffSide) -> gd_DiffRow? {
        guard split else { return row(index) }
        guard let pair = pair(index) else { return nil }
        if let header = optional(pair.has_header, pair.header) { return header }
        return side == .old ? optional(pair.has_left, pair.left) : optional(pair.has_right, pair.right)
    }

    func tableView(_: NSTableView, viewFor _: NSTableColumn?, row index: Int) -> NSView? {
        let id = split ? DiffCell.splitId : DiffCell.id
        let cell = table.makeView(withIdentifier: id, owner: nil) as? DiffCell ?? DiffCell(split: split)
        show(index, in: cell)
        return cell
    }

    private func show(_ index: Int, in cell: DiffCell) {
        let expand: (UInt32, gd_Direction?) -> Void = { [weak core] hunk, direction in
            core?.expand(hunk: hunk, direction: direction)
        }
        let highlighted = (old: highlighted(index, .old), new: highlighted(index, .new))
        cell.focused = focused
        if index == total, let end {
            // The row after the last hunk, drawn as a hunk's header without text in either layout.
            var header = gd_DiffPair()
            header.has_header = 1
            header.header = end
            if split {
                cell.show(pair: header, selectable: selectable, highlighted: highlighted, canExpand: canExpand,
                          expand: expand)
            } else {
                cell.show(row: end, selectable: selectable, highlighted: false, canExpand: canExpand, expand: expand)
            }
        } else if split {
            let shownPair = pair(index)
            cell.show(pair: shownPair, selectable: selectable, highlighted: highlighted, canExpand: canExpand,
                      expand: expand)
            fit(DiffCell.width(of: shownPair, selectable: selectable))
        } else {
            let shownRow = row(index)
            cell.show(row: shownRow, selectable: selectable, highlighted: highlighted.old, canExpand: canExpand,
                      expand: expand)
            fit(DiffCell.width(of: shownRow, selectable: selectable))
        }
    }

    /// Whether the diff has the focus, in the key window: its selected text is tinted with the
    /// selection's colour, and in the unemphasized one otherwise.
    private var focused: Bool {
        guard let window = table.window else { return false }
        return window.isKeyWindow && window.firstResponder === table
    }

    /// Shows the rows on screen again, in the cells that show them.
    fileprivate func redraw() {
        let visible = table.rows(in: table.visibleRect)
        for index in visible.lowerBound ..< visible.upperBound {
            if let cell = table.view(atColumn: 0, row: index, makeIfNecessary: false) as? DiffCell {
                show(index, in: cell)
            }
        }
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
    private static func toggle(of shownLine: gd_DiffRow) -> gd_action_id {
        shownLine.kind == GD_DiffRowKind_hunk ? GD_ACTION_diff_hunk_toggleInclude : GD_ACTION_diff_line_toggleInclude
    }

    /// The commit the gutter's menu names, while the event offers that menu over a commit's diff.
    private var commitOfMenu: String? {
        shown?.can(GD_ACTION_commitDiff_gutter_contextMenu) == true ? commit : nil
    }

    /// The side of the row whose gutter is at `point` of the table, where the diff is selectable
    /// or a commit's whose gutter has a menu.
    private func gutter(at point: NSPoint) -> Place? {
        guard selectable || commitOfMenu != nil else { return nil }
        let index = table.row(at: point)
        guard index >= 0, let cell = table.view(atColumn: 0, row: index, makeIfNecessary: false) as? DiffCell,
              let side = cell.gutterSide(cell.convert(point, from: table).x)
        else { return nil }
        return Place(index: index, side: side)
    }

    /// Whether `point` of the table is in the gutter of a side of its row.
    fileprivate func inGutter(_ point: NSPoint) -> Bool {
        gutter(at: point) != nil
    }

    /// The side whose gutter is at `point` of the table and its line, if the line toggles and the
    /// event offers `action`, or its toggle where `action` is nil.
    private func gutterLine(at point: NSPoint, offering action: gd_action_id? = nil) -> (Place, gd_DiffRow)? {
        guard let place = gutter(at: point), let shown, let shownLine = line(place.index, place.side),
              shownLine.toggles != 0, shown.can(action ?? DiffList.toggle(of: shownLine))
        else { return nil }
        return (place, shownLine)
    }

    /// Highlights the gutter under the pointer, at `point` of the table, or none where nil.
    fileprivate func hovered(_ point: NSPoint?) {
        let next = point.flatMap { gutterLine(at: $0)?.0 }
        guard next != hover else { return }
        hover = next
        redraw()
    }

    /// A press at `point` of the table: whether it starts a click or a drag in the gutter.
    fileprivate func pressed(_ point: NSPoint) -> Bool {
        guard let (place, shownLine) = gutterLine(at: point) else { return false }
        if shownLine.kind == GD_DiffRowKind_hunk {
            pressedHunk = place.index
        } else {
            drag = (shownLine.row, shownLine.row)
            redraw()
        }
        return true
    }

    /// Whether a click or a drag in the gutter goes on.
    fileprivate var tracking: Bool {
        drag != nil || pressedHunk != nil
    }

    /// The pointer of a drag in the gutter at `point` of the table: the drag reaches the line of
    /// the side under it, or the other side's where that side has none.
    fileprivate func dragged(_ point: NSPoint) {
        guard var current = drag, total > 0 else { return }
        let index = table.row(at: point)
        if index >= 0 {
            let cell = table.view(atColumn: 0, row: index, makeIfNecessary: false) as? DiffCell
            let side = cell?.side(cell?.convert(point, from: table).x ?? 0) ?? .old
            guard let reached = line(index, side) ?? line(index, side == .old ? .new : .old) else { return }
            current.end = reached.row
        } else {
            current.end = point.y < 0 ? 1 : lineCount
        }
        guard current.end != drag?.end else { return }
        drag = current
        redraw()
    }

    /// The end of a click or a drag in the gutter, at `point` of the table.
    fileprivate func released(_ point: NSPoint) {
        if let current = drag, let path {
            drag = nil
            let (from, to) = (min(current.start, current.end), max(current.start, current.end))
            core?.send(lines: path, from: Int(from), to: Int(to), gd_send_diff_line_toggleInclude)
            redraw()
        }
        if let index = pressedHunk, let path {
            pressedHunk = nil
            if table.row(at: point) == index, let header = line(index, .old) {
                core?.toggleInclude(hunk: header.hunk, path: path)
            }
        }
    }

    /// A right click at `point` of the table: whether it asks for the menu of the gutter, of the
    /// rows of the drag that goes on or of the line clicked; over a commit's diff, of the line
    /// clicked, or of the other side's line beside a side without one.
    fileprivate func asksMenu(_ point: NSPoint) -> Bool {
        if let commit = commitOfMenu, let path {
            // The menu is the commit's: on a side without a line it names the other side's.
            guard let place = gutter(at: point),
                  let clicked = line(place.index, place.side) ?? line(place.index, place.side == .old ? .new : .old)
            else { return false }
            core?.gutterMenu(commit: commit, path: path, from: Int(clicked.row), to: Int(clicked.row))
            return true
        }
        guard let (_, clicked) = gutterLine(at: point, offering: GD_ACTION_diff_gutter_contextMenu), let path else {
            return false
        }
        let rows = drag.map { (min($0.start, $0.end), max($0.start, $0.end)) } ?? (clicked.row, clicked.row)
        core?.send(lines: path, from: Int(rows.0), to: Int(rows.1), gd_send_diff_gutter_contextMenu)
        return true
    }

    // ---- the text ----

    /// The side of the text at `point` of the table, and its line there, or the other side's line
    /// beside a side without one; nil off the rows.
    private func textLine(at point: NSPoint) -> (DiffSide, gd_DiffRow)? {
        let index = table.row(at: point)
        guard index >= 0 else { return nil }
        let cell = table.view(atColumn: 0, row: index, makeIfNecessary: false) as? DiffCell
        let side = cell?.side(cell?.convert(point, from: table).x ?? 0) ?? .old
        guard let shownLine = line(index, side) ?? line(index, side == .old ? .new : .old) else { return nil }
        return (side, shownLine)
    }

    /// A press at `point` of the table, off the gutter: whether it starts a selection of the text,
    /// of its line, or with `extending` of the lines from where the last selection started.
    fileprivate func pressedText(_ point: NSPoint, extending: Bool) -> Bool {
        guard shown?.can(GD_ACTION_diff_text_select) == true, let (side, clicked) = textLine(at: point) else {
            return false
        }
        if extending, let last = textLines {
            textLines = (last.side, last.anchor, TextEnd(clicked))
        } else {
            textSide = side
            textLines = (split ? side : nil, TextEnd(clicked), TextEnd(clicked))
        }
        selecting = true
        selectLines()
        return true
    }

    /// The pointer of a drag over the text at `point` of the table: the selection reaches the line
    /// under it, the first line above the rows and the last below them.
    fileprivate func draggedText(_ point: NSPoint) {
        guard let current = textLines else { return }
        let reached: TextEnd
        if let (_, line) = textLine(at: point) {
            reached = TextEnd(line)
        } else if total > 0, let edge = point.y < 0 ? line(0, .old) : lastLine() {
            reached = TextEnd(edge)
        } else {
            return
        }
        guard reached != current.end else { return }
        textLines = (current.side, current.anchor, reached)
        selectLines()
    }

    /// The line of the last row of the table, either side's.
    private func lastLine() -> gd_DiffRow? {
        line(total - 1, .new) ?? line(total - 1, .old)
    }

    /// The end of a click or a drag over the text.
    fileprivate func releasedText() {
        selecting = false
    }

    /// Sends the lines of `textLines` as the text selected: from the start of the first to the
    /// end of the last.
    private func selectLines() {
        guard let lines = textLines else { return }
        let (first, last) = lines.anchor.row <= lines.end.row ? (lines.anchor, lines.end) : (lines.end, lines.anchor)
        core?.selectText(side: lines.side.map(DiffList.cSide), start: gd_TextPlace(row: first.row, offset: 0),
                         end: gd_TextPlace(row: last.row, offset: last.length))
    }

    private static func cSide(_ side: DiffSide) -> gd_DiffSide {
        side == .old ? GD_DiffSide_old : GD_DiffSide_new
    }

    /// The side Select All and the menu of the text are of: the one clicked last in the split
    /// layout, none in the unified one.
    private var sideOfText: gd_DiffSide? {
        split ? DiffList.cSide(textSide) : nil
    }

    /// A right click at `point` of the table, off the gutter: whether it asks for the menu of the
    /// text, of the side clicked.
    fileprivate func asksTextMenu(_ point: NSPoint) -> Bool {
        guard shown?.can(GD_ACTION_diff_text_contextMenu) == true, let (side, _) = textLine(at: point) else {
            return false
        }
        textSide = side
        core?.send(side: sideOfText, gd_send_diff_text_contextMenu)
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

    /// Edit › Select All: every line of the side clicked last.
    fileprivate func selectAllText() {
        core?.send(side: sideOfText, gd_send_diff_text_selectAll)
    }
}

/// The table of a diff's rows, which hands what the mouse does in the gutter to its list.
private final class GutterTable: NSTableView {
    weak var gutter: DiffList?

    /// The gutter, and the text where it can be selected, take the mouse from the views of a row,
    /// but for the buttons of a hunk.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        if hit is NSButton { return hit }
        guard let superview, let gutter, hit != nil,
              gutter.inGutter(convert(point, from: superview)) || gutter.can(GD_ACTION_diff_text_select)
        else { return hit }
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

    /// A press in the gutter clicks or drags there; one on the text selects it, and the diff takes
    /// the focus, as a text view does.
    override func mouseDown(with event: NSEvent) {
        guard let gutter else { return super.mouseDown(with: event) }
        let point = local(event)
        if gutter.pressed(point) { return }
        if gutter.pressedText(point, extending: event.modifierFlags.contains(.shift)) {
            window?.makeFirstResponder(self)
            return
        }
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let gutter else { return super.mouseDragged(with: event) }
        if gutter.tracking {
            autoscroll(with: event)
            gutter.dragged(local(event))
        } else if gutter.selecting {
            autoscroll(with: event)
            gutter.draggedText(local(event))
        } else {
            super.mouseDragged(with: event)
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard let gutter else { return super.mouseUp(with: event) }
        if gutter.tracking {
            gutter.released(local(event))
        } else if gutter.selecting {
            gutter.releasedText()
        } else {
            super.mouseUp(with: event)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let gutter else { return super.menu(for: event) }
        let point = local(event)
        return gutter.asksMenu(point) || gutter.asksTextMenu(point) ? nil : super.menu(for: event)
    }

    // ---- Edit › Copy and Select All, while the diff has the focus ----

    @objc func copy(_: Any?) {
        gutter?.copyText()
    }

    override func selectAll(_: Any?) {
        gutter?.selectAllText()
    }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        switch item.action {
        case #selector(copy(_:)): gutter?.can(GD_ACTION_diff_copy) == true
        case #selector(selectAll(_:)): gutter?.can(GD_ACTION_diff_text_selectAll) == true
        default: super.validateUserInterfaceItem(item)
        }
    }

    /// The selected text is tinted again once the window has given the focus or taken it.
    override func becomeFirstResponder() -> Bool {
        DispatchQueue.main.async { [weak self] in self?.gutter?.redraw() }
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        DispatchQueue.main.async { [weak self] in self?.gutter?.redraw() }
        return super.resignFirstResponder()
    }
}

/// A row of a diff: the header of a hunk, with the controls of the lines hidden above it in the
/// gutter before its text, the row after the last hunk, with the control of those below it, or a
/// line with its numbers. In the split layout a row is a pair of the core's: the
/// old side on the left and the new on the right, each with its gutter of a check column and its
/// line number, a removed line on the left beside the added line that replaces it, a line of
/// context on both, and a side without a line left blank. A changed line is tinted, its numbers a
/// shade more, and the part of it that changed against the line it is paired with more again.
///
/// Where the diff is selectable, a narrow check column at the left edge of a side's gutter marks
/// what the next commit includes: a check on the accent colour for a line included and a hunk
/// included whole, a dash for a hunk included in part, nothing for what is left out, whose
/// numbers are grey. A line that doesn't toggle shows its mark faded; the mark of one that does
/// has the help `gd_Inclusion_text` words.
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
    private static let addedPart = NSColor.systemGreen.withAlphaComponent(0.3)
    private static let removedLine = NSColor.systemRed.withAlphaComponent(0.12)
    private static let removedGutter = NSColor.systemRed.withAlphaComponent(0.22)
    private static let removedPart = NSColor.systemRed.withAlphaComponent(0.3)
    private static let excludedGutter = NSColor.systemGray.withAlphaComponent(0.16)
    private static let hunkFill = NSColor.systemBlue.withAlphaComponent(0.08)
    private static let highlightFill = NSColor.controlAccentColor.withAlphaComponent(0.18)
    private static let checkImage = DiffCell.image("checkmark")
    private static let someImage = DiffCell.image("minus")
    private let split: Bool
    /// Whether the diff has the focus: its selected text is tinted with the selection's colour, or
    /// the unemphasized one, as a text view tints it.
    var focused = false
    /// Whether the text of the old side, or of the row in the unified layout, and of the new side
    /// is tinted as selected.
    private var selectedSides = (old: false, new: false)
    private var isHunk = false
    /// The width of the check column: none where the diff is not selectable.
    private var checkWidth: CGFloat = 0
    private let oldGutter = Fill(nil)
    private let newGutter = Fill(nil)
    private let lineFill = Fill(nil)
    private let rightFill = Fill(nil)
    /// The check column of the old side, or of the row in the unified layout, and its mark; then
    /// those of the new side in the split layout.
    private let checkFill = Fill(nil)
    private let mark = NSImageView()
    private let rightCheckFill = Fill(nil)
    private let rightMark = NSImageView()
    /// The highlight of the gutter, and in the split layout of the new side's gutter.
    private let highlight = Fill(nil)
    private let rightHighlight = Fill(nil)
    private let old = DiffCell.field(DiffCell.numberFont)
    private let new = DiffCell.field(DiffCell.numberFont)
    /// The line, or in the split layout its old side.
    private let line = DiffCell.field(DiffCell.font)
    /// The new side of the line in the split layout.
    private let right = DiffCell.field(DiffCell.font)
    /// The controls of a hunk's header and of the row after the last hunk (`HunkExpansion`): grow the
    /// hunk up, grow the hunk above down, and show all the lines between the two.
    private let up = DiffCell.button("arrow.up.to.line", help: GD_TEXT_expand_up)
    private let down = DiffCell.button("arrow.down.to.line", help: GD_TEXT_expand_down)
    private let all = DiffCell.button("arrow.up.and.line.horizontal.and.arrow.down", help: GD_TEXT_expand_all)
    /// The controls the row shows, in their order from the leading edge of the gutter.
    private var controls: [NSButton] = []
    /// The hunk the controls that grow up name, and the one the control that grows down names.
    private var hunk: UInt32 = 0
    private var above: UInt32 = 0
    private var expand: (UInt32, gd_Direction?) -> Void = { _, _ in }
    /// The marks of the check columns of the old side and the new: on, mixed or off, nil for a side
    /// without one.
    private var markStates: (old: NSControl.StateValue?, new: NSControl.StateValue?) = (nil, nil)

    /// The mark of the check column of `side`.
    func markState(_ side: DiffSide) -> NSControl.StateValue? {
        side == .old ? markStates.old : markStates.new
    }

    /// The help of the mark of `side`, nil for a line that doesn't toggle.
    func markHelp(_ side: DiffSide) -> String? {
        side == .old ? mark.toolTip : rightMark.toolTip
    }

    init(split: Bool) {
        self.split = split
        super.init(frame: .zero)
        identifier = split ? DiffCell.splitId : DiffCell.id
        for number in [old, new] { number.alignment = .right }
        right.setAccessibilityIdentifier("diff.right")
        right.isHidden = !split
        for image in [mark, rightMark] {
            image.imageScaling = .scaleNone
            image.contentTintColor = .white
        }
        up.target = self
        up.action = #selector(expandUp)
        down.target = self
        down.action = #selector(expandDown)
        all.target = self
        all.action = #selector(expandUp)
        for part in [oldGutter, newGutter, lineFill, rightFill, highlight, rightHighlight, checkFill, mark,
                     rightCheckFill, rightMark, old, new, line, right, up, down, all] as [NSView] {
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

    /// The sign of `row` as a side shows it before the line.
    private static func sign(of row: gd_DiffRow?) -> String {
        switch row?.kind {
        case GD_DiffRowKind_added?: "+ "
        case GD_DiffRowKind_removed?: "- "
        case GD_DiffRowKind_hunk?: ""
        default: "  "
        }
    }

    /// The text of `row` as a side shows it: the sign, the line and the mark of a missing line break.
    private static func line(of row: gd_DiffRow?) -> String {
        sign(of: row) + text(row?.text) + (row?.noNewline == 1 ? "  ⏎̸" : "")
    }

    /// The text of `row` with its sign in the colour of its kind, and the part that changed tinted.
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
        if let row, let part = changed(row) {
            let tint = kind == GD_DiffRowKind_added ? addedPart : removedPart
            string.addAttribute(.backgroundColor, value: tint, range: part)
        }
        return string
    }

    /// Where the part of `row` that changed is in the text a side shows, from the core's bytes of
    /// the line, which start a character each.
    private static func changed(_ row: gd_DiffRow) -> NSRange? {
        guard let part = optional(row.has_changed, row.changed), let start = row.text else { return nil }
        let bytes = UnsafeBufferPointer(start: UnsafeRawPointer(start).assumingMemoryBound(to: UInt8.self),
                                        count: Int(part.end))
        let before = String(decoding: bytes[..<Int(part.start)], as: UTF8.self).utf16.count
        let length = String(decoding: bytes[Int(part.start)...], as: UTF8.self).utf16.count
        return NSRange(location: sign(of: row).utf16.count + before, length: length)
    }

    /// How wide `row` has to be to show its text.
    private static func textWidth(_ row: gd_DiffRow?) -> CGFloat {
        (line(of: row) as NSString).size(withAttributes: [.font: font]).width + 2 * pad
    }

    /// How wide a row of the unified layout has to be to show all of the text of `row`.
    static func width(of row: gd_DiffRow?, selectable: Bool) -> CGFloat {
        (selectable ? check : 0) + 2 * number + textWidth(row)
    }

    /// How wide a row of the split layout has to be to show all of the text of both sides of `pair`.
    static func width(of pair: gd_DiffPair?, selectable: Bool) -> CGFloat {
        let side = (selectable ? check : 0) + number
        guard let pair else { return 0 }
        if let header = optional(pair.has_header, pair.header) { return side + textWidth(header) }
        let left = optional(pair.has_left, pair.left).map(textWidth) ?? 0
        let right = optional(pair.has_right, pair.right).map(textWidth) ?? 0
        return 2 * (side + max(left, right))
    }

    /// The width of a side's gutter: its check column and its numbers.
    private var sideGutter: CGFloat {
        checkWidth + DiffCell.number
    }

    /// The width of the text of a side of the split layout.
    private var half: CGFloat {
        ((bounds.width - 2 * sideGutter) / 2).rounded(.down)
    }

    /// Where the new side of the split layout starts.
    private var newSide: CGFloat {
        sideGutter + half
    }

    /// The side whose gutter `x` of the cell is in: of the check column and the numbers of a side,
    /// or of the row in the unified layout, which has the old side's alone.
    func gutterSide(_ x: CGFloat) -> DiffSide? {
        guard split else { return x >= 0 && x < checkWidth + 2 * DiffCell.number ? .old : nil }
        if x >= 0, x < sideGutter { return .old }
        if x >= newSide, x < newSide + sideGutter { return .new }
        return nil
    }

    /// The side `x` of the cell is on, in its gutter or its text.
    func side(_ x: CGFloat) -> DiffSide {
        split && x >= newSide ? .new : .old
    }

    /// A point of the cell's gutter of `side`, near its leading edge.
    func gutterX(_ side: DiffSide) -> CGFloat {
        (split && side == .new ? newSide : 0) + 4
    }

    /// A point of the cell's text of `side`, near its leading edge.
    func textX(_ side: DiffSide) -> CGFloat {
        (split ? (side == .new ? newSide : 0) + sideGutter : checkWidth + 2 * DiffCell.number) + DiffCell.pad
    }

    /// Whether the text of `side` is tinted as selected.
    func selected(_ side: DiffSide) -> Bool {
        side == .old ? selectedSides.old : selectedSides.new
    }

    /// Shows the controls of a hunk's header or of the row after the last hunk, or none for a line,
    /// and keeps the hunks they name: those its `expansion` says, as GitHub Desktop has them, the
    /// one that grows the hunk above down before the one that grows this one up, enabled where the
    /// event offers it.
    private func showHunk(_ row: gd_DiffRow?, canExpand: Bool, expand: @escaping (UInt32, gd_Direction?) -> Void) {
        self.expand = expand
        hunk = row?.hunk ?? 0
        above = row?.above ?? 0
        isHunk = row?.kind == GD_DiffRowKind_hunk
        controls = switch row?.expansion {
        case GD_HunkExpansion_up?: [up]
        case GD_HunkExpansion_down?: [down]
        case GD_HunkExpansion_both?: [down, up]
        case GD_HunkExpansion_short?: [all]
        default: []
        }
        for button in [up, down, all] {
            button.isHidden = !controls.contains(button)
            button.isEnabled = canExpand
        }
        up.setAccessibilityIdentifier("expand.up:\(hunk)")
        down.setAccessibilityIdentifier("expand.down:\(above)")
        all.setAccessibilityIdentifier("expand.all:\(hunk)")
    }

    /// The number of `row` on a side, `oldLine` or `newLine`, coloured by its kind.
    private static func showNumber(_ field: NSTextField, _ row: gd_DiffRow?, _ value: (gd_DiffRow) -> UInt32?) {
        field.stringValue = row.flatMap(value).map(String.init) ?? ""
        let changed = row?.kind == GD_DiffRowKind_added || row?.kind == GD_DiffRowKind_removed
        field.textColor = changed ? .secondaryLabelColor : .tertiaryLabelColor
    }

    /// The tint of the gutter of `row`: of its kind, or grey where the next commit leaves it out.
    private static func gutterTint(_ row: gd_DiffRow?) -> NSColor? {
        let added = row?.kind == GD_DiffRowKind_added
        let removed = row?.kind == GD_DiffRowKind_removed
        let inclusion = row.flatMap { optional($0.has_inclusion, $0.inclusion) }
        if (added || removed) && inclusion == GD_Inclusion_none { return excludedGutter }
        return added ? addedGutter : removed ? removedGutter : nil
    }

    /// The tint of the text of `row`, of its kind, or the selection's where the row is selected;
    /// `otherwise` for a row of neither kind.
    private func lineTint(_ row: gd_DiffRow?, otherwise: NSColor? = nil) -> NSColor? {
        if row?.has_selected == 1 {
            return focused ? .selectedTextBackgroundColor : .unemphasizedSelectedTextBackgroundColor
        }
        switch row?.kind {
        case GD_DiffRowKind_added?: return DiffCell.addedLine
        case GD_DiffRowKind_removed?: return DiffCell.removedLine
        default: return otherwise
        }
    }

    /// Shows `row` of the unified layout; a row that could not be read is blank until the next
    /// event. The buttons of a hunk show the ways its header says it grows, and are enabled where
    /// the event offers it.
    func show(row: gd_DiffRow?, selectable: Bool, highlighted: Bool, canExpand: Bool,
              expand: @escaping (UInt32, gd_Direction?) -> Void) {
        showHunk(row, canExpand: canExpand, expand: expand)
        checkWidth = selectable ? DiffCell.check : 0
        DiffCell.showNumber(old, row) { optional($0.has_oldLine, $0.oldLine) }
        DiffCell.showNumber(new, row) { optional($0.has_newLine, $0.newLine) }
        line.attributedStringValue = DiffCell.styled(row)
        right.attributedStringValue = NSAttributedString()
        if isHunk {
            for fill in [oldGutter, newGutter] { fill.color = DiffCell.hunkFill }
            lineFill.color = lineTint(row, otherwise: DiffCell.hunkFill)
        } else {
            oldGutter.color = DiffCell.gutterTint(row)
            newGutter.color = oldGutter.color
            lineFill.color = lineTint(row)
        }
        rightFill.color = nil
        selectedSides = (row?.has_selected == 1, false)
        markStates = (showMark(selectable ? row : nil, on: (checkFill, mark)), nil)
        _ = showMark(nil, on: (rightCheckFill, rightMark))
        tintUnmarkedHeader()
        highlight.color = highlighted ? DiffCell.highlightFill : nil
        rightHighlight.color = nil
        needsLayout = true
    }

    /// Shows `pair` of the split layout, as `show(row:)` shows a row: the header of a hunk across
    /// both sides, or the line of the old file beside the line of the new one, either side blank
    /// where it has none, each side's gutter highlighted as `highlighted` says.
    func show(pair: gd_DiffPair?, selectable: Bool, highlighted: (old: Bool, new: Bool), canExpand: Bool,
              expand: @escaping (UInt32, gd_Direction?) -> Void) {
        let header = pair.flatMap { optional($0.has_header, $0.header) }
        let left = pair.flatMap { optional($0.has_left, $0.left) }
        let rightLine = pair.flatMap { optional($0.has_right, $0.right) }
        showHunk(header, canExpand: canExpand, expand: expand)
        checkWidth = selectable ? DiffCell.check : 0
        let none = NSAttributedString()
        if let header {
            DiffCell.showNumber(old, nil) { _ in nil }
            DiffCell.showNumber(new, nil) { _ in nil }
            for fill in [oldGutter, newGutter] { fill.color = DiffCell.hunkFill }
            // The header runs across both sides, and is selected on both.
            lineFill.color = lineTint(header, otherwise: DiffCell.hunkFill)
            rightFill.color = lineFill.color
            line.attributedStringValue = DiffCell.styled(header)
            right.attributedStringValue = none
            markStates = (showMark(selectable ? header : nil, on: (checkFill, mark)), nil)
            _ = showMark(nil, on: (rightCheckFill, rightMark))
            tintUnmarkedHeader()
        } else {
            DiffCell.showNumber(old, left) { optional($0.has_oldLine, $0.oldLine) }
            DiffCell.showNumber(new, rightLine) { optional($0.has_newLine, $0.newLine) }
            oldGutter.color = DiffCell.gutterTint(left)
            lineFill.color = lineTint(left)
            newGutter.color = DiffCell.gutterTint(rightLine)
            rightFill.color = lineTint(rightLine)
            line.attributedStringValue = left.map(DiffCell.styled) ?? none
            right.attributedStringValue = rightLine.map(DiffCell.styled) ?? none
            markStates = (showMark(selectable ? left : nil, on: (checkFill, mark)),
                          showMark(selectable ? rightLine : nil, on: (rightCheckFill, rightMark)))
        }
        selectedSides = header.map { ($0.has_selected == 1, $0.has_selected == 1) }
            ?? (left?.has_selected == 1, rightLine?.has_selected == 1)
        highlight.color = highlighted.old ? DiffCell.highlightFill : nil
        rightHighlight.color = header == nil && highlighted.new ? DiffCell.highlightFill : nil
        needsLayout = true
    }

    /// Tints the check column of a header without a mark as the rest of the header, such as the
    /// row after the last hunk.
    private func tintUnmarkedHeader() {
        if isHunk, markStates.old == nil { checkFill.color = DiffCell.hunkFill }
    }

    /// The mark of the inclusion of `row` in a check column, faded where the row doesn't toggle,
    /// and its help where it does: what it says and what a click does, the core's words of the
    /// case. Its state, nil where it has none.
    private func showMark(_ row: gd_DiffRow?, on column: (fill: Fill, mark: NSImageView)) -> NSControl.StateValue? {
        let inclusion = row.flatMap { optional($0.has_inclusion, $0.inclusion) }
        let toggles = row?.toggles == 1
        column.mark.toolTip = toggles ? inclusion.map { text(gd_Inclusion_text($0)) } : nil
        let accent = NSColor.controlAccentColor.withAlphaComponent(toggles ? 1 : 0.4)
        switch inclusion {
        case GD_Inclusion_all?:
            column.fill.color = accent
            column.mark.image = DiffCell.checkImage
            return .on
        case GD_Inclusion_some?:
            column.fill.color = accent
            column.mark.image = DiffCell.someImage
            return .mixed
        case GD_Inclusion_none?:
            column.fill.color = nil
            column.mark.image = nil
            return .off
        default:
            column.fill.color = nil
            column.mark.image = nil
            return nil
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
            let (half, side, newSide) = (half, sideGutter, newSide)
            oldGutter.frame = NSRect(x: check, y: 0, width: number, height: height)
            lineFill.frame = NSRect(x: side, y: 0, width: half, height: height)
            rightCheckFill.frame = NSRect(x: newSide, y: 0, width: isHunk ? 0 : check, height: height)
            rightMark.frame = rightCheckFill.frame
            // The header of a hunk is tinted across the new side's check column too.
            newGutter.frame = NSRect(x: newSide + (isHunk ? 0 : check), y: 0, width: isHunk ? side : number,
                                     height: height)
            rightFill.frame = NSRect(x: newSide + side, y: 0, width: width - newSide - side, height: height)
            highlight.frame = NSRect(x: 0, y: 0, width: side, height: height)
            rightHighlight.frame = NSRect(x: newSide, y: 0, width: side, height: height)
            place(old, at: check, width: number - 8)
            place(new, at: newSide + check, width: number - 8)
            place(right, at: newSide + side + pad, width: width - newSide - side - 2 * pad)
            // The header of a hunk runs across both sides.
            place(line, at: side + pad, width: (isHunk ? width - side : half) - 2 * pad)
        } else {
            oldGutter.frame = NSRect(x: check, y: 0, width: number, height: height)
            newGutter.frame = NSRect(x: check + number, y: 0, width: number, height: height)
            lineFill.frame = NSRect(x: check + 2 * number, y: 0, width: width - check - 2 * number, height: height)
            rightFill.frame = .zero
            rightCheckFill.frame = .zero
            rightMark.frame = .zero
            highlight.frame = NSRect(x: 0, y: 0, width: check + 2 * number, height: height)
            rightHighlight.frame = .zero
            place(old, at: check, width: number - 8)
            place(new, at: check + number, width: number - 8)
            place(line, at: check + 2 * number + pad, width: width - check - 2 * number - 2 * pad)
        }
        // The controls of a hunk sit side by side in the middle of the gutter, where its numbers
        // would be, before the header's text.
        let gutter = check + (split ? number : 2 * number) / 2
        let start = gutter - CGFloat(controls.count) * 11
        for (i, button) in controls.enumerated() {
            button.frame = NSRect(x: start + CGFloat(i) * 22, y: 0, width: 22, height: height)
        }
    }

    /// A click on the control that grows the row's hunk up, or that shows all the lines between it
    /// and the hunk above, which growing it up does.
    @objc private func expandUp() {
        expand(hunk, GD_Direction_up)
    }

    /// A click on the control that grows the hunk above down.
    @objc private func expandDown() {
        expand(above, GD_Direction_down)
    }
}
