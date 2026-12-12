// The window's unified toolbar, whose controls take the glass of the platform. Over the sidebar,
// the button that shows and hides it; beside it, one section
// (docs/adr/index.md#0219): in its center, centered in the window where there is room, the button
// that opens the list of the branches to compare with while the History is shown, and List |
// Board while the area Issues is; then at the
// trailing edge New
// Issue and Sync Issues while the area Issues is shown, the repository open, which opens the list
// of repositories, the diff settings, and the remote's button with its menu, the primary action
// (docs/adr/index.md#0226). The branches and the
// worktrees are rows of the sidebar. A control is enabled while the event offers its action. As
// the window narrows, the comparison's button goes to the system's overflow menu first, then the diff settings,
// then the repository; the remote's button stays. And the popover of the diff settings, which the
// toolbar's control anchors.

import AppKit
import CGitDesk

@MainActor
final class Toolbar: NSObject, NSToolbarDelegate {
    let toolbar = NSToolbar(identifier: "GitDesk")
    private let repository: RepositoryButton
    private let remote: RemoteControl
    /// The button that opens the list of the branches to compare with, while the History is shown.
    private let compare: CompareButton
    /// List | Board, while the area Issues is shown.
    private let issuesLayout: IssuesLayoutControl
    private var issuesLayoutRow = NSStackView()
    private let diffSettings: ActionButton
    /// New Issue and Sync Issues, while the area Issues is shown; a spinner in place of Sync
    /// Issues's symbol while a sync of the issues runs.
    private let newIssue: ActionButton
    private let syncIssues: ActionButton
    private let syncSpinner = NSProgressIndicator()
    private var repositoryRow = NSStackView()
    private var diffSettingsRow = NSStackView()
    private var newIssueRow = NSStackView()
    private var compareRow = NSStackView()

    /// The distance the first and the last control keep from the ends of the glass the toolbar
    /// draws around its items.
    static let inset: CGFloat = 6

    private static let repositoryItem = NSToolbarItem.Identifier("repository")
    private static let remoteItem = NSToolbarItem.Identifier("remote")
    private static let diffSettingsItem = NSToolbarItem.Identifier("diffSettings")
    private static let newIssueItem = NSToolbarItem.Identifier("newIssue")
    private static let compareItem = NSToolbarItem.Identifier("compare")
    private static let issuesLayoutItem = NSToolbarItem.Identifier("issuesLayout")
    private static let syncSymbol = NSImage(systemSymbolName: "arrow.triangle.2.circlepath",
                                            accessibilityDescription: GD_TEXT_sync_issues)

    /// How long an item stays in the toolbar as the window narrows: the lowest goes to the
    /// overflow menu first: the button of the center before the diff settings, which have the
    /// standard priority.
    private static let priorities: [NSToolbarItem.Identifier: NSToolbarItem.VisibilityPriority] = [
        compareItem: .low, issuesLayoutItem: .low, repositoryItem: .high, remoteItem: .user,
    ]

