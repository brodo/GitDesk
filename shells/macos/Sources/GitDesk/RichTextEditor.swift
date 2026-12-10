// The rich text editor of an issue's text: a text view that shows a document of the core as it
// looks, its bar of format controls over it, and the commands of the Format menu, which act on the
// editor that has the focus (docs/ux/macos-conventions.md, "A text edited in place";
// docs/adr/0303-an-issues-text-is-a-document-read-from-markdown.md). Typing, the selection, undo and
// input methods are the text view's; after each change the editor reads the document back from
// its text (`RichText`) and reports it whole. A table is its grid, whose cells are edited too
// (RichTable.swift, RichTableEdit.swift).

import AppKit
import CGitDesk

/// A document of a form the core holds, edited as rich text in a box drawn as a form's text field,
/// under its bar of format controls. It sends its blocks after each change, and shows the core's
/// as `FormTextView` shows a text.
@MainActor
final class RichTextEditor: NSObject, NSTextViewDelegate {
    /// The bar and the text, one over the other.
    let view: NSStackView
    /// The text in its box, as tall as the view that holds it makes it.
    let box = FormTextView.FieldBox()
    let scroll = NSScrollView()
    let text: RichTextView
    /// The tables of the text, each a grid over its character.
    let tables: TableHost
    private let bar: FormatBar
    private let edited: ([RichBlock]) -> Void
    /// The document the core held at the last event that included every edit sent.
    private var held: [RichBlock]?
    /// What the field is for, over it while it is empty and its paragraph is body text.
    private let placeholder: NSTextField

    /// Takes a command of the text view before it does, with whether Command is held, as
    /// `FormTextView.commands` does.
    var commands: (Selector, Bool) -> Bool = { _, _ in false }
    /// What the text does once it is left.
    var ended: () -> Void = {}
    /// What the text does after each change is sent.
    var typed: () -> Void = {}
    /// Where the text stands in its box, which the text read keeps beside it (`RichTextReader`).
    static let inset = NSSize(width: 3, height: 6)

