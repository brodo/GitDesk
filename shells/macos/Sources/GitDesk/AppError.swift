// The app's error, which no window shows: that of a call made in no window, such as a page of the
// help that didn't open. The shell shows it in an alert, a sheet of the key window, else a window
// of its own, worded by the core alone: its message is the error's cause. Its OK sends
// `app.error.dismiss`, which clears it; an error the core clears otherwise closes the alert. No
// alert runs modally: the app goes on taking its events while one is open.

import AppKit
import CGitDesk

enum AppError {
    /// The alert shown, the cause it shows, and what its OK calls in a window of its own.
    private static var shown: (alert: NSAlert, cause: String, ok: OK?)?

    /// The target of the OK of an alert in a window of its own.
    private final class OK: NSObject {
        let chosen: () -> Void
        init(_ chosen: @escaping () -> Void) { self.chosen = chosen }
        @objc func choose(_: Any?) { chosen() }
    }

    /// Shows the app's error of the `shown` event, `error`, or closes the alert where it is nil.
    static func render(_ error: gd_error_info?, app: Core) {
        guard let error else { return close() }
        let cause = text(error.cause)
        if shown?.cause == cause { return }
        close()
        let alert = NSAlert()
        alert.messageText = cause
        let button = alert.addButton(withTitle: "OK")
        alert.layout()
        message(in: alert.window.contentView, cause)?.setAccessibilityIdentifier("apperror.message")
        let ended = {
            guard shown?.alert === alert else { return }
            close()
            app.send(gd_send_app_error_dismiss)
        }
        if let window = NSApp.keyWindow ?? NSApp.mainWindow, window.attachedSheet == nil, !window.isSheet {
            shown = (alert, cause, nil)
            alert.beginSheetModal(for: window) { _ in ended() }
        } else {
            let ok = OK(ended)
            button.target = ok
            button.action = #selector(OK.choose(_:))
            shown = (alert, cause, ok)
            alert.window.center()
            alert.window.makeKeyAndOrderFront(nil)
        }
    }

    /// The field of the alert under `view` that shows `cause`, which a UI script finds.
    private static func message(in view: NSView?, _ cause: String) -> NSTextField? {
        guard let view else { return nil }
        if let field = view as? NSTextField, field.stringValue == cause { return field }
        return view.subviews.lazy.compactMap { message(in: $0, cause) }.first
    }

    /// Closes the alert shown, which sends nothing: also as the app ends, so that no alert is
    /// left over a window that closes, or in a window of its own.
    static func close() {
        guard let (alert, _, _) = shown else { return }
        shown = nil
        if let parent = alert.window.sheetParent {
            parent.endSheet(alert.window)
        } else {
            alert.window.orderOut(nil)
        }
    }
}
