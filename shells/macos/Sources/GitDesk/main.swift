// GitDesk for macOS: an AppKit shell on the Zig core. It draws what the core's events say and
// reports what the user does; it holds no rule and runs no git.

import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var core: Core?
    private var shell: Shell?
    private var script: UIScript?
    /// The core ended the session, and is destroyed: the app ends now.
    private var ended = false
    /// The system asked the app to end, which answers once the core has ended the session.
    private var asked = false

    func applicationDidFinishLaunching(_: Notification) {
        guard let core = Core() else {
            let alert = NSAlert()
            alert.messageText = "GitDesk can't start"
            alert.informativeText = "The core could not be created."
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        let shell = Shell(core: core)
        NSApp.mainMenu = MainMenu.make(shell: shell, quit: #selector(quit), target: self)
        core.receive = { [weak shell] event in shell?.receive(event) }
        shell.ended = { [weak self] in self?.end() }
        self.core = core
        self.shell = shell
        core.start()
        NSApp.activate(ignoringOtherApps: true)
        script = UIScript(shell: shell, core: core)
        script?.start()
    }

    /// The Quit item and its key ask the core to quit (`Shell.quit`).
    @objc private func quit() {
        if shell?.quit() != true { NSApp.terminate(nil) }
    }

    /// The core ended the session, on the main thread, outside its callback: the core is destroyed,
    /// then the app ends, or answers the system that asked it to.
    private func end() {
        ended = true
        core?.destroy()
        if asked {
            NSApp.reply(toApplicationShouldTerminate: true)
        } else {
            NSApp.terminate(nil)
        }
    }

    /// The system, or the app itself, asks the app to end: the core is asked to quit, and the app
    /// ends once it has ended the session. Before a view is shown there is nothing to wait for.
    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        if ended { return .terminateNow }
        guard shell?.quit() == true else { return .terminateNow }
        asked = true
        return .terminateLater
    }

    /// The working tree may have changed while another app was in front.
    func applicationDidBecomeActive(_: Notification) {
        shell?.activated()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
        true
    }

    func applicationWillTerminate(_: Notification) {
        core?.destroy()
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
