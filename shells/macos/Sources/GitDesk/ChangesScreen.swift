// `ChangesView`: the filter of the changed files, the files it shows with what the next commit
// includes under a header that names the branch they are on, the diff of the selected file and
// the commit form, with what amend mode amends and the button that leaves it, and by the commit
// button the button of the options of the next commit, which counts those on. Everything shown
// is of the last event, which the screen keeps and reads as the C structs it holds; a click or a
// keystroke sends an action and changes nothing here. Which files show is the core's: the screen
// lists those of the model.

import AppKit
import CGitDesk

@MainActor
final class ChangesScreen: NSObject, Screen, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    /// The list: the filter, the files and the commit form.
    private let listPane = NSView()
    private let core: Core
    /// The last event: what the tables list and which actions are offered.
    private var shown: Shown?
    /// The changed files of its view model, which it holds.
    private var changed: UnsafeBufferPointer<gd_FileChange> = list(nil, 0)
    /// The paths of the rows the table holds, in their order.
    private var rowsShown: [String] = []

    /// The text of the filter, which each keystroke sends, and the button of its options.
    private let filter = NSSearchField()
    /// The text of the filter sent last, or the model's: the field and its action each tell of a
    /// keystroke, which is sent once.
    private var filterSent = ""
    private let filterOptions: ActionButton
    /// The symbol of the button of the options while one is on, and while none is: each made once.
    private static let optionsOn = optionsSymbol("line.3.horizontal.decrease.circle.fill")
    private static let optionsOff = optionsSymbol("line.3.horizontal.decrease.circle")
    /// Why no file shows while the filter hides them all, and the button that clears it.
    private let hidesAll = label(size: NSFont.smallSystemFontSize)
    private let clearFilter: ActionButton
    private let hidesAllBox: NSStackView
    /// The count of the changed files, and at the header's trailing end the branch they are on
    /// (docs/adr/index.md#0215).
    private let filesLabel = headerLabel("changes.filesLabel")
    private let branchLabel = headerLabel("changes.branchLabel")
    /// Whether the next commit includes every file, none, or some, as the model says.
    private let includeAll = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    /// The banner of an operation that waits, and the button that shows its conflicts.
    private let banner: NSTextField = {
        let label = WidthWrappedLabel(wrappingLabelWithString: "")
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        label.isSelectable = false
        return label
    }()
    private let conflicts: ActionButton
    private let bannerBox = NSView()
    private let files = FileTable()
    private let diff: DiffPane
    private let summary: FormField
    private let details: FormTextView
    /// The summary and the description, which complete the word being typed, as the model's
    /// `completion` lists it.
    private let completing: CompletingFields
    /// The error and the hint of each field, under it, as a form's field has them: such as a
    /// summary longer than git's habit.
    private let summaryError = errorLabel(identifier: "commit.error")
    private let summaryHint = hintLabel(identifier: "commit.hint")
    private let descriptionError = errorLabel(identifier: "commit.description.error")
    private let descriptionHint = hintLabel(identifier: "commit.description.hint")
    private let commit: ActionButton
    /// The button by the commit button that opens the menu of the options of the next commit, with
    /// how many are on beside its symbol while one is.
    private let commitOptions: ActionButton
    /// The button under the description that opens the menu of the commit templates, a symbol of a
    /// document and its name (docs/adr/0292-gitdesk-keeps-commit-templates-of-its-own.md).
    private let templates: ActionButton
    /// What amend mode amends, over the form, and the button that leaves the mode.
    private let amending = NSTextField(labelWithString: "")
    private let cancelAmend: ActionButton
    private let amendRow: NSStackView
    private let lastCommit = NSTextField(labelWithString: "")
    private let undo: ActionButton
    private let lastRow: NSStackView
    /// The top of the files: under the banner while it shows, under the header otherwise.
    private var filesUnderHeader: NSLayoutConstraint!
    private var filesUnderBanner: NSLayoutConstraint!
    /// The selection of the file table is being set from an event, not by the user.
    private var applying = false

    init(core: Core) {
        self.core = core
        let form = GD_FORM_CommitMessageForm
        summary = FormField(placeholder: GD_TEXT_commit_summary, identifier: "commit.summary", pills: true) {
            core.edit(form, $0, gd_edit_CommitMessageForm_summary)
        }
        details = FormTextView(placeholder: GD_TEXT_commit_description, identifier: "commit.description") {
            core.edit(form, $0, gd_edit_CommitMessageForm_description)
        }
        commit = ActionButton("", identifier: "commit.submit", stands: GD_ACTION_commit_submit) {
            core.send(gd_send_commit_submit)
        }
        commitOptions = ActionButton("", identifier: "commit.options", stands: GD_ACTION_commitOptions_open) {
            core.send(gd_send_commitOptions_open)
        }
        templates = ActionButton(GD_TEXT_commit_templates, identifier: "commit.templates",
                                 stands: GD_ACTION_commitTemplates_open) {
            core.send(gd_send_commitTemplates_open)
        }
        filterOptions = ActionButton("", identifier: "changes.filterOptions", stands: GD_ACTION_changesFilter_open) {
            core.send(gd_send_changesFilter_open)
        }
        clearFilter = ActionButton(GD_TEXT_clear_filter, identifier: "changes.filter.clear",
                                   stands: GD_ACTION_changes_filter_clear) {
            core.send(gd_send_changes_filter_clear)
        }
        hidesAllBox = column([hidesAll, clearFilter], spacing: 8)
        undo = ActionButton(GD_TEXT_undo, identifier: "commit.undo", stands: GD_ACTION_commit_undo) {
            core.send(gd_send_commit_undo)
        }
        conflicts = ActionButton(GD_TEXT_view_conflicts_ellipsis, identifier: "banner.conflicts",
                                 stands: GD_ACTION_conflicts_view) {
            core.send(gd_send_conflicts_view)
        }
        lastRow = row([lastCommit, undo], spacing: 8)
        cancelAmend = ActionButton(GD_TEXT_cancel_amend, identifier: "amend.stop", stands: GD_ACTION_amend_stop) {
            core.send(gd_send_amend_stop)
        }
        amendRow = row([amending, cancelAmend], spacing: 8)
        diff = DiffPane(core: core, notice: "changes.notice")
        completing = CompletingFields(core: core, complete: gd_send_commit_complete,
                                      close: gd_send_commit_completion_close)
        super.init()
        // Tab and ⇧Tab step through the placeholders of both fields, before they move the focus; the
        // completion list takes them first while it shows.
        summary.commands = { [weak self] selector in
            self?.step(selector, from: GD_CommitMessageField_summary) ?? false
        }
        details.commands = { [weak self] selector, _ in
            self?.step(selector, from: GD_CommitMessageField_description) ?? false
        }
        completing.attach(summary, as: GD_CompletionField_summary)
        completing.attach(details, as: GD_CompletionField_description)

        files.table.dataSource = self
        files.table.delegate = self
        files.contextMenu = { [weak self] row in self?.openMenu(row) }
        files.table.keys = { [weak self] event in self?.toggleSelected(event) ?? false }
        lastCommit.setAccessibilityIdentifier("commit.last")
        amending.setAccessibilityIdentifier("commit.amending")
        for text in [lastCommit, amending] {
            text.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            text.textColor = .secondaryLabelColor
            text.lineBreakMode = .byTruncatingTail
            text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            text.setContentHuggingPriority(.init(1), for: .horizontal)
        }
        amendRow.isHidden = true
        banner.setAccessibilityIdentifier("changes.banner")
        banner.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        includeAll.allowsMixedState = true
        includeAll.target = self
        includeAll.action = #selector(toggleAll)
        includeAll.setAccessibilityIdentifier("changes.includeAll")
        filter.placeholderString = GD_TEXT_filter
        filter.sendsSearchStringImmediately = true
        filter.delegate = self
        filter.target = self
        filter.action = #selector(filterAction)
        filter.setAccessibilityIdentifier("changes.filter")
        filter.controlSize = .regular
        filterOptions.bezelStyle = .glass
        filterOptions.imagePosition = .imageOnly
        filterOptions.help = GD_TEXT_filter_options_help
        showOptions(on: false)
        hidesAll.alignment = .center
        hidesAll.textColor = .secondaryLabelColor
        hidesAll.setAccessibilityIdentifier("changes.filterHidesAll")
        clearFilter.controlSize = .small
        hidesAllBox.alignment = .centerX
        hidesAllBox.isHidden = true
        // The fields that show their names as placeholders alone are named by them for VoiceOver.
        filter.setAccessibilityLabel(GD_TEXT_filter)
        summary.field.setAccessibilityLabel(GD_TEXT_commit_summary)
        details.text.setAccessibilityLabel(GD_TEXT_commit_description)
        summary.field.controlSize = .large
        summary.field.font = .systemFont(ofSize: NSFont.systemFontSize)
        commit.bezelStyle = .glass
        commit.tintProminence = .primary
        commit.controlSize = .large
        commit.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        commit.setContentHuggingPriority(.init(1), for: .horizontal)
        commitOptions.bezelStyle = .glass
        commitOptions.controlSize = .large
        commitOptions.image = NSImage(systemSymbolName: "ellipsis.circle",
                                      accessibilityDescription: GD_TEXT_commit_options_help)
        commitOptions.help = GD_TEXT_commit_options_help
        commitOptions.setContentHuggingPriority(.required, for: .horizontal)
        commitOptions.setContentCompressionResistancePriority(.required, for: .horizontal)
        showCommitOptions(nil)
        templates.bezelStyle = .glass
        templates.controlSize = .small
        templates.image = NSImage(systemSymbolName: "doc.text", accessibilityDescription: nil)
        templates.imagePosition = .imageLeading
        templates.help = GD_TEXT_commit_templates_help
        for button in [undo, cancelAmend] {
            button.bezelStyle = .glass
            button.controlSize = .small
        }
        conflicts.controlSize = .small
        for said in [summaryError, summaryHint, descriptionError, descriptionHint] { said.isHidden = true }

        // The banner: a tinted box under the header, with what waits and the button to the conflicts.
        let bannerFill = Fill(NSColor.systemOrange.withAlphaComponent(0.14), radius: Metrics.radius)
        let warning = symbol("exclamationmark.triangle.fill", size: 13, color: .systemOrange)
        // The text takes the width the box leaves it, and the box is as high as its text and button:
        // each is said, so that one text has one height.
        let bannerWords = column([banner, conflicts], spacing: 6)
        let bannerStack = row([warning, bannerWords], spacing: 8)
        bannerStack.alignment = .centerY
        bannerStack.distribution = .fill
        banner.widthAnchor.constraint(equalTo: bannerWords.widthAnchor).isActive = true
        bannerWords.setHuggingPriority(.init(1), for: .horizontal)
        for way in [NSLayoutConstraint.Orientation.horizontal, .vertical] {
            warning.setContentHuggingPriority(.required, for: way)
        }
        bannerWords.setHuggingPriority(.required, for: .vertical)
        bannerWords.bottomAnchor.constraint(equalTo: bannerStack.bottomAnchor, constant: -10).isActive = true
        bannerStack.edgeInsets = NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
        bannerFill.pin(to: bannerBox)
        bannerStack.pin(to: bannerBox)

        // The list: the header and the files, which run under the commit form, a bar of glass.
        let left = listPane
        // The checkbox that includes every file stands over those of the files.
        let header = paneHeader([includeAll, filesLabel, branchLabel], spacing: 8, leading: 20)
        // The count takes the room between them; the branch's name keeps its end where it is cut.
        filesLabel.setContentHuggingPriority(.init(1), for: .horizontal)
        branchLabel.alignment = .right
        branchLabel.lineBreakMode = .byTruncatingMiddle
        branchLabel.setContentCompressionResistancePriority(.init(NSLayoutConstraint.Priority.defaultLow.rawValue - 1),
                                                            for: .horizontal)
        // The filter over the files: its field, and the button of its options.
        let filterBar = row([filter, filterOptions], spacing: 6)
        filterBar.edgeInsets = NSEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        filter.setContentHuggingPriority(.init(1), for: .horizontal)
        // The commit button, and by it the button of the options of the next commit.
        let commitRow = row([commit, commitOptions], spacing: 6)
        // Each field with its error and its hint under it.
        let summaryBox = column([summary.field, summaryError, summaryHint], spacing: 4)
        let descriptionBox = column([details.view, descriptionError, descriptionHint], spacing: 4)
        for box in [summaryBox, descriptionBox] {
            for part in box.arrangedSubviews { part.widthAnchor.constraint(equalTo: box.widthAnchor).isActive = true }
        }
        // The button of the templates at the leading edge under the description, as a toolbar of
        // the field, and in the room it leaves, at the trailing end, the prefixes the fields complete.
        let help = completing.helpLine(identifier: "commit.completionHelp", trailing: true)
        let templatesRow = row([templates, help], spacing: 8)
        templatesRow.alignment = .centerY
        let formBox = column([amendRow, summaryBox, descriptionBox, templatesRow, commitRow, lastRow], spacing: 8)
        for control in formBox.arrangedSubviews {
            control.widthAnchor.constraint(equalTo: formBox.widthAnchor).isActive = true
        }
        formBox.setCustomSpacing(4, after: descriptionBox)
        details.view.height(76)
        let commitBar = GlassPanel.bar(formBox)
        for part in [filterBar, header, bannerBox, files.scroll, hidesAllBox, commitBar] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            left.addSubview(part)
        }
        files.scroll.automaticallyAdjustsContentInsets = false
        NSLayoutConstraint.activate([
            filterBar.topAnchor.constraint(equalTo: left.safeAreaLayoutGuide.topAnchor, constant: 8),
            filterBar.leadingAnchor.constraint(equalTo: left.leadingAnchor),
            filterBar.trailingAnchor.constraint(equalTo: left.trailingAnchor),
            header.topAnchor.constraint(equalTo: filterBar.bottomAnchor, constant: 4),
            header.leadingAnchor.constraint(equalTo: left.leadingAnchor),
            hidesAllBox.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 24),
            hidesAllBox.leadingAnchor.constraint(equalTo: left.leadingAnchor, constant: 16),
            hidesAllBox.trailingAnchor.constraint(equalTo: left.trailingAnchor, constant: -16),
            header.trailingAnchor.constraint(equalTo: left.trailingAnchor),
            bannerBox.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 8),
            bannerBox.leadingAnchor.constraint(equalTo: left.leadingAnchor, constant: 8),
            bannerBox.trailingAnchor.constraint(equalTo: left.trailingAnchor, constant: -8),
            files.scroll.leadingAnchor.constraint(equalTo: left.leadingAnchor),
            files.scroll.trailingAnchor.constraint(equalTo: left.trailingAnchor),
            files.scroll.bottomAnchor.constraint(equalTo: left.bottomAnchor),
        ] + commitBar.floating(over: left))
        filesUnderHeader = files.scroll.topAnchor.constraint(equalTo: header.bottomAnchor)
        filesUnderBanner = files.scroll.topAnchor.constraint(equalTo: bannerBox.bottomAnchor, constant: 4)
        filesUnderHeader.isActive = true
        files.underBar = commitBar
    }

    var content: ScreenContent {
        .panes(list: listPane, detail: diff.view)
    }

    func render(_ shown: Shown) {
        guard let model = gd_shown_ChangesView(shown.window)?.pointee else { return }
        self.shown = shown
        changed = model.has_files != 0 ? list(model.files, model.files_len) : list(nil, 0)

        filesLabel.stringValue = text(model.filesLabel)
        let branch = optional(model.has_branchLabel, model.branchLabel)
        branchLabel.stringValue = branch ?? ""
        branchLabel.isHidden = branch == nil
        // The text the core holds, unless the field is being typed into: the core has each keystroke.
        if filter.currentEditor() == nil, filter.stringValue != text(model.filter) {
            filter.stringValue = text(model.filter)
        }
        filterSent = text(model.filter)
        filter.enable(GD_ACTION_changes_filter, in: shown)
        filterOptions.enable(shown)
        showOptions(on: model.filterOptionOn != 0)
        let hidden = optional(model.has_filterHidesAll, model.filterHidesAll)
        hidesAll.stringValue = hidden ?? ""
        hidesAllBox.isHidden = hidden == nil
        clearFilter.enable(shown)
        diff.show(notice: optional(model.has_notice, model.notice).map { text($0.text) })
        banner.stringValue = model.has_banner != 0 ? text(model.banner.text) : ""
        bannerBox.isHidden = model.has_banner == 0
        filesUnderBanner.isActive = false
        filesUnderHeader.isActive = bannerBox.isHidden
        filesUnderBanner.isActive = !bannerBox.isHidden
        conflicts.enable(shown)
        conflicts.isHidden = !shown.can(GD_ACTION_conflicts_view)

        // Rows of the same files keep their views, which show what changed of them: a reload takes
        // the rows' views out of the table until its next layout, and a click that comes meanwhile,
        // such as on a file's checkbox, reaches the table alone, which selects the row instead.
        let paths = changed.map { text($0.path) }
        applying = true
        if paths == rowsShown {
            for row in changed.indices {
                if let cell = files.table.view(atColumn: 0, row: row, makeIfNecessary: false) as? FileCell {
                    show(row, in: cell)
                }
            }
        } else {
            rowsShown = paths
            files.table.reloadData()
        }
        applying = false
        selectFromModel()
        includeAll.enable(GD_ACTION_changes_includeAll_toggle, in: shown)
        includeAll.state = ChangesScreen.state(of: model.includeAll)
        // Named by the count beside it, as GitHub Desktop's box is labelled by its count.
        includeAll.setAccessibilityLabel(filesLabel.stringValue)

        diff.render(model.diff, of: shown)

        if let form = shown.form, let fields = gd_form_CommitMessageForm(shown.window)?.pointee {
            let current = core.includesEdits(form)
            let summaryText = optional(fields.has_summary, fields.summary) ?? ""
            let descriptionText = optional(fields.has_description, fields.description) ?? ""
            summary.show(summaryText, current: current)
            details.show(descriptionText, current: current)
            // The placeholders the model names, as pills (ADR 0307).
            summary.showPills(Pill.of(list(model.summaryPlaceholders, model.summaryPlaceholders_len), in: summaryText),
                              of: summaryText)
            details.showPills(Pill.of(list(model.descriptionPlaceholders, model.descriptionPlaceholders_len),
                                      in: descriptionText), of: descriptionText)
            if current { follow(optional(model.has_selectPlaceholder, model.selectPlaceholder)) }
            for (field, error, hint) in [(GD_CommitMessageForm_summary, summaryError, summaryHint),
                                         (GD_CommitMessageForm_description, descriptionError, descriptionHint)] {
                error.stringValue = text(gd_CommitMessageForm_error(shown.formEntry, field))
                error.isHidden = error.stringValue.isEmpty
                hint.stringValue = text(gd_CommitMessageForm_hint(shown.formEntry, field))
                hint.isHidden = hint.stringValue.isEmpty
            }
        }
        completing.show(optional(model.has_completion, model.completion))
        completing.showHelp(model.completionHelp)
        commit.title = text(model.commitButton)
        commit.enable(shown)
        commitOptions.enable(shown)
        templates.enable(shown)
        showCommitOptions(optional(model.commitOptions.has_label, model.commitOptions.label))
        let amends = optional(model.has_amending, model.amending)
        amending.stringValue = amends ?? ""
        amending.isHidden = amends == nil
        cancelAmend.enable(shown)
        cancelAmend.isHidden = !shown.can(GD_ACTION_amend_stop)
        amendRow.isHidden = amends == nil && cancelAmend.isHidden
        let last = optional(model.has_lastCommit, model.lastCommit)
        lastCommit.stringValue = last ?? ""
        lastCommit.isHidden = last == nil
        undo.isHidden = !shown.can(GD_ACTION_commit_undo)
        lastRow.isHidden = last == nil && undo.isHidden
    }

    // ---- the placeholders of the message ----

    /// The pick of a template whose placeholder the form selected last: the model's selection is
    /// followed once per pick.
    private var followedPick: UInt64?

    /// Selects the placeholder the model names after a pick, with the focus in its field, the
    /// first time this pick is seen and once its field draws it.
    private func follow(_ selection: gd_PlaceholderSelection?) {
        guard let selection, selection.pick != followedPick, listPane.window != nil else { return }
        let place = Int(selection.place)
        if selection.field == GD_CommitMessageField_summary {
            let pills = summary.pills
            guard place < pills.count else { return }
            selectInSummary(pills[place])
        } else {
            let pills = details.text.pills
            guard place < pills.count else { return }
            selectInDescription(pills[place])
        }
        followedPick = selection.pick
    }

    private func selectInSummary(_ pill: Pill) {
        guard let window = summary.field.window else { return }
        if summary.field.currentEditor() == nil { window.makeFirstResponder(summary.field) }
        (summary.field.currentEditor() as? PillTextView)?.select(pill)
    }

    private func selectInDescription(_ pill: Pill) {
        guard let window = details.text.window else { return }
        window.makeFirstResponder(details.text)
        details.text.select(pill)
    }

    /// Tab selects the next placeholder after the selection, from the summary on into the
    /// description, and ⇧Tab the previous one, from the description back into the summary, as
    /// Xcode's Tab steps through its placeholders; where none is left the field keeps the key.
    /// True where it took it.
    private func step(_ selector: Selector, from field: gd_CommitMessageField) -> Bool {
        let forward = selector == #selector(NSResponder.insertTab(_:))
        guard forward || selector == #selector(NSResponder.insertBacktab(_:)) else { return false }
        let inSummary = field == GD_CommitMessageField_summary
        guard let editor = inSummary ? summary.field.currentEditor() as? NSTextView : details.text else {
            return false
        }
        let here = editor.selectedRange()
        let own = inSummary ? summary.pills : details.text.pills
        let select = inSummary ? selectInSummary : selectInDescription
        if forward {
            if let next = own.first(where: { $0.range.location >= NSMaxRange(here) }) {
                select(next)
                return true
            }
            if inSummary, let first = details.text.pills.first {
                selectInDescription(first)
                return true
            }
        } else {
            if let previous = own.last(where: { NSMaxRange($0.range) <= here.location }) {
                select(previous)
                return true
            }
            if !inSummary, let last = summary.pills.last {
                selectInSummary(last)
                return true
            }
        }
        return false
    }

    // ---- the filter ----

    func anchor(for view: gd_view_id) -> NSView? {
        switch view {
        case GD_VIEW_ChangesFilterPopover: filterOptions
        case GD_VIEW_CommitOptionsMenu: commitOptions
        case GD_VIEW_CommitTemplatesMenu: templates
        default: nil
        }
    }

    /// The button of the options of the next commit shows how many are on beside its symbol, in the
    /// model's words, while one is, and is tinted meanwhile; its symbol alone while none is.
    private func showCommitOptions(_ label: String?) {
        commitOptions.title = label ?? ""
        commitOptions.imagePosition = label == nil ? .imageOnly : .imageLeading
        commitOptions.contentTintColor = label == nil ? nil : .controlAccentColor
    }

    private static func optionsSymbol(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: GD_TEXT_filter_options_help)
    }

    /// The button of the options shows whether one is on, as this screen's model says, also under
    /// the popover the button opened.
    private func showOptions(on: Bool) {
        let image = on ? ChangesScreen.optionsOn : ChangesScreen.optionsOff
        if filterOptions.image !== image { filterOptions.image = image }
        filterOptions.contentTintColor = on ? .controlAccentColor : nil
        filterOptions.setAccessibilityValue(on ? GD_TEXT_filter_options_on : GD_TEXT_filter_options_off)
    }

    /// A keystroke in the field.
    func controlTextDidChange(_: Notification) {
        sendFilter()
    }

    /// The field's action: the clear button and Escape empty the field and send it, which a
    /// keystroke does too, as the field sends its text at once (`sendsSearchStringImmediately`).
    @objc private func filterAction() {
        sendFilter()
    }

    /// Sends the text of the field, unless it was sent last or is the model's.
    private func sendFilter() {
        guard let shown, shown.can(GD_ACTION_changes_filter), filter.stringValue != filterSent else { return }
        filterSent = filter.stringValue
        core.send(filter.stringValue, gd_send_changes_filter)
    }

    // ---- the file list ----

    private static func state(of includeAll: gd_IncludeAll) -> NSControl.StateValue {
        switch includeAll {
        case GD_IncludeAll_on: .on
        case GD_IncludeAll_off: .off
        default: .mixed
        }
    }

    @objc private func toggleAll() {
        // The checkbox shows what the next event says, not what the click made of it.
        if let model = shown.flatMap({ gd_shown_ChangesView($0.window)?.pointee }) {
            includeAll.state = ChangesScreen.state(of: model.includeAll)
        }
        guard let shown, shown.can(GD_ACTION_changes_includeAll_toggle) else { return }
        core.send(gd_send_changes_includeAll_toggle)
    }

    func numberOfRows(in _: NSTableView) -> Int {
        changed.count
    }

    func tableView(_: NSTableView, viewFor _: NSTableColumn?, row: Int) -> NSView? {
        guard row < changed.count else { return nil }
        let cell = files.table.makeView(withIdentifier: FileCell.id, owner: nil) as? FileCell ?? FileCell()
        show(row, in: cell)
        return cell
    }

    /// Shows the file of `row` in `cell`, as the last event has it.
    private func show(_ row: Int, in cell: FileCell) {
        guard let shown else { return }
        let file = changed[row]
        let path = text(file.path)
        cell.show(file, canToggle: shown.can(GD_ACTION_changes_file_toggleInclude)) { [core] in
            core.send(path, gd_send_changes_file_toggleInclude)
        }
    }

    /// Selects the row of the file the model says is selected, or none.
    private func selectFromModel() {
        applying = true
        if let selected = changed.firstIndex(where: { $0.selected != 0 }) {
            files.table.selectRowIndexes([selected], byExtendingSelection: false)
        } else {
            files.table.deselectAll(nil)
        }
        applying = false
    }

    func tableViewSelectionDidChange(_: Notification) {
        guard !applying else { return }
        let row = files.table.selectedRow
        if let shown, shown.can(GD_ACTION_changes_file_select), row >= 0, row < changed.count {
            core.send(text(changed[row].path), gd_send_changes_file_select)
        } else {
            // A click on no file sends nothing: what the model selects stays selected.
            selectFromModel()
        }
    }

    /// Space with no modifier includes or leaves out the file selected, as a click on its checkbox
    /// does and as GitHub Desktop's Space does; Return stays the table's
    /// (docs/ux/macos-conventions.md, "Accessibility"). True where it took the key.
    private func toggleSelected(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard event.charactersIgnoringModifiers == " ", modifiers.isEmpty else { return false }
        let row = files.table.selectedRow
        guard let shown, row >= 0, row < changed.count else { return false }
        if shown.can(GD_ACTION_changes_file_toggleInclude) {
            core.send(text(changed[row].path), gd_send_changes_file_toggleInclude)
        }
        return true
    }

    private func openMenu(_ row: Int) {
        guard let shown, row >= 0, row < changed.count, shown.can(GD_ACTION_changes_file_contextMenu) else { return }
        core.send(text(changed[row].path), gd_send_changes_file_contextMenu)
    }
}

