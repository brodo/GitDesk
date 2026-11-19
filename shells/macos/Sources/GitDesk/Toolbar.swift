// The window's unified toolbar, whose controls take the glass of the platform. Over the sidebar,
// the button that shows and hides it; beside it, one section
// (docs/adr/0219-the-toolbar-has-one-section-beside-the-sidebars.md): the worktree open, which
// opens the list of worktrees, the current branch, which opens the list of branches, a flexible
// space, and at the trailing edge the repository open, which opens the list of repositories, the
// diff settings, and the remote's button with its menu, the primary action
// (docs/adr/0226-the-repositorys-button-is-at-the-toolbars-trailing-edge.md). A control is enabled
// while the event offers
// its action. As the window narrows, the worktree goes to the system's overflow menu first, then
// the branch and the diff settings, then the repository; the remote's button stays. And the
// popover of the diff settings, which the toolbar's control anchors.

import AppKit
import CGitDesk

final class Toolbar: NSObject, NSToolbarDelegate {
    let toolbar = NSToolbar(identifier: "GitDesk")
    private let repository: RepositoryButton
    private let worktree: ActionButton
    private let branch: ActionButton
    private let remote: RemoteControl
    private let diffSettings: ActionButton
    private var repositoryRow = NSStackView()
    private var worktreeRow = NSStackView()
    private var branchRow = NSStackView()
    private var diffSettingsRow = NSStackView()

    /// The distance the first and the last control keep from the ends of the glass the toolbar
    /// draws around its items.
    static let inset: CGFloat = 6

    private static let repositoryItem = NSToolbarItem.Identifier("repository")
    private static let worktreeItem = NSToolbarItem.Identifier("worktree")
    private static let branchItem = NSToolbarItem.Identifier("branch")
    private static let remoteItem = NSToolbarItem.Identifier("remote")
    private static let diffSettingsItem = NSToolbarItem.Identifier("diffSettings")

    /// How long an item stays in the toolbar as the window narrows: the lowest goes to the
    /// overflow menu first. The diff settings have the standard priority.
    private static let priorities: [NSToolbarItem.Identifier: NSToolbarItem.VisibilityPriority] = [
        worktreeItem: .low, branchItem: .standard, repositoryItem: .high, remoteItem: .user,
    ]

