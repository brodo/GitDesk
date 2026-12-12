// The menus: those of a menu view or a foldout of the machine, and the menu bar. An item is
// there, or enabled, while the event offers its action. The words are the core's, but for those
// of the platform: the app, File, Edit, View, Window and Help menus and their standard items,
// Finder and the default program (ADR 0098).

import AppKit
import CGitDesk

/// An item of the menu of a view that the menu bar has too, for what is selected: its title, the
/// identifier of the view's item (`menu.<id>`), its action and what it sends. The menu bar's item
/// is `menubar.<action>`.
struct SharedItem {
    let title: String
    let id: String
    let action: gd_action_id
    let send: Send
}

/// The groups of items the menu of a view and the menu bar share, each in its order, spelled once
/// (docs/adr/0259-the-menu-bar-acts-on-what-is-selected.md). An item a model words takes the
/// model's title in the view's menu, and the menu bar's while a main view's model words it.
@MainActor
enum SharedItems {
    /// A changed file's items that change the changes; the one that ignores its extension, which a
    /// model words, follows them.
    static let changedFile = [
        SharedItem(title: GD_TEXT_discard_changes, id: "discard", action: GD_ACTION_changes_file_discard,
                   send: gd_send_changes_file_discard),
        SharedItem(title: GD_TEXT_stash_file, id: "stashFile", action: GD_ACTION_changes_file_stash,
                   send: gd_send_changes_file_stash),
        SharedItem(title: GD_TEXT_ignore_file, id: "ignore", action: GD_ACTION_changes_file_ignore,
                   send: gd_send_changes_file_ignore),
    ]
    /// A file of the stash's item that brings its change back, the stash kept.
    static let stashFile = [
        SharedItem(title: GD_TEXT_restore_file, id: "restoreFile", action: GD_ACTION_stashFile_restore,
                   send: gd_send_stashFile_restore),
    ]
    /// A file's items that copy its path.
    static let filePath = [
        SharedItem(title: GD_TEXT_copy_path, id: "copyPath", action: GD_ACTION_file_copyPath,
                   send: gd_send_file_copyPath),
        SharedItem(title: GD_TEXT_copy_relative_path, id: "copyRelativePath",
                   action: GD_ACTION_file_copyRelativePath, send: gd_send_file_copyRelativePath),
    ]
    /// The items of the diff's text that show more of the file or less.
    static let diffExpand = [
        SharedItem(title: GD_TEXT_expand_whole_file, id: "expandWholeFile", action: GD_ACTION_diff_expandWholeFile,
                   send: gd_send_diff_expandWholeFile),
        SharedItem(title: GD_TEXT_collapse_expanded_lines, id: "collapseExpanded",
                   action: GD_ACTION_diff_collapseExpanded, send: gd_send_diff_collapseExpanded),
    ]
    /// A commit's items that write a branch with it, cherry-picking it among them, the changes
    /// committed as its fixup or its squash and the autosquash that folds those in among them;
    /// Reorder counts the commits it moves where a model words it.
    static let commitWrites = [
        SharedItem(title: GD_TEXT_amend_commit_ellipsis, id: "amend", action: GD_ACTION_commit_amend,
                   send: gd_send_commit_amend),
        SharedItem(title: GD_TEXT_reset_to_commit_ellipsis, id: "reset", action: GD_ACTION_commit_reset,
                   send: gd_send_commit_reset),
        SharedItem(title: GD_TEXT_checkout_commit, id: "checkoutCommit", action: GD_ACTION_commit_checkout,
                   send: gd_send_commit_checkout),
        SharedItem(title: GD_TEXT_reorder_commit, id: "reorder", action: GD_ACTION_commit_reorder,
                   send: gd_send_commit_reorder),
        SharedItem(title: GD_TEXT_edit_commit_message_ellipsis, id: "editMessage", action: GD_ACTION_commit_editMessage,
                   send: gd_send_commit_editMessage),
        SharedItem(title: GD_TEXT_create_fixup_commit, id: "createFixup", action: GD_ACTION_commit_createFixup,
                   send: gd_send_commit_createFixup),
        SharedItem(title: GD_TEXT_create_squash_commit, id: "createSquash", action: GD_ACTION_commit_createSquash,
                   send: gd_send_commit_createSquash),
        SharedItem(title: GD_TEXT_autosquash, id: "autosquash", action: GD_ACTION_history_autosquash,
                   send: gd_send_history_autosquash),
        SharedItem(title: GD_TEXT_revert_changes_in_commit, id: "revert", action: GD_ACTION_commit_revert,
                   send: gd_send_commit_revert),
        SharedItem(title: GD_TEXT_cherry_pick_commit_ellipsis, id: "cherryPick", action: GD_ACTION_commit_cherryPick,
                   send: gd_send_commit_cherryPick),
    ]
    /// A commit's items that make a branch or a tag of it; those that delete its tags, which a
    /// model words, follow them.
    static let commitMakes = [
        SharedItem(title: GD_TEXT_create_branch_from_commit_ellipsis, id: "createBranch",
                   action: GD_ACTION_commit_createBranch, send: gd_send_commit_createBranch),
        SharedItem(title: GD_TEXT_create_tag_ellipsis, id: "createTag", action: GD_ACTION_commit_createTag,
                   send: gd_send_commit_createTag),
    ]
    /// A commit's items of its files: shown as they were at it, as a ZIP, and its patch.
    static let commitFiles = [
        SharedItem(title: GD_TEXT_view_repository_at_commit, id: "viewFiles", action: GD_ACTION_commit_viewFiles,
                   send: gd_send_commit_viewFiles),
        SharedItem(title: GD_TEXT_export_as_zip_ellipsis, id: "exportZip", action: GD_ACTION_commit_exportZip,
                   send: gd_send_commit_exportZip),
        SharedItem(title: GD_TEXT_save_as_patch_ellipsis, id: "savePatch", action: GD_ACTION_commit_savePatch,
                   send: gd_send_commit_savePatch),
    ]
    /// A commit's items that copy its sha and its tag.
    static let commitCopies = [
        SharedItem(title: GD_TEXT_copy_sha, id: "copySha", action: GD_ACTION_commit_copySha,
                   send: gd_send_commit_copySha),
        SharedItem(title: GD_TEXT_copy_tag, id: "copyTag", action: GD_ACTION_commit_copyTag,
                   send: gd_send_commit_copyTag),
    ]
    /// An entry of the reflog's items: a branch made at its commit, and the current branch reset
    /// to it.
    static let reflogEntry = [
        SharedItem(title: GD_TEXT_create_branch_from_entry_ellipsis, id: "reflogCreateBranch",
                   action: GD_ACTION_reflog_createBranch, send: gd_send_reflog_createBranch),
        SharedItem(title: GD_TEXT_reset_to_entry_ellipsis, id: "reflogReset", action: GD_ACTION_reflog_reset,
                   send: gd_send_reflog_reset),
    ]
}

@MainActor
enum Menus {
    /// The views a menu draws: the menus of a changed file, a file of a commit, a file of the
    /// stash, a file of the area Files, a commit, a branch, a remote, a remote's branch, a worktree,
    /// a submodule, an entry of the reflog and the gutter and the text of a diff, the remote's menu, the
    /// strategies of the merge of a comparison, the options of the next commit, the commit
    /// templates, the list of repositories and the list of the branches to compare with.
    static func draws(_ view: gd_view_id) -> Bool {
        [GD_VIEW_ChangedFileContextMenu, GD_VIEW_CommittedFileContextMenu, GD_VIEW_StashFileContextMenu,
         GD_VIEW_TreeFileContextMenu, GD_VIEW_CommitContextMenu,
         GD_VIEW_BranchContextMenu, GD_VIEW_RemoteContextMenu, GD_VIEW_RemoteBranchContextMenu,
         GD_VIEW_WorktreeContextMenu, GD_VIEW_SubmoduleContextMenu, GD_VIEW_ReflogEntryContextMenu,
         GD_VIEW_DiffGutterContextMenu, GD_VIEW_DiffTextContextMenu,
         GD_VIEW_RemoteActionMenu, GD_VIEW_MergeStrategyMenu, GD_VIEW_CommitOptionsMenu,
         GD_VIEW_CommitTemplatesMenu, GD_VIEW_RepositoryListFoldout, GD_VIEW_CompareListFoldout].contains(view)
    }

    /// A menu of a view, and whether the user chose one of its items.
    @MainActor
    final class Open: NSObject, NSMenuDelegate {
        let menu = NSMenu()
        private(set) var chosen = false
        private var sends: [() -> Void] = []
        /// Draws the items again from the event `shown`, while the menu is open, where its items
        /// follow what is typed into it; nil for a menu drawn once.
        var refresh: ((Shown) -> Void)?
        /// What runs as the menu opens.
        var opened: (() -> Void)?

        override init() {
            super.init()
            menu.delegate = self
            // An item is enabled unless it says otherwise.
            menu.autoenablesItems = false
        }

        /// Adds an item with the title `title` that runs `send`, if `shown` offers `action`; with
        /// `subtitle` under it and `badge` at its trailing end. Where `dims`, an item whose action is
        /// not offered is there and dimmed, as the guidelines let Copy be.
        func add(_ title: String, id: String, action: gd_action_id, in shown: Shown, on: Bool = false,
                 subtitle: String? = nil, badge: String? = nil, dims: Bool = false, send: @escaping () -> Void) {
            guard shown.can(action) || dims else { return }
            let item = NSMenuItem(title: title, action: #selector(picked(_:)), keyEquivalent: "")
            item.target = self
            item.tag = sends.count
            item.identifier = NSUserInterfaceItemIdentifier(id)
            item.isEnabled = shown.can(action)
            item.explain(action, in: shown)
            item.state = on ? .on : .off
            item.subtitle = subtitle
            item.badge = badge.map { NSMenuItemBadge(string: $0) }
            sends.append(send)
            menu.addItem(item)
        }

        /// Adds the items of a group the menu bar shares, each where `shown` offers its action, with
        /// the title `titled` gives it.
        func add(_ items: [SharedItem], in shown: Shown, core: Core, titled: (SharedItem) -> String = \.title) {
            for item in items {
                add(titled(item), id: "menu.\(item.id)", action: item.action, in: shown) { core.send(item.send) }
            }
        }

        /// The item that takes the place of the last one while Option is held, where its action is
        /// offered.
        func addAlternate(_ title: String, id: String, action: gd_action_id, in shown: Shown,
                          subtitle: String, send: @escaping () -> Void) {
            guard shown.can(action), menu.items.last?.isSeparatorItem == false else { return }
            add(title, id: id, action: action, in: shown, subtitle: subtitle, send: send)
            guard let item = menu.items.last else { return }
            item.isAlternate = true
            item.keyEquivalentModifierMask = .option
        }

        /// Adds the items `build` adds as the submenu `title`, where it adds any.
        func addSubmenu(_ title: String, id: String, build: () -> Void) {
            let start = menu.items.count
            build()
            let items = Array(menu.items[start...])
            guard !items.isEmpty else { return }
            items.forEach(menu.removeItem)
            let submenu = NSMenu(title: title)
            submenu.autoenablesItems = false
            items.forEach(submenu.addItem)
            let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            parent.identifier = NSUserInterfaceItemIdentifier(id)
            parent.submenu = submenu
            menu.addItem(parent)
        }

        /// A separator, where items come before it.
        func separate() {
            if let last = menu.items.last, !last.isSeparatorItem { menu.addItem(.separator()) }
        }

        /// Takes away a separator at the end, where no item came after it.
        func trim() {
            if let last = menu.items.last, last.isSeparatorItem { menu.removeItem(last) }
        }

        /// A dimmed item that says `title` and does nothing.
        func note(_ title: String, id: String) {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.identifier = NSUserInterfaceItemIdentifier(id)
            item.isEnabled = false
            menu.addItem(item)
        }

        /// Takes away the items after `kept`, the first of the menu, which has nothing to send.
        func removeItems(after kept: NSMenuItem) {
            while let last = menu.items.last, last !== kept { menu.removeItem(last) }
            sends = []
        }

        /// Closes the menu and runs `send`, as a choice of one of its items does.
        func choose(_ send: () -> Void) {
            chosen = true
            menu.cancelTracking()
            send()
        }

        func menuWillOpen(_: NSMenu) {
            opened?()
        }

        @objc private func picked(_ item: NSMenuItem) {
            chosen = true
            sends[item.tag]()
        }
    }

