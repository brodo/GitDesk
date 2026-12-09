# How images are compared is kept between launches

## What a person sees

**What happens now.** The diff of an image that changed shows its two versions under the tabs
2-up, Swipe, Onion Skin and Difference. The tab chosen holds for the next image and in every
window while the app runs. After a quit the app starts on 2-up again, where the layout of a
text diff (Unified, Split, Words) and Hide Whitespace are as they were left.

**What GitHub Desktop and Tower do.** GitHub Desktop keeps the tab chosen between launches: its
app store reads `image-diff-type` from the local storage at the start and writes it at each
choice (`imageDiffTypeDefault` and `imageDiffTypeKey` of `app/src/lib/stores/app-store.ts` in
`desktop/desktop`). Tower's help names no modes of an image's diff.

**What is recommended.** The tab chosen is kept between launches, as GitHub Desktop keeps it
and as GitDesk keeps the layout of a text diff: one choice for every repository and window. A
person who compares images by Swipe chooses it once.

**What it costs to undo.** GitDesk's saved state, `state.json`, gets a field more. A GitDesk
that drops it again reads a file that holds it, as a field it doesn't know is skipped, and the
app starts on 2-up; nothing a person made is lost, only the choice of a tab.

## Decision

- The saved state keeps how images are compared, beside how a diff is shown: `diff` gets the
  field `imageCompare`, one of `twoUp`, `swipe`, `onionSkin`, `difference`.
- A file without the field reads as `twoUp`. A GitDesk that doesn't know the field skips it and
  writes the file without it.
- It is written when a tab is chosen, as the layout is written when it is chosen.

## The machine and the types

- `t.DiffSettings` gets `imageCompare: t.ImageCompare = .twoUp`; `Shared.image_compare` reads
  it from there, and `State.Read` brings it at the start (`src/exec/store.zig`, `Saved.diff`).
- The operation that chooses a tab lists the effect that writes the diff settings, in the turn
  `SavedState`, as the operation that chooses the layout does.

## Considered options

- **Kept while the app runs alone,** as it is: differs from GitHub Desktop, and from what
  GitDesk does with the layout of a text diff.
- **A choice per repository:** GitHub Desktop has one for the app, and a tab is a habit of the
  person, not a property of a repository.
- **A key of its own at the top of the file,** not within `diff`: the tab is a way a diff is
  shown, and `diff` is where a reader of the file looks for it.

## Consequences

- To undo: remove the field from `t.DiffSettings`. A file that holds it still reads; the app
  starts on 2-up.
- `docs/architecture-core-abi.md` names it among what the app's state holds, and the row of the
  diff of an image in `docs/decisions.md` says the tab is kept between launches.
