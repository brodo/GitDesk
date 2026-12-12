// The fields of the forms of the dialogs that have a `FormDialogModel`, as rows a `FormSheet`
// draws: the label of each field is the form's (`gd_<Form>_label`), and so are its value, its
// error and its hint. A text field sends each keystroke as an edit; a field that holds a path
// has a button that picks a folder or a file with the platform's panel, and sends it as an edit; a field
// whose values the model offers is a combo box, which sends a choice picked as an edit too. A
// flag is a checkbox, a text of several lines a text view, and an enum a popup or radio buttons,
// each case worded by its `text`. Fields that belong together are a group. A field that applies
// only where the model says so, such as the year of a license, is hidden while it doesn't. The
// settings have a list of rows per pane, which a `SettingsPanel` draws, and each of their controls
// applies its field: a checkbox, a popup and a radio button as it changes, a text field once it is
// left or Return is pressed in it. A secret, a password or a passphrase of git's questions, is a
// secure text field.

import AppKit
import CGitDesk

@MainActor
enum FormFields {
    /// What the button Choose… of a field of a path picks with the platform's open panel.
    enum Chooses {
        case folder
        case file
    }

    /// A field of a form on screen.
    @MainActor
    final class Row {
        let view: NSView
        /// The text field of a row of one, which a dialog may start with the focus in.
        let input: NSTextField?
        private let render: (Shown, Bool) -> Void
        private let attach: (NSWindow) -> Void

        init(view: NSView, input: NSTextField? = nil, render: @escaping (Shown, Bool) -> Void,
             attach: @escaping (NSWindow) -> Void = { _ in }) {
            self.view = view
            self.input = input
            self.render = render
            self.attach = attach
        }

        /// Shows the field of `shown`; `current` says whether its form includes every edit sent.
        func render(_ shown: Shown, current: Bool) {
            render(shown, current)
        }

        /// The sheet the folder picker opens over.
        func attach(to window: NSWindow) {
            attach(window)
        }

        /// The row, shown only while the model says `applies`; hidden, the field keeps its value.
        func shown(while applies: @escaping (Shown) -> Bool) -> Row {
            let view = self.view
            return Row(view: view, input: input, render: { shown, current in
                view.isHidden = !applies(shown)
                self.render(shown, current)
            }, attach: attach)
        }
    }

    /// The typed functions of the header for one form, whose fields type is `Fields` and the
    /// enum of whose fields is `Field`.
    @MainActor
    struct Form<Field, Fields> {
        let id: gd_form_id
        let core: Core
        let label: (Field) -> UnsafePointer<CChar>?
        let error: (UnsafePointer<gd_form>?, Field) -> UnsafePointer<CChar>?
        let hint: (UnsafePointer<gd_form>?, Field) -> UnsafePointer<CChar>?
        let fields: (UnsafePointer<gd_window>?) -> UnsafePointer<Fields>?

        /// The label, the error and the hint of `field`, under the control. The core says when the
        /// error shows: a field that is not valid has none while it has nothing to show yet. The
        /// label names `named`, the control a person types into or picks from, else `control`, for
        /// VoiceOver, as a placeholder names nothing once typed over.
        private func row(_ name: String, _ field: Field, control: NSView, named: NSView? = nil,
                         input: NSTextField? = nil, show: @escaping (Shown, Bool) -> Void,
                         attach: @escaping (NSWindow) -> Void = { _ in }) -> Row {
            let words = GitDesk.text(label(field))
            (named ?? control).setAccessibilityLabel(words)
            let title = GitDesk.label(words)
            title.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
            let error = errorLabel(identifier: "field:\(name).error")
            let hint = hintLabel(identifier: "field:\(name).hint")
            for text in [error, hint] { text.preferredMaxLayoutWidth = DialogFrame.width - 40 }
            let view = column([title, control, error, hint], spacing: 4)
            view.setCustomSpacing(6, after: title)
            return Row(view: view, input: input, render: { shown, current in
                show(shown, current)
                error.stringValue = GitDesk.text(self.error(shown.formEntry, field))
                error.isHidden = error.stringValue.isEmpty
                hint.stringValue = GitDesk.text(self.hint(shown.formEntry, field))
                hint.isHidden = hint.stringValue.isEmpty
            }, attach: attach)
        }

        /// A text field; one of a path also has a button that `chooses` a folder or a file, which
        /// is sent as an edit, and applied in the settings. `editable` says from the model whether
        /// the field, and its button, can be edited; without it, it can. `content` tells password
        /// AutoFill what the field holds. `prefix` gives from the model the text shown before the
        /// field, the prefix the dialog puts before what is typed, such as "feature/".
        func text(_ name: String, _ field: Field, has: KeyPath<Fields, UInt8>,
                  value: KeyPath<Fields, UnsafePointer<CChar>?>, chooses: Chooses? = nil,
                  prefix: ((Shown) -> String?)? = nil,
                  editable: ((Shown) -> Bool)? = nil, content: NSTextContentType? = nil,
                  applies: gd_SettingsField? = nil, applying: (() -> Void)? = nil,
                  edit: @escaping (OpaquePointer?, UInt64, UInt64, UnsafePointer<CChar>?) -> UInt64) -> Row {
            let (id, core) = (self.id, self.core)
            let input = FormField(placeholder: "", identifier: "field:\(name)", content: content) {
                core.edit(id, $0, edit)
            }
            // A field of the settings applies once it is left or Return is pressed (ADR 0260), and
            // so does one that sends `applying` in place of a setting.
            if let setting = applies {
                input.ended = { core.send(gd_SettingsApply(field: setting), gd_send_settings_apply) }
            } else if let applying {
                input.ended = applying
            }
            input.field.controlSize = .large
            input.field.widthAnchor.constraint(greaterThanOrEqualToConstant: 300).isActive = true
            var host: NSWindow?
            let choose = ActionButton("Choose…", identifier: "field:\(name).choose") {
                guard let window = host else { return }
                let panel = NSOpenPanel()
                panel.canChooseDirectories = chooses == .folder
                panel.canChooseFiles = chooses == .file
                panel.allowsMultipleSelection = false
                panel.prompt = "Choose"
                panel.beginSheetModal(for: window) { response in
                    guard response == .OK, let url = panel.url else { return }
                    core.edit(id, url.path, edit)
                    if let setting = applies { core.send(gd_SettingsApply(field: setting), gd_send_settings_apply) }
                }
            }
            choose.controlSize = .large
            let before = GitDesk.label("")
            before.setAccessibilityIdentifier("field:\(name).prefix")
            before.setContentHuggingPriority(.required, for: .horizontal)
            let control: NSView = chooses != nil ? GitDesk.row([input.field, choose])
                : prefix != nil ? GitDesk.row([before, input.field]) : input.field
            return row(name, field, control: control, named: input.field, input: input.field, show: { shown, current in
                let fields = self.fields(shown.window)?.pointee
                input.show(fields.flatMap { optional($0[keyPath: has], $0[keyPath: value]) } ?? "", current: current)
                input.field.isEnabled = editable?(shown) ?? true
                choose.isEnabled = input.field.isEnabled
                if let prefix { before.stringValue = prefix(shown) ?? "" }
            }, attach: { host = $0 })
        }

        /// A field of a secret, a password or a passphrase: a secure text field, which hides what is
        /// typed, and whose text goes to the core as a `gd_Secret` and is kept nowhere else.
        func secret(_ name: String, _ field: Field, has: KeyPath<Fields, UInt8>, value: KeyPath<Fields, gd_Secret>,
                    content: NSTextContentType? = nil,
                    edit: @escaping (OpaquePointer?, UInt64, UInt64, UnsafePointer<gd_Secret>?) -> UInt64) -> Row {
            let (id, core) = (self.id, self.core)
            let input = FormField(placeholder: "", identifier: "field:\(name)", secure: true, content: content) {
                core.edit(id, secret: $0, edit)
            }
            input.field.controlSize = .large
            input.field.widthAnchor.constraint(greaterThanOrEqualToConstant: 300).isActive = true
            return row(name, field, control: input.field, input: input.field, show: { shown, current in
                let fields = self.fields(shown.window)?.pointee
                input.show(fields.flatMap { optional($0[keyPath: has], GitDesk.text($0[keyPath: value].text)) } ?? "",
                           current: current)
            })
        }

