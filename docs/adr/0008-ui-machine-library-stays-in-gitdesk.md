# The UI machine library stays inside GitDesk until a second project uses it

The runtime, the format, the checker and the test harness are meant for reuse in other projects.
For now they are a separate module in this repository. They contain no git-specific names, and the
format is named `ui-machine/1`, so a second project can use them as they are. Extracting the
library before a second project exists would mean designing a public API around a single user.
