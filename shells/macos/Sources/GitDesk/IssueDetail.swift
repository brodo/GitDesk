// The detail of the area Issues: the issue selected, `IssueDetails`, or what the model says while
// none is (docs/ux/macos-conventions.md, "A detail of labelled fields", "A text edited in place",
// "A text read as it was written", "Picking the values of a field", "An issue found by typing" and
// "A comment field under a text").

import AppKit
import CGitDesk

/// The issue selected, in a view that scrolls: its title, with Edit; a line of its short id, Open
/// or Closed, its workflow state with the menu that moves it (`issue.move`), its author and its
/// date; its fields in a grid, Labels, Milestone, Parent, Blocked by and Blocks, an issue named
/// there a link that sends `issue.select`, Labels and Milestone with the menu that picks their
/// values, Parent and Blocked by with the picker that finds an issue by typing (`IssuePicker`), and
/// Commits, the commits related to it, each summary a link that sends `issue.commit.select`; its
/// description, under its heading with Edit, and
/// its comments, each read as it was written (`RichTextReader`), its text selectable and its links
/// sending `issue.link.open`; and the comment field, with Close Issue
/// or Reopen Issue and Comment. The title and the description are edited in place, in the form
/// `IssueForm`, with Cancel and Save. The page is drawn again only where what it shows changed, so a
/// selection of its text stays; the fields typed into stay across it. While no issue is selected,
/// the model's placeholder in the middle of the pane, with New Issue… in a repository with none.
@MainActor
final class IssueDetailView {
    let view = NSView()
    private let core: Core
    /// The notice, which shows while the model has one.
    private let notice = NoticeBox(identifier: "issues.notice")
    private let scroll = NSScrollView()
    private let page: NSStackView
    private let placeholder = label()
    private let placeholderView: NSView
    private let newIssue: ActionButton
    /// What is drawn, as the event said it: an event that says the same draws nothing again.
    private var drawn: Details?
    /// The event drawn last, which offers the actions of a link clicked.
    private var shown: Shown?
    /// The links drawn, which each event enables.
    private var links: [LinkButton] = []
    /// The commits drawn, each a link, which each event enables.
    private var commitLinks: [LinkButton] = []
    /// The description and the comments as read, whose chips each event offers.
    private var readers: [RichTextReader] = []
    /// The menus of the fields drawn, each with the action it sends.
    private var pickers: [(PickButton, gd_action_id)] = []
    /// Parent's and Blocked by's buttons and the pickers of issues they open, made once: a pick
    /// draws the page again, and the popover stays open under its button.
    private let parentButton = PopoverButton(identifier: "issue.parent.pick", image: "chevron.down")
    private let blockerButton = PopoverButton(identifier: "issue.blockedBy.pick", image: "chevron.down")
    private lazy var parentPicker = IssuePicker(
        name: "issue.parent", label: GD_TEXT_parent_issue,
        placeholder: text(gd_IssueForm_placeholder(GD_IssueForm_parentSearch)), holds: .one,
        typed: { [core] in core.edit(GD_FORM_IssueForm, $0, gd_edit_IssueForm_parentSearch) },
        picked: { [core] id in
            core.send(gd_send_issue_parent) { text in
                gd_IssueParent(has_parent: id == nil ? 0 : 1, parent: id.map { text($0) })
            }
        })
    private lazy var blockerPicker = IssuePicker(
        name: "issue.blockedBy", label: GD_TEXT_blocked_by,
        placeholder: text(gd_IssueForm_placeholder(GD_IssueForm_blockedBySearch)), holds: .several,
        typed: { [core] in core.edit(GD_FORM_IssueForm, $0, gd_edit_IssueForm_blockedBySearch) },
        picked: { [unowned self] id in
            guard let id else { return }
            let blockers = drawn?.blockedBy.map(\.id) ?? []
            core.send(blockers: blockers.contains(id) ? blockers.filter { $0 != id } : blockers + [id])
        })

    // The title and the description edited, and the comment: fields made once, which keep what is
    // typed into them as the page is drawn again.
    private let titleField: FormField
    private let titleError = errorLabel(identifier: "issue.title.error")
    private let titleEditor: NSStackView
    private let saveTitle: ActionButton
    private let cancelTitle: ActionButton
    private let descriptionText: RichTextEditor
    private let descriptionNote: NSStackView
    private let descriptionNoteText: NSTextField = {
        let note = WidthWrappedLabel(wrappingLabelWithString: "")
        note.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        return note
    }()
    private let descriptionEditor: NSStackView
    private let saveDescription: ActionButton
    private let cancelDescription: ActionButton
    private let editTitle: ActionButton
    private let editDescription: ActionButton
    private let commentText: RichTextEditor
    private let comment: ActionButton
    private let closeIssue: ActionButton
    private let commentArea: NSStackView
    /// The description edited and the comment, which complete the word being typed, as the model's
    /// `completion` lists it.
    private let completing: CompletingFields