/// A table of files: those changed, those of a commit or of the stash. A right click asks for the
/// menu of the row under it.
@MainActor
final class FileTable: NSObject {
    let scroll = NSScrollView()
    let table = MenuTable()
    var contextMenu: (Int) -> Void = { _ in }
    /// The bar of glass the rows scroll under: the last row can scroll out from under it.
    weak var underBar: NSView? {
        didSet {
            underBar?.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(
                self, selector: #selector(inset), name: NSView.frameDidChangeNotification, object: underBar)
        }
    }

    @objc private func inset() {
        guard let bar = underBar else { return }
        scroll.contentInsets = NSEdgeInsets(top: 4, left: 0, bottom: bar.frame.height + 16, right: 0)
    }

    init(identifier: String = "changes.files") {
        super.init()
        setUpList(table, in: scroll, column: "file")
        table.tableColumns[0].resizingMask = .autoresizingMask
        table.rowHeight = 28
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.allowsMultipleSelection = false
        table.allowsEmptySelection = true
        table.setAccessibilityIdentifier(identifier)
        table.asked = { [weak self] row in self?.contextMenu(row) }
    }
}

/// A row of the file list: whether the next commit includes all of the file, some of its lines or
/// none, a checkbox named by the file's name with the inclusion's words as its help, its folder
/// and its name, and the mark of its kind.
final class FileCell: NSTableCellView {
    static let id = NSUserInterfaceItemIdentifier("file")
    private let include = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let kind = NSImageView()
    private let path = FileName()
    private var toggled: () -> Void = {}
    /// What the event says the next commit includes of the file.
    private var inclusion = NSControl.StateValue.off

