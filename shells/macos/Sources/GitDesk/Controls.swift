// Small controls the views share.

import AppKit
import CGitDesk

extension RunLoop {
    /// Runs `body` once the main run loop comes round to it in `modes`, with its `perform`, which
    /// runs what it is handed on the run loop's thread: the main thread, so on the main actor.
    static func performOnMain(inModes modes: [RunLoop.Mode] = [.common],
                              _ body: @escaping @MainActor @Sendable () -> Void) {
        RunLoop.main.perform(inModes: modes) { MainActor.assumeIsolated(body) }
    }
}

/// The help of a control enabled from an event: why the event withholds its action, in the app
/// core's words, while it does, and the control's own help otherwise. A control's tooltip is
/// context-sensitive so, as the guidelines allow (docs/ux/macos-conventions.md, "Buttons, text
/// fields, pop-up buttons and toggles"); every control and item of the menu bar that an event
/// enables shows it from here.
extension NSView {
    private static var ownKey: UInt8 = 0
    private static var withheldKey: UInt8 = 0

    /// The view's own help, its tooltip while the event doesn't withhold its action. It is the
    /// tooltip the view had when it was first explained, until it is set.
    var ownHelp: String? {
        get { objc_getAssociatedObject(self, &NSView.ownKey) as? String }
        set {
            objc_setAssociatedObject(self, &NSView.ownKey, newValue, .OBJC_ASSOCIATION_COPY_NONATOMIC)
            showHelp()
        }
    }

    /// Why the event withholds the view's action, its help meanwhile.
    private var withheldWhy: String? {
        get { objc_getAssociatedObject(self, &NSView.withheldKey) as? String }
        set { objc_setAssociatedObject(self, &NSView.withheldKey, newValue, .OBJC_ASSOCIATION_COPY_NONATOMIC) }
    }

    /// Shows why `shown` withholds `action` as the view's help, and its own help while it doesn't.
    func explain(_ action: gd_action_id?, in shown: Shown) {
        let why = action.flatMap(shown.why)
        let was = withheldWhy
        // A tooltip set by other means stays while nothing is withheld.
        if why == nil, was == nil { return }
        if why != nil, was == nil, ownHelp == nil, let had = toolTip {
            objc_setAssociatedObject(self, &NSView.ownKey, had, .OBJC_ASSOCIATION_COPY_NONATOMIC)
        }
        withheldWhy = why
        showHelp()
    }

    private func showHelp() {
        let shows = withheldWhy ?? ownHelp
        guard toolTip != shows else { return }
        toolTip = shows
        setAccessibilityHelp(shows)
    }
}

extension NSControl {
    /// Enables the control while `shown` offers `action`, and explains it.
    func enable(_ action: gd_action_id, in shown: Shown) {
        isEnabled = shown.can(action)
        explain(action, in: shown)
    }
}

extension NSMenuItem {
    /// Shows why `shown` withholds `action` as the item's help while it does, and none otherwise:
    /// an item of a menu has no help of its own.
    func explain(_ action: gd_action_id, in shown: Shown?) {
        let why = shown.flatMap { $0.why(action) }
        if toolTip != why { toolTip = why }
    }
}

/// A button that sends what it stands for when it is clicked: `run`, which sends `stands`, if set.
final class ActionButton: NSButton {
    var run: () -> Void = {}
    /// The action the button sends, which an event enables.
    var stands: gd_action_id?
    /// The button's own help, its tooltip while the event doesn't withhold its action.
    var help: String? {
        get { ownHelp }
        set { ownHelp = newValue }
    }

    /// Enables the button if `shown` offers the action it stands for, and explains it.
    func enable(_ shown: Shown) {
        isEnabled = stands.map(shown.can) ?? true
        explain(shown)
    }

    /// Shows why `shown` withholds the action the button stands for as its help.
    func explain(_ shown: Shown) {
        explain(stands, in: shown)
    }

    /// A button that runs `run`, which sends `stands` where it is set.
    convenience init(_ title: String, identifier: String, stands: gd_action_id? = nil, run: @escaping () -> Void) {
        self.init(title: title, target: nil, action: nil)
        self.run = run
        self.stands = stands
        target = self
        action = #selector(clicked)
        setAccessibilityIdentifier(identifier)
    }

