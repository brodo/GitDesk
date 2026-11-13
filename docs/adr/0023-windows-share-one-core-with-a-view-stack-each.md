# Windows share one core; each window has its own view stack

The library supports apps with several windows; GitDesk has one. All windows of an app talk to
one core. The core keeps one model and one table of requests in
flight; each window has its own view stack, revision and blocking slot. Messages and events name
their window, and new messages open and close windows.

## Considered options

- **One core per window.** No runtime change, but a repository open in two windows is loaded and
  watched twice, and a change made in one window (settings, the repository list) reaches the
  others only through executors and `notify`.
- **One window only.** Enough for GitDesk, but the library is meant for other apps too, and many
  of those open several documents side by side.

## Consequences

- A blocking operation blocks only its window; the others go on.
- Conditions read `$.view` of the window the message is for; the model's live state is shared.
- A request remembers its window, so a result or error route opens a view in the window that made
  the request, and closing a window cancels or detaches what it started.
- Tasks and `notify` belong to no window; their outcome shows every window's top view again.
- An app with one window, such as GitDesk, gets it from `start` and never opens another, so it
  pays only for passing a window id.
