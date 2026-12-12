// A driven session: the app takes what a person does, one command at a time, from `gitdesk-drive`
// (tools/drive.zig), and answers each with a picture of the screen, as a person sees it. It runs
// where GITDESK_UI_DRIVE names a folder, which the UI script (UIScript.swift) reads its commands
// from in place of a script. The commands are points of the picture, keys and text, and nothing
// else: no view is looked up, by an identifier or otherwise. A click is the events of a mouse,
// posted to the app at the point, where the window under it takes them as a hand's; a key and a
// text are the events of a keyboard, which the key window takes.
//
// The folder holds:
//
//   ready              made once the session takes commands
//   commands/<n>       a command, one line, which the driver writes and the app takes and removes
//   answers/<n>        the answer to the command <n>: `ok <picture>` or `error <why>`
//   shots/<n>.png      the picture after the command <n>
//
// The picture is the top left of the main screen, at most 1440 by 900 points, a pixel a point:
// the app's windows where they are, with what is over them (a sheet, a popover, a menu, a second
// window), on a plain grey, and the menu bar across its top, drawn by the app, its titles at the
// points a click opens each. A point of a command is a pixel of that picture.

import AppKit

/// What a person does, as a command of `gitdesk-drive` names it.
enum DriveAction {
    case shot
    case click(CGPoint)
    case rightClick(CGPoint)
    case doubleClick(CGPoint)
    case drag(CGPoint, CGPoint)
    case scroll(CGPoint, Int32)
    case type(String)
    case key(UInt16, CGEventFlags)
    case end

    /// Whether the action is a hand's on the mouse or the keyboard, which reaches the app as the
    /// active one: a person's click on a window of an app behind another makes it active first.
    var acts: Bool {
        switch self {
        case .shot, .end: false
        default: true
        }
    }

    /// Where the mouse acts first, if it does.
    var point: CGPoint? {
        switch self {
        case .click(let at), .rightClick(let at), .doubleClick(let at), .drag(let at, _), .scroll(let at, _): at
        default: nil
        }
    }

    /// The action a line names, or why it names none.
    @MainActor
    static func parse(_ line: String) -> Result<DriveAction, DriveRefusal> {
        let words = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard let verb = words.first else { return .failure(DriveRefusal("an empty command")) }
        let numbers = words.dropFirst().map { Int($0) }
        func points(_ count: Int) -> [CGPoint]? {
            guard numbers.count == count * 2 else { return nil }
            var all: [CGPoint] = []
            for index in stride(from: 0, to: count * 2, by: 2) {
                guard let x = numbers[index], let y = numbers[index + 1] else { return nil }
                let point = CGPoint(x: x, y: y)
                guard DrivePicture.frame.contains(point) else { return nil }
                all.append(point)
            }
            return all
        }
        let inFrame = "within the picture, 0 to \(Int(DrivePicture.frame.width) - 1) across and 0 to "
            + "\(Int(DrivePicture.frame.height) - 1) down"
        switch verb {
        case "shot", "end":
            guard words.count == 1 else { return .failure(DriveRefusal("\(verb) takes nothing after it")) }
            return .success(verb == "shot" ? .shot : .end)
        case "click", "right-click", "double-click":
            guard let at = points(1) else { return .failure(DriveRefusal("\(verb) takes X Y \(inFrame)")) }
            return .success(verb == "click" ? .click(at[0]) : verb == "right-click" ? .rightClick(at[0])
                : .doubleClick(at[0]))
        case "drag":
            guard let at = points(2) else { return .failure(DriveRefusal("drag takes X1 Y1 X2 Y2 \(inFrame)")) }
            return .success(.drag(at[0], at[1]))
        case "scroll":
            guard numbers.count == 3, let x = numbers[0], let y = numbers[1], let down = numbers[2],
                  DrivePicture.frame.contains(CGPoint(x: x, y: y)), abs(down) <= 10000
            else { return .failure(DriveRefusal("scroll takes X Y \(inFrame), and DY, points down")) }
            return .success(.scroll(CGPoint(x: x, y: y), Int32(down)))
        case "type":
            let text = line.drop { $0 == " " }.dropFirst(verb.count).dropFirst()
            guard !text.isEmpty else { return .failure(DriveRefusal("type takes a text")) }
            return .success(.type(String(text)))
        case "key":
            guard words.count == 2, let (code, flags) = Keyboard.combination(words[1]) else {
                return .failure(DriveRefusal("key takes one key with its modifiers, such as cmd+shift+n or return"))
            }
            return .success(.key(code, flags))
        default:
            return .failure(DriveRefusal("no command \(verb)"))
        }
    }
}

