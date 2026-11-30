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
    /// The width of every pane.
    static let width: CGFloat = 480
    /// The space between the edge of the window and the pane.
    private static let inset: CGFloat = 20
    /// The symbol of each pane's button.
    private static let symbols: [gd_SettingsPane: String] = [
        GD_SettingsPane_integrations: "puzzlepiece.extension",
        GD_SettingsPane_git: "arrow.triangle.branch",
        GD_SettingsPane_prompts: "exclamationmark.bubble",
    ]
    /// The identifier of each pane's button, which a UI script names it by.
    private static let identifiers: [gd_SettingsPane: NSToolbarItem.Identifier] = [
        GD_SettingsPane_integrations: NSToolbarItem.Identifier("settings.pane.integrations"),
        GD_SettingsPane_git: NSToolbarItem.Identifier("settings.pane.git"),
        GD_SettingsPane_prompts: NSToolbarItem.Identifier("settings.pane.prompts"),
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

    init(core: Core) {
        self.core = core
        panes = FormFields.settings(core: core)
        super.init()
        let inner = SettingsPanel.width - 2 * SettingsPanel.inset
        for (pane, rows) in panes {
            let stack = column(rows.map(\.view), spacing: 16)
            for row in rows { row.view.widthAnchor.constraint(equalToConstant: inner).isActive = true }
            columns[pane] = stack
        }
        notice.text.preferredMaxLayoutWidth = inner - 41
        let stack = column([content, notice], spacing: 16, insets: SettingsPanel.inset)
        for part in stack.arrangedSubviews { part.widthAnchor.constraint(equalToConstant: inner).isActive = true }
        stack.pin(to: root)
        root.width(SettingsPanel.width)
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