    /// `placeholder` stands in the field while it is empty, as a text field's does; VoiceOver reads
    /// it as the text view's placeholder.
    init(identifier: String, placeholder: String = "", edited: @escaping ([RichBlock]) -> Void) {
        self.placeholder = FormTextView.Unclickable(labelWithString: placeholder)
        let storage = NSTextStorage()
        let layout = RichLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)
        text = RichTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 100), textContainer: container)
        tables = TableHost(identifier: identifier, editable: true)
        bar = FormatBar(identifier: identifier)
        self.edited = edited
        view = column([bar.view, box], spacing: 6)
        super.init()
        box.bezeled = true
        text.isVerticallyResizable = true
        text.isHorizontallyResizable = false
        text.autoresizingMask = [.width]
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        text.minSize = .zero
        text.drawsBackground = false
        text.isRichText = true
        text.importsGraphics = false
        text.allowsImageEditing = false
        text.usesFontPanel = false
        text.usesRuler = false
        text.usesInspectorBar = false
        text.allowsUndo = true
        text.isAutomaticLinkDetectionEnabled = false
        text.textContainerInset = RichTextEditor.inset
        text.setAccessibilityIdentifier(identifier)
        text.typingAttributes = RichText.typing(.paragraph(), [:], first: true)
        text.delegate = self
        text.changed = { [unowned self] in changed() }
        layout.trailing = { [unowned self] in trailing() }
        tables.text = text
        layout.delegate = tables
        text.tables = tables
        tables.changed = { [unowned self] in changed() }
        tables.moved = { [unowned self] in bar.refresh() }
        tables.ended = { [unowned self] in ended() }
        tables.commands = { [unowned self] selector in command(selector) }
        scroll.documentView = text
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.pin(to: box)
        bar.view.widthAnchor.constraint(equalTo: view.widthAnchor).isActive = true
        box.widthAnchor.constraint(equalTo: view.widthAnchor).isActive = true
        bar.editor = text
        self.placeholder.textColor = .placeholderTextColor
        self.placeholder.font = .systemFont(ofSize: RichText.bodySize)
        self.placeholder.setAccessibilityElement(false)
        self.placeholder.setAccessibilityIdentifier("\(identifier).placeholder")
        self.placeholder.translatesAutoresizingMaskIntoConstraints = false
        self.placeholder.isHidden = placeholder.isEmpty
        text.setAccessibilityPlaceholderValue(placeholder)
        text.addSubview(self.placeholder)
        NSLayoutConstraint.activate([
            self.placeholder.leadingAnchor.constraint(equalTo: text.leadingAnchor,
                                                      constant: text.textContainerInset.width
                                                          + (text.textContainer?.lineFragmentPadding ?? 5)),
            self.placeholder.topAnchor.constraint(equalTo: text.topAnchor, constant: text.textContainerInset.height),
        ])
    }

    /// The placeholder shows while the text is empty and the paragraph to be typed is body text, as
    /// a heading's size or a list's marker would stand where it is drawn.
    private func showPlaceholder() {
        let typing = (text.typingAttributes[.richBlock] as? BlockStyle)?.shape
        let body = typing.map { $0.kind == GD_BlockKind_paragraph && $0.listDepth == 0 && $0.quoteDepth == 0 } ?? true
        placeholder.isHidden = placeholder.stringValue.isEmpty || !text.string.isEmpty || !body
    }

    /// The blocks the text holds.
    var blocks: [RichBlock] {
        RichText.blocks(of: text.textStorage ?? NSTextStorage(), trailing: trailing())
    }

    /// The block of the last paragraph where it has no character, which the typing holds.
    private func trailing() -> BlockStyle? {
        let string = text.string as NSString
        guard string.length == 0 || string.hasSuffix("\n") else { return nil }
        return text.typingAttributes[.richBlock] as? BlockStyle
    }

    /// Shows the document the core holds, if the event includes every edit sent, where it changed
    /// since the last event and differs from the text's: a comment written empties the field, and
    /// the echo of what was typed leaves the text and its caret as they are.
    func show(_ blocks: [RichBlock], current: Bool) {
        guard current else { return }
        defer {
            held = blocks
            showPlaceholder()
        }
        guard blocks != held, blocks != self.blocks, let storage = text.textStorage else { return }
        if tables.focused != nil { text.window?.makeFirstResponder(text) }
        storage.setAttributedString(RichText.attributed(blocks))
        RichText.normalize(storage)
        RichText.restyle(storage)
        let end = (storage.string as NSString).length
        text.setSelectedRange(NSRange(location: end, length: 0))
        let last = end > 0 ? storage.attribute(.richBlock, at: end - 1, effectiveRange: nil) as? BlockStyle : nil
        text.typingAttributes = RichText.typing(last ?? .paragraph(), end > 0 ? storage.attributes(at: end - 1,
                                                                                                   effectiveRange: nil)
            : [:], first: end == 0)
        bar.refresh()
    }

    /// The cell of a table of the text that has the focus.
    var focusedCell: TableCellView? {
        tables.focused
    }

    /// What the text holds before its caret, within its block: from the start of its paragraph, or
    /// of its code block, a line broken within it a line feed; in a cell, from the cell's start.
    func beforeCaret() -> String {
        if let cell = focusedCell { return cell.beforeCaret() }
        let string = text.string as NSString
        let caret = min(text.selectedRange().location, string.length)
        var start = string.paragraphRange(for: NSRange(location: caret, length: 0)).location
        if let storage = text.textStorage, start < string.length,
           let style = storage.attribute(.richBlock, at: start, effectiveRange: nil) as? BlockStyle, style.multiline {
            while start > 0,
                  storage.attribute(.richBlock, at: start - 1, effectiveRange: nil) as? BlockStyle === style {
                start = string.paragraphRange(for: NSRange(location: start - 1, length: 0)).location
            }
        }
        return string.substring(with: NSRange(location: start, length: caret - start))
            .replacingOccurrences(of: RichText.lineBreak, with: "\n").replacingOccurrences(of: RichText.attachment,
                                                                                          with: "")
    }

    // ---- the text view's delegate ----

    func textDidChange(_: Notification) {
        changed()
    }

    /// After a change of the text or of a block: each paragraph made one block again and drawn as
    /// it, the typing given the block of its paragraph, the blocks sent, the bar shown as it is.
    private func changed() {
        if let storage = text.textStorage, !text.hasMarkedText() {
            RichText.normalize(storage)
            RichText.restyle(storage)
            text.fixTyping()
        }
        edited(blocks)
        bar.refresh()
        showPlaceholder()
        typed()
    }

    /// The typing takes the block of the paragraph the caret moved to, where the text view would
    /// give it that of the character before it, the line feed of the paragraph before.
    func textViewDidChangeSelection(_: Notification) {
        if !text.hasMarkedText() { text.fixTyping() }
        bar.refresh()
        showPlaceholder()
    }

    func textDidEndEditing(_: Notification) {
        ended()
    }

    /// Whether `commands` takes `selector`, of the text or of a cell, with whether Command is held.
    private func command(_ selector: Selector) -> Bool {
        let event = NSApp.currentEvent
        let command = event?.modifierFlags.contains(.command) == true
        // The text system binds ⌘Return to no command, and sends it as `noop:`.
        let commandReturn = command && event?.type == .keyDown && event?.charactersIgnoringModifiers == "\r"
        return commands(commandReturn ? #selector(NSResponder.insertNewline(_:)) : selector, command)
    }

    func textView(_: NSTextView, doCommandBy selector: Selector) -> Bool {
        let event = NSApp.currentEvent
        if command(selector) || text.tableCommand(selector) { return true }
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            return text.newline(breaking: event?.modifierFlags.contains(.shift) == true)
        case #selector(NSResponder.insertTab(_:)): return text.indent(by: 1) || text.leave(forward: true)
        case #selector(NSResponder.insertBacktab(_:)): return text.indent(by: -1) || text.leave(forward: false)
        case #selector(NSResponder.deleteBackward(_:)): return text.deleteAtStart()
        default: return false
        }
    }
}

/// The text view of the editor: its keys of lists and blocks, the commands of the Format menu and of
/// the bar, a click on a task's checkbox, and paste of rich text reduced to what the editor knows.
@MainActor
final class RichTextView: NSTextView {
    /// What a command that changes blocks does after the change, as the delegate does after typing.
    var changed: () -> Void = {}
    /// The tables of the text, which the editor holds.
    weak var tables: TableHost?

    private var storage: NSTextStorage { textStorage ?? NSTextStorage() }

