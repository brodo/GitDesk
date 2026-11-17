// The fields of the forms of the dialogs that have a `FormDialogModel`, as rows a `FormSheet`
// draws: the label of each field is the form's (`gd_<Form>_label`), and so are its value, its
// error and its hint. A text field sends each keystroke as an edit; a field that holds a path
// has a button that picks a folder with the platform's panel, and sends it as an edit.

import AppKit
import CGitDesk

enum FormFields {
    /// A field of a form on screen.
    final class Row {
        let view: NSView
        private let render: (Shown, Bool) -> Void
        private let attach: (NSWindow) -> Void

        init(view: NSView, render: @escaping (Shown, Bool) -> Void, attach: @escaping (NSWindow) -> Void = { _ in }) {
            self.view = view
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
    }

    /// The typed functions of the header for one form, whose fields type is `Fields` and the
    /// enum of whose fields is `Field`.
    struct Form<Field, Fields> {
        let id: gd_form_id
        let core: Core
        let label: (Field) -> UnsafePointer<CChar>?
        let error: (UnsafePointer<gd_form>?, Field) -> UnsafePointer<CChar>?
        let hint: (UnsafePointer<gd_form>?, Field) -> UnsafePointer<CChar>?
        let fields: (UnsafePointer<gd_event>?) -> UnsafePointer<Fields>?

        /// The label, the error and the hint of `field`, under the control. The error shows where
        /// `showsError` says.
        private func row(_ name: String, _ field: Field, control: NSView,
                         show: @escaping (Shown, Bool) -> Void, showsError: @escaping () -> Bool,
                         attach: @escaping (NSWindow) -> Void = { _ in }) -> Row {
            let title = GitDesk.label(GitDesk.text(label(field)))
            title.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
            let error = errorLabel(identifier: "field:\(name).error")
            let hint = GitDesk.label(size: NSFont.smallSystemFontSize)
            hint.textColor = .secondaryLabelColor
            for text in [error, hint] { text.preferredMaxLayoutWidth = DialogFrame.width - 40 }
            let view = column([title, control, error, hint], spacing: 4)
            view.setCustomSpacing(6, after: title)
            return Row(view: view, render: { shown, current in
                show(shown, current)
                error.stringValue = showsError() ? GitDesk.text(self.error(shown.c.form, field)) : ""
                error.isHidden = error.stringValue.isEmpty
                hint.stringValue = GitDesk.text(self.hint(shown.c.form, field))
                hint.isHidden = hint.stringValue.isEmpty
            }, attach: attach)
        }

        /// A text field; a `folder` also has a button that picks one.
        func text(_ name: String, _ field: Field, has: KeyPath<Fields, UInt8>,
                  value: KeyPath<Fields, UnsafePointer<CChar>?>, folder: Bool = false,
                  edit: @escaping (OpaquePointer?, UInt64, UnsafePointer<CChar>?) -> Void) -> Row {
            let (id, core) = (self.id, self.core)
            let input = FormField(placeholder: "", identifier: "field:\(name)") { core.edit(id, $0, edit) }
            input.field.controlSize = .large
            input.field.widthAnchor.constraint(greaterThanOrEqualToConstant: 300).isActive = true
            var host: NSWindow?
            let choose = ActionButton("Choose…", identifier: "field:\(name).choose") {
                guard let window = host else { return }
                let panel = NSOpenPanel()
                panel.canChooseDirectories = true
                panel.canChooseFiles = false
                panel.allowsMultipleSelection = false
                panel.prompt = "Choose"
                panel.beginSheetModal(for: window) { response in
                    guard response == .OK, let url = panel.url else { return }
                    core.edit(id, url.path, edit)
                }
            }
            choose.controlSize = .large
            let control: NSView = folder ? GitDesk.row([input.field, choose]) : input.field
            return row(name, field, control: control, show: { shown, current in
                let fields = self.fields(shown.event.c)?.pointee
                input.show(fields.flatMap { optional($0[keyPath: has], $0[keyPath: value]) } ?? "", current: current)
            }, showsError: { input.showsError }, attach: { host = $0 })
        }

        /// A checkbox, whose title is the label.
        func flag(_ name: String, _ field: Field, has: KeyPath<Fields, UInt8>, value: KeyPath<Fields, UInt8>,
                  edit: @escaping (OpaquePointer?, UInt64, UInt8) -> Void) -> Row {
            let (id, core) = (self.id, self.core)
            let box = CheckBox(title: GitDesk.text(label(field)), identifier: "field:\(name)")
            box.toggled = { core.edit(id, $0 ? 1 : 0, edit) }
            let error = errorLabel(identifier: "field:\(name).error")
            return Row(view: column([box, error], spacing: 4), render: { shown, current in
                let fields = self.fields(shown.event.c)?.pointee
                let on = fields.map { $0[keyPath: has] != 0 && $0[keyPath: value] != 0 } == true
                if current { box.state = on ? .on : .off }
                error.stringValue = GitDesk.text(self.error(shown.c.form, field))
                error.isHidden = error.stringValue.isEmpty
            })
        }
    }

