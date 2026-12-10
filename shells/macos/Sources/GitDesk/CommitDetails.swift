// The details of the commit the history has selected, over its files.

import AppKit
import CGitDesk

/// The selected commit, `CommitDetails`: its summary, its description, and under them who wrote
/// it, with the initials of the author, the name and the email, when, its short sha and its tags,
/// and under them its signature, where it is signed.
/// The description is in a box of a few lines that scrolls, with a disclosure button beside it
/// that shows it whole and collapses it again, while the core offers it
/// (docs/ux/macos-conventions.md, "Disclosure buttons"). The addresses the core finds in the
/// summary and the description are drawn as links (docs/ux/macos-conventions.md, "A link in
/// text"), the issues, people, files and commits they refer to as chips ("A reference in a text"),
/// and a click on one sends it.
@MainActor
final class CommitDetailsView {
    let view: NSStackView
    private let core: Core
    private let summary = SummaryText()
    private let description = DescriptionBox()
    /// Shows the whole description, and collapses it again (`commitDescription.toggle`).
    private let toggle = ActionButton("", identifier: "history.descriptionToggle",
                                      stands: GD_ACTION_commitDescription_toggle) {}
    private let descriptionRow: NSStackView
    private let avatar = Avatar(size: 20)
    private let author = NSTextField(labelWithString: "")
    private let email = NSTextField(labelWithString: "")
    private let authorItem: NSStackView
    private let date = NSTextField(labelWithString: "")
    private let dateItem: NSStackView
    private let sha = NSTextField(labelWithString: "")
    private let tags = row([], spacing: 4)
    /// The signature, where the commit is signed: a seal coloured by how it stands, what git says
    /// of it, and the signer and the key in secondary text (docs/decisions.md).
    private let seal = symbol("checkmark.seal.fill", size: 11)
    private let signature = NSTextField(labelWithString: "")
    private let signer = NSTextField(labelWithString: "")
    private let signatureItem: NSStackView
    /// The event shown last, which offers the button's action and the report of the measure.
    private var shown: Shown?
    /// The commit shown, and whether its description is expanded and longer than its box collapsed,
    /// as the core says.
    private var commit: String?
    private var expanded = false
    private var overflows = false
    /// What was reported last of the description of a commit, by its sha: a measure the core already
    /// had of it, which it takes or refuses as stale, is not sent again.
    private var reported: (sha: String, overflows: Bool)?

