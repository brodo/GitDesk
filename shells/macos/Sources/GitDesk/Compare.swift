// The comparison of the history, `Compare`: the field that picks the branch to compare with, and
// the button that ends the comparison; while one is shown, its tabs, what a tab without commits
// says, and a bar of glass with the button that merges the compared branch, the button of the
// menu of its strategies and what the merge does. The history's list shows the commits of the
// tab; the history screen places the parts.

import AppKit
import CGitDesk

final class CompareBar: NSObject, NSComboBoxDelegate {
    /// The header row with the field and the button that ends the comparison.
    let field: NSView
    /// The header row with the tabs, while a comparison is shown.
    let tabs: NSView
    /// What the tab shown says while it lists no commit.
    let empty = label()
    /// The merge, floating over the bottom of the list.
    let mergeBar: GlassPanel
    /// The button of the menu of the merge's strategies.
    let strategy: ActionButton
    private let core: Core
    private let branchField = NSComboBox()
    private let clear: ActionButton
    private let behind: ActionButton
    private let ahead: ActionButton
    private let merge: ActionButton
    private let mergeStatus = label(size: NSFont.smallSystemFontSize)
    private var shown: Shown?
    /// The branches the field's list offers, in its order.
    private var branches: [String] = []
    /// The branch compared, as the last event drawn has it.
    private var compared: String?
    /// The branch the user picked last, sent once.
    private var asked: String?
    /// The tab the last event shows.
    private var tab = GD_CompareTab_behind
    /// The items of the field are being set from an event, not by the user.
    private var applying = false

    init(core: Core) {
        self.core = core
        clear = ActionButton("", identifier: "compare.clear") { core.send(gd_send_compare_clear) }
        clear.stands = GD_ACTION_compare_clear
        clear.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: GD_TEXT_end_comparison)
        clear.toolTip = GD_TEXT_end_comparison
        clear.imagePosition = .imageOnly
        clear.isBordered = false
        clear.contentTintColor = .secondaryLabelColor
        behind = ActionButton("", identifier: "compare.behind") {}
        behind.stands = GD_ACTION_compare_tab_behind
        ahead = ActionButton("", identifier: "compare.ahead") {}
        ahead.stands = GD_ACTION_compare_tab_ahead
        merge = ActionButton("", identifier: "compare.merge") { core.send(gd_send_compare_merge) }
        merge.stands = GD_ACTION_compare_merge
        strategy = ActionButton("", identifier: "compare.strategy") { core.send(gd_send_mergeStrategyMenu_open) }
        strategy.stands = GD_ACTION_mergeStrategyMenu_open
        field = paneHeader([branchField, clear], spacing: 6)
        let tabRow = row([behind, ahead], spacing: 4)
        tabRow.distribution = .fillEqually
        tabs = paneHeader([tabRow])
        let mergeRow = row([merge, strategy], spacing: 6)
        let mergeBox = column([mergeRow, mergeStatus], spacing: 8)
        for part in mergeBox.arrangedSubviews {
            part.widthAnchor.constraint(equalTo: mergeBox.widthAnchor).isActive = true
        }
        mergeBar = GlassPanel(mergeBox, shape: .concentric(16),
                              padding: NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12))
        super.init()

        branchField.setAccessibilityIdentifier("compare.field")
        branchField.completes = true
        branchField.numberOfVisibleItems = 12
        branchField.delegate = self
        branchField.target = self
        branchField.action = #selector(entered)
        branchField.setContentHuggingPriority(.init(1), for: .horizontal)
        branchField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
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
        // As tall as the merge button beside it, which has a title.
        strategy.heightAnchor.constraint(equalTo: merge.heightAnchor).isActive = true
        mergeStatus.textColor = .secondaryLabelColor
        mergeStatus.setAccessibilityIdentifier("compare.mergeStatus")
    }

    /// Shows `compare`, nil where the history has none, and says whether a comparison is shown.
    func render(_ compare: gd_Compare?, of shown: Shown) -> Bool {
        self.shown = shown
        field.isHidden = compare == nil
        guard let compare else {
            for part in [tabs, empty, mergeBar] { part.isHidden = true }
            return false
        }
        let names = list(compare.branches, compare.branches_len).map { text($0.name) }
        if names != branches {
            branches = names
            applying = true
            branchField.removeAllItems()
            branchField.addItems(withObjectValues: names)
            applying = false
        }
        branchField.placeholderString = text(compare.placeholder)
        let comparing = compare.comparing != 0
        let now = comparing ? optional(compare.has_compareBranch, compare.compareBranch) : nil
        if now != compared {
            compared = now
            asked = nil
            branchField.stringValue = now ?? ""
        }
        branchField.isEnabled = shown.can(GD_ACTION_compare_branch_select) && !names.isEmpty
        clear.isHidden = !shown.can(GD_ACTION_compare_clear)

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
        return comparing
    }

    /// Compares with `branch`, once, unless it is the one compared.
    private func pick(_ branch: String) {
        guard branch != compared, branch != asked, shown?.can(GD_ACTION_compare_branch_select) == true else { return }
        asked = branch
        core.send(branch: branch, gd_send_compare_branch_select)
    }

    func comboBoxSelectionDidChange(_: Notification) {
        let index = branchField.indexOfSelectedItem
        guard !applying, index >= 0, index < branches.count else { return }
        pick(branches[index])
    }

    /// Return in the field: the branch typed, if the list offers it.
    @objc private func entered() {
        let typed = branchField.stringValue
        if branches.contains(typed) { pick(typed) }
    }
}
