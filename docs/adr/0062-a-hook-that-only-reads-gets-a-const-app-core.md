# A hook that only reads gets a const app core

The runtime builds the live state, the view model and the form of the top view once, and again
only after a hook that can change the model. So the hooks it asks for those must change
nothing: one that did would leave the state, the available actions and what the shell shows
out of step with the model, and a seed of the simulation would no longer replay.

The runtime calls the reading hooks on a `*const` app core, and `App.of` refuses, at compile
time, an app core whose reading hook takes a pointer it can write through:

- **The reading hooks** are `state`, `prepare`, `viewModel`, `validate`, `doing`, `slice` and
  `subject`. Their first parameter is `*const T`, or `T` by value. `prepare` is one of them
  since [ADR 0079](0079-prepare-only-reads-and-a-call-changes-the-model-in-its-first-step.md).
- **The other hooks** change the model and keep `*T`: `step`, `applyError`, `edit`,
  `onProgress`, `onExternal`, `onOpen` and `onClose`.
- **The error** names the hook and what it must take, such as
  `App.viewModel must take *const App: it only reads`.
- **What a reading hook allocates** comes from the arena it is passed, which is not the
  model's.

## Considered options

- **Saying so in the docs.** It is what a reader skips, and a hook that caches a value on its
  way looks harmless.
- **Checking in the simulator**, which would ask each reading hook twice and compare. It finds
  a change only on the paths a seed takes and only where the change shows in the answer, and
  it finds it late. The compiler finds it in every hook, in every build.
- **Comparing the model before and after a hook in debug builds.** The model would have to be
  comparable as a whole, and each message would pay for it.
- **The model as a value of its own**, which the runtime owns and hands to each hook, `const`
  to the reading ones. Every app core would be split in two, and its hooks would stop being
  methods of one type, for what one keyword says.

## Consequences

- The functions a reading hook calls take `*const T` too, down to the last helper.
- A reading hook can't cache what it worked out. What is worth keeping is kept by a hook that
  changes the model, such as a reducer.
- `const` is shallow: a reading hook can still write through a pointer the app core holds,
  such as the items of a list. The compiler rules out a write to the app core's own fields,
  not that one.
- A store the app core holds is read through its `const` functions, as `FormStore.get` is.
