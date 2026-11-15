// The shell effects: what the core asks the platform to do. An effect this shell doesn't
// implement fails; none is left without an answer.

import AppKit
import CGitDesk
import UniformTypeIdentifiers

enum Effects {
    /// Runs `effect` of the operation `op`. Nil if it worked, else why it didn't.
    static func run(_ effect: Effect, op: UInt32) -> String? {
        switch effect {
        case .copy(let text):
            NSPasteboard.general.clearContents()
            return NSPasteboard.general.setString(text, forType: .string) ? nil : "The clipboard refused the text."
        case .open(let target, let path):
            return open(target: target, path: path)
        case .other:
            return "GitDesk for macOS can't do this yet (\(name(in: gd_op_names, of: op)))."
        }
    }

    private static func open(target: UInt32, path: String?) -> String? {
        guard let path else { return "GitDesk for macOS can't open this yet." }
        let url = URL(fileURLWithPath: path)
        let workspace = NSWorkspace.shared
        switch target {
        case UInt32(GD_ExternalTarget_fileManager):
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
        case UInt32(GD_ExternalTarget_defaultProgram):
            return workspace.open(url) ? nil : "No program opens \(path)."
        case UInt32(GD_ExternalTarget_editor):
            guard let editor = workspace.urlForApplication(toOpen: .plainText) else { return "No editor was found." }
            workspace.open([url], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
            return nil
        case UInt32(GD_ExternalTarget_terminal):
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
