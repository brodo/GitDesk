// The view of the settings' window, `AppSettingsDialog`, as a settings window of macOS is drawn: a
// toolbar of the system's style of settings with a button per pane of the model, which can't be
// customized or hidden and marks the pane shown; the window titled by that pane and as large as
// it; and the pane, a column of its fields with the notice of a change that failed to save at its
// foot, in the red bar of a main view's notice (`NoticeBar`). Nothing saves or cancels: each
// control applies its field (`FormFields.settings`), and the window's close button, ⌘W and Escape
// close the window
// (docs/ux/macos-conventions.md, "Settings";
// docs/adr/0260-the-settings-apply-a-change-at-once-in-a-pane-per-region.md).

import AppKit
import CGitDesk

@MainActor
final class SettingsPanel: NSObject, Sheet, NSToolbarDelegate {
    /// The width of a pane: Templates, whose list stands beside its fields, is wider than the
    /// columns of the others.
    static let width: CGFloat = 480
    private static func width(of pane: gd_SettingsPane) -> CGFloat {
        pane == GD_SettingsPane_templates ? 640 : width
    }
    /// The space between the edge of the window and the pane.
    private static let inset: CGFloat = 20
    /// The symbol of each pane's button.
    private static let symbols: [gd_SettingsPane: String] = [
        GD_SettingsPane_integrations: "puzzlepiece.extension",
        GD_SettingsPane_git: "arrow.triangle.branch",
        GD_SettingsPane_appearance: "circle.lefthalf.filled",
        GD_SettingsPane_prompts: "exclamationmark.bubble",
        GD_SettingsPane_templates: "doc.text",
    ]
    /// The identifier of each pane's button, which a UI script names it by.
    private static let identifiers: [gd_SettingsPane: NSToolbarItem.Identifier] = [
        GD_SettingsPane_integrations: NSToolbarItem.Identifier("settings.pane.integrations"),
        GD_SettingsPane_git: NSToolbarItem.Identifier("settings.pane.git"),
        GD_SettingsPane_appearance: NSToolbarItem.Identifier("settings.pane.appearance"),
        GD_SettingsPane_prompts: NSToolbarItem.Identifier("settings.pane.prompts"),
        GD_SettingsPane_templates: NSToolbarItem.Identifier("settings.pane.templates"),
    ]

    let window = SheetWindow(width: SettingsPanel.width)
    private let core: Core
    private let panes: [gd_SettingsPane: [FormFields.Row]]
    /// The column of each pane's fields.
    private var columns: [gd_SettingsPane: NSStackView] = [:]
    private let content = NSView()
    /// What the window shows: the pane and the notice.
    private let root = NSView()
    /// The notice of a change that failed to save, as a main view shows its notice.
    private let notice = NoticeBar(identifier: "settings.notice")
    private let toolbar = NSToolbar(identifier: "settings")
    /// The panes in the order the model lists them, each a button of the toolbar.
    private var order: [gd_SettingsPane] = []
    private var shownPane: gd_SettingsPane?
    /// The window the view is drawn in, whose title, toolbar and size are the pane's.
    private weak var host: NSWindow?
    /// The width of what the window shows, the pane's.
    private var rootWidth: NSLayoutConstraint!

    init(core: Core) {
        self.core = core
        panes = FormFields.settings(core: core)
        super.init()
        for (pane, rows) in panes {
            let stack = column(rows.map(\.view), spacing: 16)
            let inner = SettingsPanel.width(of: pane) - 2 * SettingsPanel.inset
            for row in rows { row.view.widthAnchor.constraint(equalToConstant: inner).isActive = true }
            columns[pane] = stack
        }
        notice.text.preferredMaxLayoutWidth = SettingsPanel.width - 2 * SettingsPanel.inset - 41
        let stack = column([content, notice], spacing: 16, insets: SettingsPanel.inset)
        stack.pin(to: root)
        for part in stack.arrangedSubviews {
            part.widthAnchor.constraint(equalTo: root.widthAnchor, constant: -2 * SettingsPanel.inset).isActive = true
        }
        rootWidth = root.widthAnchor.constraint(equalToConstant: SettingsPanel.width)
        rootWidth.isActive = true
        // Escape closes the window, as its close button does.
        window.cancelled = { core.send(gd_send_window_close) }
        toolbar.delegate = self
        toolbar.allowsUserCustomization = false
        toolbar.displayMode = .iconAndLabel
    }

