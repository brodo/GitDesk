// GitDesk for macOS: an AppKit shell on the Zig core. It draws what the core's events say and
// reports what the user does; it holds no rule and runs no git.

import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var core: Core?
    private var shell: Shell?
    private var script: UIScript?

    func applicationDidFinishLaunching(_: Notification) {
        NSApp.mainMenu = MainMenu.make(quit: #selector(quit), target: self)
        guard let core = Core() else {
            let alert = NSAlert()
            alert.messageText = "GitDesk can't start"
            alert.informativeText = "The core could not be created."
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        let shell = Shell(core: core)
        core.receive = { [weak shell] event in shell?.receive(event) }
        self.core = core
        self.shell = shell
        core.start()
        NSApp.activate(ignoringOtherApps: true)
        script = UIScript(activate: { [weak shell] in shell?.activated() }, quit: { [weak shell] in shell?.quit() },
                          menu: { [weak shell] in shell?.openedMenu })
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

/// The menus a text field needs to work: Quit, and Edit with its standard commands.
enum MainMenu {
    static func make(quit: Selector, target: AnyObject) -> NSMenu {
        let main = NSMenu()
        let app = NSMenu()
        app.addItem(withTitle: "Quit GitDesk", action: quit, keyEquivalent: "q").target = target
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        for menu in [app, edit] {
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        return main
    }
}

let delegate = AppDelegate()
NSApplication.shared.delegate = delegate
NSApplication.shared.setActivationPolicy(.regular)
NSApplication.shared.run()
