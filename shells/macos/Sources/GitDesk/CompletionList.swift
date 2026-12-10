// The list under the caret of a field that completes the word being typed: an issue after `#`, a
// commit after `c:`, a changed file after `\`, and in an issue's text a person after `@`, as the
// core lists them in the `completion` of the view's model: the commit form's summary and
// description, an issue's description and comment, and New Issue's description
// (docs/ux/macos-conventions.md, "A word completed as it is typed").

import AppKit
import CGitDesk

/// A field of several lines that completes a word: a plain text, `FormTextView`, or a rich one,
/// `RichTextEditor`, which says what it holds before its caret as the core takes it.
@MainActor
protocol TextOfLines: AnyObject {
    var textView: NSTextView { get }
    var commands: (Selector, Bool) -> Bool { get set }
    var ended: () -> Void { get set }
    var typed: () -> Void { get set }
    func beforeCaret() -> String
}

extension FormTextView: TextOfLines {
    var textView: NSTextView { text }

    /// The whole text before the caret.
    func beforeCaret() -> String {
        let string = text.string as NSString
        return string.substring(to: min(text.selectedRange().location, string.length))
    }
}

extension RichTextEditor: TextOfLines {
    /// The text, or the cell of a table of it that has the focus.
    var textView: NSTextView { focusedCell ?? text }
}

/// The fields of a view's form that complete a word, by one `CompletionList`: each keystroke in one
/// sends what it holds before its caret with `complete`, the list takes the keys it moves by before
/// the field's own, a list the person closes sends `close`, and `show` draws the model's
/// `completion` under the caret of its field while that field is typed into. `showHelp` says the
/// prefixes the fields take, in the model's `completionHelp`: its legend on each line of help, the
/// sentence as the line's tooltip and as the help VoiceOver reads of the line and of each field.
@MainActor
final class CompletingFields {
    private let list = CompletionList()
    private let core: Core
    private let complete: SendWith<gd_CompletionAt>
    /// The text editor of each field while it is typed into.
    private var editors: [(field: gd_CompletionField, editor: () -> NSTextView?)] = []
    /// The views of the fields, which take the help for VoiceOver, and the lines of help by them.
    private var fields: [NSView] = []
    private var helpLines: [KeyLegend] = []

    init(core: Core, complete: @escaping SendWith<gd_CompletionAt>, close: @escaping Send) {
        self.core = core
        self.complete = complete
        list.dismissed = { core.send(close) }
    }

    /// `input` completes as `field`. Attached once its own `commands` and `ended` are set, which
    /// it keeps: a command the list doesn't take is the field's, as is every one while no list shows.
    func attach(_ input: FormField, as field: gd_CompletionField) {
        editors.append((field, { [weak input] in input?.field.currentEditor() as? NSTextView }))
        fields.append(input.field)
        let (own, ended) = (input.commands, input.ended)
        input.typed = { [weak self] in self?.report(field) }
        input.commands = { [weak self] selector in self?.list.command(selector) == true || own(selector) }
        input.ended = { [weak self] in
            self?.list.close()
            ended()
        }
    }

    /// `input` completes as `field`, as a `FormField` does; a command with ⌘ held, such as the
    /// ⌘Return that saves an issue's description, stays the field's while the list shows.
    func attach(_ input: some TextOfLines, as field: gd_CompletionField) {
        editors.append((field, { [weak input] in input?.textView }))
        fields.append(input.textView)
        let (own, ended) = (input.commands, input.ended)
        input.typed = { [weak self, weak input] in
            if let input { self?.report(field, before: input.beforeCaret()) }
        }
        input.commands = { [weak self] selector, command in
            !command && self?.list.command(selector) == true || own(selector, command)
        }
        input.ended = { [weak self] in
            self?.list.close()
            ended()
        }
    }

    /// A line of help by the fields, which takes the room its row leaves it, its entries at its
    /// `trailing` end or at its leading one; `showHelp` fills it.
    func helpLine(identifier: String, trailing: Bool) -> KeyLegend {
        let line = KeyLegend(identifier: identifier, trailing: trailing)
        helpLines.append(line)
        return line
    }

