// The details of the commit the history has selected, over its files.

import AppKit
import CGitDesk

/// The selected commit, `CommitDetails`: its summary, its description, and under them who wrote
/// it, with the initials of the author, the name and the email, when, its short sha and its tags.
@MainActor
final class CommitDetailsView {
    let view: NSStackView
    private let summary = label(size: 15)
    private let details = label()
    private let avatar = Avatar(size: 20)
    private let author = NSTextField(labelWithString: "")
    private let email = NSTextField(labelWithString: "")
    private let authorItem: NSStackView
    private let date = NSTextField(labelWithString: "")
    private let dateItem: NSStackView
    private let sha = NSTextField(labelWithString: "")
    private let tags = row([], spacing: 4)

    init() {
        summary.font = .systemFont(ofSize: 15, weight: .semibold)
        summary.isSelectable = true
        details.isSelectable = true
        details.maximumNumberOfLines = 8
        details.textColor = .secondaryLabelColor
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
        for (text, id) in [(summary, "history.summary"), (details, "history.description"), (author, "history.author"),
                           (email, "history.email"), (date, "history.date"), (sha, "history.sha")] {
            text.setAccessibilityIdentifier(id)
        }
        authorItem = row([avatar, author, email], spacing: 6)
        dateItem = row([symbol("clock", size: 11), date], spacing: 4)
        let shaItem = row([symbol("number", size: 11), sha], spacing: 3)
        let meta = row([authorItem, dateItem, shaItem, tags], spacing: 16)
        // The items keep to each other, the tags too, whatever width the details have.
        meta.setHuggingPriority(.defaultHigh, for: .horizontal)
        email.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        view = column([summary, details, meta], spacing: 6)
        view.setCustomSpacing(10, after: details)
        view.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        for part in [summary, details] {
            part.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            part.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -32).isActive = true
        }
    }

    /// Shows `commit`, nil while not one commit is selected.
    func render(_ commit: gd_CommitDetails?) {
        view.isHidden = commit == nil
        guard let commit else { return }
        summary.stringValue = text(commit.summary)
        let description = optional(commit.has_description, commit.description)
        details.stringValue = description ?? ""
        details.isHidden = description == nil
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
    }
}
