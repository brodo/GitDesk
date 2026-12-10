// The popover that finds an issue by typing some characters of its title or of its short id, for
// Parent and Blocked by, in the sheet New Issue and in the detail of an issue
// (docs/ux/macos-conventions.md, "An issue found by typing"): a search field over the list of the
// core's matches, the closest first. The core matches and orders; the shell sends what is typed
// as an edit of the form and what is picked.

import AppKit
import CGitDesk

/// The button that opens a picker: drawn as a pop-up button, as wide as a form's fields and titled
/// by what the field holds, or, with an `image`, as the detail's small borderless chevron. A click
/// runs `opens` in place of a menu.
final class PopoverButton: NSPopUpButton {
    var opens: () -> Void = {}

    convenience init(identifier: String, image: String? = nil) {
        self.init(frame: .zero, pullsDown: false)
        setAccessibilityIdentifier(identifier)
        let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        if let image {
            item.image = NSImage(systemSymbolName: image, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
            isBordered = false
            (cell as? NSPopUpButtonCell)?.arrowPosition = .noArrow
            imagePosition = .imageOnly
            contentTintColor = .secondaryLabelColor
        }
        menu?.addItem(item)
    }

    /// The title the button shows.
    func show(title: String) {
        if item(at: 0)?.title != title { item(at: 0)?.title = title }
    }

    override func mouseDown(with _: NSEvent) {
        if isEnabled { opens() }
    }

    override func performClick(_: Any?) {
        if isEnabled { opens() }
    }

    override func accessibilityPerformPress() -> Bool {
        performClick(nil)
        return true
    }
}

/// A field's picker of issues: what opens it, its popover, the search field and the list.
@MainActor
final class IssuePicker: NSObject, NSSearchFieldDelegate, NSTableViewDataSource, NSTableViewDelegate,
    NSPopoverDelegate {
    /// How many issues the field holds: a pick of one sets it and closes the popover, a pick of
    /// several adds or takes away that one and leaves it open.
    enum Holds {
        case one, several
    }

    /// An issue the list shows, read out of the event.
    struct Match: Equatable {
        let id: String
        let shortId: String
        let title: String
        let state: gd_IssueState
        let picked: Bool
    }

    /// What the list shows, read out of `gd_IssuePicker`.
    struct Model: Equatable {
        var matches: [Match] = []
        var none = false
        var empty: String?

        init() {}

        init(_ picker: gd_IssuePicker) {
            matches = list(picker.matches, picker.matches_len).map {
                Match(id: text($0.id), shortId: text($0.shortId), title: text($0.title), state: $0.state,
                      picked: $0.picked != 0)
            }
            none = picker.none != 0
            empty = optional(picker.has_empty, picker.empty)
        }
    }

    /// The popover open, of any picker, for the script that drives the app.
    private(set) static weak var opened: NSPopover?

    private let holds: Holds
    /// The name its views are identified by: `<name>.search`, `<name>.matches`, `<name>.empty`,
    /// a row `<name>.match:<short id>` and `<name>.match.none`, its checkmark `….checked`.
    private let name: String
    private let search = NSSearchField()
    private let table = NSTableView()
    private let empty = label()
    private let popover = NSPopover()
    private var model = Model()
    /// What is typed, sent as an edit; and the issue picked, by its id, or nil for None.
    private let typed: (String) -> Void
    private let picked: (String?) -> Void
    /// The text of the search sent last, or the core's.
    private var sent = ""
    /// The height of the list: as tall as its rows, up to `rows` of them, or one row's for what it
    /// says while it lists none.
    private var listHeight: NSLayoutConstraint!

    private static let width: CGFloat = 380
    private static let rowHeight: CGFloat = 24
    private static let rows = 8

    init(name: String, label words: String, placeholder: String, holds: Holds,
         typed: @escaping (String) -> Void, picked: @escaping (String?) -> Void) {
        self.name = name
        self.holds = holds
        self.typed = typed
        self.picked = picked
        super.init()
        search.placeholderString = placeholder
        search.setAccessibilityLabel(words)
        search.setAccessibilityIdentifier("\(name).search")
        search.sendsSearchStringImmediately = true
        search.delegate = self
        let scroll = NSScrollView()
        setUpList(table, in: scroll, column: "issue")
        table.rowHeight = IssuePicker.rowHeight
        table.setAccessibilityIdentifier("\(name).matches")
        table.setAccessibilityLabel(words)
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        table.refusesFirstResponder = true
        empty.textColor = .secondaryLabelColor
        empty.alignment = .center
        empty.setAccessibilityIdentifier("\(name).empty")
        let list = NSView()
        scroll.pin(to: list)
        empty.translatesAutoresizingMaskIntoConstraints = false
        list.addSubview(empty)
        let view = column([search, list], spacing: 8, insets: 10)
        listHeight = list.heightAnchor.constraint(equalToConstant: IssuePicker.rowHeight)
        NSLayoutConstraint.activate([
            view.widthAnchor.constraint(equalToConstant: IssuePicker.width),
            search.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -20),
            list.widthAnchor.constraint(equalTo: search.widthAnchor),
            listHeight,
            empty.centerXAnchor.constraint(equalTo: list.centerXAnchor),
            empty.centerYAnchor.constraint(equalTo: list.centerYAnchor),
            empty.widthAnchor.constraint(lessThanOrEqualTo: list.widthAnchor, constant: -20),
        ])
        let controller = NSViewController()
        controller.view = view
        popover.contentViewController = controller
        popover.behavior = .transient
        popover.delegate = self
    }