    @objc private func clicked() {
        run()
    }

    /// An item of a menu that stands for the button, such as the toolbar's overflow menu draws for
    /// an item it has no room for: choosing it does what a click does, while the button is enabled.
    func menuItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(chosen), keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func chosen(_: NSMenuItem) {
        if isEnabled { run() }
    }
}

extension ActionButton: NSMenuItemValidation {
    func validateMenuItem(_: NSMenuItem) -> Bool {
        isEnabled
    }
}

/// A text field of a form the core holds. Each change is sent as an edit. The value of an event
/// that includes every edit sent is shown; an older event is the echo of a keystroke the user
/// has typed past, and the field keeps what it shows. A `secure` field hides what is typed, with
/// a dot for each character, and can't be copied from (`NSSecureTextField`); `content` tells
/// password AutoFill what the field holds. One that has `pills` draws the model's placeholders as
/// pills (`showPills`).
@MainActor
final class FormField: NSObject, NSTextFieldDelegate {
    let field: NSTextField
    private let edited: (String) -> Void

    init(placeholder: String, identifier: String, secure: Bool = false, pills: Bool = false,
         content: NSTextContentType? = nil, edited: @escaping (String) -> Void) {
        field = secure ? NSSecureTextField(string: "") : pills ? PillField(string: "") : NSTextField(string: "")
        field.contentType = content
        field.placeholderString = placeholder
        field.setAccessibilityIdentifier(identifier)
        self.edited = edited
        super.init()
        field.delegate = self
    }

    /// What the field does once it is left, or Return is pressed in it, after its last edit.
    var ended: () -> Void = {}
    /// Takes a command of the field's editor, such as `insertNewline:` for Return or
    /// `cancelOperation:` for Escape, before the field does: true for one it took.
    var commands: (Selector) -> Bool = { _ in false }
    /// What the field does after each edit is sent, as the commit form reports its caret.
    var typed: () -> Void = {}

    func controlTextDidChange(_: Notification) {
        edited(field.stringValue)
        typed()
    }

    func control(_: NSControl, textView _: NSTextView, doCommandBy selector: Selector) -> Bool {
        commands(selector)
    }

    func controlTextDidEndEditing(_: Notification) {
        ended()
    }

    /// Shows the value the core holds, if the event includes every edit sent.
    func show(_ value: String, current: Bool) {
        guard current, value != field.stringValue else { return }
        field.stringValue = value
    }

    /// Draws `pills`, the placeholders the model names in `value`, while the field holds `value`,
    /// and in its editor while it is edited; the pills drawn move with what is typed meanwhile.
    func showPills(_ pills: [Pill], of value: String) {
        guard let cell = (field as? PillField)?.pillCell, field.stringValue == value else { return }
        cell.pills = pills
        (field.currentEditor() as? PillTextView)?.show(pills)
    }

    /// The pills the field holds: its editor's while it is edited, as they moved with what was typed.
    var pills: [Pill] {
        (field.currentEditor() as? PillTextView)?.pills ?? (field as? PillField)?.pillCell?.pills ?? []
    }
}

/// A text of several lines of a form the core holds, which sends and shows its value as a
/// `FormField` does. Its placeholder is a label over it while it is empty.
@MainActor
final class FormTextView: NSObject, NSTextViewDelegate {
    /// The text in a rounded box, as a text field draws itself.
    let view = FieldBox()
    let scroll = NSScrollView()
    /// The text, which draws the pills of the model's placeholders (`showPills`).
    let text = PillTextView.made()
    private let placeholder: NSTextField
    private let edited: (String) -> Void