    /// ⌘I is Italic's while the editor has the focus, New Issue…'s otherwise.
    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { MainMenu.italicTakesKey(true) }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { MainMenu.italicTakesKey(false) }
        return resigned
    }
    private var string16: NSString { string as NSString }

    // ---- what is at the caret ----

    /// The paragraphs of the selection: each range, and its block; the last paragraph, where it
    /// has no character, as an empty range at the end with the block of the typing.
    func selectedParagraphs() -> [(range: NSRange, style: BlockStyle)] {
        let selection = selectedRange()
        let length = string16.length
        var out: [(NSRange, BlockStyle)] = []
        if selection.location < length {
            let whole = string16.paragraphRange(for: selection)
            for (paragraph, _) in RichText.paragraphs(string16) where NSIntersectionRange(paragraph, whole).length > 0 {
                out.append((paragraph, style(at: paragraph.location)))
            }
        }
        if NSMaxRange(selection) == length, length == 0 || string16.hasSuffix("\n") {
            out.append((NSRange(location: length, length: 0),
                        typingAttributes[.richBlock] as? BlockStyle ?? .paragraph()))
        } else if out.isEmpty, length > 0 {
            let last = string16.paragraphRange(for: NSRange(location: length - 1, length: 0))
            out.append((last, style(at: last.location)))
        }
        return out
    }

    private func style(at location: Int) -> BlockStyle {
        storage.attribute(.richBlock, at: location, effectiveRange: nil) as? BlockStyle ?? .paragraph()
    }

    /// The block of the caret's paragraph.
    var caretStyle: BlockStyle {
        selectedParagraphs().first?.style ?? .paragraph()
    }

    /// Gives the typing the block of the caret's paragraph, and to a last paragraph with no
    /// character that shares the block of the one before it, as Return at the end makes, the block
    /// after it.
    func fixTyping() {
        let length = string16.length
        let caret = selectedRange().location
        var style = caretStyle
        if caret == length, length > 0, string16.hasSuffix("\n"), !style.multiline,
           self.style(at: length - 1) === style {
            style = style.next
        }
        // Beside a table, what is typed is a paragraph of its own.
        if style.kind == GD_BlockKind_tableCell { style = style.next }
        typingAttributes = RichText.typing(style, typingAttributes, first: caret == 0)
    }

    /// Sets the block of each paragraph of the selection to what `change` makes of it, as one change
    /// that undo takes back.
    func setBlocks(_ change: ([BlockStyle]) -> [BlockStyle]) {
        let paragraphs = selectedParagraphs()
        let made = change(paragraphs.map(\.style))
        let whole = paragraphs.reduce(paragraphs.first?.range ?? selectedRange()) { NSUnionRange($0, $1.range) }
        for ((range, _), style) in zip(paragraphs, made) where range.length == 0 {
            typingAttributes = RichText.typing(style, typingAttributes, first: range.location == 0)
        }
        if whole.length > 0 {
            guard shouldChangeText(in: whole, replacementString: nil) else { return }
            storage.beginEditing()
            for ((range, _), style) in zip(paragraphs, made) where range.length > 0 {
                storage.addAttribute(.richBlock, value: style, range: range)
                if style.multiline { RichText.inline.forEach { storage.removeAttribute($0, range: range) } }
            }
            storage.endEditing()
            didChangeText()
        } else {
            changed()
        }
    }

    // ---- the keys of blocks ----

    /// Return: a line broken within the paragraph with Shift; a list ended on an empty item, and a
    /// code block on an empty last line. Otherwise the text view's, after which the paragraph
    /// made takes the block after its own.
    func newline(breaking: Bool) -> Bool {
        guard let (range, style) = selectedParagraphs().first, selectedRange().length == 0, !besideTable else {
            return false
        }
        let empty = string16.substring(with: range).trimmingCharacters(in: .newlines).isEmpty
        if breaking, !style.multiline {
            insertText(RichText.lineBreak, replacementRange: selectedRange())
            return true
        }
        if style.kind == GD_BlockKind_listItem, empty {
            setBlocks { $0.map { _ in .paragraph(quoteDepth: style.shape.quoteDepth) } }
            return true
        }
        if style.multiline, empty, range.location > 0, self.style(at: range.location - 1) === style,
           NSMaxRange(range) >= string16.length || self.style(at: NSMaxRange(range)) !== style {
            setBlocks { $0.map { _ in .paragraph(quoteDepth: style.shape.quoteDepth) } }
            return true
        }
        return false
    }

    /// Tab and ⇧Tab in an item of a list: the item a level deeper, no deeper than one under the
    /// item before it, or a level shallower, no shallower than the list.
    func indent(by step: Int) -> Bool {
        let paragraphs = selectedParagraphs()
        guard paragraphs.allSatisfy({ $0.style.kind == GD_BlockKind_listItem }), let first = paragraphs.first
        else { return false }
        let before = first.range.location > 0 ? style(at: first.range.location - 1) : nil
        let deepest = before.map { $0.shape.listDepth + 1 } ?? 1
        setBlocks { styles in
            styles.map { style in
                let most = Int(max(deepest, style.shape.listDepth))
                let depth = min(max(Int(style.shape.listDepth) + step, 1), most)
                return style.with { $0.listDepth = UInt32(depth) }
            }
        }
        return true
    }

    /// Tab and ⇧Tab outside a list, a code block and a source: the focus to the next or the previous
    /// control, as a form's field gives it, since an indent means nothing in Markdown's paragraph. A
    /// code block takes the tab as text.
    func leave(forward: Bool) -> Bool {
        guard !caretStyle.multiline, let window else { return false }
        if forward { window.selectNextKeyView(nil) } else { window.selectPreviousKeyView(nil) }
        return true
    }

    /// Delete at the start of an item, a heading or a quote makes it a paragraph first, as Notes
    /// does: an item leaves its list, a quote one level of quotes.
    func deleteAtStart() -> Bool {
        guard selectedRange().length == 0, let (range, style) = selectedParagraphs().first,
              selectedRange().location == range.location else { return false }
        let shape = style.shape
        if shape.kind == GD_BlockKind_listItem || shape.kind == GD_BlockKind_heading {
            setBlocks { $0.map { $0.with { $0 = RichBlock(kind: GD_BlockKind_paragraph, quoteDepth: shape.quoteDepth,
                                                           readFrom: shape.readFrom) } } }
            return true
        }
        if shape.quoteDepth > 0, shape.kind == GD_BlockKind_paragraph {
            setBlocks { $0.map { $0.with { $0.quoteDepth -= 1 } } }
            return true
        }
        return false
    }

    // ---- the commands of the Format menu and the bar ----

    /// The kinds of a paragraph the Format menu and the bar set: Body, the headings 1 to 3, the
    /// three lists, a quote, a code block.
    enum Kind: Int {
        case body, heading1, heading2, heading3, bulleted, numbered, checklist, quote, codeBlock
    }

    /// The styles of a text the Format menu and the bar set.
    enum Style: Int {
        case bold, italic, strike, code

        var key: NSAttributedString.Key {
            [.richBold, .richItalic, .richStrike, .richCode][rawValue]
        }
    }

    /// Whether the paragraphs of the selection are all of `kind`.
    func holds(_ kind: Kind) -> Bool {
        let styles = selectedParagraphs().map(\.style)
        guard !styles.isEmpty else { return false }
        return styles.allSatisfy { style in
            let shape = style.shape
            switch kind {
            case .body: return shape.kind == GD_BlockKind_paragraph
            case .heading1, .heading2, .heading3:
                return shape.kind == GD_BlockKind_heading && Int(shape.level) == kind.rawValue
            case .bulleted: return shape.kind == GD_BlockKind_listItem && shape.marker == GD_ListMarker_bullet
            case .numbered: return shape.kind == GD_BlockKind_listItem && shape.marker == GD_ListMarker_number
            case .checklist:
                return shape.kind == GD_BlockKind_listItem
                    && (shape.marker == GD_ListMarker_task || shape.marker == GD_ListMarker_taskDone)
            case .quote: return shape.quoteDepth > 0
            case .codeBlock: return shape.kind == GD_BlockKind_codeBlock
            }
        }
    }

    /// Whether the selection, or the typing where nothing is selected, has `style`.
    func holds(_ style: Style) -> Bool {
        let selection = selectedRange()
        guard selection.length > 0 else { return typingAttributes[style.key] != nil }
        var all = true
        storage.enumerateAttribute(style.key, in: selection) { value, _, stop in
            if value == nil {
                all = false
                stop.pointee = true
            }
        }
        return all
    }

    /// The style the bar's pop-up names of each paragraph of the selection: a heading's level, or 0,
    /// Body, for every other block, as a list's item, a quote and a code block are the bar's lists
    /// and blocks.
    var paragraphLevels: Set<Int> {
        Set(selectedParagraphs().map { $0.style.kind == GD_BlockKind_heading ? Int($0.style.shape.level) : 0 })
    }

    /// Whether the kind of a paragraph can be set where the selection is: not in what the editor
    /// doesn't know nor beside a table.
    var takesKinds: Bool {
        isEditable && !selectedParagraphs().contains {
            $0.style.kind == GD_BlockKind_opaque || $0.style.kind == GD_BlockKind_tableCell
        }
    }

    /// Makes the paragraphs of the selection headings of `level`, or, at 0, their headings body
    /// text, each other block left as it is: the bar's pop-up, whose Body a list's item, a quote and
    /// a code block are already.
    func setLevel(_ level: Int) {
        if let kind = Kind(rawValue: level), level > 0 { return format(kind) }
        setBlocks { styles in
            styles.map { style in
                style.kind != GD_BlockKind_heading ? style : style.with {
                    $0 = RichBlock(kind: GD_BlockKind_paragraph, quoteDepth: $0.quoteDepth, readFrom: $0.readFrom)
                }
            }
        }
    }

    /// Makes the paragraphs of the selection `kind`, or, a list, a quote or a code block they all
    /// are already, paragraphs again.
    func format(_ kind: Kind) {
        let off = holds(kind) && [.bulleted, .numbered, .checklist, .quote, .codeBlock].contains(kind)
        setBlocks { styles in
            guard let first = styles.first else { return styles }
            switch kind {
            case .codeBlock where !off:
                // One code block of the paragraphs, read from the first's block.
                let block = first.with { $0 = RichBlock(kind: GD_BlockKind_codeBlock, quoteDepth: $0.quoteDepth,
                                                        readFrom: $0.readFrom) }
                return styles.map { _ in block }
            case .codeBlock:
                return styles.enumerated().map { place, style in
                    style.with { $0 = RichBlock(kind: GD_BlockKind_paragraph, quoteDepth: $0.quoteDepth,
                                                readFrom: place == 0 ? $0.readFrom : nil) }
                }
            case .quote:
                return styles.map { $0.with { $0.quoteDepth = off ? 0 : max($0.quoteDepth, 1) } }
            default:
                return styles.map { style in
                    style.with { shape in
                        let paragraph = RichBlock(kind: GD_BlockKind_paragraph, quoteDepth: shape.quoteDepth,
                                                  readFrom: shape.readFrom)
                        switch kind {
                        case .heading1, .heading2, .heading3:
                            shape = paragraph
                            shape.kind = GD_BlockKind_heading
                            shape.level = UInt32(kind.rawValue)
                        case .bulleted, .numbered, .checklist:
                            if off { return shape = paragraph }
                            let marker = [GD_ListMarker_bullet, GD_ListMarker_number, GD_ListMarker_task][
                                kind.rawValue - Kind.bulleted.rawValue]
                            let done = shape.marker == GD_ListMarker_taskDone && marker == GD_ListMarker_task
                            let depth = max(shape.listDepth, 1)
                            shape = paragraph
                            shape.kind = GD_BlockKind_listItem
                            shape.listDepth = depth
                            shape.marker = done ? GD_ListMarker_taskDone : marker
                            shape.number = 1
                        default:
                            shape = paragraph
                        }
                    }
                }
            }
        }
    }

    /// Turns `style` on over the selection, or off where all of it has it; with nothing selected,
    /// for what is typed next.
    func toggle(_ style: Style) {
        let selection = selectedRange()
        let on = !holds(style)
        guard selection.length > 0 else {
            typingAttributes[style.key] = on ? true : nil
            typingAttributes = RichText.typing(caretStyle, typingAttributes, first: selection.location == 0)
            changed()
            return
        }
        guard shouldChangeText(in: selection, replacementString: nil) else { return }
        storage.beginEditing()
        if on { storage.addAttribute(style.key, value: true, range: selection) } else {
            storage.removeAttribute(style.key, range: selection)
        }
        storage.endEditing()
        didChangeText()
    }

    /// Whether a style of text can be set where the selection is: not in a code block, in what the
    /// editor doesn't know nor beside a table.
    var takesStyles: Bool {
        isEditable && !selectedParagraphs().contains { $0.style.multiline || $0.style.kind == GD_BlockKind_tableCell }
    }

    @objc func formatKind(_ sender: Any?) {
        guard let tag = (sender as? NSMenuItem)?.tag, let kind = Kind(rawValue: tag) else { return }
        format(kind)
    }

    @objc func formatStyle(_ sender: Any?) {
        guard let tag = (sender as? NSMenuItem)?.tag, let style = Style(rawValue: tag), takesStyles else { return }
        toggle(style)
    }

    @objc func formatLink(_: Any?) {
        guard takesStyles else { return }
        LinkPopover.open(over: self)
    }

    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(formatKind(_:)):
            let kind = Kind(rawValue: item.tag)
            item.state = kind.map(holds) == true ? .on : .off
            return takesKinds
        case #selector(formatStyle(_:)):
            item.state = Style(rawValue: item.tag).map(holds) == true && takesStyles ? .on : .off
            return takesStyles
        case #selector(formatLink(_:)):
            return takesStyles
        case #selector(insertTable(_:)):
            return canInsertTable
        default:
            return super.validateMenuItem(item)
        }
    }

    // ---- the mouse, the context menu and paste ----

    /// A click on a task's checkbox checks or unchecks it; any other is the text view's.
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let layout = layoutManager as? RichLayoutManager, let container = textContainer,
           let paragraph = layout.checkbox(at: NSPoint(x: point.x - textContainerOrigin.x,
                                                       y: point.y - textContainerOrigin.y), in: container) {
            let style = self.style(at: paragraph.location)
            let done = style.shape.marker == GD_ListMarker_taskDone
            if shouldChangeText(in: paragraph, replacementString: nil) {
                storage.addAttribute(.richBlock, value: style.with {
                    $0.marker = done ? GD_ListMarker_task : GD_ListMarker_taskDone
                }, range: paragraph)
                didChangeText()
            }
            return
        }
        super.mouseDown(with: event)
    }

    /// The text view's menu without its Font submenu, whose fonts and styles the editor doesn't
    /// keep: the Format menu's commands are the editor's.
    override func menu(for event: NSEvent) -> NSMenu? {
        guard let menu = super.menu(for: event) else { return nil }
        RichTextView.withoutFonts(menu)
        return menu
    }

    /// `menu` without the submenu of fonts a text view's context menu has.
    static func withoutFonts(_ menu: NSMenu) {
        let fonts: Set<Selector> = [#selector(NSFontManager.addFontTrait(_:)), #selector(NSText.underline(_:)),
                                    #selector(NSFontManager.orderFrontFontPanel(_:))]
        for item in menu.items where item.submenu?.items.contains(where: { $0.action.map(fonts.contains) == true })
            == true {
            menu.removeItem(item)
        }
    }

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        isEditable ? [.richBlocks] + super.readablePasteboardTypes : super.readablePasteboardTypes
    }

    /// The blocks of an editor's text are pasted as they were: several, or a table, on lines of
    /// their own, each its block, a task's state too; the text of one paragraph with its styles and
    /// links, in the block of the paragraph it lands in. Rich text from elsewhere pasted or dropped
    /// keeps what the editor knows, `RichText.reduced`, and takes the block of the paragraph it lands
    /// in; plain text is the text view's.
    override func readSelection(from board: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        if type == .richBlocks {
            guard let blocks = RichBlocks.read(board) else {
                let rich = (board.types ?? []).first { [.rtf, .rtfd, .html].contains($0) }
                return readSelection(from: board, type: rich ?? .string)
            }
            if blocks.contains(where: { $0.kind == GD_BlockKind_tableCell }) { return paste(blocks) }
            if blocks.count > 1, !caretStyle.multiline { return paste(blocks) }
            let runs = NSMutableAttributedString()
            for (place, block) in blocks.enumerated() {
                if place > 0 { runs.append(NSAttributedString(string: "\n")) }
                for run in block.runs { runs.append(RichText.text(of: run)) }
            }
            return insertPasted(runs)
        }
        let rich: [NSPasteboard.PasteboardType] = [.rtf, .rtfd, .html, .init("com.apple.flat-rtfd")]
        guard rich.contains(type),
              let pasted = board.readObjects(forClasses: [NSAttributedString.self])?.first as? NSAttributedString
        else { return super.readSelection(from: board, type: type) }
        return insertPasted(RichText.reduced(pasted))
    }

    /// `pasted`, of the editor's styles alone, in place of the selection, in the block of the
    /// paragraph it lands in: as plain text in a code block or a source.
    private func insertPasted(_ pasted: NSAttributedString) -> Bool {
        let range = rangeForUserTextChange
        guard range.location != NSNotFound else { return false }
        let style = caretStyle
        let reduced = NSMutableAttributedString(attributedString: style.multiline
            ? NSAttributedString(string: pasted.string) : pasted)
        reduced.addAttribute(.richBlock, value: style, range: NSRange(location: 0, length: reduced.length))
        guard shouldChangeText(in: range, replacementString: reduced.string) else { return false }
        storage.replaceCharacters(in: range, with: reduced)
        didChangeText()
        setSelectedRange(NSRange(location: range.location + reduced.length, length: 0))
        return true
    }
}