    /// Whether the popover is closing: it is shown until its animation of closing ends.
    private var closing = false

    /// Whether the popover is open, and not closing: one that closes is not shown again as a page
    /// is laid out anew.
    var isOpen: Bool { popover.isShown && !closing }

    /// Opens the popover below `anchor`, the field's button, the search field taking the focus
    /// with its text selected, so typing replaces it; while it is open, shows it there again, as
    /// an event may have laid it out anew. In a sheet, the last field's opens above its button,
    /// as below it would cover the sheet's buttons. With `field`, the popover stands below the
    /// field's rows rather than the button, its arrow still at the button, so a row a pick adds
    /// stays in sight. Where the button may leave the window as a page is laid out again, which
    /// would close the popover, it is positioned on `host`, a view that stays, at that place.
    func open(under anchor: NSView, below field: NSView? = nil, in host: NSView? = nil) {
        guard anchor.window != nil else { return }
        // One that is closing opens again, as one that is closed does.
        let opening = !isOpen
        closing = false
        let on = host ?? anchor
        var place = anchor.convert(anchor.bounds, to: on)
        if let field, field.window != nil {
            let rows = field.convert(field.bounds, to: on)
            place = NSRect(x: place.minX, y: rows.minY, width: place.width, height: rows.height)
        }
        let above = (anchor.window as? SheetWindow)?.isLast(anchor) ?? false
        // Whichever way the view counts its height: a control's runs down.
        popover.show(relativeTo: place, of: on, preferredEdge: above != on.isFlipped ? .maxY : .minY)
        guard opening else { return }
        IssuePicker.opened = popover
        // The popover takes the keys, so Return and Escape are its own, not the window's under it.
        let window = popover.contentViewController?.view.window
        window?.makeKey()
        window?.makeFirstResponder(search)
        search.selectText(nil)
    }

    /// Shows what the core matched of `search`, the text it holds, which the field shows where the
    /// event includes every edit sent (`current`) and the field is not typed into.
    func show(_ picker: gd_IssuePicker, search value: String, current: Bool) {
        if current, search.currentEditor() == nil, search.stringValue != value { search.stringValue = value }
        if current { sent = value }
        let next = Model(picker)
        guard next != model else { return }
        model = next
        table.reloadData()
        // The closest is selected, so Return picks it.
        if table.numberOfRows > 0 {
            table.selectRowIndexes([0], byExtendingSelection: false)
            table.scrollRowToVisible(0)
        }
        empty.stringValue = model.empty ?? ""
        empty.isHidden = model.empty == nil
        fit()
    }

