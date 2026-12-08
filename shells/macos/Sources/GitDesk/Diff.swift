// The diff of a file, as the changes, the history and the stash show it: a pane with the file's
// path over the text of the diff, or a placeholder that says why there are none.

import AppKit
import CGitDesk

/// A diff area, `DiffArea`: the path of the file over the text of a diff, its case `lines`, or a
/// placeholder that says why there are none.
@MainActor
final class DiffPane {
    let view = NSView()
    private let lines = DiffLines()
    private let images = DiffImages()
    private let header: NSView
    private let path = FileName(size: NSFont.smallSystemFontSize, weight: .medium)
    private let empty: NSStackView
    private let placeholder = label(size: NSFont.systemFontSize)
    /// The window's notice, between the path and the text, which it pushes down; the changes show
    /// it here, as the find bar takes its own room over the text.
    private let noticeBar: NoticeBar?
    private var linesUnderHeader: NSLayoutConstraint!
    private var linesUnderNotice: NSLayoutConstraint?

    /// `notice` names the notice's text where the pane shows one.
    init(core: Core, notice: String? = nil) {
        noticeBar = notice.map { NoticeBar(identifier: $0) }
        lines.core = core
        images.core = core
        header = paneHeader([symbol("doc.text"), path], spacing: 6)
        placeholder.textColor = .secondaryLabelColor
        placeholder.alignment = .center
        placeholder.setAccessibilityIdentifier("diff.placeholder")
        let image = symbol("doc.text.magnifyingglass", size: 32, weight: .light, color: .tertiaryLabelColor)
        empty = column([image, placeholder], spacing: 12)
        empty.alignment = .centerX
        for part in [header, lines, images, empty] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            images.topAnchor.constraint(equalTo: header.bottomAnchor),
            images.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            images.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            images.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            lines.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            lines.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            lines.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            empty.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            empty.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
            empty.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -48),
        ])
        linesUnderHeader = lines.topAnchor.constraint(equalTo: header.bottomAnchor)
        linesUnderHeader.isActive = true
        if let noticeBar {
            noticeBar.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(noticeBar)
            NSLayoutConstraint.activate([
                noticeBar.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
                noticeBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
                noticeBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
            ])
            linesUnderNotice = lines.topAnchor.constraint(equalTo: noticeBar.bottomAnchor, constant: 8)
        }
    }

    /// Shows the window's notice over the text, which moves down under it, or none.
    func show(notice: String?) {
        guard let noticeBar, let linesUnderNotice else { return }
        noticeBar.show(notice)
        linesUnderNotice.isActive = false
        linesUnderHeader.isActive = noticeBar.isHidden
        linesUnderNotice.isActive = !noticeBar.isHidden
    }

    /// Shows `area`, which `shown` holds: the folder and the name of its file over its text. The
    /// diff is of the file of `commit` where the history names one.
    func render(_ area: gd_DiffArea, of shown: Shown, commit: String? = nil) {
        let diff = area.lines?.pointee
        let image = area.image?.pointee
        let file = diff.map { text($0.path) }
        lines.render(diff, of: shown, path: file, commit: commit)
        lines.isHidden = diff == nil
        if let diff, let file {
            path.show(folder: optional(diff.has_folder, diff.folder), name: text(diff.name), path: file,
                      prefix: "diff.name")
        }
        images.isHidden = image == nil
        if let image {
            images.render(image, of: shown)
            path.show(folder: optional(image.has_folder, image.folder), name: text(image.name),
                      path: text(image.path), prefix: "diff.name")
        }
        header.isHidden = diff == nil && image == nil
        // A file stored with Git LFS has words of its own, with its size.
        placeholder.stringValue = text(area.lfs?.pointee.text ?? gd_DiffArea_text(area.tag))
        empty.isHidden = diff != nil || image != nil
    }
}

/// A side of a row of a diff: the old file's or the new file's. A row of the unified layout is one
/// line, whose gutter is the old side's.
enum DiffSide {
    case old, new
}
