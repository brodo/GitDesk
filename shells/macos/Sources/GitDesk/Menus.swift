// The menus: those of a menu view or a foldout of the machine, and the menu bar. An item is
// there, or enabled, while the event offers its action. The words are the core's, but for those
// of the platform: the app and Edit menus, the names of the menus, Finder and the default program.

import AppKit
import CGitDesk

enum Menus {
    /// Whether a menu draws `view`: the menu of a changed file, and the list of branches.
    static func draws(_ view: gd_view_id) -> Bool {
        view == GD_VIEW_ChangedFileContextMenu || view == GD_VIEW_BranchListFoldout
    }

    /// A menu of a view, and whether the user chose one of its items.
    final class Open: NSObject {
        let menu = NSMenu()
        private(set) var chosen = false
        private var sends: [() -> Void] = []

        /// Adds an item with the title `title` that runs `send`, if `shown` offers `action`.
        func add(_ title: String, id: String, action: gd_action_id, in shown: Shown, on: Bool = false,
                 send: @escaping () -> Void) {
            guard shown.can(action) else { return }
            let item = NSMenuItem(title: title, action: #selector(picked(_:)), keyEquivalent: "")
            item.target = self
            item.tag = sends.count
            item.identifier = NSUserInterfaceItemIdentifier(id)
            item.state = on ? .on : .off
            sends.append(send)
            menu.addItem(item)
        }

        /// A separator, where items come before it.
        func separate() {
            if let last = menu.items.last, !last.isSeparatorItem { menu.addItem(.separator()) }
        }

        @objc private func picked(_ item: NSMenuItem) {
            chosen = true
            sends[item.tag]()
        }
    }

    static func make(_ shown: Shown, core: Core) -> Open {
        let open = Open()
        if let model = gd_shown_ChangedFileContextMenu(shown.event.c)?.pointee {
            open.add(GD_TEXT_discard_changes, id: "menu.discard", action: GD_ACTION_changes_file_discard, in: shown) {
                core.send(gd_send_changes_file_discard)
            }
            open.add(GD_TEXT_ignore_file, id: "menu.ignore", action: GD_ACTION_changes_file_ignore, in: shown) {
                core.send(gd_send_changes_file_ignore)
            }
            if let ignoreExtension = optional(model.has_ignoreExtension, model.ignoreExtension) {
                open.add(ignoreExtension, id: "menu.ignoreExtension", action: GD_ACTION_changes_file_ignoreExtension,
                         in: shown) { core.send(gd_send_changes_file_ignoreExtension) }
            }
            open.separate()
            open.add(GD_TEXT_copy_path, id: "menu.copyPath", action: GD_ACTION_file_copyPath, in: shown) {
                core.send(gd_send_file_copyPath)
            }
            open.add(GD_TEXT_copy_relative_path, id: "menu.copyRelativePath", action: GD_ACTION_file_copyRelativePath,
                     in: shown) { core.send(gd_send_file_copyRelativePath) }
            open.separate()
            open.add("Reveal in Finder", id: "menu.reveal", action: GD_ACTION_file_reveal, in: shown) {
                core.send(gd_send_file_reveal)
            }
            open.add(GD_TEXT_open_in_editor, id: "menu.openInEditor", action: GD_ACTION_file_openInEditor, in: shown) {
                core.send(gd_send_file_openInEditor)
            }
            open.add("Open with Default Program", id: "menu.openDefault", action: GD_ACTION_file_openDefault,
                     in: shown) { core.send(gd_send_file_openDefault) }
        } else if let model = gd_shown_BranchListFoldout(shown.event.c)?.pointee {
            let branches = model.has_branches != 0 ? list(model.branches, model.branches_len) : list(nil, 0)
            for branch in branches {
                let name = text(branch.name)
                open.add(name, id: "branch:\(name)", action: GD_ACTION_branch_checkout, in: shown,
                         on: branch.current != 0) { core.send(branch: name, gd_send_branch_checkout) }
            }
            open.separate()
            open.add(GD_TEXT_new_branch_ellipsis, id: "menu.newBranch", action: GD_ACTION_branch_new_open, in: shown) {
                core.send(gd_send_branch_new_open)
            }
        }
        return open
    }
}

/// The menu bar. Its items send actions through the shell, which enables each while the event
/// offers its action; the keyboard shortcuts are the platform's way to reach them.
enum MainMenu {
    struct Entry {
        let action: gd_action_id
        let send: Send
    }

    /// The items that send an action, by their tag, which is the index here plus one.
    private static var entries: [Entry] = []

    /// The entry of an item of the menu bar, nil for an item of the platform.
    static func entry(of item: NSMenuItem) -> Entry? {
        item.tag > 0 && item.tag <= entries.count ? entries[item.tag - 1] : nil
    }

    static func make(shell: Shell, quit: Selector, target: AnyObject) -> NSMenu {
        func item(_ title: String, _ action: gd_action_id, _ send: @escaping Send, key: String = "",
                  modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            entries.append(Entry(action: action, send: send))
            let item = NSMenuItem(title: title, action: #selector(Shell.menuBarItem(_:)), keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            item.target = shell
            item.tag = entries.count
            return item
        }

        let main = NSMenu()
        let app = NSMenu()
        app.addItem(item(GD_TEXT_about_title, GD_ACTION_app_about_open, gd_send_app_about_open))
        app.addItem(.separator())
        app.addItem(item("Settings…", GD_ACTION_app_settings_open, gd_send_app_settings_open, key: ","))
        app.addItem(.separator())
        app.addItem(withTitle: "Quit GitDesk", action: quit, keyEquivalent: "q").target = target

        let file = NSMenu(title: "File")
        file.addItem(item(GD_TEXT_new_branch_ellipsis, GD_ACTION_branch_new_open, gd_send_branch_new_open,
                          key: "n", modifiers: [.command, .shift]))
        file.addItem(item(GD_TEXT_add_local_repository_ellipsis, GD_ACTION_repository_addLocal_open,
                          gd_send_repository_addLocal_open, key: "o"))

        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(.separator())
        edit.addItem(item(GD_TEXT_discard_all_changes_ellipsis, GD_ACTION_changes_discardAll,
                          gd_send_changes_discardAll, key: "\u{8}", modifiers: [.command, .shift]))

        let view = NSMenu(title: "View")
        view.addItem(item(GD_TEXT_changes, GD_ACTION_view_changes, gd_send_view_changes, key: "1"))
        view.addItem(item(GD_TEXT_history, GD_ACTION_view_history, gd_send_view_history, key: "2"))
        view.addItem(.separator())
        view.addItem(item(GD_TEXT_view_conflicts, GD_ACTION_conflicts_view, gd_send_conflicts_view))

        for menu in [app, file, edit, view] {
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        return main
    }
}