    init() {
        super.init(frame: .zero)
        identifier = FileCell.id
        include.allowsMixedState = true
        include.target = self
        include.action = #selector(clicked)
        kind.setContentHuggingPriority(.required, for: .horizontal)
        let stack = row([include, path, kind], spacing: 6)
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 4, bottom: 0, right: 6)
        stack.pin(to: self)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("not used")
    }

    func show(_ file: gd_FileChange, canToggle: Bool, toggled: @escaping () -> Void) {
        let shownPath = text(file.path)
        inclusion = switch file.inclusion {
        case GD_Inclusion_all: .on
        case GD_Inclusion_some: .mixed
        default: .off
        }
        include.state = inclusion
        include.isEnabled = canToggle
        include.setAccessibilityIdentifier("include:\(shownPath)")
        // The checkbox is named by the file, and says what it is and what a click does.
        include.setAccessibilityLabel(text(file.name))
        include.toolTip = text(gd_Inclusion_text(file.inclusion))
        path.show(folder: optional(file.has_folder, file.folder), name: text(file.name), path: shownPath,
                  prefix: "file")
        KindMark.show(file.kind, in: kind)
        kind.setAccessibilityIdentifier("file.kind:\(shownPath)")
        self.toggled = toggled
    }

    @objc private func clicked() {
        // The checkbox shows what the next event says, not what the click made of it.
        include.state = inclusion
        toggled()
    }
}