    static func make(_ shown: Shown, core: Core) -> Open {
        let open = Open()
        // The menu is the top view: it reads its own entry.
        let top = shown.top
        if let model = gd_model_ChangedFileContextMenu(top)?.pointee {
            for item in SharedItems.changedFile {
                open.add([item], in: shown, core: core)
                // The files checked, beside the file alone.
                if item.action == GD_ACTION_changes_file_stash {
                    open.add(GD_TEXT_stash_checked_files, id: "menu.stashChecked",
                             action: GD_ACTION_changes_stashChecked, in: shown) {
                        core.send(gd_send_changes_stashChecked)
                    }
                }
            }
            if let ignoreExtension = optional(model.has_ignoreExtension, model.ignoreExtension) {
                open.add(ignoreExtension, id: "menu.ignoreExtension", action: GD_ACTION_changes_file_ignoreExtension,
                         in: shown) { core.send(gd_send_changes_file_ignoreExtension) }
            }
            // Track with Git LFS, or Untrack, of the file and of its extension, as the model words
            // them: beside the items that ignore it, as both write a file of git's rules for paths.
            open.add(text(model.lfs), id: "menu.lfs", action: GD_ACTION_changes_file_lfs, in: shown) {
                core.send(gd_send_changes_file_lfs)
            }
            if let lfsExtension = optional(model.has_lfsExtension, model.lfsExtension) {
                open.add(lfsExtension, id: "menu.lfsExtension", action: GD_ACTION_changes_file_lfsExtension,
                         in: shown) { core.send(gd_send_changes_file_lfsExtension) }
            }
            open.separate()
            fileItems(open, shown: shown, core: core)
        } else if let model = gd_model_DiffGutterContextMenu(top)?.pointee {
            // The item of the lines counts them; rows without a changed line have the hunk's alone.
            if let discardLines = optional(model.has_discardLines, model.discardLines) {
                open.add(discardLines, id: "menu.discardLines", action: GD_ACTION_diff_line_discard, in: shown) {
                    core.send(gd_send_diff_line_discard)
                }
            }
            open.add(GD_TEXT_discard_hunk_ellipsis, id: "menu.discardHunk", action: GD_ACTION_diff_hunk_discard,
                     in: shown) { core.send(gd_send_diff_hunk_discard) }
            // Over the diff of a commit, the commit its params name.
            if shown.can(GD_ACTION_commit_copySha) || shown.can(GD_ACTION_commit_copyTag) { open.separate() }
            copyCommitItems(open, shown: shown, core: core)
        } else if shown.view == GD_VIEW_DiffTextContextMenu {
            // Copy, dimmed with no text selected, and Select All of the side clicked, in the
            // platform's words; showing the whole file, or hiding again what that showed.
            let side = gd_view_params_DiffTextContextMenu(top)
                .flatMap { optional($0.pointee.has_side, $0.pointee.side) }
            open.add("Copy", id: "menu.copy", action: GD_ACTION_diff_copy, in: shown, dims: true) {
                core.send(gd_send_diff_copy)
            }
            open.add("Select All", id: "menu.selectAll", action: GD_ACTION_diff_text_selectAll, in: shown) {
                core.send(gd_DiffTextSide(side: side), gd_send_diff_text_selectAll)
            }
            open.separate()
            open.add(SharedItems.diffExpand, in: shown, core: core)
            open.trim()
        } else if shown.view == GD_VIEW_CommittedFileContextMenu || shown.view == GD_VIEW_TreeFileContextMenu {
            fileItems(open, shown: shown, core: core)
        } else if shown.view == GD_VIEW_StashFileContextMenu {
            open.add(SharedItems.stashFile, in: shown, core: core)
        } else if let model = gd_model_CommitContextMenu(top)?.pointee {
            commitItems(open, model, shown: shown, core: core)
        } else if shown.view == GD_VIEW_BranchContextMenu {
            // Checking the branch out; renaming it, copying its name, pinning or unpinning it and
            // exporting its files; deleting it. The global actions act on the branch of the menu while it is open.
            open.add(GD_TEXT_check_out, id: "menu.checkOut", action: GD_ACTION_branch_checkoutSelected, in: shown) {
                core.send(gd_send_branch_checkoutSelected)
            }
            open.add(GD_TEXT_checkout_in_new_worktree_ellipsis, id: "menu.checkoutInWorktree",
                     action: GD_ACTION_branch_checkoutInWorktree, in: shown) {
                core.send(gd_send_branch_checkoutInWorktree)
            }
            open.separate()
            open.add(GD_TEXT_rename_ellipsis, id: "menu.renameBranch", action: GD_ACTION_branch_rename_open,
                     in: shown) { core.send(gd_send_branch_rename_open) }
            open.add(GD_TEXT_copy_branch_name, id: "menu.copyBranchName", action: GD_ACTION_branch_copyName,
                     in: shown) { core.send(gd_send_branch_copyName) }
            open.add(GD_TEXT_pin, id: "menu.pinBranch", action: GD_ACTION_branch_pin, in: shown) {
                core.send(gd_send_branch_pin)
            }
            open.add(GD_TEXT_unpin, id: "menu.unpinBranch", action: GD_ACTION_branch_unpin, in: shown) {
                core.send(gd_send_branch_unpin)
            }
            // The branch it is stacked on, or none, the one it is on checked.
            if let model = gd_model_BranchContextMenu(top)?.pointee {
                open.addSubmenu(GD_TEXT_parent_branch, id: "menu.parentBranch") {
                    for item in list(model.parents, model.parents_len) {
                        let pick = ParentPick(item)
                        open.add(pick.title, id: "menu.parentBranch:\(pick.parent ?? "")",
                                 action: GD_ACTION_branch_parent_set, in: shown, on: pick.checked) {
                            pick.send(core)
                        }
                    }
                }
            }
            // The branch and those under it onto their parents, where one of them is not on its
            // parent's tip.
            open.add(GD_TEXT_restack, id: "menu.restack", action: GD_ACTION_branch_restack, in: shown) {
                core.send(gd_send_branch_restack)
            }
            // Of a branch of a kind of git-flow's, its Finish, which names it, as Tower's has it.
            if let finish = gd_model_BranchContextMenu(top).flatMap({
                optional($0.pointee.has_gitFlowFinish, $0.pointee.gitFlowFinish)
            }) {
                open.add(finish, id: "menu.gitFlowFinish", action: GD_ACTION_gitflow_finish_open, in: shown) {
                    core.send(gd_send_gitflow_finish_open)
                }
            }
            open.add(GD_TEXT_export_as_zip_ellipsis, id: "menu.exportZip", action: GD_ACTION_branch_exportZip,
                     in: shown) { core.send(gd_send_branch_exportZip) }
            open.separate()
            open.add(GD_TEXT_delete_ellipsis, id: "menu.deleteBranch", action: GD_ACTION_branch_delete_open,
                     in: shown) { core.send(gd_send_branch_delete_open) }
            open.trim()
        } else if shown.view == GD_VIEW_RemoteContextMenu {
            // Fetching the remote, named as the core words it; renaming it and editing its URL;
            // removing it, each sent with the remote of the menu's params.
            if let model = gd_model_RemoteContextMenu(top)?.pointee {
                open.add(text(model.fetch), id: "menu.fetchRemote", action: GD_ACTION_remote_fetchRemote,
                         in: shown) { core.send(gd_send_remote_fetchRemote) }
                open.separate()
            }
            let remote = gd_view_params_RemoteContextMenu(top).map { text($0.pointee.remote) } ?? ""
            open.add(GD_TEXT_rename_ellipsis, id: "menu.renameRemote", action: GD_ACTION_remote_rename_open,
                     in: shown) { core.send(remote, gd_send_remote_rename_open) }
            open.add(GD_TEXT_edit_url_ellipsis, id: "menu.editRemoteUrl", action: GD_ACTION_remote_editUrl_open,
                     in: shown) { core.send(remote, gd_send_remote_editUrl_open) }
            open.separate()
            open.add(GD_TEXT_remove_ellipsis, id: "menu.removeRemote", action: GD_ACTION_remote_remove_open,
                     in: shown) { core.send(remote, gd_send_remote_remove_open) }
            open.trim()
        } else if shown.view == GD_VIEW_RemoteBranchContextMenu {
            // Checking out the local branch that tracks it, or one made for it; copying its name, the
            // remote's before it. The global actions act on the branch of the menu while it is open.
            open.add(GD_TEXT_check_out, id: "menu.checkOut", action: GD_ACTION_branch_checkoutSelected, in: shown) {
                core.send(gd_send_branch_checkoutSelected)
            }
            open.separate()
            open.add(GD_TEXT_copy_branch_name, id: "menu.copyBranchName", action: GD_ACTION_branch_copyName,
                     in: shown) { core.send(gd_send_branch_copyName) }
            open.trim()
        } else if let model = gd_model_RemoteActionMenu(top)?.pointee {
            open.add(text(model.fetch.title), id: "menu.fetch", action: GD_ACTION_remote_fetch, in: shown,
                     subtitle: optional(model.fetch.has_description, model.fetch.description)) {
                core.send(gd_send_remote_fetch)
            }
            open.add(text(model.forcePush.title), id: "menu.forcePush", action: GD_ACTION_remote_forcePush, in: shown,
                     subtitle: optional(model.forcePush.has_description, model.forcePush.description)) {
                core.send(gd_send_remote_forcePush)
            }
        } else if let model = gd_model_RepositoryListFoldout(top)?.pointee {
            // The filter at the top, over the repositories it shows, which follow each keystroke
            // while the menu is open.
            let filter = MenuFilter(open: open, text: text(model.filter), id: "repositoryList.filter") { typed in
                core.send(typed, gd_send_repositoryList_filter)
            }
            filter.show(GD_ACTION_repositoryList_filter, in: shown) { [unowned open] shown in
                repositoryItems(open, filter: filter, shown: shown, core: core)
            }
        } else if let model = gd_model_CompareListFoldout(top)?.pointee {
            // The same: the filter over the branches it shows.
            let filter = MenuFilter(open: open, text: text(model.filter), id: "compareList.filter") { typed in
                core.send(typed, gd_send_compareList_filter)
            }
            filter.show(GD_ACTION_compareList_filter, in: shown) { [unowned open] shown in
                compareItems(open, filter: filter, shown: shown, core: core)
            }
        } else if shown.view == GD_VIEW_WorktreeContextMenu {
            // Switching to the worktree, absent on the one open; removing it and showing its folder.
            open.add(GD_TEXT_switch_to_worktree, id: "menu.switchWorktree", action: GD_ACTION_worktree_switch,
                     in: shown) { core.send(gd_send_worktree_switch) }
            open.separate()
            open.add(GD_TEXT_remove_ellipsis, id: "menu.removeWorktree", action: GD_ACTION_worktree_remove,
                     in: shown) { core.send(gd_send_worktree_remove) }
            open.add("Show in Finder", id: "menu.showInFinder", action: GD_ACTION_worktree_showInFinder, in: shown) {
                core.send(gd_send_worktree_showInFinder)
            }
        } else if shown.view == GD_VIEW_SubmoduleContextMenu {
            // Opening it in a window of its own, absent on one not initialized; updating it.
            open.add(GD_TEXT_open_in_new_window, id: "menu.openSubmodule", action: GD_ACTION_submodule_open,
                     in: shown) { core.send(gd_send_submodule_open) }
            open.separate()
            open.add(GD_TEXT_update_submodule, id: "menu.updateSubmodule", action: GD_ACTION_submodule_update,
                     in: shown) { core.send(gd_send_submodule_update) }
            open.separate()
            open.add(GD_TEXT_remove_ellipsis, id: "menu.removeSubmodule", action: GD_ACTION_submodule_remove,
                     in: shown) { core.send(gd_send_submodule_remove) }
        } else if shown.view == GD_VIEW_ReflogEntryContextMenu {
            // A branch made at the entry's commit; the current branch reset to it, absent while
            // something waits.
            open.add(SharedItems.reflogEntry, in: shown, core: core)
        } else if let model = gd_model_MergeStrategyMenu(top)?.pointee {
            for choice in list(model.strategies, model.strategies_len) {
                let strategy = choice.strategy
                open.add(text(gd_MergeStrategy_text(strategy)), id: "strategy:\(strategy.rawValue)",
                         action: GD_ACTION_merge_strategy_select, in: shown, on: choice.selected != 0,
                         subtitle: text(choice.description)) {
                    core.send(gd_MergeStrategyChoice(strategy: strategy), gd_send_merge_strategy_select)
                }
            }
        } else if let model = gd_model_CommitOptionsMenu(top)?.pointee {
            // The options of the next commit in the model's words, each checked while it is on.
            for item in list(model.items, model.items_len) {
                let option = item.option
                open.add(text(item.label), id: "commitOption:\(option.rawValue)",
                         action: GD_ACTION_commitOptions_toggle, in: shown, on: item.on != 0) {
                    core.send(gd_CommitOptionToggle(option: option), gd_send_commitOptions_toggle)
                }
            }
        } else if let model = gd_model_CommitTemplatesMenu(top)?.pointee {
            // The templates by their names, git's first, then Edit Templates… after a separator. A
            // pick replaces the message, which ⌘Z brings back
            // (docs/adr/0292-gitdesk-keeps-commit-templates-of-its-own.md).
            let fields = gd_form_CommitMessageForm(shown.window)?.pointee
            let summary = fields.flatMap { optional($0.has_summary, $0.summary) } ?? ""
            let description = fields.flatMap { optional($0.has_description, $0.description) } ?? ""
            for (place, item) in list(model.items, model.items_len).enumerated() {
                let pick = item.pick
                open.add(text(item.name), id: "commitTemplate:\(place)", action: GD_ACTION_commitTemplate_pick,
                         in: shown) {
                    undoable(summary: summary, description: description, core: core)
                    core.send(pick, gd_send_commitTemplate_pick)
                }
            }
            open.separate()
            open.add(GD_TEXT_edit_templates_ellipsis, id: "commitTemplates.edit",
                     action: GD_ACTION_commitTemplates_edit, in: shown) { core.send(gd_send_commitTemplates_edit) }
        }
        return open
    }