    /// A `bezeled` one is drawn as a text field of a form is, on the text's background inside a
    /// thin border, where the others are a filled box, as the commit's description is.
    init(placeholder: String, identifier: String, bezeled: Bool = false, edited: @escaping (String) -> Void) {
        self.placeholder = Unclickable(labelWithString: placeholder)
        self.edited = edited
        super.init()
        // As a scrollable text view is made: as wide as the scroll view, as tall as its text.
        text.minSize = .zero
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        text.isVerticallyResizable = true
        text.isHorizontallyResizable = false
        text.autoresizingMask = [.width]
        scroll.hasVerticalScroller = true
        scroll.documentView = text
        view.bezeled = bezeled
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true
        text.drawsBackground = false
        text.isRichText = false
        text.allowsUndo = true
        text.font = .systemFont(ofSize: NSFont.systemFontSize)
        text.textContainerInset = NSSize(width: 3, height: 6)
        text.setAccessibilityIdentifier(identifier)
        text.delegate = self
        self.placeholder.textColor = .placeholderTextColor
        self.placeholder.font = text.font
        self.placeholder.translatesAutoresizingMaskIntoConstraints = false
        text.addSubview(self.placeholder)
        NSLayoutConstraint.activate([
            self.placeholder.leadingAnchor.constraint(equalTo: text.leadingAnchor, constant: 8),
            self.placeholder.topAnchor.constraint(equalTo: text.topAnchor, constant: 6),
        ])
        scroll.pin(to: view)
    }

    /// A rounded box filled as a text field is, or, `bezeled`, drawn as a form's text field: the
    /// text's background inside a thin border of the separator's color.
    final class FieldBox: NSView {
        var bezeled = false {
            didSet { needsDisplay = true }
        }

        override func draw(_: NSRect) {
            guard bezeled else {
                NSColor.quaternarySystemFill.setFill()
                NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
                return
            }
            let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
            NSColor.textBackgroundColor.setFill()
            outline.fill()
            NSColor.separatorColor.setStroke()
            outline.lineWidth = 1
            outline.stroke()
        }
    }

    /// A label that a click goes through, to the text under it.
    final class Unclickable: NSTextField {
        override func hitTest(_: NSPoint) -> NSView? {
            nil
        }
    }

    /// Takes a command of the text view, such as `insertNewline:` or `cancelOperation:`, before it
    /// does, with whether Command is held, as for ⌘Return: true for one it took.
    var commands: (Selector, Bool) -> Bool = { _, _ in false }
    /// What the text does once it is left, after its last edit.
    var ended: () -> Void = {}
    /// What the text does after each edit is sent, as the commit form reports its caret.
    var typed: () -> Void = {}

    func textDidChange(_: Notification) {
        placeholder.isHidden = !text.string.isEmpty
        edited(text.string)
        typed()
    }

    func textDidEndEditing(_: Notification) {
        ended()
    }

    func textView(_: NSTextView, doCommandBy selector: Selector) -> Bool {
        let event = NSApp.currentEvent
        let command = event?.modifierFlags.contains(.command) == true
        // The text system binds ⌘Return to no command, and sends it as `noop:`.
        let commandReturn = command && event?.type == .keyDown && event?.charactersIgnoringModifiers == "\r"
        return commands(commandReturn ? #selector(NSResponder.insertNewline(_:)) : selector, command)
    }

    /// Shows the value the core holds, if the event includes every edit sent.
    func show(_ value: String, current: Bool) {
        if current, value != text.string { text.string = value }
        placeholder.isHidden = !text.string.isEmpty
    }

    /// Draws `pills`, the placeholders the model names in `value`, while the text is `value`; the
    /// pills drawn move with what is typed meanwhile.
    func showPills(_ pills: [Pill], of value: String) {
        if text.string == value { text.show(pills) }
    }
}

/// An item a menu of the model's offers to pick: the name of its item, what a pick of it sends, its
/// title, whether it is in effect, and whether it can be picked, dimmed where not.
struct Pick: Equatable {
    let id: String
    let value: String
    let title: String
    let checked: Bool
    var enabled = true
}

/// A pull-down button of the picks of the model, those in effect checked
/// (docs/ux/macos-conventions.md, "Picking the values of a field"), after None where the model
/// may hold none of them. The button shows `title` with its chevron, or `image` alone where it has
/// no title, borderless. A choice reports the place of its pick, or nil for None, and the next
/// event says what is checked. Its items are named `<identifier>.none` and `<identifier>:<id>`.
final class PickButton: NSPopUpButton {
    var picked: (Int?) -> Void = { _ in }
    private var offersNone = false
    private var drawn: ([Pick], String?)?

