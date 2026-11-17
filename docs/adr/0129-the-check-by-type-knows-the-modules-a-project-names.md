# The check by type knows the modules a project names, and sees public declarations

The check by type ([ADR 0073](0073-the-layers-check-follows-names-across-files-and-checks-types.md))
knows a type of `std` by the path its type name gives, and judges that path by the rules. It
knows no other module's types: a rule that refuses `uim.host` in an app core never matched by
type, only by name. And it walks the public declarations of the namespaces a project names: a
namespace of GitDesk's app core that its root imports privately (`requests`, `steps`,
`view_models`, `texts`, `dialogs`) was checked only where a public declaration reached its types.

A spike on Zig 0.17.1 settled what reflection sees: `@typeInfo(T).decl_names` lists the public
declarations of `T` alone, even when the file of `T` asks it about itself, and `@hasDecl` is false
for a private one there too. A private declaration can be reached only by naming it in its own
file.

- **`typeViolationsKnowing(rule, modules, namespaces)` and `expectTypesKnowing`** take the
  modules whose types are known by path, each a `uim.layers.Module{ .name, .root }`: the name a
  path gives the module and its root namespace. A type is known by a module's path when its type
  name, relative to the module and with the name of the module's root before it or not, leads
  from the root back to the same type; its path is the module's name and that chain
  (`uim.sim.Options`). `std` is always known.
- **A type known by a module's path that the rule refuses is reported; one it doesn't refuse is
  looked into**, like a type of the project. A type of `std` is still not looked into.
- **`typeViolations` and `expectTypes` stay,** and know `std` alone.
- **A namespace that a module's root imports privately is checked through its file.** A
  project's test reads the copy of its sources beside it already, and imports a file of that copy
  (`@import("src/app/requests.zig")`), whose public declarations the check walks. The copy is
  another instance of the same source, with the same modules.

```zig
const library = [_]uim.layers.Module{.{ .name = "uim", .root = uim }};
try check.expectTypesKnowing(rules.app, &library, &.{ gitdesk_app, @import("src/app/steps.zig") });
```

## Considered options

- **Know a generic type's instances by the path of its function** (`uim.Host(M)` as
  `uim.Host`). Refused: the type name of an instance names the function, and nothing at compile
  time leads from an instance back to it, so a project's own `host.Host(…)` would read as the
  module's. An instance is looked into, as before.
- **The modules as a field of `Rules`.** Refused: a `type` field would make `Rules` a
  compile-time-only type, and `violations` takes the rules at run time.
- **A module's root makes its private namespaces public for the check.** Refused: a project
  would change its API for a test, and a namespace of a file has private declarations of its own
  that no change of the root reaches.
- **Read a file's private declarations from its source** and judge their types. Refused: the
  source check reads names, not types; it already follows the names each declaration uses, and
  a type a private declaration only reaches through an expression is what the source check
  can't see either.

## Consequences

- A refused path of a named module is found by type, whatever name the source gives it.
- A file imported from the copy of the sources compiles a second instance of its module's files
  in the test, and runs their tests in it.
- What the check by type still doesn't see: a private declaration whose type no public
  declaration reaches, an instance of a generic type of a named module by the path of its
  function, and what ADR 0073 lists.
