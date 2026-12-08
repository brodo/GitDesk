// What git foresees of a merge or a rebase of a branch, `gd_MergePreview`, as the symbol before the
// line that says it in the dialogs that pick a branch and in the comparison: a small spinner while
// git checks, a green checkmark where it brings the commits without a conflict, an orange warning
// where files will conflict and a red cross where it can't, as GitHub Desktop's
// `ActionStatusIcon` marks them. The line says it in words, which VoiceOver reads: the symbol is
// not an element of its own.

import AppKit
import CGitDesk

@MainActor
final class PreviewMark: NSView {
    private let spinner = NSProgressIndicator()
    private let image = NSImageView()
    private static let size: CGFloat = 14

    init() {
        super.init(frame: .zero)
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        for part in [spinner, image] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
            NSLayoutConstraint.activate([
                part.centerXAnchor.constraint(equalTo: centerXAnchor),
                part.centerYAnchor.constraint(equalTo: centerYAnchor),
            ])
        }
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: PreviewMark.size),
            heightAnchor.constraint(equalToConstant: PreviewMark.size),
            spinner.widthAnchor.constraint(equalToConstant: PreviewMark.size),
            spinner.heightAnchor.constraint(equalToConstant: PreviewMark.size),
        ])
        setContentHuggingPriority(.required, for: .horizontal)
        setAccessibilityElement(false)
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// Shows `preview`; nothing where git foresees nothing.
    func show(_ preview: gd_MergePreview?) {
        isHidden = preview == nil
        guard let preview else {
            spinner.stopAnimation(nil)
            return
        }
        let loading = preview == GD_MergePreview_loading
        if loading { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
        image.isHidden = loading
        let (name, color): (String, NSColor) = switch preview {
        case GD_MergePreview_conflicts: ("exclamationmark.triangle.fill", .systemOrange)
        case GD_MergePreview_unrelated: ("xmark.circle.fill", .systemRed)
        default: ("checkmark.circle.fill", .systemGreen)
        }
        image.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .regular))
        image.contentTintColor = color
    }
}
