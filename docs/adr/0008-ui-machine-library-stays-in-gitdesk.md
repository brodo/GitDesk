# The UI machine library stays inside GitDesk until a second project uses it

The runtime, the format, the checker and the test harness are meant for reuse in other projects.
For now they are a separate module in this repository: they contain no git-specific names, and the
format keeps the name `gitdesk-ui-machine/1`. Extracting the library before a second project
exists would mean designing a public API around a single user.