        /// A text field with a list of the values the model offers, `choices`: typing in it and
        /// picking one of its list are edits alike.
        func combo(_ name: String, _ field: Field, has: KeyPath<Fields, UInt8>,
                   value: KeyPath<Fields, UnsafePointer<CChar>?>, choices: @escaping (Shown) -> [String],
                   edit: @escaping (OpaquePointer?, UInt64, UInt64, UnsafePointer<CChar>?) -> UInt64) -> Row {
            let (id, core) = (self.id, self.core)
            let input = FormCombo(identifier: "field:\(name)") { core.edit(id, $0, edit) }
            input.box.controlSize = .large
            input.box.widthAnchor.constraint(greaterThanOrEqualToConstant: 300).isActive = true
            return row(name, field, control: input.box, show: { shown, current in
                input.offer(choices(shown))
                let fields = self.fields(shown.window)?.pointee
                input.show(fields.flatMap { optional($0[keyPath: has], $0[keyPath: value]) } ?? "", current: current)
            })
        }

        /// A checkbox, whose title is the label; one of the settings applies as it changes.
        func flag(_ name: String, _ field: Field, has: KeyPath<Fields, UInt8>, value: KeyPath<Fields, UInt8>,
                  editable: ((Shown) -> Bool)? = nil, applies: gd_SettingsField? = nil,
                  applying: (() -> Void)? = nil,
                  edit: @escaping (OpaquePointer?, UInt64, UInt64, UInt8) -> UInt64) -> Row {
            let (id, core) = (self.id, self.core)
            let box = CheckBox(title: GitDesk.text(label(field)), identifier: "field:\(name)")
            box.toggled = {
                core.edit(id, $0 ? 1 : 0, edit)
                if let setting = applies { core.send(gd_SettingsApply(field: setting), gd_send_settings_apply) }
                applying?()
            }
            let error = errorLabel(identifier: "field:\(name).error")
            return Row(view: column([box, error], spacing: 4), render: { shown, current in
                let fields = self.fields(shown.window)?.pointee
                let on = fields.map { $0[keyPath: has] != 0 && $0[keyPath: value] != 0 } == true
                if current { box.state = on ? .on : .off }
                if let editable { box.isEnabled = editable(shown) }
                error.stringValue = GitDesk.text(self.error(shown.formEntry, field))
                error.isHidden = error.stringValue.isEmpty
            })
        }

        /// A text of several lines: of code, such as patterns of files, in a monospaced font, or of
        /// prose, such as a commit's description, in the system's. `editable` and `applies` are a
        /// text field's. One with `placeholders` draws those the model names in its text as pills.
        func lines(_ name: String, _ field: Field, has: KeyPath<Fields, UInt8>,
                   value: KeyPath<Fields, UnsafePointer<CChar>?>, monospaced: Bool = true, height: CGFloat = 112,
                   editable: ((Shown) -> Bool)? = nil, applies: gd_SettingsField? = nil,
                   placeholders: ((Shown) -> UnsafeBufferPointer<gd_Placeholder>)? = nil,
                   edit: @escaping (OpaquePointer?, UInt64, UInt64, UnsafePointer<CChar>?) -> UInt64) -> Row {
            let (id, core) = (self.id, self.core)
            // Drawn as the text fields of the form are, which stand over and under it.
            let input = FormTextView(placeholder: "", identifier: "field:\(name)", bezeled: true) {
                core.edit(id, $0, edit)
            }
            // A text of the settings applies once it is left (ADR 0260).
            if let setting = applies {
                input.ended = { core.send(gd_SettingsApply(field: setting), gd_send_settings_apply) }
            }
            input.text.font = monospaced
                ? .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
                : .systemFont(ofSize: NSFont.systemFontSize)
            input.view.height(height)
            return row(name, field, control: input.view, named: input.text) { shown, current in
                let fields = self.fields(shown.window)?.pointee
                let shownValue = fields.flatMap { optional($0[keyPath: has], $0[keyPath: value]) } ?? ""
                input.show(shownValue, current: current)
                if let placeholders { input.showPills(Pill.of(placeholders(shown), in: shownValue), of: shownValue) }
                input.text.isEditable = editable?(shown) ?? true
            }
        }

        /// A text of several lines that is a document, an issue's text, edited as it looks in the
        /// rich text editor under its bar of format controls, `height` tall, past which it scrolls; it
        /// sends the document at each change, and ⌘Return presses the sheet's default button, as
        /// Return is the text's (docs/adr/0303-an-issues-text-is-a-document-read-from-markdown.md).
        /// It `completes` a word as its field of `CompletingFields`, showing the `completion` of the
        /// model of `shown` under its caret, and under the field the model's `help` of the prefixes.
        func document(_ name: String, _ field: Field, has: KeyPath<Fields, UInt8>,
                      document: KeyPath<Fields, gd_Document>, height: CGFloat = 140, completes: Completes,
                      edit: @escaping (OpaquePointer?, UInt64, UInt64, UnsafePointer<gd_Document>?) -> UInt64) -> Row {
            let (id, core) = (self.id, self.core)
            let input = RichTextEditor(identifier: "field:\(name)") { core.edit(id, blocks: $0, edit) }
            input.box.height(height)
            input.commands = { [weak input] selector, command in
                guard command, selector == #selector(NSResponder.insertNewline(_:)),
                      let button = input?.text.window?.defaultButtonCell?.controlView as? NSButton else { return false }
                if button.isEnabled { button.performClick(nil) }
                return true
            }
            completes.fields.attach(input, as: completes.completionField)
            let made = row(name, field, control: input.view, named: input.text) { shown, current in
                let fields = self.fields(shown.window)?.pointee
                input.show(fields.flatMap { optional($0[keyPath: has], $0[keyPath: document]) }
                    .map(RichBlock.blocks) ?? [], current: current)
                completes.fields.show(completes.completion(shown))
                if let help = completes.help(shown) { completes.fields.showHelp(help) }
            }
            // The prefixes it completes under the field, last, as the row's line of help.
            if let stack = made.view as? NSStackView {
                let help = completes.fields.helpLine(identifier: "field:\(name).completionHelp", trailing: false)
                stack.addArrangedSubview(help)
                help.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            }
            return made
        }

        /// What a text of several lines completes: its field of `CompletingFields`, the model's
        /// `completion` under its caret and its `help` of the prefixes it takes.
        typealias Completes = (fields: CompletingFields, completionField: gd_CompletionField,
                               completion: (Shown) -> gd_Completion?, help: (Shown) -> gd_CompletionHelp?)

        /// An enum, each case worded by `title`, the header's `gd_<Enum>_text`, in their order: a
        /// popup, or a radio button per case. A popup is `field:<name>`, a radio button
        /// `field:<name>:<the case's raw value>`.
        func choice<Case: RawRepresentable & Equatable & Sendable>(
            _ name: String, _ field: Field, title: (Case) -> UnsafePointer<CChar>?, radios: Bool = false,
            has: KeyPath<Fields, UInt8>, value: KeyPath<Fields, Case>, applies: gd_SettingsField? = nil,
            edit: @escaping (OpaquePointer?, UInt64, UInt64, Case) -> UInt64
        ) -> Row where Case.RawValue == UInt32 {
            let (id, core) = (self.id, self.core)
            // The cases are the values from 0 that the header words; it words no other value.
            var cases: [Case] = []
            while let next = Case(rawValue: UInt32(cases.count)), title(next) != nil { cases.append(next) }
            let picked: (Int) -> Void = { index in
                guard index >= 0, index < cases.count else { return }
                core.edit(id, cases[index], edit)
                if let setting = applies { core.send(gd_SettingsApply(field: setting), gd_send_settings_apply) }
            }
            let control: NSView
            let select: (Int?) -> Void
            if radios {
                let buttons = cases.enumerated().map { index, choice in
                    RadioButton(title: GitDesk.text(title(choice)), identifier: "field:\(name):\(choice.rawValue)") {
                        picked(index)
                    }
                }
                // The radio buttons are a group, which the field's label names.
                control = column(buttons, spacing: 6)
                control.setAccessibilityElement(true)
                control.setAccessibilityRole(.radioGroup)
                select = { index in
                    for (at, radio) in buttons.enumerated() { radio.state = at == index ? .on : .off }
                }
            } else {
                let popup = PopupButton(titles: cases.map { GitDesk.text(title($0)) }, identifier: "field:\(name)")
                popup.picked = picked
                popup.controlSize = .large
                popup.widthAnchor.constraint(greaterThanOrEqualToConstant: 220).isActive = true
                control = popup
                select = { index in popup.selectItem(at: index ?? -1) }
            }
            return row(name, field, control: control, show: { shown, current in
                guard current, let fields = self.fields(shown.window)?.pointee else { return }
                select(fields[keyPath: has] != 0 ? cases.firstIndex(of: fields[keyPath: value]) : nil)
            })
        }

