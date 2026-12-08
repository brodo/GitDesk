# The copy of nightwatch takes xcode-frameworks from Codeberg

## What a person sees

A build of GitDesk on a Mac whose cache of Zig's packages lacks xcode-frameworks, as a run of CI
whose cache of packages is cold does, fails before it builds anything:

```
info: fetching lazy dependency N-V-__8AALShqgXkvqYU6f__FrA22SMWmi2TXCJjNTO1m8XJ
third_party/nightwatch/build.zig.zon:8:20: error: unable to discover remote git server capabilities: ProtocolError
```

The server of hexops, `code.hexops.org`, answers HTTP 525, and the full suite in CI ends
without running a test.

## What fails

The copy of nightwatch ([ADR 0228](0228-the-core-is-pure-and-executors-do-its-io.md)) builds
its FSEvents backend, which GitDesk takes on macOS, against the frameworks and libraries of
xcode-frameworks, a lazy dependency its `build.zig.zon` names by URL and hash: `build.zig`
adds its `Frameworks` as a path of system frameworks and its `lib` as a path of libraries, and
links `CoreServices` and `CoreFoundation`. The URL named hexops' repository, at its commit
`8a1cfb373587ea4c9bb1468b7c986462d8d4e10e`. A package Zig has cached is not fetched again; one
it lacks is fetched from that URL, or not at all.

## Decision

- **The dependency names the copy of xcode-frameworks the user keeps on Codeberg,**
  `git+https://codeberg.org/brodo/xcode-frameworks#9b7602d63699660a962ceecc8b8b7c560e5ff700`,
  the commit of its tag `v27.2`, with the hash `zig fetch` prints for it. It stays lazy.
- **The commit is another than hexops':** the frameworks of the SDK of macOS 27.2, with a
  `build.zig.zon` of the package's own. `Frameworks` holds `CoreServices.framework` and
  `CoreFoundation.framework`, and `lib` holds `libobjc.tbd`, as hexops' commit did. Their
  stubs name the architectures `arm64e` and `x86_64`, where hexops' named `arm64` too; Zig
  0.17.1 links GitDesk for `aarch64-macos` against them, which `zig build` and
  `zig build test-fast` from an empty cache of packages showed.
- **The change is the copy's third patch,** listed in ADR 0228 beside the other two.
- **The jobs of CI that fetch before they build also configure the build** in that step, with
  `zig build -l` after `zig build --fetch`, which leaves a lazy dependency to the build that
  asks for it. A server that is down then fails the step that fetches.

## Considered options

- **hexops' commit, from Codeberg.** The copy on Codeberg has its own history, and hexops'
  commit is not in it.
- **The SDK of the Xcode installed**, through `xcrun --show-sdk-path`, in place of a package. A
  Mac that builds GitDesk has Xcode for the shell, but nightwatch's build would differ from
  nightwatch's more than it needs to, and the build would read its machine.
- **`zig build --fetch=all` in CI.** It fetches every lazy dependency of every package, those
  of dvui's backends too, some of whose servers fail or whose hashes don't match.
- **A cache of Zig's packages kept between runs of CI.** It saves a fetch where the cache is
  warm, and fails as now where it is cold or the dependency changes.

## Consequences

- To undo: easy. The URL and the hash of `third_party/nightwatch/build.zig.zon` go back, with
  the entry of ADR 0228 and the step of the two jobs.
- `third_party/nightwatch/build.zig.zon`. ADR 0228 lists the patch; `README.md` names the copy
  "with three patches"; `.github/workflows/full-suite.yml` and `smoke-spike.yml` configure the
  build in the step that fetches.
- The frameworks GitDesk's core links against are those of macOS 27.2's SDK. The copy on
  Codeberg is the user's; a newer SDK is a new commit there and a new hash here.