struct DriveRefusal: Error {
    let why: String
    init(_ why: String) { self.why = why }
}

/// The keys of a keyboard by their codes on a US keyboard, as the keyboard sends them: the menu
/// bar matches a key with Shift, such as ⇧⌘O, only in an event made from its code.
enum Keyboard {
    static let named: [String: UInt16] = [
        "escape": 53, "return": 36, "tab": 48, "up": 126, "down": 125, "left": 123, "right": 124,
        "delete": 51, "forwarddelete": 117, "space": 49, "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
    ]

    /// The other keys, each by the index of its character here.
    private static let layout = Array("asdfhgzxcv\0bqweryt123465=97-80]ou[ip\0lj'k;\\,/nm.\0 `")

    /// The characters a key types with Shift, by the character it types without.
    private static let shifted: [Character: Character] = [
        "1": "!", "2": "@", "3": "#", "4": "$", "5": "%", "6": "^", "7": "&", "8": "*", "9": "(", "0": ")",
        "-": "_", "=": "+", "[": "{", "]": "}", "\\": "|", ";": ":", "'": "\"", ",": "<", ".": ">", "/": "?",
        "`": "~",
    ]

    /// The code of a key named as `key` names it: a word of `named`, or one character.
    static func code(_ key: String) -> UInt16? {
        named[key] ?? (key.count == 1 ? layout.firstIndex(of: Character(key)).map(UInt16.init) : nil)
    }

    /// A key with modifiers, written as `cmd+shift+n`, as its code and flags; nil where a part is
    /// none.
    static func combination(_ keys: String) -> (UInt16, CGEventFlags)? {
        var parts = keys.split(separator: "+", omittingEmptySubsequences: false).map(String.init)
        // The key + itself: `cmd++`.
        if keys.hasSuffix("++") { parts.removeLast(2); parts.append("=") }
        let key = parts.removeLast()
        var flags: CGEventFlags = []
        for part in parts {
            switch part {
            case "cmd": flags.insert(.maskCommand)
            case "shift": flags.insert(.maskShift)
            case "alt": flags.insert(.maskAlternate)
            case "ctrl": flags.insert(.maskControl)
            default: return nil
            }
        }
        guard let code = code(key.count == 1 ? key.lowercased() : key) else { return nil }
        if key.count == 1, key != key.lowercased() { flags.insert(.maskShift) }
        if (123 ... 126).contains(code) { flags.formUnion([.maskNumericPad, .maskSecondaryFn]) }
        return (code, flags)
    }

    /// The key that types `character` on a US keyboard, and whether with Shift; nil for one it has
    /// no key for, which is typed by its text alone.
    static func typing(_ character: Character) -> (UInt16, Bool)? {
        if character == "\n" { return (36, false) }
        if character == "\t" { return (48, false) }
        if let code = code(String(character)) { return (code, false) }
        let lower = Character(character.lowercased())
        if lower != character, let code = code(String(lower)) { return (code, true) }
        if let base = shifted.first(where: { $0.value == character })?.key, let code = code(String(base)) {
            return (code, true)
        }
        return nil
    }

    /// Posts the key `code` down and up to the app, with `flags`, typing `text` where it is given.
    @MainActor
    static func post(_ code: UInt16, flags: CGEventFlags, text: String? = nil) {
        for down in [true, false] {
            guard let made = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else { continue }
            made.flags = flags
            if let text {
                let units = Array(text.utf16)
                made.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            }
            guard let event = NSEvent(cgEvent: made) else { continue }
            NSApp.postEvent(event, atStart: false)
        }
    }
}