    /// The message the commit form held before a template replaced it, `summary` and
    /// `description`, comes back with ⌘Z, as the person's edits of the two fields, as a text field
    /// undoes an edit.
    /// The items of the list of repositories under its filter, drawn again from each event while
    /// the list is open: the repositories the filter shows by name, with their folder under it,
    /// the one open checked, or the core's sentence while it shows none; after them, a group that
    /// adds one, as GitHub Desktop's Add button under its list offers, in its order and in the
    /// File menu's words (docs/decisions.md).
    private static func repositoryItems(_ open: Open, filter: MenuFilter, shown: Shown, core: Core) {
        guard let model = gd_model_RepositoryListFoldout(shown.top)?.pointee else { return }
        open.removeItems(after: filter.item)
        let current = optional(model.has_current, model.current)
        filter.first = nil
        // The groups' sections, each under a header with its name, Other last; one with none
        // while no group holds a repository (ADR 0296).
        for (place, section) in list(model.sections, model.sections_len).enumerated() {
            if let header = optional(section.has_header, section.header) {
                if place > 0 { open.separate() }
                let item = NSMenuItem.sectionHeader(title: text(header))
                item.identifier = NSUserInterfaceItemIdentifier("repositoryList.header:\(place)")
                open.menu.addItem(item)
            }
            repositoryRows(open, filter: filter, section: section, current: current, shown: shown, core: core)
        }
        if model.noneFound != 0 { open.note(GD_TEXT_no_repository_found, id: "repositoryList.noneFound") }
        open.separate()
        let adds: [(String, String, gd_action_id, Send)] = [
            (GD_TEXT_clone_repository_ellipsis, "menu.cloneRepository", GD_ACTION_repository_clone_open,
             gd_send_repository_clone_open),
            (GD_TEXT_new_repository_ellipsis, "menu.newRepository", GD_ACTION_repository_create_open,
             gd_send_repository_create_open),
            (GD_TEXT_add_local_repository_ellipsis, "menu.addLocalRepository",
             GD_ACTION_repository_addLocal_open, gd_send_repository_addLocal_open),
        ]
        for (title, id, action, send) in adds {
            open.add(title, id: id, action: action, in: shown) { core.send(send) }
        }
        // Edit Groups… opens the settings at the pane Repositories, as Edit Templates… ends the menu
        // of the commit templates.
        open.separate()
        open.add(GD_TEXT_edit_groups_ellipsis, id: "repositoryList.editGroups",
                 action: GD_ACTION_repositoryList_editGroups, in: shown) {
            core.send(gd_send_repositoryList_editGroups)
        }
        open.trim()
    }

    /// The rows of the repositories of one section of the list, each with its alternate.
    private static func repositoryRows(_ open: Open, filter: MenuFilter, section: gd_RepositorySection,
                                       current: String?, shown: Shown, core: Core) {
        for repository in list(section.repositories, section.repositories_len) {
            let path = text(repository.path)
            if filter.first == nil, shown.can(GD_ACTION_repository_select) {
                filter.first = { core.send(path, gd_send_repository_select) }
            }
            open.add(text(repository.name), id: "repository:\(path)", action: GD_ACTION_repository_select,
                     in: shown, on: path == current, subtitle: path) {
                core.send(path, gd_send_repository_select)
            }
            // With Option held, the row opens the repository in a window of its own.
            open.addAlternate(text(repository.inNewWindow), id: "repository.newWindow:\(path)",
                              action: GD_ACTION_repository_openInNewWindow, in: shown, subtitle: path) {
                core.send(path, gd_send_repository_openInNewWindow)
            }
        }
    }

    /// The items of the list of the branches to compare with under its filter, drawn again from each
    /// event while the list is open: the branches the filter shows by name, their counts against the
    /// current branch as each one's badge, as GitHub Desktop's rows have them, the one compared
    /// checked, or the core's sentence while it shows none; after a separator End Comparison while a
    /// comparison is shown. A row and End Comparison send the history's actions, which close the
    /// list first.
    private static func compareItems(_ open: Open, filter: MenuFilter, shown: Shown, core: Core) {
        guard let model = gd_model_CompareListFoldout(shown.top)?.pointee else { return }
        let history = shown.drawing(shown.main)
        open.removeItems(after: filter.item)
        let compared = optional(model.has_compared, model.compared)
        filter.first = nil
        for branch in list(model.branches, model.branches_len) {
            let name = text(branch.name)
            if filter.first == nil, history.can(GD_ACTION_compare_branch_select) {
                filter.first = { core.send(name, gd_send_compare_branch_select) }
            }
            open.add(name, id: "compareBranch:\(name)", action: GD_ACTION_compare_branch_select, in: history,
                     on: name == compared, badge: optional(branch.has_badge, branch.badge)) {
                core.send(name, gd_send_compare_branch_select)
            }
        }
        if model.noneFound != 0 { open.note(GD_TEXT_no_branch_found, id: "compareList.noneFound") }
        open.separate()
        open.add(GD_TEXT_end_comparison_item, id: "compareList.end", action: GD_ACTION_compare_clear, in: history) {
            core.send(gd_send_compare_clear)
        }
        open.trim()
    }

    private static func undoable(summary: String, description: String, core: Core) {
        guard let undo = NSApp.keyWindow?.undoManager else { return }
        let form = GD_FORM_CommitMessageForm
        undo.registerUndo(withTarget: core) { core in
            core.edit(form, summary, gd_edit_CommitMessageForm_summary)
            core.edit(form, description, gd_edit_CommitMessageForm_description)
        }
        undo.setActionName(GD_TEXT_commit_templates)
    }