    init(core: Core) {
        repository = RepositoryButton(core: core)
        worktree = ActionButton("", identifier: "toolbar.worktree") { core.send(gd_send_worktreeList_toggle) }
        worktree.stands = GD_ACTION_worktreeList_toggle
        worktree.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
        worktree.imagePosition = .imageLeading
        worktree.help = GD_TEXT_current_worktree
        branch = ActionButton("", identifier: "toolbar.branch") { core.send(gd_send_branchList_toggle) }
        branch.stands = GD_ACTION_branchList_toggle
        branch.image = NSImage(systemSymbolName: "arrow.triangle.branch", accessibilityDescription: nil)
        branch.imagePosition = .imageLeading
        branch.help = GD_TEXT_current_branch_help
        remote = RemoteControl(core: core)
        diffSettings = ActionButton("", identifier: "diff.settings") { core.send(gd_send_diffSettings_open) }
        diffSettings.stands = GD_ACTION_diffSettings_open
        diffSettings.image = NSImage(systemSymbolName: "slider.horizontal.3",
                                     accessibilityDescription: GD_TEXT_diff_display)
        diffSettings.imagePosition = .imageOnly
        diffSettings.help = GD_TEXT_diff_settings_help
        super.init()
        for button in [worktree, branch, diffSettings] { button.bezelStyle = .toolbar }
        repositoryRow = row([repository.button])
        worktreeRow = row([worktree])
        branchRow = row([branch])
        diffSettingsRow = row([diffSettings])
        // The repository is the first control of its glass, before the diff settings.
        repositoryRow.edgeInsets = NSEdgeInsets(top: 0, left: Toolbar.inset, bottom: 0, right: 0)
        diffSettingsRow.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: Toolbar.inset)
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
    }

    /// The control a menu or a popover of `view` opens under, if the toolbar shows it: none while
    /// it is in the overflow menu.
    func anchor(for view: gd_view_id) -> NSView? {
        let control: NSView? = switch view {
        case GD_VIEW_RepositoryListFoldout: repository.button
        case GD_VIEW_WorktreeListFoldout: worktree
        case GD_VIEW_BranchListFoldout: branch
        case GD_VIEW_RemoteActionMenu: remote.menuButton
        case GD_VIEW_DiffSettingsPopover: diffSettings
        default: nil
        }
        return control?.window == nil || control?.isHiddenOrHasHiddenAncestor == true ? nil : control
    }

    /// Enables each control as `shown` offers its action, and words them from the entry of the main
    /// view `main` draws, under a dialog, a menu or a popover too.
    func render(_ shown: Shown, main: Shown) {
        for button in [worktree, branch, diffSettings] { button.enable(shown) }
        repository.enable(shown)
        remote.enable(shown)
        // The repository open, the worktree open, the current branch and the remote's button, as
        // the model of the main view words them now.
        let entry = main.main
        let (repositoryName, open, name, button): (String?, String?, String?, gd_RemoteButton?) =
            if let model = gd_model_ChangesView(entry)?.pointee {
                (optional(model.has_repository, model.repository), optional(model.has_worktree, model.worktree),
                 optional(model.has_branch, model.branch), model.remote)
            } else if let model = gd_model_HistoryView(entry)?.pointee {
                (optional(model.has_repository, model.repository), optional(model.has_worktree, model.worktree),
                 optional(model.has_branch, model.branch), model.remote)
            } else if let model = gd_model_StashView(entry)?.pointee {
                (optional(model.has_repository, model.repository), optional(model.has_worktree, model.worktree),
                 optional(model.has_branch, model.branch), model.remote)
            } else {
                (nil, nil, nil, nil)
            }
        remote.render(button)
        repository.render(repositoryName)
        branch.title = name ?? ""
        branch.imagePosition = name == nil ? .imageOnly : .imageLeading
        // The worktree button shows while the repository has a linked worktree.
        worktree.title = open ?? ""
        // The first control of the leading glass keeps its distance from the glass's end.
        worktreeRow.edgeInsets.left = Toolbar.inset
        branchRow.edgeInsets.left = open == nil ? Toolbar.inset : 0
        // A main view of no repository, such as the onboarding, has none of the items, the
        // sidebar's button included. Each item the overflow menu has is worded as its control is.
        for item in toolbar.items {
            item.isHidden = button == nil || (item.itemIdentifier == Toolbar.worktreeItem && open == nil)
            let form = item.menuFormRepresentation
            switch item.itemIdentifier {
            case Toolbar.repositoryItem: form?.title = repositoryName ?? GD_TEXT_current_repository
            case Toolbar.worktreeItem: form?.title = open ?? ""
            case Toolbar.branchItem: form?.title = name ?? ""
            default: break
            }
        }
    }

    func toolbarDefaultItemIdentifiers(_: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.toggleSidebar, .sidebarTrackingSeparator, Toolbar.worktreeItem, Toolbar.branchItem, .flexibleSpace,
         Toolbar.repositoryItem, Toolbar.diffSettingsItem, Toolbar.remoteItem]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar _: Bool) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: identifier)
        // Each control is in a view of its own: a control that is the item's view itself takes no
        // clicks once a sheet of the window has closed. The overflow menu stands for each that can
        // go there by an item that does what a click does, worded by `render`.
        switch identifier {
        case Toolbar.repositoryItem:
            item.view = repositoryRow
            item.menuFormRepresentation = repository.button.menuItem(GD_TEXT_current_repository)
        case Toolbar.worktreeItem:
            item.view = worktreeRow
            item.menuFormRepresentation = worktree.menuItem("")
        case Toolbar.branchItem:
            item.view = branchRow
            item.menuFormRepresentation = branch.menuItem("")
        case Toolbar.remoteItem: item.view = remote.view
        case Toolbar.diffSettingsItem:
            item.view = diffSettingsRow
            item.menuFormRepresentation = diffSettings.menuItem(GD_TEXT_diff_settings_ellipsis)
        default: return nil
        }
        item.visibilityPriority = Toolbar.priorities[identifier] ?? .standard
        return item
    }
}

