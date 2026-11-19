# The macOS shell is drawn with Liquid Glass and needs macOS 26

The macOS shell looks as an app of the system it runs on: macOS 26 and later draw controls, the
toolbar and floating chrome with Liquid Glass. The shell uses the AppKit API for it as the SDK
has it, and runs on no older system.

- **The window has a unified toolbar over a full-size content view.** Each pane begins below the
  toolbar with a header row, and its list or diff scrolls under that row. The toolbar holds
  the current branch, the remote's button and the diff settings, each a standard control, which
  takes the glass of the toolbar. The main views are reached by a sidebar, a pane of navigation
  at the window's full height
  ([ADR 0213](0213-the-main-window-has-a-sidebar-that-navigates-and-three-panes.md)).
- **Floating chrome is an `NSGlassEffectView`, content is not.** The commit form is a bar of glass
  over the bottom of the file list, which scrolls under it; the overlay of a blocking call, the
  pill of the calls that run beside the user and a notice are glass too. The lists and the diff
  have no glass and no background of their own the shell paints behind chrome.
- **Corners are concentric.** A glass view's corners follow its container: on macOS 27 and later
  they are the container's concentric radius (`NSViewCornerRadius.containerConcentric`), with a
  minimum where the view is not in a corner; on macOS 26, the minimum. Small pills are capsules.
- **The deployment target is the system the shell is built on, and at least macOS 26.** The core
  is built for the system it is built on, and so is the shell (ADR 0045). `Package.swift` refuses
  to build on a system older than macOS 26, and `build.sh` writes the same system into the app's
  `LSMinimumSystemVersion`. The API of macOS 27 is used behind `#available`, so the package
  builds with the SDK of macOS 27 or later.

## Considered options

- **A fallback for older systems,** with `NSVisualEffectView` where glass is not available. Two
  looks to keep and to test, for a system the core isn't built for anyway.
- **A fixed deployment target of macOS 26.** The static core is built for the system it is built
  on; a shell with an older target than its core links an object built for a newer system.
- **The list of a main view as a sidebar of the split view, which is glass as a whole.** The
  commit form at the bottom of the file list would be glass on glass, and the file list is
  content of the changes view: the list is the content list, without glass, beside the sidebar
  of the areas (ADR 0213).
- **Glass behind the lists and the diff,** for a uniform look. Glass is for what floats over
  content; content under glass loses the contrast it needs to be read.
- **A segmented control for the tabs.** Its segments have no accessibility identifier of their own,
  which the UI script clicks by.

## Consequences

- The UI script writes the window with `cacheDisplay`, which draws no glass: a PNG of the smoke
  test shows the shapes of the glass views but not their material, and is no proof of the look.
- An app built here runs on the system it is built on and newer, as before.
