// The comparison of the history, `Compare`: the button that opens the list of the branches to
// compare with, an item of the window's toolbar (`CompareButton`); while a comparison is shown, its
// tabs, what a tab without commits says, and a bar of glass with the button that merges the
// compared branch, the button of the menu of its strategies and what the merge does, after the
// symbol of what git foresees of it (`CompareBar`). The history's list shows the commits of the
// tab; the history screen places the parts of `CompareBar`, the toolbar the button. The list
// itself is a menu (`Menus`).

import AppKit
import CGitDesk

/// The button that opens the list of the branches to compare with, a pull-down button of the
/// toolbar as the repository's is: one line, the model's title, "Compare" or "Compare: topic" while
/// `topic` is compared, cut in its middle past its widest as macOS cuts a name, and the chevron of a
/// button that opens a menu, in the height of the toolbar's other buttons
/// (docs/ux/macos-conventions.md, "Toolbars"). "Compare to Branch" is its accessibility label and
/// its help, the whole title its help while it is cut, and the branch compared its accessibility
/// value. A click sends `compareList.toggle`. In the toolbar's overflow menu it is `menuItem`,
/// Compare to Branch, whose submenu offers the branches of the model and ends the comparison.
@MainActor
final class CompareButton: NSObject, NSMenuItemValidation {
    let button: ActionButton
    /// The entry of the overflow menu that stands for the button.
    let menuItem = NSMenuItem(title: GD_TEXT_compare_to_branch, action: nil, keyEquivalent: "")
    private let core: Core
    private var shown: Shown?
    /// The branches the submenu offers, in the model's order, with their counts against the current
    /// one as the core words them, "2↓ 1↑", and the branch compared: what the submenu was made of.
    private var branches: [String] = []
    private var badges: [String?] = []
    private var compared: String?

    /// The model's title, whole.
    private var whole: String?

    /// How wide the button is at most, as the repository's: a longer title is cut in its middle.
    private static let widest: CGFloat = 220

    init(core: Core) {
        self.core = core
        button = ActionButton("", identifier: "toolbar.compare", stands: GD_ACTION_compareList_toggle) {
            core.send(gd_send_compareList_toggle)
        }
        super.init()
        button.bezelStyle = .toolbar
        button.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        button.imagePosition = .imageTrailing
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        button.widthAnchor.constraint(lessThanOrEqualToConstant: CompareButton.widest).isActive = true
        button.help = GD_TEXT_compare_to_branch
        button.setAccessibilityLabel(GD_TEXT_compare_to_branch)
        menuItem.submenu = NSMenu(title: GD_TEXT_compare_to_branch)
    }

    /// Shows `compare`, nil where the history has none or isn't shown, and says whether the button
    /// shows. The button is enabled as `top`, the view drawn on top, offers `compareList.toggle`:
    /// the history's opens the list, the list's closes it, as the repository's button does; the
    /// submenu's items as `main`, the history's entry, offers theirs.
    func render(_ compare: gd_Compare?, top: Shown, main: Shown) -> Bool {
        shown = main
        guard let compare else { return false }
        let title = text(compare.title)
        if whole != title {
            whole = title
            show(title)
        }
        let now = compare.comparing != 0 ? optional(compare.has_compareBranch, compare.compareBranch) : nil
        button.setAccessibilityValue(now)
        button.enable(top)
        let items = list(compare.branches, compare.branches_len)
        let names = items.map { text($0.name) }
        let counts = items.map { optional($0.has_badge, $0.badge) }
        if names != branches || counts != badges || now != compared {
            branches = names
            badges = counts
            compared = now
            fillMenu()
        }
        return true
    }

    /// Shows `title`, cut in its middle where the button would be wider than its widest, as macOS
    /// cuts a name: the toolbar's glass draws a button's title cut at its end whatever its line
    /// break mode says. A title cut has the whole of it as its help, as a cell cut in a table shows
    /// it whole.
    private func show(_ title: String) {
        button.title = title
        let font = button.font ?? .systemFont(ofSize: NSFont.systemFontSize)
        func width(_ text: String) -> CGFloat { (text as NSString).size(withAttributes: [.font: font]).width }
        let room = CompareButton.widest - (button.intrinsicContentSize.width - width(title))
        let characters = Array(title)
        guard width(title) > room else {
            button.help = GD_TEXT_compare_to_branch
            return
        }
        // The most characters kept, half from the start and half from the end, that fit with the
        // ellipsis between them.
        func cut(_ kept: Int) -> String {
            String(characters.prefix((kept + 1) / 2)) + "\u{2026}" + String(characters.suffix(kept / 2))
        }
        var (fits, over) = (0, characters.count)
        while over - fits > 1 {
            let kept = (fits + over) / 2
            if width(cut(kept)) <= room { fits = kept } else { over = kept }
        }
        button.title = cut(fits)
        button.help = title
    }

