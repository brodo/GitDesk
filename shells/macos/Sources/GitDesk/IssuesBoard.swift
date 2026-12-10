// The board of the issues (`IssuesModel.columns`; docs/ux/macos-conventions.md, "A board of
// cards"): a column per workflow state and done work last, side by side, each under its name and
// count, its cards in the person's order. The board scrolls sideways where the columns don't fit,
// and each column scrolls its cards by itself. A click on a card or an arrow key sends
// `issue.select`; the card selected is drawn as a selected row is. Beside the board, the detail of
// the issue selected (`IssueBoardPane`).

import AppKit
import CGitDesk

/// A column of `gd_IssueColumnItem`, read out of the event.
struct IssueColumn: Equatable {
    let name: String
    let done: Bool
    let count: UInt32
    let cards: [IssueCardEntry]
    let empty: String?
    let takesCards: Bool

    init(_ item: gd_IssueColumnItem, labels names: [String]) {
        name = text(item.name)
        done = item.done != 0
        count = item.count
        cards = list(item.cards, item.cards_len).map { IssueCardEntry($0, labels: names) }
        empty = optional(item.has_empty, item.empty)
        takesCards = item.takesCards != 0
    }
}

/// A card of `gd_IssueCard`, read out of the event, its labels by their names.
struct IssueCardEntry: Equatable {
    let id: String
    let shortId: String
    let forgeIds: String?
    let title: String
    /// Its state in words: "Open", "Closed".
    let state: String
    let labels: [String]
    let assignees: [String]
    let progress: String?
    let blocked: Bool
    let selected: Bool

    init(_ card: gd_IssueCard, labels names: [String]) {
        id = text(card.id)
        shortId = text(card.shortId)
        forgeIds = optional(card.has_forgeIds, card.forgeIds)
        title = text(card.title)
        state = text(gd_IssueState_text(card.state))
        labels = list(card.labels, card.labels_len).compactMap { Int($0) < names.count ? names[Int($0)] : nil }
        assignees = list(card.assignees, card.assignees_len).map { text($0) }
        progress = optional(card.has_progress, card.progress)
        blocked = card.blocked != 0
        selected = card.selected != 0
    }
}

/// The columns of the board side by side in a view that scrolls sideways.
@MainActor
final class IssueBoard {
    /// The width of a column, and the space between two and at the board's edges.
    static let columnWidth: CGFloat = 260
    static let spacing: CGFloat = 12

    let view = NSScrollView()
    private let core: Core
    private let document = BoardDocument()
    private var shown: Shown?
    private var columns: [IssueColumn] = []
    private var columnViews: [BoardColumnView] = []
    /// The constraints that place the columns, made again as their number changes.
    private var placing: [NSLayoutConstraint] = []
    /// A card's view by its issue's id, kept between events.
    private var cardViews: [String: BoardCardView] = [:]
    /// The card selected when it was last drawn: one newly selected is scrolled into view.
    private var marked: String?

    init(core: Core) {
        self.core = core
        view.hasHorizontalScroller = true
        view.hasVerticalScroller = false
        view.autohidesScrollers = true
        view.borderType = .noBorder
        view.drawsBackground = false
        view.verticalScrollElasticity = .none
        view.documentView = document
        view.setAccessibilityIdentifier("issues.board")
        document.setAccessibilityIdentifier("issues.board.columns")
        document.translatesAutoresizingMaskIntoConstraints = false
        let clip = view.contentView
        NSLayoutConstraint.activate([
            document.topAnchor.constraint(equalTo: clip.topAnchor),
            document.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            document.heightAnchor.constraint(equalTo: clip.heightAnchor),
            document.widthAnchor.constraint(greaterThanOrEqualTo: clip.widthAnchor),
        ])
        document.moved = { [unowned self] in move($0) }
        document.focused = { [unowned self] in emphasize() }
    }

    func render(_ given: [IssueColumn], of shown: Shown) {
        self.shown = shown
        if given != columns {
            columns = given
            lay()
        }
        let selected = columns.lazy.flatMap(\.cards).first(where: \.selected)?.id
        if selected != marked {
            marked = selected
            if let selected, let card = cardViews[selected] {
                // Once the cards are laid out, as far as needed.
                DispatchQueue.main.async { [weak card] in card?.reveal() }
            }
        }
    }