        /// Several of the picks the model lists, `picks`, those of the field checked: a pull-down
        /// button titled by the names of those checked, or None. A pick checks or unchecks its
        /// item, and `edit` sends those then checked, in the model's order, as the field's edit.
        func several(_ name: String, _ field: Field, picks: @escaping (Shown) -> [Pick],
                     edit: @escaping ([Pick]) -> Void) -> Row {
            let button = PickButton(identifier: "field:\(name)", none: false)
            button.controlSize = .large
            var shown: [Pick] = []
            button.picked = { index in
                guard let index, index < shown.count else { return }
                edit(shown.indices.filter { $0 == index ? !shown[$0].checked : shown[$0].checked }.map { shown[$0] })
            }
            return fills(button, row(name, field, control: button, show: { given, _ in
                shown = picks(given)
                let names = shown.filter(\.checked).map(\.title)
                button.show(shown, title: names.isEmpty ? GD_TEXT_none : names.joined(separator: ", "))
            }))
        }

        /// `made`, its picker `control` as wide as the row, so its edges stand with the text
        /// fields' over and under it, whatever it shows: a long title is cut at its end.
        private func fills(_ control: NSPopUpButton, _ made: Row) -> Row {
            control.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            (control.cell as? NSButtonCell)?.lineBreakMode = .byTruncatingTail
            control.widthAnchor.constraint(equalTo: made.view.widthAnchor).isActive = true
            return made
        }

        /// One of the picks the model lists, `picks`, or none: a popup of None and the picks, the
        /// one checked shown. `edit` sends the one picked, or nil for None.
        func one(_ name: String, _ field: Field, picks: @escaping (Shown) -> [Pick],
                 edit: @escaping (Pick?) -> Void) -> Row {
            let popup = PopupButton(titles: [], identifier: "field:\(name)")
            popup.controlSize = .large
            var drawn: [Pick] = []
            popup.picked = { index in
                guard index >= 0, index <= drawn.count else { return }
                edit(index == 0 ? nil : drawn[index - 1])
            }
            return fills(popup, row(name, field, control: popup, show: { shown, current in
                let given = picks(shown)
                if given != drawn || popup.numberOfItems == 0 {
                    drawn = given
                    popup.removeAllItems()
                    // Items made one by one: a popup given titles keeps one item of a title.
                    let none = NSMenuItem(title: GD_TEXT_none, action: nil, keyEquivalent: "")
                    none.identifier = .init("field:\(name).none")
                    popup.menu?.addItem(none)
                    for pick in given {
                        let item = NSMenuItem(title: pick.title, action: nil, keyEquivalent: "")
                        let id = pick.id
                        item.identifier = .init("field:\(name):\(id)")
                        popup.menu?.addItem(item)
                    }
                }
                guard current else { return }
                popup.selectItem(at: (given.firstIndex(where: \.checked) ?? -1) + 1)
            }))
        }

        /// Issues found by typing (`IssuePicker`): a button drawn as a pop-up button, as wide as the
        /// row and titled by `title`, which opens the popover of what `picker` lists, its search
        /// field showing `search` of the fields and sending what is typed with `typed`, and a pick
        /// handed to `picked`, by its id or nil for None.
        func issues(_ name: String, _ field: Field, holds: IssuePicker.Holds, placeholder: String,
                    search: @escaping (Fields) -> String, title: @escaping (Shown) -> String,
                    picker: @escaping (Shown) -> gd_IssuePicker?, typed: @escaping (String) -> Void,
                    picked: @escaping (String?) -> Void) -> Row {
            let button = PopoverButton(identifier: "field:\(name)")
            button.controlSize = .large
            let issues = IssuePicker(name: "field:\(name)", label: GitDesk.text(label(field)),
                                     placeholder: placeholder, holds: holds, typed: typed, picked: picked)
            button.opens = { [unowned button] in issues.open(under: button) }
            return fills(button, row(name, field, control: button, show: { shown, current in
                button.show(title: title(shown))
                guard let model = picker(shown) else { return }
                let typed = self.fields(shown.window).map { search($0.pointee) } ?? ""
                issues.show(model, search: typed, current: current)
            }))
        }

        /// Names typed into a token field, a token at a comma or Return, each sent as the field's
        /// edit as it changes; the field shows the names the core holds while it isn't typed into.
        func tokens(_ name: String, _ field: Field, value: @escaping (Fields) -> [String],
                    edit: @escaping ([String]) -> Void) -> Row {
            let tokens = FormTokens(identifier: "field:\(name)", edited: edit)
            tokens.field.controlSize = .large
            tokens.field.widthAnchor.constraint(greaterThanOrEqualToConstant: 300).isActive = true
            return row(name, field, control: tokens.field, show: { shown, current in
                tokens.show(self.fields(shown.window).map { value($0.pointee) } ?? [], current: current)
            })
        }

        /// A program to open things with, of the choices the model lists, `items`: a popup of
        /// their names, with the mark of one the shell didn't find under its name, and the one
        /// the model says is chosen selected. Picking one sends its choice as an edit. `editable` and
        /// `applies` are a checkbox's.
        func program(_ name: String, _ field: Field, items: @escaping (Shown) -> [gd_ProgramItem],
                     editable: ((Shown) -> Bool)? = nil, applies: gd_SettingsField? = nil,
                     edit: @escaping (OpaquePointer?, UInt64, UInt64, UnsafePointer<gd_ProgramChoice>?) -> UInt64)
            -> Row {
            let (id, core) = (self.id, self.core)
            let popup = PopupButton(titles: [], identifier: "field:\(name)")
            popup.controlSize = .large
            popup.widthAnchor.constraint(greaterThanOrEqualToConstant: 220).isActive = true
            // What each item stands for, the default (nil) or a program by its id, and what it shows.
            var choices: [String?] = []
            var drawn: [[String?]] = []
            popup.picked = { index in
                guard index >= 0, index < choices.count else { return }
                let program = choices[index]
                CText.lend { text in
                    let choice = gd_ProgramChoice(
                        tag: program == nil ? GD_ProgramChoice_default : GD_ProgramChoice_program,
                        program: program.map { text($0) })
                    withUnsafePointer(to: choice) { core.edit(id, Optional($0), edit) }
                }
                if let setting = applies { core.send(gd_SettingsApply(field: setting), gd_send_settings_apply) }
            }
            return row(name, field, control: popup, show: { shown, current in
                let listed = items(shown)
                let programs: [String?] = listed.map {
                    $0.choice.tag == GD_ProgramChoice_program ? GitDesk.text($0.choice.program) : nil
                }
                let items = listed.map { (name: GitDesk.text($0.name), mark: optional($0.has_mark, $0.mark)) }
                let described = zip(programs, items).map { [$0, $1.name, $1.mark] }
                if described != drawn {
                    drawn = described
                    choices = programs
                    popup.removeAllItems()
                    for item in items {
                        let menuItem = NSMenuItem(title: item.name, action: nil, keyEquivalent: "")
                        menuItem.subtitle = item.mark
                        popup.menu?.addItem(menuItem)
                    }
                }
                if let editable { popup.isEnabled = editable(shown) }
                guard current else { return }
                popup.selectItem(at: listed.firstIndex { $0.chosen != 0 } ?? -1)
            })
        }
    }

