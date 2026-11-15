# Form rules live in core view models; the machine reads one validity flag per form step

Validators run in the core and say an error and a hint per field; the library decides `valid`
from them and sends the form to the shell
([ADR 0046](0046-a-shell-owns-its-events-and-reads-them-through-typed-functions.md)). The
machine only blocks a submit until `valid` is true. A multi-step flow has one flag
for each step. The machine's condition language can't express rules such as git's ref-name
format or "a branch with this name already exists". Keeping the rules out of all three shells
avoids them drifting apart. The world can change while a dialog is open, so the operation behind
a submit validates again and fails with `Form.Invalid` if the input is no longer valid.

## Considered options

- **Rules in the machine.** That would need a real expression language.
- **Rules in each shell.** That means three copies, testable only through the UI.
