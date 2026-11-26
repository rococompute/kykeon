# Regex facade published entirely by Soma

Soma compiler support is on default `gradual` at `e6c65a9c3a`.

`render_regex_root` is deleted. `regex_public_facade.soma` and the typed
`regex_publication.definition` own the complete facade: public syntax constructors,
the nominal compiled-regex record, the existing Bad exception alias and all
15 public values. Python authenticates and concatenates complete compiler
artifacts. It no longer parses generated record/exception/variant declarations
or emits Regex OCaml.

Soma now supports a renamed record view of an owned algebraic member, including
mutable recursive and mutually dependent fields. Qualified field types come
directly from the schema type checker and are retained in separate library
metadata; generated OCaml is not scanned. A typed exception publication aliases
an exception declared by that owned group, retaining its original slot and
payload. It cannot invent or alias an arbitrary external constructor. The new
exception descriptor is appended; previous tags/layouts and existing group
identities remain unchanged.

Existing initialized publications express the default parser, class lookup,
tree conversion, compilation and fixed-pattern functions as their original
partial applications. Required compile labels and optional case flags remain.
Separate checked monomorphic borrows of the original polymorphic providers
prepare the defaults; their public generic aliases retain all type parameters.
There is no native evaluator, callback wrapper, replacement policy or new axiom.

Validation:

- Soma release `@install` and the new owned-publication fixture pass. Native and
  bytecode check complete bidirectional interfaces, renamed mutable recursive
  records with sibling-type references, original record/payload identity,
  nullary/positional/inline-record exception aliases and catches in either
  direction. Exact allocation matches the direct oracle for exceptions and
  records, and mutable payloads have their natural Weak lifetime. Invalid
  owners/shapes/exceptions/names/collisions fail. Source/product authentication,
  trusted assumptions, exception-signature-sensitive semantic/ABI identities
  and obsolete-product cleanup pass.
- The existing Source record/variant/group publication fixture passes unchanged.
- Complete before/after Regex public interfaces match in both directions against
  actual Solo5 Lx interfaces, including syntax constructors, nominal compiled
  records, the exception slot, generic APIs and required/optional labels.
- An independent full-facade AST comparison expands the single canonical include,
  erases type annotations and resolves only four original pure function aliases.
  Every declaration and initialization expression matches the prior facade.
- Existing `regex_root_test` passes in native and bytecode, including generic
  tree and record aliases, Bad classification, original engine records, flags,
  positions and the unchanged large-output allocation assertion.
- Existing `regex_test` passes 99,189 cases per backend, including scanner/parser
  results, ordered primitive faults, all 20 shared Re constants, externally
  owned cursors, failure phases, borrowed input lifetimes and callback context.
  Existing `regex_api_test` passes 4,634 comparisons per backend, plus seven
  group-handle Weak cases, three primitive-capability Weak cases and exact frozen
  parser/compile failure boundaries and exception identity. Their frozen
  references and allocation assertions are unchanged.
- New `regex_publication_test`, included in Dune's native/bytecode `runtest`,
  retains the previous complete facade as an independent direct-expression
  oracle. Complete public interfaces, original function aliases and the Bad
  slot/payload match. All nine allocation comparisons over 1,000 calls are exact:

| Operation | Native bytes, each implementation | Bytecode bytes, each implementation |
|---|---:|---:|
| posix_class | 664,096 | 536,144 |
| parse | 34,752,096 | 40,744,144 |
| api | 1,568,096 | 1,808,144 |
| to_re | 18,888,096 | 21,080,144 |
| compile | 14,320,096 | 14,816,144 |
| fixed | 7,072,096 | 6,648,144 |
| exec | 248,096 | 248,144 |
| matches | 96,096 | 96,144 |
| all | 1,256,096 | 1,296,144 |

The existing Regex Root's Source, proof contracts/witnesses, assumptions and
all runtime product hashes are identical to the prior receipt. Only its obsolete
Python-generated `regex.ml` product is removed. Publication adds no theorem or
native-law axiom; its existing trusted assumption is the primitive integer type.
Make's aggregate regeneration paths and the public facade target now invoke the
new producer after its dependencies.

The production provenance audit passes: 372 receipts, 2,283 Source hashes,
5,632 product hashes, 3,041 local contracts; 1,158 production ML/Mli files,
2,724 unique authenticated products and 56 compiler-owned assemblies.
`soma_only_generation_complete` remains **false**. Nine root/boot renderers and
additional inline Python publication/representation emitters remain. The boot
coordinator is the largest remaining renderer at 45 lines, followed by Pinbox
at 42 lines.

Logs are in ignored `build/regex-publication-*` and sibling
`.coordination/owned-publication-*`. These are host/compiler checks; no guest
image was rebuilt, installed or restarted, and no marketplace was changed.
