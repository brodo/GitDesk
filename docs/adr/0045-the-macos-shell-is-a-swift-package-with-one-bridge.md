# The macOS shell is a Swift package with one bridge

The macOS shell is the Swift package `shells/macos`: an AppKit app without SwiftUI and without
a storyboard, on the core as `zig build` writes it.

- **It links the static library and reads the generated header.** The system-library target
  `CGitDesk` is a module map that names `zig-out/include/gitdesk.h`; the app is linked with
  `zig-out/lib/libgitdesk.a` by its path. Neither is checked in or copied. `zig build shell`
  builds the core, then the package, and wraps the executable as
  `shells/macos/.build/GitDesk.app`; `zig build run` runs it.
- **One file talks to the core.** `Bridge.swift` owns the `gd_core` and is the only caller of
  the `gd_` functions. Its two callbacks run on the core thread. Each copies its event or effect
  into Swift values (`Values.swift`) before it returns, since the event is valid only during
  the callback, and queues the copy for the main thread.
- **Of the `shown` events that wait, only the newest is kept.** A `shown` is a complete
  snapshot. Effects, refusals and the end of the session are never dropped, and all are
  delivered in the order they came.
- **Messages carry what was rendered.** The bridge remembers the revision and the view of the
  `shown` it delivered last and passes them with every `gd_send`, `gd_edit` and `gd_slice`. A
  refusal as stale is dropped; any other is logged.
- **`gd_slice` is called on the main thread only**, when a row of the diff that the event didn't
  carry scrolls into view. The diff list reads 200 rows at a time and forgets them with the
  next event.
- **The shell computes nothing.** A view shows the view model of the last event and enables a
  control if the event lists its action. A click sends an action; a keystroke in a field sends
  an edit of the form. What a view keeps is the last event it drew.
- **A main view stays under a dialog.** An event carries the view model of the top view. For a
  dialog the shell opens a sheet over the main view it drew last; for a main view it closes
  the sheet. A menu view opens an `NSMenu`, and closing it without a choice sends `dismiss`.
- **The folder picker is not an effect of the machine.** `AddLocalRepositoryDialog` has a path
  field; the button beside it opens an `NSOpenPanel` and sends the folder as an edit of the form.
- **Effects** it runs: the clipboard, and opening a path in Finder, the default program, the
  editor for plain text or Terminal. Any other effect is resolved at once as failed, with
  `Git.Failed` and a cause that says the shell can't do it yet.
- **The app drives itself for a check.** With `GITDESK_UI_SCRIPT` set, `UIScript.swift` clicks
  by posting mouse events to the app's own queue, types through the delegate of a field and
  writes the window as a PNG. `shells/macos/smoke.sh` runs a first session this way.

## Considered options

- **An Xcode project.** It builds an app bundle with signing and resources. It is a file no one
  reads, and nothing here needs it yet: the bundle is a folder with an `Info.plist`.
- **The dynamic library.** The app would have to find it at run time; the static one makes one
  file.
- **A copy of the header in the package.** It could be checked in and would go stale; the
  header is generated from the machine.
- **Every event to the main thread.** Simple, and a burst of progress would make the main
  thread draw views nobody sees.
- **Copying on the main thread.** Not possible: the core reuses the memory of an event as soon
  as the callback returns.
- **Text fields that own their text.** A field would send its value on submit only. Form rules
  live in the core ([ADR 0005](0005-form-rules-in-core-view-models.md)), so every keystroke is
  an edit, and the field has to tell the echo of an older keystroke from a value the core set.
- **UI tests with XCUITest or an accessibility driver.** They need an Xcode project or the
  permission to control the computer. The script inside the app needs neither, and can't drive
  what another process draws: the folder picker.

## Consequences

- The values of an event are copied by hand, one initializer per C struct, and a `const void *`
  is cast by a `switch` over the id that says what it points to. [TODO.md](../../TODO.md) lists
  each case and counts the lines.
- While a menu is open, events are still delivered, because the menu is opened from the run
  loop and not from a block of the main queue.
- AppKit doesn't end an app whose window shows a sheet, so quitting closes the sheet first.
- The core is built for the system it is built on, and the package takes that system as its
  deployment target.