    convenience init(identifier: String, none: Bool, image: String? = nil) {
        self.init(frame: .zero, pullsDown: true)
        offersNone = none
        target = self
        action = #selector(chose)
        setAccessibilityIdentifier(identifier)
        let title = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        if let image {
            title.image = NSImage(systemSymbolName: image, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
            isBordered = false
            (cell as? NSPopUpButtonCell)?.arrowPosition = .noArrow
            imagePosition = .imageOnly
            contentTintColor = .secondaryLabelColor
        }
        menu?.addItem(title)
        // A pick that can't be made is dimmed, as the model says, not as its action validates.
        autoenablesItems = false
    }

    /// Lists `picks`, after None where it offers it, and shows `title` on the button where given.
    func show(_ picks: [Pick], title: String? = nil) {
        guard drawn.map({ $0.0 != picks || $0.1 != title }) ?? true else { return }
        drawn = (picks, title)
        while numberOfItems > 1 { removeItem(at: 1) }
        if let title { item(at: 0)?.title = title }
        let named = accessibilityIdentifier()
        if offersNone {
            let none = NSMenuItem(title: GD_TEXT_none, action: nil, keyEquivalent: "")
            none.identifier = .init("\(named).none")
            none.state = picks.contains(where: \.checked) ? .off : .on
            menu?.addItem(none)
        }
        for pick in picks {
            let item = NSMenuItem(title: pick.title, action: nil, keyEquivalent: "")
            let id = pick.id
            item.identifier = .init("\(named):\(id)")
            item.state = pick.checked ? .on : .off
            item.isEnabled = pick.enabled
            menu?.addItem(item)
        }
    }

    @objc private func chose() {
        let index = indexOfSelectedItem - 1 - (offersNone ? 1 : 0)
        if offersNone, index == -1 { return picked(nil) }
        if index >= 0 { picked(index) }
    }
}

/// Floating chrome on Liquid Glass: `content` in a glass effect, inset by `padding`. Its corners
/// are a capsule, or concentric with those of the window, and at least `radius` where the view
/// is not in a corner of it.
final class GlassPanel: NSGlassEffectView {
    enum Shape {
        case capsule
        case concentric(CGFloat)
    }

    private let shape: Shape

    init(_ content: NSView, shape: Shape, padding: NSEdgeInsets) {
        self.shape = shape
        super.init(frame: .zero)
        switch shape {
        case .capsule: cornerRadius = 18
        case .concentric(let radius): cornerRadius = radius
        }
        let inner = NSView()
        content.translatesAutoresizingMaskIntoConstraints = false
        inner.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: inner.leadingAnchor, constant: padding.left),
            content.trailingAnchor.constraint(equalTo: inner.trailingAnchor, constant: -padding.right),
            content.topAnchor.constraint(equalTo: inner.topAnchor, constant: padding.top),
            content.bottomAnchor.constraint(equalTo: inner.bottomAnchor, constant: -padding.bottom),
        ])
        contentView = inner
        if #available(macOS 27, *) { effectIsInteractive = true }
    }

    /// The bar of glass at the foot of a list, whose rows scroll under it: `content` inset by 12
    /// points, its corners concentric with the window's.
    static func bar(_ content: NSView) -> GlassPanel {
        GlassPanel(content, shape: .concentric(16), padding: NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12))
    }

    /// Where a bar floats over `pane`: 8 points from its sides and its foot.
    func floating(over pane: NSView) -> [NSLayoutConstraint] {
        [
            leadingAnchor.constraint(equalTo: pane.leadingAnchor, constant: 8),
            trailingAnchor.constraint(equalTo: pane.trailingAnchor, constant: -8),
            bottomAnchor.constraint(equalTo: pane.bottomAnchor, constant: -8),
        ]
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    @available(macOS 27, *)
    override var cornerConfiguration: NSViewCornerConfiguration? {
        switch shape {
        case .capsule: .capsule
        case .concentric(let radius): .uniformCorners(radius: .containerConcentric(radius))
        }
    }

    /// The glass has one radius for its corners: the largest the configuration resolves to.
    @available(macOS 27, *)
    override func viewDidChangeEffectiveCornerRadii() {
        super.viewDidChangeEffectiveCornerRadii()
        guard let radii = effectiveCornerRadii else { return }
        cornerRadius = max(radii.topLeft, radii.topRight, radii.bottomLeft, radii.bottomRight)
    }
}