    /// Makes the columns and their cards as `columns` has them, keeping the views that stay.
    private func lay() {
        while columnViews.count < columns.count {
            let made = BoardColumnView()
            made.translatesAutoresizingMaskIntoConstraints = false
            document.addSubview(made)
            columnViews.append(made)
        }
        while columnViews.count > columns.count {
            columnViews.removeLast().removeFromSuperview()
        }
        NSLayoutConstraint.deactivate(placing)
        placing = []
        var before: NSLayoutXAxisAnchor = document.leadingAnchor
        for (index, columnView) in columnViews.enumerated() {
            placing += [
                columnView.leadingAnchor.constraint(equalTo: before, constant: Self.spacing),
                columnView.topAnchor.constraint(equalTo: document.topAnchor, constant: 4),
                columnView.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -Self.spacing),
                columnView.widthAnchor.constraint(equalToConstant: Self.columnWidth),
            ]
            before = columnView.trailingAnchor
            if index == columnViews.count - 1 {
                placing.append(document.trailingAnchor.constraint(greaterThanOrEqualTo: before, constant: Self.spacing))
                let snug = document.trailingAnchor.constraint(equalTo: before, constant: Self.spacing)
                snug.priority = .defaultHigh
                placing.append(snug)
            }
        }
        NSLayoutConstraint.activate(placing)
        let ids = Set(columns.flatMap { $0.cards.map(\.id) })
        cardViews = cardViews.filter { ids.contains($0.key) }
        for (column, columnView) in zip(columns, columnViews) {
            let cards = column.cards.map { entry in
                let card = cardViews[entry.id] ?? BoardCardView()
                cardViews[entry.id] = card
                card.clicked = { [unowned self] in pick(entry.id) }
                card.show(entry, emphasized: emphasized)
                return card
            }
            columnView.show(column, cards: cards)
        }
    }

    /// The selection is drawn as a row's is: emphasized while the board has the focus in the key
    /// window.
    private var emphasized: Bool {
        document.window?.isKeyWindow == true && document.window?.firstResponder === document
    }

    private func emphasize() {
        let emphasized = emphasized
        for card in cardViews.values { card.emphasize(emphasized) }
    }

    /// A click on the card of the issue `id`: the board takes the focus and the card is selected.
    private func pick(_ id: String) {
        document.window?.makeFirstResponder(document)
        select(id)
    }

    private func select(_ id: String) {
        guard let shown, shown.can(GD_ACTION_issue_select),
              !columns.contains(where: { $0.cards.contains { $0.id == id && $0.selected } }) else { return }
        core.send(id, gd_send_issue_select)
    }

    /// An arrow key: up and down within the column of the card selected, left and right to the
    /// card at its place in the next column with cards; the first card where none is selected.
    private func move(_ way: BoardDocument.Way) {
        let place = columns.enumerated().lazy.compactMap { column, item in
            item.cards.firstIndex(where: \.selected).map { (column, $0) }
        }.first
        guard let (column, card) = place else {
            if let first = columns.first(where: { !$0.cards.isEmpty })?.cards.first { select(first.id) }
            return
        }
        switch way {
        case .up:
            if card > 0 { select(columns[column].cards[card - 1].id) }
        case .down:
            if card + 1 < columns[column].cards.count { select(columns[column].cards[card + 1].id) }
        case .left, .right:
            let step = way == .left ? -1 : 1
            var next = column + step
            while next >= 0, next < columns.count, columns[next].cards.isEmpty { next += step }
            guard next >= 0, next < columns.count else { return }
            let cards = columns[next].cards
            select(cards[min(card, cards.count - 1)].id)
        }
    }
}

/// The view the columns stand in, which takes the focus and the arrow keys.
final class BoardDocument: NSView {
    enum Way { case up, down, left, right }

