// The shell effects: what the core asks the platform to do, such as opening a file, copying a
// text or moving a removed repository's folder to the Trash. An effect this shell doesn't
// implement fails; none is left without an answer. A failure is an error of the machine and
// what the platform said, if anything: the core words it (ADR 0065).

import AppKit
import CGitDesk
import UniformTypeIdentifiers

/// Why an effect failed: the error, and what the platform said, as it worded it, or "".
struct Failure {
    var error: gd_error_id
    var said = ""
}

enum Effects {
    /// Runs `effect` and reports to `core` that it is done, or why it isn't.
    static func run(_ effect: Effect, on core: Core) {
        if let request = gd_effect_External_Open(effect.c)?.pointee {
            return open(request) { core.finish(effect, failure: $0, gd_resolve_External_Open) }
        }
        if let copy = gd_effect_Clipboard_Copy(effect.c)?.pointee {
            NSPasteboard.general.clearContents()
            let copied = NSPasteboard.general.setString(text(copy.text), forType: .string)
            return core.finish(effect, failure: copied ? nil : Failure(error: GD_ERROR_Shell_Refused),
                               gd_resolve_Clipboard_Copy)
        }
        if let folder = gd_effect_Folder_Trash(effect.c)?.pointee {
            return trash(text(folder.path)) { core.finish(effect, failure: $0, gd_resolve_Folder_Trash) }
        }
        core.fail(effect, Failure(error: GD_ERROR_Shell_Unsupported))
    }

    /// Moves the folder at `path` to the Trash, and calls `done` on the main thread with why it
    /// couldn't, or nil.
    private static func trash(_ path: String, _ done: @escaping (Failure?) -> Void) {
        guard FileManager.default.fileExists(atPath: path) else { return done(Failure(error: GD_ERROR_Path_Missing)) }
        DispatchQueue.global(qos: .userInitiated).async {
            var failure: Failure?
            do {
                try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
            } catch {
                failure = Failure(error: GD_ERROR_Shell_Refused, said: error.localizedDescription)
            }
            DispatchQueue.main.async { done(failure) }
        }
    }

    /// The global config file of git, where git, run with this shell's `HOME` and
    /// `XDG_CONFIG_HOME` (`Core.create`), writes it: `~/.gitconfig`, or the one under the XDG
    /// config folder where only that one is there.
    private static func gitConfig() -> String? {
        let environment = ProcessInfo.processInfo.environment
        guard let home = environment["HOME"], !home.isEmpty else { return nil }
        let classic = (home as NSString).appendingPathComponent(".gitconfig")
        let base = environment["XDG_CONFIG_HOME"].flatMap { $0.isEmpty ? nil : $0 }
            ?? (home as NSString).appendingPathComponent(".config")
        let xdg = ((base as NSString).appendingPathComponent("git") as NSString).appendingPathComponent("config")
        let files = FileManager.default
        return !files.fileExists(atPath: classic) && files.fileExists(atPath: xdg) ? xdg : classic
    }

    /// Opens what `request` names, and calls `done` on the main thread with why it couldn't, or nil.
    /// The case its tag names holds the path; the others are NULL. Git's global config is opened
    /// in the editor, from where git keeps it. A help topic is not opened: no place of the help
    /// is known.
    private static func open(_ request: gd_OpenRequest, _ done: @escaping (Failure?) -> Void) {
        let named: String? = switch request.tag {
        case GD_OpenRequest_fileManager: request.fileManager.map { text($0) }
        case GD_OpenRequest_defaultProgram: request.defaultProgram.map { text($0) }
        case GD_OpenRequest_editor: request.editor.map { text($0) }
        case GD_OpenRequest_terminal: request.terminal.map { text($0) }
        case GD_OpenRequest_gitConfig: gitConfig()
        default: nil
        }
        guard let path = named else { return done(Failure(error: GD_ERROR_Shell_Unsupported)) }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
            return done(Failure(error: GD_ERROR_Path_Missing))
        }
        let url = URL(fileURLWithPath: path)
        let workspace = NSWorkspace.shared
        let refused = Failure(error: GD_ERROR_Shell_Refused)
        switch request.tag {
        case GD_OpenRequest_fileManager:
            // A file is revealed in its folder; a folder is opened.
            if isDirectory.boolValue { return done(workspace.open(url) ? nil : refused) }
            workspace.activateFileViewerSelecting([url])
            done(nil)
        case GD_OpenRequest_defaultProgram:
            done(workspace.open(url) ? nil : refused)
        case GD_OpenRequest_editor, GD_OpenRequest_gitConfig:
            guard let editor = workspace.urlForApplication(toOpen: .plainText) else { return done(refused) }
            open(url, with: editor, done)
        case GD_OpenRequest_terminal:
            guard let terminal = workspace.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else {
                return done(refused)
            }
            open(url, with: terminal, done)
        default:
            done(Failure(error: GD_ERROR_Shell_Unsupported))
        }
    }

    /// Opens `url` with the application at `application`; `done` gets what the platform said if it couldn't.
    private static func open(_ url: URL, with application: URL, _ done: @escaping (Failure?) -> Void) {
        NSWorkspace.shared.open([url], withApplicationAt: application, configuration: NSWorkspace.OpenConfiguration()) {
            _, error in
            let failure = error.map { Failure(error: GD_ERROR_Shell_Refused, said: $0.localizedDescription) }
            DispatchQueue.main.async { done(failure) }
        }
    }
}