@MainActor
func label(_ text: String = "", size: CGFloat = NSFont.systemFontSize, bold: Bool = false) -> NSTextField {
    let label = NSTextField(wrappingLabelWithString: text)
    label.font = bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size)
    label.isSelectable = false
    return label
}

/// A label that wraps at the width it is given, whichever pass of the layout measures it first: its
/// height is one for one text and one width.
final class WidthWrappedLabel: NSTextField {
    override func layout() {
        super.layout()
        guard preferredMaxLayoutWidth != bounds.width else { return }
        preferredMaxLayoutWidth = bounds.width
        invalidateIntrinsicContentSize()
    }
}

/// The label under a field that says what is wrong with it.
@MainActor
func errorLabel(identifier: String) -> NSTextField {
    let label = label(size: NSFont.smallSystemFontSize)
    label.textColor = .systemRed
    label.setAccessibilityIdentifier(identifier)
    return label
}

/// The hint of a field, under it in secondary text.
@MainActor
func hintLabel(identifier: String) -> NSTextField {
    let label = label(size: NSFont.smallSystemFontSize)
    label.textColor = .secondaryLabelColor
    label.setAccessibilityIdentifier(identifier)
    return label
}

/// The window's notice in a main view: a box tinted red, as the banner of an operation that waits
/// is tinted orange, with a symbol of warning before the core's words, which wrap. It takes room
/// of its own over what it is of, which it covers none of (docs/ux/macos-conventions.md,
/// "Notices"), and is hidden while there is none.
final class NoticeBar: NSView {
    let text = label(size: NSFont.smallSystemFontSize)

    init(identifier: String) {
        super.init(frame: .zero)
        text.setAccessibilityIdentifier(identifier)
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        Fill(NSColor.systemRed.withAlphaComponent(0.12), radius: Metrics.radius).pin(to: self)
        let warning = symbol("exclamationmark.triangle.fill", size: 13, color: .systemRed)
        let stack = row([warning, text], spacing: 8)
        stack.alignment = .centerY
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
        stack.pin(to: self)
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// Shows `notice`, or hides the bar where there is none.
    func show(_ notice: String?) {
        text.stringValue = notice ?? ""
        isHidden = notice == nil
    }
}

/// The window's notice as a part of a column of a main view: its bar inset by 8 points, which
/// takes no room while there is none.
@MainActor
final class NoticeBox {
    let view: NSStackView
    private let bar: NoticeBar

    init(identifier: String) {
        bar = NoticeBar(identifier: identifier)
        view = column([bar], insets: 8)
        bar.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -16).isActive = true
        view.isHidden = true
    }

    /// Shows `notice`, or hides the box where there is none.
    func show(_ notice: String?) {
        bar.show(notice)
        view.isHidden = bar.isHidden
    }
}

@MainActor
func column(_ views: [NSView], spacing: CGFloat = 8, insets: CGFloat = 0) -> NSStackView {
    let stack = NSStackView(views: views)
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = spacing
    stack.edgeInsets = NSEdgeInsets(top: insets, left: insets, bottom: insets, right: insets)
    return stack
}

@MainActor
func row(_ views: [NSView], spacing: CGFloat = 8) -> NSStackView {
    let stack = NSStackView(views: views)
    stack.orientation = .horizontal
    stack.spacing = spacing
    return stack
}

extension NSView {
    /// Fills `parent`.
    func pin(to parent: NSView) {
        translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(self)
        NSLayoutConstraint.activate([
            leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            trailingAnchor.constraint(equalTo: parent.trailingAnchor),
            topAnchor.constraint(equalTo: parent.topAnchor),
            bottomAnchor.constraint(equalTo: parent.bottomAnchor),
        ])
    }

    func width(_ points: CGFloat) {
        widthAnchor.constraint(equalToConstant: points).isActive = true
    }

