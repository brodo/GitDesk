// A script that drives the app from inside, for checking it without a person: it clicks by
// posting mouse events to the app's own queue, types through the delegate of a field, and
// has the window captured from the screen as a PNG. It runs when GITDESK_UI_SCRIPT names a file,
// one command per line, in UTF-8; a script that can't be read as that, or a command that fails,
// ends the app with exit code 1. The clicks reach the app while another app is active too, but a
// popover or a menu closes as another app takes the activation, as a person's choice of another
// app closes it: a command that fails after that says which app took it, and at which command,
// and ends the app with exit code 86. Where GITDESK_UI_DRIVE names a folder in place of a script,
// the commands are those of a driven session, which come one at a time (Drive.swift).
//
// Where GITDESK_UI_TRACE is set and not empty, the script writes each command it starts to
// stderr, once, with the seconds since the app started: `ui trace: 1.52 s: click welcome.finish`.
// A command it has been at for 30 seconds, and again every 30, it names with what is to run its
// next step, from a timer of its own off the main thread: a step after a delay, one once the main
// run loop is about to wait, one that observer queued, or none, and whether what a command that
// acts caused is settling.
//
// A check, such as `wait` or `expect`, tries again until what it checks holds, for 15 seconds at
// most, and a command that acts on a view until the view is there, enabled and not covered. Each
// command is followed once the main run loop has handled, laid out and drawn what came before and
// is about to wait; a command that acts, such as `click` or `key`, once the core also answered
// what it sent and ran the calls that began, but those that ask the person, wait for an effect of
// the shell's or hold a quit: for 2 seconds at most, after which the next command checks what
// came. Where the core answers nothing within a tenth of a second, the command sent nothing it
// answers.
//
//   wait <id>            until a view with this accessibility identifier is there and enabled
//   gone <id>            until no view with this accessibility identifier is shown
//   behind <app>         until this app is not active, and a window of the app named, by the name
//                        the system gives it, is in front of every window of this app on screen,
//                        at any level, a completion's list among them
//   disabled <id>        until a control with this accessibility identifier is there and disabled
//   click <id>           a mouse click in the middle of the view, once it is there
//   press <id>           the button's own click, as the space bar gives it, without a mouse event
//   disclose <id>        the click of the control that opens and closes the row of an outline that
//                        holds the view, such as a group's header, which AppKit shows only while
//                        the pointer is over the row
//   link <id> <text>     a mouse click in the middle of the link of the text view with this
//                        identifier that shows this text, or of a cell of a table drawn in it, once
//                        it is there; a reference's chip that is offered is a link of its words
//   chips <id> <words>   until the chips of the text view with this identifier, and of the cells of
//                        a table drawn in it, are those of these words, in their order, a space
//                        between
//   chiphelp <id> <words> <text>  until the help (the tooltip) of the chip of these words, which
//                        hold no space, in that text view contains this text
//   rightclick <id>      a right click in the middle of the view
//   doubleclick <id>     a double click in the middle of the view: two clicks, the second once
//                        the core answered the first, counted as the second of two
//   select <id>          selects the row of a table or an outline that holds the view with this
//                        identifier, as a click on it does, once the table is enabled
//   rowselected <id>     until the row of a table or an outline that holds this view is selected
//   rowunselected <id>   until that row is there and not selected
//   axselected <id>      until the view, no row, such as a card of the board, tells VoiceOver it is
//                        selected
//   axunselected <id>    until it is there and says it is not
//   menu <count>         until the open menu has this many items, separators too
//   item <id> [<text>]   until the open menu has an item with this identifier, whose title, subtitle
//                        or badge contains the text, if one is given
//   noitem <id>          until a menu is open that has no item with this identifier
//   checked <id>         until the item of the open menu with this identifier is checked
//   unchecked <id>       until the item of the open menu with this identifier is not checked
//   pick <id>            chooses the item of the open menu with this identifier
//   menubar <id>         until the item of the menu bar with this identifier is enabled, and chooses it
//   menubartitle <id> <text>  until the item of the menu bar with this identifier is shown, and its
//                        title contains the text
//   menubardisabled <id>  until the item of the menu bar with this identifier is shown and disabled
//   menubarhelp <id> <text>  until the item of the menu bar with this identifier is disabled, and its
//                        help, why its action is withheld, contains the text
//   menubarkey <id> <keys>  the item of the menu bar with this identifier has this key, written as
//                        `key` writes it (shift+cmd+p), or none
//   menubarmenu <title>  opens the menu of the menu bar with this title (the app menu's is
//                        GitDesk), else a submenu of one with it, in the key window, else the
//                        main one, or at the top left of the screen with no window, as the open
//                        menu, for its snapshot; its
//                        items are enabled and worded as in the menu bar, where AppKit adds no
//                        items of its own to the copy, such as the Help menu's search
//   popupmenu <id>       opens the menu of the pop-up or pull-down button with this identifier, as
//                        a click on it does, as the open menu, for its snapshot and its items
//   closemenu           closes the open menu without a choice, until the view under it shows
//   closepopover         closes the open popover, as a click outside it does, until the view under
//                        it shows
//   closepicker          closes the open picker of issues, as a click outside it does
//   key <keys>          presses a key with modifiers, such as cmd+2 or cmd+shift+n, or escape,
//                        return, up, down, delete or space
//   focused <id>         until the text field with this identifier has the keyboard focus
//   send <action>        sends an action of the view shown, without a payload, by its name
//   type <id> <text>     the text into a text field; into a text view, with \n for a line break
//   choose <id> <text>   picks the item with this text from the list of a combo box or a popup, or
//                        the segment with this label of a segmented control, as a click on it
//   option <id> <text>   until the list of a combo box or a popup offers an item with this text, or
//                        a row that says it: a name and what the list shows after it, a space
//                        between; or a segmented control a segment with this label
//   options <id> <count>  until the list of a combo box or a popup has this many items, or a
//                        segmented control this many segments
//   segment <id> <text>  until the segmented control shows the segment with this label selected
//   expand <id>          opens the list of a combo box, as VoiceOver or its button opens it, for its
//                        snapshot
//   collapse <id>        closes it
//   expect <id> <text>   until the view shows a text that contains this one
//   is <id> <text>       until the view shows this text and no other: the title of a button, else
//                        the text of a control or a text view; for a count, which `expect` takes
//                        within a greater one
//   help <id> <text>     until the help (the tooltip) of the view contains this text
//   label <id> <text>    until the accessibility label of the view, what VoiceOver says of it,
//                        contains this text
//   height <id> <other>  until the view is as tall as the other, such as two buttons of the toolbar
//   trailing <id> <other>  until the view ends where the other does, in the window: a mark at the
//                        trailing end of its line
//   state <id> <state>   until the checkbox is on, off or mixed
//   wider <id>           until the view is wider than its scroll view shows, which scrolls sideways;
//                        of the diff's text, a side of it
//   taller <id>          until the view is taller than its scroll view shows, which scrolls
//   rows <id> <count>    until the table, or the diff's text, has this many rows
//   selected <id> <count>  until the table has this many rows selected
//   scroll <id> <row>    the table, or the diff's text, shows this row
//   wheel <id> <x> <y>   a scroll of the wheel or the trackpad over the view, x points sideways and y
//                        down, as the view and those around it take it
//   scrolled <id> <axis>  until a scroll view around the view is scrolled along x, sideways, or y,
//                        down, from its start
//   gutter <id> <row>    a mouse click at the left edge of the row of the diff's text, in its gutter;
//                        a row followed by r, such as 4r, is the new side of the row of the split
//                        layout, here and in the commands below; the row is from 0, as shown, the
//                        row after the last hunk last
//   rightgutter <id> <row>  a right click there
//   drag <id> <from> <to>  a drag in the gutter of the diff's text from one row to another, over
//                        the side it starts on and ending on the side of <to>
//   text <id> <row>      a mouse click before the first character of the row of the diff's text; a
//                        row followed by :<n>, such as 4r:2, is before its character n, from 0, or
//                        after its text where it has fewer, here and in the commands below
//   righttext <id> <row>  a right click there
//   textdrag <id> <from> <to>  a drag over the diff's text from one row to another, over the side
//                        it starts on and ending on the side of <to>
//   textword <id> <row>  a double click there, which selects a word
//   textselected <id> <row>  until the core says the selection of the diff's text reaches the row
//   textunselected <id> <row>  until it does not
//   textfind <id> <text>  selects the first place of the text in the text view with this identifier,
//                        which takes the focus
//   textafter <id> <text>  puts the caret after it there
//   typeat <id> <text>   the text typed at the caret of the text view, as the keyboard types it
//   richstyle <id> <styles> <text>  until the first place of the text in the rich text editor, or in
//                        a text read drawn as it draws one, else in a cell of a table drawn in it,
//                        has each of the styles, separated by commas, `UIScript.richStyles` names,
//                        and `intable` for a cell's
//   textselection <text>  until the diff's text shows this text selected, with \n for a line break
//   pasteboard <text>    until the clipboard holds a text that contains this one, with \n for a line
//                        break and \t for a tab
//   findbar <id> <side>  until the find bar of the diff's text shows over the side old or new alone,
//                        over its text and within the diff, the rows of the two sides level, or
//                        until none shows where the side is none
//   findtype <text>      the text typed into the search field of the find bar that has the focus,
//                        as a person types it, in place of what it holds; it lands on the user's
//                        find pasteboard, as a person's search does
//   drop <id> <target>   drags the row of a table that holds the view <id>, with the rows selected
//                        beside it, and drops it on the row of the outline that holds <target>,
//                        or on the row of <target> in a table, this one or another, through the
//                        data sources as a drag of a hand goes; it fails where the outline or the
//                        table refuses the drop
//   nodrop <id> <target>  until the outline or the table refuses that drop, which is not made
//   drop <id> <row>      drags the row of a table that holds the view <id> and drops it in the gap
//                        above the row <row> of that table, or under its last row where <row> is
//                        the number of its rows, through its data source; it fails where the
//                        table refuses the drop
//   nodrop <id> <row>    until the table refuses that drop, which is not made
//   dragover <id> <row>  drags the row of a table that holds the view <id>, with the rows selected
//                        beside it, and holds it over the gap above the row <row> of that table, or
//                        under its last row where <row> is the number of its rows, as a drag of a
//                        hand is held there: the table draws its drop line, until `dragend`; it
//                        fails where the table refuses the drop
//   dragover <id> <target>  the same drag held on the row of another table that holds the view
//                        <target>, which highlights it, until `dragend`; it fails where that
//                        table refuses the drop
//   carddrop <id> <column> <gap>  drags the card of the board with this identifier, as it carries
//                        itself, and drops it on the column with the identifier <column> at its
//                        gap <gap>, from 0 over its first card, its count under its last, through
//                        the column's methods of a drag destination as a drag of a hand goes; it
//                        fails where the column refuses the drop
//   nocarddrop <id> <column> <gap>  until the column refuses that drop, which is not made
//   cardover <id> <column> <gap>  the same drag held there, which shows the line where the card
//                        lands, until `dragend`; it fails where the column refuses the drop
//   dragend             ends the drag `dragover` or `cardover` holds, with no drop
//   mark <id> <row> <state>  until the check column of the row of the diff's text is on, off,
//                        mixed, or none where the row has no mark
//   markhelp <id> <row> <text>  until the help of the mark of that row contains the text
//   textcolor <id> <row>:<n> <colour>  until the character n of the row of the diff's text is
//                        drawn, in the appearance shown, in the colour of a scope of its language,
//                        keyword, string, comment, type, function, constant, property, attribute,
//                        tag, link, heading or quote, in the text's, text, or in #rrggbb
//   textmark <id> <row>:<n> <mark>  until the character n of the row of the diff's text is marked
//                        as a word removed (struck through over red), a line break removed
//                        (over red, unstruck, in the diff's own font), added (over green), or none
//   width <points>       makes the main window this wide, as a drag of its trailing edge does
//   sidebarwidth <points>  makes the sidebar this wide, within its least and greatest widths, as a
//                        drag of its divider does
//   title <text>         until the main window's title is this text
//   leave <id>           the text field ends its editing, as when it is left or Return is pressed;
//                        a text view, as when it is left
//   keytitle <text>     until the key window's title is this text, such as the settings' pane's
//   toolbar <id>         chooses the item of the key window's toolbar with this identifier, as a
//                        click on it does, once the toolbar has it
//   toolbarselected <id>  until the key window's toolbar marks its item with this identifier
//   activate             as if the app became active again
//   handed <url>         as if the system handed the app this URL, or the folder at this absolute
//                        path, as `open -a` and the command line tool hand it
//   appearance <name>    draws the app light or dark, whatever the system's appearance is
//   chooser <path>       until a panel that chooses the program a folder opens with is open, and
//                        answers the first opened with the application at the path, or cancels it
//                        where the path is `cancel`, in place of a person
//   save <name> <path>   until a save panel is open, and answers the first opened with the file at
//                        the path, or cancels it where the path is `cancel`, in place of a person;
//                        it fails where the panel proposed another name
//   openfile <title> <path>  until an open panel of a file the core reads is open, and answers the
//                        first opened with the file at the path, or cancels it where the path is
//                        `cancel`; it fails where the panel has another title, its spaces as
//                        dashes in <title>
//   browser <address>    until an address of the web is asked to open, which no browser opens under
//                        a script, and answers the first asked as opened; it fails where it is
//                        another address
//   browserrefuses <address> <said>  the same, answered as the system refusing it with these words
//   run <command>        a shell command, such as a change of the working tree from outside
//   holds <command>      until a shell command succeeds, such as a test of the clipboard or of a
//                        file the app writes
//   idle                 until the core runs no call but those that ask the person or wait for an
//                        effect of the shell's: what the commands before began has ended
//   snapshot <name>      the key window, else the app's window in front, with its toolbar as
//                        <name>.png, and none of the app's windows behind it; its sheet as
//                        <name>.sheet.png, its popover as <name>.popover.png, the open list of a
//                        combo box as <name>.list.png and an open menu as <name>.menu.png, where
//                        the menu is a window of the app; each as the window server shows it, so a
//                        sheet's picture has its window under it, and the window's its sheet. It
//                        waits until two pictures of them in a row are the same, what moves in
//                        them done, for 2 seconds at most; it fails where it has no picture of the
//                        window or a file is not written
//   quit                 asks the core to quit, as the Quit item does; the app ends once it has