    /// The prefixes the fields take, as `help` words them.
    func showHelp(_ help: gd_CompletionHelp) {
        let legend = GitDesk.list(help.legend, help.legend_len).map {
            KeyLegend.Entry(key: text($0.prefix), word: text($0.word))
        }
        let sentence = text(help.sentence)
        for line in helpLines { line.show(legend, saying: sentence) }
        for field in fields where field.accessibilityHelp() != sentence { field.setAccessibilityHelp(sentence) }
    }

    /// The list of `completion` under the caret of its field, while that field is typed into; none
    /// otherwise.
    func show(_ completion: gd_Completion?) {
        guard let completion, let editor = editor(of: completion.completionField) else { return list.close() }
        let rows = GitDesk.list(completion.items, completion.items_len).map {
            CompletionList.Row(kind: $0.kind, insert: text($0.insert), detail: text($0.detail), spaced: $0.spaced != 0,
                               code: $0.code != 0)
        }
        list.show(Array(rows), word: text(completion.word), in: editor)
    }

    /// The text editor of `field` while it has the focus.
    private func editor(of field: gd_CompletionField) -> NSTextView? {
        guard let editor = editors.first(where: { $0.field == field })?.editor(),
              editor.window?.firstResponder === editor else { return nil }
        return editor
    }

    /// Sends what `field` holds before its caret, which the core completes the word at the end of.
    private func report(_ field: gd_CompletionField) {
        guard let editor = editor(of: field) else { return }
        let text = editor.string as NSString
        report(field, before: text.substring(to: min(editor.selectedRange().location, text.length)))
    }

    /// Sends `before`, what `field` holds before its caret, while it has the focus.
    private func report(_ field: gd_CompletionField, before: String) {
        guard editor(of: field) != nil else { return }
        core.send(complete) { lend in
            gd_CompletionAt(completionField: field, beforeCaret: lend(before))
        }
    }
}