    /// Makes the popover as tall as its search field and its rows, up to `rows` of them, after which
    /// the list scrolls; the one line of what it says while it lists none.
    private func fit() {
        let shown = min(table.numberOfRows, IssuePicker.rows)
        let height: CGFloat
        if shown == 0 {
            height = IssuePicker.rowHeight
        } else {
            // The table's own margins over its first row and under its last, as its style lays them.
            let first = table.rect(ofRow: 0)
            height = table.rect(ofRow: shown - 1).maxY + first.minY
        }
        guard listHeight.constant != height else { return }
        listHeight.constant = height
        guard let view = popover.contentViewController?.view else { return }
        view.layoutSubtreeIfNeeded()
        popover.contentSize = view.fittingSize
    }

    /// The match of a row, or nil for None.
    private func match(at row: Int) -> Match? {
        let place = row - (model.none ? 1 : 0)
        return place >= 0 && place < model.matches.count ? model.matches[place] : nil
    }

    private func pick(row: Int) {
        guard row >= 0, row < table.numberOfRows else { return }
        let match = match(at: row)
        picked(match?.id)
        if holds == .one { popover.performClose(nil) }
    }

    @objc private func clicked() {
        pick(row: table.clickedRow)
    }

    // ---- the search field ----

    func controlTextDidChange(_: Notification) {
        guard search.stringValue != sent else { return }
        sent = search.stringValue
        typed(search.stringValue)
    }

    /// ↓ and ↑ move the selection of the list, Return picks the row selected, Escape closes.
    func control(_: NSControl, textView _: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveUp(_:)):
            let rows = table.numberOfRows
            guard rows > 0 else { return true }
            let step = selector == #selector(NSResponder.moveDown(_:)) ? 1 : -1
            let next = min(max(table.selectedRow + step, 0), rows - 1)
            table.selectRowIndexes([next], byExtendingSelection: false)
            table.scrollRowToVisible(next)
            return true
        case #selector(NSResponder.insertNewline(_:)):
            pick(row: table.selectedRow)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            popover.performClose(nil)
            return true
        default:
            return false
        }
    }

    // ---- the list ----

    func numberOfRows(in _: NSTableView) -> Int {
        model.matches.count + (model.none ? 1 : 0)
    }

    func tableView(_: NSTableView, viewFor _: NSTableColumn?, row index: Int) -> NSView? {
        let match = match(at: index)
        let id = match.map(\.shortId).map { shortId in "\(name).match:\(shortId)" } ?? "\(name).match.none"
        // None is checked while the field holds no issue the list shows.
        let checked = match?.picked ?? !model.matches.contains(where: \.picked)
        let check = symbol("checkmark", size: 11, weight: .semibold, color: .labelColor)
        check.alphaValue = checked ? 1 : 0
        check.setAccessibilityElement(checked)
        check.setAccessibilityIdentifier(checked ? "\(id).checked" : "")
        let title = NSTextField(labelWithString: match?.title ?? GD_TEXT_none)
        title.lineBreakMode = .byTruncatingTail
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        title.setAccessibilityIdentifier(id)
        var parts: [NSView] = [check]
        if let match {
            let state = text(gd_IssueState_text(match.state))
            let mark = symbol(match.state == GD_IssueState_open ? "circle" : "checkmark.circle", size: 11)
            mark.setAccessibilityElement(true)
            mark.setAccessibilityLabel(state)
            mark.toolTip = state
            let shortId = NSTextField(labelWithString: match.shortId)
            shortId.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
            shortId.textColor = .secondaryLabelColor
            shortId.setContentHuggingPriority(.required, for: .horizontal)
            shortId.setContentCompressionResistancePriority(.required, for: .horizontal)
            parts += [mark, shortId]
        }
        parts.append(title)
        let line = row(parts, spacing: 6)
        line.alignment = .firstBaseline
        line.edgeInsets = NSEdgeInsets(top: 0, left: 4, bottom: 0, right: 4)
        let cell = NSTableCellView()
        line.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(line)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: cell.leadingAnchor),
            line.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor),
            line.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    // ---- the popover ----

    func popoverWillClose(_: Notification) {
        closing = true
    }

    func popoverDidClose(_: Notification) {
        closing = false
        if IssuePicker.opened === popover { IssuePicker.opened = nil }
    }
}
