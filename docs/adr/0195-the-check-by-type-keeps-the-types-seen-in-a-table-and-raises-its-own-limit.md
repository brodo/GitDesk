# The check by type keeps the types it has seen in a table, and raises its own limit

`Layering(Layer).typeViolationsKnowing` in `uim/src/layers.zig` walks at compile time what the
public declarations of the namespaces it is handed hold, take and return
([ADR 0073](0073-the-layers-check-follows-names-across-files-and-checks-types.md),
[ADR 0129](0129-the-check-by-type-knows-the-modules-a-project-names.md)). Its `TypeWalk`:

- keeps the types it has seen in a slice, `seen`, which `value` scans for each type it reaches,
  at every place it reaches it, and copies to add one (`w.seen ++ .{T}`): its work grows with the
  types times the places;
- recurses, a call of `value` for each pointer, optional, array, field, parameter and return
  type on the way down, so the compiler's stack grows with the longest chain of types;
- words each place before it knows whether the type is new: `where ++ "." ++ name` for each
  field and declaration, and `std.fmt.comptimePrint(", parameter {d},", …)` for each parameter
  of each function it reaches;
- sets one limit for all of it, `@setEvalBranchQuota(1_000_000)`.

GitDesk's app core is over that limit in one walk. `test/layers_test.zig` walks its namespaces
in two, each near the limit, so that one public function of a new type fails the test, and
`CommitList.before_merge` is a field the app core reads where a function would do.

Tried on Zig 0.17.1, with copies of the walk in scratch files outside the repository:

- **GitDesk's app core in one walk** of its fourteen namespaces reaches 905 types at 3232
  places. The walk as it is exceeds 1 000 000 branches in its scan of `seen`, and passes with
  1 500 000. The walk below passes under the limit it raises itself. Both compile in about 6 s:
  for GitDesk the cost is the limit, not the time.
- **Generated files** of 50, 200 and 500 types that reach each other through pointers, slices,
  optionals, functions and constants, with `std.mem.Allocator` and `std.ArrayList` fields
  (709, 2209 and 5209 types with those of `std`): the walk as it is scans `seen` 0.37, 4.0 and
  23 million times, and compiles in about 4, 19 and 203 s; the same walk with a table in about
  3, 3 and 4 s. Other builds ran on the machine, so the times are rough.
- **Depth**: the walk by recursion, with a table, crashes the compiler (signal 11, exit 139) on
  a generated file of 1000 such types, whose `next` fields chain all of them, and on a chain of
  2000 types made in a loop at compile time. The walk with a stack of its own passes both, and
  the files of 1000 and 2000 types (10 209 and 20 209 types) in about 11 and 23 s: linear.
- **The limit**: `@setEvalBranchQuota` called in a function that the walk calls raises the limit
  of the whole evaluation, and raising it in steps works. With 10 for each type, the compiler
  stopped at "exceeded 1170 backwards branches", 1000 and 17 types. An allowance per place
  alone is not enough: the hash and `pathIn` read the type's name, and the name of a generic
  instance runs to hundreds of characters. 50 for each place and 2 for each character of the
  name passed GitDesk's app core, 1 did not.
- **In `uim/src/layers.zig` itself**, GitDesk's app core in one walk is 911 types at 3002
  places. Looking a type up costs several branches for each character of its name, once for
  `std` and once for each module the walk knows types by: 50 for each place and 4 for each
  character and path passed the app core, and the chain of 2000 types needed 6.
- **One count for a function**: the compiler counts the branches of all the compile-time work
  of one function together, so a test that calls the check twice ran out in the second call. A
  declaration of a generic type is evaluated with a count of its own, and once for its
  arguments.
- **What Zig allows**: `std.hash.autoHash` refuses a `type`, and `std` has no allocator at
  compile time. A `var` array of a function run at compile time can be pointed at after the
  function returns, by the rest of the evaluation, so a table and a stack in the walk double
  into a new array when full.

## Decision

- **The walk remembers the types it has seen in a table:** open addressing over `?type`,
  indexed by `std.hash.Wyhash` of `@typeName(T)` and compared by `==`, so two types of one name
  are two entries. It starts small and doubles when half full. A type looked up is work in
  proportion to its name, however many were seen.
- **The walk keeps a stack of its own,** of what is left to look at, and does not recurse: a
  chain of types as long as a project makes is no deeper for the compiler. It pushes what a
  type holds in reverse, so it looks at the types in the order the walk does now, and reports
  each type where it first reaches it, in the same order.