/// The layout manager of the editor, which draws what a block shows beside its text: an item's
/// marker or checkbox, a quote's bars, a code block's fill.
final class RichLayoutManager: NSLayoutManager {
    /// The block of the last paragraph where it has no character, which the typing holds.
    var trailing: () -> BlockStyle? = { nil }

    /// The paragraphs of `characters`, each code block whole as one.
    private func blocks(in characters: NSRange) -> [(range: NSRange, style: BlockStyle)] {
        guard let storage = textStorage, storage.length > 0 else { return [] }
        let string = storage.string as NSString
        var out: [(NSRange, BlockStyle)] = []
        for (paragraph, _) in RichText.paragraphs(string) {
            let style = storage.attribute(.richBlock, at: paragraph.location, effectiveRange: nil) as? BlockStyle
                ?? .paragraph()
            if style.multiline, let last = out.last, last.1 === style {
                out[out.count - 1].0 = NSUnionRange(last.0, paragraph)
            } else {
                out.append((paragraph, style))
            }
        }
        return out.filter {
            NSIntersectionRange($0.0, characters).length > 0 || NSMaxRange($0.0) == characters.location
        }
    }

    /// Where the text of the first line of the paragraph at `glyph` starts, and its baseline.
    private func start(of glyph: Int, _ style: BlockStyle, in container: NSTextContainer) -> (x: CGFloat, y: CGFloat) {
        let line = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let indent = RichText.indent(of: style)
        return (line.minX + container.lineFragmentPadding + indent, line.minY + location(forGlyphAt: glyph).y)
    }