    func height(_ points: CGFloat) {
        heightAnchor.constraint(equalToConstant: points).isActive = true
    }
}

/// A table that hands a right click to `asked`, with the row under it, for its menu, and a key to
/// `keys` before it takes it itself: the files and the commits.
final class MenuTable: NSTableView {
    var asked: (Int) -> Void = { _ in }
    /// Takes a key before the table does, while it has the focus: true for one it took.
    var keys: (NSEvent) -> Bool = { _ in false }

    override func menu(for event: NSEvent) -> NSMenu? {
        asked(row(at: convert(event.locationInWindow, from: nil)))
        return nil
    }

    override func keyDown(with event: NSEvent) {
        if !keys(event) { super.keyDown(with: event) }
    }
}

/// Makes `table` a list of one column, `column` its identifier, without a header, in the style
/// `style`, in `scroll`, a scroll view without a border or a background of its own, whose
/// scroller shows while it scrolls. A list of the inset style has no background of its own
/// either; a source list keeps the one AppKit gives it.
@MainActor
func setUpList(_ table: NSTableView, in scroll: NSScrollView, column: String, style: NSTableView.Style = .inset) {
    table.addTableColumn(NSTableColumn(identifier: .init(column)))
    table.headerView = nil
    table.style = style
    if style == .inset { table.backgroundColor = .clear }
    scroll.documentView = table
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.borderType = .noBorder
    scroll.drawsBackground = false
}

/// The sizes the views share, on a grid of 4 points.
enum Metrics {
    /// The height of the header row over a pane: the count of the commits, a file's path.
    static let header: CGFloat = 36
    /// The space between the edge of a pane and its text.
    static let inset: CGFloat = 12
    /// The radius of a box of content, such as a banner or a list in a dialog.
    static let radius: CGFloat = 8
}

/// A line between two parts of a view.
@MainActor
func separator(vertical: Bool) -> NSBox {
    let line = NSBox()
    line.boxType = .separator
    line.translatesAutoresizingMaskIntoConstraints = false
    if vertical { line.width(1) } else { line.height(1) }
    return line
}

/// The header row over a pane: `views` in a row, inset from the edges, over a line.
@MainActor
func paneHeader(_ views: [NSView], spacing: CGFloat = 8, leading: CGFloat = Metrics.inset) -> NSView {
    let header = NSView()
    let stack = row(views, spacing: spacing)
    stack.edgeInsets = NSEdgeInsets(top: 0, left: leading, bottom: 0, right: Metrics.inset)
    stack.pin(to: header)
    let line = separator(vertical: false)
    header.addSubview(line)
    NSLayoutConstraint.activate([
        line.leadingAnchor.constraint(equalTo: header.leadingAnchor),
        line.trailingAnchor.constraint(equalTo: header.trailingAnchor),
        line.bottomAnchor.constraint(equalTo: header.bottomAnchor),
    ])
    header.height(Metrics.header)
    return header
}

/// A secondary label of the size of a pane's header.
@MainActor
func headerLabel(_ identifier: String) -> NSTextField {
    let label = NSTextField(labelWithString: "")
    label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
    label.textColor = .secondaryLabelColor
    label.lineBreakMode = .byTruncatingTail
    label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    label.setAccessibilityIdentifier(identifier)
    return label
}

/// An SF Symbol at `size` points, tinted with `color`.
@MainActor
func symbol(_ name: String, size: CGFloat = 12, weight: NSFont.Weight = .regular,
            color: NSColor = .secondaryLabelColor) -> NSImageView {
    let image = NSImageView()
    image.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: size, weight: weight))
    image.contentTintColor = color
    image.setContentHuggingPriority(.required, for: .horizontal)
    image.setContentCompressionResistancePriority(.required, for: .horizontal)
    return image
}

/// A view filled with `color`, resolved in the appearance it draws in, with rounded corners
/// where `radius` is set.
final class Fill: NSView {
    var color: NSColor? {
        didSet { if color != oldValue { needsDisplay = true } }
    }

    var radius: CGFloat = 0

    convenience init(_ color: NSColor?, radius: CGFloat = 0) {
        self.init(frame: .zero)
        self.color = color
        self.radius = radius
    }