    /// The window the view is drawn in takes the toolbar of the panes, in the system's style of a
    /// settings window.
    func attach(to window: NSWindow) {
        host = window
        window.toolbarStyle = .preference
        window.toolbar = toolbar
        window.contentView = root
    }

    func render(_ shown: Shown) {
        guard let model = gd_model_as_FormDialogModel(shown.top)?.pointee else { return }
        let listed = model.has_panes != 0 ? Array(list(model.panes, model.panes_len)) : []
        if listed != order {
            for _ in order { toolbar.removeItem(at: 0) }
            order = listed
            for (index, pane) in order.enumerated() {
                toolbar.insertItem(withItemIdentifier: SettingsPanel.identifier(of: pane), at: index)
            }
        }
        let current = shown.form.map(core.includesEdits) ?? true
        for rows in panes.values { for row in rows { row.render(shown, current: current) } }
        let said = optional(model.has_notice, model.notice)
        notice.show(said.map { text($0.text) })
        if model.has_pane != 0 { show(model.pane) }
        host?.title = text(model.title)
        fit()
    }

    /// Shows the fields of `pane` and marks its button.
    private func show(_ pane: gd_SettingsPane) {
        toolbar.selectedItemIdentifier = SettingsPanel.identifier(of: pane)
        guard pane != shownPane, let fields = columns[pane] else { return }
        content.subviews.forEach { $0.removeFromSuperview() }
        let width = SettingsPanel.width(of: pane)
        rootWidth.constant = width
        notice.text.preferredMaxLayoutWidth = width - 2 * SettingsPanel.inset - 41
        fields.pin(to: content)
        shownPane = pane
    }

    /// Makes the window as large as the pane shown, its top where it was.
    private func fit() {
        root.layoutSubtreeIfNeeded()
        let size = root.fittingSize
        guard let host, host.contentLayoutRect.size != size else { return }
        var frame = host.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin = NSPoint(x: host.frame.minX, y: host.frame.maxY - frame.height)
        host.setFrame(frame, display: true, animate: host.isVisible)
    }

    /// The identifier of the button of `pane`; a pane this shell doesn't know has its number.
    private static func identifier(of pane: gd_SettingsPane) -> NSToolbarItem.Identifier {
        let number = pane.rawValue
        return identifiers[pane] ?? NSToolbarItem.Identifier("settings.pane.\(number)")
    }

    private func pane(of identifier: NSToolbarItem.Identifier) -> gd_SettingsPane? {
        order.first { SettingsPanel.identifier(of: $0) == identifier }
    }

    // ---- the toolbar ----

    func toolbar(_: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar _: Bool) -> NSToolbarItem? {
        guard let pane = pane(of: identifier) else { return nil }
        let item = NSToolbarItem(itemIdentifier: identifier)
        let name = text(gd_SettingsPane_text(pane))
        item.label = name
        item.image = NSImage(systemSymbolName: SettingsPanel.symbols[pane] ?? "gearshape",
                             accessibilityDescription: name)
        item.target = self
        item.action = #selector(picked(_:))
        return item
    }

    func toolbarAllowedItemIdentifiers(_: NSToolbar) -> [NSToolbarItem.Identifier] {
        order.map(SettingsPanel.identifier(of:))
    }

    func toolbarDefaultItemIdentifiers(_: NSToolbar) -> [NSToolbarItem.Identifier] {
        order.map(SettingsPanel.identifier(of:))
    }

    func toolbarSelectableItemIdentifiers(_: NSToolbar) -> [NSToolbarItem.Identifier] {
        order.map(SettingsPanel.identifier(of:))
    }

    /// A button of the toolbar asks the core to show its pane; the next event marks it.
    @objc private func picked(_ item: NSToolbarItem) {
        guard let pane = pane(of: item.itemIdentifier) else { return }
        host?.makeFirstResponder(nil)
        core.send(gd_SettingsPanePick(pane: pane), gd_send_settings_pane_select)
    }
}

