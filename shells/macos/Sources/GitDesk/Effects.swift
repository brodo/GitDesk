// The shell effects: what the core asks the platform to do, such as opening a file, copying a
// text, asking where a file is saved or which file is read, or moving a removed repository's
// folder to the Trash. An
// effect this shell doesn't implement fails; none is left without an answer. A failure is an error
// of the machine and what the platform said, if anything: the core words it (ADR 0065).

import AppKit
import CGitDesk
import UniformTypeIdentifiers

/// Why an effect failed: the error, and what the platform said, as it worded it, or "".
struct Failure: Sendable {
    var error: gd_error_id
    var said = ""
}

@MainActor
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
        if let request = gd_effect_External_SaveAs(effect.c)?.pointee {
            return SavePanel.save(request) { url in
                guard let url else { return core.fail(effect, Failure(error: GD_ERROR_Cancelled)) }
                CText.lend { text in
                    var result = gd_Path(path: text(url.path))
                    core.finish(effect, result: &result, gd_resolve_External_SaveAs)
                }
            }
        }
        if let request = gd_effect_External_PickFile(effect.c)?.pointee {
            return FilePicker.pick(request) { url in
                guard let url else { return core.fail(effect, Failure(error: GD_ERROR_Cancelled)) }
                CText.lend { text in
                    var result = gd_Path(path: text(url.path))
                    core.finish(effect, result: &result, gd_resolve_External_PickFile)
                }
            }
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

    /// Moves the folder at `path` to the Trash off the main thread, and calls `done` on the main
    /// thread with why it couldn't, or nil.
    private static func trash(_ path: String, _ done: @escaping (Failure?) -> Void) {
        guard FileManager.default.fileExists(atPath: path) else { return done(Failure(error: GD_ERROR_Path_Missing)) }
        Task {
            done(await Task.detached(priority: .userInitiated) { () -> Failure? in
                do {
                    try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
                    return nil
                } catch {
                    return Failure(error: GD_ERROR_Shell_Refused, said: error.localizedDescription)
                }
            }.value)
        }
    }

    /// The first of the files of git's global config `config` names that is there; nil where none
    /// is.
    private static func gitConfig(_ config: gd_GitConfigIn) -> String? {
        list(config.paths, config.paths_len).map { text($0) }.first { FileManager.default.fileExists(atPath: $0) }
    }

    /// Opens what `request` names, and calls `done` on the main thread with why it couldn't, or nil.
    /// The case its tag names holds the path; the others are NULL. Git's global config is opened
    /// in the editor, from the file the core names. An editor or a terminal is the one the request
    /// names by its bundle identifier, or the system's default; one that is not installed opens
    /// nothing. A folder opened with a program the person picks is opened with the application
    /// chosen in `ProgramChooser`'s panel, and with none where the panel is cancelled, which is no
    /// failure. An address on the web opens in the default browser (`Browser`).
    private static func open(_ request: gd_OpenRequest, _ done: @escaping (Failure?) -> Void) {
        if request.tag == GD_OpenRequest_web, let address = request.web {
            return Browser.open(text(address), done)
        }
        // The path, and the program of an editor or a terminal.
        let (named, program): (String?, String?) = switch request.tag {
        case GD_OpenRequest_fileManager: (request.fileManager.map { text($0) }, nil)
        case GD_OpenRequest_defaultProgram: (request.defaultProgram.map { text($0) }, nil)
        case GD_OpenRequest_chooser: (request.chooser.map { text($0) }, nil)
        case GD_OpenRequest_editor:
            (request.editor.map { text($0.pointee.path) },
             request.editor.flatMap { optional($0.pointee.has_program, $0.pointee.program) })
        case GD_OpenRequest_terminal:
            (request.terminal.map { text($0.pointee.path) },
             request.terminal.flatMap { optional($0.pointee.has_program, $0.pointee.program) })
        case GD_OpenRequest_gitConfig:
            (request.gitConfig.flatMap { gitConfig($0.pointee) },
             request.gitConfig.flatMap { optional($0.pointee.has_program, $0.pointee.program) })
        default: (nil, nil)
        }
        guard let path = named else {
            // None of the files git's global config may be in is there.
            let missing = request.tag == GD_OpenRequest_gitConfig && request.gitConfig != nil
            return done(Failure(error: missing ? GD_ERROR_Path_Missing : GD_ERROR_Shell_Unsupported))
        }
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
        case GD_OpenRequest_chooser:
            ProgramChooser.choose { application in
                guard let application else { return done(nil) }
                open(url, with: application, done)
            }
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
        Task {
            do {
                _ = try await NSWorkspace.shared.open(
                    [url], withApplicationAt: application, configuration: NSWorkspace.OpenConfiguration())
                done(nil)
            } catch {
                done(Failure(error: GD_ERROR_Shell_Refused, said: error.localizedDescription))
            }
        }
    }
}