import AppKit
import CGitDesk
import Synchronization

@MainActor
final class UIScript {
    private var commands: [[String]]
    private weak var windows: Windows?
    /// The window of a repository a command acts on: the key one, else the first.
    private var shell: Shell? {
        guard let windows else { return nil }
        return (windows.key as? Shell) ?? windows.open.values.compactMap { $0 as? Shell }.first
    }
    /// What a command sends to: the key window, else the app.
    private var core: Core? {
        windows?.key?.core ?? shell?.core ?? windows?.app
    }
    /// When the command first tried again, while it does.
    private var retrying: Double?
    /// The shell command of `run` that runs: the main thread doesn't wait for it, so the window
    /// answers while it does.
    private var ran: Process?
    /// When the script last sent a click.
    private var lastClick = 0.0
    /// How many events and effects the core handed the shell.
    private var heard = 0
    /// The calls in flight the newest view lists that ask nobody, each with the effect it waits
    /// for, if it waits for one.
    private var calls: [(id: UInt64, effect: gd_effect_id?)] = []
    /// The effect of the shell's each call was handed last, by the call's id.
    private var shellRuns: [UInt64: gd_effect_id] = [:]
    /// Whether a call runs that asks nobody and waits for no effect of the shell's.
    private var working: Bool {
        calls.contains { call in call.effect == nil || shellRuns[call.id] != call.effect }
    }
    /// After a command that acts: what the core had handed over then, and when it ran.
    private var settling: (heard: Int, since: Double)?
    /// Each app that was made active while the script ran, and the command it ran then.
    private var activated: [(app: String, command: String)] = []
    /// The menu or popover `closemenu` or `closepopover` closes, and the view it drew: the command
    /// is done once the core shows another view, so the next command acts on what is under it.
    private var closing: (menu: NSMenu?, view: gd_view_id?)?
    /// The drag `dragover` or `cardover` holds over a table or a column, until `dragend` ends it.
    private var held: (() -> Void)?
    /// The widths and heights of tables, kept by `gridmark` under a name.
    private var grids: [String: ([CGFloat], [CGFloat])] = [:]

    /// The file of the script, which `GITDESK_UI_SCRIPT` names; nil where none drives the app.
    private static let path = ProcessInfo.processInfo.environment["GITDESK_UI_SCRIPT"]
    /// The folder of a driven session (Drive.swift), which `GITDESK_UI_DRIVE` names; nil where
    /// none drives the app so.
    private static let driveFolder = ProcessInfo.processInfo.environment["GITDESK_UI_DRIVE"]
    /// A script or a driven session drives the app: the views keep nothing in the user defaults,
    /// so that each session starts as the one before did.
    static let drives = path != nil || driveFolder != nil
    /// A driven session drives the app, whose pointer its commands move: the sidebar's rows open
    /// without their animation.
    static let driven = driveFolder != nil
    /// A script drives the app, which answers in place of a browser.
    static let scripted = path != nil
    /// How long a driven session waits for a command before it ends, in seconds.
    private static let driveIdle = 600.0

    /// Whether the script writes the commands it starts, and where it stays, to stderr:
    /// `GITDESK_UI_TRACE` is set and not empty.
    private nonisolated static let tracing = !(ProcessInfo.processInfo.environment["GITDESK_UI_TRACE"] ?? "").isEmpty

    /// What is to run the next step, as the trace names it.
    private enum Next: String {
        case running = "none, a step runs or the script has ended"
        case delay = "a step after a delay"
        case still = "a step once the main run loop is about to wait, which it has not been since"
        case queued = "a step the main run loop queued as it was about to wait, not run yet"
    }

    /// Where the script is, which the timer of the trace reads off the main thread.
    private struct Watched {
        var command = ""
        var since = 0.0
        var stepped = 0.0
        var next = Next.running
        var settling = false
        /// How many times the trace named the command as one the script stays at.
        var named = 0
    }

    private nonisolated static let watched = Mutex(Watched())

    /// Changes what the trace's timer reads, where the script traces.
    private nonisolated static func watch(_ change: (inout Watched) -> Void) {
        guard tracing else { return }
        watched.withLock { change(&$0) }
    }