/// The list of GitDesk's commit templates of the pane Templates, as a list of macOS that people add
/// to and remove from: a table of their names in a bordered box, without a heading, as the
/// window's title names what it lists, and + and − under it, joined to its foot. A row clicked
/// selects its template, whose name and message the fields beside the list show; + adds one and −
/// removes the one selected, enabled while the event offers it. The row selected is the model's
/// (docs/ux/macos-conventions.md, "A list that people add to";
/// docs/adr/0292-gitdesk-keeps-commit-templates-of-its-own.md).
@MainActor
final class TemplateList: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    /// How tall the list is with its buttons, which the message beside it and its help end with.
    static let height: CGFloat = 320
    /// Wide enough for a name such as Conventional Commits.
    private static let width: CGFloat = 200
    let view: NSView
    private let core: Core
    private let table = NSTableView()
    private let scroll = NSScrollView()
    private let add: ActionButton
    private let remove: ActionButton
    /// The names the table shows, in their order.
    private var names: [String] = []
    /// The selection of the table is being set from an event, not by the user.
    private var applying = false

    init(core: Core) {
        self.core = core
        add = ActionButton("", identifier: "settings.template.add", stands: GD_ACTION_settings_template_add) {
            core.send(gd_send_settings_template_add)
        }
        remove = ActionButton("", identifier: "settings.template.remove",
                              stands: GD_ACTION_settings_template_remove) {
            core.send(gd_send_settings_template_remove)
        }
        let buttons = row([add, remove, NSView()], spacing: 0)
        view = column([scroll, buttons], spacing: 0)
        super.init()
        let nameColumn = NSTableColumn(identifier: .init("name"))
        nameColumn.resizingMask = .autoresizingMask
        table.addTableColumn(nameColumn)
        table.headerView = nil
        table.style = .plain
        table.rowSizeStyle = .default
        table.allowsEmptySelection = true
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityIdentifier("settings.templates")
        table.setAccessibilityLabel(text(gd_SettingsPane_text(GD_SettingsPane_templates)))
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        for (button, image, words) in [(add, NSImage.addTemplateName, GD_TEXT_add_template),
                                       (remove, NSImage.removeTemplateName, GD_TEXT_remove_template)] {
            button.bezelStyle = .smallSquare
            button.image = NSImage(named: image)
            button.imagePosition = .imageOnly
            button.setAccessibilityLabel(words)
            button.help = words
            button.width(24)
            button.height(22)
        }
        scroll.height(TemplateList.height - 22)
        for part in view.subviews { part.widthAnchor.constraint(equalToConstant: TemplateList.width).isActive = true }
        view.width(TemplateList.width)
    }

    func render(_ shown: Shown) {
        guard let model = gd_model_as_FormDialogModel(shown.top)?.pointee else { return }
        let listed = model.has_templates != 0 ? list(model.templates, model.templates_len).map { text($0) } : []
        applying = true
        if listed != names {
            names = listed
            table.reloadData()
        }
        if let selected = optional(model.has_selectedTemplate, model.selectedTemplate).map(Int.init) {
            if table.selectedRow != selected { table.selectRowIndexes([selected], byExtendingSelection: false) }
            table.scrollRowToVisible(selected)
        } else if table.selectedRow >= 0 {
            table.deselectAll(nil)
        }
        applying = false
        add.enable(shown)
        remove.enable(shown)
    }

    func numberOfRows(in _: NSTableView) -> Int {
        names.count
    }

    func tableView(_ table: NSTableView, viewFor _: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("template")
        let cell = table.makeView(withIdentifier: id, owner: nil) as? NSTableCellView ?? {
            let made = NSTableCellView()
            made.identifier = id
            let name = NSTextField(labelWithString: "")
            name.lineBreakMode = .byTruncatingMiddle
            name.translatesAutoresizingMaskIntoConstraints = false
            made.addSubview(name)
            made.textField = name
            NSLayoutConstraint.activate([
                name.leadingAnchor.constraint(equalTo: made.leadingAnchor, constant: 4),
                name.trailingAnchor.constraint(equalTo: made.trailingAnchor, constant: -4),
                name.centerYAnchor.constraint(equalTo: made.centerYAnchor),
            ])
            return made
        }()
        cell.textField?.stringValue = names[row]
        cell.setAccessibilityIdentifier("settings.template:\(row)")
        return cell
    }

    /// A row the person selects selects its template in the core; the next event shows its fields.
    func tableViewSelectionDidChange(_: Notification) {
        guard !applying, table.selectedRow >= 0 else { return }
        core.send(gd_TemplateChoice(place: UInt32(table.selectedRow)), gd_send_settings_template_select)
    }
}
