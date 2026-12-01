// What the history and the stash share: the list of the files of a commit or of the stash, of
// which the model says the one selected.

import AppKit
import CGitDesk

/// The files of a commit or of the stash, `CommittedFile`. A click on a row sends `select` with
/// its path; a right click sends `contextMenu`, where set.
@MainActor
final class CommittedFileList: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let files: FileTable
    /// The event drawn, which holds its files.
    private var shown: Shown?
    /// The files of the event drawn.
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

    /// Shows `given`, which `shown` holds; a click selects one where `canSelect`.
    func render(_ given: UnsafeBufferPointer<gd_CommittedFile>, of shown: Shown, canSelect: Bool) {
        self.shown = shown
        shownFiles = given
        self.canSelect = canSelect
        applying = true
        files.table.reloadData()
        applying = false
        selectFromModel()
    }

    /// Selects the row of the file the model says is selected, or none.
    private func selectFromModel() {
        applying = true
        if let selected = shownFiles.firstIndex(where: { $0.selected != 0 }) {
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
        guard !applying else { return }
        let row = files.table.selectedRow
        if canSelect, row >= 0, row < shownFiles.count {
            select(text(shownFiles[row].path))
        } else {
            // A click on no file sends nothing: what the model selects stays selected.
            selectFromModel()
        }
    }
}

/// A row of the files of a commit or of the stash: its folder and its name, and the mark of its
/// kind.
final class CommittedFileCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("committedFile")
    private let kind = NSImageView()
    private let path = FileName()

    init() {
        super.init(frame: .zero)
        identifier = CommittedFileCell.id
        kind.setContentHuggingPriority(.required, for: .horizontal)
        let stack = row([path, kind], spacing: 6)
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 6)
        stack.pin(to: self)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    func show(_ file: gd_CommittedFile, prefix: String) {
        path.show(folder: optional(file.has_folder, file.folder), name: text(file.name), path: text(file.path),
                  prefix: prefix)
        KindMark.show(file.kind, in: kind)
        kind.setAccessibilityIdentifier("\(prefix).kind:\(text(file.path))")
    }
}

/// The mark of a kind of change: a square with a plus, a dot or a minus, in the colour of the kind,
/// a triangle with an exclamation mark for a conflicted file and a square with a checkmark for a
/// resolved one, as GitHub Desktop's `iconForStatus` marks them with an alert and a check, with
/// the kind's words as its help and its accessibility label, so that neither colour nor symbol
/// says it alone. Each symbol is made once.
@MainActor
enum KindMark {
    private static let new = symbol("plus.square.fill")
    private static let deleted = symbol("minus.square.fill")
    private static let changed = symbol("dot.square.fill")
    private static let conflicted = symbol("exclamationmark.triangle.fill")
    private static let resolved = symbol("checkmark.square.fill")

    private static func symbol(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .regular))
    }

    static func show(_ kind: gd_ChangeKind, in view: NSImageView) {
        let (image, color): (NSImage?, NSColor) = switch kind {
        case GD_ChangeKind_new: (new, .systemGreen)
        case GD_ChangeKind_deleted: (deleted, .systemRed)
        case GD_ChangeKind_conflicted: (conflicted, .systemOrange)
        case GD_ChangeKind_resolved: (resolved, .systemGreen)
        default: (changed, .systemOrange)
        }
        if view.image !== image { view.image = image }
        view.contentTintColor = color
        let words = text(gd_ChangeKind_text(kind))
        view.toolTip = words
        view.setAccessibilityLabel(words)
    }
}