    override func drawBackground(forGlyphRange glyphs: NSRange, at origin: NSPoint) {
        super.drawBackground(forGlyphRange: glyphs, at: origin)
        guard let storage = textStorage, let container = textContainers.first else { return }
        let characters = characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let blocks = blocks(in: characters)
        for (place, (range, style)) in blocks.enumerated() {
            let shown = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            guard shown.length > 0 else { continue }
            let first = lineFragmentRect(forGlyphAt: shown.location, effectiveRange: nil)
            let lastGlyph = NSMaxRange(shown) - 1
            let quotedNext = place + 1 < blocks.count && blocks[place + 1].style.shape.quoteDepth > 0
            let bottom = quotedNext ? lineFragmentRect(forGlyphAt: lastGlyph, effectiveRange: nil).maxY
                : lineFragmentUsedRect(forGlyphAt: lastGlyph, effectiveRange: nil).maxY
            let left = origin.x + first.minX + container.lineFragmentPadding
            for depth in 0 ..< Int(style.shape.quoteDepth) {
                NSColor.separatorColor.setFill()
                NSBezierPath(roundedRect: NSRect(x: left + CGFloat(depth) * RichText.quoteIndent + 2,
                                                 y: origin.y + first.minY, width: 3, height: bottom - first.minY),
                             xRadius: 1.5, yRadius: 1.5).fill()
            }
            if style.kind == GD_BlockKind_codeBlock {
                let inset = CGFloat(style.shape.quoteDepth) * RichText.quoteIndent
                    + CGFloat(style.shape.listDepth) * RichText.listIndent
                let last = lineFragmentUsedRect(forGlyphAt: lastGlyph, effectiveRange: nil)
                NSColor.quaternarySystemFill.setFill()
                NSBezierPath(roundedRect: NSRect(x: left + inset, y: origin.y + first.minY - 4,
                                                 width: first.width - 2 * container.lineFragmentPadding - inset,
                                                 height: last.maxY - first.minY + 8),
                             xRadius: 5, yRadius: 5).fill()
            }
            if style.kind == GD_BlockKind_listItem {
                let font = storage.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont
                    ?? .systemFont(ofSize: RichText.bodySize)
                let (x, baseline) = start(of: shown.location, style, in: container)
                drawMarker(style, font: font, x: origin.x + x, baseline: origin.y + baseline)
            }
        }
        // An item begun at the end, which has no character yet.
        if let style = trailing(), style.kind == GD_BlockKind_listItem, extraLineFragmentRect.height > 0,
           NSMaxRange(characters) >= storage.length {
            let font = NSFont.systemFont(ofSize: RichText.bodySize)
            let line = extraLineFragmentRect
            drawMarker(style, font: font,
                       x: origin.x + line.minX + container.lineFragmentPadding + RichText.indent(of: style),
                       baseline: origin.y + line.minY + font.ascender)
        }
    }

