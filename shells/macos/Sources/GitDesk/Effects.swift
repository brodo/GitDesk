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
        if effect.c.pointee.effect_id == GD_EFFECT_External_Programs {
            return listPrograms(effect, on: core)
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

    /// The editors this shell knows, by their bundle identifiers, in the order the settings list
    /// those installed (ADR 0207).
    private static let editors = [
        "com.apple.TextEdit",
        "com.microsoft.VSCode",
        "com.apple.dt.Xcode",
        "com.sublimetext.4",
        "dev.zed.Zed",
        "com.barebones.bbedit",
        "com.panic.Nova",
    ]

    /// The terminals this shell knows, by their bundle identifiers.
    private static let terminals = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "com.mitchellh.ghostty",
        "net.kovidgoyal.kitty",
        "com.github.wez.wezterm",
        "dev.warp.Warp-Stable",
    ]

    /// Those of `known` that are installed, each by its bundle identifier and the name the system
    /// calls it: the bundle's display name, else its name, else that of its file.
    private static func installed(_ known: [String]) -> [(id: String, name: String)] {
        known.compactMap { id in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
            let bundle = Bundle(url: url)
            let name = ["CFBundleDisplayName", "CFBundleName"].lazy
                .compactMap { bundle?.object(forInfoDictionaryKey: $0) as? String }
                .first { !$0.isEmpty }
            return (id, name ?? url.deletingPathExtension().lastPathComponent)
        }
    }

    /// Answers `External.Programs` with the editors and the terminals this shell knows that are
    /// installed.
    private static func listPrograms(_ effect: Effect, on core: Core) {
        let (editors, terminals) = (installed(editors), installed(terminals))
        CText.lend { text in
            let programs: ([(id: String, name: String)]) -> [gd_Program] = { found in
                found.map { gd_Program(id: text($0.id), name: text($0.name)) }
            }
            let (editorList, terminalList) = (programs(editors), programs(terminals))
            editorList.withUnsafeBufferPointer { editorItems in
                terminalList.withUnsafeBufferPointer { terminalItems in
                    var result = gd_Programs(editors: editorItems.baseAddress, editors_len: editorItems.count,
                                             terminals: terminalItems.baseAddress, terminals_len: terminalItems.count)
                    core.finish(effect, result: &result, gd_resolve_External_Programs)
                }
            }
        }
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
    /// in the editor, from where git keeps it. An editor or a terminal is the one the request
    /// names by its bundle identifier, or the system's default; one that is not installed opens
    /// nothing. A help topic is not opened: no place of the help is known.
    private static func open(_ request: gd_OpenRequest, _ done: @escaping (Failure?) -> Void) {
        let named: String? = switch request.tag {
        case GD_OpenRequest_fileManager: request.fileManager.map { text($0) }
        case GD_OpenRequest_defaultProgram: request.defaultProgram.map { text($0) }
        case GD_OpenRequest_editor: request.editor.map { text($0.pointee.path) }
        case GD_OpenRequest_terminal: request.terminal.map { text($0.pointee.path) }
        case GD_OpenRequest_gitConfig: gitConfig()
        default: nil
        }
        let program: String? = switch request.tag {
        case GD_OpenRequest_editor: request.editor.flatMap { optional($0.pointee.has_program, $0.pointee.program) }
        case GD_OpenRequest_terminal: request.terminal.flatMap { optional($0.pointee.has_program, $0.pointee.program) }
        case GD_OpenRequest_gitConfig:
            request.gitConfig.flatMap { optional($0.pointee.has_program, $0.pointee.program) }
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
        case GD_OpenRequest_editor, GD_OpenRequest_gitConfig, GD_OpenRequest_terminal:
            if let program {
                guard let chosen = workspace.urlForApplication(withBundleIdentifier: program) else {
                    return done(Failure(error: GD_ERROR_Program_Missing))
                }
                return open(url, with: chosen, done)
            }
            // The default: the program the system opens plain text with, and the system's terminal.
            let fallback = request.tag == GD_OpenRequest_terminal
                ? workspace.urlForApplication(withBundleIdentifier: "com.apple.Terminal")
                : workspace.urlForApplication(toOpen: .plainText)
            guard let application = fallback else { return done(refused) }
            open(url, with: application, done)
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