    /// The submenu of the overflow menu's entry: a branch an item, its counts its badge, the one
    /// compared checked, and End Comparison while one is.
    private func fillMenu() {
        guard let menu = menuItem.submenu else { return }
        menu.removeAllItems()
        for (index, branch) in branches.enumerated() {
            let item = NSMenuItem(title: branch, action: #selector(chosen(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            item.state = branch == compared ? .on : .off
            item.badge = badges[index].map { NSMenuItemBadge(string: $0) }
            menu.addItem(item)
        }
        guard compared != nil else { return }
        menu.addItem(.separator())
        let end = NSMenuItem(title: GD_TEXT_end_comparison_item, action: #selector(end), keyEquivalent: "")
        end.target = self
        menu.addItem(end)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let action = item.action == #selector(end) ? GD_ACTION_compare_clear : GD_ACTION_compare_branch_select
        return shown?.can(action) == true
    }

    @objc private func chosen(_ item: NSMenuItem) {
        guard item.tag < branches.count, shown?.can(GD_ACTION_compare_branch_select) == true else { return }
        core.send(branches[item.tag], gd_send_compare_branch_select)
    }

    @objc private func end() {
        if shown?.can(GD_ACTION_compare_clear) == true { core.send(gd_send_compare_clear) }
    }
}

/// While a comparison is shown: its tabs, what a tab without commits says, and the bar of its merge.
@MainActor
final class CompareBar: NSObject {
    /// The header row with the tabs, while a comparison is shown.
    let tabs: NSView
    /// What the tab shown says while it lists no commit.
    let empty = label()
    /// The merge, floating over the bottom of the list.
    let mergeBar: GlassPanel
    /// The button of the menu of the merge's strategies.
    let strategy: ActionButton
    private let behind: ActionButton
    private let ahead: ActionButton
    private let merge: ActionButton
    private let mergeStatus = label(size: NSFont.smallSystemFontSize)
    /// What git foresees of the merge, before what it does.
    private let mergePreview = PreviewMark()
    private var shown: Shown?
    /// The tab the last event shows.
    private var tab = GD_CompareTab_behind

    init(core: Core) {
        behind = ActionButton("", identifier: "compare.behind", stands: GD_ACTION_compare_tab_behind) {}
        ahead = ActionButton("", identifier: "compare.ahead", stands: GD_ACTION_compare_tab_ahead) {}
        merge = ActionButton("", identifier: "compare.merge", stands: GD_ACTION_compare_merge) {
            core.send(gd_send_compare_merge)
        }
        strategy = ActionButton("", identifier: "compare.strategy", stands: GD_ACTION_mergeStrategyMenu_open) {
            core.send(gd_send_mergeStrategyMenu_open)
        }
        let tabRow = row([behind, ahead], spacing: 4)
        tabRow.distribution = .fillEqually
        tabs = paneHeader([tabRow])
        let mergeRow = row([merge, strategy], spacing: 6)
        let statusRow = row([mergePreview, mergeStatus], spacing: 6)
        statusRow.alignment = .centerY
        let mergeBox = column([mergeRow, statusRow], spacing: 8)
        for part in mergeBox.arrangedSubviews {
            part.widthAnchor.constraint(equalTo: mergeBox.widthAnchor).isActive = true
        }
        mergeBar = GlassPanel.bar(mergeBox)
        super.init()

        let tabSends: [(ActionButton, gd_CompareTab, Send)] = [
            (behind, GD_CompareTab_behind, gd_send_compare_tab_behind),
            (ahead, GD_CompareTab_ahead, gd_send_compare_tab_ahead),
        ]
        for (tab, shows, send) in tabSends {
            tab.setButtonType(.pushOnPushOff)
            tab.bezelStyle = .accessoryBar
            // A click on the tab shown sends nothing, and leaves it pressed.
            tab.run = { [unowned self, unowned tab] in
                if self.tab != shows, let stands = tab.stands, self.shown?.can(stands) == true { core.send(send) }
                tab.state = self.tab == shows ? .on : .off
            }
        }
        empty.alignment = .center
        empty.textColor = .secondaryLabelColor
        empty.setAccessibilityIdentifier("compare.empty")
        merge.bezelStyle = .glass
        merge.tintProminence = .primary
        merge.controlSize = .large
        merge.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        merge.setContentHuggingPriority(.init(1), for: .horizontal)
        strategy.bezelStyle = .glass
        strategy.controlSize = .large
        strategy.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold))
        strategy.imagePosition = .imageOnly
        strategy.setAccessibilityLabel(GD_TEXT_merge_options)
        // As tall as the merge button beside it, which has a title.
        strategy.heightAnchor.constraint(equalTo: merge.heightAnchor).isActive = true
        mergeStatus.textColor = .secondaryLabelColor
        mergeStatus.setAccessibilityIdentifier("compare.mergeStatus")
    }

    /// Shows `compare`, nil where the history has none, and says whether a comparison is shown.
    func render(_ compare: gd_Compare?, of shown: Shown) -> Bool {
        self.shown = shown
        guard let compare else {
            for part in [tabs, empty, mergeBar] { part.isHidden = true }
            return false
        }
        let comparing = compare.comparing != 0
        tabs.isHidden = !comparing
        tab = compare.tab
        behind.title = optional(compare.has_behindLabel, compare.behindLabel) ?? ""
        ahead.title = optional(compare.has_aheadLabel, compare.aheadLabel) ?? ""
        for (button, shows) in [(behind, GD_CompareTab_behind), (ahead, GD_CompareTab_ahead)] {
            button.state = tab == shows ? .on : .off
            // The tab shown stays enabled: the event doesn't offer to show it again, but it is not
            // unavailable.
            button.isEnabled = tab == shows || button.stands.map(shown.can) == true
        }
        let said = optional(compare.has_empty, compare.empty)
        empty.stringValue = said ?? ""
        empty.isHidden = said == nil

        mergeBar.isHidden = !comparing
        merge.title = text(compare.mergeButton)
        merge.enable(shown)
        strategy.enable(shown)
        let status = optional(compare.has_mergeStatus, compare.mergeStatus)
        mergeStatus.stringValue = status ?? ""
        mergeStatus.isHidden = status == nil
        mergePreview.show(optional(compare.has_mergePreview, compare.mergePreview))
        return comparing
    }
}