    /// The marker of an item whose text starts at `x`: its bullet, its number or its checkbox.
    private func drawMarker(_ style: BlockStyle, font: NSFont, x: CGFloat, baseline: CGFloat) {
        let shape = style.shape
        if shape.marker == GD_ListMarker_task || shape.marker == GD_ListMarker_taskDone {
            let done = shape.marker == GD_ListMarker_taskDone
            let rect = RichLayoutManager.checkboxRect(x: x, baseline: baseline, font: font)
            let configuration = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
                .applying(.init(paletteColors: [done ? .controlAccentColor : .secondaryLabelColor]))
            NSImage(systemSymbolName: done ? "checkmark.square.fill" : "square", accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration)?
                .draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            return
        }
        guard shape.marker == GD_ListMarker_number else {
            // A bullet by its depth, as Notes draws them: a disc, a circle, a square, on the middle
            // of the lowercase letters.
            let side: CGFloat = 5
            let rect = NSRect(x: x - 9 - side, y: baseline - font.xHeight / 2 - side / 2, width: side, height: side)
            NSColor.secondaryLabelColor.set()
            switch Int(max(shape.listDepth, 1) - 1) % 3 {
            case 0: NSBezierPath(ovalIn: rect).fill()
            case 1:
                let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5))
                circle.lineWidth = 1
                circle.stroke()
            default: NSBezierPath(rect: rect).fill()
            }
            return
        }
        let number = shape.number
        let drawn = NSAttributedString(string: "\(number).", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: font.pointSize, weight: .regular),
            .foregroundColor: NSColor.secondaryLabelColor,
        ])
        let size = drawn.size()
        drawn.draw(at: NSPoint(x: x - 6 - size.width, y: baseline - font.ascender))
    }

    /// The checkbox of a task whose text starts at `x`, centred on its first line's lowercase.
    static func checkboxRect(x: CGFloat, baseline: CGFloat, font: NSFont) -> NSRect {
        NSRect(x: x - 19, y: baseline - font.xHeight / 2 - 7, width: 14, height: 14)
    }

    /// The paragraph of the task whose checkbox is at `point`, in the coordinates of `container`.
    func checkbox(at point: NSPoint, in container: NSTextContainer) -> NSRange? {
        guard let storage = textStorage, storage.length > 0 else { return nil }
        let glyph = glyphIndex(for: point, in: container)
        let character = characterIndexForGlyph(at: glyph)
        guard character < storage.length else { return nil }
        let paragraph = (storage.string as NSString).paragraphRange(for: NSRange(location: character, length: 0))
        guard let style = storage.attribute(.richBlock, at: paragraph.location, effectiveRange: nil) as? BlockStyle,
              style.kind == GD_BlockKind_listItem,
              style.shape.marker == GD_ListMarker_task || style.shape.marker == GD_ListMarker_taskDone
        else { return nil }
        let first = glyphIndexForCharacter(at: paragraph.location)
        let font = storage.attribute(.font, at: paragraph.location, effectiveRange: nil) as? NSFont
            ?? .systemFont(ofSize: RichText.bodySize)
        let (x, baseline) = start(of: first, style, in: container)
        return RichLayoutManager.checkboxRect(x: x, baseline: baseline, font: font).insetBy(dx: -3, dy: -3)
            .contains(point) ? paragraph : nil
    }
}