/// A borderless child window of the form's window that never becomes key, so the field keeps the
/// focus: ↓ and ↑ move its selection, Return and Tab insert the row selected, a click the row
/// clicked, and Escape closes it, as Xcode's completion list does.
@MainActor
final class CompletionList: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    /// A row: the symbol of its kind, what it inserts and its title or summary, whether a space
    /// follows what it inserts, and whether that is code, which a rich text editor sets as a code
    /// span.
    struct Row: Equatable {
        let kind: gd_CompletionKind
        let insert: String
        let detail: String
        let spaced: Bool
        let code: Bool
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
        // Over the window, as a menu is.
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

    /// The word, its trigger with it, replaced by what the row inserts and a space where the core
    /// says, as GitHub Desktop inserts one: an edit of the field as typing is, which the field sends.
    /// What is code is a code span in a rich text editor where it takes styles, the space after it
    /// not.
    private func insert(_ row: Int) {
        guard rows.indices.contains(row), let editor else { return }
        let caret = editor.selectedRange().location
        let length = min((word as NSString).length, caret)
        let range = NSRange(location: caret - length, length: length)
        let shown = rows[row]
        let text = shown.insert + (shown.spaced ? " " : "")
        close()
        guard editor.shouldChangeText(in: range, replacementString: text) else { return }
        if shown.code, let rich = editor as? RichTextView, rich.takesStyles, let storage = rich.textStorage {
            var plain = rich.typingAttributes
            plain[.richCode] = nil
            var code = plain
            code[.richCode] = true
            let inserted = NSMutableAttributedString(string: shown.insert, attributes: code)
            if shown.spaced { inserted.append(NSAttributedString(string: " ", attributes: plain)) }
            storage.replaceCharacters(in: range, with: inserted)
            rich.setSelectedRange(NSRange(location: range.location + inserted.length, length: 0))
            rich.typingAttributes = plain
        } else {
            editor.replaceCharacters(in: range, with: text)
        }
        editor.didChangeText()
    }

    func numberOfRows(in _: NSTableView) -> Int {
        rows.count
    }

    func tableView(_: NSTableView, viewFor _: NSTableColumn?, row: Int) -> NSView? {
        let shown = rows[row]
        let symbol = switch shown.kind {
        case GD_CompletionKind_issue: "number"
        case GD_CompletionKind_commit: "smallcircle.filled.circle"
        case GD_CompletionKind_person: "person"
        case GD_CompletionKind_keyword: "checkmark.circle"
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

/// A line of help of the prefixes a field takes, each drawn as a key, a small rounded box with a
/// hairline border, and its word after it: [#] issue  [c:] commit. It is one element for VoiceOver,
/// labelled by the core's sentence, which is also its tooltip. Where its room is short, it hides
/// entries from its end, each whole, so no key is cut.
@MainActor
final class KeyLegend: NSView {
    struct Entry: Equatable {
        let key: String
        let word: String
    }

    private let stack = NSStackView()
    /// The accessibility identifier, which those of its keys and words start with.
    private let name: String
    private var entries: [Entry] = []
    private var entryViews: [NSView] = []

    init(identifier: String, trailing: Bool) {
        name = identifier
        super.init(frame: .zero)
        setAccessibilityIdentifier(identifier)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 10
        stack.detachesHiddenViews = true
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            trailing ? stack.trailingAnchor.constraint(equalTo: trailingAnchor)
                : stack.leadingAnchor.constraint(equalTo: leadingAnchor),
        ])
        setContentHuggingPriority(.init(1), for: .horizontal)
        setContentCompressionResistancePriority(.init(1), for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// The entries of `legend`, and `sentence` as the tooltip and the label for VoiceOver.
    func show(_ legend: [Entry], saying sentence: String) {
        if toolTip != sentence {
            toolTip = sentence
            setAccessibilityLabel(sentence)
        }
        guard legend != entries else { return }
        entries = legend
        for view in entryViews { view.removeFromSuperview() }
        entryViews = legend.enumerated().map { place, entry in
            let word = NSTextField(labelWithString: entry.word)
            word.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            word.textColor = .secondaryLabelColor
            word.setAccessibilityIdentifier("\(name).word:\(place)")
            word.setAccessibilityElement(false)
            let key = KeyCap(entry.key, identifier: "\(name).key:\(place)")
            let view = row([key, word], spacing: 4)
            view.alignment = .centerY
            view.setAccessibilityElement(false)
            return view
        }
        for view in entryViews { stack.addArrangedSubview(view) }
        needsLayout = true
    }

    /// The entries that fit its width, from the first; the rest hidden.
    override func layout() {
        super.layout()
        var room = bounds.width
        var fits = true
        for (place, view) in entryViews.enumerated() {
            let width = view.fittingSize.width + (place == 0 ? 0 : stack.spacing)
            fits = fits && width <= room
            if fits { room -= width }
            if view.isHidden == fits { view.isHidden = !fits }
        }
    }

    /// The line takes the pointer as a whole, so its tooltip shows over its keys and words too.
    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    /// A key: the prefix in the small monospaced system font, in a rounded box of the system's fill
    /// with a hairline border of the separator's colour, at least as wide as it is tall.
    private final class KeyCap: NSView {
        init(_ key: String, identifier: String) {
            super.init(frame: .zero)
            let label = NSTextField(labelWithString: key)
            label.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
            label.textColor = .secondaryLabelColor
            label.alignment = .center
            label.setAccessibilityIdentifier(identifier)
            label.setAccessibilityElement(false)
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
                label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
                label.topAnchor.constraint(equalTo: topAnchor, constant: 1),
                label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1),
                widthAnchor.constraint(greaterThanOrEqualTo: heightAnchor),
            ])
            setAccessibilityElement(false)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func draw(_ dirtyRect: NSRect) {
            let line = 1 / (window?.backingScaleFactor ?? 2)
            let box = NSBezierPath(roundedRect: bounds.insetBy(dx: line / 2, dy: line / 2), xRadius: 4, yRadius: 4)
            NSColor.quaternarySystemFill.setFill()
            box.fill()
            box.lineWidth = line
            NSColor.separatorColor.setStroke()
            box.stroke()
        }
    }
}
