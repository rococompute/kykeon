# Boot arguments published entirely by Soma

Soma compiler support is published on default `gradual` at `e32f44ccaf`.

The boot argument module now declares its complete static assembly and lexical
`Lx` scope in Source. The generic console-alternative recipe lives in
`soma/boot_console_recipe.soma`; a checked native static-data directive stages
its list and constructor inputs as one shared compiler-owned constant.

Python's `boot_console_literal` parser/emitter is deleted. It no longer
inspects extracted function syntax, recognizes enum constructor expressions,
builds a replacement literal or emits the arguments module wrapper. The build
driver authenticates the new static-data manifest and copies complete compiler
products. It accepts only the expected hashed data filenames. The production
module's public `create` API and registration behavior are preserved.

The old internal console helper and the unused tuple part of internal
`soma_main` are removed from extraction. The required `original_console_order`
statement and proof remain unchanged and are checked again. Their fingerprints
change because their implementation dependency is now an alias of the generic
Source recipe; this is not a claim that those fingerprints are unchanged.
The module's trusted assumptions remain the existing primitive integer type.

Validation:

- Soma release `@install` build and the new static-data fixture pass. Native
  and bytecode checks cover literal contents, all byte values, word boundaries,
  generic/contravariant types, abstract functor scopes, standalone reexports,
  sharing, exact original objects/promises/context/fault/cancellation phases,
  exact read/factory/call allocation and natural consumed-owner Weak release.
  Invalid types, effects, forged handles and runtime/native reads are rejected.
  Manifest byte authentication, semantic/ABI sensitivity and safe stale-file
  cleanup pass.
- Existing static-invocation and lexical-scope fixtures pass in both backends.
  Cold boot-services and public-ret clients reproduce their complete previous
  receipts byte for byte under the final compiler.
- The actual Cmdliner/Mirage boot-platform fixture passes in native and
  bytecode. Actual production Lx/Cmdliner compilation passes with bidirectional
  before/after module compatibility witnesses.
- An independent OCaml parser compares the complete before/after assembly.
  After accounting for the removed private helper/internal main tuple and
  replacing the old private constant reference with the generated global
  reference, all other executable/interface AST is identical. The old literal
  and new constant are independently parsed and equal.
- Full provenance audit: 368 receipts, 2,246 Source hashes, 5,516 product hashes
  and 3,041 local contracts; 1,135 production ML/Mli files, 2,653 unique
  authenticated products and 56 compiler-owned assemblies (32 local, 20 static,
  4 public). No handwritten production adapter was added. The new `.ml` file
  is compiler output.

This is another completed slice, not exclusive Soma generation. The audit still
reports `soma_only_generation_complete: false`. Thirteen Python root renderers
remain; by function length the largest is `render_pinbox_root` (48 lines), then
workspace/TTY/guest (46 each), regex and the remaining boot coordinator (45).
Additional inline Python publication/representation assembly also remains.

The verification-plan work previously merged at `300003b` is retained: 35
classified mandatory invariants across ten modules, including workspace entry
validation/unique paths, decoder field accounting and VFS component
normalization. Its open arithmetic and native-boundary proof obligations remain
documented in `VERIFICATION-PROGRESS.md`.

Logs are in ignored `build/boot-static-data-*` and sibling
`.coordination/static-data-*`. No guest image was rebuilt, installed or restarted,
and no marketplace was changed.