    /// Rows that belong together, closer to each other than to the rest of the form, each as wide
    /// as the form.
    static func group(_ rows: [Row]) -> Row {
        let stack = column(rows.map(\.view), spacing: 6)
        for row in rows { row.view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        return Row(view: stack, render: { shown, current in
            for row in rows { row.render(shown, current: current) }
        }, attach: { window in
            for row in rows { row.attach(to: window) }
        })
    }

    /// A button of a form that is no field, as large as the fields: it sends `action`, enabled while
    /// offered.
    static func button(_ title: String, identifier: String, action: gd_action_id,
                       send: @escaping () -> Void) -> Row {
        let button = ActionButton(title, identifier: identifier, stands: action, run: send)
        button.controlSize = .large
        let view = row([button, NSView()])
        return Row(view: view, render: { shown, _ in button.enable(shown) })
    }

    /// The rows of the fields of `form`, in the order of its fields type.
    static func of(_ form: gd_form_id, core: Core) -> [Row] {
        switch form {
        case GD_FORM_CreateRepositoryDialog:
            let f = Form(id: form, core: core, label: gd_CreateRepositoryDialog_label,
                         error: gd_CreateRepositoryDialog_error, hint: gd_CreateRepositoryDialog_hint,
                         fields: gd_form_CreateRepositoryDialog)
            // The year applies while the license picked names one (ADR 0193).
            let namesYear: (Shown) -> Bool = { shown in
                guard let model = gd_model_as_FormDialogModel(shown.top)?.pointee else { return true }
                return optional(model.has_licenseNamesYear, model.licenseNamesYear).map { $0 != 0 } ?? true
            }
            return [
                f.text("name", GD_CreateRepositoryDialog_name, has: \.has_name, value: \.name,
                       edit: gd_edit_CreateRepositoryDialog_name),
                f.text("path", GD_CreateRepositoryDialog_path, has: \.has_path, value: \.path, chooses: .folder,
                       edit: gd_edit_CreateRepositoryDialog_path),
                f.text("description", GD_CreateRepositoryDialog_description, has: \.has_description,
                       value: \.description, edit: gd_edit_CreateRepositoryDialog_description),
                f.flag("readme", GD_CreateRepositoryDialog_readme, has: \.has_readme, value: \.readme,
                       edit: gd_edit_CreateRepositoryDialog_readme),
                f.choice("gitIgnore", GD_CreateRepositoryDialog_gitIgnore, title: gd_GitIgnore_text,
                         has: \.has_gitIgnore, value: \.gitIgnore, edit: gd_edit_CreateRepositoryDialog_gitIgnore),
                f.choice("license", GD_CreateRepositoryDialog_license, title: gd_License_text,
                         has: \.has_license, value: \.license, edit: gd_edit_CreateRepositoryDialog_license),
                f.text("year", GD_CreateRepositoryDialog_year, has: \.has_year, value: \.year,
                       edit: gd_edit_CreateRepositoryDialog_year).shown(while: namesYear),
            ]
        case GD_FORM_AddLocalRepositoryDialog:
            let f = Form(id: form, core: core, label: gd_AddLocalRepositoryDialog_label,
                         error: gd_AddLocalRepositoryDialog_error, hint: gd_AddLocalRepositoryDialog_hint,
                         fields: gd_form_AddLocalRepositoryDialog)
            return [f.text("path", GD_AddLocalRepositoryDialog_path, has: \.has_path, value: \.path, chooses: .folder,
                           edit: gd_edit_AddLocalRepositoryDialog_path)]
        case GD_FORM_CloneRepositoryDialog:
            let f = Form(id: form, core: core, label: gd_CloneRepositoryDialog_label,
                         error: gd_CloneRepositoryDialog_error, hint: gd_CloneRepositoryDialog_hint,
                         fields: gd_form_CloneRepositoryDialog)
            return [
                f.text("source", GD_CloneRepositoryDialog_source, has: \.has_source, value: \.source,
                       edit: gd_edit_CloneRepositoryDialog_source),
                f.text("path", GD_CloneRepositoryDialog_path, has: \.has_path, value: \.path, chooses: .folder,
                       edit: gd_edit_CloneRepositoryDialog_path),
            ]
        case GD_FORM_RepositorySettingsDialog:
            let f = Form(id: form, core: core, label: gd_RepositorySettingsDialog_label,
                         error: gd_RepositorySettingsDialog_error, hint: gd_RepositorySettingsDialog_hint,
                         fields: gd_form_RepositorySettingsDialog)
            // The name, the email and the signing are read-only while the model says they are not
            // the repository's own (ADR 0143).
            let identity: (Shown) -> Bool = { shown in
                guard let model = gd_model_as_FormDialogModel(shown.top)?.pointee else { return true }
                return optional(model.has_identityEditable, model.identityEditable).map { $0 != 0 } ?? true
            }
            let keys: (Shown) -> [gd_ProgramItem] = { shown in
                guard let model = gd_model_as_FormDialogModel(shown.top)?.pointee, model.has_signingKeys != 0
                else { return [] }
                return Array(list(model.signingKeys, model.signingKeys_len))
            }
            return [
                f.text("remoteUrl", GD_RepositorySettingsDialog_remoteUrl, has: \.has_remoteUrl,
                       value: \.remoteUrl, edit: gd_edit_RepositorySettingsDialog_remoteUrl),
                f.lines("ignored", GD_RepositorySettingsDialog_ignored, has: \.has_ignored, value: \.ignored,
                        edit: gd_edit_RepositorySettingsDialog_ignored),
                f.choice("gitConfig", GD_RepositorySettingsDialog_gitConfig, title: gd_GitConfigScope_text,
                         radios: true, has: \.has_gitConfig, value: \.gitConfig,
                         edit: gd_edit_RepositorySettingsDialog_gitConfig),
                f.text("name", GD_RepositorySettingsDialog_name, has: \.has_name, value: \.name,
                       editable: identity, edit: gd_edit_RepositorySettingsDialog_name),
                f.text("email", GD_RepositorySettingsDialog_email, has: \.has_email, value: \.email,
                       editable: identity, edit: gd_edit_RepositorySettingsDialog_email),
                f.flag("signCommits", GD_RepositorySettingsDialog_signCommits, has: \.has_signCommits,
                       value: \.signCommits, editable: identity, edit: gd_edit_RepositorySettingsDialog_signCommits),
                f.flag("signTags", GD_RepositorySettingsDialog_signTags, has: \.has_signTags, value: \.signTags,
                       editable: identity, edit: gd_edit_RepositorySettingsDialog_signTags),
                f.program("signingKey", GD_RepositorySettingsDialog_signingKey, items: keys, editable: identity,
                          edit: gd_edit_RepositorySettingsDialog_signingKey),
                f.text("allowedSigners", GD_RepositorySettingsDialog_allowedSigners, has: \.has_allowedSigners,
                       value: \.allowedSigners, chooses: .file, editable: identity,
                       edit: gd_edit_RepositorySettingsDialog_allowedSigners),
            ]
        // git's questions (docs/adr/0252-git-asks-for-credentials-in-a-dialog.md). The username is
        // asked for unless the URL names one, as the model says; AutoFill may fill the sign-in from
        // the person's passwords, and a passphrase or another answer is no account's.
        case GD_FORM_SignInDialog:
            let f = Form(id: form, core: core, label: gd_SignInDialog_label, error: gd_SignInDialog_error,
                         hint: gd_SignInDialog_hint, fields: gd_form_SignInDialog)
            let asksUsername: (Shown) -> Bool = { shown in
                guard let model = gd_model_as_FormDialogModel(shown.top)?.pointee else { return true }
                return optional(model.has_asksUsername, model.asksUsername).map { $0 != 0 } ?? true
            }
            return [
                f.text("username", GD_SignInDialog_username, has: \.has_username, value: \.username,
                       content: .username, edit: gd_edit_SignInDialog_username).shown(while: asksUsername),
                f.secret("password", GD_SignInDialog_password, has: \.has_password, value: \.password,
                         content: .password, edit: gd_edit_SignInDialog_password),
            ]
        case GD_FORM_PassphraseDialog:
            let f = Form(id: form, core: core, label: gd_PassphraseDialog_label, error: gd_PassphraseDialog_error,
                         hint: gd_PassphraseDialog_hint, fields: gd_form_PassphraseDialog)
            return [f.secret("passphrase", GD_PassphraseDialog_passphrase, has: \.has_passphrase, value: \.passphrase,
                             edit: gd_edit_PassphraseDialog_passphrase)]
        case GD_FORM_GitQuestionDialog:
            let f = Form(id: form, core: core, label: gd_GitQuestionDialog_label, error: gd_GitQuestionDialog_error,
                         hint: gd_GitQuestionDialog_hint, fields: gd_form_GitQuestionDialog)
            return [f.secret("answer", GD_GitQuestionDialog_answer, has: \.has_answer, value: \.answer,
                             edit: gd_edit_GitQuestionDialog_answer)]
        case GD_FORM_CreateAliasDialog:
            let f = Form(id: form, core: core, label: gd_CreateAliasDialog_label, error: gd_CreateAliasDialog_error,
                         hint: gd_CreateAliasDialog_hint, fields: gd_form_CreateAliasDialog)
            return [f.text("alias", GD_CreateAliasDialog_alias, has: \.has_alias, value: \.alias,
                           edit: gd_edit_CreateAliasDialog_alias)]
        case GD_FORM_AddWorktreeDialog:
            let f = Form(id: form, core: core, label: gd_AddWorktreeDialog_label, error: gd_AddWorktreeDialog_error,
                         hint: gd_AddWorktreeDialog_hint, fields: gd_form_AddWorktreeDialog)
            return [
                f.text("name", GD_AddWorktreeDialog_name, has: \.has_name, value: \.name,
                       edit: gd_edit_AddWorktreeDialog_name),
                f.text("path", GD_AddWorktreeDialog_path, has: \.has_path, value: \.path, chooses: .folder,
                       edit: gd_edit_AddWorktreeDialog_path),
                // The branches no worktree has checked out.
                f.combo("branch", GD_AddWorktreeDialog_branch, has: \.has_branch, value: \.branch, choices: { shown in
                    guard let model = gd_model_AddWorktreeDialog(shown.top)?.pointee, model.has_branches != 0
                    else { return [] }
                    return list(model.branches, model.branches_len).map { text($0) }
                }, edit: gd_edit_AddWorktreeDialog_branch),
            ]
        case GD_FORM_CreateBranchDialog:
            let f = Form(id: form, core: core, label: gd_CreateBranchDialog_label,
                         error: gd_CreateBranchDialog_error, hint: gd_CreateBranchDialog_hint,
                         fields: gd_form_CreateBranchDialog)
            return [f.text("name", GD_CreateBranchDialog_name, has: \.has_name, value: \.name,
                           edit: gd_edit_CreateBranchDialog_name)]
        case GD_FORM_RenameBranchDialog:
            let f = Form(id: form, core: core, label: gd_RenameBranchDialog_label,
                         error: gd_RenameBranchDialog_error, hint: gd_RenameBranchDialog_hint,
                         fields: gd_form_RenameBranchDialog)
            return [f.text("name", GD_RenameBranchDialog_name, has: \.has_name, value: \.name,
                           edit: gd_edit_RenameBranchDialog_name)]
        case GD_FORM_AddSubmoduleDialog:
            let f = Form(id: form, core: core, label: gd_AddSubmoduleDialog_label,
                         error: gd_AddSubmoduleDialog_error, hint: gd_AddSubmoduleDialog_hint,
                         fields: gd_form_AddSubmoduleDialog)
            return [
                f.text("url", GD_AddSubmoduleDialog_url, has: \.has_url, value: \.url,
                       edit: gd_edit_AddSubmoduleDialog_url),
                f.text("path", GD_AddSubmoduleDialog_path, has: \.has_path, value: \.path,
                       edit: gd_edit_AddSubmoduleDialog_path),
            ]
        case GD_FORM_AddRemoteDialog:
            let f = Form(id: form, core: core, label: gd_AddRemoteDialog_label, error: gd_AddRemoteDialog_error,
                         hint: gd_AddRemoteDialog_hint, fields: gd_form_AddRemoteDialog)
            return [
                f.text("name", GD_AddRemoteDialog_name, has: \.has_name, value: \.name,
                       edit: gd_edit_AddRemoteDialog_name),
                f.text("url", GD_AddRemoteDialog_url, has: \.has_url, value: \.url, edit: gd_edit_AddRemoteDialog_url),
            ]
        // git-flow's branches and prefixes (docs/adr/0300-branches-follow-a-workflow.md).
        case GD_FORM_GitFlowSetupDialog:
            let f = Form(id: form, core: core, label: gd_GitFlowSetupDialog_label,
                         error: gd_GitFlowSetupDialog_error, hint: gd_GitFlowSetupDialog_hint,
                         fields: gd_form_GitFlowSetupDialog)
            return [
                group([
                    f.text("production", GD_GitFlowSetupDialog_production, has: \.has_production,
                           value: \.production, edit: gd_edit_GitFlowSetupDialog_production),
                    f.text("development", GD_GitFlowSetupDialog_development, has: \.has_development,
                           value: \.development, edit: gd_edit_GitFlowSetupDialog_development),
                ]),
                group([
                    f.text("feature", GD_GitFlowSetupDialog_feature, has: \.has_feature, value: \.feature,
                           edit: gd_edit_GitFlowSetupDialog_feature),
                    f.text("bugfix", GD_GitFlowSetupDialog_bugfix, has: \.has_bugfix, value: \.bugfix,
                           edit: gd_edit_GitFlowSetupDialog_bugfix),
                    f.text("release", GD_GitFlowSetupDialog_release, has: \.has_release, value: \.release,
                           edit: gd_edit_GitFlowSetupDialog_release),
                    f.text("hotfix", GD_GitFlowSetupDialog_hotfix, has: \.has_hotfix, value: \.hotfix,
                           edit: gd_edit_GitFlowSetupDialog_hotfix),
                    f.text("versionTag", GD_GitFlowSetupDialog_versionTag, has: \.has_versionTag,
                           value: \.versionTag, edit: gd_edit_GitFlowSetupDialog_versionTag),
                ]),
            ]
        // The name of the branch a Start makes, after the prefix of its kind.
        case GD_FORM_GitFlowStartDialog:
            let f = Form(id: form, core: core, label: gd_GitFlowStartDialog_label,
                         error: gd_GitFlowStartDialog_error, hint: gd_GitFlowStartDialog_hint,
                         fields: gd_form_GitFlowStartDialog)
            return [f.text("name", GD_GitFlowStartDialog_name, has: \.has_name, value: \.name, prefix: { shown in
                guard let model = gd_model_GitFlowStartDialog(shown.top)?.pointee else { return nil }
                return optional(model.has_namePrefix, model.namePrefix)
            }, edit: gd_edit_GitFlowStartDialog_name)]
        // The tag a Finish of a release or a hotfix makes, shown while the model says it tags, and
        // whether a Finish deletes the branch it merged.
        case GD_FORM_GitFlowFinishDialog:
            let f = Form(id: form, core: core, label: gd_GitFlowFinishDialog_label,
                         error: gd_GitFlowFinishDialog_error, hint: gd_GitFlowFinishDialog_hint,
                         fields: gd_form_GitFlowFinishDialog)
            let tags: (Shown) -> Bool = { shown in
                guard let model = gd_model_as_FormDialogModel(shown.top)?.pointee else { return false }
                return optional(model.has_finishTags, model.finishTags).map { $0 != 0 } ?? false
            }
            return [
                f.text("tagName", GD_GitFlowFinishDialog_tagName, has: \.has_tagName, value: \.tagName,
                       edit: gd_edit_GitFlowFinishDialog_tagName).shown(while: tags),
                f.lines("tagMessage", GD_GitFlowFinishDialog_tagMessage, has: \.has_tagMessage,
                        value: \.tagMessage, monospaced: false, height: 64,
                        edit: gd_edit_GitFlowFinishDialog_tagMessage).shown(while: tags),
                f.flag("deleteBranch", GD_GitFlowFinishDialog_deleteBranch, has: \.has_deleteBranch,
                       value: \.deleteBranch, edit: gd_edit_GitFlowFinishDialog_deleteBranch),
            ]
        case GD_FORM_RenameRemoteDialog:
            let f = Form(id: form, core: core, label: gd_RenameRemoteDialog_label,
                         error: gd_RenameRemoteDialog_error, hint: gd_RenameRemoteDialog_hint,
                         fields: gd_form_RenameRemoteDialog)
            return [f.text("name", GD_RenameRemoteDialog_name, has: \.has_name, value: \.name,
                           edit: gd_edit_RenameRemoteDialog_name)]
        case GD_FORM_EditRemoteUrlDialog:
            let f = Form(id: form, core: core, label: gd_EditRemoteUrlDialog_label,
                         error: gd_EditRemoteUrlDialog_error, hint: gd_EditRemoteUrlDialog_hint,
                         fields: gd_form_EditRemoteUrlDialog)
            return [f.text("url", GD_EditRemoteUrlDialog_url, has: \.has_url, value: \.url,
                           edit: gd_edit_EditRemoteUrlDialog_url)]
        case GD_FORM_CreateTagDialog:
            let f = Form(id: form, core: core, label: gd_CreateTagDialog_label, error: gd_CreateTagDialog_error,
                         hint: gd_CreateTagDialog_hint, fields: gd_form_CreateTagDialog)
            return [f.text("name", GD_CreateTagDialog_name, has: \.has_name, value: \.name,
                           edit: gd_edit_CreateTagDialog_name)]
        case GD_FORM_SquashDialog:
            // The message of the squash, as a commit's: its summary, and a description of several lines.
            let f = Form(id: form, core: core, label: gd_SquashDialog_label, error: gd_SquashDialog_error,
                         hint: gd_SquashDialog_hint, fields: gd_form_SquashDialog)
            return [
                f.text("summary", GD_SquashDialog_summary, has: \.has_summary, value: \.summary,
                       edit: gd_edit_SquashDialog_summary),
                f.lines("description", GD_SquashDialog_description, has: \.has_description, value: \.description,
                        monospaced: false, edit: gd_edit_SquashDialog_description),
            ]
        case GD_FORM_EditCommitMessageDialog:
            // The commit's message, as a commit's: its summary, and a description of several lines.
            let f = Form(id: form, core: core, label: gd_EditCommitMessageDialog_label,
                         error: gd_EditCommitMessageDialog_error, hint: gd_EditCommitMessageDialog_hint,
                         fields: gd_form_EditCommitMessageDialog)
            return [
                f.text("summary", GD_EditCommitMessageDialog_summary, has: \.has_summary, value: \.summary,
                       edit: gd_edit_EditCommitMessageDialog_summary),
                f.lines("description", GD_EditCommitMessageDialog_description, has: \.has_description,
                        value: \.description, monospaced: false, edit: gd_edit_EditCommitMessageDialog_description),
            ]
        case GD_FORM_CustomToolsDialog:
            // The tool the sheet Custom Tools has selected, each field applied as it is left and the
            // box as it changes, none editable while no tool is selected; the commands in a
            // monospaced font, as code
            // (docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md).
            let f = Form(id: form, core: core, label: gd_CustomToolsDialog_label, error: gd_CustomToolsDialog_error,
                         hint: gd_CustomToolsDialog_hint, fields: gd_form_CustomToolsDialog)
            let selected: (Shown) -> Bool = { shown in
                gd_model_as_FormDialogModel(shown.top).map { $0.pointee.has_selectedCustomTool != 0 } ?? false
            }
            let applying = { (field: gd_CustomToolField) in
                { core.send(gd_CustomToolApply(toolField: field), gd_send_customTool_apply) }
            }
            let rows = [
                f.text("name", GD_CustomToolsDialog_name, has: \.has_name, value: \.name, editable: selected,
                       applying: applying(GD_CustomToolField_name), edit: gd_edit_CustomToolsDialog_name),
                f.text("diff", GD_CustomToolsDialog_diff, has: \.has_diff, value: \.diff, editable: selected,
                       applying: applying(GD_CustomToolField_diff), edit: gd_edit_CustomToolsDialog_diff),
                f.text("merge", GD_CustomToolsDialog_merge, has: \.has_merge, value: \.merge, editable: selected,
                       applying: applying(GD_CustomToolField_merge), edit: gd_edit_CustomToolsDialog_merge),
                f.flag("trustsExitCode", GD_CustomToolsDialog_trustsExitCode, has: \.has_trustsExitCode,
                       value: \.trustsExitCode, editable: selected,
                       applying: applying(GD_CustomToolField_trustsExitCode),
                       edit: gd_edit_CustomToolsDialog_trustsExitCode),
            ]
            for row in rows[1...2] {
                row.input?.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            }
            return rows
        case GD_FORM_NewIssueDialog:
            // The sheet New Issue (docs/adr/0286-issues-are-an-area-of-the-window.md): the labels
            // and the milestones its model lists, picked by their places and ids, new labels by
            // their names, and the parent and the blockers found by typing.
            let f = Form(id: form, core: core, label: gd_NewIssueDialog_label, error: gd_NewIssueDialog_error,
                         hint: gd_NewIssueDialog_hint, fields: gd_form_NewIssueDialog)
            let model: (Shown) -> gd_NewIssueModel? = { gd_model_as_NewIssueModel($0.top)?.pointee }
            let fields: (Shown) -> gd_NewIssueFields? = { gd_form_NewIssueDialog($0.window)?.pointee }
            // The blockers the form holds, as the last event drawn has them, which a pick adds to or
            // takes away from.
            var blockers: [String] = []
            let held: (Shown) -> [String] = { shown in
                fields(shown).map { $0.has_blockedBy != 0 ? list($0.blockedBy, $0.blockedBy_len).map { text($0) } : [] }
                    ?? []
            }
            let placeholder = { (field: gd_NewIssueDialog_field) in text(gd_NewIssueDialog_placeholder(field)) }
            return [
                f.text("title", GD_NewIssueDialog_title, has: \.has_title, value: \.title,
                       edit: gd_edit_NewIssueDialog_title),
                f.document("description", GD_NewIssueDialog_description, has: \.has_description,
                           document: \.description,
                           completes: (CompletingFields(core: core, complete: gd_send_issue_new_complete,
                                                        close: gd_send_issue_new_completion_close),
                                       GD_CompletionField_description,
                                       { model($0).flatMap { optional($0.has_completion, $0.completion) } },
                                       { model($0)?.completionHelp }),
                           edit: gd_edit_NewIssueDialog_description),
                f.several("labels", GD_NewIssueDialog_labels, picks: { shown in
                    list(model(shown)?.labels, model(shown)?.labels_len ?? 0).enumerated().map { place, label in
                        Pick(id: text(label.name), value: String(place), title: text(label.name),
                             checked: label.selected != 0)
                    }
                }, edit: { picked in
                    core.edit(form, numbers: picked.compactMap { UInt32($0.value) }, gd_edit_NewIssueDialog_labels)
                }),
                f.tokens("newLabels", GD_NewIssueDialog_newLabels, value: { fields in
                    fields.has_newLabels != 0 ? list(fields.newLabels, fields.newLabels_len).map { text($0) } : []
                }, edit: { core.edit(form, texts: $0, gd_edit_NewIssueDialog_newLabels) }),
                f.one("milestone", GD_NewIssueDialog_milestone, picks: { shown in
                    list(model(shown)?.milestones, model(shown)?.milestones_len ?? 0).map {
                        Pick(id: text($0.name), value: text($0.id), title: text($0.name), checked: $0.selected != 0)
                    }
                }, edit: { core.edit(form, $0?.value ?? "", gd_edit_NewIssueDialog_milestone) }),
                f.issues("parent", GD_NewIssueDialog_parent, holds: .one,
                         placeholder: placeholder(GD_NewIssueDialog_parentSearch),
                         search: { optional($0.has_parentSearch, $0.parentSearch) ?? "" }, title: { shown in
                             model(shown).flatMap { optional($0.has_parent, $0.parent) }.map { text($0.title) }
                                 ?? GD_TEXT_none
                         }, picker: { model($0)?.parentPicker },
                         typed: { core.edit(form, $0, gd_edit_NewIssueDialog_parentSearch) },
                         picked: { core.edit(form, $0 ?? "", gd_edit_NewIssueDialog_parent) }),
                f.issues("blockedBy", GD_NewIssueDialog_blockedBy, holds: .several,
                         placeholder: placeholder(GD_NewIssueDialog_blockedBySearch),
                         search: { optional($0.has_blockedBySearch, $0.blockedBySearch) ?? "" }, title: { shown in
                             blockers = held(shown)
                             let names = list(model(shown)?.blockedBy, model(shown)?.blockedBy_len ?? 0)
                                 .map { text($0.title) }
                             return names.isEmpty ? GD_TEXT_none : names.joined(separator: ", ")
                         }, picker: { model($0)?.blockerPicker },
                         typed: { core.edit(form, $0, gd_edit_NewIssueDialog_blockedBySearch) },
                         picked: { id in
                             guard let id else { return }
                             let next = blockers.contains(id) ? blockers.filter { $0 != id } : blockers + [id]
                             core.edit(form, texts: next, gd_edit_NewIssueDialog_blockedBy)
                         }),
            ]
        default:
            return []
        }
    }

    /// The rows of each pane of the settings, by the pane, each control applying its field as it
    /// changes, a text field as it is left (ADR 0260): Integrations, the editor and the terminal of
    /// the choices the model lists (ADR 0207); Git, the identity of git's global config and the
    /// branch a new repository starts on, with the button that opens the file; Prompts, a box per
    /// prompt under a label of its own, and what a branch switch does with the changes; Templates,
    /// the list of the commit templates beside the name and the message of the one selected;
    /// Repositories, the list of the groups beside the name of the one selected and the
    /// repositories, each with its group.
    static func settings(core: Core) -> [gd_SettingsPane: [Row]] {
        let form = GD_FORM_AppSettingsDialog
        let f = Form(id: form, core: core, label: gd_AppSettingsDialog_label, error: gd_AppSettingsDialog_error,
                     hint: gd_AppSettingsDialog_hint, fields: gd_form_AppSettingsDialog)
        let prompts = [
            f.flag("removingRepositories", GD_AppSettingsDialog_removingRepositories,
                   has: \.has_removingRepositories, value: \.removingRepositories,
                   applies: GD_SettingsField_removingRepositories,
                   edit: gd_edit_AppSettingsDialog_removingRepositories),
            f.flag("discardingChanges", GD_AppSettingsDialog_discardingChanges, has: \.has_discardingChanges,
                   value: \.discardingChanges, applies: GD_SettingsField_discardingChanges,
                   edit: gd_edit_AppSettingsDialog_discardingChanges),
            f.flag("discardingStash", GD_AppSettingsDialog_discardingStash, has: \.has_discardingStash,
                   value: \.discardingStash, applies: GD_SettingsField_discardingStash,
                   edit: gd_edit_AppSettingsDialog_discardingStash),
            f.flag("checkingOutCommit", GD_AppSettingsDialog_checkingOutCommit, has: \.has_checkingOutCommit,
                   value: \.checkingOutCommit, applies: GD_SettingsField_checkingOutCommit,
                   edit: gd_edit_AppSettingsDialog_checkingOutCommit),
            f.flag("forcePushing", GD_AppSettingsDialog_forcePushing, has: \.has_forcePushing,
                   value: \.forcePushing, applies: GD_SettingsField_forcePushing,
                   edit: gd_edit_AppSettingsDialog_forcePushing),
            f.flag("undoCommit", GD_AppSettingsDialog_undoCommit, has: \.has_undoCommit, value: \.undoCommit,
                   applies: GD_SettingsField_undoCommit, edit: gd_edit_AppSettingsDialog_undoCommit),
            f.flag("removingWorktrees", GD_AppSettingsDialog_removingWorktrees, has: \.has_removingWorktrees,
                   value: \.removingWorktrees, applies: GD_SettingsField_removingWorktrees,
                   edit: gd_edit_AppSettingsDialog_removingWorktrees),
            f.flag("committingHiddenChanges", GD_AppSettingsDialog_committingHiddenChanges,
                   has: \.has_committingHiddenChanges, value: \.committingHiddenChanges,
                   applies: GD_SettingsField_committingHiddenChanges,
                   edit: gd_edit_AppSettingsDialog_committingHiddenChanges),
        ]
        let model: (Shown) -> gd_FormDialogModel? = { gd_model_as_FormDialogModel($0.top)?.pointee }
        let editors: (Shown) -> [gd_ProgramItem] = { shown in
            guard let model = model(shown), model.has_editors != 0 else { return [] }
            return Array(list(model.editors, model.editors_len))
        }
        let terminals: (Shown) -> [gd_ProgramItem] = { shown in
            guard let model = model(shown), model.has_terminals != 0 else { return [] }
            return Array(list(model.terminals, model.terminals_len))
        }
        let diffTools: (Shown) -> [gd_ProgramItem] = { shown in
            guard let model = model(shown), model.has_diffTools != 0 else { return [] }
            return Array(list(model.diffTools, model.diffTools_len))
        }
        let mergeTools: (Shown) -> [gd_ProgramItem] = { shown in
            guard let model = model(shown), model.has_mergeTools != 0 else { return [] }
            return Array(list(model.mergeTools, model.mergeTools_len))
        }
        let signingKeys: (Shown) -> [gd_ProgramItem] = { shown in
            guard let model = model(shown), model.has_signingKeys != 0 else { return [] }
            return Array(list(model.signingKeys, model.signingKeys_len))
        }
        // The label of the boxes, as a field's label is drawn.
        let before = GitDesk.label(GD_TEXT_show_confirmation_before)
        before.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        before.setAccessibilityIdentifier("settings.confirmations")
        let confirmations = Row(view: before, render: { _, _ in })
        // Templates: the list of GitDesk's commit templates with + and − under it, and beside it
        // the name and the message of the one selected, which can't be edited while none is
        // (docs/adr/0292-gitdesk-keeps-commit-templates-of-its-own.md).
        let selected: (Shown) -> Bool = { model($0).map { $0.has_selectedTemplate != 0 } ?? false }
        let templateList = NameList(core: core, kind: .templates)
        let templateName = f.text("templateName", GD_AppSettingsDialog_templateName, has: \.has_templateName,
                                  value: \.templateName, editable: selected, applies: GD_SettingsField_templateName,
                                  edit: gd_edit_AppSettingsDialog_templateName)
        let templateText = f.lines("templateText", GD_AppSettingsDialog_templateText, has: \.has_templateText,
                                   value: \.templateText, monospaced: false, height: NameList.height - 112,
                                   editable: selected, applies: GD_SettingsField_templateText,
                                   placeholders: { shown in
                                       guard let model = model(shown), model.has_templatePlaceholders != 0 else {
                                           return list(nil, 0)
                                       }
                                       return list(model.templatePlaceholders, model.templatePlaceholders_len)
                                   },
                                   edit: gd_edit_AppSettingsDialog_templateText)
        let templateFields = group([templateName, templateText])
        let templatePane = row([templateList.view, templateFields.view], spacing: 16)
        templatePane.alignment = .top
        templatePane.distribution = .fill
        templateFields.view.setContentHuggingPriority(.init(1), for: .horizontal)
        let templates = Row(view: templatePane, render: { shown, current in
            templateList.render(shown)
            templateFields.render(shown, current: current)
        })
        // Repositories: the list of the groups with + and − under it, and beside it the name of the
        // one selected, which can't be edited while none is, over the repositories GitDesk keeps,
        // each with the pop-up button of its group
        // (docs/adr/0296-repositories-are-kept-in-groups-the-person-names.md).
        let groupSelected: (Shown) -> Bool = { model($0).map { $0.has_selectedGroup != 0 } ?? false }
        let groupList = NameList(core: core, kind: .groups)
        let groupName = f.text("groupName", GD_AppSettingsDialog_groupName, has: \.has_groupName,
                               value: \.groupName, editable: groupSelected, applies: GD_SettingsField_groupName,
                               edit: gd_edit_AppSettingsDialog_groupName)
        let reposLabel = GitDesk.label(GD_TEXT_group_repositories)
        reposLabel.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        let groupedRepositories = GroupedRepositoryList(core: core, height: NameList.height - 112)
        let reposColumn = column([reposLabel, groupedRepositories.view], spacing: 6)
        for part in reposColumn.arrangedSubviews {
            part.widthAnchor.constraint(equalTo: reposColumn.widthAnchor).isActive = true
        }
        let groupFields = column([groupName.view, reposColumn], spacing: 16)
        for part in groupFields.arrangedSubviews {
            part.widthAnchor.constraint(equalTo: groupFields.widthAnchor).isActive = true
        }
        let groupPane = row([groupList.view, groupFields], spacing: 16)
        groupPane.alignment = .top
        groupPane.distribution = .fill
        groupFields.setContentHuggingPriority(.init(1), for: .horizontal)
        let groups = Row(view: groupPane, render: { shown, current in
            groupList.render(shown)
            groupName.render(shown, current: current)
            groupedRepositories.render(shown)
        })
        return [
            GD_SettingsPane_integrations: [
                f.program("editor", GD_AppSettingsDialog_editor, items: editors, applies: GD_SettingsField_editor,
                          edit: gd_edit_AppSettingsDialog_editor),
                f.program("terminal", GD_AppSettingsDialog_terminal, items: terminals,
                          applies: GD_SettingsField_terminal, edit: gd_edit_AppSettingsDialog_terminal),
                f.program("diffTool", GD_AppSettingsDialog_diffTool, items: diffTools,
                          applies: GD_SettingsField_diffTool, edit: gd_edit_AppSettingsDialog_diffTool),
                f.program("mergeTool", GD_AppSettingsDialog_mergeTool, items: mergeTools,
                          applies: GD_SettingsField_mergeTool, edit: gd_edit_AppSettingsDialog_mergeTool),
                // The tools the person adds, in a sheet over the settings
                // (docs/adr/0297-a-person-adds-a-diff-or-merge-tool-of-their-own.md).
                button(GD_TEXT_custom_tools_ellipsis, identifier: "settings.customTools.open",
                       action: GD_ACTION_customTools_open) { core.send(gd_send_customTools_open) },
            ],
            GD_SettingsPane_git: [
                f.text("name", GD_AppSettingsDialog_name, has: \.has_name, value: \.name,
                       applies: GD_SettingsField_name, edit: gd_edit_AppSettingsDialog_name),
                f.text("email", GD_AppSettingsDialog_email, has: \.has_email, value: \.email,
                       applies: GD_SettingsField_email, edit: gd_edit_AppSettingsDialog_email),
                f.text("defaultBranch", GD_AppSettingsDialog_defaultBranch, has: \.has_defaultBranch,
                       value: \.defaultBranch, applies: GD_SettingsField_defaultBranch,
                       edit: gd_edit_AppSettingsDialog_defaultBranch),
                // Signing, of git's global config (docs/decisions.md).
                f.flag("signCommits", GD_AppSettingsDialog_signCommits, has: \.has_signCommits, value: \.signCommits,
                       applies: GD_SettingsField_signCommits, edit: gd_edit_AppSettingsDialog_signCommits),
                f.flag("signTags", GD_AppSettingsDialog_signTags, has: \.has_signTags, value: \.signTags,
                       applies: GD_SettingsField_signTags, edit: gd_edit_AppSettingsDialog_signTags),
                f.program("signingKey", GD_AppSettingsDialog_signingKey, items: signingKeys,
                          applies: GD_SettingsField_signingKey, edit: gd_edit_AppSettingsDialog_signingKey),
                f.text("allowedSigners", GD_AppSettingsDialog_allowedSigners, has: \.has_allowedSigners,
                       value: \.allowedSigners, chooses: .file, applies: GD_SettingsField_allowedSigners,
                       edit: gd_edit_AppSettingsDialog_allowedSigners),
                button(GD_TEXT_edit_git_config, identifier: "settings.editGitConfig",
                       action: GD_ACTION_git_config_edit) { core.send(gd_send_git_config_edit) },
            ],
            GD_SettingsPane_prompts: [
                group([confirmations] + prompts),
                f.choice("branchSwitchBehavior", GD_AppSettingsDialog_branchSwitchBehavior,
                         title: gd_BranchSwitchBehavior_text, radios: true, has: \.has_branchSwitchBehavior,
                         value: \.branchSwitchBehavior, applies: GD_SettingsField_branchSwitchBehavior,
                         edit: gd_edit_AppSettingsDialog_branchSwitchBehavior),
            ],
            GD_SettingsPane_templates: [templates],
            GD_SettingsPane_repositories: [groups],
        ]
    }
}

/// A combo box of a form the core holds: a text field with a list of choices. Each change of its
/// text and each choice picked is sent as an edit, and it shows the value as a `FormField` does.
@MainActor
final class FormCombo: NSObject, NSComboBoxDelegate {
    let box = NSComboBox()
    private let edited: (String) -> Void
    private var choices: [String] = []