    /// The seconds since the process started, by the kernel's time of its start.
    private nonisolated static func sinceLaunch() -> Double {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&name, 4, &info, &size, nil, 0) == 0 else { return -1 }
        let start = info.kp_proc.p_un.__p_starttime
        return Date().timeIntervalSince1970 - (Double(start.tv_sec) + Double(start.tv_usec) / 1e6)
    }

    private nonisolated static func trace(_ line: String) {
        let at = String(format: "%.2f", sinceLaunch())
        FileHandle.standardError.write("ui trace: \(at) s: \(line)\n".data(using: .utf8)!)
    }

    /// The timer of the trace, on a queue of its own: it names a command the script has been at
    /// for 30 seconds, and again every 30, with what is to run its next step.
    private var watcher: DispatchSourceTimer?

    private nonisolated static func startWatching() -> DispatchSourceTimer {
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "org.gitdesk.uiscript.trace"))
        timer.schedule(deadline: .now() + 5, repeating: 5)
        timer.setEventHandler {
            let line: String? = watched.withLock { watched in
                let at = ProcessInfo.processInfo.systemUptime
                guard at - watched.since >= Double(30 * (watched.named + 1)) else { return nil }
                watched.named += 1
                return String(format: "at `%@` for %.0f s, its last step %.1f s ago; next: %@; settling: %@",
                              watched.command, at - watched.since, at - watched.stepped, watched.next.rawValue,
                              watched.settling ? "yes" : "no")
            }
            if let line { trace(line) }
        }
        timer.resume()
        return timer
    }

    /// How many commands the script has done, and the one of them it traced last.
    private var done = 0
    private var traced = -1

    init?(windows: Windows) {
        if let path = Self.path {
            // A session no script drives would wait for nobody, until it is ended from outside.
            let text: String
            do { text = try String(contentsOfFile: path, encoding: .utf8) } catch {
                let why = "ui script: \(path) is not read as UTF-8: \(error.localizedDescription)\n"
                FileHandle.standardError.write(why.data(using: .utf8)!)
                exit(1)
            }
            commands = text.split(separator: "\n").map { $0.split(separator: " ", maxSplits: 2).map(String.init) }
                .filter { !$0.isEmpty && !$0[0].hasPrefix("#") }
        } else if let folder = Self.driveFolder {
            // The commands come one at a time, from the folder.
            commands = []
            drive = DriveFolder(folder)
        } else {
            return nil
        }
        self.windows = windows
        // A context menu a view of the shell makes itself, as a cell of a table in a text does.
        let center = NotificationCenter.default
        center.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { note in
            // The queue is the main one, where the menu tracks.
            nonisolated(unsafe) let menu = note.object as? NSMenu
            MainActor.assumeIsolated {
                if let menu, menu.supermenu == nil, menu !== NSApp.mainMenu { self.contextMenu = menu }
            }
        }
        center.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { note in
            nonisolated(unsafe) let menu = note.object as? NSMenu
            MainActor.assumeIsolated { if self.contextMenu === menu { self.contextMenu = nil } }
        }
    }

    /// The folder of a driven session, which the commands come from one at a time.
    private var drive: DriveFolder?
    /// The actions of a driven session's commands that wait, by their numbers.
    private var driving: [Int: DriveAction] = [:]
    /// Whether the driven session placed the main window, which it does once.
    private var placed = false
    /// Whether the driven session ends, at `end` or for waiting too long for a command.
    private var driveEnds = false
    /// A menu of the driven session's menu bar is to open, and has not begun to.
    private var barOpening = false
    /// A menu of the menu bar `menubarmenu` opened in the window, while it is open.
    private var menuBarMenu: NSMenu?
    /// The menu of a pop-up or pull-down button `popupmenu` opened, while it is open.
    private var popupMenu: NSMenu?
    /// A context menu that is open, which a view made itself.
    private var contextMenu: NSMenu?

    /// The text a text view shows, each chip of a reference as its words.
    private static func words(_ text: NSTextView) -> String {
        text.textStorage.map(ReferenceChip.spoken) ?? text.string
    }

    /// The menu that is open, if one is.
    private func menu() -> NSMenu? {
        menuBarMenu ?? popupMenu ?? CardMenu.opened ?? shell?.openedMenu ?? contextMenu
    }

    /// The item of `menu` or of a menu under it with the identifier `id`.
    private func menuBarItem(_ id: String, in menu: NSMenu?) -> NSMenuItem? {
        for item in menu?.items ?? [] {
            if item.identifier?.rawValue == id { return item }
            if let found = menuBarItem(id, in: item.submenu) { return found }
        }
        return nil
    }

    /// Whether the item of the menu bar is enabled, as AppKit validates it when its menu opens: by
    /// the shell for an item that sends an action, else by the responder that takes its action,
    /// which may word it too, as the window words Show Sidebar. An item with no action is enabled
    /// while it has a submenu, as AppKit enables it.
    private func validate(_ item: NSMenuItem) -> Bool {
        guard let action = item.action else { return item.submenu != nil }
        if item.target === windows { return windows?.validateMenuItem(item) == true }
        let target = NSApp.target(forAction: action, to: item.target, from: item)
        if target == nil { return false }
        return (target as? NSUserInterfaceValidations)?.validateUserInterfaceItem(item)
            ?? (target as? NSMenuItemValidation)?.validateMenuItem(item) ?? true
    }

    /// The key of an item of the menu bar as `key` writes it, its modifiers in Apple's order:
    /// `ctrl+alt+shift+cmd+p`, `cmd+delete`; `none` where it has none.
    private static func keys(of item: NSMenuItem) -> String {
        guard !item.keyEquivalent.isEmpty else { return "none" }
        let flags = item.keyEquivalentModifierMask
        let upper = item.keyEquivalent != item.keyEquivalent.lowercased()
        var parts: [String] = []
        if flags.contains(.control) { parts.append("ctrl") }
        if flags.contains(.option) { parts.append("alt") }
        if flags.contains(.shift) || upper { parts.append("shift") }
        if flags.contains(.command) { parts.append("cmd") }
        let named = ["\u{8}": "delete", "\u{F700}": "up", "\u{F701}": "down"]
        parts.append(named[item.keyEquivalent] ?? item.keyEquivalent.lowercased())
        return parts.joined(separator: "+")
    }

    /// The main window, which has the toolbar.
    private var mainWindow: NSWindow? {
        shell?.window ?? NSApp.windows.first { $0.toolbar != nil }
    }

    /// Whether a command looks into `window`: the window in front and what is over it, a sheet,
    /// a popover or a menu, and no other window of the app, which is behind.
    private func inFront(_ window: NSWindow) -> Bool {
        guard let windows, let key = windows.key?.window else { return true }
        return window === key || !windows.open.values.contains { $0.window === window }
    }

    /// The action called `name`: the id whose name the header gives as `name`.
    private func action(named name: String) -> gd_action_id? {
        (0 ..< 1024).lazy.map { gd_action_id(rawValue: $0) }.first { text(gd_action_name($0)) == name }
    }

    /// The window's view with its title bar and toolbar, or its content view.
    private func frameView(of window: NSWindow) -> NSView? {
        window.contentView?.superview ?? window.contentView
    }

    private static var now: Double { ProcessInfo.processInfo.systemUptime }

    /// What a command did: it is done, and the next one follows, or it runs again in a moment.
    private enum Outcome {
        case done, later
    }

    /// Tries the command again in a moment, until it has tried for 15 seconds.
    private func retry(_ why: @autoclosure () -> String) -> Outcome {
        let since = retrying ?? Self.now
        retrying = since
        if Self.now - since > 15 { fail(why()) }
        after(0.02) { self.step() }
        return .later
    }

    /// How the shell command of `command` ended, which it starts where none runs, or nil while it
    /// runs: the command is then tried again in a moment, for as long as it takes.
    private func ended(_ command: [String]) -> Int32? {
        if let shell = ran, !shell.isRunning {
            ran = nil
            return shell.terminationStatus
        }
        if ran == nil {
            let shell = Process()
            shell.executableURL = URL(fileURLWithPath: "/bin/sh")
            shell.arguments = ["-c", command.dropFirst().joined(separator: " ")]
            do { try shell.run() } catch { fail("the command didn't start: \(error)") }
            ran = shell
        }
        after(0.02) { self.step() }
        return nil
    }

    /// The commands that act: each is followed once what it caused settled (`settled`).
    private static let acting: Set<String> = [
        "click", "link", "rightclick", "doubleclick", "secondclick", "press", "disclose", "select", "pick", "menubar",
        "closemenu", "closepopover", "closepicker", "key", "send", "type", "choose", "scroll", "wheel", "gutter",
        "rightgutter", "drag",
        "text", "righttext", "textdrag", "textword", "findtype", "drop", "dragover", "dragend", "carddrop",
        "cardover", "width",
        "sidebarwidth", "leave", "toolbar", "activate", "handed", "chooser", "save", "browser", "browserrefuses",
        "openfile", "quit", "driveact",
    ]

    /// Whether what a command that acts caused settled: the core answered it, or gave no answer for a
    /// tenth of a second, and runs no call that asks nobody and waits for no effect of the shell's;
    /// or 2 seconds passed. The second click of a double click waits for the answer alone, and for
    /// no call the first click started: a table takes two clicks further apart than the system's
    /// interval for no double click, and a call may run for longer.
    private func settled(_ after: (heard: Int, since: Double)) -> Bool {
        let passed = Self.now - after.since
        let answered = heard > after.heard || passed >= 0.1
        return passed >= 2 || answered && (!working || commands.first?.first == "secondclick")
    }

    /// What the core handed the shell, which the windows received first.
    private func heard(_ delivery: Delivery) {
        heard += 1
        switch delivery {
        case .effect(let effect):
            shellRuns[effect.c.pointee.request_id] = effect.c.pointee.effect_id
        case .event(let event):
            guard let shown = event.c.pointee.shown?.pointee else { return }
            // While a quit waits for the calls, they are what it waits for, and no command's.
            calls = shown.quit == GD_QUIT_WAITING ? []
                : list(shown.running, shown.running_len).filter { $0.has_asking == 0 }
                    .map { ($0.id, $0.has_effect != 0 ? $0.effect : nil) }
        }
    }

    func start() {
        if let session = windows?.app.session {
            let receive = session.receive
            session.receive = { [weak self] delivery in
                receive(delivery)
                self?.heard(delivery)
            }
        }
        let own = ProcessInfo.processInfo.processIdentifier
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier != own else { return }
            let name = app.localizedName ?? app.bundleIdentifier ?? "pid \(app.processIdentifier)"
            // The observer runs on the main queue it names.
            MainActor.assumeIsolated {
                guard let self else { return }
                self.activated.append((name, self.commands.first?.joined(separator: " ") ?? ""))
            }
        }
        if Self.tracing {
            Self.watch { $0.since = Self.now }
            watcher = Self.startWatching()
        }
        after(0.5) { self.step() }
    }

    private func after(_ seconds: Double, _ run: @escaping @MainActor @Sendable () -> Void) {
        Self.watch { $0.next = .delay }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { run() }
    }

    /// Runs `run` once the main run loop has nothing left to do and is about to wait: what came
    /// before it is handled, laid out and drawn, as Core Animation commits before it waits.
    private func whenStill(_ run: @escaping @MainActor @Sendable () -> Void) {
        Self.watch { $0.next = .still }
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, false,
                                                          3_000_000) { _, _ in
            Self.watch { $0.next = .queued }
            DispatchQueue.main.async { run() }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    /// The exit code of a script that failed after another app was made active while it ran.
    private static let disturbed: Int32 = 86

    /// Ends the app with exit code 1, or with `disturbed`, and leaves a snapshot beside the script.
    private func fail(_ why: String) -> Never {
        let command = commands.first?.joined(separator: " ") ?? ""
        FileHandle.standardError.write("ui script: \(command): \(why)\n".data(using: .utf8)!)
        // Whether a click could have gone to make the window key, rather than to the view.
        let key = NSApp.keyWindow.map { "\(type(of: $0)) \"\($0.title)\"" } ?? "none"
        let state = "ui script: the app is \(NSApp.isActive ? "" : "not ")active, its key window \(key)\n"
        FileHandle.standardError.write(state.data(using: .utf8)!)
        for (app, at) in activated {
            let line = "ui script: \(app) was made active at `\(at)`, which closes a popover or a menu of the app\n"
            FileHandle.standardError.write(line.data(using: .utf8)!)
        }
        if let path = Self.path { snapshot(path + ".failed") }
        exit(activated.isEmpty ? 1 : Self.disturbed)
    }

    /// The window of the app a snapshot is of: the key one, which the commands act on, else the
    /// one of the app's windows in front.
    private var frontWindow: NSWindow? {
        guard let windows else { return nil }
        if let key = windows.key?.window { return key }
        return NSApp.orderedWindows.first { window in windows.open.values.contains { $0.window === window } }
    }

    /// Whether `window` is, or is over, one of the app's windows other than `front`: a window
    /// behind it, or a sheet of one.
    private func behind(_ window: NSWindow, front: NSWindow?) -> Bool {
        guard let windows, let front else { return false }
        var root = window
        while let parent = root.sheetParent ?? root.parent { root = parent }
        return root !== front && windows.open.values.contains { $0.window === root }
    }

    /// Writes the window in front and each window shown over it as a PNG: the window to
    /// `<name>.png`, a sheet to `<name>.sheet.png`, a popover to `<name>.popover.png`, the open list
    /// of a combo box and the completion list to `<name>.list.png`, which takes its parent's level
    /// as a child window does, and an open menu to `<name>.menu.png`. The app's other
    /// windows, behind it, are left out.
    /// A window is captured from the screen, as the window server draws it, with its glass. Where
    /// `screencapture` gives no picture, as in a session that is not on the display, the window
    /// server's picture of the window is taken instead, its glass with nothing behind it, which
    /// shows a menu's items: they are drawn out of the app's process. Where neither gives one, its
    /// views draw themselves, which leaves the glass, and a menu's items, blank.
    private func snapshot(_ name: String) {
        for (file, png) in pictures(name) { try? png.write(to: URL(fileURLWithPath: file)) }
    }

    /// The PNGs `snapshot` writes, by their files.
    private func pictures(_ name: String) -> [String: Data] {
        let front = frontWindow
        var pictures: [String: Data] = [:]
        // A child window that takes no click, as the find indicator that bounces over a match a find
        // bar found, is no picture of its own: the window under it shows the match.
        let shown = NSApp.windows.filter { window in
            window.isVisible && !behind(window, front: front)
                && !(window.parent != nil && window.ignoresMouseEvents)
        }
        for window in shown {
            let over = window.isSheet ? ".sheet"
                : window === shell?.openedPopover?.contentViewController?.view.window
                    || window === IssuePicker.opened?.contentViewController?.view.window ? ".popover"
                : String(describing: type(of: window)).contains("ComboBox") || window is CompletionList.Panel ? ".list"
                : window.level.rawValue >= NSWindow.Level.popUpMenu.rawValue ? ".menu"
                : ""
            let file = name + over + ".png"
            if let png = capture(window) ?? windowImage(window) {
                pictures[file] = png
                continue
            }
            guard let view = frameView(of: window), let image = view.bitmapImageRepForCachingDisplay(in: view.bounds)
            else { continue }
            view.cacheDisplay(in: view.bounds, to: image)
            pictures[file] = image.representation(using: .png, properties: [:])
        }
        return pictures
    }

    /// The pixels of the pictures the last try of a snapshot took, and when its first try was.
    private var lastPictures: (pixels: [String: Data], since: Double)?

    /// The pixels of PNGs, by their files: two captures of what holds still differ in their
    /// metadata alone.
    private static func pixels(_ pictures: [String: Data]) -> [String: Data] {
        pictures.compactMapValues { png in
            NSBitmapImageRep(data: png).flatMap { image in
                image.bitmapData.map { Data(bytes: $0, count: image.bytesPerRow * image.pixelsHigh) }
            }
        }
    }

    /// Captures `window` from the screen with `screencapture`, without its shadow, as a PNG. Nil
    /// where that writes no file: the process may not record the screen, or the display is asleep.
    private func capture(_ window: NSWindow) -> Data? {
        window.displayIfNeeded()
        CATransaction.flush()
        let file = NSTemporaryDirectory() + "gitdesk-ui-script-\(ProcessInfo.processInfo.processIdentifier).png"
        try? FileManager.default.removeItem(atPath: file)
        defer { try? FileManager.default.removeItem(atPath: file) }
        let run = Process()
        run.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        run.arguments = ["-x", "-o", "-l", String(window.windowNumber), file]
        run.standardError = FileHandle.nullDevice
        guard (try? run.run()) != nil else { return nil }
        run.waitUntilExit()
        return run.terminationStatus == 0 ? FileManager.default.contents(atPath: file) : nil
    }

    /// A picture of `window` as the window server holds it, without its shadow, as a PNG, which
    /// `CGWindowListCreateImage` takes of a window of the app's own without the right to record the
    /// screen, in a session that is not on the display too. Nil where it gives none.
    private func windowImage(_ window: NSWindow) -> Data? {
        guard let create = Self.createWindowImage,
            let image = create(
                .null, CGWindowListOption.optionIncludingWindow.rawValue, CGWindowID(window.windowNumber),
                CGWindowImageOption.boundsIgnoreFraming.rawValue
            )?.takeRetainedValue()
        else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }

    /// `CGWindowListCreateImage`, which the SDK keeps from Swift and the system still has, found by
    /// its name; nil where the system has none.
    static let createWindowImage = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage")
        .map { unsafeBitCast($0, to: (@convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?).self) }

    /// The rows of `box`'s list as text, from its items or from its data source.
    private func comboRows(_ box: NSComboBox) -> [String] {
        guard box.usesDataSource else { return box.objectValues.map { "\($0)" } }
        return (0..<box.numberOfItems).map { index in
            let value = box.dataSource?.comboBox?(box, objectValueForItemAt: index)
            return (value as? NSAttributedString)?.string ?? value.map { "\($0)" } ?? ""
        }
    }

    /// Why this app is active, or no window of the app named `other` is in front of every window of
    /// this app, by the window server's order of the windows on screen, front first; nil where
    /// neither is so.
    private func notBehind(_ other: String) -> String? {
        if NSApp.isActive { return "the app is active, not \(other)" }
        let own = ProcessInfo.processInfo.processIdentifier
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        // A window of the app at any level counts, a list over a field as a menu is among them.
        for info in windows {
            if info[kCGWindowOwnerPID as String] as? pid_t == own, info[kCGWindowAlpha as String] as? Double != 0 {
                return "a window of the app is in front of every window of \(other)"
            }
            if info[kCGWindowOwnerName as String] as? String == other, info[kCGWindowLayer as String] as? Int == 0 {
                return nil
            }
        }
        return "no window of \(other) is on screen"
    }

    private func find(_ id: String) -> NSView? {
        // The deepest view with the identifier: a toolbar item's viewer takes that of its view.
        func search(_ view: NSView) -> NSView? {
            for child in view.subviews { if let found = search(child) { return found } }
            if view.accessibilityIdentifier() == id, !view.isHiddenOrHasHiddenAncestor { return view }
            return nil
        }
        // A view of an item of the menu that is open, as the filter of the list of repositories.
        for item in menu()?.items ?? [] {
            if let view = item.view, let found = search(view) { return found }
        }
        // A sheet and a popover are in front of their window; the toolbar is in the window's frame.
        for window in NSApp.windows.reversed() where window.isVisible && inFront(window) {
            if let frame = frameView(of: window), let found = search(frame) { return found }
        }
        return nil
    }

    /// The table or the outline that holds `view`.
    private func enclosing(_ view: NSView) -> NSTableView? {
        var table = view.superview
        while table != nil, !(table is NSTableView) { table = table?.superview }
        return table as? NSTableView
    }

    /// What a drag of the row of `table` that holds `view` carries, written to the script's
    /// pasteboard of a drag: that row, with the rows selected beside it where it is one of them,
    /// as the table's data source writes them. It fails where the table drags none of them.
    private func drag(_ view: NSView, of table: NSTableView) -> NSPasteboard {
        let row = table.row(for: view)
        let rows = table.isRowSelected(row) ? table.selectedRowIndexes : IndexSet(integer: row)
        let writers = rows.compactMap { table.dataSource?.tableView?(table, pasteboardWriterForRow: $0) }
        if writers.isEmpty { fail("\(view.accessibilityIdentifier()) is not dragged") }
        let board = NSPasteboard(name: .init("org.gitdesk.uiscript.drag"))
        board.clearContents()
        board.writeObjects(writers)
        return board
    }

    /// Posts a key with modifiers, written as `cmd+shift+n`, to the key window. The event is made
    /// from the key's code on a US keyboard, as the keyboard's are: the menu bar matches a key
    /// with Shift, such as ⇧⌘O, only in such an event, and takes it for ⌘O in one made from its
    /// characters.
    private func press(_ keys: String) {
        guard let (code, flags) = Keyboard.combination(keys) else { fail("unknown key or modifier in \(keys)") }
        guard let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true) else {
            fail("no key event")
        }
        event.flags = flags
        guard let down = NSEvent(cgEvent: event) else { fail("no key event") }
        NSApp.postEvent(down, atStart: false)
    }

    /// A row of the diff's text, its side and a character of it, as a command names them: `4` the
    /// row 4, or its old side in the split layout, `4r` the new side of the row 4, `4r:2` before
    /// the character 2 of its text, from 0.
    /// The names of `textcolor` for the cases of `gd_SyntaxScope`, in their order.
    private static let scopes = [
        "keyword", "string", "comment", "type", "function", "constant", "property", "attribute", "tag", "link",
        "heading", "quote",
    ]

    /// `color` as `appearance` draws it, as #rrggbb.
    private static func hex(_ color: NSColor, in appearance: NSAppearance) -> String {
        var shown = ""
        appearance.performAsCurrentDrawingAppearance {
            guard let srgb = color.usingColorSpace(.sRGB) else { return }
            shown = String(format: "#%02x%02x%02x", Int((srgb.redComponent * 255).rounded()),
                           Int((srgb.greenComponent * 255).rounded()), Int((srgb.blueComponent * 255).rounded()))
        }
        return shown
    }

    /// The styles of `range` of the rich text editor's text, as `richstyle` names them: those every
    /// character has, bold, italic, strike, code and link, or plain where none has any; as it is
    /// drawn, boldfont, italicfont and mono; and of its paragraph's block, its kind (paragraph,
    /// heading1 to heading6, item, codeblock, opaque, rule, cell), an item's marker (bullet, number,
    /// task, taskdone), depth1 and the like in lists, and quote where it is in one.
    static func richStyles(_ storage: NSTextStorage, _ range: NSRange) -> Set<String> {
        var has: Set<String> = []
        let inline: [(NSAttributedString.Key, String)] = [(.richBold, "bold"), (.richItalic, "italic"),
                                                          (.richStrike, "strike"), (.richCode, "code"),
                                                          (.richLink, "link")]
        for (key, name) in inline {
            var all = true
            storage.enumerateAttribute(key, in: range) { value, _, _ in if value == nil { all = false } }
            if all { has.insert(name) }
        }
        if has.isEmpty { has.insert("plain") }
        if let font = storage.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont {
            let traits = font.fontDescriptor.symbolicTraits
            if traits.contains(.bold) { has.insert("boldfont") }
            if traits.contains(.italic) { has.insert("italicfont") }
            if traits.contains(.monoSpace) { has.insert("mono") }
        }
        guard let style = storage.attribute(.richBlock, at: range.location, effectiveRange: nil) as? BlockStyle else {
            return has
        }
        let shape = style.shape
        let kinds: [gd_BlockKind: String] = [GD_BlockKind_paragraph: "paragraph", GD_BlockKind_listItem: "item",
                                             GD_BlockKind_codeBlock: "codeblock", GD_BlockKind_opaque: "opaque",
                                             GD_BlockKind_rule: "rule", GD_BlockKind_tableCell: "cell"]
        has.insert(shape.kind == GD_BlockKind_heading ? "heading\(shape.level)" : kinds[shape.kind] ?? "")
        if shape.kind == GD_BlockKind_listItem {
            let markers: [gd_ListMarker: String] = [GD_ListMarker_bullet: "bullet", GD_ListMarker_number: "number",
                                                    GD_ListMarker_task: "task", GD_ListMarker_taskDone: "taskdone"]
            has.insert(markers[shape.marker] ?? "")
        }
        if shape.listDepth > 0 { has.insert("depth\(shape.listDepth)") }
        if shape.quoteDepth > 0 { has.insert("quote") }
        return has
    }

    /// The text views of the cells of the tables drawn in `text`, each table's in the order of the
    /// text (RichTable.swift).
    static func cells(of text: NSTextView) -> [NSTextView] {
        guard let storage = text.textStorage else { return [] }
        return TableHost.tables(of: storage).flatMap { $0.attachment.grid.cells.joined() }
    }

    /// The chips of `text` and of the cells of its tables, in their order.
    static func chips(of text: NSTextView) -> [(chip: ReferenceChip, range: NSRange)] {
        ([text] + cells(of: text)).compactMap(\.textStorage).flatMap { ReferenceChip.chips(of: $0) }
    }

    private static func sideOf(_ argument: Substring) -> (row: Int, side: DiffSide, column: Int)? {
        let parts = argument.split(separator: ":", maxSplits: 1)
        guard let first = parts.first else { return nil }
        let new = first.hasSuffix("r")
        guard let row = Int(new ? first.dropLast() : first) else { return nil }
        let column = parts.count == 2 ? Int(parts[1]) : 0
        guard let column else { return nil }
        return (row, new ? .new : .old, column)
    }

    /// The points of the window of `rows` of the diff's `lines`, near the leading edge of the
    /// gutter of each row's side, or in its text before its character where `inText`; nil where
    /// one is not shown.
    private func points(_ rows: [(row: Int, side: DiffSide, column: Int)], of lines: DiffLines,
                        inText: Bool) -> [NSPoint]? {
        var points: [NSPoint] = []
        for (row, side, column) in rows {
            if row < 0 || row >= lines.rowCount { fail("the diff has no row \(row)") }
            guard let point = lines.point(row: row, side: side, inText: inText, column: column) else { return nil }
            points.append(point)
        }
        return points
    }

    /// Where the line `number` of `view`, from 1, starts, or with `end` just past its end, in the
    /// window; nil where the view doesn't show it.
    private func linePoint(_ view: NSTextView, _ number: Int, end: Bool) -> NSPoint? {
        guard let manager = view.layoutManager, number >= 1 else { return nil }
        let string = view.string as NSString
        var start = 0
        for _ in 1 ..< number {
            let next = string.range(of: "\n", range: NSRange(location: start, length: string.length - start))
            if next.location == NSNotFound { return nil }
            start = next.location + 1
        }
        guard start < string.length else { return nil }
        let fragment = manager.lineFragmentUsedRect(forGlyphAt: manager.glyphIndexForCharacter(at: start),
                                                    effectiveRange: nil)
        let origin = view.textContainerOrigin
        let at = NSPoint(x: origin.x + (end ? fragment.maxX + 4 : 1), y: origin.y + fragment.midY)
        guard view.visibleRect.contains(at) else { return nil }
        return view.convert(at, to: nil)
    }

    /// Posts mouse events of `types` to `window`, at `points` in turn: the first event at the first
    /// point, the last at the last; each a click of `clicks`.
    private func post(_ types: [NSEvent.EventType], at points: [NSPoint], in window: NSWindow, clicks: Int = 1) {
        for (index, type) in types.enumerated() {
            guard let event = NSEvent.mouseEvent(
                with: type, location: points[min(index, points.count - 1)], modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                eventNumber: 0, clickCount: clicks, pressure: 1)
            else { fail("no event") }
            NSApp.postEvent(event, atStart: false)
        }
    }

    private func step() {
        Self.watch { watched in
            watched.next = .running
            watched.stepped = Self.now
            watched.settling = settling != nil
        }
        if let settling, !settled(settling) { return after(0.01) { self.step() } }
        settling = nil
        guard let command = commands.first else { return driveWaits() }
        if Self.tracing, traced != done {
            traced = done
            let line = command.joined(separator: " ")
            Self.watch { watched in
                watched.command = line
                watched.since = Self.now
                watched.settling = false
                watched.named = 0
            }
            Self.trace(line)
        }
        guard run(command) == .done else { return }
        retrying = nil
        commands.removeFirst()
        done += 1
        if Self.acting.contains(command[0]) {
            settling = (heard, Self.now)
            Self.watch { $0.settling = true }
        }
        whenStill { self.step() }
    }

    /// Runs `command`, the first of those left: each group of commands answers those it has, and
    /// nil for the others.
    private func run(_ command: [String]) -> Outcome {
        let argument = command.count > 1 ? command[1] : ""
        let rest = command.count > 2 ? command[2] : ""
        if let outcome = checkCommand(command, argument, rest) ?? menuCommand(command, argument, rest)
            ?? menuBarCommand(command, argument, rest) ?? listCommand(command, argument, rest)
            ?? viewCommand(command, argument, rest) ?? diffCommand(command, argument, rest)
            ?? dragCommand(command, argument, rest) ?? appCommand(command, argument, rest)
            ?? driveCommand(command, argument) {
            return outcome
        }
        fail("unknown command \(command[0])")
    }

    /// The checks of what the views show: whether one is there, enabled, focused or selected, its
    /// state, its text, its help and its size, and the titles of the windows and the toolbar's mark.
    private func checkCommand(_ command: [String], _ argument: String, _ rest: String) -> Outcome? {
        switch command[0] {
        case "wait":
            let view = find(argument)
            if view == nil || (view as? NSControl)?.isEnabled == false {
                return retry("\(argument) did not appear")
            }
        case "gone":
            if find(argument) != nil { return retry("\(argument) is still there") }
        case "behind":
            if let why = notBehind(argument) { return retry(why) }
        case "disabled":
            guard let control = find(argument) as? NSControl else { return retry("no control \(argument)") }
            if control.isEnabled { return retry("\(argument) is enabled") }
        case "focused", "unfocused":
            // A text field edits in its window's field editor, whose delegate it is.
            guard let view = find(argument) else { return retry("no view \(argument)") }
            let responder = view.window?.firstResponder
            let editor = (responder as? NSTextView)?.delegate
            let focused = responder === view || editor != nil && editor === view
            if focused != (command[0] == "focused") {
                return retry("\(argument) has \(focused ? "the" : "no") focus")
            }
        case "rowselected", "rowunselected":
            guard let view = find(argument) else { return retry("no view \(argument)") }
            guard let table = enclosing(view) else { fail("\(argument) is in no table") }
            let row = table.row(for: view)
            let selected = row >= 0 && table.isRowSelected(row)
            if selected != (command[0] == "rowselected") {
                return retry("the row of \(argument) is \(selected ? "" : "not ")selected")
            }
        case "axselected", "axunselected":
            // A view that is no row, such as a card of the board, by what it tells VoiceOver.
            guard let view = find(argument) else { return retry("no view \(argument)") }
            let selected = view.isAccessibilitySelected()
            if selected != (command[0] == "axselected") {
                return retry("\(argument) is \(selected ? "" : "not ")selected")
            }
        case "state":
            let state = (find(argument) as? NSButton)?.state
            let name = state == .on ? "on" : state == .off ? "off" : state == .mixed ? "mixed" : "none"
            if name != rest { return retry("\(argument) is \(name), not \(rest)") }
        case "wider":
            if let lines = find(argument) as? DiffLines {
                if !lines.wider { return retry("no side of \(argument) is wider than it shows") }
                break
            }
            guard let view = find(argument), let clip = view.enclosingScrollView?.contentView else {
                return retry("no scrolled view \(argument)")
            }
            if view.frame.width <= clip.bounds.width {
                return retry("\(argument) is \(view.frame.width) wide, no wider than \(clip.bounds.width)")
            }
        case "taller":
            guard let view = find(argument), let clip = view.enclosingScrollView?.contentView else {
                return retry("no scrolled view \(argument)")
            }
            if view.frame.height <= clip.bounds.height {
                return retry("\(argument) is \(view.frame.height) tall, no taller than \(clip.bounds.height)")
            }
        case "gridmark", "gridsame":
            // The widths of a table's columns and the heights of its rows, kept, or the same as kept
            // under the name `rest`: a table read and then edited doesn't move.
            guard let grid = find(argument) as? TableGrid, !grid.widths.isEmpty else {
                return retry("no table \(argument) laid out")
            }
            let shown = (grid.widths, grid.heights)
            if command[0] == "gridmark" {
                grids[rest] = shown
            } else if let kept = grids[rest], kept != shown {
                return retry("\(argument) is \(shown), not \(kept)")
            }
        case "tableselected":
            guard let grid = find(argument) as? TableGrid else { return retry("no table \(argument)") }
            if !grid.selectedInText { return retry("\(argument) is not selected in its text") }
        case "scrolled":
            // The nearest scroll view around the view that is scrolled along the axis.
            guard let view = find(argument) else { return retry("no view \(argument)") }
            guard rest == "x" || rest == "y" else { fail("the axis is x or y, not \(rest)") }
            var scroll = view.enclosingScrollView
            while let around = scroll {
                let origin = around.contentView.bounds.origin
                if (rest == "x" ? origin.x : origin.y) > 0 { break }
                scroll = around.enclosingScrollView
            }
            if scroll == nil { return retry("no scroll view around \(argument) is scrolled along \(rest)") }
        case "expect":
            let view = find(argument)
            let shown = (view as? NSControl)?.stringValue ?? (view as? NSTextView).map(Self.words) ?? ""
            let title = (view as? NSButton)?.title ?? ""
            if !shown.contains(rest), !title.contains(rest) {
                return retry("\(argument) shows \"\(shown)\(title)\", not \"\(rest)\"")
            }
        case "is":
            let view = find(argument)
            let shown = (view as? NSButton)?.title ?? (view as? NSControl)?.stringValue
                ?? (view as? NSTextView).map(Self.words)
            if shown != rest { return retry("\(argument) shows \"\(shown ?? "nothing")\", not \"\(rest)\"") }
        case "link":
            guard let text = find(argument) as? NSTextView else { return retry("no text view \(argument)") }
            var found: (view: NSTextView, range: NSRange)?
            for view in [text] + UIScript.cells(of: text) {
                guard let storage = view.textStorage else { continue }
                let whole = NSRange(location: 0, length: storage.length)
                storage.enumerateAttribute(.link, in: whole) { value, range, stop in
                    // A reference's chip, one character, by its words.
                    let words = (value as? ReferenceChip)?.run.text ?? storage.attributedSubstring(from: range).string
                    if value != nil, words == rest {
                        found = (view, range)
                        stop.pointee = true
                    }
                }
                if found != nil { break }
            }
            guard let (view, found) = found, let window = view.window, let manager = view.layoutManager,
                  let container = view.textContainer
            else { return retry("\(argument) has no link \"\(rest)\"") }
            let glyphs = manager.glyphRange(forCharacterRange: found, actualCharacterRange: nil)
            let box = manager.boundingRect(forGlyphRange: glyphs, in: container)
            let origin = view.textContainerOrigin
            let at = view.convert(NSPoint(x: box.midX + origin.x, y: box.midY + origin.y), to: nil)
            if !view.visibleRect.contains(view.convert(at, from: nil)) {
                return retry("the link \"\(rest)\" of \(argument) is not shown")
            }
            post([.leftMouseDown, .leftMouseUp], at: [at], in: window)
        case "chips":
            guard let text = find(argument) as? NSTextView else { return retry("no text view \(argument)") }
            let chips = UIScript.chips(of: text)
            let words = chips.map(\.chip.run.text).joined(separator: " ")
            if words != rest { return retry("\(argument) has the chips \"\(words)\", not \"\(rest)\"") }
        case "chiphelp":
            let parts = rest.split(separator: " ", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { fail("chiphelp needs a chip's words and a text") }
            guard let text = find(argument) as? NSTextView else { return retry("no text view \(argument)") }
            guard let chip = UIScript.chips(of: text).first(where: { $0.chip.run.text == parts[0] })?.chip else {
                return retry("\(argument) has no chip \"\(parts[0])\"")
            }
            if !chip.help.contains(parts[1]) {
                return retry("the chip \"\(parts[0])\" has the help \"\(chip.help)\", not \"\(parts[1])\"")
            }
        case "help":
            let help = find(argument)?.toolTip ?? ""
            if !help.contains(rest) { return retry("\(argument) has the help \"\(help)\", not \"\(rest)\"") }
        case "label":
            let said = find(argument)?.accessibilityLabel() ?? ""
            if !said.contains(rest) { return retry("\(argument) has the label \"\(said)\", not \"\(rest)\"") }
        case "height":
            guard let view = find(argument), let other = find(rest) else { return retry("no \(argument) or \(rest)") }
            let (tall, its) = (view.frame.height, other.frame.height)
            if tall != its { return retry("\(argument) is \(tall) points tall, \(rest) \(its)") }
        case "trailing":
            guard let view = find(argument), let other = find(rest) else { return retry("no \(argument) or \(rest)") }
            // By the rectangles the layout aligns: a text field's frame is wider than its text.
            func end(_ of: NSView) -> CGFloat {
                let aligned = of.alignmentRect(forFrame: of.frame)
                return (of.superview?.convert(aligned, to: nil) ?? aligned).maxX
            }
            let (ends, its) = (end(view), end(other))
            if abs(ends - its) > 0.5 { return retry("\(argument) ends at \(ends), \(rest) at \(its)") }
        case "rows":
            let view = find(argument)
            let rows = (view as? NSTableView)?.numberOfRows ?? (view as? DiffLines)?.rowCount ?? -1
            if rows != Int(rest) { return retry("\(argument) has \(rows) rows, not \(rest)") }
        case "selected":
            let selected = (find(argument) as? NSTableView)?.selectedRowIndexes.count ?? -1
            if selected != Int(rest) { return retry("\(argument) has \(selected) rows selected, not \(rest)") }
        case "title":
            let title = mainWindow?.title ?? ""
            if title != command.dropFirst().joined(separator: " ") {
                return retry("the window is titled \"\(title)\"")
            }
        case "keytitle":
            let title = NSApp.keyWindow?.title ?? ""
            if title != command.dropFirst().joined(separator: " ") {
                return retry("the key window is titled \"\(title)\"")
            }
        case "toolbarselected":
            let selected = NSApp.keyWindow?.toolbar?.selectedItemIdentifier?.rawValue ?? "none"
            if selected != argument { return retry("the toolbar marks \(selected), not \(argument)") }
        default:
            return nil
        }
        return .done
    }

    /// The menu or the popover that is open: its items, a pick of one, and its close.
    private func menuCommand(_ command: [String], _ argument: String, _ rest: String) -> Outcome? {
        switch command[0] {
        case "menu":
            let items = menu()?.items.count ?? -1
            if items != Int(argument) { return retry("the menu has \(items) items, not \(argument)") }
        case "pick":
            if closing == nil {
                guard let open = menu() else { return retry("no menu is open") }
                // An item of the menu, or of a submenu of it.
                guard let item = menuBarItem(argument, in: open), let owner = item.menu else {
                    fail("the menu has no item \(argument)")
                }
                if !item.isEnabled { return retry("\(argument) is disabled") }
                closing = (open, nil)
                open.cancelTracking()
                owner.performActionForItem(at: owner.index(of: item))
            }
            // The menu's own event loop has ended, which takes the clicks until then.
            if let left = closing, menu() === left.menu {
                left.menu?.cancelTracking()
                return retry("the menu did not close")
            }
            closing = nil
        case "item":
            guard let item = menuBarItem(argument, in: menu()) else {
                return retry("the menu has no item \(argument)")
            }
            let words = [item.title, item.subtitle ?? "", item.badge?.stringValue ?? ""]
            if !rest.isEmpty, !words.contains(where: { $0.contains(rest) }) {
                return retry("\(argument) says \(words), not \"\(rest)\"")
            }
        case "noitem":
            guard let open = menu() else { return retry("no menu is open") }
            if menuBarItem(argument, in: open) != nil { return retry("the menu has the item \(argument)") }
        case "checked":
            guard let item = menuBarItem(argument, in: menu()) else {
                return retry("the menu has no item \(argument)")
            }
            if item.state != .on { return retry("\(argument) is not checked") }
        case "unchecked":
            guard let item = menuBarItem(argument, in: menu()) else {
                return retry("the menu has no item \(argument)")
            }
            if item.state != .off { return retry("\(argument) is checked") }
        case "closemenu":
            if closing == nil {
                guard let open = menu() else { fail("no menu is open") }
                // A menu of the shell's own leaves the view under it as it was.
                let own = open === menuBarMenu || open === popupMenu || open === CardMenu.opened
                closing = (open, own ? nil : shell?.shown?.view)
                open.cancelTracking()
            }
            // A menu of the menu bar leaves the view under it as it was: it names none.
            if let left = closing, menu() === left.menu || (left.view != nil && shell?.shown?.view == left.view) {
                // A menu that began to track after the first try closes at this one.
                if menu() === left.menu { left.menu?.cancelTracking() }
                return retry("the menu did not close")
            }
            closing = nil
        case "closepicker":
            // A picker of issues is the shell's own popover: it closes with no view of the core's.
            if let picker = IssuePicker.opened {
                picker.performClose(nil)
                return retry("the picker did not close")
            }
        case "closepopover":
            if closing == nil {
                guard let popover = shell?.openedPopover else { return retry("no popover is open") }
                closing = (nil, shell?.shown?.view)
                popover.performClose(nil)
            }
            if let left = closing, shell?.openedPopover != nil || shell?.shown?.view == left.view {
                return retry("the popover did not close")
            }
            closing = nil
        default:
            return nil
        }
        return .done
    }

    /// The items and the menus of the menu bar.
    private func menuBarCommand(_ command: [String], _ argument: String, _ rest: String) -> Outcome? {
        switch command[0] {
        case "menubar":
            // An item made from a model, such as a remote's, comes with the event that brings the model.
            guard let item = menuBarItem(argument, in: NSApp.mainMenu) else {
                return retry("the menu bar has no \(argument)")
            }
            if !validate(item) { return retry("\(argument) is disabled") }
            guard let action = item.action else { fail("\(argument) does nothing") }
            NSApp.sendAction(action, to: item.target, from: item)
        case "menubartitle":
            guard let item = menuBarItem(argument, in: NSApp.mainMenu) else { fail("the menu bar has no \(argument)") }
            _ = validate(item)
            if item.isHidden || !item.title.contains(rest) {
                return retry("\(argument) says \"\(item.title)\"\(item.isHidden ? ", hidden" : ""), not \"\(rest)\"")
            }
        case "menubardisabled":
            guard let item = menuBarItem(argument, in: NSApp.mainMenu) else { fail("the menu bar has no \(argument)") }
            if item.isHidden { fail("\(argument) is hidden") }
            if validate(item) { return retry("\(argument) is enabled") }
        case "menubarhelp":
            guard let item = menuBarItem(argument, in: NSApp.mainMenu) else { fail("the menu bar has no \(argument)") }
            if validate(item) { return retry("\(argument) is enabled") }
            let help = item.toolTip ?? ""
            if !help.contains(rest) { return retry("\(argument) has the help \"\(help)\", not \"\(rest)\"") }
        case "menubarkey":
            guard let item = menuBarItem(argument, in: NSApp.mainMenu) else { fail("the menu bar has no \(argument)") }
            let has = Self.keys(of: item)
            if has != rest { fail("\(argument) has the key \(has), not \(rest)") }
        case "popupmenu":
            // The button's own click, which opens its menu and tracks it until a choice or a close.
            guard let popup = find(argument) as? NSPopUpButton, let open = popup.menu else {
                return retry("no pop-up button \(argument)")
            }
            if !popup.isEnabled { return retry("\(argument) is disabled") }
            popupMenu = open
            RunLoop.performOnMain {
                popup.performClick(nil)
                if self.popupMenu === open { self.popupMenu = nil }
            }
        case "menubarmenu":
            // A copy of the menu, or of a submenu of one, as one without the menu bar over it can
            // pop up; its items keep their actions and targets, and are enabled as the menu bar's are.
            // A menu of the menu bar comes before a submenu of the same title.
            func named(_ menu: NSMenu?) -> NSMenu? {
                let subs = menu?.items.compactMap(\.submenu) ?? []
                return subs.first { $0.title == argument } ?? subs.lazy.compactMap(named).first
            }
            guard let menu = named(NSApp.mainMenu), let open = menu.copy() as? NSMenu
            else { fail("the menu bar has no menu \(argument)") }
            menuBarMenu = open
            // In the key window, the settings or About too, else the main one; with no window, at
            // the top left of the screen's visible frame.
            // A window that closes is the key one for a moment after it left the screen, and a menu
            // asked to open in it never does.
            let key = NSApp.keyWindow.flatMap { $0.isSheet ? nil : $0 }
            let view = (key ?? mainWindow).flatMap { $0.isVisible ? $0.contentView : nil }
            let screen = NSScreen.main?.visibleFrame ?? .zero
            let at = view.map { NSPoint(x: 40, y: $0.bounds.height - 8) }
                ?? NSPoint(x: screen.minX + 40, y: screen.maxY - 8)
            RunLoop.performOnMain {
                open.popUp(positioning: nil, at: at, in: view)
                if self.menuBarMenu === open { self.menuBarMenu = nil }
            }
        default:
            return nil
        }
        return .done
    }

    /// The labels of the segments of `control`, in their order.
    private func segmentLabels(_ control: NSSegmentedControl) -> [String] {
        (0 ..< control.segmentCount).map { control.label(forSegment: $0) ?? "" }
    }

    /// The list of a combo box or a popup, or the segments of a segmented control: what it offers,
    /// a pick of it, the segment selected, and the list's opening.
    private func listCommand(_ command: [String], _ argument: String, _ rest: String) -> Outcome? {
        switch command[0] {
        case "segment":
            guard let control = find(argument) as? NSSegmentedControl else {
                return retry("no segmented control \(argument)")
            }
            let picked = control.selectedSegment >= 0 ? segmentLabels(control)[control.selectedSegment] : "none"
            if picked != rest { return retry("\(argument) has \(picked) selected, not \(rest)") }
        case "choose", "option", "options":
            let view = find(argument)
            let box = view as? NSComboBox
            let popup = view as? NSPopUpButton
            let segments = view as? NSSegmentedControl
            // A row of a combo box is the name it offers, and what its list shows after a tab. The
            // first item of a pull-down button is its title, which its menu doesn't offer.
            let skipped = popup?.pullsDown == true ? 1 : 0
            guard let rows = box.map(comboRows) ?? popup.map({ Array($0.itemTitles.dropFirst(skipped)) })
                ?? segments.map(segmentLabels) else {
                return retry("no combo box, popup or segmented control \(argument)")
            }
            let items = rows.map { String($0.split(separator: "\t", maxSplits: 1).first ?? "") }
            if command[0] == "options" {
                if items.count != Int(rest) { return retry("\(argument) offers \(items.count) items, not \(rest)") }
            } else if command[0] == "option",
                      rows.contains(where: { $0.replacingOccurrences(of: "\t", with: " ") == rest }) {
                // A row that says the name and what its list shows after it, a space between.
            } else if let index = items.firstIndex(of: rest) {
                if command[0] == "choose" {
                    if (view as? NSControl)?.isEnabled == false { return retry("\(argument) is disabled") }
                    if let box { box.selectItem(at: index) }
                    if let popup, let action = popup.action {
                        // As a choice from its menu: the popup selects the item and sends its action.
                        popup.selectItem(at: index + skipped)
                        NSApp.sendAction(action, to: popup.target, from: popup)
                    }
                    if let segments, let action = segments.action {
                        // As a click on the segment: the control selects it and sends its action.
                        segments.selectedSegment = index
                        NSApp.sendAction(action, to: segments.target, from: segments)
                    }
                }
            } else {
                return retry("\(argument) offers \(rows), not \"\(rest)\"")
            }
        case "expand", "collapse":
            // The list of a combo box opens or closes, as VoiceOver opens it.
            guard let box = find(argument) as? NSComboBox else { return retry("no combo box \(argument)") }
            // The cell's own actions of its button, which AppKit doesn't publish: the accessibility
            // value says the list is open without opening it.
            let expand = command[0] == "expand"
            let shown = {
                NSApp.windows.contains { $0.isVisible && String(describing: type(of: $0)).contains("ComboBox") }
            }
            if shown() != expand, let cell = box.cell {
                let action = NSSelectorFromString(expand ? "popUp:" : "dismissPopUp:")
                if !cell.responds(to: action) { fail("the combo box \(argument) can't be opened or closed") }
                cell.perform(action, with: nil)
                if shown() != expand { return retry("the list of \(argument) didn't open or close") }
            }
        default:
            return nil
        }
        return .done
    }

    /// What acts on a view: a click, a key, an action sent, a text typed or left, a row selected or
    /// scrolled to, the width of the window and of the sidebar, an item of the toolbar.
    private func viewCommand(_ command: [String], _ argument: String, _ rest: String) -> Outcome? {
        switch command[0] {
        case "press":
            guard let button = find(argument) as? NSButton else { return retry("no button \(argument)") }
            if !button.isEnabled { return retry("\(argument) is disabled") }
            button.performClick(nil)
        case "disclose":
            // The control AppKit makes, which it shows while the pointer is over the row.
            guard let view = find(argument), let outline = enclosing(view) else {
                return retry("no view \(argument) in an outline")
            }
            let row = outline.row(for: view)
            guard row >= 0, let rowView = outline.rowView(atRow: row, makeIfNecessary: false),
                  let control = Sidebar.disclosure(of: rowView)
            else { fail("the row of \(argument) has no disclosure control") }
            control.performClick(nil)
        case "key":
            press(argument)
        case "send":
            guard let id = action(named: argument) else { fail("no action \(argument)") }
            core?.send(action: id)
        case "click", "rightclick", "doubleclick", "secondclick":
            // A table may count a row before it has made the row's view.
            guard let view = find(argument), let window = view.window else { return retry("no view \(argument)") }
            if (view as? NSControl)?.isEnabled == false { return retry("\(argument) is disabled") }
            // A sheet that is still closing takes the clicks of its window.
            if window.attachedSheet != nil { return retry("\(argument) is under a sheet") }
            // So may a popover the app closed, by a click under it or for the core, while it closes.
            if shell?.popoverClosing == true { return retry("a popover is still closing") }
            let at = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
            // The click lands on the view: one that still covers it, such as the screen it replaces,
            // or a view under it while it is not laid out yet takes it otherwise. A table takes the
            // clicks of its rows' views.
            if let hit = frameView(of: window)?.hitTest(at), !hit.isDescendant(of: view),
               !(hit is NSTableView && view.isDescendant(of: hit)) {
                return retry("\(argument) is covered by \(hit.accessibilityIdentifier()) \(type(of: hit))")
            }
            let clicks: [(NSEvent.EventType, Int)] = switch command[0] {
            case "click", "doubleclick": [(.leftMouseDown, 1), (.leftMouseUp, 1)]
            case "secondclick": [(.leftMouseDown, 2), (.leftMouseUp, 2)]
            default: [(.rightMouseDown, 1), (.rightMouseUp, 1)]
            }
            // The second click of a double click comes once the core answered the first (`settled`),
            // as a hand's comes a moment after it: what the first sent is drawn by then.
            // The first comes once the time in which the system counts clicks together has passed
            // since the click before it, and half of it again: a table counts a click within about
            // that time as one more of the same clicks, whatever the event says, and takes the
            // third for no double click.
            if command[0] == "doubleclick" {
                if Self.now - lastClick <= 1.5 * NSEvent.doubleClickInterval {
                    return retry("\(argument) is clicked a moment after another click")
                }
                commands.insert(["secondclick", argument], at: 1)
            }
            lastClick = Self.now
            for (type, count) in clicks {
                guard let event = NSEvent.mouseEvent(
                    with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1)
                else { fail("no event") }
                NSApp.postEvent(event, atStart: false)
            }
        case "type":
            // The caret after the text, as typing leaves it.
            if let view = find(argument) as? NSTextView {
                view.string = rest.replacingOccurrences(of: "\\n", with: "\n")
                view.setSelectedRange(NSRange(location: (view.string as NSString).length, length: 0))
                view.delegate?.textDidChange?(Notification(name: NSText.didChangeNotification, object: view))
            } else {
                guard let field = find(argument) as? NSTextField else { return retry("no text field \(argument)") }
                field.stringValue = rest
                (field.currentEditor() as? NSTextView)?.setSelectedRange(NSRange(location: (rest as NSString).length,
                                                                                 length: 0))
                field.delegate?.controlTextDidChange?(
                    Notification(name: NSControl.textDidChangeNotification, object: field))
            }
        case "scroll":
            guard let row = Int(rest) else { fail("no row") }
            if let lines = find(argument) as? DiffLines {
                lines.scroll(toRow: row)
                break
            }
            guard let table = find(argument) as? NSTableView else { return retry("no table \(argument)") }
            table.scrollRowToVisible(row)
        case "wheel":
            // A scroll of a wheel or a trackpad over the view, in points sideways and down.
            let deltas = rest.split(separator: " ").compactMap { Int32($0) }
            guard deltas.count == 2 else { fail("wheel needs a distance sideways and one down") }
            guard let view = find(argument) else { return retry("no view \(argument)") }
            guard let made = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: -deltas[1],
                                     wheel2: -deltas[0], wheel3: 0),
                let event = NSEvent(cgEvent: made)
            else { fail("no event") }
            view.scrollWheel(with: event)
        case "select":
            guard let view = find(argument) else { return retry("no view \(argument)") }
            guard let table = enclosing(view) else { fail("\(argument) is in no table") }
            if !table.isEnabled { return retry("the table of \(argument) is disabled") }
            let row = table.row(for: view)
            if row < 0 { fail("\(argument) is in no row") }
            table.selectRowIndexes([row], byExtendingSelection: false)
        case "width":
            guard let window = mainWindow, let width = Double(argument) else { fail("no window, or no width") }
            // As a drag of the edge: the window's delegate gets the size asked for first.
            let asked = NSSize(width: width, height: window.frame.height)
            let size = window.delegate?.windowWillResize?(window, to: asked) ?? asked
            window.setFrame(NSRect(origin: window.frame.origin, size: size), display: true)
        case "sidebarwidth":
            guard let split = mainWindow?.contentViewController as? WindowContent, let width = Double(argument)
            else { fail("no split view, or no width") }
            if split.splitViewItems.count != 3 || split.splitViewItems[0].isCollapsed { fail("no sidebar is shown") }
            // The panes take the widths they begin with first, which would undo this one.
            if !split.placed { return retry("the panes are not placed yet") }
            split.splitView.setPosition(width, ofDividerAt: 0)
            split.splitView.layoutSubtreeIfNeeded()
        case "leave":
            if let view = find(argument) as? NSTextView {
                view.delegate?.textDidEndEditing?(Notification(name: NSText.didEndEditingNotification, object: view))
                break
            }
            guard let field = find(argument) as? NSTextField else { return retry("no text field \(argument)") }
            field.delegate?.controlTextDidEndEditing?(Notification(name: NSControl.textDidEndEditingNotification,
                                                                   object: field))
        case "toolbar":
            guard let item = NSApp.keyWindow?.toolbar?.items.first(where: { $0.itemIdentifier.rawValue == argument }),
                  let action = item.action
            else { return retry("the key window's toolbar has no item \(argument)") }
            NSApp.sendAction(action, to: item.target, from: item)
        default:
            return nil
        }
        return .done
    }

    /// The diff's text: the clicks and drags in its gutter and its text, its selection, its find
    /// bar and the marks of its check column.
    private func diffCommand(_ command: [String], _ argument: String, _ rest: String) -> Outcome? {
        switch command[0] {
        case "gutter", "rightgutter", "drag", "text", "righttext", "textdrag", "textword":
            let rows = rest.split(separator: " ").compactMap(UIScript.sideOf)
            guard let lines = find(argument) as? DiffLines, let window = lines.window, let first = rows.first else {
                return retry("no diff \(argument)")
            }
            if window.attachedSheet != nil { return retry("\(argument) is under a sheet") }
            let inText = command[0].hasPrefix("text") || command[0] == "righttext"
            // The rows between on the side the drag starts on, and the last on the side it ends on.
            var over = [first]
            if command[0].hasSuffix("drag") {
                guard rows.count == 2 else { fail("drag needs two rows") }
                let step = rows[1].row >= first.row ? 1 : -1
                over += stride(from: first.row, to: rows[1].row, by: step).dropFirst().map { ($0, first.side, 0) }
                    + [rows[1]]
            }
            guard let points = points(over, of: lines, inText: inText) else {
                return retry("\(argument) does not show the row \(rest)")
            }
            switch command[0] {
            case "gutter", "text": post([.leftMouseDown, .leftMouseUp], at: points, in: window)
            case "rightgutter", "righttext": post([.rightMouseDown, .rightMouseUp], at: points, in: window)
            case "textword":
                post([.leftMouseDown, .leftMouseUp], at: points, in: window)
                post([.leftMouseDown, .leftMouseUp], at: points, in: window, clicks: 2)
            default:
                post([.leftMouseDown] + points.dropFirst().map { _ in .leftMouseDragged } + [.leftMouseUp],
                     at: points, in: window)
            }
        case "textline":
            // The line of a text view whose number, from 1, starts `rest`, is the words after it; a
            // line broken within a paragraph or a cell is a line.
            let parts = rest.split(separator: " ", maxSplits: 1).map(String.init)
            guard let number = parts.first.flatMap({ Int($0) }) else { fail("textline needs a line's number") }
            guard let view = find(argument) as? NSTextView else { return retry("no text \(argument)") }
            let shownLines = view.string.components(separatedBy: CharacterSet(charactersIn: "\n\u{2028}"))
            let wanted = parts.count > 1 ? parts[1] : ""
            let line = number >= 1 && number <= shownLines.count ? shownLines[number - 1] : nil
            if line != wanted {
                return retry("line \(number) of \(argument) is \"\(line ?? "none")\", not \"\(wanted)\"")
            }
        case "textfind", "textafter", "typeat":
            // The first place of a text in a text view, selected or with the caret after it; or a
            // text typed at the caret, as the keyboard types it.
            guard let text = find(argument) as? NSTextView else { return retry("no text \(argument)") }
            let wanted = rest.replacingOccurrences(of: "\\n", with: "\n")
            if command[0] == "typeat" {
                text.window?.makeFirstResponder(text)
                text.insertText(wanted, replacementRange: text.selectedRange())
                break
            }
            // In the text, else in a cell of a table drawn in it.
            guard let (view, found) = ([text] + UIScript.cells(of: text)).lazy.compactMap({ view in
                let found = (view.string as NSString).range(of: wanted)
                return found.location == NSNotFound ? nil : (view, found)
            }).first else { return retry("\(argument) shows no \"\(wanted)\"") }
            view.window?.makeFirstResponder(view)
            view.setSelectedRange(command[0] == "textfind" ? found : NSRange(location: NSMaxRange(found), length: 0))
        case "richstyle":
            // The styles of the first place of a text in the rich text editor: of each character,
            // bold, italic, strike, code, link or plain, none of them; of its paragraph, its block.
            let parts = rest.split(separator: " ", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { fail("richstyle needs styles and a text") }
            guard let text = find(argument) as? NSTextView else { return retry("no text \(argument)") }
            let wanted = parts[1].replacingOccurrences(of: "\\n", with: "\n")
            // In the text, else in a cell of a table drawn in it, which is `intable`.
            guard let (view, found) = ([text] + UIScript.cells(of: text)).lazy.compactMap({ view in
                let found = (view.string as NSString).range(of: wanted)
                return found.location == NSNotFound ? nil : (view, found)
            }).first, let storage = view.textStorage else { return retry("\(argument) shows no \"\(parts[1])\"") }
            var has = UIScript.richStyles(storage, found)
            if view is TableCellView { has.insert("intable") }
            let missing = parts[0].split(separator: ",").map(String.init).filter { !has.contains($0) }
            if !missing.isEmpty {
                let shown = has.sorted().joined(separator: ",")
                return retry("\"\(parts[1])\" is \(shown), not \(missing.joined(separator: ","))")
            }
        case "linedrag":
            // A drag over a text view from the start of one line to the end of another, from 1.
            let numbers = rest.split(separator: " ").compactMap { Int($0) }
            guard numbers.count == 2 else { fail("linedrag needs two lines") }
            guard let view = find(argument) as? NSTextView, let window = view.window else {
                return retry("no text \(argument)")
            }
            guard let from = linePoint(view, numbers[0], end: false), let to = linePoint(view, numbers[1], end: true)
            else { return retry("\(argument) does not show the lines \(rest)") }
            post([.leftMouseDown, .leftMouseDragged, .leftMouseUp], at: [from, to], in: window)
        case "textselected", "textunselected":
            guard let lines = find(argument) as? DiffLines, let (row, side, _) = UIScript.sideOf(Substring(rest)) else {
                return retry("no diff \(argument)")
            }
            let selected = lines.textSelected(row: row, side: side)
            if selected != (command[0] == "textselected") {
                return retry("the text of row \(rest) is \(selected ? "" : "not ")selected")
            }
        case "textselection":
            let words = rest.isEmpty ? argument : argument + " " + rest
            let wanted = words.replacingOccurrences(of: "\\n", with: "\n")
            guard let lines = find("diff.lines") as? DiffLines else { return retry("no diff is shown") }
            let shown = lines.selectedText
            if shown != wanted { return retry("the diff shows \"\(shown.prefix(80))\" selected") }
        case "findbar":
            guard let lines = find(argument) as? DiffLines else { return retry("no diff \(argument)") }
            let wanted: [DiffSide] = switch rest {
            case "old": [.old]
            case "new": [.new]
            case "none": []
            default: fail("the side is old, new or none, not \(rest)")
            }
            if lines.findBars != wanted { return retry("the find bars shown are of \(lines.findBars)") }
            let diff = lines.convert(lines.bounds, to: nil)
            for (side, bar, text) in lines.findBarFrames
                where !diff.insetBy(dx: -0.5, dy: -0.5).contains(bar) || bar.minY < text.maxY - 0.5 {
                return retry("the find bar of \(side) is at \(bar), the diff at \(diff), its text at \(text)")
            }
            let tops = lines.textTops
            if let first = tops.first, tops.contains(where: { abs($0 - first) >= 0.5 }) {
                return retry("the sides' texts start at \(tops)")
            }
        case "findtype":
            // The field editor of the bar's search field, which a find bar holds.
            let words = rest.isEmpty ? argument : argument + " " + rest
            guard let window = mainWindow, let editor = window.firstResponder as? NSTextView, editor.isFieldEditor,
                  let field = editor.delegate as? NSView,
                  sequence(first: field, next: \.superview).contains(where: { view in
                      (view.superview as? NSScrollView)?.findBarView === view
                  })
            else { return retry("no find bar has the focus") }
            editor.selectAll(nil)
            editor.insertText(words, replacementRange: editor.selectedRange())
        case "mark":
            let parts = rest.split(separator: " ").map(String.init)
            guard parts.count == 2, let (row, side, _) = UIScript.sideOf(Substring(parts[0])) else {
                fail("mark needs a row and a state")
            }
            guard let lines = find(argument) as? DiffLines, row < lines.rowCount else {
                return retry("\(argument) shows no row \(row)")
            }
            let name = lines.markState(row: row, side: side)
            if name != parts[1] { return retry("row \(row) of \(argument) is \(name), not \(parts[1])") }
        case "markhelp":
            let parts = rest.split(separator: " ", maxSplits: 1).map(String.init)
            guard parts.count == 2, let (row, side, _) = UIScript.sideOf(Substring(parts[0])) else {
                fail("markhelp needs a row and a text")
            }
            guard let lines = find(argument) as? DiffLines, row < lines.rowCount else {
                return retry("\(argument) shows no row \(row)")
            }
            let help = lines.markHelp(row: row, side: side) ?? ""
            if !help.contains(parts[1]) { return retry("row \(row) of \(argument) has the help \"\(help)\"") }
        case "textcolor":
            let parts = rest.split(separator: " ").map(String.init)
            guard parts.count == 2, let (row, side, column) = UIScript.sideOf(Substring(parts[0])) else {
                fail("textcolor needs a row with its character and a colour")
            }
            let wanted: NSColor? = if parts[1] == "text" {
                .labelColor
            } else if let scope = UIScript.scopes.firstIndex(of: parts[1]) {
                DiffSyntax.color(gd_SyntaxScope(rawValue: UInt32(scope)))
            } else if parts[1].hasPrefix("#"), parts[1].count == 7 {
                nil
            } else {
                fail("the colour is #rrggbb, text or one of \(UIScript.scopes.joined(separator: " ")), not \(parts[1])")
            }
            guard let lines = find(argument) as? DiffLines, row < lines.rowCount,
                  let (color, appearance) = lines.textColor(row: row, side: side, column: column)
            else { return retry("\(argument) shows no character \(parts[0])") }
            let drawn = UIScript.hex(color, in: appearance)
            let meant = wanted.map { UIScript.hex($0, in: appearance) } ?? parts[1].lowercased()
            if drawn != meant { return retry("\(parts[0]) of \(argument) is drawn in \(drawn), not \(meant)") }
        case "textmark":
            let parts = rest.split(separator: " ").map(String.init)
            guard parts.count == 2, let (row, side, column) = UIScript.sideOf(Substring(parts[0])) else {
                fail("textmark needs a row with its character and a mark")
            }
            guard ["removed", "linebreak", "added", "none"].contains(parts[1]) else {
                fail("the mark is removed, linebreak, added or none, not \(parts[1])")
            }
            guard let lines = find(argument) as? DiffLines, row < lines.rowCount,
                  let mark = lines.textMark(row: row, side: side, column: column)
            else { return retry("\(argument) shows no character \(parts[0])") }
            if mark != parts[1] { return retry("\(parts[0]) of \(argument) is marked \(mark), not \(parts[1])") }
        default:
            return nil
        }
        return .done
    }

    /// A drag of the rows of a table, dropped or held.
    private func dragCommand(_ command: [String], _ argument: String, _ rest: String) -> Outcome? {
        switch command[0] {
        case "drop" where Int(rest) != nil, "nodrop" where Int(rest) != nil:
            // Dropped in a gap of the table the row is dragged from.
            guard let view = find(argument), let table = enclosing(view), let row = Int(rest) else {
                return retry("no view \(argument) in a table")
            }
            if row < 0 || row > table.numberOfRows || table.numberOfRows == 0 { fail("the table has no gap \(row)") }
            let board = drag(view, of: table)
            let y = row < table.numberOfRows ? table.rect(ofRow: row).minY + 2 : table.rect(ofRow: row - 1).maxY - 2
            let drag = ScriptedDrag(board, from: table, over: table, at: NSPoint(x: table.bounds.midX, y: y))
            let taken = table.dataSource?.tableView?(table, validateDrop: drag, proposedRow: row,
                                                     proposedDropOperation: .above) ?? []
            if command[0] == "nodrop" {
                if !taken.isEmpty { return retry("the table takes \(argument) above row \(row)") }
            } else {
                if taken.isEmpty { fail("\(argument) can't be dropped above row \(row)") }
                if table.dataSource?.tableView?(table, acceptDrop: drag, row: row, dropOperation: .above) != true {
                    fail("the table did not take \(argument) above row \(row)")
                }
            }
        case "drop", "nodrop":
            guard let view = find(argument), let onto = find(rest) else {
                return retry("no view \(argument) or \(rest)")
            }
            guard let table = enclosing(view), let target = enclosing(onto) else {
                fail("\(argument) or \(rest) is in no table")
            }
            let board = drag(view, of: table)
            let taken: NSDragOperation
            let accept: () -> Bool?
            if !(target is NSOutlineView) {
                // On a row of a table, as the history's commits are dropped on a commit and a
                // repository of the settings on a group.
                let on = target.row(for: onto)
                let drag = ScriptedDrag(board, from: table, over: target,
                                        at: NSPoint(x: target.bounds.midX, y: target.rect(ofRow: on).midY))
                taken = target.dataSource?.tableView?(target, validateDrop: drag, proposedRow: on,
                                                      proposedDropOperation: .on) ?? []
                accept = { target.dataSource?.tableView?(target, acceptDrop: drag, row: on, dropOperation: .on) }
            } else {
                guard let outline = target as? NSOutlineView else { fail("\(rest) is in no outline") }
                let drag = ScriptedDrag(board, from: table, over: outline)
                let item = outline.item(atRow: outline.row(for: onto))
                let index = NSOutlineViewDropOnItemIndex
                taken = outline.dataSource?.outlineView?(outline, validateDrop: drag, proposedItem: item,
                                                         proposedChildIndex: index) ?? []
                accept = { outline.dataSource?.outlineView?(outline, acceptDrop: drag, item: item, childIndex: index) }
            }
            if command[0] == "nodrop" {
                if !taken.isEmpty { return retry("\(rest) takes the drop") }
            } else {
                if taken.isEmpty { fail("\(rest) refuses the drop") }
                if accept() != true { fail("\(rest) did not take the drop") }
            }
        case "dragover" where Int(rest) == nil:
            // Held on the row of another table that holds the view <rest>, which highlights it.
            guard let view = find(argument), let table = enclosing(view), let onto = find(rest),
                  let target = enclosing(onto) else {
                return retry("no view \(argument) or \(rest) in a table")
            }
            let board = drag(view, of: table)
            let at = NSPoint(x: target.bounds.midX, y: target.rect(ofRow: target.row(for: onto)).midY)
            let drag = ScriptedDrag(board, from: table, over: target, at: at)
            if target.draggingEntered(drag).isEmpty || target.draggingUpdated(drag).isEmpty {
                target.draggingExited(drag)
                fail("\(argument) can't be dropped on \(rest)")
            }
            held = { target.draggingExited(drag) }
        case "dragover":
            guard let view = find(argument), let table = enclosing(view), let row = Int(rest) else {
                return retry("no view \(argument) in a table, or no row")
            }
            if row < 0 || row > table.numberOfRows || table.numberOfRows == 0 { fail("the table has no gap \(row)") }
            let board = drag(view, of: table)
            // Just inside the edge of the row under the gap, or of the last row: the table takes a
            // point so near a gap for a drop between two rows.
            let y = row < table.numberOfRows ? table.rect(ofRow: row).minY + 2 : table.rect(ofRow: row - 1).maxY - 2
            let drag = ScriptedDrag(board, from: table, over: table, at: NSPoint(x: table.bounds.midX, y: y))
            if table.draggingEntered(drag).isEmpty || table.draggingUpdated(drag).isEmpty {
                table.draggingExited(drag)
                fail("\(argument) can't be dropped above row \(row)")
            }
            held = { table.draggingExited(drag) }
        case "carddrop", "nocarddrop", "cardover":
            // A card dragged over a column at a gap, through the column's methods of a drag
            // destination as a drag of a hand goes.
            let words = rest.split(separator: " ").map(String.init)
            guard words.count == 2, let gap = Int(words[1]) else { fail("\(command[0]) needs a column and a gap") }
            guard let card = find(argument) as? BoardCardView, let column = find(words[0]) as? BoardColumnView,
                  let carried = card.dragged else {
                return retry("no card \(argument) or column \(words[0])")
            }
            let board = NSPasteboard(name: .init("org.gitdesk.uiscript.drag"))
            board.clearContents()
            board.writeObjects([carried])
            let drag = ScriptedDrag(board, from: card, over: column, at: column.point(ofGap: gap))
            let taken = !column.draggingEntered(drag).isEmpty && !column.draggingUpdated(drag).isEmpty
            switch command[0] {
            case "nocarddrop":
                column.draggingExited(drag)
                if taken { return retry("\(words[0]) takes \(argument) at the gap \(gap)") }
            case "cardover":
                if !taken {
                    column.draggingExited(drag)
                    fail("\(words[0]) refuses \(argument) at the gap \(gap)")
                }
                held = { column.draggingExited(drag) }
            default:
                if !taken {
                    column.draggingExited(drag)
                    fail("\(words[0]) refuses \(argument) at the gap \(gap)")
                }
                if !column.performDragOperation(drag) { fail("\(words[0]) did not take \(argument)") }
            }
        case "dragend":
            guard let held else { fail("no drag is held") }
            held()
            self.held = nil
        default:
            return nil
        }
        return .done
    }

    /// The app and what is outside its views: the clipboard, the app made active, its appearance,
    /// the program chooser, the save panel, the open panel and the browser answered, a shell command,
    /// a snapshot, the calls that run, and a quit.
    private func appCommand(_ command: [String], _ argument: String, _ rest: String) -> Outcome? {
        switch command[0] {
        case "pasteboard":
            let words = rest.isEmpty ? argument : argument + " " + rest
            let wanted = words.replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\\t", with: "\t")
            let copied = NSPasteboard.general.string(forType: .string) ?? ""
            if !copied.contains(wanted) { return retry("the clipboard holds \"\(copied.prefix(80))\"") }
        case "copytext":
            // Plain text put on the clipboard, as another app copies it.
            let words = (rest.isEmpty ? argument : argument + " " + rest).replacingOccurrences(of: "\\n", with: "\n")
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(words, forType: .string)
        case "activate":
            shell?.activated()
        case "handed":
            guard let url = argument.hasPrefix("/") ? URL(fileURLWithPath: argument) : URL(string: argument) else {
                fail("\(argument) is no URL")
            }
            windows?.open([url])
        case "appearance":
            switch argument {
            case "light": NSApp.appearance = NSAppearance(named: .aqua)
            case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
            default: fail("the appearance is light or dark, not \(argument)")
            }
        case "chooser":
            let application = argument == "cancel" ? nil : URL(fileURLWithPath: argument)
            if !ProgramChooser.answer(application) { return retry("the program chooser is not open") }
        case "save":
            let url = rest == "cancel" ? nil : URL(fileURLWithPath: rest)
            guard let proposed = SavePanel.answer(url) else { return retry("no save panel is open") }
            if proposed != argument { fail("the save panel proposed \(proposed)") }
        case "openfile":
            let url = rest == "cancel" ? nil : URL(fileURLWithPath: rest)
            guard let title = FilePicker.answer(url) else { return retry("no open panel is open") }
            let named = title.replacingOccurrences(of: " ", with: "-")
            if named != argument { fail("the open panel is titled \(title)") }
        case "browser", "browserrefuses":
            let said = command[0] == "browser" ? nil : rest
            guard let address = Browser.answer(refusing: said) else { return retry("no address is asked to open") }
            if address != argument { fail("the address asked to open is \(address)") }
        case "run":
            guard let status = ended(command) else { return .later }
            if status != 0 { fail("the command failed") }
        case "snapshot":
            // Two pictures in a row the same: what moves, such as a sidebar that hides, is done.
            let pictures = pictures(argument)
            let pixels = Self.pixels(pictures)
            let since = lastPictures?.since ?? Self.now
            if lastPictures?.pixels != pixels, Self.now - since < 2 {
                lastPictures = (pixels, since)
                after(0.02) { self.step() }
                return .later
            }
            lastPictures = nil
            // Something is taken, a window or what is over none, as a menu of the menu bar is with
            // no window open, or the snapshot fails, as each write that fails does.
            if pictures.isEmpty { fail("no picture to write as \(argument).png") }
            for (file, png) in pictures {
                do { try png.write(to: URL(fileURLWithPath: file)) } catch { fail("\(file) not written: \(error)") }
            }
        case "holds":
            guard let status = ended(command) else { return .later }
            if status != 0 { return retry("the command fails") }
        case "idle":
            if working { return retry("the core runs a call") }
        case "quit":
            windows?.quit()
        default:
            return nil
        }
        return .done
    }

    // A driven session (Drive.swift): each command that comes is its action, `driveact`, and the
    // picture after it, `driveshot`, which answers it.

    /// Where a driven session has no command left: it takes the next that came, else looks again
    /// in a moment, and ends once it waited `driveIdle` seconds for one. The main window is placed
    /// first, and the folder says the session takes commands.
    private func driveWaits() {
        guard let drive, !driveEnds else { return }
        if !placed {
            guard let window = mainWindow, window.isVisible else { return after(0.05) { self.step() } }
            placed = true
            // At the top left of the picture, under the menu bar, with room around it for what
            // opens over its edges.
            let picture = DrivePicture.frame
            let size = NSSize(width: min(1200, picture.width - 40),
                              height: min(780, picture.height - DrivePicture.barHeight - 24))
            let top = DrivePicture.screenPoint(CGPoint(x: 20, y: DrivePicture.barHeight + 12))
            window.setFrame(NSRect(x: top.x, y: top.y - size.height, width: size.width, height: size.height),
                            display: true)
            window.makeKeyAndOrderFront(nil)
            drive.open()
        }
        if let (number, line) = drive.next() {
            switch DriveAction.parse(line) {
            case .failure(let refusal):
                drive.answer(number, "error " + refusal.why)
            case .success(let action):
                driving[number] = action
                commands = [["driveact", String(number)], ["driveshot", String(number)]]
            }
            return after(0) { self.step() }
        }
        if Self.now - drive.lastCommand > Self.driveIdle {
            driveEnds = true
            let why = "drive: no command came for \(Int(Self.driveIdle)) s; the session ends\n"
            FileHandle.standardError.write(why.data(using: .utf8)!)
            windows?.quit()
            return
        }
        after(0.05) { self.step() }
    }

    /// When the driven session asked for the app to be made active, while its action waits for it.
    private var activating: Double?
    /// When the first click of a driven double click came, while its second waits.
    private var firstClick: Double?
    /// The picture of the last try of `driveshot`, and when its first try was.
    private var lastDrivePicture: (png: Data, since: Double)?

    private func driveCommand(_ command: [String], _ argument: String) -> Outcome? {
        switch command[0] {
        case "driveact":
            guard let number = Int(argument), let action = driving[number] else { fail("no command \(argument)") }
            // Behind another app, as after Open in Editor, the app is made active first, as a
            // person's click or key makes it, and the action waits for it a moment.
            if action.acts, !Activation.active {
                if activating == nil {
                    activating = Self.now
                    // The window clicked comes in front of the app's others, as at a person's
                    // click; a key goes to the window that was the key one.
                    Activation.request(action.point.flatMap(DrivePicture.window(at:)) ?? NSApp.keyWindow
                        ?? NSApp.mainWindow ?? mainWindow)
                }
                if let since = activating, Self.now - since < 2 {
                    after(0.05) { self.step() }
                    return .later
                }
            }
            activating = nil
            switch action {
            case .shot, .end:
                break
            case .click(let at):
                if !barClick(at) { Mouse.click(at) }
            case .rightClick(let at):
                Mouse.rightClick(at)
            case .doubleClick(let at):
                // The second click comes a moment after the first, as a hand's: one at once would
                // act on the view the first click replaced, which the core refuses as stale.
                guard let first = firstClick else {
                    Mouse.click(at)
                    firstClick = Self.now
                    after(Mouse.secondClickAfter) { self.step() }
                    return .later
                }
                if Self.now - first < Mouse.secondClickAfter {
                    after(0.01) { self.step() }
                    return .later
                }
                firstClick = nil
                Mouse.secondClick(at)
            case .drag(let from, let to):
                Mouse.drag(from, to)
            case .scroll(let at, let down):
                Mouse.scroll(at, down)
            case .type(let text):
                for character in text {
                    if let (code, shift) = Keyboard.typing(character) {
                        let own = character == "\n" || character == "\t"
                        Keyboard.post(code, flags: shift ? .maskShift : [], text: own ? nil : String(character))
                    } else {
                        Keyboard.post(0, flags: [], text: String(character))
                    }
                }
            case .key(let code, let flags):
                Keyboard.post(code, flags: flags)
            }
        case "driveshot":
            guard let number = Int(argument), let drive else { fail("no command \(argument)") }
            if barOpening {
                after(0.05) { self.step() }
                return .later
            }
            // Two pictures in a row the same: what moves, such as a menu that opens, is done.
            guard let png = DrivePicture.picture(open: menuBarMenu) else {
                drive.answer(number, "error the app has no picture of the screen")
                driving[number] = nil
                return .done
            }
            let since = lastDrivePicture?.since ?? Self.now
            if lastDrivePicture?.png != png, Self.now - since < 2 {
                lastDrivePicture = (png, since)
                after(0.05) { self.step() }
                return .later
            }
            lastDrivePicture = nil
            let file = drive.shot(number)
            do { try png.write(to: URL(fileURLWithPath: file)) } catch {
                drive.answer(number, "error \(file) not written: \(error.localizedDescription)")
                driving[number] = nil
                return .done
            }
            drive.answer(number, "ok " + file)
            if case .end = driving[number] {
                driveEnds = true
                windows?.quit()
            }
            driving[number] = nil
        default:
            return nil
        }
        return .done
    }

    /// A click on the menu bar of the picture: the menu of the title under it opens below it, as
    /// the menu bar opens it, or closes where it is the one open, and a menu open elsewhere closes.
    /// True where the click is on the bar.
    private func barClick(_ at: CGPoint) -> Bool {
        guard at.y < DrivePicture.barHeight else { return false }
        let wasOpen = menuBarMenu
        menu()?.cancelTracking()
        guard let title = DrivePicture.titles().first(where: { $0.frame.contains(at) }),
              wasOpen?.title != title.menu.title, let copy = title.menu.copy() as? NSMenu
        else { return true }
        barOpening = true
        barOpen(copy, at: DrivePicture.screenPoint(CGPoint(x: title.frame.minX, y: DrivePicture.barHeight)),
                since: Self.now)
        return true
    }

    /// Pops up the menu `copy` of the menu bar at `point` once no menu is open: the one open before
    /// ends its tracking first, as a menu asked to pop up while another tracks never opens. It
    /// waits for that 2 seconds at most.
    private func barOpen(_ copy: NSMenu, at point: NSPoint, since: Double) {
        if menu() != nil, Self.now - since < 2 {
            return after(0.05) { self.barOpen(copy, at: point, since: since) }
        }
        menuBarMenu = copy
        RunLoop.performOnMain {
            self.barOpening = false
            copy.popUp(positioning: nil, at: point, in: nil)
            if self.menuBarMenu === copy { self.menuBarMenu = nil }
        }
    }
}

