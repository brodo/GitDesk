// The dialogs, as sheets of the window, drawn by the kind of their view model (ADR 0075): a
// confirmation (`ConfirmModel`, `SwitchBranchModel`, `DeleteBranchModel`), a dialog with a form
// (`FormDialogModel`), one that picks a branch (`BranchPickModel`), the conflicts, an error and
// the about dialog. An event doesn't say which kind its view model is, so each kind lists the
// header's typed functions that read it, one per view. A dialog shows the error that led to it.

import AppKit
import CGitDesk

/// A typed function of the header that reads the view model of a view, NULL for another view.
typealias ReadModel<Model> = (UnsafePointer<gd_event>?) -> UnsafePointer<Model>?

enum Dialogs {
    static let confirmations: [ReadModel<gd_ConfirmModel>] = [
        gd_shown_RemoveRepositoryDialog, gd_shown_ConfirmRebaseForcePushDialog,
        gd_shown_AmendRequiresForcePushDialog, gd_shown_PushRejectedDialog, gd_shown_ConfirmAbortOperationDialog,
        gd_shown_ConfirmDiscardChangesDialog, gd_shown_ConfirmDiscardAllChangesDialog,
        gd_shown_ConfirmDiscardStashDialog, gd_shown_ConfirmCheckoutCommitDialog, gd_shown_ConfirmForcePushDialog,
        gd_shown_ConfirmUndoCommitDialog, gd_shown_ConfirmRemoveWorktreeDialog,
        gd_shown_ConfirmCommitFilteredChangesDialog, gd_shown_ConfirmResetToCommitDialog,
        gd_shown_ConfirmDeleteTagDialog,
    ]
    static let formDialogs: [ReadModel<gd_FormDialogModel>] = [
        gd_shown_CreateRepositoryDialog, gd_shown_AddLocalRepositoryDialog, gd_shown_CloneRepositoryDialog,
        gd_shown_RepositorySettingsDialog, gd_shown_CreateAliasDialog, gd_shown_AddWorktreeDialog,
        gd_shown_CreateBranchDialog, gd_shown_RenameBranchDialog, gd_shown_CreateTagDialog,
        gd_shown_AppSettingsDialog,
    ]
    static let branchPicks: [ReadModel<gd_BranchPickModel>] = [
        gd_shown_MergeDialog, gd_shown_RebaseDialog, gd_shown_CherryPickDialog,
    ]

    /// The sheet that draws the view of `shown`.
    static func make(_ shown: Shown, core: Core) -> Sheet {
        let event = shown.event.c
        switch shown.view {
        case GD_VIEW_ErrorDialog: return ErrorSheet(core: core)
        case GD_VIEW_AboutDialog: return AboutSheet(core: core)
        case GD_VIEW_ConflictsDialog: return ConflictsSheet(core: core)
        case GD_VIEW_SwitchBranchDialog, GD_VIEW_DeleteBranchDialog: return ConfirmSheet(core: core)
        default: break
        }
        if confirmations.contains(where: { $0(event) != nil }) { return ConfirmSheet(core: core) }
        if let read = formDialogs.first(where: { $0(event) != nil }), let form = shown.form {
            return FormSheet(core: core, read: read, fields: FormFields.of(form.form_id, core: core))
        }
        if let read = branchPicks.first(where: { $0(event) != nil }), let form = shown.form {
            return BranchPickSheet(core: core, read: read, form: form.form_id)
        }
        return UnbuiltSheet(core: core, view: shown.view)
    }
}

/// The window of a sheet. Escape runs `cancelled`.
final class SheetWindow: NSWindow {
    var cancelled: () -> Void = {}

    init(width: CGFloat) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: width, height: 10), styleMask: [.titled],
                   backing: .buffered, defer: false)
    }

    override func cancelOperation(_: Any?) {
        cancelled()
    }
}