/// The default browser, which opens the addresses of the web the core names. While a UI script
/// drives the app it opens none: the script answers each in place of the system (`answer`), so
/// that no browser opens and nothing leaves the machine. The addresses asked wait for it in the
/// order they were asked, as the browser would open each.
@MainActor
enum Browser {
    /// The addresses asked to be opened under a UI script, the first asked first, each with what
    /// it calls with why it couldn't, or nil.
    private static var asked: [(address: String, done: (Failure?) -> Void)] = []

    /// Opens `address` in the default browser, and calls `done` on the main thread with why it
    /// couldn't, or nil.
    static func open(_ address: String, _ done: @escaping (Failure?) -> Void) {
        guard let url = URL(string: address) else { return done(Failure(error: GD_ERROR_Shell_Refused)) }
        if UIScript.scripted {
            asked.append((address, done))
            return
        }
        Task {
            do {
                _ = try await NSWorkspace.shared.open(url, configuration: NSWorkspace.OpenConfiguration())
                done(nil)
            } catch {
                done(Failure(error: GD_ERROR_Shell_Refused, said: error.localizedDescription))
            }
        }
    }

    /// Answers the first address that waits as opened, or, where `said` is not nil, as the system
    /// refusing it with these words: a UI script's answer. It gives the address, nil where none
    /// waits.
    static func answer(refusing said: String?) -> String? {
        guard !asked.isEmpty else { return nil }
        let (address, done) = asked.removeFirst()
        done(said.map { Failure(error: GD_ERROR_Shell_Refused, said: $0) })
        return address
    }
}

/// The place a file is saved at: the platform's save panel, with the name, the title and the
/// button the core words, and the file's type, whose extension the panel keeps. It is a sheet of
/// the key window, else a window of its own where that window has a sheet or there is none, as
/// `ProgramChooser`'s panel is. A UI script answers it in place of a person, the first opened
/// first (`answer`).
@MainActor
enum SavePanel {
    /// The panels that are open, the first opened first, each with what it calls with the place
    /// picked, or nil.
    private static var open: [(panel: NSSavePanel, picked: (URL?) -> Void)] = []

    /// Opens the panel `request` asks for, and calls `picked` on the main thread with the place
    /// picked in it, or nil where it is cancelled.
    static func save(_ request: gd_SaveAs, _ picked: @escaping (URL?) -> Void) {
        let panel = NSSavePanel()
        panel.title = text(request.title)
        panel.prompt = text(request.prompt)
        panel.nameFieldStringValue = text(request.name)
        panel.canCreateDirectories = true
        panel.allowedContentTypes = request.kind == GD_SavedFile_zip
            ? [.zip] : [UTType(filenameExtension: "patch") ?? .plainText]
        open.append((panel, picked))
        let ended: (NSApplication.ModalResponse) -> Void = { response in
            guard let index = open.firstIndex(where: { $0.panel === panel }) else { return }
            open.remove(at: index).picked(response == .OK ? panel.url : nil)
        }
        if let window = NSApp.keyWindow, window.attachedSheet == nil, !window.isSheet {
            panel.beginSheetModal(for: window, completionHandler: ended)
        } else {
            panel.begin(completionHandler: ended)
        }
    }

    /// Closes the first panel opened of those open as if the file `url` was picked in it, or as
    /// its Cancel does where that is nil: a UI script's answer. It gives the name the panel
    /// proposed, nil where none is open.
    static func answer(_ url: URL?) -> String? {
        guard !open.isEmpty else { return nil }
        let (panel, picked) = open.removeFirst()
        let proposed = panel.nameFieldStringValue
        panel.cancel(nil)
        picked(url)
        return proposed
    }
}

