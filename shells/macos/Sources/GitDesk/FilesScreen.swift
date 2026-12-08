// `FilesView`: the files of the last commit, or of one a commit's menu named under a bar that names
// it, as a tree, its folders first, and beside it the file selected, each line under its number and
// coloured by its language, beside the commit that last changed it; or the core's sentence of why no
// lines show. A click on a file sends `files.file.select`, a right click `files.file.contextMenu`, a
// click in the gutter of a line `files.blame.select` with its commit, and the bar's button
// `files.end`. Everything shown is of the last event.

import AppKit
import CGitDesk
import UniformTypeIdentifiers

@MainActor
final class FilesScreen: NSObject, Screen, NSOutlineViewDataSource, NSOutlineViewDelegate,
    NSTableViewDataSource, NSTableViewDelegate
{
    /// The lines are read from the core this many at a time.
    private static let chunk = 2000
    private let listPane = NSView()
    private let detailPane = NSView()
    private let core: Core
    private var shown: Shown?
    private let scroll = NSScrollView()
    private let outline = MenuOutline()
    private let count: NSTextField = {
        let count = headerLabel("files.count")
        count.setContentCompressionResistancePriority(.required, for: .horizontal)
        return count
    }()
    private let notice = NoticeBox(identifier: "files.notice")
    /// What commit the files are of, with the button that shows HEAD's again, which shows while the
    /// tree is of a commit a commit's menu named.
    private let atLabel = headerLabel("files.atCommit")
    private let atEnd: ActionButton
    private let atBar: NSView
    /// The file's folder and name over its lines.
    private let folder = headerLabel("files.folder")
    private let name = headerLabel("files.name")
    private let blameNote = headerLabel("files.blameNote")
    private let fileHeader: NSView
    private let linesScroll = NSScrollView()
    private let lines = NSTableView()
    private let placeholder = label()
    private let placeholderView = NSView()
    /// The rows of the tree, as the model lists them, a folder before what it holds.
    private var rows: [TreeRow] = []
    /// The rows each folder holds, by its index in `rows`, and those at the top under nil.
    private var held: [Int?: [Int]] = [:]
    /// A row's item, one object per path, kept between events as an outline view needs.
    private var nodes: [String: Node] = [:]
    /// What the rows drawn were made of: an event that says the same is not read again.
    private var rowsShown: UInt64?
    /// The repository whose files are drawn, which keeps the folders open across launches.
    private var repository: String?
    /// The folders that are open, by their paths.
    private var expanded: Set<String> = []
    /// The row of the file selected as last drawn: its folders open where it is newly selected.
    private var marked: String?
    /// The lines of the file shown, and what they were made of.
    private var fileLines: [FileLine] = []
    private var linesShown: UInt64?
    /// The selection or the folders open are being set from an event, not by the user.
    private var applying = false

    /// A row of the tree: a folder or a file of the commit.
    private struct TreeRow: Equatable {
        let path: String
        let name: String
        let parent: Int?
        let folder: Bool
        let kind: gd_TreeEntryKind

        init(_ row: gd_FileTreeRow) {
            path = text(row.path)
            name = text(row.name)
            parent = optional(row.has_parent, row.parent).map(Int.init)
            folder = row.folder != 0
            kind = row.kind
        }
    }

    /// A line of the file shown: its text with its colours, and its gutter.
    struct FileLine {
        let number: Int
        let text: NSAttributedString
        let blame: Blame?
    }

    /// The gutter of a line: the commit that last changed it.
    struct Blame {
        let sha: String
        let said: String
        let starts: Bool
        let help: String
    }

    private final class Node {
        let path: String
        init(_ path: String) {
            self.path = path
        }
    }

    init(core: Core) {
        self.core = core
        fileHeader = paneHeader([folder, name, NSView(), blameNote], spacing: 4)
        atEnd = ActionButton(GD_TEXT_show_current_files, identifier: "files.end", stands: GD_ACTION_files_end) {
            core.send(gd_send_files_end)
        }
        atEnd.controlSize = .small
        atEnd.setContentHuggingPriority(.required, for: .horizontal)
        atEnd.setContentCompressionResistancePriority(.required, for: .horizontal)
        atLabel.textColor = .labelColor
        atLabel.lineBreakMode = .byTruncatingTail
        atLabel.setContentHuggingPriority(.init(1), for: .horizontal)
        atBar = paneHeader([symbol("clock"), atLabel, atEnd])
        atBar.isHidden = true
        super.init()
        setUpList(outline, in: scroll, column: "file")
        outline.outlineTableColumn = outline.tableColumns.first
        outline.tableColumns[0].resizingMask = .autoresizingMask
        outline.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        outline.autoresizesOutlineColumn = false
        outline.rowSizeStyle = .default
        outline.indentationPerLevel = 14
        outline.allowsEmptySelection = true
        outline.dataSource = self
        outline.delegate = self
        outline.setAccessibilityIdentifier("files.tree")
        outline.asked = { [weak self] row in self?.openMenu(row) }
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: 4, left: 0, bottom: 8, right: 0)

        // The list: the commit of the files where it is not HEAD, the title and the count over the
        // tree.
        let title = headerLabel("files.title")
        title.textColor = .labelColor
        title.stringValue = text(gd_Area_text(GD_Area_files))
        let stack = column([atBar, paneHeader([title, count]), scroll], spacing: 0)
        for part in stack.arrangedSubviews {
            part.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        scroll.setContentHuggingPriority(.init(1), for: .vertical)
        stack.translatesAutoresizingMaskIntoConstraints = false
        listPane.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: listPane.safeAreaLayoutGuide.topAnchor),
            stack.leadingAnchor.constraint(equalTo: listPane.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: listPane.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: listPane.bottomAnchor),
        ])

        // The detail: the file's path over its lines, each beside its gutter and its number.
        folder.lineBreakMode = .byTruncatingHead
        name.textColor = .labelColor
        name.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        blameNote.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        for (id, width) in [("blame", BlameCell.width), ("number", 44), ("text", 100)] as [(String, CGFloat)] {
            let column = NSTableColumn(identifier: .init(id))
            column.width = width
            column.resizingMask = id == "text" ? .autoresizingMask : []
            lines.addTableColumn(column)
        }
        lines.headerView = nil
        lines.style = .plain
        lines.rowHeight = FilesScreen.rowHeight
        lines.intercellSpacing = .zero
        // The text's column fills the width the others leave, and is as wide as its widest line.
        lines.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        lines.selectionHighlightStyle = .none
        lines.gridStyleMask = []
        lines.usesAutomaticRowHeights = false
        lines.dataSource = self
        lines.delegate = self
        lines.setAccessibilityIdentifier("files.lines")
        linesScroll.documentView = lines
        linesScroll.hasVerticalScroller = true
        linesScroll.hasHorizontalScroller = true
        linesScroll.autohidesScrollers = true
        linesScroll.borderType = .noBorder
        linesScroll.backgroundColor = .textBackgroundColor

        let right = column([notice.view, fileHeader, linesScroll], spacing: 0)
        for part in [notice.view, fileHeader, linesScroll] {
            part.widthAnchor.constraint(equalTo: right.widthAnchor).isActive = true
        }
        linesScroll.setContentHuggingPriority(.init(1), for: .vertical)
        let image = NSImageView()
        image.image = SidebarIcon.files.image(.default)
        image.image?.size = NSSize(width: 44, height: 44)
        image.contentTintColor = .tertiaryLabelColor
        placeholder.textColor = .secondaryLabelColor
        placeholder.alignment = .center
        placeholder.setAccessibilityIdentifier("files.placeholder")
        let middle = column([image, placeholder], spacing: 12)
        middle.alignment = .centerX
        middle.translatesAutoresizingMaskIntoConstraints = false
        placeholderView.addSubview(middle)
        for part in [right, placeholderView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            detailPane.addSubview(part)
        }
        NSLayoutConstraint.activate([
            right.topAnchor.constraint(equalTo: detailPane.safeAreaLayoutGuide.topAnchor),
            right.leadingAnchor.constraint(equalTo: detailPane.leadingAnchor),
            right.trailingAnchor.constraint(equalTo: detailPane.trailingAnchor),
            right.bottomAnchor.constraint(equalTo: detailPane.bottomAnchor),
            placeholderView.topAnchor.constraint(equalTo: notice.view.bottomAnchor),
            placeholderView.leadingAnchor.constraint(equalTo: detailPane.leadingAnchor),
            placeholderView.trailingAnchor.constraint(equalTo: detailPane.trailingAnchor),
            placeholderView.bottomAnchor.constraint(equalTo: detailPane.bottomAnchor),
            middle.centerXAnchor.constraint(equalTo: placeholderView.centerXAnchor),
            middle.centerYAnchor.constraint(equalTo: placeholderView.centerYAnchor),
            middle.widthAnchor.constraint(lessThanOrEqualTo: placeholderView.widthAnchor, constant: -40),
        ])
    }

    /// How tall a line is, as a line of a diff.
    static let rowHeight: CGFloat = DiffLines.rowHeight

    var content: ScreenContent {
        .panes(list: listPane, detail: detailPane, leastList: 220, leastDetail: 480)
    }

    func render(_ shown: Shown) {
        guard let model = gd_shown_FilesView(shown.window)?.pointee else { return }
        self.shown = shown
        notice.show(optional(model.has_notice, model.notice).map { text($0.text) })
        count.stringValue = text(model.count)
        let atCommit = optional(model.has_atCommit, model.atCommit).map { text($0) }
        atBar.isHidden = atCommit == nil
        atLabel.stringValue = atCommit ?? ""
        atEnd.enable(shown)
        let givenRepository = RepositoryModel(shown.main).flatMap {
            optional($0.sidebar.has_repository, $0.sidebar.repository)
        }
        applying = true
        if givenRepository != repository {
            repository = givenRepository
            expanded = KeptRows.read(Self.key(repository))
            marked = nil
            rows = []
            rowsShown = nil
        }
        let key: UInt64? = model.has_rows != 0 ? model.rowsKey : nil
        if key != rowsShown {
            rowsShown = key
            readRows(model.has_rows != 0 ? Int(model.rows) : 0)
        }
        select(optional(model.has_selectedRow, model.selectedRow).map(Int.init))
        applying = false
        outline.isEnabled = shown.can(GD_ACTION_files_file_select)
        showFile(model)
    }

    /// Reads the rows of the tree anew, `count` of them, and draws them.
    private func readRows(_ count: Int) {
        var read: [TreeRow] = []
        read.reserveCapacity(count)
        var offset = 0
        while offset < count {
            guard let range = core.fileTreeRows(offset: offset, limit: Self.chunk) else {
                // The view changed since the event: the next one reads them again.
                rowsShown = nil
                return
            }
            let items = list(gd_items_fileTree(range.c), range.c.pointee.items_len)
            if items.isEmpty { break }
            read.append(contentsOf: items.map(TreeRow.init))
            offset += items.count
        }
        rows = read
        held = Dictionary(grouping: rows.indices, by: { rows[$0].parent })
        outline.reloadData()
        for row in rows where row.folder && expanded.contains(row.path) {
            if let parent = row.parent, !outline.isItemExpanded(node(rows[parent].path)) { continue }
            outline.expandItem(node(row.path))
        }
    }

    /// Selects the row of the file selected, its folders opened where it is newly selected.
    private func select(_ selected: Int?) {
        guard let selected, selected < rows.count else {
            marked = nil
            outline.deselectAll(nil)
            return
        }
        let path = rows[selected].path
        if path != marked {
            var parent = rows[selected].parent
            var chain: [Int] = []
            while let index = parent {
                chain.append(index)
                parent = rows[index].parent
            }
            for index in chain.reversed() {
                expanded.insert(rows[index].path)
                outline.expandItem(node(rows[index].path))
            }
        }
        marked = path
        let row = outline.row(forItem: node(path))
        if row >= 0 {
            if !outline.isRowSelected(row) { outline.selectRowIndexes([row], byExtendingSelection: false) }
            outline.scrollRowToVisible(row)
        }
    }

    /// The detail: the lines of the file selected, or the placeholder.
    private func showFile(_ model: gd_FilesModel) {
        guard model.file.tag == GD_FileArea_lines, let file = model.file.lines?.pointee else {
            fileHeader.isHidden = true
            linesScroll.isHidden = true
            placeholderView.isHidden = false
            placeholder.stringValue = text(gd_FileArea_text(model.file.tag))
            if linesShown != nil {
                linesShown = nil
                fileLines = []
                lines.reloadData()
            }
            return
        }
        fileHeader.isHidden = false
        linesScroll.isHidden = false
        placeholderView.isHidden = true
        let folderSaid = optional(file.has_folder, file.folder)
        folder.stringValue = folderSaid.map { $0 + "/" } ?? ""
        folder.isHidden = folderSaid == nil
        name.stringValue = text(file.name)
        let note = optional(file.has_blameNote, file.blameNote)
        blameNote.stringValue = note ?? ""
        blameNote.isHidden = note == nil
        guard file.rowsKey != linesShown else { return }
        let firstShown = linesShown == nil
        linesShown = file.rowsKey
        readLines(Int(file.lines))
        if firstShown { lines.scrollRowToVisible(0) }
    }

    /// Reads the lines of the file shown anew, `count` of them, and draws them.
    private func readLines(_ count: Int) {
        var read: [FileLine] = []
        read.reserveCapacity(count)
        var widest = 0
        var offset = 0
        while offset < count {
            guard let range = core.fileLineRows(offset: offset, limit: Self.chunk) else {
                linesShown = nil
                return
            }
            let items = list(gd_items_fileLines(range.c), range.c.pointee.items_len)
            if items.isEmpty { break }
            for item in items {
                let line = FilesScreen.line(item)
                widest = max(widest, line.text.length)
                read.append(line)
            }
            offset += items.count
        }
        fileLines = read
        // The text's column is as wide as its widest line, which scrolls sideways.
        let advance = ("0" as NSString).size(withAttributes: [.font: DiffLines.font]).width
        let text = lines.tableColumns[2]
        text.minWidth = CGFloat(widest) * advance + 2 * DiffLines.pad
        text.width = max(text.minWidth, linesScroll.contentView.bounds.width - BlameCell.width - 44)
        lines.reloadData()
    }

    /// A line of the core's, its text coloured by its language.
    private static func line(_ row: gd_FileLineRow) -> FileLine {
        let bytes = row.text.map {
            UnsafeBufferPointer(start: UnsafeRawPointer($0).assumingMemoryBound(to: UInt8.self), count: strlen($0))
        } ?? UnsafeBufferPointer(start: nil, count: 0)
        let string = String(decoding: bytes, as: UTF8.self)
        let attributed = NSMutableAttributedString(string: string, attributes: [
            .font: DiffLines.font, .foregroundColor: NSColor.labelColor,
        ])
        for part in list(row.syntax, row.syntax_len) {
            let start = Int(part.span.start)
            let end = Int(part.span.end)
            guard start < end, end <= bytes.count else { continue }
            let from = String(decoding: UnsafeBufferPointer(rebasing: bytes[0 ..< start]), as: UTF8.self).utf16.count
            let to = String(decoding: UnsafeBufferPointer(rebasing: bytes[0 ..< end]), as: UTF8.self).utf16.count
            attributed.addAttribute(.foregroundColor, value: DiffSyntax.color(part.scope),
                                    range: NSRange(location: from, length: to - from))
        }
        let blame = optional(row.has_blame, row.blame).map {
            Blame(sha: text($0.sha), said: optional($0.has_text, $0.text) ?? "", starts: $0.starts != 0,
                  help: text($0.help))
        }
        return FileLine(number: Int(row.line), text: attributed, blame: blame)
    }

    private func node(_ path: String) -> Node {
        if let node = nodes[path] { return node }
        let node = Node(path)
        nodes[path] = node
        return node
    }

    private func entry(of item: Any?) -> TreeRow? {
        guard let node = item as? Node, let index = index(of: node) else { return nil }
        return rows[index]
    }

    private func index(of node: Node) -> Int? {
        rows.firstIndex { $0.path == node.path }
    }

    /// Where the user defaults keep the folders open of the repository `repository`; none while a
    /// UI script drives the app, whose sessions start with every folder closed.
    private static func key(_ repository: String?) -> String? {
        guard let repository, !UIScript.drives else { return nil }
        return "files.folders." + repository
    }

    private func openMenu(_ row: Int) {
        guard let shown, shown.can(GD_ACTION_files_file_contextMenu),
              let entry = entry(of: outline.item(atRow: row)), !entry.folder else { return }
        core.send(entry.path, gd_send_files_file_contextMenu)
    }

    // ---- the tree ----

    func outlineView(_: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        under(item).count
    }

    func outlineView(_: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        node(rows[under(item)[index]].path)
    }

    /// The rows under `item`, by their indexes in `rows`, and those at the top under nil.
    private func under(_ item: Any?) -> [Int] {
        guard let item else { return held[nil] ?? [] }
        guard let node = item as? Node, let index = index(of: node) else { return [] }
        return held[index] ?? []
    }

    func outlineView(_: NSOutlineView, isItemExpandable item: Any) -> Bool {
        entry(of: item)?.folder == true
    }

    func outlineView(_ outline: NSOutlineView, viewFor _: NSTableColumn?, item: Any) -> NSView? {
        guard let entry = entry(of: item) else { return nil }
        let cell = outline.makeView(withIdentifier: TreeCell.id, owner: nil) as? TreeCell ?? TreeCell()
        cell.show(entry.name, path: entry.path, folder: entry.folder, kind: entry.kind)
        return cell
    }

    func outlineView(_: NSOutlineView, typeSelectStringFor _: NSTableColumn?, item: Any) -> String? {
        entry(of: item)?.name
    }

    func outlineViewSelectionDidChange(_: Notification) {
        guard !applying else { return }
        if let picked = entry(of: outline.item(atRow: outline.selectedRow)), !picked.folder,
           picked.path != marked, shown?.can(GD_ACTION_files_file_select) == true {
            core.send(picked.path, gd_send_files_file_select)
        } else if let picked = entry(of: outline.item(atRow: outline.selectedRow)), picked.folder {
            // A folder's row opens and closes it; the file selected stays the core's.
            applying = true
            let item = node(picked.path)
            if outline.isItemExpanded(item) { outline.collapseItem(item) } else { outline.expandItem(item) }
            restoreSelection()
            applying = false
            keep()
        } else {
            applying = true
            restoreSelection()
            applying = false
        }
    }

    /// Selects the row of the file the core selected, or none.
    private func restoreSelection() {
        let row = marked.map { outline.row(forItem: node($0)) } ?? -1
        if row >= 0 { outline.selectRowIndexes([row], byExtendingSelection: false) } else { outline.deselectAll(nil) }
    }

    func outlineViewItemDidExpand(_ notification: Notification) {
        guard let node = notification.userInfo?["NSObject"] as? Node else { return }
        expanded.insert(node.path)
        if !applying { keep() }
    }

    func outlineViewItemDidCollapse(_ notification: Notification) {
        guard let node = notification.userInfo?["NSObject"] as? Node else { return }
        expanded.remove(node.path)
        if !applying { keep() }
    }

    private func keep() {
        KeptRows.write(expanded, Self.key(repository))
    }

    // ---- the lines ----

    func numberOfRows(in table: NSTableView) -> Int {
        table === lines ? fileLines.count : 0
    }

    func tableView(_ table: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        guard table === lines, row < fileLines.count, let column else { return nil }
        let line = fileLines[row]
        switch column.identifier.rawValue {
        case "blame":
            let cell = table.makeView(withIdentifier: BlameCell.id, owner: nil) as? BlameCell ?? BlameCell()
            cell.show(line.blame, line: line.number) { [weak self] sha in self?.showCommit(sha) }
            return cell
        case "number":
            let cell = table.makeView(withIdentifier: NumberCell.id, owner: nil) as? NumberCell ?? NumberCell()
            cell.show(line.number)
            return cell
        default:
            let cell = table.makeView(withIdentifier: LineCell.id, owner: nil) as? LineCell ?? LineCell()
            cell.show(line.text, line: line.number)
            return cell
        }
    }

    private func showCommit(_ sha: String) {
        guard let shown, shown.can(GD_ACTION_files_blame_select) else { return }
        core.send(sha, gd_send_files_blame_select)
    }
}