    init(core: Core) {
        repository = RepositoryButton(core: core)
        remote = RemoteControl(core: core)
        compare = CompareButton(core: core)
        issuesLayout = IssuesLayoutControl(core: core)
        diffSettings = ActionButton("", identifier: "diff.settings", stands: GD_ACTION_diffSettings_open) {
            core.send(gd_send_diffSettings_open)
        }
        diffSettings.image = NSImage(systemSymbolName: "slider.horizontal.3",
                                     accessibilityDescription: GD_TEXT_diff_settings)
        diffSettings.setAccessibilityLabel(GD_TEXT_diff_settings)
        diffSettings.imagePosition = .imageOnly
        diffSettings.help = GD_TEXT_diff_settings_help
        newIssue = ActionButton("", identifier: "toolbar.newIssue", stands: GD_ACTION_issue_new_open) {
            core.send(gd_send_issue_new_open)
        }
        newIssue.image = NSImage(systemSymbolName: "square.and.pencil", accessibilityDescription: GD_TEXT_new_issue)
        newIssue.setAccessibilityLabel(GD_TEXT_new_issue)
        newIssue.imagePosition = .imageOnly
        newIssue.help = GD_TEXT_new_issue
        syncIssues = ActionButton("", identifier: "toolbar.syncIssues", stands: GD_ACTION_issues_sync) {
            core.send(gd_send_issues_sync)
        }
        syncIssues.image = Toolbar.syncSymbol
        syncIssues.setAccessibilityLabel(GD_TEXT_sync_issues)
        syncIssues.imagePosition = .imageOnly
        syncIssues.help = GD_TEXT_sync_issues_help
        super.init()
        diffSettings.bezelStyle = .toolbar
        newIssue.bezelStyle = .toolbar
        syncIssues.bezelStyle = .toolbar
        syncSpinner.style = .spinning
        syncSpinner.controlSize = .small
        syncSpinner.isHidden = true
        syncSpinner.setAccessibilityIdentifier("toolbar.syncIssues.busy")
        repositoryRow = row([repository.button])
        diffSettingsRow = row([diffSettings])
        newIssueRow = row([newIssue, syncSpinner, syncIssues], spacing: 2)
        newIssueRow.edgeInsets = NSEdgeInsets(top: 0, left: Toolbar.inset, bottom: 0, right: Toolbar.inset)
        compareRow = row([compare.button])
        compareRow.edgeInsets = NSEdgeInsets(top: 0, left: Toolbar.inset, bottom: 0, right: Toolbar.inset)
        issuesLayoutRow = row([issuesLayout.control])
        issuesLayoutRow.edgeInsets = NSEdgeInsets(top: 0, left: Toolbar.inset, bottom: 0, right: Toolbar.inset)
        // The repository is the first control of its glass, before the diff settings.
        repositoryRow.edgeInsets = NSEdgeInsets(top: 0, left: Toolbar.inset, bottom: 0, right: 0)
        diffSettingsRow.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: Toolbar.inset)
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        toolbar.centeredItemIdentifiers = [Toolbar.compareItem, Toolbar.issuesLayoutItem]
    }

    /// The control a menu or a popover of `view` opens under, if the toolbar shows it: none while
    /// it is in the overflow menu.
    func anchor(for view: gd_view_id) -> NSView? {
        let control: NSView? = switch view {
        case GD_VIEW_RepositoryListFoldout: repository.button
        case GD_VIEW_CompareListFoldout: compare.button
        case GD_VIEW_RemoteActionMenu: remote.menuButton
        case GD_VIEW_DiffSettingsPopover: diffSettings
        default: nil
        }
        return control?.window == nil || control?.isHiddenOrHasHiddenAncestor == true ? nil : control
    }

    /// Enables each control as `shown` offers its action, and words them from the entry of the main
    /// view `main` draws, under a dialog, a menu or a popover too.
    func render(_ shown: Shown, main: Shown) {
        diffSettings.enable(shown)
        newIssue.enable(shown)
        syncIssues.enable(shown)
        // A sync of the issues the window runs: its spinner stands in place of the symbol.
        let syncing = shown.runs(GD_OP_Op_SyncIssues)
        syncIssues.isHidden = syncing
        syncSpinner.isHidden = !syncing
        if syncing { syncSpinner.startAnimation(nil) } else { syncSpinner.stopAnimation(nil) }
        repository.enable(shown)
        remote.enable(shown)
        // The repository open and the remote's button, as the model of the main view words them now.
        let model = RepositoryModel(main.main)
        let repositoryName = model?.repository
        let button = model?.remote
        remote.render(button)
        repository.render(repositoryName)
        // The button that compares, from the history's model, as the history drawn under whatever
        // is over it has it; none while the core withholds the comparison.
        let history = main.mainView == GD_VIEW_HistoryView ? gd_shown_HistoryView(main.window)?.pointee : nil
        let compares = compare.render(history.flatMap { optional($0.has_compare, $0.compare) }, top: shown,
                                      main: main)
        let laysOutIssues = issuesLayout.render(shown, main: main)
        // A main view of no repository, such as the onboarding, has none of the items, the
        // sidebar's button included. Each item the overflow menu has is worded as its control is.
        for item in toolbar.items {
            item.isHidden = button == nil
            if item.itemIdentifier == Toolbar.newIssueItem {
                item.isHidden = button == nil || main.mainView != GD_VIEW_IssuesView
            }
            if item.itemIdentifier == Toolbar.compareItem {
                item.isHidden = button == nil || !compares
            }
            if item.itemIdentifier == Toolbar.issuesLayoutItem {
                item.isHidden = button == nil || !laysOutIssues
            }
            if item.itemIdentifier == Toolbar.repositoryItem {
                item.menuFormRepresentation?.title = repositoryName ?? GD_TEXT_current_repository
            }
        }
    }

    func toolbarDefaultItemIdentifiers(_: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.toggleSidebar, .sidebarTrackingSeparator, .flexibleSpace, Toolbar.compareItem, Toolbar.issuesLayoutItem,
         .flexibleSpace, Toolbar.newIssueItem, Toolbar.repositoryItem, Toolbar.diffSettingsItem, Toolbar.remoteItem]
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
        case Toolbar.newIssueItem:
            item.view = newIssueRow
            item.menuFormRepresentation = newIssue.menuItem(GD_TEXT_new_issue)
        case Toolbar.compareItem:
            item.view = compareRow
            item.label = GD_TEXT_compare_to_branch
            item.menuFormRepresentation = compare.menuItem
        case Toolbar.issuesLayoutItem:
            item.view = issuesLayoutRow
            item.menuFormRepresentation = issuesLayout.menuItem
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

