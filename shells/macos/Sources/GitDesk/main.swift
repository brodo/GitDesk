// GitDesk for macOS: an AppKit shell on the Zig core. It draws what the core's events say and
// reports what the user does; it holds no rule and runs no git.

import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var core: Core?
    private var shell: Shell?
    private var script: UIScript?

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
        self.core = core
        self.shell = shell
        core.start()
        NSApp.activate(ignoringOtherApps: true)
        script = UIScript(shell: shell, core: core)
        script?.start()
    }

    @objc private func quit() {
        shell?.quit()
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
