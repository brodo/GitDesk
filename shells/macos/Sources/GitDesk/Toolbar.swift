// The window's unified toolbar, whose controls take the glass of the platform: the tabs of the
// main views, the current branch, which opens the list of branches, the remote's button with
// its menu, and the diff settings. A control is enabled while the event offers its action. And
// the popover of the diff settings, which the toolbar's control anchors.

import AppKit
import CGitDesk

final class Toolbar: NSObject, NSToolbarDelegate {
    let toolbar = NSToolbar(identifier: "GitDesk")
    private let tabs: ViewTabs
    private let branch: ActionButton
    private let remote: RemoteControl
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
        remote = RemoteControl(core: core)
        diffSettings = ActionButton("", identifier: "diff.settings") { core.send(gd_send_diffSettings_open) }
        diffSettings.stands = GD_ACTION_diffSettings_open
        diffSettings.image = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: nil)
        diffSettings.imagePosition = .imageOnly
        diffSettings.toolTip = GD_TEXT_diff_display
        super.init()
        for button in [branch, diffSettings] { button.bezelStyle = .toolbar }
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
    }

    /// The control a menu or a popover of `view` opens under, if the toolbar has it.
    func anchor(for view: gd_view_id) -> NSView? {
        switch view {
        case GD_VIEW_BranchListFoldout: branch
        case GD_VIEW_RemoteActionMenu: remote.menuButton
        case GD_VIEW_DiffSettingsPopover: diffSettings
        default: nil
        }
    }

    func render(_ shown: Shown) {
        tabs.render(shown)
        for button in [branch, diffSettings] { button.enable(shown) }
        remote.enable(shown)
        // The current branch and the remote's button, as a main view's model words them; the
        // toolbar keeps them under a dialog, a menu or a popover.
        guard shown.kind == GD_KIND_MAIN else { return }
        let event = shown.event.c
        let (name, button): (String?, gd_RemoteButton?) = if let model = gd_shown_ChangesView(event)?.pointee {
            (optional(model.has_branch, model.branch), model.remote)
        } else if let model = gd_shown_HistoryView(event)?.pointee {
            (optional(model.has_branch, model.branch), model.remote)
        } else if let model = gd_shown_StashView(event)?.pointee {
            (optional(model.has_branch, model.branch), model.remote)
        } else {
            (nil, nil)
        }
        remote.render(button)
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
        case Toolbar.remoteItem: item.view = remote.view
        case Toolbar.diffSettingsItem: item.view = row([diffSettings])
        default: return nil
        }
        return item
    }
}

/// The remote's button, `RemoteButton`: a symbol for what a click does, or a spinner while a call
/// of the remote runs, the title over the subtitle, and the badge with the commits the remote
/// lacks or has. Beside it the button of the remote's menu.
final class RemoteControl {
    let view: NSStackView
    private let button: ActionButton
    let menuButton: ActionButton
    private let spinner = NSProgressIndicator()
    private let badge = label(size: NSFont.smallSystemFontSize, bold: true)

    init(core: Core) {
        button = ActionButton("", identifier: "toolbar.remote") { core.send(gd_send_remote_primary) }
        button.stands = GD_ACTION_remote_primary
        button.bezelStyle = .toolbar
        button.imagePosition = .imageLeading
        button.image = RemoteControl.symbol(GD_RemoteAction_fetch)
        menuButton = ActionButton("", identifier: "toolbar.remoteMenu") { core.send(gd_send_remoteMenu_toggle) }
        menuButton.stands = GD_ACTION_remoteMenu_toggle
        menuButton.bezelStyle = .toolbar
        menuButton.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)
        menuButton.imagePosition = .imageOnly
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isHidden = true
        badge.textColor = .secondaryLabelColor
        badge.setAccessibilityIdentifier("toolbar.remote.badge")
        badge.isHidden = true
        view = row([spinner, button, badge, menuButton], spacing: 4)
    }

    /// The symbol of what a click does.
    private static func symbol(_ action: gd_RemoteAction) -> NSImage? {
        let name = switch action {
        case GD_RemoteAction_addRemote: "link.badge.plus"
        case GD_RemoteAction_publish: "icloud.and.arrow.up"
        case GD_RemoteAction_push: "arrow.up"
        case GD_RemoteAction_pull: "arrow.down"
        default: "arrow.triangle.2.circlepath"
        }
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)
    }

    func enable(_ shown: Shown) {
        button.enable(shown)
        menuButton.enable(shown)
    }

    /// Shows `remote`, a main view's button; nil for a main view without a repository.
    func render(_ remote: gd_RemoteButton?) {
        view.isHidden = remote == nil
        guard let remote else { return }
        let title = NSMutableAttributedString(string: text(remote.title),
                                              attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .medium)])
        if let subtitle = optional(remote.has_subtitle, remote.subtitle) {
            title.append(NSAttributedString(string: "\n" + subtitle, attributes: [
                .font: NSFont.systemFont(ofSize: 10), .foregroundColor: NSColor.secondaryLabelColor,
            ]))
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .left
        title.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: title.length))
        button.attributedTitle = title
        let busy = remote.busy != 0
        button.image = busy ? nil : RemoteControl.symbol(remote.action)
        spinner.isHidden = !busy
        if busy { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
        let said = optional(remote.has_badge, remote.badge)
        badge.stringValue = said ?? ""
        badge.isHidden = said == nil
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