    /// The items of a file's menu that copy its path and open it: the core's words, and the
    /// platform's for Finder and the default program.
    private static func fileItems(_ open: Open, shown: Shown, core: Core) {
        open.add(SharedItems.filePath, in: shown, core: core)
        open.separate()
        open.add("Reveal in Finder", id: "menu.reveal", action: GD_ACTION_file_reveal, in: shown) {
            core.send(gd_send_file_reveal)
        }
        open.add(GD_TEXT_open_in_editor, id: "menu.openInEditor", action: GD_ACTION_file_openInEditor, in: shown) {
            core.send(gd_send_file_openInEditor)
        }
        open.add("Open with Default Program", id: "menu.openDefault", action: GD_ACTION_file_openDefault,
                 in: shown) { core.send(gd_send_file_openDefault) }
        // Left out while the settings name no diff tool.
        open.add(GD_TEXT_open_in_diff_tool, id: "menu.openInDiffTool", action: GD_ACTION_file_openInDiffTool,
                 in: shown) { core.send(gd_send_file_openInDiffTool) }
        open.add(GD_TEXT_show_file_history, id: "menu.fileHistory", action: GD_ACTION_file_history, in: shown) {
            core.send(gd_send_file_history)
        }
    }

    /// The items of a commit's menu, in three groups, as the guidelines have about three: those that
    /// write a branch with the commit, cherry-picking it among them; those that make a branch or a
    /// tag of it; and those that take it out of GitDesk, to a file or by copying its sha or its tag.
    private static func commitItems(_ open: Open, _ model: gd_CommitMenuModel, shown: Shown, core: Core) {
        // Reorder counts the commits it moves, in the model's words.
        open.add(SharedItems.commitWrites, in: shown, core: core) { item in
            item.action == GD_ACTION_commit_reorder ? text(model.reorder) : item.title
        }
        open.separate()
        // The core gives Create Branch the menu's commit as the start of the branch.
        open.add(SharedItems.commitMakes, in: shown, core: core)
        if let deleteTag = optional(model.has_deleteTag, model.deleteTag) {
            open.add(deleteTag, id: "menu.deleteTag", action: GD_ACTION_tag_delete, in: shown) {
                core.send(gd_send_tag_delete)
            }
        }
        // A commit with several tags has an item per tag too.
        for item in list(model.deleteTags, model.deleteTags_len) {
            let tag = text(item.tag)
            open.add(text(item.title), id: "menu.deleteTag:\(tag)", action: GD_ACTION_tag_deleteOne, in: shown) {
                core.send(tag, gd_send_tag_deleteOne)
            }
        }
        open.separate()
        // Its files as they were, as a ZIP and its patch, or that of the commits selected with it,
        // then the files of each of its tags, beside copying.
        open.add(SharedItems.commitFiles, in: shown, core: core)
        for item in list(model.exportTags, model.exportTags_len) {
            let tag = text(item.tag)
            open.add(text(item.title), id: "menu.exportZip:\(tag)", action: GD_ACTION_tag_exportZip, in: shown) {
                core.send(tag, gd_send_tag_exportZip)
            }
        }
        copyCommitItems(open, shown: shown, core: core)
        // Its author's commits alone, last, as Show File History ends a file's menu: an action of
        // the history under the menu, which the core closes first.
        if let author = optional(model.has_authorCommits, model.authorCommits) {
            let email = text(author.author)
            open.separate()
            open.add(text(author.title), id: "menu.authorCommits", action: GD_ACTION_history_author,
                     in: shown.drawing(shown.main)) {
                core.send(gd_send_history_author) { text in gd_AuthorChoice(author: text(email)) }
            }
            open.trim()
        }
    }

    /// The items that copy the sha and the tag of the commit a menu names.
    private static func copyCommitItems(_ open: Open, shown: Shown, core: Core) {
        open.add(SharedItems.commitCopies, in: shown, core: core)
    }
}

/// An item of the submenu Parent Branch: it sends `branch.parent.set` with its branch and the
/// parent it stacks it on, or none.
final class ParentPick: NSObject {
    let branch: String
    let parent: String?
    let title: String
    let checked: Bool

    /// What an item shows and sends, by which the menu bar knows its items changed.
    struct Key: Equatable {
        let branch: String
        let parent: String?
        let title: String
        let checked: Bool
    }

    var key: Key { Key(branch: branch, parent: parent, title: title, checked: checked) }

    init(_ item: gd_BranchParentItem) {
        branch = text(item.branch)
        parent = optional(item.has_parent, item.parent)
        title = text(item.title)
        checked = item.checked != 0
    }

    @MainActor
    func send(_ core: Core) {
        core.send(gd_send_branch_parent_set) { text in
            let (hasParent, parent) = text.optional(self.parent)
            return gd_BranchParentPick(branch: text(branch), has_parent: hasParent, parent: parent)
        }
    }
}

/// The filter at the top of a list a menu shows, the repositories' or the branches' to compare
/// with: a search field in an item of its own, with the core's placeholder "Filter", which takes
/// the focus as the list opens, its text selected, as GitHub Desktop's does. It sends its text at
/// each keystroke, the list's items under it are drawn again from each event while the menu is
/// open, and Return picks the first row the list shows while it has a text, as GitHub Desktop's
/// Enter does (docs/decisions.md).
@MainActor
final class MenuFilter: NSObject, NSSearchFieldDelegate {
    let field = NSSearchField()
    let item = NSMenuItem()
    /// Picks the first row the list shows; nil while it shows none.
    var first: (() -> Void)?
    private unowned let open: Menus.Open
    private let sends: (String) -> Void
    private var sent: String

    /// The filter of the menu `open`, with the text `text`, whose field has the identifier `id`;
    /// `sends` sends a text typed.
    init(open: Menus.Open, text: String, id: String, sends: @escaping (String) -> Void) {
        self.open = open
        self.sends = sends
        sent = text
        super.init()
        field.placeholderString = GD_TEXT_filter
        field.setAccessibilityIdentifier(id)
        field.stringValue = text
        field.sendsSearchStringImmediately = true
        field.delegate = self
        field.target = self
        field.action = #selector(searched)
        // The field is inset as a menu's items are, in a view as wide as the menu's rows.
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 32))
        field.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(field)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 14),
            field.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -14),
            field.centerYAnchor.constraint(equalTo: box.centerYAnchor),
        ])
        box.autoresizingMask = .width
        item.view = box
        item.identifier = NSUserInterfaceItemIdentifier("\(id)Item")
    }

    /// Puts the filter at the top of the menu, enabled while `shown` offers `action`, with the rows
    /// `rows` draws under it from this event and from each while the menu is open; it takes the
    /// focus as the menu opens.
    func show(_ action: gd_action_id, in shown: Shown, rows: @escaping (Shown) -> Void) {
        field.isEnabled = shown.can(action)
        open.menu.addItem(item)
        // The menu keeps the filter, which keeps the menu unowned.
        open.opened = { self.focus() }
        open.refresh = rows
        rows(shown)
    }

    /// The field takes the focus, its text selected, once the menu's window shows.
    func focus() {
        RunLoop.performOnMain { [weak self] in
            guard let field = self?.field else { return }
            field.window?.makeFirstResponder(field)
            field.currentEditor()?.selectAll(nil)
        }
    }

    func controlTextDidChange(_: Notification) {
        send()
    }

    /// The field's action: its clear button empties it, which sends the empty text.
    @objc private func searched() {
        send()
    }

    /// Return picks the first row shown, where the field has a text.
    func control(_: NSControl, textView _: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(NSResponder.insertNewline(_:)) else { return false }
        if !field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let first {
            open.choose(first)
        }
        return true
    }

    /// Sends the text of the field, unless it was sent last.
    private func send() {
        guard field.stringValue != sent else { return }
        sent = field.stringValue
        sends(field.stringValue)
    }
}

/// The menu bar. Its items send actions through the shell, which enables each while the event
/// offers its action; an item has GitHub Desktop's key on macOS, but where the guidelines leave
/// that key to the system, to Control or to a standard command, and an item GitHub Desktop lacks
/// may have a key of its own (docs/ux/macos-conventions.md, "Keyboard shortcuts"). Each item that
/// sends an action has the identifier `menubar.<action>`, for the script that drives the app; an
/// item of an area adds the area: `menubar.area.select.changes`.
@MainActor
enum MainMenu {
    struct Entry {
        let action: gd_action_id
        /// Sends the action, with the payload it builds.
        let send: (Core) -> Void
        /// The area `area.select` goes to: the item is enabled while the model's sidebar lists it.
        var area: gd_Area?
        /// The part of the sidebar the item shows or hides: it is checked while the model's sidebar
        /// says it is shown.
        var section: gd_SidebarSection?
        /// What of the history's model checks the item, an option of the history: with no history
        /// shown, it is not.
        var history: ((gd_HistoryModel) -> Bool)?
        /// What of the issues' model checks the item, their layout: with no issues shown, it is not.
        var issues: ((gd_IssuesModel) -> Bool)?
        /// Whether the item has a checkmark, which the model sets.
        var checks: Bool { section != nil || history != nil || issues != nil }
        /// What an item of a submenu the models fill sends in place of `send`, of the item picked.
        var pick: ((Core, NSMenuItem) -> Void)?
        /// What the item does in the window in place of sending, where it only moves the focus: it is
        /// enabled while the event offers `action`, which the control it focuses sends.
        var focus: ((Shell) -> Void)?
        /// What the item sends in place of `send`, from what the window shows: Move Up and Move Down
        /// of the card the board has selected.
        var act: ((Core, Shown) -> Void)?
        /// Whether what the window shows lets the item act, beside the event offering its action.
        var allows: ((Shown) -> Bool)?
    }

    /// The board's columns the main view of `shown` shows: none while the issues are laid out as the
    /// list, or none are shown.
    static func columns(_ shown: Shown) -> [IssueColumn] {
        guard let model = gd_model_IssuesView(shown.main)?.pointee else { return [] }
        return list(model.columns, model.columns_len).map { IssueColumn($0, labels: []) }
    }

    /// The card the board of `shown` has selected, where the event offers its move.
    static func selectedCard(_ shown: Shown) -> CardPlaces? {
        shown.can(GD_ACTION_issue_move) ? CardPlaces(selectedIn: columns(shown)) : nil
    }

    /// The items of Issue › Move to: the board's columns for the card it has selected, else, where
    /// the issues are laid out as the list, the detail's workflow states for the issue selected.
    static func moveTargets(_ shown: Shown) -> [CardMenu.Target] {
        if let places = selectedCard(shown) { return CardMenu.targets(places) }
        guard shown.can(GD_ACTION_issue_move), columns(shown).isEmpty,
              let model = gd_model_IssuesView(shown.main)?.pointee,
              let issue = optional(model.has_issue, model.issue) else { return [] }
        return CardMenu.targets(issue)
    }

    /// The items that send an action, by their tag, which is the index here plus one.
    private static var entries: [Entry] = []

    /// Branch › Update from {default}, whose title the models of the main views give.
    private static var updateFromDefault: NSMenuItem?

    /// The entry of an item of the menu bar, nil for an item of the platform.
    static func entry(of item: NSMenuItem) -> Entry? {
        item.tag > 0 && item.tag <= entries.count ? entries[item.tag - 1] : nil
    }