    override func draw(_: NSRect) {
        guard let color else { return }
        color.setFill()
        if radius > 0 {
            NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
        } else {
            bounds.fill()
        }
    }
}

/// A short text on a tinted capsule: a tag, a count. On the emphasized background of a selected
/// row it is white on a lighter fill, as the row's labels are.
class Badge: NSView {
    let text = NSTextField(labelWithString: "")
    private let fill: Fill
    private let tint: NSColor
    private let image: NSImageView?

    init(_ value: String = "", tint: NSColor, symbolName: String? = nil) {
        fill = Fill(tint.withAlphaComponent(0.16), radius: 4)
        self.tint = tint
        image = symbolName.map { symbol($0, size: 8, weight: .semibold, color: tint) }
        super.init(frame: .zero)
        text.stringValue = value
        text.font = .systemFont(ofSize: 10, weight: .semibold)
        text.textColor = tint
        var parts: [NSView] = [text]
        if let image { parts.insert(image, at: 0) }
        let stack = row(parts, spacing: 3)
        stack.edgeInsets = NSEdgeInsets(top: 1, left: 5, bottom: 1, right: 5)
        // A badge has no size of its own: it is as wide as its stack, which keeps to its word.
        stack.setHuggingPriority(.required, for: .horizontal)
        text.setContentHuggingPriority(.required, for: .horizontal)
        text.setContentCompressionResistancePriority(.required, for: .horizontal)
        fill.pin(to: self)
        stack.pin(to: self)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// Draws the badge for a row that is selected and emphasized, or for one that is not.
    func emphasize(_ emphasized: Bool) {
        let color = emphasized ? NSColor.alternateSelectedControlTextColor : tint
        text.textColor = color
        image?.contentTintColor = color
        fill.color = emphasized ? NSColor.white.withAlphaComponent(0.22) : tint.withAlphaComponent(0.16)
    }
}

/// The folder and the name of a file, as a row of files shows them: the folder dimmed, then the
/// name in the primary colour. The folder gives way first, truncated at its head, so the name
/// stays whole for as long as it fits; a truncated folder keeps to the name, and the space its
/// truncation leaves is before it.
final class FileName: NSStackView {
    let folder = NSTextField(labelWithString: "")
    let name = NSTextField(labelWithString: "")

    init(size: CGFloat = NSFont.systemFontSize, weight: NSFont.Weight = .regular) {
        super.init(frame: .zero)
        orientation = .horizontal
        spacing = 0
        folder.font = .systemFont(ofSize: size)
        folder.textColor = .secondaryLabelColor
        folder.lineBreakMode = .byTruncatingHead
        folder.alignment = .right
        folder.setContentCompressionResistancePriority(.init(240), for: .horizontal)
        name.font = .systemFont(ofSize: size, weight: weight)
        name.lineBreakMode = .byTruncatingMiddle
        name.setContentCompressionResistancePriority(.init(260), for: .horizontal)
        for part in [folder, name] { part.setContentHuggingPriority(.required, for: .horizontal) }
        addArrangedSubview(folder)
        addArrangedSubview(name)
        setContentHuggingPriority(.init(1), for: .horizontal)
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    @available(*, unavailable)
    required init(coder _: NSCoder) {
        fatalError("not used")
    }

    /// Shows `folder`, nil at the top of the working tree, and `name`, the row of `path`, with
    /// the identifier `prefix:path` on the name and `prefix.folder:path` on the folder.
    func show(folder shownFolder: String?, name shownName: String, path: String, prefix: String) {
        folder.stringValue = shownFolder ?? ""
        folder.isHidden = shownFolder == nil
        name.stringValue = shownName
        name.setAccessibilityIdentifier("\(prefix):\(path)")
        folder.setAccessibilityIdentifier("\(prefix).folder:\(path)")
    }
}

/// The initials of an author on a tinted circle, `size` points wide. On the emphasized background
/// of a selected row they are white on a lighter circle.
final class Avatar: NSView {
    let text = NSTextField(labelWithString: "")
    private let fill: Fill