    init(core: Core) {
        self.core = core
        summary.base = [.font: NSFont.systemFont(ofSize: 15, weight: .semibold), .foregroundColor: NSColor.labelColor]
        summary.setAccessibilityIdentifier("history.summary")
        author.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        email.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        email.textColor = .secondaryLabelColor
        email.isSelectable = true
        email.lineBreakMode = .byTruncatingTail
        email.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        avatar.text.setAccessibilityIdentifier("history.initials")
        date.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        date.textColor = .secondaryLabelColor
        sha.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        sha.textColor = .secondaryLabelColor
        sha.isSelectable = true
        for (text, id) in [(author, "history.author"), (email, "history.email"), (date, "history.date"),
                           (sha, "history.sha")] {
            text.setAccessibilityIdentifier(id)
        }
        toggle.bezelStyle = .pushDisclosure
        toggle.setButtonType(.pushOnPushOff)
        toggle.imagePosition = .imageOnly
        toggle.setContentHuggingPriority(.required, for: .horizontal)
        toggle.setContentCompressionResistancePriority(.required, for: .horizontal)
        // The button keeps its room while it is hidden, so the description is as wide whether it
        // shows or not, and is measured at the width it is drawn at.
        descriptionRow = row([description, toggle], spacing: 8)
        descriptionRow.alignment = .top
        descriptionRow.detachesHiddenViews = false
        authorItem = row([avatar, author, email], spacing: 6)
        dateItem = row([symbol("clock", size: 11), date], spacing: 4)
        let shaItem = row([symbol("number", size: 11), sha], spacing: 3)
        let meta = row([authorItem, dateItem, shaItem, tags], spacing: 16)
        // The items keep to each other, the tags too, whatever width the details have.
        meta.setHuggingPriority(.defaultHigh, for: .horizontal)
        email.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        signature.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        signer.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        signer.textColor = .secondaryLabelColor
        signer.isSelectable = true
        signer.lineBreakMode = .byTruncatingMiddle
        signer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        signer.setAccessibilityIdentifier("history.signer")
        signature.setAccessibilityIdentifier("history.signature")
        signatureItem = row([seal, signature, signer], spacing: 4)
        view = column([summary, descriptionRow, meta, signatureItem], spacing: 6)
        view.setCustomSpacing(10, after: descriptionRow)
        view.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        for part in [summary, descriptionRow] {
            part.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            part.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -32).isActive = true
        }
        toggle.run = { [weak self] in
            guard let self else { return }
            // Collapsed, it shows its first lines again, as GitHub Desktop's does.
            if expanded { description.scrollToTop() }
            core.send(gd_send_commitDescription_toggle)
        }
        description.resized = { [weak self] in self?.fit() }
        summary.clicked = { [weak self] part in self?.open(part, of: GD_MessageField_summary) }
        description.text.clicked = { [weak self] part in self?.open(part, of: GD_MessageField_description) }
    }

    /// Sends the link `part` of `message` clicked, where the event shown offers it: an address
    /// opens in the browser, an issue is selected in the area Issues, a person's commits are
    /// listed, a commit is selected in the history, a file is shown in the area Files.
    private func open(_ part: MessagePart, of message: gd_MessageField) {
        guard let shown, let action = Self.action(of: part), shown.can(action) else { return }
        let choice = gd_MessageLinkChoice(message: message, part: UInt32(part.place))
        if !part.link.isEmpty { return core.send(choice, gd_send_commit_link_open) }
        switch part.reference {
        case GD_ReferenceKind_issue: core.send(choice, gd_send_commit_link_issue)
        case GD_ReferenceKind_person:
            core.send(gd_send_history_author) { text in gd_AuthorChoice(author: text(part.refersTo)) }
        case GD_ReferenceKind_commit: core.send(part.refersTo, gd_send_commit_link_commit)
        default: core.send(part.refersTo, gd_send_commit_link_path)
        }
    }

    /// The action a click on `part` sends; nil for text.
    private static func action(of part: MessagePart) -> gd_action_id? {
        part.link.isEmpty ? action(of: part.reference) : GD_ACTION_commit_link_open
    }

    /// The action a click on a reference of `kind` sends; nil for none.
    private static func action(of kind: gd_ReferenceKind) -> gd_action_id? {
        switch kind {
        case GD_ReferenceKind_issue: return GD_ACTION_commit_link_issue
        case GD_ReferenceKind_person: return GD_ACTION_history_author
        case GD_ReferenceKind_commit: return GD_ACTION_commit_link_commit
        case GD_ReferenceKind_path: return GD_ACTION_commit_link_path
        default: return nil
        }
    }

    /// Shows `commit`, nil while not one commit is selected, as `shown` offers its actions.
    func render(_ commit: gd_CommitDetails?, of shown: Shown) {
        self.shown = shown
        view.isHidden = commit == nil
        let selected = commit.map { text($0.sha) }
        // Another commit is measured anew: the core says nothing of it yet.
        if selected != self.commit { reported = nil }
        self.commit = selected
        guard let commit else { return }
        summary.show(MessagePart.parts(commit.summaryParts, commit.summaryParts_len))
        let words = optional(commit.has_description, commit.description)
        description.show(MessagePart.parts(commit.descriptionParts, commit.descriptionParts_len))
        for text in [summary, description.text] {
            text.offer { kind in
                guard let action = Self.action(of: kind) else { return (false, nil) }
                return (shown.can(action), shown.why(action))
            }
        }
        descriptionRow.isHidden = words == nil
        let button = optional(commit.has_toggle, commit.toggle)
        expanded = button?.expanded ?? 0 != 0
        // Collapsed, the button shows while the description is longer than its box.
        overflows = button != nil && !expanded
        toggle.isHidden = button == nil
        toggle.state = expanded ? .on : .off
        toggle.help = button.map { text($0.help) }
        toggle.setAccessibilityLabel(button.map { text($0.label) })
        toggle.enable(shown)
        let name = optional(commit.has_authorName, commit.authorName)
        let address = optional(commit.has_authorEmail, commit.authorEmail)
        author.stringValue = name ?? ""
        author.isHidden = name == nil
        email.stringValue = address ?? ""
        email.isHidden = address == nil
        avatar.show(optional(commit.has_initials, commit.initials))
        authorItem.isHidden = name == nil && address == nil
        let when = optional(commit.has_date, commit.date)
        date.stringValue = when ?? ""
        dateItem.isHidden = when == nil
        sha.stringValue = text(commit.shortSha)
        tags.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for name in list(commit.tags, commit.tags_len).map({ text($0) }) {
            tags.addArrangedSubview(TagBadge(name, identifier: "detailTag:\(name)"))
        }
        showSignature(optional(commit.has_signature, commit.signature))
        fit()
    }

    /// Shows the signature `line`, and hides its row where there is none.
    private func showSignature(_ line: gd_SignatureLine?) {
        signatureItem.isHidden = line == nil
        guard let line else { return }
        let (name, color): (String, NSColor) = switch line.standing {
        case GD_SignatureStanding_good: ("checkmark.seal.fill", .systemGreen)
        case GD_SignatureStanding_bad: ("xmark.seal.fill", .systemRed)
        default: ("exclamationmark.triangle.fill", .systemOrange)
        }
        seal.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .regular))
        seal.contentTintColor = color
        signature.stringValue = text(line.text)
        signer.stringValue = text(line.detail)
        signer.isHidden = signer.stringValue.isEmpty
    }

    /// Draws the description as tall as it is, expanded, or as its box, collapsed, and reports
    /// whether it is longer than its box where the core says otherwise: only the shell can measure
    /// it, at the width it is drawn at.
    private func fit() {
        guard let commit, !descriptionRow.isHidden, let measured = description.fit(expanded: expanded) else { return }
        guard !expanded, measured != overflows, let shown, shown.can(GD_ACTION_commitDescription_measured) else {
            return
        }
        if let last = reported, last.sha == commit, last.overflows == measured { return }
        reported = (commit, measured)
        core.send(gd_DescriptionMeasured(overflows: measured ? 1 : 0), gd_send_commitDescription_measured)
    }
}