    /// Branch › Check Out, whose title the models of the main views give.
    private static var checkOut: NSMenuItem?

    /// Branch › Git-Flow › Finish, whose title the models of the main views give.
    private static var gitFlowFinish: NSMenuItem?

    /// Words the items a model names: that of the main view at the bottom of every stack, from its
    /// entry, under a view over it too. With no such main view, as with no window, the items have
    /// the core's words alone: "Update from Default Branch" and "Check Out".
    static func render(_ shown: Shown?) {
        let main = shown?.main
        let model = main.flatMap(RepositoryModel.init)
        updateFromDefault?.title = model?.updateFromDefault ?? GD_TEXT_update_from_default_branch
        checkOut?.title = model?.checkoutSelected ?? GD_TEXT_check_out
        gitFlowFinish?.title = model?.gitFlowFinish ?? GD_TEXT_finish_branch_ellipsis
        // The items for what is selected: the changes word the one that ignores the extension of
        // the file selected, the history Reorder and the one that deletes tags (ADR 0259).
        let changes = main.flatMap { gd_model_ChangesView($0) }?.pointee
        ignoreExtension?.title = changes.flatMap { optional($0.has_ignoreExtension, $0.ignoreExtension) }
            ?? GD_TEXT_ignore_extension_of_selected
        lfs?.title = changes.flatMap { optional($0.has_lfs, $0.lfs) } ?? GD_TEXT_track_with_git_lfs
        lfsExtension?.title = changes.flatMap { optional($0.has_lfsExtension, $0.lfsExtension) }
            ?? GD_TEXT_lfs_extension_of_selected
        let history = main.flatMap { gd_model_HistoryView($0) }?.pointee
        reorder?.title = history.map { text($0.reorder) } ?? GD_TEXT_reorder_commit
        deleteTag?.title = history.flatMap { optional($0.has_deleteTag, $0.deleteTag) } ?? GD_TEXT_delete_tag
        renderParents(model?.parentBranches ?? [])
        renderRemotes(model?.remotes ?? [])
        renderMoves(shown.map(moveTargets) ?? [])
    }

    /// Issue › Move to, its items the columns for the issue selected (`moveTargets`); with none, the item
    /// has no submenu and is dimmed. Its items are made again only where they changed.
    private static var moveTo: NSMenuItem?
    private static var moveTag = 0
    private static var movesShown: [CardMenu.Target] = []

    private static func renderMoves(_ targets: [CardMenu.Target]) {
        guard let moveTo, targets != movesShown || (moveTo.submenu == nil) != targets.isEmpty else { return }
        movesShown = targets
        guard !targets.isEmpty else {
            moveTo.submenu = nil
            return
        }
        moveTo.submenu = CardMenu.moveTo(targets, id: "menubar.issue.move.to") { move in
            // An item with no action is dimmed.
            let item = NSMenuItem(title: "", action: move == nil ? nil : #selector(Windows.menuBarItem(_:)),
                                  keyEquivalent: "")
            item.target = moveTo.target
            item.tag = moveTag
            item.representedObject = move.map(MovePick.init)
            return item
        }
    }

    /// Branch › Parent Branch, its items those the model of the main view gives for the branch
    /// checked out; with none, the item has no submenu and is dimmed. Its items are made again
    /// only where they changed, as each item validated renders the menu bar.
    private static var parentBranch: NSMenuItem?
    private static var parentTag = 0
    private static var parentsShown: [ParentPick.Key] = []