    init(size: CGFloat) {
        fill = Fill(NSColor.controlAccentColor.withAlphaComponent(0.18), radius: size / 2)
        super.init(frame: .zero)
        text.font = .systemFont(ofSize: (size * 0.4).rounded(), weight: .semibold)
        text.textColor = .controlAccentColor
        text.alignment = .center
        fill.pin(to: self)
        text.translatesAutoresizingMaskIntoConstraints = false
        addSubview(text)
        NSLayoutConstraint.activate([
            text.centerXAnchor.constraint(equalTo: centerXAnchor),
            text.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        translatesAutoresizingMaskIntoConstraints = false
        width(size)
        height(size)
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// Shows `initials`; without them the circle is hidden.
    func show(_ initials: String?) {
        text.stringValue = initials ?? ""
        isHidden = initials?.isEmpty ?? true
    }

    /// Draws the circle for a row that is selected and emphasized, or for one that is not.
    func emphasize(_ emphasized: Bool) {
        text.textColor = emphasized ? .alternateSelectedControlTextColor : .controlAccentColor
        fill.color = emphasized ? NSColor.white.withAlphaComponent(0.22)
            : NSColor.controlAccentColor.withAlphaComponent(0.18)
    }
}

/// Panes side by side with a thin divider the user drags. Each pane keeps its minimum width; the
/// first panes keep theirs as the window resizes, and the last takes the change. The dividers
/// start where the user left them, else where `positions` says, once the view is first laid out
/// (docs/adr/index.md#0154).
final class SplitView: NSSplitView {
    private var positions: [CGFloat]
    private let panes: [NSView]
    /// The width of each pane when it was last hidden, which it has again when it shows.
    private var widths: [CGFloat]
    /// Where the user defaults keep the dividers of this split view. None while a UI script
    /// drives the app: a session starts at the same widths every time.
    private let key: String?

    init(_ name: String, _ panes: [NSView], minimums: [CGFloat], positions: [CGFloat]) {
        key = UIScript.drives ? nil : "dividers." + name
        var start = positions
        if let key, let kept = UserDefaults.standard.array(forKey: key) as? [Double], kept.count == positions.count {
            start = kept.map { CGFloat($0) }
        }
        self.positions = start
        self.panes = panes
        widths = start
        super.init(frame: .zero)
        isVertical = true
        dividerStyle = .thin
        for (index, pane) in panes.enumerated() {
            addArrangedSubview(pane)
            pane.widthAnchor.constraint(greaterThanOrEqualToConstant: minimums[index]).isActive = true
        }
        hold()
    }

    /// The panes before the last keep their width as the window resizes.
    private func hold() {
        for index in arrangedSubviews.indices {
            setHoldingPriority(.init(index == arrangedSubviews.count - 1 ? 250 : 260), forSubviewAt: index)
        }
    }

    /// Hides or shows the pane at `index`, one of the panes before the last: a hidden pane leaves
    /// the split view with its divider, and comes back as wide as it was.
    func hide(_ index: Int, _ hidden: Bool) {
        let pane = panes[index]
        guard arrangedSubviews.contains(pane) == hidden else { return }
        if hidden {
            if pane.frame.width > 0 { widths[index] = pane.frame.width }
            removeArrangedSubview(pane)
            pane.removeFromSuperview()
        } else {
            let at = panes[..<index].filter { arrangedSubviews.contains($0) }.count
            insertArrangedSubview(pane, at: at)
            layoutSubtreeIfNeeded()
            if at < arrangedSubviews.count - 1 {
                setPosition((at > 0 ? arrangedSubviews[at - 1].frame.maxX + dividerThickness : 0) + widths[index],
                            ofDividerAt: at)
            }
        }
        hold()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// A drag of a divider ends here: the dividers are kept as the user left them, while every
    /// pane shows.
    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        guard let key, arrangedSubviews.count == panes.count else { return }
        UserDefaults.standard.set(panes.dropLast().map { Double($0.frame.maxX) }, forKey: key)
    }

    override func layout() {
        super.layout()
        guard !positions.isEmpty, bounds.width > 0 else { return }
        let start = positions
        positions = []
        for (index, position) in start.enumerated() where index < arrangedSubviews.count - 1 {
            setPosition(position, ofDividerAt: index)
        }
    }
}
