# A call of no window goes on in the window it found

## What a person sees

**What happens now.** Nothing yet: this is what `gitdesk` of
[ADR 0294](../0294-a-command-line-tool-opens-a-repository-in-gitdesk.md) needs, and the library
GitDesk is built on can't do all of it.

- `gitdesk` in a repository of the list opens its window, or brings it forward. That works.
- `gitdesk history`, `gitdesk commit <revision>` and `gitdesk clone <url>` can't: GitDesk can
  open the window, or bring it forward, and stops there. The History, the commit selected and
  the Clone dialog with the URL don't follow. Neither does the Add Local Repository dialog for a
  folder that is not in the list.

**What GitHub Desktop and Tower do.** Both show the view the command names in the window: Tower
the History, with the commit selected, of the repository's window, open or not; GitHub Desktop
the Add Repository and Clone dialogs, filled in, in its one window. Neither has a library of
GitDesk's kind, so neither answers how it is built.

**What is recommended.** The library gets one target: after a call made in no window, such as
the one that finds the repository of a folder, the window the call found comes forward, or opens,
and GitDesk goes on in it to the view the command names, once the window shows one. Then each
command of ADR 0294 does what the ADR says, in a window that was open and in one that opens.

**Why.** It is the one place the library stops GitDesk short. The other ways GitDesk could take
without it each show something the person did not ask for, or hide a rule in the shell:

- the shell, once the window came forward, sends it an action the core offers for the arrival:
  the shell would decide what happens, which is the core's;
- a dialog the model opens in the window, whose OK goes to the view: one more dialog, with
  nothing to say;
- a source of the window whose task loads the History: a task never changes the view, so the
  commit would be selected in a History not shown;
- `gitdesk history` and `commit` only where the window was not open, as it starts: the same
  command would do two things.

**What it costs to undo.** The library's format, its checks and its simulation get the target,
and every app may use it; taking it out later breaks the machines that do. GitDesk's saved state,
its settings and its C header don't change for it.

## The library

- **`.openWith(.Kind, target)`**, the `then` of an operation, its own or an action's, and of a
  case of a route it reaches: the window of `Kind` with the params the app core's `reopens(op,
  call)` reads from the call comes to the front, or opens at its kind's `start`; the machine goes
  on at `target` there, with the call's context over the window's params: at once where the
  window was open and its slot is free, else once its start shows a view. Where the start ends
  at an error, or the window closes first, the target is not followed. A window whose slot a
  call holds comes forward and follows no target, as `.openAt` does.
- It is the one target that goes from no window into a window with what a call found, as
  `.reopenWith` gives the window of a call what it found. `.openAt(.Kind, target)` with params
  of the context and a `start` that takes no slot stays as it is.
- **The checks** take it where `.reopenWith` is taken, and from no window; the target is checked
  as `.openAt`'s is, in the kind. **The simulation** explores it as `.openEach` and `.openAt`
  together: the window opened or brought forward, then the target.
- **The log** holds the params with the message that ended the call, as it holds those of a
  `.reopenWith`, so a replay asks no `reopens`.

## GitDesk

- `app.openRequest` and `app.openFolder` go to `Op.OpenFromOutside`, in no window: `Git.Locate`
  finds the working tree, the branch or the commit; its `then` is
  `.openWith(.Repository, .to(.@"Arrive.Route"))`, and `reopens` gives the repository found, or
  none for a folder that is not in the list.
- `Arrive.Route`, in the window: History (`Op.ShowBranch` for a branch named), the commit selected
  (`commit.select`, loading pages of the history), `AddLocalRepositoryDialog` started at the
  folder, or the view shown. The Add and Clone dialogs take the folder and the URL from what the
  window's model holds of the arrival, as their forms open (`onOpen`).
- `clone <url>` locates nothing, and still goes through `Op.OpenFromOutside`, done at its first
  step: `.openAt(.Repository, .to(.CloneRepositoryDialog))` is refused by the checks, as the
  start of a `Repository` window takes its slot, and `reopens` gives the window of none.

## Consequences

- To undo: the library's format, checks and simulation lose `.openWith`, and every machine that
  uses it, GitDesk's among them, stops compiling; GitDesk's `gitdesk history`, `commit`, `clone`
  and the Add dialog of a folder not in the list then only open or bring forward the window.
- uim's suite gets tests of the target: opened and brought forward, a start that fails, a window
  that closes first, a slot taken.

## Considered options

- **The shell sends the arrival's action the core offers.** Refused: what the window shows after
  the command would be decided by the shell.
- **A dialog the model opens, whose OK goes on.** Refused: a dialog that says nothing.
- **A source and a task of the window.** Refused: a task never changes the view.
- **`.openAt` that waits for a start that takes the slot.** Refused alone: its params are of the
  context, which holds the folder the person typed, not the repository git found for it.
- **The commands of the view only where the window opens.** Refused: one command, two outcomes.