/// The picture of a driven session, and the points of it.
@MainActor
enum DrivePicture {
    /// The picture's frame in the screen's points, from the top left of the main screen.
    static let frame: CGRect = {
        let screen = NSScreen.screens.first?.frame.size ?? CGSize(width: 1440, height: 900)
        return CGRect(x: 0, y: 0, width: min(screen.width, 1440).rounded(.down),
                      height: min(screen.height, 900).rounded(.down))
    }()

    /// How tall the menu bar is, across the top of the picture.
    static let barHeight: CGFloat = {
        guard let screen = NSScreen.screens.first else { return 24 }
        let bar = screen.frame.maxY - screen.visibleFrame.maxY
        return bar > 0 ? bar : 24
    }()

    /// The point of the screen, in AppKit's coordinates, from the bottom left of the main screen.
    static func screenPoint(_ point: CGPoint) -> NSPoint {
        NSPoint(x: point.x, y: (NSScreen.screens.first?.frame.height ?? frame.height) - point.y)
    }

    /// A window of the app on the screen, with its frame in the picture's points.
    struct Shown {
        let number: CGWindowID
        let frame: CGRect
        let layer: Int
    }

    /// The window levels of the menu bar and of what is in it, which the picture draws itself.
    private static let barLayers = [Int(CGWindowLevelForKey(.mainMenuWindow)), Int(CGWindowLevelForKey(.statusWindow))]