    var moved: (Way) -> Void = { _ in }
    /// The focus came or went, or the window became the key one or stopped being it.
    var focused: () -> Void = {}

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        DispatchQueue.main.async { [weak self] in self?.focused() }
        return true
    }

    override func resignFirstResponder() -> Bool {
        DispatchQueue.main.async { [weak self] in self?.focused() }
        return true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        guard let window else { return }
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(keyChanged), name: name, object: window)
        }
    }

    @objc private func keyChanged() {
        focused()
    }

    override func mouseDown(with _: NSEvent) {
        window?.makeFirstResponder(self)
    }

    override func keyDown(with event: NSEvent) {
        let way: Way? = switch event.specialKey {
        case .upArrow: .up
        case .downArrow: .down
        case .leftArrow: .left
        case .rightArrow: .right
        default: nil
        }
        if let way { moved(way) } else { super.keyDown(with: event) }
    }
}

/// A column of the board: its name and count over its cards, which scroll by themselves, or the
/// core's words in its middle while it has none.
final class BoardColumnView: NSView {
    private let fill = Fill(.quaternarySystemFill, radius: 10)
    private let done = symbol("checkmark.circle", size: 11)
    private let name = NSTextField(labelWithString: "")
    private let count = IssueMarks.progressText()
    private let empty = NSTextField(wrappingLabelWithString: "")
    private let scroll = NSScrollView()
    private let cards = column([], spacing: 8)
    private let document = FlippedView()

    init() {
        super.init(frame: .zero)
        fill.pin(to: self)
        name.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        name.lineBreakMode = .byTruncatingTail
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let header = row([done, name, NSView(), count], spacing: 6)
        header.edgeInsets = NSEdgeInsets(top: 0, left: Metrics.inset, bottom: 0, right: Metrics.inset)
        header.height(32)
        document.translatesAutoresizingMaskIntoConstraints = false
        cards.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 8, right: 8)
        cards.alignment = .centerX
        cards.pin(to: document)
        scroll.documentView = document
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.horizontalScrollElasticity = .none
        let clip = scroll.contentView
        NSLayoutConstraint.activate([
            document.topAnchor.constraint(equalTo: clip.topAnchor),
            document.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            document.widthAnchor.constraint(equalTo: clip.widthAnchor),
        ])
        empty.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        empty.textColor = .secondaryLabelColor
        empty.alignment = .center
        for part in [header, scroll, empty] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor),
            header.leadingAnchor.constraint(equalTo: leadingAnchor),
            header.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            empty.centerYAnchor.constraint(equalTo: centerYAnchor),
            empty.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Metrics.inset),
            empty.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Metrics.inset),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.list)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    private final class FlippedView: NSView {
        override var isFlipped: Bool { true }
    }

    /// Shows `column` with the views of its cards. Done work has a checkmark before its name; a
    /// column that takes no card of another has no fill and its name in italics.
    func show(_ column: IssueColumn, cards shown: [BoardCardView]) {
        let named = column.name
        let id = "column:\(named)"
        setAccessibilityIdentifier(id)
        setAccessibilityLabel(column.name)
        name.stringValue = column.name
        name.setAccessibilityIdentifier("\(id).name")
        let size = NSFont.systemFontSize
        name.font = column.takesCards ? .systemFont(ofSize: size, weight: .semibold)
            : NSFontManager.shared.convert(.systemFont(ofSize: size, weight: .semibold), toHaveTrait: .italicFontMask)
        name.textColor = column.takesCards ? .labelColor : .secondaryLabelColor
        fill.color = column.takesCards ? .quaternarySystemFill : nil
        done.isHidden = !column.done
        count.stringValue = String(column.count)
        count.setAccessibilityIdentifier("\(id).count")
        empty.stringValue = column.empty ?? ""
        empty.isHidden = column.empty == nil
        empty.setAccessibilityIdentifier("\(id).empty")
        document.setAccessibilityIdentifier("\(id).cards")
        if cards.arrangedSubviews != shown {
            cards.arrangedSubviews.forEach { $0.removeFromSuperview() }
            for card in shown { cards.addArrangedSubview(card) }
        }
    }
}

