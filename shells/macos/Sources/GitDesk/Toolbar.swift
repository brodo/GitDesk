// The window's unified toolbar, whose controls take the glass of the platform: the tabs of the
// main views, the current branch, which opens the list of branches, the remote's button, and
// the diff settings. A control is enabled while the event offers its action. And the popover of
// the diff settings, which the toolbar's control anchors.

import AppKit
import CGitDesk

final class Toolbar: NSObject, NSToolbarDelegate {
    let toolbar = NSToolbar(identifier: "GitDesk")
    private let tabs: ViewTabs
    private let branch: ActionButton
    private let remote: ActionButton
    private let diffSettings: ActionButton

    private static let tabsItem = NSToolbarItem.Identifier("tabs")
    private static let branchItem = NSToolbarItem.Identifier("branch")
    private static let remoteItem = NSToolbarItem.Identifier("remote")
    private static let diffSettingsItem = NSToolbarItem.Identifier("diffSettings")

    init(core: Core) {
        tabs = ViewTabs(core: core)
        branch = ActionButton("", identifier: "toolbar.branch") { core.send(gd_send_branchList_toggle) }
        branch.stands = GD_ACTION_branchList_toggle
        branch.image = NSImage(systemSymbolName: "arrow.triangle.branch", accessibilityDescription: nil)
        branch.imagePosition = .imageLeading
        // The core has no words for the remote's button: it shows a symbol.
        remote = ActionButton("", identifier: "toolbar.remote") { core.send(gd_send_remote_primary) }
        remote.stands = GD_ACTION_remote_primary
        remote.image = NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: nil)
        remote.imagePosition = .imageOnly
        diffSettings = ActionButton("", identifier: "diff.settings") { core.send(gd_send_diffSettings_open) }
        diffSettings.stands = GD_ACTION_diffSettings_open
        diffSettings.image = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: nil)
        diffSettings.imagePosition = .imageOnly
        diffSettings.toolTip = GD_TEXT_diff_display
        super.init()
        for button in [branch, remote, diffSettings] { button.bezelStyle = .toolbar }
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
    }

    /// The control a menu or a popover of `view` opens under, if the toolbar has it.
    func anchor(for view: gd_view_id) -> NSView? {
        switch view {
        case GD_VIEW_BranchListFoldout: branch
        case GD_VIEW_DiffSettingsPopover: diffSettings
        default: nil
        }
    }

    func render(_ shown: Shown) {
        tabs.render(shown)
        for button in [branch, remote, diffSettings] { button.enable(shown) }
        // The current branch, as a main view's model names it; the toolbar keeps the one under
        // a dialog, a menu or a popover.
        guard shown.kind == GD_KIND_MAIN else { return }
        let name: String? = if let model = gd_shown_ChangesView(shown.event.c)?.pointee {
            optional(model.has_branch, model.branch)
        } else if let model = gd_shown_StashView(shown.event.c)?.pointee {
            optional(model.has_branch, model.branch)
        } else {
            nil
        }
        branch.title = name ?? ""
        branch.imagePosition = name == nil ? .imageOnly : .imageLeading
    }

    func toolbarDefaultItemIdentifiers(_: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Toolbar.tabsItem, .flexibleSpace, Toolbar.branchItem, Toolbar.remoteItem, Toolbar.diffSettingsItem]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar _: Bool) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: identifier)
        // Each control is in a view of its own: a control that is the item's view itself takes no
        // clicks once a sheet of the window has closed.
        switch identifier {
        case Toolbar.tabsItem: item.view = tabs.view
        case Toolbar.branchItem: item.view = row([branch])
        case Toolbar.remoteItem: item.view = row([remote])
        case Toolbar.diffSettingsItem: item.view = row([diffSettings])
        default: return nil
        }
        return item
    }
}

/// The tabs of the main views: the changes and the history. A tab is enabled while the event
/// offers its action, and pressed while its view is shown.
final class ViewTabs {
    let view: NSStackView
    private let changes: ActionButton
    private let history: ActionButton

    init(core: Core) {
        changes = ActionButton(GD_TEXT_changes, identifier: "tab.changes") { core.send(gd_send_view_changes) }
        history = ActionButton(GD_TEXT_history, identifier: "tab.history") { core.send(gd_send_view_history) }
        changes.stands = GD_ACTION_view_changes
        history.stands = GD_ACTION_view_history
        for button in [changes, history] {
            button.setButtonType(.pushOnPushOff)
            button.bezelStyle = .toolbar
        }
        view = row([changes, history], spacing: 2)
    }

    func render(_ shown: Shown) {
        changes.enable(shown)
        history.enable(shown)
        // Under a dialog the tabs show the main view below it.
        guard shown.kind == GD_KIND_MAIN else { return }
        changes.state = shown.view == GD_VIEW_ChangesView ? .on : .off
        history.state = shown.view == GD_VIEW_HistoryView ? .on : .off
    }
}

/// `DiffSettingsPopover`: the layouts of a diff, one chosen, and whether it hides white space.
final class DiffSettingsView: NSObject {
    let view: NSView
    private let core: Core
    private let layouts = column([], spacing: 4)
    private let hide = CheckBox(title: GD_TEXT_hide_whitespace, identifier: "diffSettings.hideWhitespace")
    /// The layout of each radio button, in the order of the model.
    private var choices: [gd_Layout] = []

    init(core: Core) {
        self.core = core
        view = NSView()
        super.init()
        hide.toggled = { _ in core.send(gd_send_diffSettings_hideWhitespace_toggle) }
        let stack = column([label(GD_TEXT_diff_display, bold: true), layouts,
                            label(GD_TEXT_whitespace, bold: true), hide], spacing: 8, insets: 16)
        stack.pin(to: view)
    }

    func render(_ shown: Shown) {
        guard let model = gd_shown_DiffSettingsPopover(shown.event.c)?.pointee else { return }
        let given = list(model.layouts, model.layouts_len)
        if choices != given.map(\.layout) {
            choices = given.map(\.layout)
            layouts.arrangedSubviews.forEach { $0.removeFromSuperview() }
            for (index, choice) in choices.enumerated() {
                let radio = NSButton(radioButtonWithTitle: text(gd_Layout_text(choice)), target: self,
                                     action: #selector(choose(_:)))
                radio.tag = index
                radio.setAccessibilityIdentifier("layout:\(choice.rawValue)")
                layouts.addArrangedSubview(radio)
            }
        }
        for case let radio as NSButton in layouts.arrangedSubviews where radio.tag < given.count {
            radio.state = given[radio.tag].selected != 0 ? .on : .off
            radio.isEnabled = shown.can(GD_ACTION_diffSettings_layout_set)
        }
        hide.state = model.hideWhitespace != 0 ? .on : .off
        hide.isEnabled = shown.can(GD_ACTION_diffSettings_hideWhitespace_toggle)
    }

    @objc private func choose(_ radio: NSButton) {
        guard radio.tag < choices.count else { return }
        core.setLayout(choices[radio.tag])
    }
}
