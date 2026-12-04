// The detail of the area Issues: the issue selected, `IssueDetails`, or what the model says while
// none is (docs/ux/macos-conventions.md, "A detail of labelled fields").

import AppKit
import CGitDesk

/// The issue selected, in a view that scrolls: its title; a line of its short id, Open or Closed,
/// its workflow state, its author and its date; its fields in a grid, Labels, Milestone, Parent,
/// Blocked by and Blocks, an issue named there a link that sends `issue.select`; its description
/// and its comments, as they were written, each text selectable. It is drawn again only where what
/// it shows changed, so a selection of its text stays. While no issue is selected, the model's
/// placeholder in the middle of the pane.
@MainActor
final class IssueDetailView {
    let view = NSView()
    private let core: Core
    /// The notice, which shows while the model has one.
    private let notice = NoticeBox(identifier: "issues.notice")
    private let scroll = NSScrollView()
    private let page: NSStackView
    private let placeholder = label()
    private let placeholderView: NSView
    /// What is drawn, as the event said it: an event that says the same draws nothing again.
    private var drawn: Details?
    /// The links drawn, which each event enables.
    private var links: [LinkButton] = []

    init(core: Core) {
        self.core = core
        page = column([], spacing: 12)
        page.edgeInsets = NSEdgeInsets(top: 16, left: 20, bottom: 20, right: 20)
        let document = FlippedView()
        page.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(page)
        document.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = document
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        NSLayoutConstraint.activate([
            page.topAnchor.constraint(equalTo: document.topAnchor),
            page.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            page.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            page.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
        ])
        let image = NSImageView()
        image.image = SidebarIcon.issues.image(.default)
        image.image?.size = NSSize(width: 44, height: 44)
        image.contentTintColor = .tertiaryLabelColor
        placeholder.textColor = .secondaryLabelColor
        placeholder.alignment = .center
        placeholder.setAccessibilityIdentifier("issue.placeholder")
        let middle = column([image, placeholder], spacing: 12)
        middle.alignment = .centerX
        placeholderView = NSView()
        middle.translatesAutoresizingMaskIntoConstraints = false
        placeholderView.addSubview(middle)
        NSLayoutConstraint.activate([
            middle.centerXAnchor.constraint(equalTo: placeholderView.centerXAnchor),
            middle.centerYAnchor.constraint(equalTo: placeholderView.centerYAnchor),
            middle.widthAnchor.constraint(lessThanOrEqualTo: placeholderView.widthAnchor, constant: -40),
        ])

        let stack = column([notice.view, scroll], spacing: 0)
        for part in stack.arrangedSubviews {
            part.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        scroll.setContentHuggingPriority(.init(1), for: .vertical)
        for part in [stack, placeholderView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            placeholderView.topAnchor.constraint(equalTo: scroll.topAnchor),
            placeholderView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            placeholderView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            placeholderView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    /// A view whose content starts at its top, as a page reads.
    private final class FlippedView: NSView {
        override var isFlipped: Bool { true }
    }

    /// Shows the issue of `model`, as `shown` offers its links.
    func render(_ model: gd_IssuesModel, of shown: Shown) {
        notice.show(optional(model.has_notice, model.notice).map { text($0.text) })
        let says = optional(model.has_placeholder, model.placeholder)
        placeholder.stringValue = says ?? ""
        placeholderView.isHidden = says == nil
        let labels = list(model.labels, model.labels_len).map { text($0.name) }
        let details = optional(model.has_issue, model.issue).map { Details($0, labels: labels) }
        if details != drawn {
            drawn = details
            // The page stays, empty under the placeholder, as the toolbar draws over a view that scrolls.
            if let details { draw(details) } else { clear() }
            scroll.contentView.scroll(to: .zero)
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        for link in links { link.enable(GD_ACTION_issue_select, in: shown) }
    }

    private func clear() {
        page.arrangedSubviews.forEach { $0.removeFromSuperview() }
        links = []
    }

    /// Lays the page out anew for `issue`.
    private func draw(_ issue: Details) {
        clear()
        let title = prose(issue.title, size: 18, weight: .semibold, id: "issue.title")
        page.addArrangedSubview(title)

        // The line under the title: each of its items a label of its own.
        let shortId = small(issue.shortId, mono: true, id: "issue.shortId")
        var meta: [NSView] = [row([symbol("number", size: 11), shortId], spacing: 3), stateBadge(issue.state)]
        if let workflow = issue.workflow {
            meta.append(small(workflow, id: "issue.workflow"))
        }
        let author = small(issue.author, weight: .semibold, id: "issue.author")
        let date = small(issue.date, id: "issue.date")
        meta.append(row([symbol("person", size: 11), author], spacing: 4))
        meta.append(row([symbol("clock", size: 11), date], spacing: 4))
        let line = leading(meta, spacing: 12)
        page.addArrangedSubview(line)
        var wide: [NSView] = [title, line]

        // The fields, each label at the trailing side of its column; one with nothing is left out.
        var fields: [(String, String, NSView)] = []
        if !issue.labels.isEmpty {
            let badges = row(issue.labels.map { name in
                let badge = Badge(name, tint: .systemGray)
                badge.text.setAccessibilityIdentifier("issue.label:\(name)")
                return badge
            }, spacing: 4)
            fields.append(("labels", GD_TEXT_labels, badges))
        }
        if let milestone = issue.milestone {
            let name = NSTextField(labelWithString: milestone)
            name.isSelectable = true
            name.setAccessibilityIdentifier("issue.milestone")
            fields.append(("milestone", GD_TEXT_milestone, name))
        }
        for (name, title, issues) in [("parent", GD_TEXT_parent_issue, issue.parent.map { [$0] } ?? []),
                                      ("blockedBy", GD_TEXT_blocked_by, issue.blockedBy),
                                      ("blocks", GD_TEXT_blocks, issue.blocks)] where !issues.isEmpty {
            fields.append((name, title, column(issues.map { linkRow($0, field: name) }, spacing: 4)))
        }
        if !fields.isEmpty {
            let grid = NSGridView(views: fields.map { field in
                let label = NSTextField(labelWithString: field.1)
                label.textColor = .secondaryLabelColor
                label.setAccessibilityIdentifier("issue.\(field.0).label")
                return [label, field.2]
            })
            grid.rowSpacing = 8
            grid.columnSpacing = 12
            grid.column(at: 0).xPlacement = .trailing
            grid.column(at: 1).xPlacement = .leading
            grid.rowAlignment = .firstBaseline
            // The capsules of the labels have no baseline: their row is centered.
            if !issue.labels.isEmpty {
                grid.row(at: 0).rowAlignment = .none
                grid.row(at: 0).yPlacement = .center
            }
            let fieldsLine = leading([grid], spacing: 0)
            page.setCustomSpacing(16, after: line)
            page.addArrangedSubview(fieldsLine)
            wide.append(fieldsLine)
        }

        // The description and the comments, as they were written.
        var texts: [NSView] = []
        if !issue.description.isEmpty {
            texts.append(prose(issue.description, id: "issue.description"))
        }
        for (index, comment) in issue.comments.enumerated() {
            let id = "issue.comment:\(index)"
            let author = small(comment.author, weight: .semibold, id: "\(id).author")
            let date = small(comment.date, id: "\(id).date")
            let words = prose(comment.text, id: "\(id).text")
            let block = column([row([author, date], spacing: 8), words], spacing: 6)
            words.widthAnchor.constraint(equalTo: block.widthAnchor).isActive = true
            texts.append(block)
        }
        for part in texts {
            let line = separator(vertical: false)
            page.addArrangedSubview(line)
            line.widthAnchor.constraint(equalTo: page.widthAnchor, constant: -40).isActive = true
            page.addArrangedSubview(part)
        }
        for part in wide + texts {
            part.widthAnchor.constraint(equalTo: page.widthAnchor, constant: -40).isActive = true
        }
    }

    /// `views` in a row at the leading side of the page, the rest of its width empty: as wide as
    /// they are, and cut where the page is narrower.
    private func leading(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let rest = NSView()
        rest.setContentHuggingPriority(.init(1), for: .horizontal)
        rest.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        let line = row(views + [rest], spacing: spacing)
        line.distribution = .fill
        return line
    }

    /// An issue named by a field: the mark of Open or Closed, its short id, and its title as a link.
    private func linkRow(_ link: Link, field: String) -> NSView {
        let named = link.shortId
        let id = "issue.\(field):\(named)"
        let state = text(gd_IssueState_text(link.state))
        let mark = symbol(link.state == GD_IssueState_open ? "circle" : "checkmark.circle", size: 11)
        mark.setAccessibilityElement(true)
        mark.setAccessibilityLabel(state)
        mark.toolTip = state
        mark.setAccessibilityIdentifier("\(id).state")
        let shortId = small(link.shortId, mono: true, id: "\(id).shortId")
        let target = link.id
        let button = LinkButton(link.title, identifier: id) { [core] in
            core.send(target, gd_send_issue_select)
        }
        links.append(button)
        let line = row([mark, shortId, button], spacing: 6)
        line.alignment = .firstBaseline
        return line
    }

    /// Open or Closed on a capsule tinted green or purple, the word beside the color.
    private func stateBadge(_ state: gd_IssueState) -> NSView {
        let tint: NSColor = state == GD_IssueState_open ? .systemGreen : .systemPurple
        let badge = Badge(text(gd_IssueState_text(state)), tint: tint)
        badge.text.setAccessibilityIdentifier("issue.state")
        return badge
    }

    /// A label of one line in small text, secondary unless `weight` stresses it, which can be
    /// selected.
    private func small(_ words: String, weight: NSFont.Weight = .regular, mono: Bool = false,
                       id: String) -> NSTextField {
        let label = NSTextField(labelWithString: words)
        let size = NSFont.smallSystemFontSize
        label.font = mono ? .monospacedSystemFont(ofSize: size, weight: weight)
            : .systemFont(ofSize: size, weight: weight)
        label.textColor = weight == .regular ? .secondaryLabelColor : .labelColor
        label.lineBreakMode = .byTruncatingTail
        label.isSelectable = true
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.setAccessibilityIdentifier(id)
        return label
    }

    /// Text as it was written, which wraps at the page's width and can be selected.
    private func prose(_ words: String, size: CGFloat = NSFont.systemFontSize, weight: NSFont.Weight = .regular,
                       id: String) -> NSTextField {
        let label = WidthWrappedLabel(wrappingLabelWithString: words)
        label.font = .systemFont(ofSize: size, weight: weight)
        label.isSelectable = true
        label.setAccessibilityIdentifier(id)
        return label
    }
}

/// A title drawn in the system's link color, with no bezel, the pointer a hand over it: a click
/// runs `run`.
final class LinkButton: NSButton {
    private var run: () -> Void = {}

    convenience init(_ title: String, identifier: String, run: @escaping () -> Void) {
        self.init(title: title, target: nil, action: nil)
        self.run = run
        target = self
        action = #selector(clicked)
        isBordered = false
        attributedTitle = NSAttributedString(string: title, attributes: [
            .foregroundColor: NSColor.linkColor,
            .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
        ])
        // Cut at its end where the page is narrower than its title.
        lineBreakMode = .byTruncatingTail
        setAccessibilityIdentifier(identifier)
    }

    @objc private func clicked() {
        run()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }
}

/// An issue the detail names, read out of the event.
private struct Link: Equatable {
    let id: String
    let shortId: String
    let title: String
    let state: gd_IssueState

    init(_ link: gd_IssueLink) {
        id = text(link.id)
        shortId = text(link.shortId)
        title = text(link.title)
        state = link.state
    }
}

/// A comment, read out of the event.
private struct Comment: Equatable {
    let author: String
    let date: String
    let text: String
}

/// What the detail draws of `gd_IssueDetails`, read out of the event, its labels by their names.
private struct Details: Equatable {
    let id: String
    let shortId: String
    let title: String
    let state: gd_IssueState
    let workflow: String?
    let author: String
    let date: String
    let labels: [String]
    let milestone: String?
    let parent: Link?
    let blockedBy: [Link]
    let blocks: [Link]
    let description: String
    let comments: [Comment]

    init(_ issue: gd_IssueDetails, labels names: [String]) {
        id = text(issue.id)
        shortId = text(issue.shortId)
        title = text(issue.title)
        state = issue.state
        workflow = optional(issue.has_workflow, issue.workflow)
        author = text(issue.author)
        date = text(issue.date)
        labels = list(issue.labels, issue.labels_len).compactMap { Int($0) < names.count ? names[Int($0)] : nil }
        milestone = optional(issue.has_milestone, issue.milestone)
        parent = optional(issue.has_parent, issue.parent).map(Link.init)
        blockedBy = list(issue.blockedBy, issue.blockedBy_len).map(Link.init)
        blocks = list(issue.blocks, issue.blocks_len).map(Link.init)
        description = text(issue.description)
        comments = list(issue.comments, issue.comments_len).map {
            Comment(author: text($0.author), date: text($0.date), text: text($0.text))
        }
    }
}