    init(identifier: String, edited: @escaping (String) -> Void) {
        self.edited = edited
        super.init()
        box.setAccessibilityIdentifier(identifier)
        box.completes = true
        box.delegate = self
    }

    /// The choices of the list, in their order.
    func offer(_ given: [String]) {
        guard given != choices else { return }
        choices = given
        box.removeAllItems()
        box.addItems(withObjectValues: given)
    }

    func controlTextDidChange(_: Notification) {
        edited(box.stringValue)
    }

    func comboBoxSelectionDidChange(_: Notification) {
        let index = box.indexOfSelectedItem
        guard index >= 0, index < choices.count else { return }
        edited(choices[index])
    }

    /// Shows the value the core holds, if the event includes every edit sent.
    func show(_ value: String, current: Bool) {
        guard current, value != box.stringValue else { return }
        box.stringValue = value
    }
}

/// A token field of a form the core holds: what is typed turns into a token at a comma, as a token
/// field does by itself, and at Return. Each change sends the names it holds, the one being typed
/// among them, as an edit, and it shows the names of the core as a `FormField` does.
@MainActor
final class FormTokens: NSObject, NSTokenFieldDelegate {
    let field = NSTokenField()
    private let edited: ([String]) -> Void

    init(identifier: String, edited: @escaping ([String]) -> Void) {
        self.edited = edited
        super.init()
        field.tokenizingCharacterSet = CharacterSet(charactersIn: ",\n")
        field.tokenStyle = .rounded
        field.setAccessibilityIdentifier(identifier)
        field.delegate = self
    }

