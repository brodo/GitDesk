# The copy of nightwatch asks git whether the tree differs, and reads no diff

## What a person sees

With a working tree whose changes, not yet committed, make a diff over a megabyte, such as a
generated file or a large test fixture, every `zig build` fails before it builds anything:

```
panic: failed to read from child: StreamTooLong
…third_party/nightwatch/build.zig:105:37: in gen_version
```

`zig build test`, `zig build run` and the smoke test fail the same way, until the change is
committed or stashed. Nothing GitDesk builds uses what failed.

## What fails

The `build.zig` of the copy of nightwatch
([ADR 0228](0228-the-core-is-pure-and-executors-do-its-io.md)) makes a version text for its
command-line program while it is configured, which happens on every build of GitDesk, whose
`build.zig` takes the copy as a dependency: `git describe --always --tags`, then
`git diff --stat --patch HEAD`, whose output only says whether it is empty, to add `-dirty`. Both
run in the folder `zig build` runs in, GitDesk's checkout. `std.Build.runAllowFail` reads at most
1 000 000 bytes of a command's output (`RunOptions.stdout_limit`), and panics past that, which no
`catch` of `gen_version` reaches.

Tried with Zig 0.17.1 and git 2.54.0 in a worktree of GitDesk with 1.5 MB added to `README.md`:
`zig build --help` panics as above. With the change below, it configures, and the version the
copy writes is `c9aeae8-dirty`, as before for a smaller diff.

## Decision

- **`gen_version` asks `git diff --quiet HEAD`,** which prints nothing and exits with 1 where
  the working tree differs from HEAD, with 0 where it doesn't. Exit code 1 is `-dirty`; another
  failure is returned, as one of `git diff` was. The version reads as it did.
- **The change is the copy's second patch,** listed in ADR 0228 beside the first.

## Considered options

- **Drop the version from the copy's build.** GitDesk doesn't build nightwatch's program, but
  the patch would be larger, and the copy's build would differ from nightwatch's more than it
  needs to.
- **Raise the limit with `runFallible`.** Any limit is reached by a larger diff, and the whole
  diff is read to learn one bit.
- **Commit or stash before building.** A build that fails over the state of the working tree
  is the fault, not the working tree.

## Consequences

- To undo: easy. The two lines of `gen_version` go back, and the entry of ADR 0228.
- `third_party/nightwatch/build.zig`: `gen_version`. ADR 0228 lists the patch;
  `README.md` names the copy "with two patches".
- Nightwatch upstream has the same code; the patch can be offered to it.