    /// The app's windows on the screen, front to back, but those of the menu bar.
    static func windows() -> [Shown] {
        let own = ProcessInfo.processInfo.processIdentifier
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]
        else { return [] }
        return list.compactMap { info in
            guard (info[kCGWindowOwnerPID as String] as? Int).map(Int32.init) == own,
                  let number = info[kCGWindowNumber as String] as? Int,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0
            else { return nil }
            let layer = info[kCGWindowLayer as String] as? Int ?? 0
            if barLayers.contains(layer) { return nil }
            return Shown(number: CGWindowID(number), frame: frame, layer: layer)
        }
    }

    /// The window of the app in front at `point` that takes a click, as the window server finds it.
    static func window(at point: CGPoint) -> NSWindow? {
        for shown in windows() where shown.frame.contains(point) {
            guard let window = NSApp.window(withWindowNumber: Int(shown.number)) else { continue }
            if window.ignoresMouseEvents { continue }
            return window
        }
        return nil
    }

    /// A title of the menu bar, and where it is drawn.
    struct Title {
        let menu: NSMenu
        let frame: CGRect
        let bold: Bool
    }

    private static let barFont = NSFont.menuBarFont(ofSize: 0)
    private static let barBoldFont = NSFontManager.shared.convert(barFont, toHaveTrait: .boldFontMask)

    /// The menus of the menu bar, each where its title is drawn: the app's menu first, in bold.
    static func titles() -> [Title] {
        var x: CGFloat = 12
        var titles: [Title] = []
        for (index, item) in (NSApp.mainMenu?.items ?? []).enumerated() where !item.isHidden {
            guard let menu = item.submenu else { continue }
            let name = index == 0 ? ProcessInfo.processInfo.processName : menu.title
            let width = (name as NSString).size(withAttributes: [.font: index == 0 ? barBoldFont : barFont]).width
            titles.append(Title(menu: menu, frame: CGRect(x: x, y: 0, width: width + 20, height: barHeight),
                                bold: index == 0))
            x += width + 20
        }
        return titles
    }

    /// The name of a title as drawn.
    private static func name(_ title: Title) -> String {
        title.bold ? ProcessInfo.processInfo.processName : title.menu.title
    }

    /// The picture: the app's windows where they are, back to front, over a plain grey, the menu bar
    /// across the top with `open` marked as the menu shown, and the menus over it; as a PNG.
    static func picture(open: NSMenu?) -> Data? {
        let width = Int(frame.width), height = Int(frame.height)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.setFillColor(CGColor(gray: 0.55, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let shown = windows().reversed()
        let menuLayer = Int(CGWindowLevelForKey(.popUpMenuWindow))
        for window in shown where window.layer < menuLayer { draw(window, in: context) }
        drawBar(open: open, in: context)
        for window in shown where window.layer >= menuLayer { draw(window, in: context) }
        guard let image = context.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }

    private static func draw(_ window: Shown, in context: CGContext) {
        guard let create = UIScript.createWindowImage,
              let image = create(.null, CGWindowListOption.optionIncludingWindow.rawValue, window.number,
                                 CGWindowImageOption.boundsIgnoreFraming.rawValue)?.takeRetainedValue()
        else { return }
        context.draw(image, in: CGRect(x: window.frame.minX, y: frame.height - window.frame.maxY,
                                       width: window.frame.width, height: window.frame.height))
    }

    /// The menu bar, in the app's appearance, its title `open` marked.
    private static func drawBar(open: NSMenu?, in context: CGContext) {
        let previous = NSGraphicsContext.current
        defer { NSGraphicsContext.current = previous }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSApp.effectiveAppearance.performAsCurrentDrawingAppearance {
            let dark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            NSColor(white: dark ? 0.16 : 0.93, alpha: 1).setFill()
            NSRect(x: 0, y: frame.height - barHeight, width: frame.width, height: barHeight).fill()
            for title in titles() {
                let font = title.bold ? barBoldFont : barFont
                let text = name(title) as NSString
                let size = text.size(withAttributes: [.font: font])
                let box = NSRect(x: title.frame.minX, y: frame.height - barHeight, width: title.frame.width,
                                 height: barHeight)
                if let open, open.title == title.menu.title {
                    NSColor.selectedContentBackgroundColor.setFill()
                    NSBezierPath(roundedRect: box.insetBy(dx: 2, dy: 3), xRadius: 5, yRadius: 5).fill()
                }
                let color: NSColor = open?.title == title.menu.title ? .white : .labelColor
                text.draw(at: NSPoint(x: box.minX + 10, y: box.midY - size.height / 2),
                          withAttributes: [.font: font, .foregroundColor: color])
            }
        }
    }
}

/// The events of a mouse at points of the picture, posted to the app, which the window under each
/// point takes; with no window of the app there, as on the grey, the app gets none, but an open
/// menu, which closes as at a click outside it.
@MainActor
enum Mouse {
    static func post(_ type: NSEvent.EventType, at point: CGPoint, clicks: Int = 1) {
        // The pointer moves there, as a hand moves it: a context menu opens where the pointer is.
        CGWarpMouseCursorPosition(point)
        let screen = DrivePicture.screenPoint(point)
        let window = DrivePicture.window(at: point)
        let location = window.map { $0.convertPoint(fromScreen: screen) } ?? screen
        guard let event = NSEvent.mouseEvent(
            with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: clicks,
            pressure: type == .leftMouseUp || type == .rightMouseUp ? 0 : 1)
        else { return }
        NSApp.postEvent(event, atStart: false)
    }

    static func click(_ point: CGPoint) {
        post(.leftMouseDown, at: point)
        post(.leftMouseUp, at: point)
    }

    static func rightClick(_ point: CGPoint) {
        post(.rightMouseDown, at: point)
        post(.rightMouseUp, at: point)
    }

    /// How long after the first click of a double click its second comes, as a hand's does, well
    /// within the double-click interval: the app draws what the first click did before the second
    /// comes, which acts on what it drew.
    static let secondClickAfter = min(0.15, NSEvent.doubleClickInterval / 2)

    /// The second click of a double click at `point`, `secondClickAfter` after a `click` there.
    static func secondClick(_ point: CGPoint) {
        post(.leftMouseDown, at: point, clicks: 2)
        post(.leftMouseUp, at: point, clicks: 2)
    }

    /// The button down at `from`, moved in steps to `to`, and up there.
    static func drag(_ from: CGPoint, _ to: CGPoint) {
        post(.leftMouseDown, at: from)
        let steps = 12
        for step in 1 ... steps {
            let part = CGFloat(step) / CGFloat(steps)
            post(.leftMouseDragged, at: CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part))
        }
        post(.leftMouseUp, at: to)
    }

    /// A scroll of a wheel or a trackpad at `point`, `down` points down, as the view under it takes it.
    static func scroll(_ point: CGPoint, _ down: Int32) {
        guard let made = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -down,
                                 wheel2: 0, wheel3: 0)
        else { return }
        made.location = point
        CGWarpMouseCursorPosition(point)
        if let window = DrivePicture.window(at: point) {
            made.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(window.windowNumber))
            made.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent,
                                      value: Int64(window.windowNumber))
        }
        guard let event = NSEvent(cgEvent: made) else { return }
        NSApp.postEvent(event, atStart: false)
    }
}