/// An outline that hands a right click to `asked`, with the row under it, for its menu.
final class MenuOutline: NSOutlineView {
    var asked: (Int) -> Void = { _ in }

    override func menu(for event: NSEvent) -> NSMenu? {
        asked(row(at: convert(event.locationInWindow, from: nil)))
        return nil
    }
}

/// A row of the tree of files: the Finder's icon of its kind, and its name.
final class TreeCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("treeFile")

    init() {
        super.init(frame: .zero)
        identifier = TreeCell.id
        let image = NSImageView()
        image.imageScaling = .scaleProportionallyDown
        image.width(16)
        image.height(16)
        let title = NSTextField(labelWithString: "")
        title.lineBreakMode = .byTruncatingMiddle
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        imageView = image
        textField = title
        let stack = row([image, title], spacing: 6)
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 2, bottom: 0, right: 4)
        stack.pin(to: self)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    func show(_ name: String, path: String, folder: Bool, kind: gd_TreeEntryKind) {
        textField?.stringValue = name
        textField?.setAccessibilityIdentifier("treeFile:\(path)")
        imageView?.image = TreeCell.icon(name, folder: folder, kind: kind)
    }

    /// The icon of a file's type, as the Finder shows it; a folder's, a link's and a submodule's.
    private static func icon(_ name: String, folder: Bool, kind: gd_TreeEntryKind) -> NSImage {
        if folder || kind == GD_TreeEntryKind_submodule { return NSWorkspace.shared.icon(for: .folder) }
        if kind == GD_TreeEntryKind_link { return NSWorkspace.shared.icon(for: .symbolicLink) }
        let type = UTType(filenameExtension: (name as NSString).pathExtension) ?? .data
        let executable = kind == GD_TreeEntryKind_executable && type == .data
        return NSWorkspace.shared.icon(for: executable ? .unixExecutable : type)
    }
}