/// The repository's button: a symbol, and the caption over the name of the repository open as a
/// main view's model names it, or the caption alone while none is open; its help says what it does.
/// A click sends `repositoryList.toggle`, which also closes the list while it is open
/// (docs/adr/0164-the-toolbar-names-the-repository-and-opens-the-list-of-repositories.md).
final class RepositoryButton {
    let button: ActionButton
    private let caption = NSTextField(labelWithString: GD_TEXT_current_repository)
    private let name = NSTextField(labelWithString: "")
    private let image = symbol("book.closed", size: 14, color: .labelColor)

    /// How wide the name is at most: a longer one is cut at its end.
    private static let widest: CGFloat = 200

    init(core: Core) {
        button = ActionButton("", identifier: "toolbar.repository") { core.send(gd_send_repositoryList_toggle) }
        button.stands = GD_ACTION_repositoryList_toggle
        button.bezelStyle = .toolbar
        button.imagePosition = .noImage
        button.help = GD_TEXT_current_repository_help
        button.setAccessibilityLabel(GD_TEXT_current_repository)
        caption.font = .systemFont(ofSize: NSFont.smallSystemFontSize - 1)
        caption.setAccessibilityIdentifier("toolbar.repository.caption")
        name.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        name.lineBreakMode = .byTruncatingTail
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        name.setAccessibilityIdentifier("toolbar.repository.name")
        name.widthAnchor.constraint(lessThanOrEqualToConstant: RepositoryButton.widest).isActive = true
        // Both lines keep their height: the button grows to them, past the height of its bezel.
        for line in [caption, name] { line.setContentCompressionResistancePriority(.required, for: .vertical) }
        // The words lie on the button and take none of its clicks.
        let words = Untouched(views: [caption, name])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 0
        let content = Untouched(views: [image, words])
        content.orientation = .horizontal
        content.spacing = 6
        content.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: button.leadingAnchor, constant: 8),
            content.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -8),
            content.centerYAnchor.constraint(equalTo: button.centerYAnchor),
            button.heightAnchor.constraint(greaterThanOrEqualTo: content.heightAnchor, constant: 2),
        ])
        render(nil)
    }

    func enable(_ shown: Shown) {
        button.enable(shown)
        let on = button.isEnabled
        caption.textColor = on ? .secondaryLabelColor : .tertiaryLabelColor
        name.textColor = on ? .labelColor : .disabledControlTextColor
        image.contentTintColor = on ? .labelColor : .disabledControlTextColor
    }

    /// Shows the name of the repository open, nil while none is.
    func render(_ repository: String?) {
        name.stringValue = repository ?? ""
        name.isHidden = repository == nil
        button.setAccessibilityValue(repository)
    }
}

/// A stack of views that a click goes through, to the control under it.
private final class Untouched: NSStackView {
    override func hitTest(_: NSPoint) -> NSView? {
        nil
    }
}

/// The remote's button, `RemoteButton`: a symbol for what a click does, or a spinner while a call
/// of the remote runs, the title on one line, with what a click does as its help, when the
/// repository was last fetched, as the model words it, and the badge with the commits the remote
/// lacks or has. Beside it the button of the remote's menu, while the model says it has one.
final class RemoteControl {
    let view: NSStackView
    private let button: ActionButton
    let menuButton: ActionButton
    private let spinner = NSProgressIndicator()
    private let fetched = NSTextField(labelWithString: "")
    private let badge = Badge(tint: .controlAccentColor)

