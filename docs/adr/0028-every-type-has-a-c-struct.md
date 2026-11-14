# Every type has a C struct

[ADR 0026](0026-the-core-works-on-zig-structs-and-the-abi-converts.md) puts Zig structs in the
core and converts at the C ABI. Some types had no C struct: a map, a list of lists, a list of
`?T`, a struct that holds itself, and a union as a whole value. Their values crossed as JSON
text, which kept a JSON parser and a second way of checking in the core. This decides how each
of them crosses, so that JSON text leaves the ABI.

- **A map, `{:}T`,** is a pointer and a count of entries, each a `key` and a `value`. The header
  declares one entry struct per value type, `<prefix>_<T>_entry`.
- **Lists and maps hold plain things.** An item of a list and a value of a map is `bytes`, `int`,
  `float`, `bool` or a type by its name. The types file refuses a list of lists, a list of `?T`
  and a map of a list, a map or a `?T`; the inner one gets a struct of its own.
- **A struct that holds itself through `?T`** has a pointer there, null when absent, without a
  `has_` flag. In Zig that field is already `?*const T`.
- **A union as a whole value** crosses as a pointer to a `uint32_t`, the number of its case. A
  window of a list of them is an array of `uint32_t`.
- **A struct without fields** has nothing to pass, so its pointer is null. Where another struct
  holds one, the C struct has one unused byte, since C has no empty struct.
- **The copy functions are written once, in `uim.cabi`.** They are generic over a Zig type and
  the C struct it names as `C`, and the compiler makes one of each per struct. `uim-gen` writes
  the structs, not the functions. This narrows ADR 0026, which has `uim-gen` write them.
- **What can't be read is refused where it comes in.** A string that is null or not UTF-8, an
  array that is null though its count is not 0 and an enum out of range refuse the message with a
  `rejected` event that names the field, or fail the effect as `Internal`.
- **Names C can't take fail the generation.** Two fields that need the same C name, such as
  `a_len` beside a list `a`, and a field of a struct the header declares that is called as a word
  C reserves.

## Considered options

- **Lists of lists as a struct of a pointer and a count.** It would work, but the shell would
  build a struct nobody named, and no machine needs it.
- **A `has_` flag and the struct by value for a struct that holds itself.** A struct can't hold
  itself by value.
- **A union as a whole value as the `uint32_t` itself, in place of the pointer.** One allocation
  less, but every other value is a pointer, and null would no longer mean nothing.
- **`uim-gen` writes the copy functions as text.** The same code per struct, but more generator
  to keep right, and nothing the compiler can't derive from the two types.

## Consequences

- JSON text, `cstruct.zig` and the notes `uim-gen --header` printed are gone from the ABI.
- A value crosses with one copy in each direction; a window of a list is still copied twice.
- The header declares every struct before it defines any, so a struct can point to one that comes
  later.
- The Python prototype refuses the same lists and maps in the types of a machine's JSON form.
