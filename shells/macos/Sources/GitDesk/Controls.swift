// Small controls the views share.

import AppKit

/// A button that sends what it stands for when it is clicked.
final class ActionButton: NSButton {
    private var run: () -> Void = {}

    convenience init(_ title: String, identifier: String, run: @escaping () -> Void) {
        self.init(title: title, target: nil, action: nil)
        self.run = run
        target = self
        action = #selector(clicked)
        setAccessibilityIdentifier(identifier)
    }

    @objc private func clicked() {
        run()
    }
}

/// A text field of a form the core holds. Each change is sent as an edit. The value of an event
/// that includes every edit sent is shown; an older event is the echo of a keystroke the user
/// has typed past, and the field keeps what it shows.
final class FormField: NSObject, NSTextFieldDelegate {
    let field: NSTextField
    private let edited: (String) -> Void

    init(placeholder: String, identifier: String, edited: @escaping (String) -> Void) {
        field = NSTextField(string: "")
        field.placeholderString = placeholder
        field.setAccessibilityIdentifier(identifier)
        self.edited = edited
        super.init()
        field.delegate = self
    }

    func controlTextDidChange(_: Notification) {
        edited(field.stringValue)
    }

    /// Shows the value the core holds, if the event includes every edit sent.
    func show(_ value: String, current: Bool) {
        if current, value != field.stringValue { field.stringValue = value }
    }
}

/// A text of several lines of a form the core holds, which sends and shows its value as a
/// `FormField` does. Its placeholder is a label over it while it is empty.
final class FormTextView: NSObject, NSTextViewDelegate {
    let scroll: NSScrollView
    let text: NSTextView
    private let placeholder: NSTextField
    private let edited: (String) -> Void

    init(placeholder: String, identifier: String, edited: @escaping (String) -> Void) {
        scroll = NSTextView.scrollableTextView()
        text = scroll.documentView as? NSTextView ?? NSTextView()
        self.placeholder = Unclickable(labelWithString: placeholder)
        self.edited = edited
        super.init()
        scroll.borderType = .bezelBorder
        text.isRichText = false
        text.allowsUndo = true
        text.font = .systemFont(ofSize: NSFont.systemFontSize)
        text.textContainerInset = NSSize(width: 2, height: 4)
        text.setAccessibilityIdentifier(identifier)
        text.delegate = self
        self.placeholder.textColor = .placeholderTextColor
        self.placeholder.font = text.font
        self.placeholder.translatesAutoresizingMaskIntoConstraints = false
        text.addSubview(self.placeholder)
        NSLayoutConstraint.activate([
            self.placeholder.leadingAnchor.constraint(equalTo: text.leadingAnchor, constant: 7),
            self.placeholder.topAnchor.constraint(equalTo: text.topAnchor, constant: 4),
        ])
    }

    /// A label that a click goes through, to the text under it.
    private final class Unclickable: NSTextField {
        override func hitTest(_: NSPoint) -> NSView? {
            nil
        }
    }

    func textDidChange(_: Notification) {
        placeholder.isHidden = !text.string.isEmpty
        edited(text.string)
    }

    /// Shows the value the core holds, if the event includes every edit sent.
    func show(_ value: String, current: Bool) {
        if current, value != text.string { text.string = value }
        placeholder.isHidden = !text.string.isEmpty
    }
}

func label(_ text: String = "", size: CGFloat = NSFont.systemFontSize, bold: Bool = false) -> NSTextField {
    let label = NSTextField(wrappingLabelWithString: text)
    label.font = bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size)
    label.isSelectable = false
    return label
}

/// The label under a field that says what is wrong with it.
func errorLabel(identifier: String) -> NSTextField {
    let label = label(size: NSFont.smallSystemFontSize)
    label.textColor = .systemRed
    label.setAccessibilityIdentifier(identifier)
    return label
}

func column(_ views: [NSView], spacing: CGFloat = 8, insets: CGFloat = 0) -> NSStackView {
    let stack = NSStackView(views: views)
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = spacing
    stack.edgeInsets = NSEdgeInsets(top: insets, left: insets, bottom: insets, right: insets)
    return stack
}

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
}
