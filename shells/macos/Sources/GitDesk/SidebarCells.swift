// The rows of the sidebar: an area, the header of a group, and a branch, a remote, a folder, a
// worktree or a submodule.

import AppKit
import CGitDesk

/// The icon of a row of the sidebar: GitDesk's own, a template image drawn from
/// `sidebar-<name>.svg` of the bundle's resources, 16 points square, or for a folder the system's.
enum SidebarIcon: String {
    case branch, remote, worktree, submodule, changes, history, issues, stash, reflog, files, milestone, folder

    /// The image for a row of the sidebar's size `style`, which people choose in the system's
    /// settings: one of GitDesk's own is 14, 16 or 18 points square, as tall beside the row's text
    /// as the system draws a symbol there.
    func image(_ style: NSTableView.RowSizeStyle) -> NSImage? {
        if self == .folder { return NSImage(systemSymbolName: "folder", accessibilityDescription: nil) }
        guard let image = NSImage(named: "sidebar-\(rawValue)")?.copy() as? NSImage else { return nil }
        let side: CGFloat = switch style {
        case .small: 14
        case .large: 18
        default: 16
        }
        image.isTemplate = true
        image.size = NSSize(width: side, height: side)
        return image
    }
}

/// A row of the sidebar with an icon, drawn again at the row's size where that changes.
class IconCell: NSTableCellView {
    var icon: SidebarIcon? {
        didSet { imageView?.image = icon?.image(rowSizeStyle) }
    }

    override var rowSizeStyle: NSTableView.RowSizeStyle {
        didSet {
            if rowSizeStyle != oldValue, let icon { imageView?.image = icon.image(rowSizeStyle) }
        }
    }
}

/// A row of the sidebar: the area's symbol, in the accent color, its title, and its badge; or a
/// milestone's, with how many of its issues are done as its badge.
final class AreaCell: IconCell {
    static let id = NSUserInterfaceItemIdentifier("area")
    private let badge = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        identifier = AreaCell.id
        let image = NSImageView()
        let title = NSTextField(labelWithString: "")
        title.lineBreakMode = .byTruncatingTail
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        badge.textColor = .secondaryLabelColor
        badge.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        badge.setContentHuggingPriority(.required, for: .horizontal)
        badge.setContentCompressionResistancePriority(.required, for: .horizontal)
        imageView = image
        textField = title
        for part in [image, title, badge] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        NSLayoutConstraint.activate([
            image.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            image.centerYAnchor.constraint(equalTo: centerYAnchor),
            image.widthAnchor.constraint(equalToConstant: 20),
            title.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 6),
            title.centerYAnchor.constraint(equalTo: centerYAnchor),
            badge.leadingAnchor.constraint(greaterThanOrEqualTo: title.trailingAnchor, constant: 6),
            badge.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            badge.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    func show(title: String, badge said: String?, symbol: SidebarIcon, help: String, identifier: String) {
        icon = symbol
        textField?.stringValue = title
        badge.stringValue = said ?? ""
        badge.isHidden = said == nil
        toolTip = help
        setAccessibilityIdentifier(identifier)
        badge.setAccessibilityIdentifier("\(identifier).badge")
    }
}

/// The header of a group, as the sidebar style draws a group's: its title, and for the groups
/// Worktrees and Remote Branches the button that adds one, a symbol at its trailing end before the
/// control that opens and closes the group, with the core's words as its help, which sends
/// `worktree.new.open` or `remote.add.open`. The button shows while the pointer is over the header,
/// as the disclosure control does and as Mail's header shows Add Mailbox; it is there for VoiceOver
/// and a click all the while.
final class GroupCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("group")

    /// What the button of a group adds: its action, what sends it, and its help.
    struct Adds {
        let action: gd_action_id
        let send: Send
        let help: String
    }

    private let core: Core
    private let add: ActionButton
    /// The button at the cell's trailing end, while no disclosure control is beside it.
    private var atEnd: NSLayoutConstraint?
    /// The button just before the disclosure control of the row.
    private var beforeDisclosure: NSLayoutConstraint?
    private var hover: NSTrackingArea?

