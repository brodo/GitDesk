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
    private let path: FormField
    private let error = errorLabel(identifier: "addLocal.error")
    private let add: ActionButton
    private let cancel: ActionButton
    private let choose: ActionButton

    init(core: Core) {
        let form = Int(GD_FORM_AddLocalRepositoryDialog)
        let field = FormField(placeholder: "Repository path", identifier: "addLocal.path") {
            core.edit(form: form, field: "path", $0)
        }
        path = field
        add = ActionButton("Add Repository", identifier: "addLocal.submit") { core.send(Action.submit) }
        add.keyEquivalent = "\r"
        cancel = ActionButton("Cancel", identifier: "addLocal.cancel") { core.send(Action.cancel) }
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
                core.edit(form: form, field: "path", url.path)
            }
        }
        let fieldRow = row([path.field, choose])
        let stack = column([
            label("Add Local Repository", size: 15, bold: true),
            label("Local path", bold: true), fieldRow, error,
            row([NSView(), cancel, add]),
        ], insets: 20)
        path.field.width(360)
        window = sheetWindow(stack, width: 520)
    }

    func render(_ shown: Shown) {
        if case .form(let form?, _) = shown.model {
            path.show(form.values["path"] ?? "")
            error.stringValue = form.errors["path"] ?? ""
        }
        add.isEnabled = shown.can(Action.submit)
        cancel.isEnabled = shown.can(Action.cancel)
    }
}

/// `ErrorDialog`: the error that led to it.
final class ErrorSheet: Sheet {
    let window: NSWindow
    private let cause = label()
    private let ok: ActionButton

    init(core: Core) {
        ok = ActionButton("OK", identifier: "error.ok") { core.send(Action.submit) }
        ok.keyEquivalent = "\r"
        cause.isSelectable = true
        cause.setAccessibilityIdentifier("error.cause")
        cause.width(440)
        window = sheetWindow(column([label("Error", size: 15, bold: true), cause, row([NSView(), ok])], insets: 20),
                             width: 480)
    }

    func render(_ shown: Shown) {
        cause.stringValue = shown.error?.cause ?? ""
        ok.isEnabled = shown.can(Action.submit)
    }
}

/// A dialog, foldout, popover or menu this shell doesn't draw yet: it can only be closed.
final class UnbuiltSheet: Sheet {
    let window: NSWindow
    private let close: ActionButton
    private let closing = Closing()

    /// The action the view closes with, as the last event offers it.
    private final class Closing {
        var action: UInt32?
    }

    init(core: Core, view: UInt32) {
        let closing = closing
        close = ActionButton("Close", identifier: "unbuilt.close") {
            if let action = closing.action { core.send(action) }
        }
        close.keyEquivalent = "\r"
        window = sheetWindow(column([
            label(name(in: gd_view_names, of: view), size: 15, bold: true),
            label("This view is not built yet."),
            row([NSView(), close]),
        ], insets: 20), width: 420)
    }

    func render(_ shown: Shown) {
        closing.action = [Action.cancel, Action.dismiss].first(where: shown.can)
        close.isEnabled = closing.action != nil
    }
}
