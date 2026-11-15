// The shell effects: what the core asks the platform to do. An effect this shell doesn't
// implement fails; none is left without an answer.

import AppKit
import CGitDesk
import UniformTypeIdentifiers

enum Effects {
    /// Runs `effect` and reports to `core` that it is done, or why it isn't.
    static func run(_ effect: Effect, on core: Core) {
        if let request = gd_effect_Op_OpenExternal(effect.c)?.pointee {
            let failure = open(target: request.target, path: optional(request.has_path, request.path))
            return core.finish(effect, failure: failure, gd_resolve_Op_OpenExternal)
        }
        if let copy = gd_effect_Op_CopyToClipboard(effect.c)?.pointee {
            NSPasteboard.general.clearContents()
            let copied = NSPasteboard.general.setString(text(copy.text), forType: .string)
            return core.finish(effect, failure: copied ? nil : "The clipboard refused the text.",
                               gd_resolve_Op_CopyToClipboard)
        }
        core.fail(effect, "GitDesk for macOS can't do this yet (\(text(gd_op_name(effect.c.pointee.op_id)))).")
    }

    private static func open(target: gd_ExternalTarget, path: String?) -> String? {
        guard let path else { return "GitDesk for macOS can't open this yet." }
        let url = URL(fileURLWithPath: path)
        let workspace = NSWorkspace.shared
        switch target {
        case GD_ExternalTarget_fileManager:
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
                return "\(path) is not there any more."
            }
            // A file is revealed in its folder; a folder is opened.
            if isDirectory.boolValue {
                return workspace.open(url) ? nil : "Finder can't open \(path)."
            }
            workspace.activateFileViewerSelecting([url])
            return nil
        case GD_ExternalTarget_defaultProgram:
            return workspace.open(url) ? nil : "No program opens \(path)."
        case GD_ExternalTarget_editor:
            guard let editor = workspace.urlForApplication(toOpen: .plainText) else { return "No editor was found." }
            workspace.open([url], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
            return nil
        case GD_ExternalTarget_terminal:
            guard let terminal = workspace.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else {
                return "Terminal was not found."
            }
            workspace.open([url], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
            return nil
        default:
            return "GitDesk for macOS can't open this yet."
        }
    }
}