/// List | Board, while the area Issues is shown: a segmented control of one choice, each segment
/// worded by `IssuesLayout.text` with its item of View as its tooltip, which sends `issues.layout`.
/// In the overflow menu it is `menuItem`, titled by the layout shown, with the two items of View as
/// its submenu, the one shown checked.
@MainActor
final class IssuesLayoutControl: NSObject, NSMenuItemValidation {
    let control = NSSegmentedControl()
    let menuItem = NSMenuItem(title: GD_TEXT_issues_list, action: nil, keyEquivalent: "")
    private let core: Core
    private var shown: Shown?
    private static let layouts = [GD_IssuesLayout_list, GD_IssuesLayout_board]

    init(core: Core) {
        self.core = core
        super.init()
        control.segmentCount = Self.layouts.count
        let submenu = NSMenu(title: GD_TEXT_issues_list)
        for (segment, layout) in Self.layouts.enumerated() {
            control.setLabel(text(gd_IssuesLayout_text(layout)), forSegment: segment)
            control.setToolTip(text(gd_IssuesLayout_item(layout)), forSegment: segment)
            let item = NSMenuItem(title: text(gd_IssuesLayout_item(layout)), action: #selector(chosen(_:)),
                                  keyEquivalent: "")
            item.target = self
            item.tag = segment
            submenu.addItem(item)
        }
        menuItem.submenu = submenu
        control.trackingMode = .selectOne
        control.segmentDistribution = .fillEqually
        control.target = self
        control.action = #selector(clicked)
        control.setAccessibilityIdentifier("issues.layout")
    }

    /// Shows the layout of the issues the main view `main` draws, enabled as `shown` offers its
    /// change; false while that main view is no area Issues.
    func render(_ shown: Shown, main: Shown) -> Bool {
        self.shown = shown
        guard main.mainView == GD_VIEW_IssuesView, let model = gd_shown_IssuesView(main.window)?.pointee else {
            return false
        }
        let segment = Self.layouts.firstIndex(of: model.layout) ?? 0
        control.selectedSegment = segment
        control.enable(GD_ACTION_issues_layout, in: shown)
        menuItem.title = text(gd_IssuesLayout_text(model.layout))
        for item in menuItem.submenu?.items ?? [] { item.state = item.tag == segment ? .on : .off }
        return true
    }

    @objc private func clicked() {
        send(control.selectedSegment)
    }

    @objc private func chosen(_ item: NSMenuItem) {
        send(item.tag)
    }

    private func send(_ segment: Int) {
        guard segment >= 0, segment < Self.layouts.count, shown?.can(GD_ACTION_issues_layout) == true else { return }
        core.send(gd_IssuesLayoutChoice(issuesLayout: Self.layouts[segment]), gd_send_issues_layout)
    }

    func validateMenuItem(_: NSMenuItem) -> Bool {
        control.isEnabled
    }
}

/// The repository's button, a pull-down button of the toolbar: one line, the name of the repository
/// open as a main view's model names it, or the caption "Current Repository" while none is, and
/// the chevron of a button that opens a menu after it, in the height of the toolbar's other
/// buttons. The caption is its accessibility label, and its help says what it does. A click sends
/// `repositoryList.toggle`, which also closes the list while it is open (docs/adr/index.md#0164).
@MainActor
final class RepositoryButton {
    let button: ActionButton

