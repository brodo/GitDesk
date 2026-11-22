# x86_64 backend: `ret_ptr` in a function whose return type has no possible value

Zig 0.17.1, host aarch64-macos, target x86_64-linux, Debug (the self-hosted x86_64 backend).

```
zig build-obj -target x86_64-linux -j1 repro.zig
```

```
thread 43101080 panic: getOffset: (unreach)

Cannot print stack trace: stack tracing is disabled
```

Exit status 134. `repro.zig` is 14 lines and uses nothing of `std`.

## What triggers it

A function returns a struct with a field of an uninstantiable type (`enum {}`, or `noreturn`) and at least
one other runtime field, and builds its result in place: `return .{ ... }`. The struct has no possible
value, yet Sema emits the body with a `ret_ptr` (AIR from a debug build of the compiler, `--verbose-air`):

```
  %6 = ret_ptr(*repro.S)
  %7 = struct_field_ptr_index_0(*u64, %6!)
  %8!= store_safe(%7!, <u64, 0>)
  %9!= struct_field_ptr_index_1(*repro.S__enum_0, %6)
  ...
  %13!= call(<fn () noreturn, (function 'loadUninstantiableType')>, [])
  %14!= unreach()
```

`resolveCallingConventionValues` (`src/codegen/x86_64/CodeGen.zig`) gives such a return type the return
value `.unreach` (`ret_ty.classify(zcu)` is `.no_possible_value`). The handler of `.ret_ptr` in `genBody`
switches on `cg.ret_mcv.long` with the cases `.none` and `.load_frame` and `else => unreachable`. In a
debug build of the compiler (built from the 0.17.1 tag with `-Denable-llvm=false`) that `unreachable` is
what fails, at `CodeGen.zig:60934`, with "Compiler crash context: Generating function 'repro.f'". In the
release compiler the `unreachable` is undefined behaviour: it goes on into the `.load_frame` branch, calls
`Temp.toOffset` with `ret_mcv.short.indirect.off`, an undefined payload of `.unreach`, and where that is not
zero, `Temp.getOffset` reaches its `else => std.debug.panic("{s}: {f}\n", ...)` with the value `.unreach`.

Without the other field (`struct { e: enum {} }`), or with `return s.*;` in place of the initializer, it
compiles.

## Deterministic?

The panic depends on undefined memory in the compiler. With `-j1`, 50 of 50 runs panicked. Without it,
about 1 run in 5 to 10 instead ends with SIGTRAP (exit 133) and prints nothing. The debug compiler fails the
same way every time.

## What works around it

- `-fllvm`: compiles.
- `-O ReleaseSafe` or another release mode: compiles, since those use LLVM by default. With `-fno-llvm` a
  release mode panics the same way.

## Other targets

- x86_64-macos, x86_64-freebsd, x86_64-linux-musl with `-fno-llvm`: the same panic. x86_64-macos uses
  LLVM by default for `build-obj` and then compiles.
- x86_64-windows with `-fno-llvm`: the same panic (sometimes SIGTRAP); by default (LLVM) it compiles.
- aarch64-linux with `-fno-llvm`: compiles.

## Other Zig versions

- 0.17.0: the same panic.
- 0.18.0-dev.855+aa2d45d91 and 0.18.0-dev.1272+2ff397f75: every run ends with SIGTRAP (exit 133), no
  message, no object written; `-fllvm` compiles. The `.ret_ptr` handler with `else => unreachable` is
  unchanged on `master` as of 2026-10-10, so this is very likely the same bug taking the other branch of
  the undefined behaviour; that was not confirmed with a debug build of those versions.