- **A place is its parent and a step:** in an array, the index of the place it was reached from
  and how, by a declaration, a field, a parameter by its number, or as what a function returns.
  The words of a place, such as `Context.files.items` or `open, parameter 1,`, are built only
  for a type that breaks the rule, from its chain of parents, once.
- **The walk raises the limit by its own work,** before it looks at each place: by a fixed
  allowance, and one per character of the type's name for each path it tries the name against.
  Each walk runs in a declaration of its own, so its limit is its own however often a test
  calls the check. As
  [ADR 0134](0134-the-library-checks-routes-in-one-pass-and-raises-the-branch-limit-its-own-work-needs.md)
  has it, a function of the library raises the limit its own work needs, sized to that work, so
  a walk that went wrong still stops. The caller raises none for it. The allowances are
  constants of `uim/src/layers.zig`, with room over what the test below needs.
- **The API stays:** `typeViolations`, `typeViolationsKnowing`, `expectTypes` and
  `expectTypesKnowing` take what they take and report what they report, in the same words. Their
  doc comments say that the work grows with the types and places the walk reaches, and that it
  raises its own limit. A project names every namespace of a layer in one call.

## Considered options

- **A higher fixed limit.** The scan stays: a project three times GitDesk's size meets it
  again, and 5000 types take minutes to compile.
- **The caller raises the limit,** or passes it. The caller would work out a number from the
  library's inside, which ADR 0134 refused for routes.
- **A function per type that Zig computes once** (`fn Verdict(comptime T: type) type`). A type
  that reaches itself, as `Node` through `?*Node`, is a dependency loop for the compiler, and a
  type reached at many places would be reported at each, where ADR 0073 reports it once.
- **The names of the types seen as the keys,** with no compare of types. A type name is
  relative to its module (ADR 0073): two types can share one.
- **`seen` kept sorted**, and searched by halves. Types have no order but their names, and an
  insert into a sorted slice copies it.
- **Breadth first,** with a queue. A type would be reported at another place than now, and the
  reports in another order, which the tests hold.
- **Look into fewer types,** such as none of a module the project names. It narrows what the
  check sees, for its cost.
- **A walk per namespace,** as GitDesk's test does. The shape of a project's test follows the
  library's budget, and a type two namespaces share is walked twice.

## Consequences

- To undo: `uim/src/layers.zig` goes back to its slice, its recursion and its limit, and
  GitDesk's test walks in two again. No header, log, setting of a shell or world of the
  simulator changes: not hard to undo.
- `uim/src/layers.zig`: `TypeWalk` has the table, the stack, the places and its own limit.
- `uim/test/layers_test.zig` gains a test that the check by type passes over a chain of 2000
  types made in a loop at compile time, each holding a pointer to the one before and taking it
  in a public function that returns an array, the first holding `std.Io`: the test raises a
  limit to make the types and none for the walk, and finds the one type that holds IO, with its
  words, at the end of the chain. A walk whose work per place grows with the types seen, or one
  that recurses, fails it. The tests of `uim/src/layers.zig` keep what they expect.
- `uim/docs/architecture.md`, section 5, says that the check by type walks all of a layer's
  namespaces in one call, and raises its own limit.
- GitDesk checks the namespaces of the app core in one `expectTypesKnowing`, in
  `src/app_types_test.zig`
  ([ADR 0197](0197-a-module-checks-its-private-files-by-type-from-a-test-inside-it.md)). `CommitList.before_merge` may be a
  function, `beforeMerge`, again: GitDesk's choice, in a change of its own.
- TODO.md's entry "The check by type has a fixed budget at compile time" goes. The entry "The
  layers test compiles the app core a second time" stays: it is about which instance of the
  files the walk sees, not what the walk costs.

Unproven, and tried first: the spikes ran copies of the walk, with the rules cut down to
`std.Io` and the refused paths of GitDesk's app core. The build is to show, in
`uim/src/layers.zig` itself, that the walk with a table and a stack reports what the tests of
`uim/src/layers.zig` and `uim/test/layers_test.zig` expect, in the same order and words; that
the table and the stack double inside the generic `Layering(Layer)` as they did in a scratch
file; and that GitDesk's app core in one walk and the chain of 2000 pass with the allowances the
library sets, and a walk by recursion or with the scan of `seen` fails the chain.
