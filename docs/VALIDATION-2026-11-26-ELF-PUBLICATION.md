# ELF facade emitted entirely by Soma

`render_elf_root` is deleted. Python now authenticates and copies the complete
`elf_root_runtime.assembly` emitted by Soma. It no longer parses the generated
segment interface to synthesize a public record, discovers a callable owner to
print a type alias, or prints the public layout, exception, readers, constants
and local Checked module.

Three typed publication namespaces own the original outer declarations. The
layout include precedes the fresh public `Bad` slot; claim, reader/scalar aliases
and the exact `Elf_segments.phdr` record view follow in their original order.
The five public entry points still come from the same sealed local Checked
module and the same nested tuple projection. Optional claim, required resolve,
and stack argument labels retain their original schemas and native functions.

Soma permits checked public exceptions in lexical frames. An explicit prefix
places each declared constructor exactly once. The compiler rebases the local
constructor/case bindings to the original public slot. The new frame tracks
actual native references in the optimized compiler IR, omitting unused callback
bindings only within its captured publication scopes; unrelated provider fields
keep their previous layout. Captured module scopes need no duplicate internal
alias block. This preserves the original initialization allocation without
parsing generated OCaml or changing executable Source logic. Existing assembly
modes retain their prior emission behavior.

The claim and header publication scopes use separate Source namespaces, avoiding
extra runtime modules containing only publication markers. The local callable
captures contain only aliases to the same five checked canonical callable types.
They add no executable declaration or fresh nominal type. The existing assembly
manifest authenticates Source, native program, interface, bindings, layout and
the entire output. No new Kykeon production handwritten adapter or OCaml was added.

Supporting Soma commit: `4d42e81bd5` on default branch `gradual`.

Validation logs are in ignored `build/elf-publication-*` and sibling
`.coordination/lexical-exceptions-*`:

- Soma release `@install` and the lexical-exception fixture check native and
  bytecode APIs, exact root exception slots, rebased constructors/cases, nullary
  and multiple payloads, borrowed payload identity and natural Weak release.
  Constructor allocation matches the pre-existing static frame exactly. Used
  prefix callbacks remain present and unused ones are omitted. Ordered and
  default placement, invalid prefix/constructor/payload checks, assumptions,
  semantic identities, byte provenance and stale-output cleanup pass.
- Existing lexical-scope, lexical-environment and ordinary static-exception
  fixtures pass. A cold Kernel-return receipt is byte-identical.
- The complete production ELF API compiles against the actual Solo5 interfaces
  and matches its previous facade in both directions, without omitting any
  public item. This includes the public image/header records, exception and all
  function labels. The implementation module remains local to the expression.
- An outer AST comparison retains all public declarations, order, initialization
  and the sealed Checked boundary. It removes explicit annotations, expands only
  the original scalar tuple aliases and normalizes five verified type-only
  callable captures. Checked internals are excluded from that AST comparison;
  every original runtime Source definition and provider schema is unchanged,
  as are the original proof contract/witness and trusted assumptions.
- The existing ELF root fixture retains the real `Elf.Bad` slot, scalar function
  objects, borrowed disk bytes, promise/cancellation phases, optional
  claim behavior, reservations, actual load and stack behavior. Header, segment,
  load and stack suites retain all frozen allocation, fault and Weak assertions.
- A new Dune fixture preserves the entire prior facade as an independent oracle.
  It compares full APIs, actual parse/load results, scalar aliases, natural
  optional-claim owner lifetimes and exact allocation in both backends. Allocation
  checks cover readers, head/parse, shared/default mapping, optional partial
  mapping/loading, stack construction, exceptions, failed parsing and facade
  initialization. No original behavior test or oracle is weakened.

This removes one more Python emitter, not all remaining emission. Six root
renderers and additional inline Python representation/publication code remain;
`soma_only_generation_complete` remains false. Textutil is the largest remaining
renderer at 39 lines. No guest image was rebuilt, installed or restarted, and no
marketplace was changed.

The provenance audit passes with 372 receipts, 2299 Source hashes, 5660 product hashes and 3046 local contracts; 58 compiler-owned assemblies.