    /// The line of a text view's font, which the fields of several lines are measured in.
    private static let line = ceil(NSLayoutManager().defaultLineHeight(for: .systemFont(ofSize: NSFont.systemFontSize)))

    init(core: Core) {
        self.core = core
        page = column([], spacing: 12)
        page.edgeInsets = NSEdgeInsets(top: 16, left: 20, bottom: 20, right: 20)

        let form = GD_FORM_IssueForm
        titleField = FormField(placeholder: "", identifier: "issue.title.field") {
            core.edit(form, $0, gd_edit_IssueForm_title)
        }
        titleField.field.font = .systemFont(ofSize: 18, weight: .semibold)
        titleField.field.setAccessibilityLabel(text(gd_IssueForm_label(GD_IssueForm_title)))
        titleField.field.lineBreakMode = .byTruncatingTail
        titleField.field.cell?.usesSingleLineMode = true
        saveTitle = ActionButton(GD_TEXT_save, identifier: "issue.title.save", stands: GD_ACTION_issue_text_save) {
            core.send(gd_IssueTextChoice(issueText: GD_IssueText_title), gd_send_issue_text_save)
        }
        cancelTitle = ActionButton("Cancel", identifier: "issue.title.cancel", stands: GD_ACTION_issue_text_cancel) {
            core.send(gd_IssueTextChoice(issueText: GD_IssueText_title), gd_send_issue_text_cancel)
        }
        titleError.preferredMaxLayoutWidth = 400
        titleEditor = column([titleField.field, titleError, IssueDetailView.buttons([cancelTitle, saveTitle])],
                             spacing: 6)

        descriptionText = RichTextEditor(identifier: "issue.description.field") {
            core.edit(form, blocks: $0, gd_edit_IssueForm_description)
        }
        descriptionText.text.setAccessibilityLabel(text(gd_IssueForm_label(GD_IssueForm_description)))
        saveDescription = ActionButton(GD_TEXT_save, identifier: "issue.description.save",
                                       stands: GD_ACTION_issue_text_save) {
            core.send(gd_IssueTextChoice(issueText: GD_IssueText_description), gd_send_issue_text_save)
        }
        cancelDescription = ActionButton("Cancel", identifier: "issue.description.cancel",
                                         stands: GD_ACTION_issue_text_cancel) {
            core.send(gd_IssueTextChoice(issueText: GD_IssueText_description), gd_send_issue_text_cancel)
        }
        descriptionNoteText.textColor = .secondaryLabelColor
        descriptionNoteText.setAccessibilityIdentifier("issue.description.changed")
        // The note takes the width of the field under it, and wraps there.
        descriptionNoteText.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        descriptionNoteText.setContentHuggingPriority(.init(1), for: .horizontal)
        descriptionNote = row([symbol("exclamationmark.triangle.fill", color: .systemYellow), descriptionNoteText],
                              spacing: 4)
        descriptionNote.alignment = .firstBaseline
        let completing = CompletingFields(core: core, complete: gd_send_issue_complete,
                                          close: gd_send_issue_completion_close)
        self.completing = completing
        let descriptionHelp = completing.helpLine(identifier: "issue.description.completionHelp", trailing: false)
        descriptionEditor = column([descriptionNote, descriptionText.view,
                                    IssueDetailView.buttons([cancelDescription, saveDescription],
                                                            after: descriptionHelp)], spacing: 6)

        editTitle = IssueDetailView.edit("issue.title.edit") {
            core.send(gd_IssueTextChoice(issueText: GD_IssueText_title), gd_send_issue_text_edit)
        }
        editDescription = IssueDetailView.edit("issue.description.edit") {
            core.send(gd_IssueTextChoice(issueText: GD_IssueText_description), gd_send_issue_text_edit)
        }

        commentText = RichTextEditor(identifier: "issue.comment.field",
                                     placeholder: text(gd_IssueForm_placeholder(GD_IssueForm_comment))) {
            core.edit(form, blocks: $0, gd_edit_IssueForm_comment)
        }
        commentText.text.setAccessibilityLabel(text(gd_IssueForm_label(GD_IssueForm_comment)))
        comment = ActionButton(GD_TEXT_comment, identifier: "issue.comment", stands: GD_ACTION_issue_comment) {
            core.send(gd_send_issue_comment)
        }
        closeIssue = ActionButton(GD_TEXT_close_issue, identifier: "issue.close", stands: GD_ACTION_issue_close) {}
        let commentHelp = completing.helpLine(identifier: "issue.comment.completionHelp", trailing: false)
        commentArea = column([commentText.view, IssueDetailView.buttons([closeIssue, comment], after: commentHelp)],
                             spacing: 8)

        newIssue = ActionButton(GD_TEXT_new_issue_ellipsis, identifier: "issue.new", stands: GD_ACTION_issue_new_open) {
            core.send(gd_send_issue_new_open)
        }
        newIssue.controlSize = .large
        // Each field as wide as the column it stands in, which the page makes as wide as itself.
        let parts: [(NSView, NSView)] = [(titleField.field, titleEditor), (descriptionText.view, descriptionEditor),
                                         (descriptionNote, descriptionEditor), (commentText.view, commentArea)]
        for (part, column) in parts {
            part.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
        for buttons in [titleEditor, descriptionEditor, commentArea].compactMap({ $0.arrangedSubviews.last }) {
            buttons.widthAnchor.constraint(equalTo: buttons.superview!.widthAnchor).isActive = true
        }

        let document = FlippedView()
        page.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(page)
        document.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = document
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        NSLayoutConstraint.activate([
            page.topAnchor.constraint(equalTo: document.topAnchor),
            page.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            page.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            page.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
        ])
        let image = NSImageView()
        image.image = SidebarIcon.issues.image(.default)
        image.image?.size = NSSize(width: 44, height: 44)
        image.contentTintColor = .tertiaryLabelColor
        placeholder.textColor = .secondaryLabelColor
        placeholder.alignment = .center
        placeholder.setAccessibilityIdentifier("issue.placeholder")
        let middle = column([image, placeholder, newIssue], spacing: 12)
        middle.alignment = .centerX
        middle.setCustomSpacing(16, after: placeholder)
        placeholderView = NSView()
        middle.translatesAutoresizingMaskIntoConstraints = false
        placeholderView.addSubview(middle)
        NSLayoutConstraint.activate([
            middle.centerXAnchor.constraint(equalTo: placeholderView.centerXAnchor),
            middle.centerYAnchor.constraint(equalTo: placeholderView.centerYAnchor),
            middle.widthAnchor.constraint(lessThanOrEqualTo: placeholderView.widthAnchor, constant: -40),
        ])

        let stack = column([notice.view, scroll], spacing: 0)
        for part in stack.arrangedSubviews {
            part.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        scroll.setContentHuggingPriority(.init(1), for: .vertical)
        for part in [stack, placeholderView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            placeholderView.topAnchor.constraint(equalTo: scroll.topAnchor),
            placeholderView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            placeholderView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            placeholderView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        for (button, title) in [(parentButton, GD_TEXT_parent_issue), (blockerButton, GD_TEXT_blocked_by)] {
            button.setAccessibilityLabel(title)
            button.ownHelp = title
        }
        // Positioned on the pane, which stays as a pick lays the page out again.
        parentButton.opens = { [unowned self] in openPicker(parentPicker, parentButton) }
        blockerButton.opens = { [unowned self] in openPicker(blockerPicker, blockerButton) }
        keys()
    }

    /// The keys of the fields: Return saves the title and ⌘Return the description, Escape cancels
    /// either, and ⌘Return writes the comment, each as its button does while it is enabled; the
    /// description and the comment complete a word, whose list takes its keys first while it shows.
    private func keys() {
        let press: (ActionButton) -> Bool = { button in
            if button.isEnabled { button.performClick(nil) }
            return true
        }
        titleField.commands = { [unowned self] selector in
            switch selector {
            case #selector(NSResponder.insertNewline(_:)): press(saveTitle)
            case #selector(NSResponder.cancelOperation(_:)): press(cancelTitle)
            default: false
            }
        }
        descriptionText.commands = { [unowned self] selector, command in
            switch selector {
            case #selector(NSResponder.insertNewline(_:)) where command: press(saveDescription)
            case #selector(NSResponder.cancelOperation(_:)): press(cancelDescription)
            default: false
            }
        }
        commentText.commands = { [unowned self] selector, command in
            selector == #selector(NSResponder.insertNewline(_:)) && command ? press(comment) : false
        }
        completing.attach(descriptionText, as: GD_CompletionField_description)
        completing.attach(commentText, as: GD_CompletionField_comment)
    }

    /// `buttons` at the trailing end of a row, and `help` in the room they leave, at its leading end.
    private static func buttons(_ buttons: [NSButton], after help: NSView? = nil) -> NSStackView {
        let rest: NSView = help ?? NSView()
        rest.setContentHuggingPriority(.init(1), for: .horizontal)
        let buttons = row([rest] + buttons, spacing: 8)
        buttons.alignment = .centerY
        return buttons
    }

    /// A small borderless Edit, which begins an edit in place.
    private static func edit(_ identifier: String, run: @escaping () -> Void) -> ActionButton {
        let button = ActionButton(GD_TEXT_edit, identifier: identifier, stands: GD_ACTION_issue_text_edit, run: run)
        button.isBordered = false
        button.controlSize = .small
        button.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        button.contentTintColor = .controlAccentColor
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        return button
    }

    /// A view whose content starts at its top, as a page reads.
    private final class FlippedView: NSView {
        override var isFlipped: Bool { true }
    }

    /// Shows the issue of `model`, as `shown` offers its actions.
    func render(_ model: gd_IssuesModel, of shown: Shown) {
        self.shown = shown
        notice.show(optional(model.has_notice, model.notice).map { text($0.text) })
        let says = optional(model.has_placeholder, model.placeholder)
        placeholder.stringValue = says ?? ""
        placeholderView.isHidden = says == nil
        // New Issue… under "No issues yet": the repository has none, which the list says by having
        // read no row and nothing to say of a filter.
        newIssue.isHidden = !(model.has_rows != 0 && model.rows_len == 0 && model.has_empty == 0)
        newIssue.enable(shown)
        let labels = list(model.labels, model.labels_len).map { text($0.name) }
        let details = optional(model.has_issue, model.issue).map { Details($0, labels: labels) }
        let was = drawn
        if details != drawn {
            drawn = details
            // The page stays, empty under the placeholder, as the toolbar draws over a view that scrolls.
            if let details { draw(details) } else { clear() }
            if details?.id != was?.id {
                scroll.contentView.scroll(to: .zero)
                scroll.reflectScrolledClipView(scroll.contentView)
            }
        }
        for link in links { link.enable(GD_ACTION_issue_select, in: shown) }
        for link in commitLinks { link.enable(GD_ACTION_issue_commit_select, in: shown) }
        for reader in readers {
            reader.offer { kind in
                guard let action = Self.action(of: kind) else { return (false, nil) }
                return (shown.can(action), shown.why(action))
            }
        }
        for (picker, action) in pickers { picker.enable(action, in: shown) }
        parentButton.enable(GD_ACTION_issue_parent, in: shown)
        blockerButton.enable(GD_ACTION_issue_blockedBy, in: shown)
        guard let details, let issue = optional(model.has_issue, model.issue) else { return completing.show(nil) }
        showForm(of: shown, details)
        completing.show(optional(model.has_completion, model.completion))
        completing.showHelp(model.completionHelp)
        showPickers(issue, of: shown, redrawn: details != was)
        // The field of an edit that begins takes the focus.
        if details.editingTitle, was?.editingTitle != true || was?.id != details.id {
            view.window?.makeFirstResponder(titleField.field)
        }
        if details.editingDescription, was?.editingDescription != true || was?.id != details.id {
            view.window?.makeFirstResponder(descriptionText.text)
            descriptionText.text.setSelectedRange(NSRange(location: (descriptionText.text.string as NSString).length,
                                                          length: 0))
        }
    }

    /// The values of the form `IssueForm`, its title's error, and the buttons of the edits and the
    /// comment, as `shown` offers their actions.
    private func showForm(of shown: Shown, _ details: Details) {
        if let form = shown.form, let fields = gd_form_IssueForm(shown.window)?.pointee {
            let current = core.includesEdits(form)
            titleField.show(optional(fields.has_title, fields.title) ?? "", current: current)
            descriptionText.show(optional(fields.has_description, fields.description).map(RichBlock.blocks) ?? [],
                                 current: current)
            commentText.show(optional(fields.has_comment, fields.comment).map(RichBlock.blocks) ?? [], current: current)
        }
        let error = text(gd_IssueForm_error(shown.formEntry, GD_IssueForm_title))
        titleError.stringValue = error
        titleError.isHidden = error.isEmpty
        fit(descriptionText.text, in: descriptionText.box, lines: 5 ... 20)
        fit(commentText.text, in: commentText.box, lines: 3 ... 10)
        for button in [editTitle, editDescription, cancelTitle, cancelDescription, saveDescription, comment] {
            button.enable(shown)
        }
        // A title the form says is wrong is not saved: Save is dimmed with the error under the field.
        saveTitle.enable(shown)
        if !error.isEmpty { saveTitle.isEnabled = false }
        let open = details.state == GD_IssueState_open
        closeIssue.title = open ? GD_TEXT_close_issue : GD_TEXT_reopen_issue
        closeIssue.stands = open ? GD_ACTION_issue_close : GD_ACTION_issue_reopen
        closeIssue.setAccessibilityIdentifier(open ? "issue.close" : "issue.reopen")
        closeIssue.run = { [core] in core.send(open ? gd_send_issue_close : gd_send_issue_reopen) }
        closeIssue.enable(shown)
        // The prominent buttons, the most likely of their row, which no Return of the window presses,
        // tinted while enabled and drawn as any disabled button while not.
        for button in [comment, saveTitle, saveDescription] {
            let tint: NSColor? = button.isEnabled ? .controlAccentColor : nil
            if button.bezelColor != tint { button.bezelColor = tint }
        }
    }

    /// What the pickers of Parent and Blocked by list, of `issue`, and the text of their search
    /// fields, the form's; a picker open stays under its button where the page was `redrawn`.
    private func showPickers(_ issue: gd_IssueDetails, of shown: Shown, redrawn: Bool) {
        let fields = gd_form_IssueForm(shown.window)?.pointee
        let current = shown.form.map(core.includesEdits) ?? true
        parentPicker.show(issue.parentPicker, search: fields.flatMap { optional($0.has_parentSearch,
                                                                                 $0.parentSearch) } ?? "",
                          current: current)
        blockerPicker.show(issue.blockerPicker, search: fields.flatMap { optional($0.has_blockedBySearch,
                                                                                   $0.blockedBySearch) } ?? "",
                           current: current)
        guard redrawn else { return }
        view.layoutSubtreeIfNeeded()
        if parentPicker.isOpen { openPicker(parentPicker, parentButton) }
        if blockerPicker.isOpen { openPicker(blockerPicker, blockerButton) }
    }

    /// Opens `picker`, or shows it again, below the rows of the field whose button is `button`, its
    /// arrow at the button.
    private func openPicker(_ picker: IssuePicker, _ button: NSView) {
        picker.open(under: button, below: button.superview, in: view)
    }

    /// Makes `box`, which holds `text`, as tall as its text, within `lines`; past that it scrolls.
    private func fit(_ text: NSTextView, in box: NSView, lines: ClosedRange<Int>) {
        guard let layout = text.layoutManager, let container = text.textContainer else { return }
        layout.ensureLayout(for: container)
        let used = layout.usedRect(for: container).height
        let line = IssueDetailView.line
        let height = min(max(used, CGFloat(lines.lowerBound) * line), CGFloat(lines.upperBound) * line)
            + 2 * text.textContainerInset.height
        if let constraint = box.constraints.first(where: { $0.identifier == "fit" }) {
            if constraint.constant != height { constraint.constant = height }
        } else {
            let constraint = box.heightAnchor.constraint(equalToConstant: height)
            constraint.identifier = "fit"
            constraint.isActive = true
        }
    }

    private func clear() {
        page.arrangedSubviews.forEach { $0.removeFromSuperview() }
        links = []
        commitLinks = []
        readers = []
        pickers = []
    }

    /// Lays the page out anew for `issue`.
    private func draw(_ issue: Details) {
        clear()
        let titleRow: NSView
        if issue.editingTitle {
            titleRow = titleEditor
        } else {
            let title = prose(issue.title, size: 18, weight: .semibold, id: "issue.title")
            title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            let line = row([title, editTitle], spacing: 8)
            line.alignment = .firstBaseline
            titleRow = line
        }
        page.addArrangedSubview(titleRow)

        // The line under the title: each of its items a label of its own.
        let shortId = small(issue.shortId, mono: true, id: "issue.shortId")
        var meta: [NSView] = [row([symbol("number", size: 11), shortId], spacing: 3)]
        if let forgeIds = issue.forgeIds {
            meta.append(small(forgeIds, mono: true, id: "issue.forgeIds"))
        }
        meta.append(stateBadge(issue.state))
        // Its workflow state, followed by the menu that moves it to another, as Milestone is.
        var workflow: [NSView] = []
        if let name = issue.workflow {
            workflow.append(small(name, id: "issue.workflow"))
        }
        if !issue.workflowStates.isEmpty {
            workflow.append(picker("workflow", GD_TEXT_move_to, GD_ACTION_issue_move, none: false,
                                   picks: issue.workflowStates) { [core] picked in
                    if let picked { issue.moves[picked]?.send(core) }
                })
        }
        if !workflow.isEmpty {
            let state = row(workflow, spacing: 4)
            state.alignment = .firstBaseline
            meta.append(state)
        }
        let author = small(issue.author, weight: .semibold, id: "issue.author")
        let date = small(issue.date, id: "issue.date")
        meta.append(row([symbol("person", size: 11), author], spacing: 4))
        meta.append(row([symbol("clock", size: 11), date], spacing: 4))
        let line = leading(meta, spacing: 12)
        page.addArrangedSubview(line)
        var wide: [NSView] = [titleRow, line]

        // The fields, each label at the trailing side of its column, and each value followed by the
        // menu that picks it; Blocks, which is not picked here, is left out where it names none.
        let labels = row(issue.labels.map { name in
            let badge = Badge(name, tint: .systemGray)
            badge.text.setAccessibilityIdentifier("issue.label:\(name)")
            return badge
        }, spacing: 4)
        var fields: [(String, String, [NSView])] = []
        let labelPicker = picker("labels", GD_TEXT_labels, GD_ACTION_issue_labels, none: false,
                                 picks: issue.labelPicks) { [core] picked in
            core.send(labels: issue.labelPicks.enumerated().compactMap { place, pick in
                (place == picked ? !pick.checked : pick.checked) ? UInt32(place) : nil
            })
        }
        fields.append(("labels", GD_TEXT_labels, [labels, labelPicker]))
        var milestone: [NSView] = []
        if let name = issue.milestone {
            let label = NSTextField(labelWithString: name)
            label.isSelectable = true
            label.setAccessibilityIdentifier("issue.milestone")
            milestone.append(label)
        }
        milestone.append(picker("milestone", GD_TEXT_milestone, GD_ACTION_issue_milestone, none: true,
                                picks: issue.milestones) { [core] picked in
                let id = picked.map { issue.milestones[$0].value }
                core.send(gd_send_issue_milestone) { text in
                    gd_IssueMilestone(has_milestone: id == nil ? 0 : 1, milestone: id.map { text($0) })
                }
            })
        fields.append(("milestone", GD_TEXT_milestone, milestone))
        let parent = issue.parent.map { [linkRow($0, field: "parent")] } ?? []
        // Parent and Blocked by open the pickers that find an issue by typing.
        fields.append(("parent", GD_TEXT_parent_issue, parent + [parentButton]))
        let blockedBy: [NSView] = issue.blockedBy.isEmpty ? []
            : [column(issue.blockedBy.map { linkRow($0, field: "blockedBy") }, spacing: 4)]
        fields.append(("blockedBy", GD_TEXT_blocked_by, blockedBy + [blockerButton]))
        if !issue.blocks.isEmpty {
            fields.append(("blocks", GD_TEXT_blocks, [column(issue.blocks.map { linkRow($0, field: "blocks") },
                                                             spacing: 4)]))
        }
        // The commits related to it, left out where there are none.
        if !issue.commits.isEmpty {
            fields.append(("commits", GD_TEXT_issue_commits, [column(issue.commits.map(commitRow), spacing: 4)]))
        }
        let grid = NSGridView(views: fields.map { field in
            let label = NSTextField(labelWithString: field.1)
            label.textColor = .secondaryLabelColor
            label.setAccessibilityIdentifier("issue.\(field.0).label")
            let value = row(field.2, spacing: 6)
            // The capsules of the labels have no baseline: their chevron stands at their middle.
            value.alignment = field.0 == "labels" ? .centerY : .firstBaseline
            return [label, value]
        })
        grid.rowSpacing = 8
        grid.columnSpacing = 12
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .leading
        grid.rowAlignment = .firstBaseline
        // The capsules of the labels have no baseline: their row is centered.
        grid.row(at: 0).rowAlignment = .none
        grid.row(at: 0).yPlacement = .center
        let fieldsLine = leading([grid], spacing: 0)
        page.setCustomSpacing(16, after: line)
        page.addArrangedSubview(fieldsLine)
        wide.append(fieldsLine)

        // The description under its heading, with Edit, or edited; then the comments, as they were
        // written, and the comment field.
        let heading = NSTextField(labelWithString: text(gd_IssueForm_label(GD_IssueForm_description)))
        heading.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        heading.textColor = .secondaryLabelColor
        heading.setAccessibilityIdentifier("issue.description.heading")
        let headingLine = leading([heading, editDescription], spacing: 8)
        headingLine.alignment = .firstBaseline
        var description: [NSView] = [headingLine]
        if issue.editingDescription {
            descriptionNoteText.stringValue = issue.descriptionChanged ?? ""
            descriptionNote.isHidden = issue.descriptionChanged == nil
            if issue.descriptionChanged != nil, !issue.description.isEmpty {
                description.append(read(issue.description, of: nil, id: "issue.description"))
            }
            description.append(descriptionEditor)
        } else if !issue.description.isEmpty {
            description.append(read(issue.description, of: nil, id: "issue.description"))
        }
        let descriptionBlock = column(description, spacing: 6)
        for part in description {
            part.widthAnchor.constraint(equalTo: descriptionBlock.widthAnchor).isActive = true
        }
        var texts: [NSView] = [descriptionBlock]
        for (index, comment) in issue.comments.enumerated() {
            let id = "issue.comment:\(index)"
            let author = small(comment.author, weight: .semibold, id: "\(id).author")
            let date = small(comment.date, id: "\(id).date")
            let words = read(comment.text, of: UInt32(index), id: "\(id).text")
            let block = column([row([author, date], spacing: 8), words], spacing: 6)
            words.widthAnchor.constraint(equalTo: block.widthAnchor).isActive = true
            texts.append(block)
        }
        texts.append(commentArea)
        for part in texts {
            let line = separator(vertical: false)
            page.addArrangedSubview(line)
            line.widthAnchor.constraint(equalTo: page.widthAnchor, constant: -40).isActive = true
            page.addArrangedSubview(part)
        }
        for part in wide + texts {
            part.widthAnchor.constraint(equalTo: page.widthAnchor, constant: -40).isActive = true
        }
    }

    /// The menu of the field `name`, titled `title` for VoiceOver and in its help, that sends
    /// `action` as `picked` makes it of the place of the pick, or nil for None.
    private func picker(_ name: String, _ title: String, _ action: gd_action_id, none: Bool, picks: [Pick],
                        picked: @escaping (Int?) -> Void) -> PickButton {
        let button = PickButton(identifier: "issue.\(name).pick", none: none, image: "chevron.down")
        button.setAccessibilityLabel(title)
        button.ownHelp = title
        button.show(picks)
        button.picked = picked
        pickers.append((button, action))
        return button
    }

    /// `views` in a row at the leading side of the page, the rest of its width empty: as wide as
    /// they are, and cut where the page is narrower.
    private func leading(_ views: [NSView], spacing: CGFloat) -> NSStackView {
        let rest = NSView()
        rest.setContentHuggingPriority(.init(1), for: .horizontal)
        rest.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        let line = row(views + [rest], spacing: spacing)
        line.distribution = .fill
        return line
    }

    /// An issue named by a field: the mark of Open or Closed, its short id, and its title as a link.
    private func linkRow(_ link: Link, field: String) -> NSView {
        let named = link.shortId
        let id = "issue.\(field):\(named)"
        let state = text(gd_IssueState_text(link.state))
        let mark = symbol(link.state == GD_IssueState_open ? "circle" : "checkmark.circle", size: 11)
        mark.setAccessibilityElement(true)
        mark.setAccessibilityLabel(state)
        mark.toolTip = state
        mark.setAccessibilityIdentifier("\(id).state")
        let shortId = small(link.shortId, mono: true, id: "\(id).shortId")
        let target = link.id
        let button = LinkButton(link.title, identifier: id) { [core] in
            core.send(target, gd_send_issue_select)
        }
        links.append(button)
        let line = row([mark, shortId, button], spacing: 6)
        line.alignment = .firstBaseline
        return line
    }

    /// A commit related to the issue: its short sha, "Fixed by" before the one the issue was closed
    /// with, its summary as a link that selects it in the history, and its author and date.
    private func commitRow(_ commit: RelatedCommit) -> NSView {
        let target = commit.sha
        let id = "issue.commit:\(target)"
        var parts: [NSView] = [small(commit.shortSha, mono: true, id: "\(id).sha")]
        if commit.fixes {
            parts.append(small(GD_TEXT_fixed_by, weight: .semibold, id: "\(id).fixes"))
        }
        let button = LinkButton(commit.summary, identifier: id) { [core] in
            core.send(target, gd_send_issue_commit_select)
        }
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        commitLinks.append(button)
        parts.append(button)
        if !commit.author.isEmpty {
            parts.append(small(commit.author, id: "\(id).author"))
            parts.append(small(commit.date, id: "\(id).date"))
        }
        let line = row(parts, spacing: 6)
        line.alignment = .firstBaseline
        return line
    }

    /// Open or Closed on a capsule tinted green or purple, the word beside the color.
    private func stateBadge(_ state: gd_IssueState) -> NSView {
        let tint: NSColor = state == GD_IssueState_open ? .systemGreen : .systemPurple
        let badge = Badge(text(gd_IssueState_text(state)), tint: tint)
        badge.text.setAccessibilityIdentifier("issue.state")
        return badge
    }

    /// A label of one line in small text, secondary unless `weight` stresses it, which can be
    /// selected.
    private func small(_ words: String, weight: NSFont.Weight = .regular, mono: Bool = false,
                       id: String) -> NSTextField {
        let label = NSTextField(labelWithString: words)
        let size = NSFont.smallSystemFontSize
        label.font = mono ? .monospacedSystemFont(ofSize: size, weight: weight)
            : .systemFont(ofSize: size, weight: weight)
        label.textColor = weight == .regular ? .secondaryLabelColor : .labelColor
        label.lineBreakMode = .byTruncatingTail
        label.isSelectable = true
        label.setContentHuggingPriority(.required, for: .horizontal)
        label.setAccessibilityIdentifier(id)
        return label
    }

    /// The title, which wraps at the page's width and can be selected.
    private func prose(_ words: String, size: CGFloat, weight: NSFont.Weight, id: String) -> NSTextField {
        let label = WidthWrappedLabel(wrappingLabelWithString: words)
        label.font = .systemFont(ofSize: size, weight: weight)
        label.isSelectable = true
        label.setAccessibilityIdentifier(id)
        return label
    }

    /// The description, or the comment at the place `comment` of the thread, as it is read: its
    /// document drawn as the editor draws it, a link clicked sent as the event offers it.
    private func read(_ blocks: [RichBlock], of comment: UInt32?, id: String) -> NSView {
        let reader = RichTextReader(identifier: id)
        reader.show(blocks)
        reader.clicked = { [unowned self] link in
            guard let shown, shown.can(GD_ACTION_issue_link_open) else { return }
            core.send(gd_IssueLinkChoice(has_comment: comment == nil ? 0 : 1, comment: comment ?? 0, link: link),
                      gd_send_issue_link_open)
        }
        reader.referred = { [unowned self] run in
            guard let shown, let action = Self.action(of: run.reference), shown.can(action) else { return }
            switch run.reference {
            case GD_ReferenceKind_issue: core.send(run.refersTo, gd_send_issue_select)
            case GD_ReferenceKind_person:
                core.send(gd_send_history_author) { text in gd_AuthorChoice(author: text(run.refersTo)) }
            case GD_ReferenceKind_path: core.send(run.refersTo, gd_send_issue_path_show)
            default: core.send(run.refersTo, gd_send_issue_commit_select)
            }
        }
        readers.append(reader)
        return reader
    }

    /// The action a click on a reference of `kind` sends.
    private static func action(of kind: gd_ReferenceKind) -> gd_action_id? {
        switch kind {
        case GD_ReferenceKind_issue: GD_ACTION_issue_select
        case GD_ReferenceKind_person: GD_ACTION_history_author
        case GD_ReferenceKind_path: GD_ACTION_issue_path_show
        case GD_ReferenceKind_commit: GD_ACTION_issue_commit_select
        default: nil
        }
    }
}

/// A title drawn in the system's link color, with no bezel, the pointer a hand over it: a click
/// runs `run`.
final class LinkButton: NSButton {
    private var run: () -> Void = {}

    convenience init(_ title: String, identifier: String, run: @escaping () -> Void) {
        self.init(title: title, target: nil, action: nil)
        self.run = run
        target = self
        action = #selector(clicked)
        isBordered = false
        attributedTitle = NSAttributedString(string: title, attributes: [
            .foregroundColor: NSColor.linkColor,
            .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
        ])
        // Cut at its end where the page is narrower than its title.
        lineBreakMode = .byTruncatingTail
        setAccessibilityIdentifier(identifier)
    }

    @objc private func clicked() {
        run()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }
}

/// An issue the detail names, read out of the event.
private struct Link: Equatable {
    let id: String
    let shortId: String
    let title: String
    let state: gd_IssueState

    init(_ link: gd_IssueLink) {
        id = text(link.id)
        shortId = text(link.shortId)
        title = text(link.title)
        state = link.state
    }
}

/// A commit related to the issue, read out of the event.
private struct RelatedCommit: Equatable {
    let sha: String
    let shortSha: String
    let summary: String
    let author: String
    let date: String
    let fixes: Bool

    init(_ commit: gd_IssueCommitItem) {
        sha = text(commit.sha)
        shortSha = text(commit.shortSha)
        summary = text(commit.summary)
        author = text(commit.author)
        date = text(commit.date)
        fixes = commit.fixes != 0
    }
}

/// A comment, read out of the event: its text as the document of its Markdown.
private struct Comment: Equatable {
    let author: String
    let date: String
    let text: [RichBlock]
}

/// What the detail draws of `gd_IssueDetails`, read out of the event, its labels by their names,
/// and what the menus of its workflow state, Labels and Milestone offer; the pickers of Parent and Blocked by are
/// shown apart, so what is typed in them doesn't draw the page again.
private struct Details: Equatable {
    let id: String
    let shortId: String
    let forgeIds: String?
    let title: String
    let state: gd_IssueState
    let workflow: String?
    let author: String
    let date: String
    let labels: [String]
    let milestone: String?
    let parent: Link?
    let blockedBy: [Link]
    let blocks: [Link]
    /// The description as the document of its Markdown.
    let description: [RichBlock]
    let comments: [Comment]
    let commits: [RelatedCommit]
    let editingTitle: Bool
    let editingDescription: Bool
    let descriptionChanged: String?
    /// The labels of the list, those of the issue checked, by their places.
    let labelPicks: [Pick]
    let milestones: [Pick]
    /// The columns of the board it can be moved to, the one it is in checked, and the move each
    /// sends, nil for one dimmed.
    let workflowStates: [Pick]
    let moves: [CardMove?]

    init(_ issue: gd_IssueDetails, labels names: [String]) {
        id = text(issue.id)
        shortId = text(issue.shortId)
        forgeIds = optional(issue.has_forgeIds, issue.forgeIds)
        title = text(issue.title)
        state = issue.state
        let options = list(issue.workflowStates, issue.workflowStates_len)
        workflowStates = options.map {
            Pick(id: text($0.name), value: text($0.name), title: text($0.name), checked: $0.selected != 0,
                 enabled: $0.has_move != 0)
        }
        moves = options.map { $0.has_move != 0 ? CardMove($0.move) : nil }
        // The column it is in, as the pop-up shows its choice: done work's for one that is done.
        workflow = workflowStates.first(where: \.checked)?.title ?? optional(issue.has_workflow, issue.workflow)
        author = text(issue.author)
        date = text(issue.date)
        let places = list(issue.labels, issue.labels_len).map { Int($0) }
        labels = places.compactMap { $0 < names.count ? names[$0] : nil }
        milestone = optional(issue.has_milestone, issue.milestone)
        parent = optional(issue.has_parent, issue.parent).map(Link.init)
        blockedBy = list(issue.blockedBy, issue.blockedBy_len).map(Link.init)
        blocks = list(issue.blocks, issue.blocks_len).map(Link.init)
        description = RichBlock.blocks(of: issue.document)
        comments = list(issue.comments, issue.comments_len).map {
            Comment(author: text($0.author), date: text($0.date), text: RichBlock.blocks(of: $0.document))
        }
        commits = list(issue.commits, issue.commits_len).map(RelatedCommit.init)
        editingTitle = issue.editingTitle != 0
        editingDescription = issue.editingDescription != 0
        descriptionChanged = optional(issue.has_descriptionChanged, issue.descriptionChanged)
        labelPicks = names.enumerated().map { place, name in
            Pick(id: name, value: String(place), title: name, checked: places.contains(place))
        }
        milestones = list(issue.milestones, issue.milestones_len).map {
            Pick(id: text($0.name), value: text($0.id), title: text($0.name), checked: $0.selected != 0)
        }
    }
}