/// `ChangesFilterPopover`: a box per option of the filter, with its words and its count as the
/// model has them, ticked while it is on, and the button that clears the filter while one is.
@MainActor
final class ChangesFilterView: NSObject, PopoverContent {
    let view: NSView
    private let core: Core
    private let options = column([], spacing: 6)
    private let clear: ActionButton
    /// The option of each box, in the order of the model.
    private var shownOptions: [gd_FilterOption] = []

    init(core: Core) {
        self.core = core
        view = NSView()
        clear = ActionButton(GD_TEXT_clear_filter, identifier: "changesFilter.clear",
                             stands: GD_ACTION_changes_filter_clear) {
            core.send(gd_send_changes_filter_clear)
        }
        clear.controlSize = .small
        super.init()
        column([options, clear], spacing: 12, insets: 16).pin(to: view)
        view.widthAnchor.constraint(greaterThanOrEqualToConstant: 220).isActive = true
    }

    func render(_ shown: Shown) {
        guard let model = gd_model_ChangesFilterPopover(shown.top)?.pointee else { return }
        let given = list(model.options, model.options_len)
        if shownOptions != given.map(\.option) {
            shownOptions = given.map(\.option)
            options.arrangedSubviews.forEach { $0.removeFromSuperview() }
            for choice in given {
                let option = choice.option
                let box = CheckBox(title: "", identifier: "filter:\(option.rawValue)")
                box.toggled = { [core] _ in 
                    core.send(gd_FilterOptionToggle(filterOption: option), gd_send_changesFilter_toggle)
                }
                options.addArrangedSubview(box)
            }
        }
        for (box, choice) in zip(options.arrangedSubviews.compactMap { $0 as? CheckBox }, given) {
            box.title = text(choice.title)
            box.state = choice.on != 0 ? .on : .off
            box.enable(GD_ACTION_changesFilter_toggle, in: shown)
        }
        clear.isHidden = !shown.can(GD_ACTION_changes_filter_clear)
    }
}
