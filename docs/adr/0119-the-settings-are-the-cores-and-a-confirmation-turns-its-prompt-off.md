# The settings are the core's, and a confirmation turns its prompt off

The app's settings, which confirmations are shown (Settings › Prompts) and what a branch switch
does with the changes, are what the machine's conditions read: the `Prompt.*` routes and
`Checkout.Route`. They reached the core with a `notify` of the shell and were in no request, so
`state.json` didn't hold them, and a confirmation couldn't offer "Do not show this message
again": the next `notify` would have undone it
([ADR 0075](0075-a-dialog-carries-its-words-in-a-model-of-its-kind.md)).

- **The settings live in the core's saved state.** `SavedState.settings`, a `StateSettings`,
  comes with `State.Read` at the start, as the aliases and how a diff is shown do, and the app
  core keeps it (`App.settings`); the live state's `settings` is that. A shell holds none and
  sends none: the machine has no `settings` notification. What the shell passes in
  `gd_settings` stays what is the platform's or the process's
  ([ADR 0056](0056-a-core-has-no-environment-and-its-settings-name-what-it-uses.md)).
- **A first start has the defaults,** which `StateSettings` declares: every prompt shown, and a
  branch switch with changes asks. A `state.json` written before the settings were kept reads
  with the defaults, and one that lacks a setting has that one's default; a setting it holds
  that GitDesk doesn't know is skipped.
- **The Settings window reads and changes them as a form.** `AppSettingsView`'s form,
  `AppSettingsFields`, holds the identity of git's global config, a box per prompt and the
  branch switch's behavior, and opens with what the core keeps. A change applies at once,
  with no Save: a box, a popup or the radio group on its change, a text field when its editing
  ends, each through `settings.apply`; the identity is written by `Op.SaveIdentity`, the other
  settings whole by `Op.SaveAppSettings` with `State.Settings`, and the core takes them as that
  step brought them
  ([ADR 0217](0217-each-repository-opens-in-a-window-of-its-own.md)). A prompt's label is `Prompt.text`, a
  behavior's `BranchSwitchBehavior.text`.
- **A confirmation that a setting turns off carries the box in its model.** `ConfirmModel`
  has `dontShowAgain`: the prompt it turns off, its words ("Do not show this message again")
  and whether it is ticked; null for a confirmation without a setting. The core keeps whether
  it is ticked (`App.dont_show_again`), and a confirmation opens with it clear. The machine has
  the box's action, `prompt.dontShowAgain.toggle` (`Op.ToggleDontShowAgain`, which needs no
  IO), in the eight confirmations that have a setting.
- **Confirming with the box ticked turns the prompt off first.** The operation the
  confirmation submits finds, when its call starts, the confirmation it was made from on top
  of the call's stack, and the box ticked; its first step is then `State.PromptOff` of that
  prompt, before its commands. The core takes it off as that step ends, whatever repository is
  shown then. The next time, the `Prompt.*` route runs the operation straight away, and the
  Settings window turns the prompt on again.

## Considered options

- **The settings in the shell, with a submit that carries the box.** Three shells would each
  keep and save the same settings, and the core would learn of a change only from a `notify`
  that crosses the C ABI on every change.
- **A `notify` of the settings beside the saved state.** Two owners of one value: which one
  wins after a box turned a prompt off is a rule nobody can see.
- **The box's state carried by the submit,** a payload as `DeleteBranchChoice` carries its box.
  `dialog.submit` carries nothing in every view, so the eight confirmations would need a
  submit of their own, and a shell that sends `dialog.submit` would never turn a prompt off.
- **The request of each operation says the prompt to turn off.** Eight requests of shared
  types (`Commit`, `Branch`, `Worktree`, …) would grow a field that only one way to them sets;
  the confirmation on top of the call's stack says it for all of them.
- **The setting saved as the box is ticked.** Ticking and cancelling would turn the prompt off
  for an operation that never ran.

## Consequences

- `src/types.zig` has `Prompt`, defaults in `StatePrompts` and `StateSettings`,
  `AppSettingsFields`, `AppSettingsRequest`, `PromptOff`, `DontShowAgain` and
  `SavedState.settings`; `Settings` and `Prompts`, the types of the notification, are gone.
- `src/machine.zig` has the effects `State.Settings` and `State.PromptOff`, listed first by
  each operation a confirmation with a setting submits; `src/exec/store.zig` saves both.
- The header has no `gd_notify_settings`; `gd_ConfirmModel` has `dontShowAgain`, and
  `gd_send_prompt_dontShowAgain_toggle` ticks the box.
- The simulation's fake keeps the settings in its saved state and varies them by the seed;
  nothing changes them from outside.
- `discardingChangesPermanently` has a box in the settings and no confirmation yet, and
  `AmendRequiresForcePushDialog` has no setting, so no box.
