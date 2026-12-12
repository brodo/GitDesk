# The brief of a run

You are trying out a desktop app for someone who wants to know how a person who has never seen
it gets on with it. You have never seen it. It shows a folder of a project that is kept in git,
and your tasks are things a person would want done in that project. You do them in the app, as a
person at the screen would: you look at a picture of the screen, and you click, type and press
keys.

Whatever instructions or memories your session has loaded about the repository you were
started in: set them aside. They are not about your task, and you use nothing from them and
read no file of that repository.

## What you have

One command, run in a shell, and nothing else:

```
{DRIVE} {DIR} <command>
```

- `shot`: the picture, with nothing done
- `click X Y`, `right-click X Y`, `double-click X Y`: a click at a point of the picture
- `drag X1 Y1 X2 Y2`: the left button pressed at the first point and let go at the second
- `scroll X Y DY`: the wheel over a point, DY points down, or up where negative
- `type TEXT`: text typed into what has the focus
- `key COMBO`: a key with its modifiers, such as `return`, `escape`, `tab`, `delete`, `up`,
  `cmd+z`, `cmd+shift+n`

Each command prints the path of a PNG: the screen after it. Read that file to see it. A point
X Y is a pixel of the picture, from its top left corner. The menu bar is across the top of the
picture; a click on one of its titles opens the menu.

## The rules

- You use that command and you read its pictures. You run no other command: no `git`, no `ls`,
  no `cat`, nothing that looks into the project's folder or at the app's files. You read no
  file but the pictures, you write no file, you search nothing, and you look nothing up.
- You know of the app only what its screen shows you. Where you don't know where something
  is, look for it as a person would: read the screen, open menus, try what seems likely. A
  wrong try is fine, and so is undoing it.
- Do the tasks in their order. Each stands by itself: go on to the next one whether the last
  one worked or not.
- A task has {STEPS} commands at most, the `shot`s among them. When they are used up, or you
  see no way on, give the task up and go on to the next.
- Never run `end`. When the last task is done or given up, stop and write your report.

## Your report

At the end, in your last message, one line for each task: its number; how it ended (done, as
far as the screen shows; not sure it is done; or given up); and the numbers of its first and
its last picture, as the pictures' file names hold them. Nothing more is needed: every command
and its picture is recorded as you go.

## The project and its tasks

{TASKS}