    /// The rows of the fields of `form`, in the order of its fields type.
    static func of(_ form: gd_form_id, core: Core) -> [Row] {
        switch form {
        case GD_FORM_CreateRepositoryDialog:
            let f = Form(id: form, core: core, label: gd_CreateRepositoryDialog_label,
                         error: gd_CreateRepositoryDialog_error, hint: gd_CreateRepositoryDialog_hint,
                         fields: gd_form_CreateRepositoryDialog)
            return [
                f.text("name", GD_CreateRepositoryDialog_name, has: \.has_name, value: \.name,
                       edit: gd_edit_CreateRepositoryDialog_name),
                f.text("path", GD_CreateRepositoryDialog_path, has: \.has_path, value: \.path, folder: true,
                       edit: gd_edit_CreateRepositoryDialog_path),
                f.text("description", GD_CreateRepositoryDialog_description, has: \.has_description,
                       value: \.description, edit: gd_edit_CreateRepositoryDialog_description),
                f.flag("readme", GD_CreateRepositoryDialog_readme, has: \.has_readme, value: \.readme,
                       edit: gd_edit_CreateRepositoryDialog_readme),
            ]
        case GD_FORM_AddLocalRepositoryDialog:
            let f = Form(id: form, core: core, label: gd_AddLocalRepositoryDialog_label,
                         error: gd_AddLocalRepositoryDialog_error, hint: gd_AddLocalRepositoryDialog_hint,
                         fields: gd_form_AddLocalRepositoryDialog)
            return [f.text("path", GD_AddLocalRepositoryDialog_path, has: \.has_path, value: \.path, folder: true,
                           edit: gd_edit_AddLocalRepositoryDialog_path)]
        case GD_FORM_CloneRepositoryDialog:
            let f = Form(id: form, core: core, label: gd_CloneRepositoryDialog_label,
                         error: gd_CloneRepositoryDialog_error, hint: gd_CloneRepositoryDialog_hint,
                         fields: gd_form_CloneRepositoryDialog)
            return [
                f.text("source", GD_CloneRepositoryDialog_source, has: \.has_source, value: \.source,
                       edit: gd_edit_CloneRepositoryDialog_source),
                f.text("path", GD_CloneRepositoryDialog_path, has: \.has_path, value: \.path, folder: true,
                       edit: gd_edit_CloneRepositoryDialog_path),
            ]
        case GD_FORM_RepositorySettingsDialog:
            let f = Form(id: form, core: core, label: gd_RepositorySettingsDialog_label,
                         error: gd_RepositorySettingsDialog_error, hint: gd_RepositorySettingsDialog_hint,
                         fields: gd_form_RepositorySettingsDialog)
            return [f.text("remoteUrl", GD_RepositorySettingsDialog_remoteUrl, has: \.has_remoteUrl,
                           value: \.remoteUrl, edit: gd_edit_RepositorySettingsDialog_remoteUrl)]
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
                f.text("path", GD_AddWorktreeDialog_path, has: \.has_path, value: \.path, folder: true,
                       edit: gd_edit_AddWorktreeDialog_path),
                f.text("branch", GD_AddWorktreeDialog_branch, has: \.has_branch, value: \.branch,
                       edit: gd_edit_AddWorktreeDialog_branch),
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
        case GD_FORM_CreateTagDialog:
            let f = Form(id: form, core: core, label: gd_CreateTagDialog_label, error: gd_CreateTagDialog_error,
                         hint: gd_CreateTagDialog_hint, fields: gd_form_CreateTagDialog)
            return [f.text("name", GD_CreateTagDialog_name, has: \.has_name, value: \.name,
                           edit: gd_edit_CreateTagDialog_name)]
        case GD_FORM_AppSettingsDialog:
            let f = Form(id: form, core: core, label: gd_AppSettingsDialog_label, error: gd_AppSettingsDialog_error,
                         hint: gd_AppSettingsDialog_hint, fields: gd_form_AppSettingsDialog)
            return [
                f.text("name", GD_AppSettingsDialog_name, has: \.has_name, value: \.name,
                       edit: gd_edit_AppSettingsDialog_name),
                f.text("email", GD_AppSettingsDialog_email, has: \.has_email, value: \.email,
                       edit: gd_edit_AppSettingsDialog_email),
            ]
        default:
            return []
        }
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