/// A drag of `drop` and `dragover`: what it carries, where it comes from and where it is, over the
/// middle of the view it is dropped on or at a point of it.
@MainActor
private final class ScriptedDrag: NSObject, NSDraggingInfo {
    let draggingPasteboard: NSPasteboard
    let draggingSource: Any?
    let draggingDestinationWindow: NSWindow?
    let draggingLocation: NSPoint
    let draggingSourceOperationMask: NSDragOperation = [.move, .copy]
    let draggedImageLocation: NSPoint
    let draggedImage: NSImage? = nil
    let draggingSequenceNumber = 0
    var draggingFormation: NSDraggingFormation = .none
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 0
    let springLoadingHighlight: NSSpringLoadingHighlight = .none

    init(_ board: NSPasteboard, from source: NSView, over view: NSView, at point: NSPoint? = nil) {
        draggingPasteboard = board
        draggingSource = source
        draggingDestinationWindow = view.window
        draggingLocation = view.convert(point ?? NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        draggedImageLocation = draggingLocation
        numberOfValidItemsForDrop = board.pasteboardItems?.count ?? 0
    }

    func slideDraggedImage(to _: NSPoint) {}

    func enumerateDraggingItems(options _: NSDraggingItemEnumerationOptions = [], for _: NSView?,
                                classes _: [AnyClass], searchOptions _: [NSPasteboard.ReadingOptionKey: Any] = [:],
                                using _: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}

    func resetSpringLoading() {}
}