    init(core: Core) {
        button = ActionButton("", identifier: "toolbar.remote") { core.send(gd_send_remote_primary) }
        button.stands = GD_ACTION_remote_primary
        button.bezelStyle = .toolbar
        button.imagePosition = .imageLeading
        button.image = RemoteControl.symbol(GD_RemoteAction_fetch)
        menuButton = ActionButton("", identifier: "toolbar.remoteMenu") { core.send(gd_send_remoteMenu_toggle) }
        menuButton.stands = GD_ACTION_remoteMenu_toggle
        menuButton.bezelStyle = .toolbar
        menuButton.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        menuButton.imagePosition = .imageOnly
        menuButton.help = GD_TEXT_remote_menu_help
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isHidden = true
        badge.text.setAccessibilityIdentifier("toolbar.remote.badge")
        badge.isHidden = true
        fetched.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        fetched.textColor = .secondaryLabelColor
        fetched.lineBreakMode = .byTruncatingTail
        fetched.setAccessibilityIdentifier("toolbar.remote.fetched")
        fetched.isHidden = true
        view = row([spinner, button, fetched, badge, menuButton], spacing: 2)
        view.setCustomSpacing(6, after: fetched)
        view.setCustomSpacing(6, after: badge)
    }

    /// The symbol of what a click does.
    private static func symbol(_ action: gd_RemoteAction) -> NSImage? {
        let name = switch action {
        case GD_RemoteAction_addRemote: "plus.circle"
        case GD_RemoteAction_publish: "icloud.and.arrow.up"
        case GD_RemoteAction_push: "arrow.up.circle"
        case GD_RemoteAction_pull: "arrow.down.circle"
        default: "arrow.trianglehead.2.clockwise.rotate.90.circle"
        }
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)
            ?? NSImage(systemSymbolName: "arrow.clockwise.circle", accessibilityDescription: nil)
    }

    func enable(_ shown: Shown) {
        button.enable(shown)
        menuButton.enable(shown)
    }

    /// Shows `remote`, a main view's button; nil for a main view without a repository.
    func render(_ remote: gd_RemoteButton?) {
        view.isHidden = remote == nil
        guard let remote else { return }
        button.title = text(remote.title)
        button.help = text(remote.help)
        menuButton.isHidden = remote.hasMenu == 0
        let busy = remote.busy != 0
        button.image = busy ? nil : RemoteControl.symbol(remote.action)
        spinner.isHidden = !busy
        if busy { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
        let when = optional(remote.has_fetched, remote.fetched)
        fetched.stringValue = when ?? ""
        fetched.isHidden = when == nil
        let said = optional(remote.has_badge, remote.badge)
        badge.text.stringValue = said ?? ""
        badge.isHidden = said == nil
    }
}

/// `DiffSettingsPopover`: the layouts of a diff, one chosen, and whether it hides white space.
final class DiffSettingsView: NSObject, PopoverContent {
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
        let display = headerLabel("diffSettings.display")
        display.stringValue = GD_TEXT_diff_display
        let whitespace = headerLabel("diffSettings.whitespace")
        whitespace.stringValue = GD_TEXT_whitespace
        let stack = column([display, layouts, separator(vertical: false), whitespace, hide], spacing: 8, insets: 16)
        stack.setCustomSpacing(12, after: layouts)
        stack.setCustomSpacing(12, after: stack.arrangedSubviews[2])
        stack.arrangedSubviews[2].widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32).isActive = true
        stack.pin(to: view)
        view.widthAnchor.constraint(greaterThanOrEqualToConstant: 200).isActive = true
    }

    func render(_ shown: Shown) {
        guard let model = gd_model_DiffSettingsPopover(shown.top)?.pointee else { return }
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