    /// How wide the button is at most: a longer name is cut at its end.
    private static let widest: CGFloat = 220

    init(core: Core) {
        button = ActionButton("", identifier: "toolbar.repository", stands: GD_ACTION_repositoryList_toggle) {
            core.send(gd_send_repositoryList_toggle)
        }
        button.bezelStyle = .toolbar
        button.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        button.imagePosition = .imageTrailing
        button.lineBreakMode = .byTruncatingTail
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        button.widthAnchor.constraint(lessThanOrEqualToConstant: RepositoryButton.widest).isActive = true
        button.help = GD_TEXT_current_repository_help
        button.setAccessibilityLabel(GD_TEXT_current_repository)
        render(nil)
    }

    func enable(_ shown: Shown) {
        button.enable(shown)
    }

    /// Shows the name of the repository open, nil while none is.
    func render(_ repository: String?) {
        let title = repository ?? GD_TEXT_current_repository
        if button.title != title { button.title = title }
        button.setAccessibilityValue(repository)
    }
}

/// The remote's button, `RemoteButton`: a symbol for what a click does, or a spinner while a call
/// of the remote runs, the title on one line, with the model's help (what a click does, or to
/// hang on while a call runs), when the
/// repository was last fetched, as the model words it, and the badge with the commits the remote
/// lacks or has. Beside it the button of the remote's menu, while the model says it has one.
@MainActor
final class RemoteControl {
    let view: NSStackView
    private let button: ActionButton
    let menuButton: ActionButton
    private let spinner = NSProgressIndicator()
    private let fetched = NSTextField(labelWithString: "")
    private let badge = Badge(tint: .controlAccentColor)

    init(core: Core) {
        button = ActionButton("", identifier: "toolbar.remote", stands: GD_ACTION_remote_primary) {
            core.send(gd_send_remote_primary)
        }
        button.bezelStyle = .toolbar
        button.imagePosition = .imageLeading
        button.image = RemoteControl.symbol(GD_RemoteAction_fetch)
        menuButton = ActionButton("", identifier: "toolbar.remoteMenu", stands: GD_ACTION_remoteMenu_toggle) {
            core.send(gd_send_remoteMenu_toggle)
        }
        menuButton.bezelStyle = .toolbar
        menuButton.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        menuButton.imagePosition = .imageOnly
        menuButton.help = GD_TEXT_remote_menu_help
        menuButton.setAccessibilityLabel(GD_TEXT_remote_menu)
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
        // The last control of its glass, after the repository and the diff settings.
        view.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: Toolbar.inset)
    }

    /// The symbol of what a click does, each made once.
    private static func symbol(_ action: gd_RemoteAction) -> NSImage? {
        switch action {
        case GD_RemoteAction_addRemote: addRemote
        case GD_RemoteAction_publish: publish
        case GD_RemoteAction_push: push
        case GD_RemoteAction_pull: pull
        default: fetch
        }
    }

    private static let addRemote = symbol("plus.circle")
    private static let publish = symbol("icloud.and.arrow.up")
    private static let push = symbol("arrow.up.circle")
    private static let pull = symbol("arrow.down.circle")
    private static let fetch = symbol("arrow.trianglehead.2.clockwise.rotate.90.circle")

    private static func symbol(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)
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
        let image = busy ? nil : RemoteControl.symbol(remote.action)
        if button.image !== image { button.image = image }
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
@MainActor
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
        // The radio buttons of the layouts are a group, as a form's are, which its header names.
        layouts.setAccessibilityElement(true)
        layouts.setAccessibilityRole(.radioGroup)
        layouts.setAccessibilityLabel(GD_TEXT_diff_display)
        layouts.setAccessibilityIdentifier("diffSettings.layouts")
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
            radio.enable(GD_ACTION_diffSettings_layout_set, in: shown)
        }
        hide.state = model.hideWhitespace != 0 ? .on : .off
        hide.enable(GD_ACTION_diffSettings_hideWhitespace_toggle, in: shown)
    }

    @objc private func choose(_ radio: NSButton) {
        guard radio.tag < choices.count else { return }
        core.send(gd_DiffLayout(layout: choices[radio.tag]), gd_send_diffSettings_layout_set)
    }
}
