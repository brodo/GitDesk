// The window Keyboard Shortcuts: the items of the menu bar that have a key, under the title of their
// menu, read from the menu bar as it is made (`MainMenu.shortcuts`), so the list says what the menus
// do. The core words the window's title; the keys are the shell's
// (docs/ux/macos-conventions.md, "The list of keyboard shortcuts").

import AppKit
import CGitDesk

/// `KeyboardShortcutsDialog`, the view of the window Keyboard Shortcuts: one list that scrolls, a
/// group per menu with the title of each item and its key on the right. Nothing in it is selected;
/// the window's close button, ⌘W and Escape close it.
final class KeyboardShortcutsSheet: NSObject, Sheet, NSTableViewDataSource, NSTableViewDelegate {
    static let width: CGFloat = 360
    static let height: CGFloat = 480
    let window = SheetWindow(width: KeyboardShortcutsSheet.width)
    private let table = ShortcutsTable()
    private let notice = NoticeBar(identifier: "dialog.notice")

    /// A row of the list: the title of a menu, or an item of it.
    private enum Row {
        case menu(String)
        case item(MainMenu.Shortcut)
    }

    private let rows: [Row]

    init(core: Core) {
        rows = MainMenu.shortcuts.flatMap { group in [Row.menu(group.menu)] + group.items.map { Row.item($0) } }
        super.init()
        let only = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("shortcut"))
        table.addTableColumn(only)
        table.headerView = nil
        table.style = .inset
        table.selectionHighlightStyle = .none
        table.allowsEmptySelection = true
        table.focusRingType = .none
        table.rowHeight = 24
        table.backgroundColor = .clear
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityIdentifier("shortcuts.list")
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.width(KeyboardShortcutsSheet.width)
        scroll.height(KeyboardShortcutsSheet.height)
        notice.setContentHuggingPriority(.required, for: .vertical)
        let stack = column([notice, scroll], spacing: 0)
        stack.alignment = .width
        let content = NSView()
        stack.pin(to: content)
        window.contentView = content
        window.cancelled = { core.send(gd_send_dialog_cancel) }
    }

    func render(_ shown: Shown) {
        guard let model = gd_model_KeyboardShortcutsDialog(shown.top)?.pointee else { return }
        notice.show(optional(model.has_notice, model.notice).map { text($0.text) })
        guard let content = window.contentView else { return }
        // The window it is drawn in, once its shell holds it, is titled by the model.
        content.window?.title = text(model.title)
        content.layoutSubtreeIfNeeded()
        window.setContentSize(content.fittingSize)
    }

    func numberOfRows(in _: NSTableView) -> Int {
        rows.count
    }

    func tableView(_: NSTableView, isGroupRow row: Int) -> Bool {
        if case .menu = rows[row] { return true }
        return false
    }

    func tableView(_: NSTableView, shouldSelectRow _: Int) -> Bool {
        false
    }

    func tableView(_: NSTableView, viewFor _: NSTableColumn?, row: Int) -> NSView? {
        switch rows[row] {
        case .menu(let title):
            let name = label(title, size: NSFont.smallSystemFontSize, bold: true)
            name.textColor = .secondaryLabelColor
            name.setAccessibilityIdentifier("shortcuts.menu:\(title)")
            return cell([name])
        case .item(let shortcut):
            let title = label(shortcut.title)
            title.lineBreakMode = .byTruncatingTail
            title.maximumNumberOfLines = 1
            title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            let keys = label(shortcut.keys)
            keys.textColor = .secondaryLabelColor
            keys.alignment = .right
            keys.setContentHuggingPriority(.required, for: .horizontal)
            keys.setContentCompressionResistancePriority(.required, for: .horizontal)
            if let id = shortcut.id {
                title.setAccessibilityIdentifier("shortcuts.title:\(id)")
                keys.setAccessibilityIdentifier("shortcuts.keys:\(id)")
            }
            return cell([title, NSView(), keys])
        }
    }

    /// A row's view: its labels in a row, centered on the row's height.
    private func cell(_ views: [NSView]) -> NSView {
        let line = row(views, spacing: 8)
        line.alignment = .centerY
        let cell = NSView()
        line.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(line)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            line.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            line.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }
}

/// The list of the shortcuts: Escape, which it has no use for, goes to its window, which closes.
private final class ShortcutsTable: NSTableView {
    override func cancelOperation(_ sender: Any?) {
        window?.cancelOperation(sender)
    }
}