/// A card: the issue's title on two lines at most; its short id, its forge ids and how many of its
/// sub-issues are done; its labels and "Blocked", as a row of the list draws them; the people it is
/// assigned to. Selected, it is drawn as a selected row is.
final class BoardCardView: NSView {
    static let width = IssueBoard.columnWidth - 16
    private static let inset: CGFloat = 10

    var clicked: () -> Void = {}
    private let title = NSTextField(wrappingLabelWithString: "")
    private let shortId = IssueMarks.idText()
    private let forgeIds = IssueMarks.idText()
    private let progress = IssueMarks.progressText()
    private let marks = row([], spacing: 4)
    private let assignees = NSTextField(labelWithString: "")
    private var entry: IssueCardEntry?
    private var emphasized = false

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        width(Self.width)
        title.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        title.maximumNumberOfLines = 2
        title.lineBreakMode = .byTruncatingTail
        title.cell?.truncatesLastVisibleLine = true
        title.preferredMaxLayoutWidth = Self.width - 2 * Self.inset
        title.isSelectable = false
        assignees.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        assignees.textColor = .secondaryLabelColor
        assignees.lineBreakMode = .byTruncatingTail
        assignees.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let byline = row([shortId, forgeIds, NSView(), progress], spacing: 6)
        marks.setHuggingPriority(.defaultHigh, for: .horizontal)
        marks.setClippingResistancePriority(.defaultLow, for: .horizontal)
        marks.clipsToBounds = true
        let lines = column([title, byline, marks, assignees], spacing: 4)
        lines.edgeInsets = NSEdgeInsets(top: 8, left: Self.inset, bottom: 9, right: Self.inset)
        lines.pin(to: self)
        for part in [title, byline, marks, assignees] as [NSView] {
            part.widthAnchor.constraint(lessThanOrEqualTo: lines.widthAnchor, constant: -2 * Self.inset).isActive = true
        }
        byline.widthAnchor.constraint(equalTo: lines.widthAnchor, constant: -2 * Self.inset).isActive = true
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// The card takes the clicks on its texts.
    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    override func mouseDown(with _: NSEvent) {
        clicked()
    }

    override func isAccessibilitySelected() -> Bool {
        entry?.selected == true
    }

    func show(_ shown: IssueCardEntry, emphasized: Bool) {
        let named = shown.shortId
        let id = "card:\(named)"
        setAccessibilityIdentifier(id)
        setAccessibilityLabel(shown.title)
        setAccessibilityValue(shown.state)
        title.stringValue = shown.title
        title.setAccessibilityIdentifier("\(id).title")
        shortId.stringValue = shown.shortId
        forgeIds.stringValue = shown.forgeIds ?? ""
        forgeIds.isHidden = shown.forgeIds == nil
        forgeIds.setAccessibilityIdentifier("\(id).forgeIds")
        progress.stringValue = shown.progress ?? ""
        progress.isHidden = shown.progress == nil
        progress.setAccessibilityIdentifier("\(id).progress")
        assignees.stringValue = shown.assignees.joined(separator: ", ")
        assignees.isHidden = shown.assignees.isEmpty
        assignees.setAccessibilityIdentifier("\(id).assignees")
        if shown.labels != entry?.labels || shown.blocked != entry?.blocked {
            IssueMarks.show(shown.labels, blocked: shown.blocked, in: marks, id: id, emphasized: false)
        }
        marks.isHidden = shown.labels.isEmpty && !shown.blocked
        entry = shown
        emphasize(emphasized)
    }

    /// Draws the selection for a board that has the focus in the key window, or not.
    func emphasize(_ given: Bool) {
        emphasized = given
        let style: NSView.BackgroundStyle = entry?.selected == true && given ? .emphasized : .normal
        for field in [title, shortId, forgeIds, progress, assignees] { field.cell?.backgroundStyle = style }
        IssueMarks.emphasize(marks, style == .emphasized)
        needsDisplay = true
    }

    override func draw(_: NSRect) {
        let selected = entry?.selected == true
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        let color: NSColor = !selected ? .controlBackgroundColor
            : emphasized ? .selectedContentBackgroundColor : .unemphasizedSelectedContentBackgroundColor
        color.setFill()
        shape.fill()
        if !selected {
            NSColor.separatorColor.setStroke()
            shape.lineWidth = 1
            shape.stroke()
        }
    }

