// What the history and the stash share: the list of the files of a commit or of the stash, of
// which the model says the one selected, and the pane of a diff with the placeholder that says
// why there is none.

import AppKit
import CGitDesk

/// The files of a commit or of the stash, `CommittedFile`. A click on a row sends `select` with
/// its path; a right click sends `contextMenu`, where set.
final class CommittedFileList: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let files: FileTable
    /// The files of the event drawn, which it holds.
    private var shownFiles: UnsafeBufferPointer<gd_CommittedFile> = list(nil, 0)
    private var canSelect = false
    private var select: (String) -> Void
    var contextMenu: ((String) -> Void)?
    /// The prefix of the identifier of a row's path.
    private let prefix: String
    /// The selection is being set from an event, not by the user.
    private var applying = false

    init(identifier: String, prefix: String, select: @escaping (String) -> Void) {
        files = FileTable(identifier: identifier)
        self.prefix = prefix
        self.select = select
        super.init()
        files.table.dataSource = self
        files.table.delegate = self
        files.contextMenu = { [weak self] row in
            guard let self, let contextMenu, row >= 0, row < shownFiles.count else { return }
            contextMenu(text(shownFiles[row].path))
        }
    }

    /// Shows `given`, which an event holds; a click selects one where `canSelect`.
    func render(_ given: UnsafeBufferPointer<gd_CommittedFile>, canSelect: Bool) {
        shownFiles = given
        self.canSelect = canSelect
        applying = true
        files.table.reloadData()
        if let selected = given.firstIndex(where: { $0.selected != 0 }) {
            files.table.selectRowIndexes([selected], byExtendingSelection: false)
        } else {
            files.table.deselectAll(nil)
        }
        applying = false
    }

    func numberOfRows(in _: NSTableView) -> Int {
        shownFiles.count
    }

    func tableView(_: NSTableView, viewFor _: NSTableColumn?, row: Int) -> NSView? {
        guard row < shownFiles.count else { return nil }
        let cell = files.table.makeView(withIdentifier: CommittedFileCell.id, owner: nil) as? CommittedFileCell
            ?? CommittedFileCell()
        cell.show(shownFiles[row], prefix: prefix)
        return cell
    }

    func tableViewSelectionDidChange(_: Notification) {
        let row = files.table.selectedRow
        guard !applying, canSelect, row >= 0, row < shownFiles.count else { return }
        select(text(shownFiles[row].path))
    }
}

/// A row of the files of a commit or of the stash: its path and its kind.
final class CommittedFileCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("committedFile")
    private let kind = label(bold: true)
    private let path = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        identifier = CommittedFileCell.id
        path.lineBreakMode = .byTruncatingHead
        path.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        kind.setContentHuggingPriority(.required, for: .horizontal)
        let stack = row([path, kind], spacing: 4)
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
        stack.pin(to: self)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    func show(_ file: gd_CommittedFile, prefix: String) {
        let name = text(file.path)
        path.stringValue = name
        path.setAccessibilityIdentifier("\(prefix):\(name)")
        (kind.stringValue, kind.textColor) = FileCell.mark(of: file.kind)
    }
}

/// A diff area, `DiffArea`: the rows of a diff, its case `lines`, or a placeholder that says why
/// there are none.
final class DiffPane {
    let view = NSView()
    private let diff = DiffList()
    private let placeholder = label(size: 15)

    init(core: Core) {
        diff.core = core
        diff.scroll.pin(to: view)
        placeholder.textColor = .secondaryLabelColor
        placeholder.alignment = .center
        placeholder.setAccessibilityIdentifier("diff.placeholder")
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(placeholder)
        NSLayoutConstraint.activate([
            placeholder.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            placeholder.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            placeholder.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -40),
        ])
    }

    /// Shows `area`, which `shown` holds.
    func render(_ area: gd_DiffArea, of shown: Shown) {
        let lines = area.lines?.pointee
        diff.render(lines, of: shown, canExpand: shown.can(GD_ACTION_diff_expand))
        diff.scroll.isHidden = lines == nil
        placeholder.stringValue = text(gd_DiffArea_text(area.tag))
        placeholder.isHidden = lines != nil
    }
}