    /// The names the field holds, each once, in its order.
    private var names: [String] {
        let tokens = (field.objectValue as? [Any] ?? []).compactMap { $0 as? String }
        let typed = tokens.isEmpty && !field.stringValue.isEmpty ? [field.stringValue] : tokens
        return typed.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    func controlTextDidChange(_: Notification) {
        edited(names)
    }

    func controlTextDidEndEditing(_: Notification) {
        edited(names)
    }

    /// Shows the names the core holds, if the event includes every edit sent and the field is not
    /// being typed into.
    func show(_ value: [String], current: Bool) {
        guard current, field.currentEditor() == nil, value != names else { return }
        field.objectValue = value
    }
}

/// A radio button of a form the core holds: a click reports the case it stands for, and the next
/// event says which button is on.
final class RadioButton: NSButton {
    private var picked: () -> Void = {}

    convenience init(title: String, identifier: String, picked: @escaping () -> Void) {
        self.init(radioButtonWithTitle: title, target: nil, action: nil)
        self.picked = picked
        target = self
        action = #selector(clicked)
        setAccessibilityIdentifier(identifier)
    }

    @objc private func clicked() {
        picked()
    }
}

/// A popup of a form the core holds: a choice reports its index, and the next event says which
/// item is selected. The index is handed to `picked`, so that it needs no reference to the popup,
/// which would keep the popup alive by itself.
final class PopupButton: NSPopUpButton {
    var picked: (Int) -> Void = { _ in }

    convenience init(titles: [String], identifier: String) {
        self.init(frame: .zero, pullsDown: false)
        addItems(withTitles: titles)
        target = self
        action = #selector(chose)
        setAccessibilityIdentifier(identifier)
    }

    @objc private func chose() {
        picked(indexOfSelectedItem)
    }
}

/// A checkbox that reports a click with the state it asks for, and shows what the next event
/// says, not what the click made of it.
final class CheckBox: NSButton {
    var toggled: (Bool) -> Void = { _ in }

    convenience init(title: String, identifier: String) {
        self.init(checkboxWithTitle: title, target: nil, action: nil)
        target = self
        action = #selector(clicked)
        setAccessibilityIdentifier(identifier)
    }

    @objc private func clicked() {
        let asked = state == .on
        state = asked ? .off : .on
        toggled(asked)
    }
}