/// What every dialog has: a title, a message, a notice, its body, the error that led to it, and
/// its buttons, Cancel and the primary one, after any others.
class DialogFrame: NSObject, Sheet {
    let window: SheetWindow
    let core: Core
    let title = label(size: 15, bold: true)
    let message = label()
    let notice = label(size: NSFont.smallSystemFontSize)
    let error = errorLabel(identifier: "dialog.error")
    let cancel: ActionButton
    let primary: ActionButton

    init(core: Core, body: [NSView], buttons: [NSView] = [], width: CGFloat = 480, cancelTitle: String = "Cancel") {
        self.core = core
        window = SheetWindow(width: width)
        cancel = ActionButton(cancelTitle, identifier: "dialog.cancel") { core.send(gd_send_dialog_cancel) }
        primary = ActionButton("", identifier: "dialog.submit") {}
        super.init()
        primary.run = { [unowned self] in submit() }
        title.setAccessibilityIdentifier("dialog.title")
        message.setAccessibilityIdentifier("dialog.message")
        notice.setAccessibilityIdentifier("dialog.notice")
        notice.textColor = .secondaryLabelColor
        for text in [title, message, notice, error] { text.preferredMaxLayoutWidth = width - 40 }
        let stack = column([title, message] + body + [notice, error, row(buttons + [NSView(), cancel, primary])],
                           spacing: 10, insets: 20)
        for part in stack.arrangedSubviews { part.widthAnchor.constraint(equalToConstant: width - 40).isActive = true }
        let content = NSView()
        stack.pin(to: content)
        content.width(width)
        window.contentView = content
        window.cancelled = { [unowned self] in if cancel.isEnabled { cancel.performClick(nil) } }
    }

    /// What the primary button sends.
    func submit() {
        core.send(gd_send_dialog_submit)
    }

    func render(_: Shown) {}

    /// Shows the words of a dialog and enables its buttons. A `destructive` primary button has
    /// the secondary style, and Cancel is the default button.
    func show(_ shown: Shown, title: String, message: String?, notice: gd_Notice?, primary: String?,
              destructive: Bool = false, canSubmit: Bool) {
        self.title.stringValue = title
        self.message.stringValue = message ?? ""
        self.message.isHidden = message?.isEmpty ?? true
        self.notice.stringValue = notice.map { text($0.text) } ?? ""
        self.notice.isHidden = notice == nil
        error.stringValue = shown.error?.cause ?? ""
        error.isHidden = shown.error == nil
        self.primary.title = primary ?? ""
        self.primary.isHidden = primary == nil
        self.primary.isEnabled = canSubmit
        self.primary.hasDestructiveAction = destructive
        self.primary.keyEquivalent = destructive ? "" : "\r"
        cancel.keyEquivalent = destructive ? "\r" : ""
        cancel.isEnabled = shown.can(GD_ACTION_dialog_cancel)
        fit()
    }

    /// Makes the sheet as tall as what it shows.
    func fit() {
        guard let content = window.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let height = content.fittingSize.height
        if window.contentLayoutRect.height != height {
            window.setContentSize(NSSize(width: content.fittingSize.width, height: height))
        }
    }
}

/// A confirmation: `ConfirmModel`, and the two that carry a choice with their submit, the
/// changes of `SwitchBranchModel` and the box of `DeleteBranchModel`. The box of
/// `RemoveRepositoryDialog` names the Trash, a word of the platform (ADR 0075).
final class ConfirmSheet: DialogFrame {
    private let choices: NSStackView
    private let box: NSButton
    /// The changes each choice stands for, in the order of the model.
    private var cases: [gd_LeaveOrBring] = []
    private var chosen = 0
    private enum Submit { case confirm, switchBranch, deleteBranch, removeRepository }
    private var submits = Submit.confirm
    private var boxShown = false

    init(core: Core) {
        let choices = column([], spacing: 4)
        let box = NSButton(checkboxWithTitle: "", target: nil, action: nil)
        box.setAccessibilityIdentifier("dialog.box")
        self.choices = choices
        self.box = box
        super.init(core: core, body: [choices, box])
    }