    /// Scrolls the card into view in its column, and its column into view on the board.
    func reveal() {
        scrollToVisible(bounds)
        var column = superview
        while column != nil, !(column is BoardColumnView) { column = column?.superview }
        column?.scrollToVisible(column?.bounds ?? .zero)
    }
}

/// The board under its filter and header, and beside it the detail of the issue selected, a thin
/// divider between them; while none is selected the board fills the pane.
@MainActor
final class IssueBoardPane: NSObject, NSSplitViewDelegate {
    /// The least width of the pane: the board's and the detail's, as the list's and the detail's
    /// are, so the sidebar collapses at the same width in either layout.
    static let least: CGFloat = 260 + 360 + 1
    private static let leastDetail: CGFloat = 360

    let view = NSView()
    private let split = LaidOutSplitView()
    private let main = NSView()
    private let detailSlot = NSView()
    /// The width of the detail as the user left it.
    private var detailWidth: CGFloat = 420
    /// The detail came back, and takes its width once the split view is laid out.
    private var placing = false

    init(filter: IssuesFilter, board: IssueBoard) {
        super.init()
        let stack = column(filter.bars + [filter.header, board.view, filter.status], spacing: 8)
        stack.setCustomSpacing(4, after: filter.bars[filter.bars.count - 1])
        stack.setCustomSpacing(0, after: filter.header)
        stack.setCustomSpacing(0, after: board.view)
        for part in stack.arrangedSubviews {
            part.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        board.view.setContentHuggingPriority(.init(1), for: .vertical)
        stack.translatesAutoresizingMaskIntoConstraints = false
        main.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: main.safeAreaLayoutGuide.topAnchor, constant: 8),
            stack.leadingAnchor.constraint(equalTo: main.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: main.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: main.bottomAnchor),
            main.widthAnchor.constraint(greaterThanOrEqualToConstant: 260),
            detailSlot.widthAnchor.constraint(greaterThanOrEqualToConstant: Self.leastDetail),
        ])
        split.isVertical = true
        split.dividerStyle = .thin
        split.delegate = self
        split.addArrangedSubview(main)
        split.laidOut = { [unowned self] in place() }
        split.pin(to: view)
    }

    /// Shows `detail` beside the board, or the board alone for nil.
    func show(_ detail: NSView?) {
        let shows = split.arrangedSubviews.contains(detailSlot)
        if let detail {
            if detail.superview !== detailSlot { detail.pin(to: detailSlot) }
            guard !shows else { return }
            split.addArrangedSubview(detailSlot)
            // The board takes what the window gains or loses; the detail keeps its width.
            split.setHoldingPriority(.init(250), forSubviewAt: 0)
            split.setHoldingPriority(.init(260), forSubviewAt: 1)
            placing = true
            split.needsLayout = true
        } else if shows {
            if detailSlot.frame.width > 0 { detailWidth = detailSlot.frame.width }
            split.removeArrangedSubview(detailSlot)
            detailSlot.removeFromSuperview()
        }
    }

    /// The detail that came back takes the width it had, once this layout is done.
    private func place() {
        guard placing, split.bounds.width > 0, split.arrangedSubviews.count == 2 else { return }
        placing = false
        DispatchQueue.main.async { [self] in
            let width = min(detailWidth, split.bounds.width - 260 - split.dividerThickness)
            split.setPosition(split.bounds.width - max(width, Self.leastDetail) - split.dividerThickness,
                              ofDividerAt: 0)
        }
    }

    func splitViewDidResizeSubviews(_: Notification) {
        guard !placing, split.arrangedSubviews.count == 2, detailSlot.frame.width > 0 else { return }
        detailWidth = detailSlot.frame.width
    }
}

/// A split view that says when it was laid out.
final class LaidOutSplitView: NSSplitView {
    var laidOut: () -> Void = {}

    override func layout() {
        super.layout()
        laidOut()
    }
}
