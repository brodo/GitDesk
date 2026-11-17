// `StashView`: the stashed changes of the current branch, their files and the diff of the file
// picked, with the buttons that restore and discard them. Everything shown is of the last
// event; a click sends an action and changes nothing here.

import AppKit
import CGitDesk

final class StashScreen: Screen {
    let view = NSView()
    private let files: CommittedFileList
    private let diff: DiffPane
    private let notice = errorLabel(identifier: "stash.notice")
    private let restore: ActionButton
    private let discard: ActionButton

    init(core: Core) {
        files = CommittedFileList(identifier: "stash.files", prefix: "stashFile") { path in
            core.send(path: path, gd_send_stashFile_select)
        }
        diff = DiffPane(core: core)
        restore = ActionButton(GD_TEXT_restore, identifier: "stash.restore") { core.send(gd_send_stash_restore) }
        restore.stands = GD_ACTION_stash_restore
        discard = ActionButton(GD_TEXT_discard, identifier: "stash.discard") { core.send(gd_send_stash_discard) }
        discard.stands = GD_ACTION_stash_discard
        restore.bezelStyle = .glass
        restore.tintProminence = .primary
        discard.bezelStyle = .glass
        let title = label(GD_TEXT_stashed_changes, bold: true)
        title.setAccessibilityIdentifier("stash.title")
        let explanation = label(GD_TEXT_restore_explanation, size: NSFont.smallSystemFontSize)
        explanation.textColor = .secondaryLabelColor
        explanation.setAccessibilityIdentifier("stash.explanation")

        // The left: the title and the files, which run under a bar of glass with the buttons.
        let left = NSView()
        let header = column([title, notice], insets: 10)
        let actions = column([explanation, row([discard, NSView(), restore])])
        for part in actions.arrangedSubviews {
            part.widthAnchor.constraint(equalTo: actions.widthAnchor).isActive = true
        }
        let bar = GlassPanel(actions, shape: .concentric(16),
                             padding: NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12))
        for part in [header, files.files.scroll, bar] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            left.addSubview(part)
        }
        files.files.scroll.automaticallyAdjustsContentInsets = false
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: left.safeAreaLayoutGuide.topAnchor),
            header.leadingAnchor.constraint(equalTo: left.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: left.trailingAnchor),
            files.files.scroll.topAnchor.constraint(equalTo: header.bottomAnchor),
            files.files.scroll.leadingAnchor.constraint(equalTo: left.leadingAnchor),
            files.files.scroll.trailingAnchor.constraint(equalTo: left.trailingAnchor),
            files.files.scroll.bottomAnchor.constraint(equalTo: left.bottomAnchor),
            bar.leadingAnchor.constraint(equalTo: left.leadingAnchor, constant: 10),
            bar.trailingAnchor.constraint(equalTo: left.trailingAnchor, constant: -10),
            bar.bottomAnchor.constraint(equalTo: left.bottomAnchor, constant: -10),
        ])
        files.files.underBar = bar
        left.width(320)

        // The right: the diff, which runs under the toolbar.
        let line = NSBox()
        line.boxType = .separator
        for part in [left, line, diff.view] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
            part.topAnchor.constraint(equalTo: view.topAnchor).isActive = true
            part.bottomAnchor.constraint(equalTo: view.bottomAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            left.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            line.leadingAnchor.constraint(equalTo: left.trailingAnchor),
            diff.view.leadingAnchor.constraint(equalTo: line.trailingAnchor),
            diff.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
    }

    func render(_ shown: Shown) {
        guard let model = gd_shown_StashView(shown.event.c)?.pointee else { return }
        notice.stringValue = model.has_notice != 0 ? text(model.notice.text) : ""
        notice.isHidden = model.has_notice == 0
        files.render(model.has_files != 0 ? list(model.files, model.files_len) : list(nil, 0),
                     canSelect: shown.can(GD_ACTION_stashFile_select))
        diff.render(model.diff, of: shown)
        restore.enable(shown)
        discard.enable(shown)
    }
}