    private static func renderParents(_ picks: [ParentPick]) {
        guard let parentBranch else { return }
        let shown = picks.map(\.key)
        guard shown != parentsShown else { return }
        parentsShown = shown
        guard !picks.isEmpty else {
            parentBranch.submenu = nil
            return
        }
        let submenu = NSMenu(title: GD_TEXT_parent_branch)
        for pick in picks {
            let item = NSMenuItem(title: pick.title, action: #selector(Windows.menuBarItem(_:)), keyEquivalent: "")
            item.target = parentBranch.target
            item.tag = parentTag
            item.representedObject = pick
            item.state = pick.checked ? .on : .off
            item.identifier = NSUserInterfaceItemIdentifier("menubar.branch.parent.set.\(pick.parent ?? "")")
            submenu.addItem(item)
        }
        parentBranch.submenu = submenu
    }

    /// Repository › Remotes, an item for each remote the model of the main view lists, whose
    /// submenu has the items of a remote's menu that act on it but Fetch: Rename…, Edit URL… and
    /// Remove…, each sending its action with the remote. With none, the item has no submenu and is
    /// dimmed. Its items are made again only where the remotes changed.
    private static var remotesItem: NSMenuItem?
    /// The items of a remote's submenu: their titles, their actions, and the tags of their entries.
    private static var remoteItems: [(title: String, action: gd_action_id, tag: Int)] = []
    private static var remotesShown: [String] = []

    private static func renderRemotes(_ remotes: [String]) {
        guard let remotesItem, remotes != remotesShown || (remotesItem.submenu == nil) != remotes.isEmpty
        else { return }
        remotesShown = remotes
        guard !remotes.isEmpty else {
            remotesItem.submenu = nil
            return
        }
        let submenu = NSMenu(title: GD_TEXT_remotes)
        for remote in remotes {
            let actions = NSMenu(title: remote)
            for (index, entry) in remoteItems.enumerated() {
                // Remove… after a separator, as in a remote's menu.
                if index == remoteItems.count - 1 { actions.addItem(.separator()) }
                let item = NSMenuItem(title: entry.title, action: #selector(Windows.menuBarItem(_:)), keyEquivalent: "")
                item.target = remotesItem.target
                item.tag = entry.tag
                item.representedObject = remote
                item.identifier = NSUserInterfaceItemIdentifier(
                    "menubar.\(text(gd_action_name(entry.action))).\(remote)")
                actions.addItem(item)
            }
            let item = NSMenuItem(title: remote, action: nil, keyEquivalent: "")
            item.identifier = NSUserInterfaceItemIdentifier("menubar.remotes.\(remote)")
            item.submenu = actions
            submenu.addItem(item)
        }
        remotesItem.submenu = submenu
    }

    /// Branch › Ignore All *.txt Files, Commit › Reorder Commit and Delete Tag, whose titles the
    /// models of the main views give.
    private static var ignoreExtension: NSMenuItem?
    /// Branch › Track with Git LFS and Track All *.psd Files with Git LFS, or their Untrack.
    private static var lfs: NSMenuItem?
    private static var lfsExtension: NSMenuItem?
    private static var reorder: NSMenuItem?
    private static var deleteTag: NSMenuItem?

    /// Whether the entry can be chosen in `shown`: the event offers its action, and the sidebar of
    /// the model of the main view lists its area.
    static func enabled(_ entry: Entry, in shown: Shown) -> Bool {
        guard shown.can(entry.action) else { return false }
        if let allows = entry.allows, !allows(shown) { return false }
        guard let area = entry.area else { return true }
        guard let sidebar = RepositoryModel(shown.main)?.sidebar else { return false }
        return list(sidebar.areas, sidebar.areas_len).contains { $0.area == area }
    }

    /// Whether the item of `entry` is checked in `shown`: the sidebar of the model of the main view
    /// shows its part, or the history's model has its option. With no such model, none is.
    static func checked(_ entry: Entry, in shown: Shown?) -> Bool {
        if let option = entry.history {
            return shown.flatMap { gd_model_HistoryView($0.main) }.map { option($0.pointee) } ?? false
        }
        if let option = entry.issues {
            return shown.flatMap { gd_model_IssuesView($0.main) }.map { option($0.pointee) } ?? false
        }
        guard let section = entry.section, let sidebar = shown.flatMap({ RepositoryModel($0.main)?.sidebar }) else {
            return false
        }
        return list(sidebar.sections, sidebar.sections_len).contains { $0.section == section && $0.shown != 0 }
    }

    static func make(windows: Windows, quit: Selector, target: AnyObject) -> NSMenu {
        func item(_ title: String, _ action: gd_action_id, _ send: @escaping Send, key: String = "",
                  modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            add(title, Entry(action: action, send: { $0.send(send) }), id: text(gd_action_name(action)), key: key,
                modifiers: modifiers)
        }
        // An item of an area, which sends `area.select` with it.
        func areaItem(_ title: String, _ area: gd_Area, name: String, key: String) -> NSMenuItem {
            add(title, Entry(action: GD_ACTION_area_select,
                             send: { $0.send(gd_AreaChoice(area: area), gd_send_area_select) }, area: area),
                id: "\(text(gd_action_name(GD_ACTION_area_select))).\(name)", key: key, modifiers: .command)
        }
        func add(_ title: String, _ entry: Entry, id: String, key: String,
                 modifiers: NSEvent.ModifierFlags) -> NSMenuItem {
            entries.append(entry)
            let item = NSMenuItem(title: title, action: #selector(Windows.menuBarItem(_:)), keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            item.target = windows
            item.tag = entries.count
            item.identifier = NSUserInterfaceItemIdentifier("menubar.\(id)")
            return item
        }
        // Adds to `menu` the items of a group the menu of a view has too; the item of `action`, if
        // the group has it, is returned.
        @discardableResult
        func addShared(_ items: [SharedItem], to menu: NSMenu, returning action: gd_action_id? = nil) -> NSMenuItem? {
            var found: NSMenuItem?
            for shared in items {
                let made = item(shared.title, shared.action, shared.send)
                menu.addItem(made)
                if shared.action == action { found = made }
            }
            return found
        }
        let shifted: NSEvent.ModifierFlags = [.command, .shift]

        let main = NSMenu()
        let app = NSMenu(title: "GitDesk")
        app.addItem(item(GD_TEXT_about_title, GD_ACTION_app_about_open, gd_send_app_about_open))
        app.addItem(.separator())
        app.addItem(item("Settings…", GD_ACTION_app_settings_open, gd_send_app_settings_open, key: ","))
        // The link to the command line tool, after Settings…, as GitHub Desktop places it
        // (docs/adr/0294-a-command-line-tool-opens-a-repository-in-gitdesk.md).
        app.addItem(item(GD_TEXT_install_command_line_tool_ellipsis, GD_ACTION_commandLineTool_install,
                         gd_send_commandLineTool_install))
        app.addItem(.separator())
        // The platform's Services, which the system fills, and its items that hide and show apps.
        let services = NSMenu(title: "Services")
        let servicesItem = app.addItem(withTitle: "Services", action: nil, keyEquivalent: "")
        servicesItem.submenu = services
        servicesItem.identifier = NSUserInterfaceItemIdentifier("menubar.app.services")
        NSApp.servicesMenu = services
        app.addItem(.separator())
        let hide = app.addItem(withTitle: "Hide GitDesk", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        hide.identifier = NSUserInterfaceItemIdentifier("menubar.app.hide")
        let hideOthers = app.addItem(withTitle: "Hide Others",
                                     action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        hideOthers.identifier = NSUserInterfaceItemIdentifier("menubar.app.hideOthers")
        let showAll = app.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)),
                                  keyEquivalent: "")
        showAll.identifier = NSUserInterfaceItemIdentifier("menubar.app.showAll")
        app.addItem(.separator())
        // Quit asks the core, which takes it whatever runs and ends the session once the calls that
        // run have ended; not AppKit's `terminate:`, which does nothing while a window has a sheet.
        // The item's word is the platform's.
        let quitItem = app.addItem(withTitle: "Quit GitDesk", action: quit, keyEquivalent: "q")
        quitItem.target = target
        quitItem.identifier = NSUserInterfaceItemIdentifier("menubar.app.quit")

        let file = NSMenu(title: "File")
        // A window of no repository, the welcome or the blank slate: ⌥⌘N, since ⌘N is New
        // Repository…, as in GitHub Desktop.
        file.addItem(item("New Window", GD_ACTION_window_new, gd_send_window_new, key: "n",
                          modifiers: [.command, .option]))
        file.addItem(item(GD_TEXT_new_repository_ellipsis, GD_ACTION_repository_create_open,
                          gd_send_repository_create_open, key: "n"))
        file.addItem(item(GD_TEXT_add_local_repository_ellipsis, GD_ACTION_repository_addLocal_open,
                          gd_send_repository_addLocal_open, key: "o"))
        file.addItem(item(GD_TEXT_clone_repository_ellipsis, GD_ACTION_repository_clone_open,
                          gd_send_repository_clone_open, key: "o", modifiers: shifted))
        file.addItem(.separator())
        // The platform's Close, which asks the core to close the key window (`windowShouldClose`).
        let close = file.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        close.identifier = NSUserInterfaceItemIdentifier("menubar.window.close")
        // The items of the menu of a file, for the changed file or the file of a commit selected,
        // after Close, as Finder has its items of the item selected; each names the file, apart
        // from Repository's that open the repository's folder (ADR 0259).
        file.addItem(.separator())
        file.addItem(item(GD_TEXT_open_file_in_editor, GD_ACTION_file_openInEditor, gd_send_file_openInEditor))
        file.addItem(item("Open File with Default Program", GD_ACTION_file_openDefault, gd_send_file_openDefault))
        file.addItem(item(GD_TEXT_open_file_in_diff_tool, GD_ACTION_file_openInDiffTool,
                          gd_send_file_openInDiffTool))
        file.addItem(item("Reveal File in Finder", GD_ACTION_file_reveal, gd_send_file_reveal))
        file.addItem(item(GD_TEXT_show_file_history, GD_ACTION_file_history, gd_send_file_history))
        file.addItem(.separator())
        addShared(SharedItems.filePath, to: file)

        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        let copy = edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        copy.identifier = NSUserInterfaceItemIdentifier("menubar.edit.copy")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        let delete = edit.addItem(withTitle: "Delete", action: #selector(NSText.delete(_:)), keyEquivalent: "")
        delete.identifier = NSUserInterfaceItemIdentifier("menubar.edit.delete")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(.separator())
        // The platform's Find, which acts on the text finder of the responder that has one, the
        // find bar of the side of a diff that has the focus, and is disabled where none has.
        let find = NSMenu(title: "Find")
        let finds: [(String, NSTextFinder.Action, String, NSEvent.ModifierFlags, String)] = [
            ("Find…", .showFindInterface, "f", .command, "find"),
            ("Find Next", .nextMatch, "g", .command, "findNext"),
            ("Find Previous", .previousMatch, "g", shifted, "findPrevious"),
            ("Use Selection for Find", .setSearchString, "e", .command, "useSelectionForFind"),
        ]
        for (title, action, key, modifiers, id) in finds {
            let item = find.addItem(withTitle: title, action: #selector(NSTextView.performTextFinderAction(_:)),
                                    keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            item.tag = action.rawValue
            item.identifier = NSUserInterfaceItemIdentifier("menubar.edit.\(id)")
        }
        let jump = find.addItem(withTitle: "Jump to Selection",
                                action: #selector(NSTextView.centerSelectionInVisibleArea(_:)), keyEquivalent: "j")
        jump.identifier = NSUserInterfaceItemIdentifier("menubar.edit.jumpToSelection")
        // The platform's key of the search field, as Mail's Mailbox Search has it: the focus goes to
        // the issues' search field, while the event offers the search.
        find.addItem(.separator())
        find.addItem(add(GD_TEXT_search_issues_item,
                         Entry(action: GD_ACTION_issues_search, send: { _ in }, focus: { $0.focusSearch() }),
                         id: "issues.search", key: "f", modifiers: [.command, .option]))
        let findItem = edit.addItem(withTitle: "Find", action: nil, keyEquivalent: "")
        findItem.submenu = find
        findItem.identifier = NSUserInterfaceItemIdentifier("menubar.edit.findMenu")

        // Format, as Notes has it: the kinds of a paragraph, then Font's styles, then Add Link…, each
        // sent to the rich text editor with the focus, which checks the one in effect and disables
        // them elsewhere (docs/ux/macos-conventions.md, "A text edited in place").
        let format = NSMenu(title: "Format")
        func formatItem(_ title: String, _ action: Selector, tag: Int, id: String, key: String = "") -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.tag = tag
            item.identifier = NSUserInterfaceItemIdentifier("menubar.format.\(id)")
            return item
        }
        let kinds: [(String, RichTextView.Kind, String)] = [
            (GD_TEXT_body, .body, "body"), (GD_TEXT_heading_1, .heading1, "heading1"),
            (GD_TEXT_heading_2, .heading2, "heading2"), (GD_TEXT_heading_3, .heading3, "heading3"),
            (GD_TEXT_bulleted_list, .bulleted, "bulletedList"), (GD_TEXT_numbered_list, .numbered, "numberedList"),
            (GD_TEXT_checklist, .checklist, "checklist"), (GD_TEXT_quote, .quote, "quote"),
            (GD_TEXT_code_block, .codeBlock, "codeBlock"),
        ]
        for (title, kind, id) in kinds {
            if kind == .bulleted || kind == .quote { format.addItem(.separator()) }
            format.addItem(formatItem(title, #selector(RichTextView.formatKind(_:)), tag: kind.rawValue, id: id))
        }
        format.addItem(.separator())
        let font = NSMenu(title: "Font")
        let styles: [(String, RichTextView.Style, String, String)] = [
            (GD_TEXT_bold, .bold, "bold", "b"), (GD_TEXT_italic, .italic, "italic", "i"),
            (GD_TEXT_strikethrough, .strike, "strikethrough", ""), (GD_TEXT_code, .code, "code", ""),
        ]
        for (title, style, id, key) in styles {
            let made = formatItem(title, #selector(RichTextView.formatStyle(_:)), tag: style.rawValue, id: id,
                                  key: key)
            if style == .italic { italic = made }
            font.addItem(made)
        }
        let fontItem = format.addItem(withTitle: "Font", action: nil, keyEquivalent: "")
        fontItem.submenu = font
        fontItem.identifier = NSUserInterfaceItemIdentifier("menubar.format.font")
        format.addItem(formatItem(GD_TEXT_add_link_ellipsis, #selector(RichTextView.formatLink(_:)), tag: 0,
                                  id: "link", key: "k"))
        format.addItem(.separator())
        format.addItem(TableCommand.submenu(prefix: "menubar.format.table."))

        let view = NSMenu(title: "View")
        // Showing and hiding the toolbar is the window's, which words the item as the toolbar is,
        // with the platform's key; a window without one, the settings and About, disables it.
        let toolbar = view.addItem(withTitle: "Hide Toolbar", action: #selector(NSWindow.toggleToolbarShown(_:)),
                                   keyEquivalent: "t")
        toolbar.keyEquivalentModifierMask = [.command, .option]
        toolbar.identifier = NSUserInterfaceItemIdentifier("menubar.view.toolbar")
        // Showing and hiding the sidebar is the window's, in the platform's words, which the window
        // gives as the sidebar is (`WindowContent`): the key of the Finder and Mail.
        let sidebar = view.addItem(withTitle: "Hide Sidebar",
                                   action: #selector(NSSplitViewController.toggleSidebar(_:)),
                                   keyEquivalent: "s")
        sidebar.keyEquivalentModifierMask = [.control, .command]
        sidebar.identifier = NSUserInterfaceItemIdentifier("menubar.view.sidebar")
        view.addItem(.separator())
        // The areas of the repository, as the sidebar lists them, each its number as its key.
        for (area, name, key) in [(GD_Area_changes, "changes", "1"), (GD_Area_history, "history", "2"),
                                  (GD_Area_issues, "issues", "3"), (GD_Area_stash, "stash", "4"),
                                  (GD_Area_reflog, "reflog", "5"), (GD_Area_files, "files", "6")] {
            view.addItem(areaItem(text(gd_Area_text(area)), area, name: name, key: key))
        }
        view.addItem(.separator())
        // The parts of the sidebar a person shows or hides, each with the same title, checked
        // while it is shown, and no key.
        for (section, action, send) in [
            (GD_SidebarSection_issues, GD_ACTION_sidebar_issues_toggle, gd_send_sidebar_issues_toggle),
            (GD_SidebarSection_milestones, GD_ACTION_sidebar_milestones_toggle, gd_send_sidebar_milestones_toggle),
            (GD_SidebarSection_reflog, GD_ACTION_sidebar_reflog_toggle, gd_send_sidebar_reflog_toggle),
        ] {
            view.addItem(add(text(gd_SidebarSection_text(section)),
                             Entry(action: action, send: { $0.send(send) }, section: section),
                             id: text(gd_action_name(action)), key: "", modifiers: .command))
        }
        view.addItem(.separator())
        view.addItem(item(GD_TEXT_show_repository_list, GD_ACTION_repositoryList_open, gd_send_repositoryList_open,
                          key: "t"))
        view.addItem(item(GD_TEXT_diff_settings_ellipsis, GD_ACTION_diffSettings_open, gd_send_diffSettings_open))
        // The items of the menu of the diff's text that are no Edit's.
        addShared(SharedItems.diffExpand, to: view)
        view.addItem(.separator())
        // The history's options, as Finder's View has its sorts: the graph on or off, and the order
        // of the commits, each checked while it is so in the history's model, and no key.
        view.addItem(add(GD_TEXT_show_commit_graph,
                         Entry(action: GD_ACTION_history_graph_toggle,
                               send: { $0.send(gd_send_history_graph_toggle) }, history: { $0.showsGraph != 0 }),
                         id: text(gd_action_name(GD_ACTION_history_graph_toggle)), key: "", modifiers: .command))
        for (order, title, name) in [(GD_CommitOrder_date, GD_TEXT_sort_commits_by_date, "date"),
                                     (GD_CommitOrder_topology, GD_TEXT_sort_commits_by_topology, "topology")] {
            view.addItem(add(title, Entry(action: GD_ACTION_history_order_set,
                                          send: { $0.send(gd_HistoryOrder(order: order), gd_send_history_order_set) },
                                          history: { $0.order == order }),
                             id: "\(text(gd_action_name(GD_ACTION_history_order_set))).\(name)", key: "",
                             modifiers: .command))
        }
        // The history's commits of everyone again, while it lists one person's.
        view.addItem(item(GD_TEXT_show_everyones_commits, GD_ACTION_history_author_clear,
                          gd_send_history_author_clear))
        view.addItem(.separator())
        // How the issues are laid out, as Finder's View has its layouts, each checked while the
        // issues are so, and no key: ⌘1 to ⌘6 are the areas'.
        for (layout, name) in [(GD_IssuesLayout_list, "list"), (GD_IssuesLayout_board, "board")] {
            let choice = gd_IssuesLayoutChoice(issuesLayout: layout)
            view.addItem(add(text(gd_IssuesLayout_item(layout)),
                             Entry(action: GD_ACTION_issues_layout,
                                   send: { $0.send(choice, gd_send_issues_layout) },
                                   issues: { $0.layout == layout }),
                             id: "\(text(gd_action_name(GD_ACTION_issues_layout))).\(name)", key: "",
                             modifiers: .command))
        }
        view.addItem(item(GD_TEXT_edit_columns_item, GD_ACTION_issues_columns_open, gd_send_issues_columns_open))
        view.addItem(.separator())
        view.addItem(item(GD_TEXT_view_conflicts_ellipsis, GD_ACTION_conflicts_view, gd_send_conflicts_view))

        let repository = NSMenu(title: GD_TEXT_repository_menu)
        // ⌘P and ⇧⌘P are Print and Page Setup in Apple's table, which GitDesk doesn't have.
        repository.addItem(item(GD_TEXT_push, GD_ACTION_remote_push, gd_send_remote_push, key: "p"))
        repository.addItem(item(GD_TEXT_pull, GD_ACTION_remote_pull, gd_send_remote_pull, key: "p",
                                modifiers: shifted))
        repository.addItem(item(GD_TEXT_fetch, GD_ACTION_remote_fetch, gd_send_remote_fetch, key: "t",
                                modifiers: shifted))
        // Every remote, the one of a remote's menu among them, as Tower fetches all; no key.
        repository.addItem(item(GD_TEXT_fetch_all_remotes, GD_ACTION_remote_fetchAll, gd_send_remote_fetchAll))
        repository.addItem(item(GD_TEXT_remove_ellipsis, GD_ACTION_repository_remove_open,
                                gd_send_repository_remove_open, key: "\u{8}"))
        repository.addItem(.separator())
        // The repository open: copying its name and path, and opening its folder elsewhere, in the
        // platform's words for the Finder (ADR 0098).
        repository.addItem(item(GD_TEXT_copy_repository_name, GD_ACTION_repository_copyName,
                                gd_send_repository_copyName))
        repository.addItem(item(GD_TEXT_copy_repository_path, GD_ACTION_repository_copyPath,
                                gd_send_repository_copyPath))
        repository.addItem(.separator())
        // The alias it is shown under: given or changed in its dialog, and removed (ADR 0172).
        repository.addItem(item(GD_TEXT_edit_alias_ellipsis, GD_ACTION_repository_alias_edit,
                                gd_send_repository_alias_edit))
        repository.addItem(item(GD_TEXT_remove_alias, GD_ACTION_repository_alias_remove,
                                gd_send_repository_alias_remove))
        repository.addItem(.separator())
        // No key, as Xcode's Open Terminal at Location and Tower have none: GitHub Desktop's ⌃` takes
        // Control, which the system uses, and ` with Command is the system's.
        repository.addItem(item(GD_TEXT_open_in_terminal, GD_ACTION_repository_openInTerminal,
                                gd_send_repository_openInTerminal))
        repository.addItem(item("Show in Finder", GD_ACTION_repository_showInFinder,
                                gd_send_repository_showInFinder, key: "f", modifiers: shifted))
        repository.addItem(item(GD_TEXT_open_in_editor, GD_ACTION_repository_openInEditor,
                                gd_send_repository_openInEditor, key: "a", modifiers: shifted))
        // A program the person picks in the shell's chooser, under GitHub Desktop's key.
        repository.addItem(item(GD_TEXT_open_with_ellipsis, GD_ACTION_repository_openWith,
                                gd_send_repository_openWith, key: "a", modifiers: [.command, .option, .shift]))
        repository.addItem(.separator())
        repository.addItem(item(GD_TEXT_new_worktree_ellipsis, GD_ACTION_worktree_new_open,
                                gd_send_worktree_new_open))
        repository.addItem(item(GD_TEXT_add_remote_ellipsis, GD_ACTION_remote_add_open, gd_send_remote_add_open))
        // Remotes, a submenu of the remotes, each with the items of its menu that act on it but
        // Fetch, which send the remote their item carries (docs/ux/macos-conventions.md, The menu
        // bar).
        let remoteActions: [(String, gd_action_id, SendWith<gd_Remote>)] = [
            (GD_TEXT_rename_ellipsis, GD_ACTION_remote_rename_open, gd_send_remote_rename_open),
            (GD_TEXT_edit_url_ellipsis, GD_ACTION_remote_editUrl_open, gd_send_remote_editUrl_open),
            (GD_TEXT_remove_ellipsis, GD_ACTION_remote_remove_open, gd_send_remote_remove_open),
        ]
        remoteItems = remoteActions.map { title, action, send in
            entries.append(Entry(action: action, send: { _ in }, pick: { core, item in
                if let remote = item.representedObject as? String { core.send(remote, send) }
            }))
            return (title, action, entries.count)
        }
        let remotesMenuItem = NSMenuItem(title: GD_TEXT_remotes, action: nil, keyEquivalent: "")
        remotesMenuItem.target = windows
        remotesMenuItem.identifier = NSUserInterfaceItemIdentifier("menubar.repository.remotes")
        remotesItem = remotesMenuItem
        repository.addItem(remotesMenuItem)
        repository.addItem(item(GD_TEXT_add_submodule_ellipsis, GD_ACTION_submodule_add_open,
                                gd_send_submodule_add_open))
        // The toolbar's New Issue and Sync Issues while Issues is shown: ⌘I, GitHub Desktop's key of
        // its issue, as GitDesk styles no text, and ⌘R, Tower's key that reloads from the remote.
        let newIssueItem = item(GD_TEXT_new_issue_ellipsis, GD_ACTION_issue_new_open, gd_send_issue_new_open,
                                key: "i")
        newIssue = newIssueItem
        repository.addItem(newIssueItem)
        repository.addItem(item(GD_TEXT_sync_issues, GD_ACTION_issues_sync, gd_send_issues_sync, key: "r"))
        repository.addItem(.separator())
        repository.addItem(item(GD_TEXT_repository_settings_ellipsis, GD_ACTION_repository_settings_open,
                                gd_send_repository_settings_open))

        let branch = NSMenu(title: GD_TEXT_branch_menu)
        // Worded by the model of a main view: the branch of the row's menu, else the one shown.
        let checkOutItem = item(GD_TEXT_check_out, GD_ACTION_branch_checkoutSelected, gd_send_branch_checkoutSelected,
                                key: "k", modifiers: shifted)
        checkOut = checkOutItem
        branch.addItem(checkOutItem)
        branch.addItem(.separator())
        branch.addItem(item(GD_TEXT_new_branch_ellipsis, GD_ACTION_branch_new_open, gd_send_branch_new_open,
                            key: "n", modifiers: shifted))
        branch.addItem(item(GD_TEXT_rename_ellipsis, GD_ACTION_branch_rename_open, gd_send_branch_rename_open,
                            key: "r", modifiers: shifted))
        // The item of a branch's menu, which copies the current branch's name here.
        branch.addItem(item(GD_TEXT_copy_branch_name, GD_ACTION_branch_copyName, gd_send_branch_copyName))
        branch.addItem(item(GD_TEXT_delete_ellipsis, GD_ACTION_branch_delete_open, gd_send_branch_delete_open,
                            key: "d", modifiers: shifted))
        branch.addItem(item(GD_TEXT_review_branches_ellipsis, GD_ACTION_branch_review_open, gd_send_branch_review_open))
        // The submenu of a branch's menu, for the branch checked out; its items send the pick each
        // carries.
        entries.append(Entry(action: GD_ACTION_branch_parent_set, send: { _ in }, pick: { core, item in
            (item.representedObject as? ParentPick)?.send(core)
        }))
        parentTag = entries.count
        let parentItem = NSMenuItem(title: GD_TEXT_parent_branch, action: nil, keyEquivalent: "")
        parentItem.target = windows
        parentItem.identifier = NSUserInterfaceItemIdentifier("menubar.branch.parent")
        parentBranch = parentItem
        branch.addItem(parentItem)
        branch.addItem(item(GD_TEXT_restack, GD_ACTION_branch_restack, gd_send_branch_restack))
        // Git-Flow, a submenu: its setup, a branch of each kind started, and the branch checked out
        // finished, which the model names, each item dimmed where the repository's setup doesn't
        // offer it (docs/adr/0300-branches-follow-a-workflow.md).
        let gitFlow = NSMenu(title: GD_TEXT_git_flow)
        gitFlow.addItem(item(GD_TEXT_set_up_git_flow_ellipsis, GD_ACTION_gitflow_setup_open,
                             gd_send_gitflow_setup_open))
        gitFlow.addItem(item(GD_TEXT_edit_git_flow_ellipsis, GD_ACTION_gitflow_edit_open, gd_send_gitflow_edit_open))
        gitFlow.addItem(.separator())
        for (title, kind, name) in [
            (GD_TEXT_start_feature_ellipsis, GD_GitFlowKind_feature, "feature"),
            (GD_TEXT_start_bugfix_ellipsis, GD_GitFlowKind_bugfix, "bugfix"),
            (GD_TEXT_start_release_ellipsis, GD_GitFlowKind_release, "release"),
            (GD_TEXT_start_hotfix_ellipsis, GD_GitFlowKind_hotfix, "hotfix"),
        ] {
            gitFlow.addItem(add(title, Entry(action: GD_ACTION_gitflow_start_open, send: {
                $0.send(gd_GitFlowStart(kind: kind), gd_send_gitflow_start_open)
            }), id: "\(text(gd_action_name(GD_ACTION_gitflow_start_open))).\(name)", key: "", modifiers: .command))
        }
        gitFlow.addItem(.separator())
        let finish = item(GD_TEXT_finish_branch_ellipsis, GD_ACTION_gitflow_finish_open, gd_send_gitflow_finish_open)
        gitFlowFinish = finish
        gitFlow.addItem(finish)
        let gitFlowItem = NSMenuItem(title: GD_TEXT_git_flow, action: nil, keyEquivalent: "")
        gitFlowItem.identifier = NSUserInterfaceItemIdentifier("menubar.branch.gitFlow")
        gitFlowItem.submenu = gitFlow
        branch.addItem(gitFlowItem)
        branch.addItem(.separator())
        branch.addItem(item(GD_TEXT_discard_all_changes_ellipsis, GD_ACTION_changes_discardAll,
                            gd_send_changes_discardAll, key: "\u{8}", modifiers: shifted))
        branch.addItem(item(GD_TEXT_stash_all_changes, GD_ACTION_changes_stashAll, gd_send_changes_stashAll,
                            key: "s", modifiers: shifted))
        branch.addItem(item(GD_TEXT_stash_checked_files, GD_ACTION_changes_stashChecked,
                            gd_send_changes_stashChecked))
        // The item of the menu of a file of the stash, for the one selected (ADR 0259).
        addShared(SharedItems.stashFile, to: branch)
        // The changes included written to a patch, and a patch applied to the working tree.
        branch.addItem(item(GD_TEXT_create_patch_ellipsis, GD_ACTION_changes_createPatch, gd_send_changes_createPatch))
        branch.addItem(item(GD_TEXT_apply_patch_ellipsis, GD_ACTION_changes_applyPatch, gd_send_changes_applyPatch))
        branch.addItem(.separator())
        // The items of the menu of a changed file that change the changes, for the one selected
        // (ADR 0259); the one that ignores its extension is worded by the changes' model.
        addShared(SharedItems.changedFile, to: branch)
        let ignoreExtensionItem = item(GD_TEXT_ignore_extension_of_selected, GD_ACTION_changes_file_ignoreExtension,
                                       gd_send_changes_file_ignoreExtension)
        ignoreExtension = ignoreExtensionItem
        branch.addItem(ignoreExtensionItem)
        let lfsItem = item(GD_TEXT_track_with_git_lfs, GD_ACTION_changes_file_lfs, gd_send_changes_file_lfs)
        lfs = lfsItem
        branch.addItem(lfsItem)
        let lfsExtensionItem = item(GD_TEXT_lfs_extension_of_selected, GD_ACTION_changes_file_lfsExtension,
                                    gd_send_changes_file_lfsExtension)
        lfsExtension = lfsExtensionItem
        branch.addItem(lfsExtensionItem)
        branch.addItem(.separator())
        // Worded by the model of a main view, and by the core's words while none is.
        let update = item(GD_TEXT_update_from_default_branch, GD_ACTION_branch_updateFromDefault,
                          gd_send_branch_updateFromDefault, key: "u", modifiers: shifted)
        updateFromDefault = update
        branch.addItem(update)
        branch.addItem(item(GD_TEXT_compare_to_branch, GD_ACTION_branch_compare, gd_send_branch_compare,
                            key: "b", modifiers: shifted))
        branch.addItem(item(GD_TEXT_merge_into_current_branch_ellipsis, GD_ACTION_branch_merge_open,
                            gd_send_branch_merge_open, key: "m", modifiers: shifted))
        branch.addItem(item(GD_TEXT_squash_and_merge_into_current_branch_ellipsis, GD_ACTION_branch_squashMerge_open,
                            gd_send_branch_squashMerge_open, key: "h", modifiers: shifted))
        branch.addItem(item(GD_TEXT_rebase_current_branch_ellipsis, GD_ACTION_branch_rebase_open,
                            gd_send_branch_rebase_open, key: "e", modifiers: shifted))

        // The items of a commit's menu for the commit the history has selected, in its three
        // groups; Reorder for the commits selected, and one item that deletes every tag of the
        // commit, as a menu always shows the same items (ADR 0259). No item has a key: Copy SHA's
        // ⌘C would be Edit › Copy's.
        let commit = NSMenu(title: GD_TEXT_commit_menu)
        reorder = addShared(SharedItems.commitWrites, to: commit, returning: GD_ACTION_commit_reorder)
        commit.addItem(.separator())
        addShared(SharedItems.commitMakes, to: commit)
        let deleteTagItem = item(GD_TEXT_delete_tag, GD_ACTION_tag_delete, gd_send_tag_delete)
        deleteTag = deleteTagItem
        commit.addItem(deleteTagItem)
        commit.addItem(.separator())
        addShared(SharedItems.commitFiles, to: commit)
        addShared(SharedItems.commitCopies, to: commit)
        // The items of an entry's menu for the entry the reflog has selected, its commit's, after
        // those of a commit of the history, as Create Branch from Commit… and Reset to Commit… are
        // of the commit the history has selected.
        commit.addItem(.separator())
        addShared(SharedItems.reflogEntry, to: commit)

        // The items of a card's menu for the card the board has selected: Move to, whose items
        // send the move each carries, also for the issue the list has selected, and Move Up and
        // Move Down with keys no other item and no text takes (docs/ux/macos-conventions.md, "A
        // board of cards").
        let issue = NSMenu(title: GD_TEXT_issue_menu)
        entries.append(Entry(action: GD_ACTION_issue_move, send: { _ in }, pick: { core, item in
            (item.representedObject as? MovePick)?.move.send(core)
        }))
        moveTag = entries.count
        let moveToItem = NSMenuItem(title: GD_TEXT_move_to, action: nil, keyEquivalent: "")
        moveToItem.target = windows
        moveToItem.identifier = NSUserInterfaceItemIdentifier("menubar.issue.move.to")
        moveTo = moveToItem
        issue.addItem(moveToItem)
        issue.addItem(.separator())
        let arrows: [(String, String, String, (CardPlaces) -> CardMove?)] = [
            (GD_TEXT_move_up, "up", "\u{F700}", \.up), (GD_TEXT_move_down, "down", "\u{F701}", \.down),
        ]
        for (title, name, key, way) in arrows {
            issue.addItem(add(title, Entry(action: GD_ACTION_issue_move, send: { _ in },
                                           act: { core, shown in selectedCard(shown).flatMap(way)?.send(core) },
                                           allows: { selectedCard($0).flatMap(way) != nil }),
                              id: "issue.move.\(name)", key: key, modifiers: [.command, .option]))
        }

        // The platform's Window menu with its standard items, to which AppKit adds the windows.
        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        window.addItem(.separator())
        window.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)),
                       keyEquivalent: "")
        // Help: GitDesk Help first, to which AppKit adds the search of the menus, then after a
        // separator the keyboard shortcuts, a window of the app, and the issues. GitDesk Help and
        // Report Issue… open the page of the web the core names for their topic. None has a key:
        // ⇧⌘/ is the system's, which opens the search of the Help menu.
        let help = NSMenu(title: "Help")
        func helpItem(_ title: String, _ topic: gd_HelpTopic, name: String) -> NSMenuItem {
            // An action of the app, sent from any window or none: the core names the page of the topic.
            add(title, Entry(action: GD_ACTION_help_open,
                             send: { $0.send(gd_HelpOpen(topic: topic), gd_send_help_open) }),
                id: "\(text(gd_action_name(GD_ACTION_help_open))).\(name)", key: "", modifiers: .command)
        }
        help.addItem(helpItem(GD_TEXT_gitdesk_help, GD_HelpTopic_userGuides, name: "userGuides"))
        help.addItem(.separator())
        help.addItem(item(GD_TEXT_show_keyboard_shortcuts, GD_ACTION_app_keyboardShortcuts_open,
                          gd_send_app_keyboardShortcuts_open))
        help.addItem(helpItem(GD_TEXT_report_issue_ellipsis, GD_HelpTopic_reportIssue, name: "reportIssue"))

        let menus = [app, file, edit, format, view, repository, branch, commit, issue, window, help]
        for menu in menus {
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        // Read before AppKit adds its items, and before a model words an item.
        shortcuts = menus.compactMap { menu in
            let items = keyed(menu)
            return items.isEmpty ? nil : (menu.title, items)
        }
        // Listed with ⌘I, which it takes while a rich text editor has the focus. A window that becomes
        // key, as the main window does once a sheet ends with the focus in its editor, gives the key by
        // its own focus, as no editor of the sheet resigns it.
        italicTakesKey(false)
        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil,
                                               queue: .main) { _ in
            MainActor.assumeIsolated {
                let focus = NSApp.keyWindow?.firstResponder
                italicTakesKey(focus is RichTextView || (focus as? TableCellView)?.isEditable == true)
            }
        }
        NSApp.windowsMenu = window
        NSApp.helpMenu = help
        return main
    }

    /// Format › Font › Italic and Repository › New Issue…, which share ⌘I: one holds it at a time,
    /// as AppKit takes a key two items of the menu bar have from the one of its own Format menu.
    private static var italic: NSMenuItem?
    private static var newIssue: NSMenuItem?

    /// Gives ⌘I to Italic while a rich text editor has the focus, and to New Issue… otherwise.
    static func italicTakesKey(_ takes: Bool) {
        italic?.keyEquivalent = takes ? "i" : ""
        newIssue?.keyEquivalent = takes ? "" : "i"
    }

    /// An item of the menu bar that has a key, as the window Keyboard Shortcuts lists it: its
    /// title, its key as the menu writes it, and its identifier, where it has one.
    struct Shortcut {
        let title: String
        let keys: String
        let id: String?
    }

    /// The items of each menu that have a key, a submenu's among them, by the menu's title, in the
    /// order of the menu bar, as the menu bar is made; a menu with none is left out. The window
    /// Keyboard Shortcuts lists them, so it says what the menus do
    /// (docs/ux/macos-conventions.md, "The list of keyboard shortcuts").
    private(set) static var shortcuts: [(menu: String, items: [Shortcut])] = []

    /// The items of `menu` that have a key, in its order, those of its submenus in their place.
    private static func keyed(_ menu: NSMenu) -> [Shortcut] {
        menu.items.flatMap { item -> [Shortcut] in
            if let submenu = item.submenu { return keyed(submenu) }
            if item.keyEquivalent.isEmpty || item.isSeparatorItem { return [] }
            return [Shortcut(title: item.title, keys: keys(of: item), id: item.identifier?.rawValue)]
        }
    }

    /// The key of `item` as a menu writes it: its modifiers in the order Control, Option, Shift,
    /// Command, then the key. A capital letter is the key with Shift, as Redo's Z.
    static func keys(of item: NSMenuItem) -> String {
        let key = item.keyEquivalent
        var modifiers = item.keyEquivalentModifierMask
        if key != key.lowercased() { modifiers.insert(.shift) }
        let symbols: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"),
                                                          (.command, "⌘")]
        let written = symbols.filter { modifiers.contains($0.0) }.map(\.1).joined()
        return written + (keySymbols[key] ?? key.uppercased())
    }

    /// The keys a menu writes as a symbol.
    private static let keySymbols: [String: String] = [
        "\u{8}": "⌫", "\u{7f}": "⌫", "\u{F728}": "⌦", "\r": "↩", "\u{1b}": "⎋", "\t": "⇥",
        "\u{F700}": "↑", "\u{F701}": "↓",
    ]
}
