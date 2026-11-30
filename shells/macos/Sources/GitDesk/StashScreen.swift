// `StashView`: the stashed changes of the current branch, their files and the diff of the file
// picked, with the buttons that restore and discard them. Everything shown is of the last
// event; a click sends an action and changes nothing here.

import AppKit
import CGitDesk

@MainActor
final class StashScreen: Screen {
    /// The list: the title, the files and the buttons.
    private let listPane = NSView()
    private let files: CommittedFileList
    private let diff: DiffPane
    private let notice = NoticeBar(identifier: "stash.notice")
    /// The notice, inset, which shows while the model has one.
    private var noticeBox: NSView?
    private let restore: ActionButton
    private let discard: ActionButton

    init(core: Core) {
        files = CommittedFileList(identifier: "stash.files", prefix: "stashFile") { path in
            core.send(path, gd_send_stashFile_select)
        }
        diff = DiffPane(core: core)
        restore = ActionButton(GD_TEXT_restore, identifier: "stash.restore", stands: GD_ACTION_stash_restore) {
            core.send(gd_send_stash_restore)
        }
        discard = ActionButton(GD_TEXT_discard, identifier: "stash.discard", stands: GD_ACTION_stash_discard) {
            core.send(gd_send_stash_discard)
        }
        for button in [restore, discard] {
            button.bezelStyle = .glass
            button.controlSize = .large
        }
        restore.tintProminence = .primary
        restore.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        // Discarding the stash destroys it: its title is red.
        discard.hasDestructiveAction = true
        discard.attributedTitle = NSAttributedString(string: GD_TEXT_discard, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.systemFontSize), .foregroundColor: NSColor.systemRed,
        ])
        let title = headerLabel("stash.title")
        title.stringValue = GD_TEXT_stashed_changes
        let explanation = label(GD_TEXT_restore_explanation, size: NSFont.smallSystemFontSize)
        explanation.textColor = .secondaryLabelColor
        explanation.setAccessibilityIdentifier("stash.explanation")

        // The list: the title and the files, which run under a bar of glass with the buttons.
        let left = listPane
        // The title lines up with the names of the files under it.
        let header = paneHeader([symbol("archivebox", size: 12), title], spacing: 6, leading: 24)
        let noticeBox = column([notice], insets: 8)
        notice.widthAnchor.constraint(equalTo: noticeBox.widthAnchor, constant: -16).isActive = true
        let buttons = row([discard, restore], spacing: 8)
        buttons.distribution = .fillEqually
        let actions = column([explanation, buttons], spacing: 10)
        for part in actions.arrangedSubviews {
            part.widthAnchor.constraint(equalTo: actions.widthAnchor).isActive = true
        }
        let bar = GlassPanel(actions, shape: .concentric(16),
                             padding: NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12))
        let top = column([header, noticeBox], spacing: 0)
        header.widthAnchor.constraint(equalTo: top.widthAnchor).isActive = true
        for part in [top, files.files.scroll, bar] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            left.addSubview(part)
        }
        files.files.scroll.automaticallyAdjustsContentInsets = false
        NSLayoutConstraint.activate([
            top.topAnchor.constraint(equalTo: left.safeAreaLayoutGuide.topAnchor),
            top.leadingAnchor.constraint(equalTo: left.leadingAnchor),
            top.trailingAnchor.constraint(equalTo: left.trailingAnchor),
            files.files.scroll.topAnchor.constraint(equalTo: top.bottomAnchor),
            files.files.scroll.leadingAnchor.constraint(equalTo: left.leadingAnchor),
            files.files.scroll.trailingAnchor.constraint(equalTo: left.trailingAnchor),
            files.files.scroll.bottomAnchor.constraint(equalTo: left.bottomAnchor),
            bar.leadingAnchor.constraint(equalTo: left.leadingAnchor, constant: 8),
            bar.trailingAnchor.constraint(equalTo: left.trailingAnchor, constant: -8),
            bar.bottomAnchor.constraint(equalTo: left.bottomAnchor, constant: -8),
        ])
        files.files.underBar = bar
        self.noticeBox = noticeBox
    }

    var content: ScreenContent {
        .panes(list: listPane, detail: diff.view)
    }

    func render(_ shown: Shown) {
        guard let model = gd_shown_StashView(shown.window)?.pointee else { return }
        notice.show(optional(model.has_notice, model.notice).map { text($0.text) })
        noticeBox?.isHidden = notice.isHidden
        files.render(model.has_files != 0 ? list(model.files, model.files_len) : list(nil, 0),
                     canSelect: shown.can(GD_ACTION_stashFile_select))
        diff.render(model.diff, of: shown)
        restore.enable(shown)
        discard.enable(shown)
    }
}
