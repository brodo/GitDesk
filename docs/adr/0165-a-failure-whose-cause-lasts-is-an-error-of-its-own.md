# A failure whose cause lasts is an error of its own

An effect of git that fails ends with `Git.Failed` and what git said. Some failures have a cause
that stays until something outside GitDesk ends it: git is not there, another git holds the
lock of the index, the folder of the repository is gone, the remote can't be reached or refuses
who asks. Each reads as any git that failed: nothing says what to do about it, or that trying
again fails the same way until the cause is gone.

- **The executors name four causes,** each an error of the machine:
  - `Git.Missing`: the program the settings name can't be started.
  - `Repository.Locked`: the command failed, and the git folder holds `index.lock`.
  - `Repository.Missing`: the command failed, and the folder of the working tree is not there
    or holds no repository.
  - `Remote.Failed`: a command that talks to a remote failed, other than a push the remote
    rejected, which is `Git.PushRejected`.
- **A cause is found by what is there, not by git's words.** After a command fails, the
  executor looks: for the program, for the lock, for the folder. `Remote.Failed` is known by
  the command: a fetch, a push, a clone, a deletion on the remote, and the fetch of a pull,
  which the executor runs apart from its merge. Whatever else failed is `Git.Failed`.
- **The app core words each:** what is wrong, what ends it, and that the same will happen
  until then; what git said follows as the detail, as with `Git.Failed`. `Remote.Failed` names
  the remote, and says both that it may be out of reach and that it may refuse who asks: the
  executor can't tell the two apart.
- **An error is shown where `Git.Failed` is:** in the dialog of an operation that failed, on
  `StartErrorView` at the start. `Git.Missing` at the start is this error.
- **A fetch GitDesk starts by itself says it once.** While `Remote.Failed` is the last result
  of the fetch of a remote, another automatic fetch of it that fails the same way shows
  nothing new; one that succeeds, or one the user starts, ends that.
- **A full disk stays `Git.Failed`.** Nothing but git's words tells it from another failure.

## Considered options

- **Read git's words.** The executors run git in the C locale, so the words are English, but
  they are those of git, of ssh, of curl and of a credential helper, of whatever version, and
  none is promised. A cause read from them is a guess that a new version changes.
- **One error, `Git.Unavailable`, with the cause as data.** A route and a wording go by the
  error; every place would switch on the data.
- **Tell an unreachable remote from one that refuses.** Git exits alike for both. A probe
  after the failure, a second connection, costs the wait again and may end otherwise.
- **The core stops asking while a cause lasts,** and asks again after a change from outside.
  The core would hold what the world is like, which it learns by asking.
- **A view of its own for a cause that lasts,** with a button to try again. An operation's
  dialog already says what failed, and the user starts the operation again from where they
  were.
- **Free space read before a write,** to name a full disk. The space a command needs is not
  known, and what is free changes while it runs.

## Consequences

- The machine has the four errors among those an executor ends an effect with, each with its
  wording in the core; `Git.Failed` keeps what is left.
- `src/exec/` classifies a failure once, where a command's failure becomes an error. A pull
  is a fetch and then a merge, two commands.
- The fake git ends its effects with these errors for the causes it holds
  ([ADR 0159](0159-the-fake-git-is-held-against-git-and-fails-as-git-does.md)), and tests
  against git make each cause: a program that is not there, a lock written by hand, a folder
  removed, a remote whose path is gone.
- The points of the simulation's coverage gain each error for each operation that can end
  with it.
- `docs/architecture.md` lists the errors where it lists what an executor fails with, and the
  entry "A failure of a cause that lasts is worded as git's" leaves TODO.md.
- A status read that fails with `Repository.Missing` at the start is the repository that is
  gone, as the start treats it.