/// The gutter of a line: who last changed it and when on the first line of a run of one commit,
/// its short sha and summary on the second, a rule over the first; a click shows the commit.
final class BlameCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("blame")
    static let width: CGFloat = 240
    private let button = NSButton(title: "", target: nil, action: nil)
    private let rule = separator(vertical: false)
    private var sha: String?
    private var picked: (String) -> Void = { _ in }

    init() {
        super.init(frame: .zero)
        identifier = BlameCell.id
        wantsLayer = true
        button.isBordered = false
        button.alignment = .left
        button.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        button.contentTintColor = .secondaryLabelColor
        button.lineBreakMode = .byTruncatingTail
        button.target = self
        button.action = #selector(clicked)
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for part in [button, rule] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            button.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            button.topAnchor.constraint(equalTo: topAnchor),
            button.bottomAnchor.constraint(equalTo: bottomAnchor),
            rule.leadingAnchor.constraint(equalTo: leadingAnchor),
            rule.trailingAnchor.constraint(equalTo: trailingAnchor),
            rule.topAnchor.constraint(equalTo: topAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.underPageBackgroundColor.withAlphaComponent(0.5).cgColor
    }

    func show(_ blame: FilesScreen.Blame?, line: Int, picked: @escaping (String) -> Void) {
        self.picked = picked
        sha = blame?.sha
        button.attributedTitle = NSAttributedString(string: blame?.said ?? "", attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.secondaryLabelColor,
        ])
        button.toolTip = blame?.help
        button.isEnabled = blame != nil
        button.setAccessibilityIdentifier("blame:\(line)")
        button.setAccessibilityLabel(blame?.help)
        rule.isHidden = !(blame?.starts ?? false) || line == 1
    }

    @objc private func clicked() {
        if let sha { picked(sha) }
    }
}

/// The number of a line, in secondary text with digits of one width, at the trailing edge.
final class NumberCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("lineNumber")
    private let number = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        identifier = NumberCell.id
        number.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        number.textColor = .tertiaryLabelColor
        number.alignment = .right
        number.translatesAutoresizingMaskIntoConstraints = false
        addSubview(number)
        NSLayoutConstraint.activate([
            number.leadingAnchor.constraint(equalTo: leadingAnchor),
            number.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            number.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    func show(_ line: Int) {
        number.stringValue = String(line)
    }
}

/// The text of a line, in the diff's font and its language's colours; its words can be selected.
final class LineCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("lineText")
    private let line = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        identifier = LineCell.id
        line.isSelectable = true
        line.lineBreakMode = .byClipping
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: leadingAnchor, constant: DiffLines.pad),
            line.trailingAnchor.constraint(equalTo: trailingAnchor),
            line.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    func show(_ text: NSAttributedString, line number: Int) {
        line.attributedStringValue = text
        line.setAccessibilityIdentifier("line:\(number)")
    }
}
