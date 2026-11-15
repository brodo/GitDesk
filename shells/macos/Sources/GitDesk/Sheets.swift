// The dialogs, as sheets of the window: adding a local repository, an error, and a
// placeholder for a dialog this shell doesn't draw yet.

import AppKit
import CGitDesk

private func sheetWindow(_ inner: NSView, width: CGFloat) -> NSWindow {
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: width, height: 10), styleMask: [.titled], backing: .buffered,
        defer: false)
    let content = NSView()
    inner.pin(to: content)
    content.width(width)
    window.contentView = content
    return window
}

/// `AddLocalRepositoryDialog`: the path of the folder, typed or picked.
final class AddLocalRepositorySheet: Sheet {
    let window: NSWindow
    private let core: Core
    private let path: FormField
    private let error = errorLabel(identifier: "addLocal.error")
    private let add: ActionButton
    private let cancel: ActionButton
    private let choose: ActionButton

    init(core: Core) {
        self.core = core
        let form = GD_FORM_AddLocalRepositoryDialog
        let field = FormField(placeholder: GD_TEXT_repository_path, identifier: "addLocal.path") {
            core.edit(form, $0, gd_edit_AddLocalRepositoryDialog_path)
        }
        path = field
        add = ActionButton(GD_TEXT_add_repository, identifier: "addLocal.submit") { core.send(gd_send_dialog_submit) }
        add.keyEquivalent = "\r"
        cancel = ActionButton("Cancel", identifier: "addLocal.cancel") { core.send(gd_send_dialog_cancel) }
        cancel.keyEquivalent = "\u{1b}"
        // The folder picker is the platform's; what it returns is an edit of the form.
        choose = ActionButton("Choose…", identifier: "addLocal.choose") {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.allowsMultipleSelection = false
            panel.prompt = "Choose"
            guard let host = field.field.window else { return }
            panel.beginSheetModal(for: host) { response in
                guard response == .OK, let url = panel.url else { return }
                core.edit(form, url.path, gd_edit_AddLocalRepositoryDialog_path)
            }
        }
        let fieldRow = row([path.field, choose])
        let stack = column([
            label(GD_TEXT_add_local_repository, size: 15, bold: true),
            label(GD_TEXT_local_path, bold: true), fieldRow, error,
            row([NSView(), cancel, add]),
        ], insets: 20)
        path.field.width(360)
        window = sheetWindow(stack, width: 520)
    }

    func render(_ shown: Shown) {
        if let form = shown.form, let fields = gd_form_AddLocalRepositoryDialog(shown.event.c)?.pointee {
            path.show(optional(fields.has_path, fields.path) ?? "", current: core.includesEdits(form))
            error.stringValue = text(gd_AddLocalRepositoryDialog_error(shown.c.form, GD_AddLocalRepositoryDialog_path))
        }
        add.isEnabled = shown.can(GD_ACTION_dialog_submit)
        cancel.isEnabled = shown.can(GD_ACTION_dialog_cancel)
    }
}

/// `ErrorDialog`: the error that led to it.
final class ErrorSheet: Sheet {
    let window: NSWindow
    private let cause = label()
    private let ok: ActionButton

    init(core: Core) {
        ok = ActionButton("OK", identifier: "error.ok") { core.send(gd_send_dialog_submit) }
        ok.keyEquivalent = "\r"
        cause.isSelectable = true
        cause.setAccessibilityIdentifier("error.cause")
        cause.width(440)
        window = sheetWindow(column([label(GD_TEXT_error_title, size: 15, bold: true), cause, row([NSView(), ok])], insets: 20),
                             width: 480)
    }

    func render(_ shown: Shown) {
        cause.stringValue = shown.error?.cause ?? ""
        ok.isEnabled = shown.can(GD_ACTION_dialog_submit)
    }
}

/// A dialog, foldout, popover or menu this shell doesn't draw yet: it can only be closed.
final class UnbuiltSheet: Sheet {
    let window: NSWindow
    private let close: ActionButton
    private let closing = Closing()

    /// The actions a view closes with, each with its send.
    private static let closers: [(action: gd_action_id, send: Send)] = [
        (GD_ACTION_dialog_cancel, gd_send_dialog_cancel), (GD_ACTION_dismiss, gd_send_dismiss),
    ]

    /// The send the view closes with, as the last event offers it.
    private final class Closing {
        var send: Send?
    }

    init(core: Core, view: gd_view_id) {
        let closing = closing
        close = ActionButton("Close", identifier: "unbuilt.close") {
            if let send = closing.send { core.send(send) }
        }
        close.keyEquivalent = "\r"
        window = sheetWindow(column([
            label(text(gd_view_name(view)), size: 15, bold: true),
            label("This view is not built yet."),
            row([NSView(), close]),
        ], insets: 20), width: 420)
    }

    func render(_ shown: Shown) {
        closing.send = UnbuiltSheet.closers.first { shown.can($0.action) }?.send
        close.isEnabled = closing.send != nil
    }
}
