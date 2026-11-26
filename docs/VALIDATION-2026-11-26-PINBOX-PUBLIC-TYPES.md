# Source-owned Pinbox public type declarations — 2026-11-26

Pinbox's `json_value`, `json`, `inbox` and `entry` declarations now come from a
checked Soma publisher. Python no longer parses the three producer interfaces,
extracts constructor/record bodies, renames the JSON parameter/self references,
or synthesizes those public OCaml declarations.

`pinbox_public_types_primitives.definition` selects the ordinary checked Source
JSON variant and configuration/archive records, and declares the concrete
native JSON alias. `pinbox_public_types.soma` selects their publication markers.
The compiler derives constructor order/payloads, record labels and parameters
from those definitions, and emits the complete type-declaration artifact. It
adds no conversions, getters, runtime providers or global extraction remapping.
Native compilation checks the resulting equations against the actual owners.

The generator authenticates the manifest's Source/artifact hashes, verifies the
expected declarations and copies the artifact to `pinbox_public_types.rendered`.
Pinbox's remaining assembler authenticates and copies those bytes unchanged.
Raw publisher program/interface/bindings products are not published as runtime
modules. Both bulk generation paths and the direct `lx/pinbox.ml` Makefile rule
build the type publisher first.

The publisher is separate from the runtime proof context. An initial combined
binding-file attempt kept the runtime byte-identical but changed two proof
fingerprints after importing the schema definitions. The final implementation
restores that binding file unchanged and publishes the type-only declarations
from their own Soma unit. Every original runtime proof contract/witness is
therefore retained exactly; no proof gate was weakened or fingerprint replaced
to accept the initial attempt.

Supporting Soma compiler commit: `5aee055dad` (default branch `gradual`).

## Validation

- Soma builds with `@install` under the final compiler.
- `soma_native_source_type_reexports.sh` passes native and bytecode checks for
  recursive constructors, generic records, bidirectional nominal assignability,
  original object/function identity, closed float/function aliases and no
  conversion allocation. Invalid Source shapes, indices, proof types,
  polymorphic/empty record fields, names, paths and duplicates are rejected.
  A mismatching actual native record fails native interface compilation.
- The fixture separately checks Source/artifact hashes, semantic identity
  changes and stale producer cleanup. Cleanup retains its existing receipt/hash
  protection for edited and unrelated files.
- Existing exception, static, local, public-application and public-type compiler
  fixtures pass in native and bytecode with their original allocation,
  initialization, ownership, promise, context, fault and cancellation checks.
- The complete Pinbox checked assembly (including runtime, interface, bindings
  and public exception scope) is byte-identical to its authenticated baseline.
  Its executable prefix and entire remaining composition suffix are also
  byte-identical; only the type declarations differ. The final file contains
  the complete authenticated type artifact unchanged.
- All required Pinbox proof contracts/witnesses and assumptions match the
  baseline. The publisher uses only the existing primitive integer assumption.
- Actual `pinbox_root_test` passes native and bytecode frozen comparisons for
  exception identity, raw aliases, formatting, live timer/network phases,
  pending responses, rejection, cancellation and natural Weak scopes.
- Re-extraction under the final compiler reproduces the complete publisher,
  runtime-root and unannotated cold-client receipts exactly. The cold client
  also matches its pre-change receipt.
- Full provenance audit passes: 365 receipts, 2,208 Source hashes, 5,442 product
  hashes, 3,021 required local contracts, 1,134 production ML/Mli files and
  2,615 unique authenticated products. Compiler-owned assembly count remains
  50; the new type-only publisher is a separate artifact category.

Logs are in ignored `build/source-types-*.log` and sibling
`.coordination/source-type-reexports-*.log`. No frozen reference or assertion
changed. No guest image was rebuilt, installed or restarted; no marketplace
was modified.

## Remaining work

The audit still reports `soma_only_generation_complete: false`. Pinbox retains
Python-written module aliases and ordered provider/function composition. Its
renderer is 58 lines, down from 73 before this change. The larger remaining
renderers are boot outer assembly (71), Findx (66), Textutil (66) and Sed (63).
Thirteen root/boot renderers, two syscall-sharing helpers and further inline
declaration/literal assembly paths still need migration. These receipt/assembly
counts are not a percentage of exclusive Soma ownership.