    override func render(_ shown: Shown) {
        let event = shown.event.c
        var confirmation: gd_Confirmation
        var notice: gd_Notice?
        choices.isHidden = true
        boxShown = false
        if let model = gd_shown_SwitchBranchDialog(event)?.pointee {
            (confirmation, notice) = (model.confirmation, optional(model.has_notice, model.notice))
            submits = .switchBranch
            showChoices(list(model.changes, model.changes_len))
        } else if let model = gd_shown_DeleteBranchDialog(event)?.pointee {
            (confirmation, notice) = (model.confirmation, optional(model.has_notice, model.notice))
            submits = .deleteBranch
            boxShown = model.remoteBranchExists != 0
            box.title = text(model.deleteRemote)
        } else if let model = Dialogs.confirmations.lazy.compactMap({ $0(event) }).first?.pointee {
            (confirmation, notice) = (model.confirmation, optional(model.has_notice, model.notice))
            submits = shown.can(GD_ACTION_repository_remove_submit) ? .removeRepository : .confirm
            boxShown = submits == .removeRepository
            box.title = "Also move this repository to the Trash"
        } else {
            return
        }
        box.isHidden = !boxShown
        let canSubmit = switch submits {
        case .confirm: shown.can(GD_ACTION_dialog_submit)
        case .switchBranch: shown.can(GD_ACTION_branch_switch_submit)
        case .deleteBranch: shown.can(GD_ACTION_branch_delete_submit)
        case .removeRepository: shown.can(GD_ACTION_repository_remove_submit)
        }
        show(shown, title: text(confirmation.title), message: text(confirmation.message), notice: notice,
             primary: text(confirmation.primary), destructive: confirmation.destructive != 0, canSubmit: canSubmit)
    }

    /// A radio button per choice, the first chosen when the dialog opens.
    private func showChoices(_ given: UnsafeBufferPointer<gd_LeaveOrBringChoice>) {
        choices.isHidden = false
        if cases.count != given.count {
            choices.arrangedSubviews.forEach { $0.removeFromSuperview() }
            for (index, _) in given.enumerated() {
                let radio = NSButton(radioButtonWithTitle: "", target: self, action: #selector(choose(_:)))
                radio.tag = index
                choices.addArrangedSubview(radio)
            }
            chosen = 0
        }
        cases = given.map(\.changes)
        for (index, choice) in given.enumerated() {
            guard let radio = choices.arrangedSubviews[index] as? NSButton else { continue }
            radio.title = text(choice.text)
            radio.state = index == chosen ? .on : .off
            radio.setAccessibilityIdentifier("choice:\(index)")
        }
    }

    @objc private func choose(_ radio: NSButton) {
        chosen = radio.tag
        for case let other as NSButton in choices.arrangedSubviews { other.state = other.tag == chosen ? .on : .off }
    }

    override func submit() {
        switch submits {
        case .confirm: core.send(gd_send_dialog_submit)
        case .switchBranch: if chosen < cases.count { core.switchBranch(cases[chosen]) }
        case .deleteBranch: core.deleteBranch(remote: boxShown ? box.state == .on : nil)
        case .removeRepository: core.removeRepository(moveToTrash: box.state == .on)
        }
    }
}

/// A dialog with a form, `FormDialogModel`: a row per field of the form, with its label, its
/// error and its hint, and the explanation beside them.
final class FormSheet: DialogFrame {
    private let read: ReadModel<gd_FormDialogModel>
    private let fields: [FormFields.Row]
    private let explanation: NSTextField

    init(core: Core, read: @escaping ReadModel<gd_FormDialogModel>, fields: [FormFields.Row]) {
        self.read = read
        self.fields = fields
        let explanation = label()
        explanation.preferredMaxLayoutWidth = 480
        explanation.textColor = .secondaryLabelColor
        explanation.setAccessibilityIdentifier("dialog.explanation")
        self.explanation = explanation
        super.init(core: core, body: fields.map(\.view) + [explanation], width: 520)
        for field in fields { field.attach(to: window) }
    }