/// The bar of format controls over the editor, each with the core's word as its label and help:
/// the pop-up button of a paragraph's kind, the styles of a text, Add Link…, the lists, Quote and
/// Code Block. Each acts on its editor, which keeps the focus, and shows what is in effect there.
@MainActor
final class FormatBar: NSObject {
    let view: NSStackView
    weak var editor: RichTextView?
    private let kind = NSPopUpButton(frame: .zero, pullsDown: false)
    private let styles: NSSegmentedControl
    private let link: NSSegmentedControl
    private let lists: NSSegmentedControl
    private let blocks: NSSegmentedControl

    init(identifier: String) {
        func segments(_ items: [(String, String)], name: String, tracking: NSSegmentedControl.SwitchTracking)
            -> NSSegmentedControl {
            let images = items.map {
                NSImage(systemSymbolName: $0.0, accessibilityDescription: $0.1) ?? NSImage()
            }
            let control = NSSegmentedControl(images: images, trackingMode: tracking, target: nil, action: nil)
            control.controlSize = .small
            control.segmentStyle = .separated
            control.refusesFirstResponder = true
            control.setAccessibilityIdentifier("\(identifier).format.\(name)")
            for (place, item) in items.enumerated() {
                control.setToolTip(item.1, forSegment: place)
                control.setWidth(26, forSegment: place)
            }
            return control
        }
        styles = segments([("bold", GD_TEXT_bold), ("italic", GD_TEXT_italic),
                           ("strikethrough", GD_TEXT_strikethrough),
                           ("chevron.left.forwardslash.chevron.right", GD_TEXT_code)],
                          name: "styles", tracking: .selectAny)
        link = segments([("link", GD_TEXT_add_link_ellipsis)], name: "link", tracking: .momentary)
        lists = segments([("list.bullet", GD_TEXT_bulleted_list), ("list.number", GD_TEXT_numbered_list),
                          ("checklist", GD_TEXT_checklist)], name: "lists", tracking: .selectAny)
        blocks = segments([("text.quote", GD_TEXT_quote), ("curlybraces", GD_TEXT_code_block)],
                          name: "blocks", tracking: .selectAny)
        kind.controlSize = .small
        kind.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        kind.addItems(withTitles: [GD_TEXT_body, GD_TEXT_heading_1, GD_TEXT_heading_2, GD_TEXT_heading_3])
        // The title of styles that are mixed, which the menu doesn't offer and checks nothing for.
        let mixed = NSMenuItem(title: GD_TEXT_mixed_paragraph_styles, action: nil, keyEquivalent: "")
        mixed.isHidden = true
        kind.menu?.addItem(mixed)
        kind.refusesFirstResponder = true
        kind.setAccessibilityIdentifier("\(identifier).format.kind")
        kind.setAccessibilityLabel(GD_TEXT_paragraph_style)
        kind.toolTip = GD_TEXT_paragraph_style
        let rest = NSView()
        rest.setContentHuggingPriority(.init(1), for: .horizontal)
        view = row([kind, styles, link, lists, blocks, rest], spacing: 8)
        view.alignment = .centerY
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.toolbar)
        view.setAccessibilityLabel(GD_TEXT_format_bar)
        view.setAccessibilityIdentifier("\(identifier).format")
        super.init()
        for control in [kind, styles, link, lists, blocks] as [NSControl] {
            control.target = self
            control.action = #selector(acted(_:))
        }
    }

    @objc private func acted(_ sender: NSControl) {
        guard let editor, editor.isEditable else { return }
        // In a cell, which keeps the focus: its styles and its link, which the bar alone enables.
        if let cell = editor.tables?.focused {
            if sender === styles, let style = RichTextView.Style(rawValue: styles.selectedSegment) {
                cell.toggle(style)
            } else if sender === link {
                cell.formatLink(nil)
            }
            return refresh()
        }
        editor.window?.makeFirstResponder(editor)
        switch sender {
        case kind: editor.setLevel(kind.indexOfSelectedItem)
        case styles:
            if editor.takesStyles, let style = RichTextView.Style(rawValue: styles.selectedSegment) {
                editor.toggle(style)
            }
        case link: editor.formatLink(nil)
        case lists: RichTextView.Kind(rawValue: lists.selectedSegment + RichTextView.Kind.bulleted.rawValue)
            .map(editor.format)
        case blocks: editor.format(blocks.selectedSegment == 0 ? .quote : .codeBlock)
        default: break
        }
        refresh()
    }

    /// Shows what is in effect where the editor's selection is, or the selection of its cell that
    /// has the focus: there, the styles of a text and its link, and Body, which a cell holds alone,
    /// dimmed with the other kinds of a paragraph. The pop-up names the style of the selection's
    /// paragraphs, a heading's or Body, or a dash where they are of several.
    func refresh() {
        guard let editor else { return }
        let cell = editor.tables?.focused
        kind.isEnabled = cell == nil && editor.takesKinds
        for place in 0 ..< lists.segmentCount { lists.setEnabled(cell == nil, forSegment: place) }
        for place in 0 ..< blocks.segmentCount { blocks.setEnabled(cell == nil, forSegment: place) }
        let levels = cell == nil ? editor.paragraphLevels : [0]
        let mixed = kind.numberOfItems - 1
        kind.selectItem(at: levels.count == 1 ? min(levels.first ?? mixed, mixed) : mixed)
        if let cell {
            for place in 0 ..< styles.segmentCount {
                styles.setSelected(RichTextView.Style(rawValue: place).map(cell.holds) == true, forSegment: place)
                styles.setEnabled(true, forSegment: place)
            }
            link.setEnabled(true, forSegment: 0)
            for place in 0 ..< lists.segmentCount { lists.setSelected(false, forSegment: place) }
            for place in 0 ..< blocks.segmentCount { blocks.setSelected(false, forSegment: place) }
            return
        }
        let takes = editor.takesStyles
        for place in 0 ..< styles.segmentCount {
            styles.setSelected(takes && RichTextView.Style(rawValue: place).map(editor.holds) == true,
                               forSegment: place)
            styles.setEnabled(takes, forSegment: place)
        }
        link.setEnabled(takes, forSegment: 0)
        for (place, list) in [RichTextView.Kind.bulleted, .numbered, .checklist].enumerated() {
            lists.setSelected(editor.holds(list), forSegment: place)
        }
        blocks.setSelected(editor.holds(.quote), forSegment: 0)
        blocks.setSelected(editor.holds(.codeBlock), forSegment: 1)
    }
}

