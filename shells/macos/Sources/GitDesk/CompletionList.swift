// The list under the caret of a field of the commit form, of what completes the word being typed:
// an issue after `#`, a commit after `c:`, a changed file after `\`, as the core lists them in the
// changes view's `completion` (docs/ux/macos-conventions.md, "A word completed as it is typed").

import AppKit
import CGitDesk

/// A borderless child window of the form's window that never becomes key, so the field keeps the
/// focus: ↓ and ↑ move its selection, Return and Tab insert the row selected, a click the row
/// clicked, and Escape closes it, as Xcode's completion list does.
@MainActor
final class CompletionList: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    /// A row: the symbol of its kind, what it inserts and its title or summary.
    struct Row: Equatable {
        let kind: gd_CompletionKind
        let insert: String
        let detail: String
    }

    private let panel: Panel
    private let table = NSTableView()
    private let scroll = NSScrollView()
    private var rows: [Row] = []
    /// The word the rows replace, its trigger with it, which ends at the caret of `editor`.
    private var word = ""
    private weak var editor: NSTextView?
    /// The observer of the caret of `editor` while the list shows, and the length of its text then.
    private var watched: NSObjectProtocol?
    private var shownLength = 0
    /// The list was closed by Escape, or by a caret moved without typing.
    var dismissed: () -> Void = {}

    static let width: CGFloat = 360
    static let rowHeight: CGFloat = 22
    static let mostRows = 8

    override init() {
        panel = Panel(contentRect: NSRect(x: 0, y: 0, width: CompletionList.width, height: 40),
                      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        super.init()
        panel.hasShadow = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        // Over the window, as a menu is, and captured as one by the UI script's snapshots.
        panel.level = .popUpMenu
        let material = NSVisualEffectView()
        material.material = .menu
        material.state = .active
        material.wantsLayer = true
        material.layer?.cornerRadius = 6
        material.layer?.masksToBounds = true
        panel.contentView = material
        table.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("completion")))
        table.headerView = nil
        table.rowHeight = CompletionList.rowHeight
        table.style = .plain
        table.backgroundColor = .clear
        table.intercellSpacing = NSSize(width: 0, height: 0)
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        table.refusesFirstResponder = true
        table.setAccessibilityIdentifier("completion.list")
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        material.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: material.leadingAnchor, constant: 4),
            scroll.trailingAnchor.constraint(equalTo: material.trailingAnchor, constant: -4),
            scroll.topAnchor.constraint(equalTo: material.topAnchor, constant: 4),
            scroll.bottomAnchor.constraint(equalTo: material.bottomAnchor, constant: -4),
        ])
    }

    /// A panel that never takes the keyboard from the field.
    final class Panel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    /// Shows `rows` under `word`, which ends at the caret of `editor`, the first one selected where
    /// they changed; closes the list where there are none.
    func show(_ rows: [Row], word: String, in editor: NSTextView) {
        guard !rows.isEmpty, let window = editor.window else { return close() }
        let changed = rows != self.rows || !panel.isVisible
        self.rows = rows
        self.word = word
        if self.editor !== editor || watched == nil { watch(editor) }
        self.editor = editor
        shownLength = (editor.string as NSString).length
        if changed {
            table.reloadData()
            table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            table.scrollRowToVisible(0)
        }
        let height = CGFloat(min(rows.count, CompletionList.mostRows)) * CompletionList.rowHeight + 8
        let caret = editor.selectedRange().location
        let start = max(0, caret - (word as NSString).length)
        var line = editor.firstRect(forCharacterRange: NSRange(location: start, length: 0), actualRange: nil)
        if line == .zero { line = window.convertToScreen(editor.convert(editor.bounds, to: nil)) }
        let screen = window.screen?.visibleFrame ?? .infinite
        var frame = NSRect(x: line.minX - 8, y: line.minY - height - 2, width: CompletionList.width, height: height)
        // Above the line where the screen has no room below it.
        if frame.minY < screen.minY { frame.origin.y = line.maxY + 2 }
        frame.origin.x = min(max(frame.minX, screen.minX), screen.maxX - frame.width)
        panel.setFrame(frame, display: true)
        if panel.parent !== window {
            panel.parent?.removeChildWindow(panel)
            window.addChildWindow(panel, ordered: .above)
        }
        panel.orderFront(nil)
    }

    func close() {
        rows = []
        if let watched { NotificationCenter.default.removeObserver(watched) }
        watched = nil
        guard panel.isVisible else { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }

    /// Watches the caret of `editor` while the list shows.
    private func watch(_ editor: NSTextView) {
        if let watched { NotificationCenter.default.removeObserver(watched) }
        watched = NotificationCenter.default.addObserver(
            forName: NSTextView.didChangeSelectionNotification, object: editor, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.caretMoved() } }
    }

    /// A caret moved without typing, by a click or an arrow, closes the list: typing changes the
    /// text before it moves the caret, and the list follows what is typed.
    private func caretMoved() {
        guard panel.isVisible, let editor, (editor.string as NSString).length == shownLength else { return }
        close()
        dismissed()
    }

    /// Takes a command of the field's editor while the list shows: ↓ and ↑ move the selection,
    /// Return and Tab insert the row selected, and Escape closes the list. True for one it took.
    func command(_ selector: Selector) -> Bool {
        guard panel.isVisible, !rows.isEmpty else { return false }
        switch selector {
        case #selector(NSResponder.moveDown(_:)): move(by: 1)
        case #selector(NSResponder.moveUp(_:)): move(by: -1)
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)):
            insert(table.selectedRow)
        case #selector(NSResponder.cancelOperation(_:)):
            close()
            dismissed()
        default: return false
        }
        return true
    }

    private func move(by step: Int) {
        let row = min(max(table.selectedRow + step, 0), rows.count - 1)
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        table.scrollRowToVisible(row)
    }

    @objc private func clicked() {
        insert(table.clickedRow)
    }

    /// The word, its trigger with it, replaced by what the row inserts and a space, as GitHub
    /// Desktop inserts one: an edit of the field as typing is, which the field sends.
    private func insert(_ row: Int) {
        guard rows.indices.contains(row), let editor else { return }
        let caret = editor.selectedRange().location
        let length = min((word as NSString).length, caret)
        let range = NSRange(location: caret - length, length: length)
        let text = rows[row].insert + " "
        close()
        if editor.shouldChangeText(in: range, replacementString: text) {
            editor.replaceCharacters(in: range, with: text)
            editor.didChangeText()
        }
    }

    func numberOfRows(in _: NSTableView) -> Int {
        rows.count
    }

    func tableView(_: NSTableView, viewFor _: NSTableColumn?, row: Int) -> NSView? {
        let shown = rows[row]
        let symbol = switch shown.kind {
        case GD_CompletionKind_issue: "number"
        case GD_CompletionKind_commit: "smallcircle.filled.circle"
        default: "doc"
        }
        let image = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        image.contentTintColor = .secondaryLabelColor
        image.setContentHuggingPriority(.required, for: .horizontal)
        let insert = NSTextField(labelWithString: shown.insert)
        insert.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        insert.lineBreakMode = .byTruncatingMiddle
        insert.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        insert.setContentHuggingPriority(.required, for: .horizontal)
        let detail = NSTextField(labelWithString: shown.detail)
        detail.textColor = .secondaryLabelColor
        detail.lineBreakMode = .byTruncatingTail
        detail.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let stack = NSStackView(views: [image, insert, detail])
        stack.orientation = .horizontal
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 6, bottom: 0, right: 6)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let cell = Cell(symbol: image, insert: insert, detail: detail)
        cell.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: cell.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: cell.trailingAnchor),
            stack.topAnchor.constraint(equalTo: cell.topAnchor),
            stack.bottomAnchor.constraint(equalTo: cell.bottomAnchor),
        ])
        cell.setAccessibilityIdentifier("completion:\(shown.insert)")
        return cell
    }

    func tableView(_: NSTableView, rowViewForRow _: Int) -> NSTableRowView? {
        RowView()
    }

    /// A row selected in the accent colour, as Xcode's and Mail's lists draw it while the field
    /// they complete has the focus, though the panel is never key; its corners rounded inside the
    /// panel's, as a menu draws the item under the pointer.
    final class RowView: NSTableRowView {
        override var isEmphasized: Bool {
            get { true }
            set {}
        }

        override func drawSelection(in _: NSRect) {
            NSColor.controlAccentColor.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill()
        }
    }

    /// A row's symbol and texts, in the colours of text on the accent colour while it is selected.
    final class Cell: NSTableCellView {
        private let symbol: NSImageView
        private let insert: NSTextField
        private let detail: NSTextField

        init(symbol: NSImageView, insert: NSTextField, detail: NSTextField) {
            self.symbol = symbol
            self.insert = insert
            self.detail = detail
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder) {
            fatalError("init(coder:) is not used")
        }

        override var backgroundStyle: NSView.BackgroundStyle {
            didSet {
                let selected = backgroundStyle == .emphasized
                insert.textColor = selected ? .alternateSelectedControlTextColor : .labelColor
                detail.textColor = selected ? .alternateSelectedControlTextColor : .secondaryLabelColor
                symbol.contentTintColor = selected ? .alternateSelectedControlTextColor : .secondaryLabelColor
            }
        }
    }
}
