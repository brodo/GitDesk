// The app's error, which no window shows: that of a call made in no window, such as a page of the
// help that didn't open. The shell shows it in an alert, a sheet of the key window, else a window
// of its own, drawn from the model the core words it with: its title says what failed, and its
// informative text is the error's cause. Its OK sends `app.error.dismiss`, which clears it; an
// error the core clears otherwise closes the alert. No alert runs modally: the app goes on taking
// its events while one is open.

import AppKit
import CGitDesk

@MainActor
enum AppError {
    /// What an alert shows: its title and its informative text.
    private struct Words: Equatable {
        let title: String
        let text: String
    }

    /// The alert shown, the words it shows, and what its OK calls in a window of its own.
    private static var shown: (alert: NSAlert, words: Words, ok: OK?)?

    /// The target of the OK of an alert in a window of its own.
    private final class OK: NSObject {
        let chosen: () -> Void
        init(_ chosen: @escaping () -> Void) { self.chosen = chosen }
        @objc func choose(_: Any?) { chosen() }
    }

    /// Shows the app's error of the `shown` event from its model, `model`, or closes the alert
    /// where it is nil.
    static func render(_ model: gd_AppErrorModel?, app: Core) {
        guard let model else { return close() }
        let words = Words(title: text(model.title), text: text(model.text))
        if shown?.words == words { return }
        close()
        let alert = NSAlert()
        alert.messageText = words.title
        alert.informativeText = words.text
        let button = alert.addButton(withTitle: "OK")
        alert.layout()
        field(in: alert.window.contentView, words.title)?.setAccessibilityIdentifier("apperror.title")
        field(in: alert.window.contentView, words.text)?.setAccessibilityIdentifier("apperror.message")
        let ended = {
            guard shown?.alert === alert else { return }
            close()
            app.send(gd_send_app_error_dismiss)
        }
        if let window = NSApp.keyWindow ?? NSApp.mainWindow, window.attachedSheet == nil, !window.isSheet {
            shown = (alert, words, nil)
            alert.beginSheetModal(for: window) { _ in ended() }
        } else {
            let ok = OK(ended)
            button.target = ok
            button.action = #selector(OK.choose(_:))
            shown = (alert, words, ok)
            alert.window.center()
            alert.window.makeKeyAndOrderFront(nil)
        }
    }

    /// The field of the alert under `view` that shows `string`, which a UI script finds.
    private static func field(in view: NSView?, _ string: String) -> NSTextField? {
        guard let view else { return nil }
        if let field = view as? NSTextField, field.stringValue == string { return field }
        return view.subviews.lazy.compactMap { field(in: $0, string) }.first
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