    override func render(_ shown: Shown) {
        guard let model = read(shown.event.c)?.pointee else { return }
        let current = shown.form.map(core.includesEdits) ?? true
        for field in fields { field.render(shown, current: current) }
        let said = optional(model.has_explanation, model.explanation)
        explanation.stringValue = said ?? ""
        explanation.isHidden = said == nil
        show(shown, title: text(model.title), message: nil, notice: optional(model.has_notice, model.notice),
             primary: text(model.primary), canSubmit: shown.can(GD_ACTION_dialog_submit))
    }
}

/// A dialog that picks a branch, `BranchPickModel`: the branches to pick from, which set the
/// branch of the form, and what a submit does with the one picked. The merge dialog also picks
/// whether it merges or squashes.
final class BranchPickSheet: DialogFrame, NSTableViewDataSource, NSTableViewDelegate {
    private let read: ReadModel<gd_BranchPickModel>
    private let form: gd_form_id
    private let table: NSTableView
    private let status: NSTextField
    private let strategy: NSPopUpButton
    private let strategyLabel: NSTextField
    private var branches: [String] = []
    /// The selection of the table is being set from an event, not by the user.
    private var applying = false
    private static let strategies = [GD_MergeOrSquash_merge, GD_MergeOrSquash_squash]

    init(core: Core, read: @escaping ReadModel<gd_BranchPickModel>, form: gd_form_id) {
        self.read = read
        self.form = form
        let table = NSTableView()
        table.addTableColumn(NSTableColumn(identifier: .init("branch")))
        table.headerView = nil
        table.rowHeight = 24
        table.setAccessibilityIdentifier("dialog.branches")
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.heightAnchor.constraint(equalToConstant: 200).isActive = true
        let status = label()
        status.preferredMaxLayoutWidth = 440
        status.setAccessibilityIdentifier("dialog.status")
        status.textColor = .secondaryLabelColor
        let strategy = NSPopUpButton()
        strategy.setAccessibilityIdentifier("dialog.strategy")
        let strategyLabel = label(bold: true)
        (self.table, self.status, self.strategy, self.strategyLabel) = (table, status, strategy, strategyLabel)
        let merges = form == GD_FORM_MergeDialog
        super.init(core: core, body: merges ? [scroll, row([strategyLabel, strategy]), status] : [scroll, status])
        table.dataSource = self
        table.delegate = self
        strategy.addItems(withTitles: BranchPickSheet.strategies.map { text(gd_MergeOrSquash_text($0)) })
        strategy.target = self
        strategy.action = #selector(pickStrategy)
        strategyLabel.stringValue = text(gd_MergeDialog_label(GD_MergeDialog_mergeOrSquash))
    }

    /// The branch the form holds, and its error.
    private func picked(_ shown: Shown) -> (branch: String?, error: String) {
        let event = shown.event.c
        switch form {
        case GD_FORM_MergeDialog:
            return (gd_form_MergeDialog(event).flatMap { optional($0.pointee.has_branch, $0.pointee.branch) },
                    text(gd_MergeDialog_error(shown.c.form, GD_MergeDialog_branch)))
        case GD_FORM_RebaseDialog:
            return (gd_form_RebaseDialog(event).flatMap { optional($0.pointee.has_branch, $0.pointee.branch) },
                    text(gd_RebaseDialog_error(shown.c.form, GD_RebaseDialog_branch)))
        default:
            return (gd_form_CherryPickDialog(event).flatMap { optional($0.pointee.has_branch, $0.pointee.branch) },
                    text(gd_CherryPickDialog_error(shown.c.form, GD_CherryPickDialog_branch)))
        }
    }

