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

/// A text field of a form the core holds. Each change is sent as an edit, and the value of
/// every event is shown, unless it is an echo of what was typed before the last keystrokes.
final class FormField: NSObject, NSTextFieldDelegate {
    let field: NSTextField
    private let edited: (String) -> Void
    /// What was sent and has not come back yet.
    private var sent: [String] = []

    init(placeholder: String, identifier: String, edited: @escaping (String) -> Void) {
        field = NSTextField(string: "")
        field.placeholderString = placeholder
        field.setAccessibilityIdentifier(identifier)
        self.edited = edited
        super.init()
        field.delegate = self
    }

    func controlTextDidChange(_: Notification) {
        sent.append(field.stringValue)
        edited(field.stringValue)
    }

    /// Shows the value the core holds.
    func show(_ value: String) {
        if value == field.stringValue {
            sent.removeAll()
        } else if let echo = sent.firstIndex(of: value) {
            sent.removeFirst(echo + 1)
        } else {
            sent.removeAll()
            field.stringValue = value
        }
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