    init(core: Core) {
        self.core = core
        add = ActionButton("", identifier: "") {}
        super.init(frame: .zero)
        identifier = GroupCell.id
        let title = NSTextField(labelWithString: "")
        title.lineBreakMode = .byTruncatingTail
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        textField = title
        add.isBordered = false
        add.image = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)
        add.imagePosition = .imageOnly
        add.contentTintColor = .secondaryLabelColor
        add.setContentHuggingPriority(.required, for: .horizontal)
        add.setContentCompressionResistancePriority(.required, for: .horizontal)
        add.alphaValue = 0
        for part in [title, add] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        let atEnd = add.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6)
        self.atEnd = atEnd
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            title.centerYAnchor.constraint(equalTo: centerYAnchor),
            add.leadingAnchor.constraint(greaterThanOrEqualTo: title.trailingAnchor, constant: 6),
            atEnd,
            add.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// Puts the button just before `disclosure`, the control of the row that opens and closes the
    /// group, or at the cell's trailing end without one.
    func stand(before disclosure: NSView?) {
        beforeDisclosure?.isActive = false
        beforeDisclosure = nil
        guard let disclosure else {
            atEnd?.isActive = true
            return
        }
        atEnd?.isActive = false
        let before = add.trailingAnchor.constraint(equalTo: disclosure.leadingAnchor, constant: -2)
        before.isActive = true
        beforeDisclosure = before
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hover { removeTrackingArea(hover) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                  owner: self)
        addTrackingArea(area)
        hover = area
    }

    override func mouseEntered(with _: NSEvent) {
        add.animator().alphaValue = 1
    }

    override func mouseExited(with _: NSEvent) {
        add.animator().alphaValue = 0
    }

    /// Shows the title, its identifier `identifier`, and where it `adds` the button,
    /// `<identifier>.new`.
    func show(_ title: String, identifier: String, adds: Adds?) {
        textField?.stringValue = title
        textField?.setAccessibilityIdentifier(identifier)
        add.isHidden = adds == nil
        add.alphaValue = 0
        add.setAccessibilityIdentifier("\(identifier).new")
        add.stands = adds?.action
        add.help = adds?.help
        add.setAccessibilityLabel(adds?.help)
        let core = core
        add.run = { if let adds { core.send(adds.send) } }
    }

    /// Enables the button while `shown` offers its action.
    func enable(_ shown: Shown) {
        add.enable(shown)
    }
}

/// A row of a branch, a remote, a folder, a worktree or a submodule: its symbol, in the accent color, or a
/// checkmark in its place where it is checked out, as GitHub Desktop marks the current branch;
/// its title; and the core's marks in secondary text at its trailing end.
final class BranchCell: IconCell {
    static let id = NSUserInterfaceItemIdentifier("branch")
    private let marks = NSStackView()

    init() {
        super.init(frame: .zero)
        identifier = BranchCell.id
        let image = NSImageView()
        let title = NSTextField(labelWithString: "")
        // Cut in the middle, keeping its start and end, once no mark is left beside it.
        title.lineBreakMode = .byTruncatingMiddle
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        marks.orientation = .horizontal
        marks.spacing = BranchCell.spacing
        marks.setContentHuggingPriority(.required, for: .horizontal)
        marks.setContentCompressionResistancePriority(.required, for: .horizontal)
        imageView = image
        textField = title
        for part in [image, title, marks] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        NSLayoutConstraint.activate([
            image.leadingAnchor.constraint(equalTo: leadingAnchor, constant: BranchCell.leading),
            image.centerYAnchor.constraint(equalTo: centerYAnchor),
            image.widthAnchor.constraint(equalToConstant: BranchCell.symbolWidth),
            title.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: BranchCell.gap),
            title.centerYAnchor.constraint(equalTo: centerYAnchor),
            marks.leadingAnchor.constraint(greaterThanOrEqualTo: title.trailingAnchor, constant: BranchCell.gap),
            marks.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -BranchCell.gap),
            marks.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    private static let leading: CGFloat = 2
    private static let symbolWidth: CGFloat = 20
    private static let gap: CGFloat = 6
    private static let spacing: CGFloat = 4

    override func setFrameSize(_ size: NSSize) {
        let widthChanged = size.width != frame.width
        super.setFrameSize(size)
        if widthChanged { fit() }
    }

    /// Shows the marks while the row has room for the whole title beside them: they give way one
    /// by one from the trailing side, the last first, and the title is cut only once none is left.
    private func fit() {
        guard let title = textField else { return }
        let words = marks.arrangedSubviews
        // The symbol, the title and the space after the last mark; the first mark stands a gap
        // after the title, the others a spacing after the one before.
        var room = frame.width - BranchCell.leading - BranchCell.symbolWidth - 2 * BranchCell.gap
            - ceil(title.intrinsicContentSize.width)
        var before = BranchCell.gap
        var fits = true
        for mark in words {
            room -= before + ceil(mark.intrinsicContentSize.width)
            before = BranchCell.spacing
            fits = fits && room >= 0
            mark.isHidden = !fits
        }
        marks.isHidden = !words.contains { !$0.isHidden }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// Shows the row: `marks` are the core's words, each with the name of its identifier,
    /// `<identifier>.<name>`; the checkmark, in the symbol's place, is `<identifier>.current`, and
    /// VoiceOver says `currentWords` of it, where the symbol is no more than decoration.
    func show(_ symbol: SidebarIcon, title: String, help: String?, current checkedOut: Bool, currentWords: String,
              marks given: [(String, String)], identifier: String) {
        icon = checkedOut ? nil : symbol
        if checkedOut { imageView?.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil) }
        imageView?.setAccessibilityIdentifier(checkedOut ? "\(identifier).current" : "\(identifier).symbol")
        imageView?.setAccessibilityElement(checkedOut)
        imageView?.setAccessibilityLabel(checkedOut ? currentWords : nil)
        textField?.stringValue = title
        toolTip = help
        marks.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (name, words) in given {
            let mark = NSTextField(labelWithString: words)
            mark.textColor = .secondaryLabelColor
            mark.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            mark.setContentCompressionResistancePriority(.required, for: .horizontal)
            mark.setAccessibilityIdentifier("\(identifier).\(name)")
            marks.addArrangedSubview(mark)
        }
        setAccessibilityIdentifier(identifier)
        fit()
    }
}