    override func render(_ shown: Shown) {
        guard let model = read(shown.event.c)?.pointee else { return }
        branches = list(model.branches, model.branches_len).map { text($0) }
        let (branch, fieldError) = picked(shown)
        applying = true
        table.reloadData()
        if let branch, let index = branches.firstIndex(of: branch) {
            table.selectRowIndexes([index], byExtendingSelection: false)
        } else {
            table.deselectAll(nil)
        }
        applying = false
        if let fields = gd_form_MergeDialog(shown.event.c)?.pointee, fields.has_mergeOrSquash != 0 {
            strategy.selectItem(at: BranchPickSheet.strategies.firstIndex(of: fields.mergeOrSquash) ?? 0)
        }
        let said = optional(model.has_status, model.status)
        status.stringValue = [said ?? "", fieldError].filter { !$0.isEmpty }.joined(separator: "\n")
        show(shown, title: text(model.title), message: nil, notice: optional(model.has_notice, model.notice),
             primary: text(model.primary), canSubmit: shown.can(GD_ACTION_dialog_submit))
    }

    func numberOfRows(in _: NSTableView) -> Int {
        branches.count
    }

    func tableView(_: NSTableView, viewFor _: NSTableColumn?, row: Int) -> NSView? {
        let name = NSTextField(labelWithString: branches[row])
        name.setAccessibilityIdentifier("branch:\(branches[row])")
        name.translatesAutoresizingMaskIntoConstraints = false
        let cell = NSTableCellView()
        cell.addSubview(name)
        NSLayoutConstraint.activate([
            name.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
            name.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    func tableViewSelectionDidChange(_: Notification) {
        guard !applying, table.selectedRow >= 0, table.selectedRow < branches.count else { return }
        let branch = branches[table.selectedRow]
        switch form {
        case GD_FORM_MergeDialog: core.edit(form, branch, gd_edit_MergeDialog_branch)
        case GD_FORM_RebaseDialog: core.edit(form, branch, gd_edit_RebaseDialog_branch)
        default: core.edit(form, branch, gd_edit_CherryPickDialog_branch)
        }
    }

    @objc private func pickStrategy() {
        let index = strategy.indexOfSelectedItem
        guard index >= 0, index < BranchPickSheet.strategies.count else { return }
        core.edit(form, BranchPickSheet.strategies[index], gd_edit_MergeDialog_mergeOrSquash)
    }
}

/// `ConflictsDialog`: the conflicted files, each with the side to take, and the buttons that
/// give up or continue the operation.
final class ConflictsSheet: DialogFrame {
    private let files: NSStackView
    private let commandLine: ActionButton
    private let abort: ActionButton
    /// The conflicted files of the event drawn.
    private var paths: [String] = []

    init(core: Core) {
        commandLine = ActionButton(GD_TEXT_open_in_command_line, identifier: "conflicts.commandLine") {
            core.send(gd_send_conflict_openCommandLine)
        }
        commandLine.stands = GD_ACTION_conflict_openCommandLine
        abort = ActionButton("", identifier: "conflicts.abort") { core.send(gd_send_operation_abort) }
        abort.stands = GD_ACTION_operation_abort
        let files = column([], spacing: 6)
        self.files = files
        let elsewhere = label(GD_TEXT_resolve_elsewhere)
        elsewhere.textColor = .secondaryLabelColor
        super.init(core: core, body: [files, elsewhere], buttons: [commandLine, abort], width: 640,
                   cancelTitle: "Close")
    }

    override func submit() {
        core.send(gd_send_operation_continue)
    }

    override func render(_ shown: Shown) {
        guard let model = gd_shown_ConflictsDialog(shown.event.c)?.pointee else { return }
        let conflicts = model.has_conflicts != 0 ? list(model.conflicts, model.conflicts_len).map { text($0) } : []
        if conflicts != paths {
            paths = conflicts
            files.arrangedSubviews.forEach { $0.removeFromSuperview() }
            for path in conflicts { files.addArrangedSubview(fileRow(path, model)) }
        }
        for case let file as NSStackView in files.arrangedSubviews {
            for case let buttons as NSStackView in file.arrangedSubviews {
                for case let button as ActionButton in buttons.arrangedSubviews { button.enable(shown) }
            }
        }
        commandLine.enable(shown)
        abort.title = text(model.abortButton)
        abort.enable(shown)
        let next = optional(model.has_continueButton, model.continueButton)
        show(shown, title: text(model.title), message: text(model.summary),
             notice: optional(model.has_notice, model.notice), primary: next,
             canSubmit: shown.can(GD_ACTION_operation_continue))
    }

    /// A conflicted file: its path, the sides to take and the editor.
    private func fileRow(_ path: String, _ model: gd_ConflictsModel) -> NSView {
        let name = NSTextField(labelWithString: path)
        name.lineBreakMode = .byTruncatingHead
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        name.setAccessibilityIdentifier("conflict:\(path)")
        let core = self.core
        let ours = ActionButton(text(model.useOurs), identifier: "conflict.ours:\(path)") {
            core.send(path: path, gd_send_conflict_useOurs)
        }
        ours.stands = GD_ACTION_conflict_useOurs
        let theirs = ActionButton(text(model.useTheirs), identifier: "conflict.theirs:\(path)") {
            core.send(path: path, gd_send_conflict_useTheirs)
        }
        theirs.stands = GD_ACTION_conflict_useTheirs
        let editor = ActionButton(GD_TEXT_open_in_editor, identifier: "conflict.editor:\(path)") {
            core.send(path: path, gd_send_conflict_openInEditor)
        }
        editor.stands = GD_ACTION_conflict_openInEditor
        for button in [ours, theirs, editor] { button.controlSize = .small }
        return column([name, row([ours, theirs, editor], spacing: 6)], spacing: 4)
    }
}

/// `ErrorDialog`: the error that led to it.
final class ErrorSheet: DialogFrame {
    private let terminal: ActionButton

    init(core: Core) {
        terminal = ActionButton(GD_TEXT_open_in_terminal, identifier: "error.terminal") {
            core.send(gd_send_error_openInTerminal)
        }
        super.init(core: core, body: [], buttons: [terminal])
        message.isSelectable = true
        message.setAccessibilityIdentifier("error.cause")
        cancel.isHidden = true
    }

    override func render(_ shown: Shown) {
        terminal.isHidden = !shown.can(GD_ACTION_error_openInTerminal)
        show(shown, title: GD_TEXT_error_title, message: shown.error?.cause, notice: nil, primary: "OK",
             canSubmit: shown.can(GD_ACTION_dialog_submit))
        // The cause is the message here.
        error.isHidden = true
    }
}

/// `AboutDialog`: the version of the core, and checking for updates.
final class AboutSheet: DialogFrame {
    private let check: ActionButton

    init(core: Core) {
        check = ActionButton(GD_TEXT_check_for_updates, identifier: "about.check") {
            core.send(gd_send_about_checkForUpdates)
        }
        super.init(core: core, body: [], buttons: [check], cancelTitle: "Close")
    }

    override func render(_ shown: Shown) {
        check.isEnabled = shown.can(GD_ACTION_about_checkForUpdates)
        show(shown, title: GD_TEXT_about_title, message: GD_TEXT_about_version, notice: nil, primary: nil,
             canSubmit: false)
        cancel.keyEquivalent = "\r"
    }
}

/// A dialog, foldout, popover or menu this shell doesn't draw yet: it can only be closed.
final class UnbuiltSheet: DialogFrame {
    private let view: gd_view_id
    /// The send the view closes with, as the last event offers it.
    private var closing: Send?

    /// The actions a view closes with, each with its send.
    private static let closers: [(action: gd_action_id, send: Send)] = [
        (GD_ACTION_dialog_cancel, gd_send_dialog_cancel), (GD_ACTION_dismiss, gd_send_dismiss),
    ]

    init(core: Core, view: gd_view_id) {
        self.view = view
        super.init(core: core, body: [], width: 420, cancelTitle: "Close")
        cancel.isHidden = true
    }

    override func submit() {
        if let closing { core.send(closing) }
    }

    override func render(_ shown: Shown) {
        closing = UnbuiltSheet.closers.first { shown.can($0.action) }?.send
        show(shown, title: text(gd_view_name(view)), message: "This view is not built yet.", notice: nil,
             primary: "Close", canSubmit: closing != nil)
    }
}
