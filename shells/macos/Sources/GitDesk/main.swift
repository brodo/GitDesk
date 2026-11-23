// GitDesk for macOS: an AppKit shell on the Zig core. It draws what the core's events say and
// reports what the user does; it holds no rule and runs no git.

import AppKit
import CGitDesk

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var session: Session?
    private var windows: Windows?
    private var script: UIScript?
    /// The core ended the session, and is destroyed: the app ends now.
    private var ended = false
    /// The system asked the app to end, which answers once the core has ended the session.
    private var asked = false

    func applicationDidFinishLaunching(_: Notification) {
        // The core's words, which the header has with no core (`GD_TEXT_<name>`); OK is AppKit's.
        guard let session = Session() else {
            let alert = NSAlert()
            alert.messageText = GD_TEXT_core_not_created_title
            alert.informativeText = GD_TEXT_core_not_created_explanation
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        let windows = Windows(session: session)
        NSApp.mainMenu = MainMenu.make(windows: windows, quit: #selector(quit), target: self)
        session.receive = { [weak windows] delivery in windows?.receive(delivery) }
        windows.ended = { [weak self] in self?.end() }
        self.session = session
        self.windows = windows
        session.start()
        NSApp.activate(ignoringOtherApps: true)
        script = UIScript(windows: windows)
        script?.start()
    }

    /// The Quit item and its key ask the core to quit (`Windows.quit`); the app ends once the core
    /// has ended the session. While the core offers no quit, the app ends at once.
    @objc private func quit() {
        if windows?.quit() != true { NSApp.terminate(nil) }
    }

    /// The core ended the session, on the main thread, outside its callback: the core is destroyed,
    /// then the app ends, or answers the system that asked it to.
    private func end() {
        ended = true
        session?.destroy()
        if asked {
            NSApp.reply(toApplicationShouldTerminate: true)
        } else {
            NSApp.terminate(nil)
        }
    }

    /// The system, or the app itself, asks the app to end: the core is asked to quit, which saves
    /// the windows open, and the app ends once it has ended the session. While the core offers no
    /// quit, as while it loads the app's state at the start, there is nothing to save or wait for.
    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        if ended { return .terminateNow }
        if asked { return .terminateLater }
        guard windows?.quit() == true else { return .terminateNow }
        asked = true
        return .terminateLater
    }

    /// The working tree of each window may have changed while another app was in front.
    func applicationDidBecomeActive(_: Notification) {
        windows?.activated()
    }

    /// The app stays with no window open, as an app of documents does on macOS: File › New Window
    /// opens one (docs/adr/0236-a-machine-has-windows-and-a-repository-opens-in-its-own.md).
    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_: Notification) {
        session?.destroy()
    }
}

let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.regular)
// The Dock reads the icon of an app the system has registered. One started by its executable,
// as `zig build run` starts it, is not, so the app sets the icon of its bundle itself.
if let url = Bundle.main.url(forResource: "GitDesk", withExtension: "icns"), let icon = NSImage(contentsOf: url) {
    NSApplication.shared.applicationIconImage = icon
}
NSApplication.shared.run()