/// The links of the editor's text and of its cells.
extension NSTextView {
    /// The range a link set now applies to: the selection, or the link the caret is in.
    func linkRange() -> NSRange {
        let selection = selectedRange()
        let length = (string as NSString).length
        guard selection.length == 0, selection.location > 0, selection.location <= length, let storage = textStorage
        else { return selection }
        var range = NSRange()
        let at = selection.location < length ? selection.location : selection.location - 1
        guard storage.attribute(.richLink, at: at, longestEffectiveRange: &range,
                                in: NSRange(location: 0, length: length)) != nil
        else { return selection }
        return range
    }

    /// The address of the link the selection is in, if any.
    func linkAddress() -> String {
        let range = linkRange()
        guard range.location < (string as NSString).length else { return "" }
        return textStorage?.attribute(.richLink, at: range.location, effectiveRange: nil) as? String ?? ""
    }

    /// Links `range` to `address`, or takes its link away where the address is empty; with nothing
    /// selected, the address is typed as its own link.
    func link(_ range: NSRange, to address: String) {
        guard let storage = textStorage else { return }
        if range.length == 0 {
            guard !address.isEmpty, shouldChangeText(in: range, replacementString: address) else { return }
            var attributes = typingAttributes
            attributes[.richLink] = address
            storage.replaceCharacters(in: range, with: NSAttributedString(string: address, attributes: attributes))
            didChangeText()
            setSelectedRange(NSRange(location: range.location + (address as NSString).length, length: 0))
            return
        }
        guard shouldChangeText(in: range, replacementString: nil) else { return }
        storage.beginEditing()
        if address.isEmpty { storage.removeAttribute(.richLink, range: range) } else {
            storage.addAttribute(.richLink, value: address, range: range)
        }
        storage.endEditing()
        didChangeText()
    }
}

/// The popover of Add Link…: a field of the address under the selection, which Return applies and
/// Escape closes without applying.
@MainActor
final class LinkPopover: NSObject, NSTextFieldDelegate {
    private static var open: LinkPopover?
    private let popover = NSPopover()
    private let field = NSTextField()
    private weak var editor: NSTextView?
    private let range: NSRange

    private init(editor: NSTextView) {
        self.editor = editor
        range = editor.linkRange()
        super.init()
        field.placeholderString = GD_TEXT_link_address
        field.stringValue = editor.linkAddress()
        field.setAccessibilityLabel(GD_TEXT_link_address)
        field.setAccessibilityIdentifier("link.address")
        field.delegate = self
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: 260).isActive = true
        let apply = NSButton(title: GD_TEXT_add_link, target: self, action: #selector(applied))
        apply.keyEquivalent = "\r"
        apply.setAccessibilityIdentifier("link.add")
        let content = row([field, apply], spacing: 8)
        content.edgeInsets = NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
        let controller = NSViewController()
        controller.view = content
        popover.contentViewController = controller
        popover.behavior = .transient
    }

    /// Opens the popover under the selection of `editor`, the text or a cell.
    static func open(over editor: NSTextView) {
        guard let layout = editor.layoutManager, let container = editor.textContainer else { return }
        let shown = LinkPopover(editor: editor)
        open = shown
        let glyphs = layout.glyphRange(forCharacterRange: shown.range, actualCharacterRange: nil)
        var rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
        rect.origin.x += editor.textContainerOrigin.x
        rect.origin.y += editor.textContainerOrigin.y
        if rect.width < 1 { rect.size.width = 1 }
        shown.popover.show(relativeTo: rect, of: editor, preferredEdge: .maxY)
        editor.window?.makeFirstResponder(nil)
        shown.popover.contentViewController?.view.window?.makeFirstResponder(shown.field)
    }

    @objc private func applied() {
        let address = field.stringValue.trimmingCharacters(in: .whitespaces)
        popover.close()
        guard let editor else { return }
        editor.window?.makeFirstResponder(editor)
        editor.link(range, to: address)
        LinkPopover.open = nil
    }

    func control(_: NSControl, textView _: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            applied()
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            popover.close()
            if let editor { editor.window?.makeFirstResponder(editor) }
            LinkPopover.open = nil
            return true
        default:
            return false
        }
    }
}