/// The app made active in the session it runs in, as the window server makes an app active at a
/// person's click on its window. The driven session alone does so, in the session of the user it
/// runs for; the app never comes forward by itself.
@MainActor
enum Activation {
    private typealias SetFront = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32)
        -> CGError
    private typealias Current = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>) -> OSErr

    /// `_SLPSSetFrontProcessWithOptions` of the window server, which a click on a window of an app
    /// behind calls, and `GetCurrentProcess`, found by their names; nil where the system has none.
    private static let setFront = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_SLPSSetFrontProcessWithOptions")
        .map { unsafeBitCast($0, to: SetFront.self) }
    private static let current = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "GetCurrentProcess")
        .map { unsafeBitCast($0, to: Current.self) }
    /// `_SLPSGetFrontProcess` of the window server, found by its name.
    private static let getFront = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_SLPSGetFrontProcess")
        .map { unsafeBitCast($0, to: Current.self) }
    /// The mode of a front process the person made so, `kCPSUserGenerated`.
    private static let userGenerated: UInt32 = 0x200

    /// Whether the app is the active one, as the window server has it and as AppKit has taken it:
    /// AppKit learns of another app made active a moment after the window server.
    static var active: Bool {
        guard NSApp.isActive else { return false }
        var front = ProcessSerialNumber(), process = ProcessSerialNumber()
        guard let getFront, let current, getFront(&front) == noErr, current(&process) == noErr else { return true }
        return front.highLongOfPSN == process.highLongOfPSN && front.lowLongOfPSN == process.lowLongOfPSN
    }

    /// Makes the app active with `window` in front of its others, as a person's click on it does;
    /// with no such call of the window server, asks AppKit, which another app in front may refuse.
    static func request(_ window: NSWindow?) {
        var process = ProcessSerialNumber()
        if let setFront, let current, current(&process) == noErr,
           setFront(&process, CGWindowID(window?.windowNumber ?? 0), userGenerated) == .success {
            return
        }
        NSApp.activate()
    }
}

/// The folder a driven session takes its commands from and leaves its answers and pictures in.
@MainActor
final class DriveFolder {
    let path: String
    /// When the last command came, or the session started.
    private(set) var lastCommand = ProcessInfo.processInfo.systemUptime

    init(_ path: String) {
        self.path = path
    }

    private var manager: FileManager { .default }

    /// Makes the folders and says the session takes commands.
    func open() {
        for sub in ["commands", "answers", "shots"] {
            try? manager.createDirectory(atPath: path + "/" + sub, withIntermediateDirectories: true)
        }
        manager.createFile(atPath: path + "/ready", contents: Data())
    }

    /// The command that came first of those waiting, by its number, taken out of the folder.
    func next() -> (number: Int, line: String)? {
        let names = (try? manager.contentsOfDirectory(atPath: path + "/commands")) ?? []
        guard let number = names.compactMap({ Int($0) }).min() else { return nil }
        let file = path + "/commands/\(number)"
        let line = (try? String(contentsOfFile: file, encoding: .utf8)) ?? ""
        try? manager.removeItem(atPath: file)
        lastCommand = ProcessInfo.processInfo.systemUptime
        return (number, line.trimmingCharacters(in: .newlines))
    }

    /// The file of the picture after the command `number`.
    func shot(_ number: Int) -> String {
        path + String(format: "/shots/%04d.png", number)
    }

    /// Answers the command `number`, all at once: the driver reads no answer half written.
    func answer(_ number: Int, _ text: String) {
        let file = path + "/answers/\(number)"
        try? (text + "\n").write(toFile: file + ".part", atomically: false, encoding: .utf8)
        try? manager.moveItem(atPath: file + ".part", toPath: file)
    }
}