/// The file a call reads: the platform's open panel, with the title and the button the core words,
/// where one file of the type the request names can be picked, a patch of the extension patch, diff
/// or mbox. It is a sheet of the key window, else a window of its own where that window has a sheet
/// or there is none, as `SavePanel`'s panel is. A UI script answers it in place of a person, the
/// first opened first (`answer`).
@MainActor
enum FilePicker {
    /// The panels that are open, the first opened first, each with what it calls with the file
    /// picked, or nil.
    private static var open: [(panel: NSOpenPanel, picked: (URL?) -> Void)] = []

    /// Opens the panel `request` asks for, and calls `picked` on the main thread with the file
    /// picked in it, or nil where it is cancelled.
    static func pick(_ request: gd_PickFile, _ picked: @escaping (URL?) -> Void) {
        let panel = NSOpenPanel()
        panel.title = text(request.title)
        panel.prompt = text(request.prompt)
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        let extensions = request.kind == GD_SavedFile_zip ? ["zip"] : ["patch", "diff", "mbox"]
        panel.allowedContentTypes = extensions.compactMap { UTType(filenameExtension: $0) }
        open.append((panel, picked))
        let ended: (NSApplication.ModalResponse) -> Void = { response in
            guard let index = open.firstIndex(where: { $0.panel === panel }) else { return }
            open.remove(at: index).picked(response == .OK ? panel.url : nil)
        }
        if let window = NSApp.keyWindow, window.attachedSheet == nil, !window.isSheet {
            panel.beginSheetModal(for: window, completionHandler: ended)
        } else {
            panel.begin(completionHandler: ended)
        }
    }

    /// Closes the first panel opened of those open as if the file `url` was picked in it, or as its
    /// Cancel does where that is nil: a UI script's answer. It gives the panel's title, nil where
    /// none is open.
    static func answer(_ url: URL?) -> String? {
        guard !open.isEmpty else { return nil }
        let (panel, picked) = open.removeFirst()
        let title = panel.title ?? ""
        panel.cancel(nil)
        picked(url)
        return title
    }
}

/// The chooser of the program a folder opens with: the platform's open panel, as Finder's Open
/// With › Other… shows it, on the Applications folder, where only applications can be chosen, in
/// the platform's words. It is a sheet of the key window, else a window of its own where that
/// window has a sheet or there is none. Neither is modal to the app, so a second panel opens beside
/// the first, and each answers its own effect. A UI script answers them in place of a person, the
/// first opened first (`answer`).
@MainActor
enum ProgramChooser {
    /// The panels that are open, the first opened first, each with what it calls with the
    /// application chosen, or nil.
    private static var open: [(panel: NSOpenPanel, chosen: (URL?) -> Void)] = []

    /// Opens the panel, and calls `chosen` on the main thread with the application chosen in it,
    /// or nil where it is cancelled.
    static func choose(_ chosen: @escaping (URL?) -> Void) {
        let panel = NSOpenPanel()
        panel.title = "Choose Application"
        panel.prompt = "Open"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.application]
        panel.directoryURL = FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask).first
        open.append((panel, chosen))
        let ended: (NSApplication.ModalResponse) -> Void = { response in
            guard let index = open.firstIndex(where: { $0.panel === panel }) else { return }
            open.remove(at: index).chosen(response == .OK ? panel.url : nil)
        }
        if let window = NSApp.keyWindow, window.attachedSheet == nil, !window.isSheet {
            panel.beginSheetModal(for: window, completionHandler: ended)
        } else {
            panel.begin(completionHandler: ended)
        }
    }

    /// Closes the first panel opened of those open as if the application at `application` was
    /// chosen in it, or as its Cancel does where that is nil: a UI script's answer. False where
    /// none is open.
    static func answer(_ application: URL?) -> Bool {
        guard !open.isEmpty else { return false }
        let (panel, chosen) = open.removeFirst()
        panel.cancel(nil)
        chosen(application)
        return true
    }
}
