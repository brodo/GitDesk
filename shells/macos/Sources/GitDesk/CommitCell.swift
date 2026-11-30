// A row of the history's list of commits, and the badge of a tag it and the details show.

import AppKit
import CGitDesk

/// The name of a tag on a tinted capsule. Its identifier is that of its text.
final class TagBadge: Badge {
    init(_ name: String, identifier: String) {
        super.init(name, tint: .systemBlue, symbolName: "tag.fill")
        text.setAccessibilityIdentifier(identifier)
    }
}

/// A row of the history: the initials of its author, the summary of a commit and its tags over
/// its byline, the mark of a merge, and an arrow while the core marks it as not pushed, each mark
/// with the core's words as its help and its accessibility label.
final class CommitCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("commit")
    private let avatar = Avatar(size: 24)
    private let summary = NSTextField(labelWithString: "")
    private let byline = NSTextField(labelWithString: "")
    private let tags = row([], spacing: 4)
    private let merge = symbol("arrow.triangle.merge", size: 12)
    private let unpushed = symbol("arrow.up.circle", size: 13)

    init() {
        super.init(frame: .zero)
        identifier = CommitCell.id
        merge.toolTip = GD_TEXT_merge_commit_help
        merge.setAccessibilityLabel(GD_TEXT_merge_commit_help)
        unpushed.toolTip = GD_TEXT_unpushed_commit_help
        unpushed.setAccessibilityLabel(GD_TEXT_unpushed_commit_help)
        for text in [summary, byline] {
            text.lineBreakMode = .byTruncatingTail
            text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        summary.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        byline.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        byline.textColor = .secondaryLabelColor
        // The tags follow the summary, so the byline under them keeps the width of the row.
        tags.setContentHuggingPriority(.required, for: .horizontal)
        tags.setContentCompressionResistancePriority(.required, for: .horizontal)
        let top = row([summary, tags], spacing: 6)
        let lines = column([top, byline], spacing: 2)
        top.widthAnchor.constraint(lessThanOrEqualTo: lines.widthAnchor).isActive = true
        byline.widthAnchor.constraint(lessThanOrEqualTo: lines.widthAnchor).isActive = true
        lines.setContentHuggingPriority(.init(1), for: .horizontal)
        lines.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        // The marks take room only while they show, so a summary is cut no sooner than it must.
        let marks = row([merge, unpushed], spacing: 6)
        marks.setHuggingPriority(.required, for: .horizontal)
        let stack = row([avatar, lines, marks], spacing: 6)
        // The lines take the width the others leave, however short their text.
        stack.distribution = .fill
        stack.setCustomSpacing(10, after: avatar)
        // A commit without initials keeps their place, so the summaries line up.
        stack.detachesHiddenViews = false
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 6, bottom: 0, right: 6)
        stack.pin(to: self)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    /// The row's labels and marks turn white on the background of a selection that has the focus;
    /// so do the initials and the tags, which have colours of their own.
    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { emphasize() }
    }

    private func emphasize() {
        let emphasized = backgroundStyle == .emphasized
        avatar.emphasize(emphasized)
        for case let badge as Badge in tags.arrangedSubviews { badge.emphasize(emphasized) }
    }

    /// Shows `commit`; a commit that could not be read is blank until the next event.
    func show(_ commit: gd_CommitInfo?) {
        let sha = text(commit?.sha)
        summary.stringValue = text(commit?.summary)
        summary.setAccessibilityIdentifier("commit:\(sha)")
        let said = commit.flatMap { optional($0.has_byline, $0.byline) }
        byline.stringValue = said ?? ""
        byline.isHidden = said == nil
        byline.setAccessibilityIdentifier("byline:\(sha)")
        avatar.show(commit.flatMap { optional($0.has_initials, $0.initials) })
        avatar.text.setAccessibilityIdentifier("initials:\(sha)")
        tags.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for name in list(commit?.tags, commit?.tags_len ?? 0).map({ text($0) }) {
            tags.addArrangedSubview(TagBadge(name, identifier: "tag:\(name)"))
        }
        emphasize()
        merge.isHidden = commit?.merge != 1
        merge.setAccessibilityIdentifier("merge:\(sha)")
        unpushed.isHidden = commit?.unpushed != 1
        unpushed.setAccessibilityIdentifier("unpushed:\(sha)")
    }
}
