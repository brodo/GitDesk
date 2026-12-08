// The comparison of the history, `Compare`: the field that picks the branch to compare with, and
// the button that ends the comparison; while one is shown, its tabs, what a tab without commits
// says, and a bar of glass with the button that merges the compared branch, the button of the
// menu of its strategies and what the merge does, after the symbol of what git foresees of it. The
// history's list shows the commits of the tab; the history screen places the parts.

import AppKit
import CGitDesk

@MainActor
final class CompareBar: NSObject, NSComboBoxDelegate, NSComboBoxDataSource {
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
    /// What git foresees of the merge, before what it does.
    private let mergePreview = PreviewMark()
    private var shown: Shown?
    /// The branches the field's list offers, in its order.
    private var branches: [String] = []
    /// The counts of each of `branches` against the current one, as the core words them: "2↓ 1↑".
    private var badges: [String?] = []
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
        clear = ActionButton("", identifier: "compare.clear", stands: GD_ACTION_compare_clear) {
            core.send(gd_send_compare_clear)
        }
        clear.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: GD_TEXT_end_comparison)
        clear.help = GD_TEXT_end_comparison
        clear.imagePosition = .imageOnly
        clear.isBordered = false
        clear.contentTintColor = .secondaryLabelColor
        behind = ActionButton("", identifier: "compare.behind", stands: GD_ACTION_compare_tab_behind) {}
        ahead = ActionButton("", identifier: "compare.ahead", stands: GD_ACTION_compare_tab_ahead) {}
        merge = ActionButton("", identifier: "compare.merge", stands: GD_ACTION_compare_merge) {
            core.send(gd_send_compare_merge)
        }
        strategy = ActionButton("", identifier: "compare.strategy", stands: GD_ACTION_mergeStrategyMenu_open) {
            core.send(gd_send_mergeStrategyMenu_open)
        }
        field = paneHeader([branchField, clear], spacing: 6)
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

        branchField.setAccessibilityIdentifier("compare.field")
        branchField.completes = true
        branchField.numberOfVisibleItems = 12
        branchField.usesDataSource = true
        branchField.dataSource = self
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
        strategy.setAccessibilityLabel(GD_TEXT_merge_options)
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
        let items = list(compare.branches, compare.branches_len)
        let names = items.map { text($0.name) }
        let counts = items.map { optional($0.has_badge, $0.badge) }
        if names != branches || counts != badges {
            branches = names
            badges = counts
            applying = true
            branchField.reloadData()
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
        branchField.enable(GD_ACTION_compare_branch_select, in: shown)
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
        mergePreview.show(optional(compare.has_mergePreview, compare.mergePreview))
        return comparing
    }

    /// Compares with `branch`, once, unless it is the one compared.
    private func pick(_ branch: String) {
        guard branch != compared, branch != asked, shown?.can(GD_ACTION_compare_branch_select) == true else { return }
        asked = branch
        core.send(branch, gd_send_compare_branch_select)
    }

    func comboBoxSelectionDidChange(_: Notification) {
        let index = branchField.indexOfSelectedItem
        guard !applying, index >= 0, index < branches.count else { return }
        let branch = branches[index]
        pick(branch)
        // The field takes the row it shows, counts and all: it holds the name alone.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.branchField.stringValue != branch else { return }
            self.branchField.stringValue = branch
        }
    }

    // The list of the field: a row per branch, its name and, at the trailing end in secondary text,
    // its counts against the current branch, as GitHub Desktop's row shows them; the field and its
    // completion take the name alone.

    func numberOfItems(in _: NSComboBox) -> Int {
        branches.count
    }

    func comboBox(_ box: NSComboBox, objectValueForItemAt index: Int) -> Any? {
        guard index >= 0, index < branches.count else { return nil }
        let row = NSMutableAttributedString(string: branches[index])
        if let badge = badges[index] {
            let counts = NSAttributedString(string: "\t" + badge, attributes: [
                .foregroundColor: NSColor.secondaryLabelColor,
                .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular),
            ])
            row.append(counts)
            // The counts end where the row's text ends, inside the list's margins; a name too long
            // for the row is cut in its middle.
            let style = NSMutableParagraphStyle()
            style.tabStops = [NSTextTab(textAlignment: .right, location: max(box.bounds.width - 40, 60))]
            style.lineBreakMode = .byTruncatingMiddle
            row.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: row.length))
        }
        return row
    }

    func comboBox(_: NSComboBox, indexOfItemWithStringValue string: String) -> Int {
        branches.firstIndex(of: string) ?? NSNotFound
    }

    /// As a combo box completes from a list of its own: the first name that starts with `string`.
    func comboBox(_: NSComboBox, completedString string: String) -> String? {
        branches.first { $0.hasPrefix(string) }
    }

    /// Return in the field: the name typed, which the core compares with where a branch has it.
    @objc private func entered() {
        pick(branchField.stringValue)
    }
}
