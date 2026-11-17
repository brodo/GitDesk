# The smoke test is a build step apart from the tests

`shells/macos/smoke.sh` drives the macOS app through its sessions with the UI script. It was run
by hand after `zig build shell`.

- **`zig build smoke`** builds the core and the shell, then runs the script. It exists where the
  target is macOS, as `shell` and `run` do, and always runs: it has side effects.
- **It is not a part of `zig build test`.** The app draws on the screen, and a sheet that follows
  another never shows while the display sleeps or the screen is locked; each run leaves a folder
  `gitdesk-smoke-trash-*` in the user's Trash. The step's description says both.

## Considered options

- **A part of `zig build test`.** Every run of the tests would need an awake display, and would
  fill the Trash.
- **Keep the script alone.** The shell could be stale when it runs.

## Consequences

- `build.zig` has the step `smoke`. Run it with the display awake, for example
  `caffeinate -d -i -u zig build smoke`.
