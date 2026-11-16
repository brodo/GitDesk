// A script that drives the app from inside, for checking it without a person: it clicks by
// posting mouse events to the app's own queue, types through the delegate of a field, and
// renders the window to a PNG itself. It runs when GITDESK_UI_SCRIPT names a file, one
// command per line; a command that fails ends the app with exit code 1.
//
//   wait <id>            until a view with this accessibility identifier is there and enabled
//   click <id>           a mouse click in the middle of the view
//   rightclick <id>      a right click in the middle of the view
//   menu <count>         until the open menu has this many items
//   closemenu            closes the open menu without a choice
//   type <id> <text>     the text into a text field; into a text view, with \n for a line break
//   expect <id> <text>   until the view shows a text that contains this one
//   state <id> <state>   until the checkbox is on, off or mixed
//   wider <id>           until the view is wider than its scroll view shows, which scrolls sideways
//   rows <id> <count>    until the table has this many rows
//   selected <id> <count>  until the table has this many rows selected
//   scroll <id> <row>    the table shows this row
//   activate             as if the app became active again
//   run <command>        a shell command, such as a change of the working tree from outside
//   snapshot <file>      the window as a PNG, and its sheet as <file>.sheet.png
//   sleep <ms>
//   quit

import AppKit

final class UIScript {
    private var commands: [[String]]
    private let activate: () -> Void
    private let quit: () -> Void
    /// The menu that is open, if one is.
    private let menu: () -> NSMenu?
    private var waited = 0.0

    init?(activate: @escaping () -> Void, quit: @escaping () -> Void,
           menu: @escaping () -> NSMenu?) {
        guard let path = ProcessInfo.processInfo.environment["GITDESK_UI_SCRIPT"],
              let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        commands = text.split(separator: "\n").map { $0.split(separator: " ", maxSplits: 2).map(String.init) }
            .filter { !$0.isEmpty && !$0[0].hasPrefix("#") }
        self.activate = activate
        self.quit = quit
        self.menu = menu
    }

    /// Tries the command again in a moment, until it has waited too long.
    private func retry(_ why: @autoclosure () -> String) {
        waited += 0.05
        if waited > 15 { fail(why()) }
        after(0.05) { self.step() }
    }

    func start() {
        after(0.5) { self.step() }
    }

    private func after(_ seconds: Double, _ run: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: run)
    }

    private func fail(_ why: String) -> Never {
        FileHandle.standardError.write("ui script: \(why)\n".data(using: .utf8)!)
        exit(1)
    }

    private func find(_ id: String) -> NSView? {
        func search(_ view: NSView) -> NSView? {
            if view.accessibilityIdentifier() == id, !view.isHiddenOrHasHiddenAncestor { return view }
            for child in view.subviews { if let found = search(child) { return found } }
            return nil
        }
        // A sheet is in front of its window.
        for window in NSApp.windows.reversed() {
            if let content = window.contentView, let found = search(content) { return found }
        }
        return nil
    }

    private func step() {
        guard let command = commands.first else { return }
        let argument = command.count > 1 ? command[1] : ""
        let rest = command.count > 2 ? command[2] : ""
        var pause = 0.25
        switch command[0] {
        case "wait":
            let view = find(argument)
            if view == nil || (view as? NSControl)?.isEnabled == false {
                return retry("\(argument) did not appear")
            }
        case "menu":
            let items = menu()?.items.count ?? -1
            if items != Int(argument) { return retry("the menu has \(items) items, not \(argument)") }
        case "closemenu":
            guard let open = menu() else { fail("no menu is open") }
            open.cancelTracking()
        case "click", "rightclick":
            guard let view = find(argument), let window = view.window else { fail("no view \(argument)") }
            if (view as? NSControl)?.isEnabled == false { fail("\(argument) is disabled") }
            let at = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
            let types: [NSEvent.EventType] =
                command[0] == "click" ? [.leftMouseDown, .leftMouseUp] : [.rightMouseDown, .rightMouseUp]
            for type in types {
                guard let event = NSEvent.mouseEvent(
                    with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
                else { fail("no event") }
                NSApp.postEvent(event, atStart: false)
            }
        case "type":
            if let view = find(argument) as? NSTextView {
                view.string = rest.replacingOccurrences(of: "\\n", with: "\n")
                view.delegate?.textDidChange?(Notification(name: NSText.didChangeNotification, object: view))
            } else {
                guard let field = find(argument) as? NSTextField else { fail("no text field \(argument)") }
                field.stringValue = rest
                field.delegate?.controlTextDidChange?(
                    Notification(name: NSControl.textDidChangeNotification, object: field))
            }
        case "state":
            let state = (find(argument) as? NSButton)?.state
            let name = state == .on ? "on" : state == .off ? "off" : state == .mixed ? "mixed" : "none"
            if name != rest { return retry("\(argument) is \(name), not \(rest)") }
        case "wider":
            guard let view = find(argument), let clip = view.enclosingScrollView?.contentView else {
                fail("no scrolled view \(argument)")
            }
            if view.frame.width <= clip.bounds.width {
                return retry("\(argument) is \(view.frame.width) wide, no wider than \(clip.bounds.width)")
            }
        case "expect":
            let view = find(argument)
            let shown = (view as? NSControl)?.stringValue ?? (view as? NSTextView)?.string ?? ""
            let title = (view as? NSButton)?.title ?? ""
            if !shown.contains(rest), !title.contains(rest) {
                return retry("\(argument) shows \"\(shown)\(title)\", not \"\(rest)\"")
            }
        case "rows":
            let rows = (find(argument) as? NSTableView)?.numberOfRows ?? -1
            if rows != Int(rest) { return retry("\(argument) has \(rows) rows, not \(rest)") }
        case "selected":
            let selected = (find(argument) as? NSTableView)?.selectedRowIndexes.count ?? -1
            if selected != Int(rest) { return retry("\(argument) has \(selected) rows selected, not \(rest)") }
        case "scroll":
            guard let table = find(argument) as? NSTableView, let row = Int(rest) else { fail("no table \(argument)") }
            table.scrollRowToVisible(row)
        case "activate":
            activate()
        case "run":
            let shell = Process()
            shell.executableURL = URL(fileURLWithPath: "/bin/sh")
            shell.arguments = ["-c", command.dropFirst().joined(separator: " ")]
            try? shell.run()
            shell.waitUntilExit()
            if shell.terminationStatus != 0 { fail("the command failed") }
        case "snapshot":
            for window in NSApp.windows where window.isVisible {
                guard let view = window.contentView, let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)
                else { continue }
                view.cacheDisplay(in: view.bounds, to: image)
                let path = window.isSheet ? argument + ".sheet.png" : argument
                try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
        case "sleep":
            pause = (Double(argument) ?? 0) / 1000
        case "quit":
            quit()
        default:
            fail("unknown command \(command[0])")
        }
        waited = 0
        commands.removeFirst()
        after(pause) { self.step() }
    }
}