/// The description of a commit: its text in a box that scrolls, a few lines tall collapsed and as
/// tall as the text expanded, but for the room the files and the diff under it keep.
@MainActor
final class DescriptionBox: NSScrollView {
    /// The lines the box shows collapsed.
    static let collapsedLines: CGFloat = 8
    let text = MessageText()
    /// How tall the box is. Expanded, a description taller than the room left gives way to the
    /// files and the diff, and to the window's size.
    private lazy var height: NSLayoutConstraint = {
        let height = heightAnchor.constraint(equalToConstant: 0)
        height.priority = .defaultHigh
        height.isActive = true
        return height
    }()
    /// The width the box was last laid out at.
    private var width: CGFloat = 0
    /// The box was laid out at another width: what fits in it may have changed.
    var resized: () -> Void = {}

    init() {
        super.init(frame: .zero)
        text.base = [
            .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        text.isVerticallyResizable = true
        text.isHorizontallyResizable = false
        text.autoresizingMask = [.width]
        text.setAccessibilityIdentifier("history.description")
        documentView = text
        drawsBackground = false
        borderType = .noBorder
        hasVerticalScroller = true
        autohidesScrollers = true
        translatesAutoresizingMaskIntoConstraints = false
        setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        height.constant = 0
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// Shows the description in `parts`, from its first line where it changed.
    func show(_ parts: [MessagePart]) {
        if text.show(parts) { scrollToTop() }
    }

    func scrollToTop() {
        contentView.scroll(to: .zero)
        reflectScrolledClipView(contentView)
    }

    /// Sizes the box for its text, `expanded` or not, and says whether the text is longer than the
    /// box collapsed; nil while the box has no width to measure at.
    func fit(expanded: Bool) -> Bool? {
        let width = contentSize.width
        guard width > 20, let font = text.base[.font] as? NSFont, let shown = text.textStorage else { return nil }
        // Laid out at that width, each chip as wide as it is drawn.
        let storage = NSTextStorage(attributedString: shown)
        let manager = NSLayoutManager()
        storage.addLayoutManager(manager)
        let container = NSTextContainer(size: NSSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        manager.ensureLayout(for: container)
        let whole = ceil(manager.usedRect(for: container).height)
        let collapsed = ceil(NSLayoutManager().defaultLineHeight(for: font) * Self.collapsedLines)
        let tall = expanded ? whole : min(whole, collapsed)
        if height.constant != tall { height.constant = tall }
        // Expanded, it grows within the window, which keeps its size.
        let priority: NSLayoutConstraint.Priority = expanded ? .windowSizeStayPut - 10 : .defaultHigh
        if height.priority != priority { height.priority = priority }
        return whole > collapsed
    }

    override func layout() {
        super.layout()
        guard bounds.width != width else { return }
        width = bounds.width
        resized()
    }
}

/// A part of a commit's summary or description as the shell keeps it (`gd_MessagePart`): its words,
/// the address it links to or what it refers to, its help, and its place among the parts, which a
/// click sends.
struct MessagePart: Equatable {
    let words: String
    let link: String
    let reference: gd_ReferenceKind
    let refersTo: String
    let help: String?
    let place: Int

    static func parts(_ pointer: UnsafePointer<gd_MessagePart>?, _ count: Int) -> [MessagePart] {
        list(pointer, count).enumerated().map { place, part in
            MessagePart(words: text(part.text), link: text(part.link), reference: part.reference,
                        refersTo: text(part.refersTo), help: optional(part.has_help, part.help), place: place)
        }
    }
}

/// The text of a commit's message, which is read and selected, not edited. An address the core
/// found is drawn as AppKit draws a link, in the link colour, underlined, the pointer a hand over
/// it, the address its tooltip; each issue, person, file and commit it refers to is a chip
/// (ReferenceChip.swift), offered as the view offers its kind's action, its help its tooltip
/// (docs/ux/macos-conventions.md, "A reference in a text"). A click on a link or a chip offered
/// calls `clicked` with its part. Tab and ⇧Tab select the next and the previous link or chip,
/// Return follows the one selected; each is a link to accessibility, and a copy puts a chip's
/// words.
@MainActor
class MessageText: NSTextView, NSTextViewDelegate {
    /// The font and the colour of the text.
    var base: [NSAttributedString.Key: Any] = [:]
    var clicked: (MessagePart) -> Void = { _ in }
    private var parts: [MessagePart] = []
    /// The chips of the text, each with its part.
    private var chips: [(chip: ReferenceChip, part: MessagePart)] = []
    /// The links and chips of the text to accessibility.
    private var links: [LinkElement] = []

    init() {
        super.init(frame: .zero)
        isEditable = false
        isSelectable = true
        drawsBackground = false
        textContainerInset = .zero
        textContainer?.lineFragmentPadding = 0
        textContainer?.widthTracksTextView = true
        // A link's color and underline are its text's own, and a chip draws its own: the text view
        // adds the pointer alone.
        linkTextAttributes = [.cursor: NSCursor.pointingHand]
        delegate = self
    }

    override init(frame: NSRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// Shows `parts`, and says whether they changed. Each chip is withheld until it is offered.
    @discardableResult
    func show(_ parts: [MessagePart]) -> Bool {
        guard parts != self.parts else { return false }
        self.parts = parts
        chips = []
        let shown = NSMutableAttributedString()
        for part in parts {
            if part.reference != GD_ReferenceKind_none, part.link.isEmpty {
                let made = ReferenceChip.made(part.words, part.reference, part.refersTo, told: part.help,
                                              attributes: base)
                shown.append(made.text)
                chips.append((made.chip, part))
                continue
            }
            var attributes = base
            if !part.link.isEmpty {
                attributes[.link] = NSNumber(value: part.place)
                attributes[.toolTip] = part.help
                attributes[.foregroundColor] = NSColor.linkColor
                attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
                // Copied, it links to its address (`TableLooks.copied`).
                attributes[.richLink] = part.link
            }
            shown.append(NSAttributedString(string: part.words, attributes: attributes))
        }
        textStorage?.setAttributedString(shown)
        links = LinkElement.of(self)
        return true
    }

    /// Each chip offered as `offers` says of its kind: one withheld is drawn dimmed and does
    /// nothing, its tooltip the view's reason.
    func offer(_ offers: (gd_ReferenceKind) -> (can: Bool, why: String?)) {
        guard let storage = textStorage, ReferenceChip.offer(storage, offers) else { return }
        needsDisplay = true
        links = LinkElement.of(self)
    }

    func textView(_: NSTextView, clickedOnLink link: Any, at _: Int) -> Bool {
        if let place = (link as? NSNumber)?.intValue, parts.indices.contains(place) { clicked(parts[place]) }
        if let chip = link as? ReferenceChip, chip.offered, let part = chips.first(where: { $0.chip === chip })?.part {
            clicked(part)
        }
        return true
    }

    override func mouseDown(with event: NSEvent) {
        pressingChip(event) { super.mouseDown(with: event) }
    }

    func textView(_: NSTextView, doCommandBy selector: Selector) -> Bool {
        let order = { (_: NSTextView, range: NSRange) in [range.location] }
        return followLinks(selector, NSTextView.linkStops(of: [self], order: order), order: order)
    }

    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] {
        [.rtf, .string]
    }

    /// The text selected, each chip as its words, each address linked.
    override func writeSelection(to board: NSPasteboard, types _: [NSPasteboard.PasteboardType]) -> Bool {
        guard let storage = textStorage else { return false }
        let selected = NSMutableAttributedString()
        for (place, range) in selectedRanges.map(\.rangeValue).enumerated() {
            if place > 0 { selected.append(NSAttributedString(string: "\n")) }
            selected.append(storage.attributedSubstring(from: range))
        }
        return TableGrid.write(TableLooks.copied(selected), to: board)
    }

    /// The text's own, and each link and chip.
    override func accessibilityChildren() -> [Any]? {
        (super.accessibilityChildren() ?? []) + links
    }

    /// The text, each chip its words.
    override func accessibilityValue() -> String? {
        textStorage.map(ReferenceChip.spoken)
    }
}

/// The summary: a `MessageText` as tall as its text, wrapped at the width it is given.
@MainActor
final class SummaryText: MessageText {
    private var width: CGFloat = 0

    override init() {
        super.init()
        translatesAutoresizingMaskIntoConstraints = false
        isVerticallyResizable = false
        isHorizontallyResizable = false
        setContentHuggingPriority(.required, for: .vertical)
    }

    override init(frame: NSRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    override var intrinsicContentSize: NSSize {
        guard let container = textContainer, let manager = layoutManager else { return super.intrinsicContentSize }
        manager.ensureLayout(for: container)
        return NSSize(width: NSView.noIntrinsicMetric, height: ceil(manager.usedRect(for: container).height))
    }

    @discardableResult
    override func show(_ parts: [MessagePart]) -> Bool {
        let changed = super.show(parts)
        if changed { invalidateIntrinsicContentSize() }
        return changed
    }

    override func layout() {
        super.layout()
        guard bounds.width != width else { return }
        width = bounds.width
        invalidateIntrinsicContentSize()
    }
}
