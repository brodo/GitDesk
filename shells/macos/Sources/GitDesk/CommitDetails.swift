// The details of the commit the history has selected, over its files.

import AppKit
import CGitDesk

/// The selected commit, `CommitDetails`: its summary, its description, and under them who wrote
/// it, with the initials of the author, the name and the email, when, its short sha and its tags.
/// The description is in a box of a few lines that scrolls, with a disclosure button beside it
/// that shows it whole and collapses it again, while the core offers it
/// (docs/ux/macos-conventions.md, "Disclosure buttons").
@MainActor
final class CommitDetailsView {
    let view: NSStackView
    private let core: Core
    private let summary = label(size: 15)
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
        summary.font = .systemFont(ofSize: 15, weight: .semibold)
        summary.isSelectable = true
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
        for (text, id) in [(summary, "history.summary"), (author, "history.author"), (email, "history.email"),
                           (date, "history.date"), (sha, "history.sha")] {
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
        view = column([summary, descriptionRow, meta], spacing: 6)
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
        summary.stringValue = text(commit.summary)
        let words = optional(commit.has_description, commit.description)
        description.show(words ?? "")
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
        fit()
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
    private let text = NSTextView()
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
        text.isEditable = false
        text.isSelectable = true
        text.drawsBackground = false
        text.font = .systemFont(ofSize: NSFont.systemFontSize)
        text.textColor = .secondaryLabelColor
        text.textContainerInset = .zero
        text.textContainer?.lineFragmentPadding = 0
        text.textContainer?.widthTracksTextView = true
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

    /// Shows `words`, from its first line where they changed.
    func show(_ words: String) {
        guard text.string != words else { return }
        text.string = words
        scrollToTop()
    }

    func scrollToTop() {
        contentView.scroll(to: .zero)
        reflectScrolledClipView(contentView)
    }

    /// Sizes the box for its text, `expanded` or not, and says whether the text is longer than the
    /// box collapsed; nil while the box has no width to measure at.
    func fit(expanded: Bool) -> Bool? {
        let width = contentSize.width
        guard width > 20, let font = text.font else { return nil }
        let whole = ceil(NSAttributedString(string: text.string, attributes: [.font: font])
            .boundingRect(with: NSSize(width: width, height: .greatestFiniteMagnitude),
                          options: [.usesLineFragmentOrigin, .usesFontLeading]).height)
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
