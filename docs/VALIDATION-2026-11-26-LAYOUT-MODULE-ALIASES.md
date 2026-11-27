# Canonical layout module aliases, 2026-11-26

Soma now emits all eight native layout aliases, in both ML and Mli, through
checked `OCaml Native Public Modules` declarations. The producers are
kernel_image_provider, workspace_public_runtime, elf_layout, guest_layout,
kernel_proc_layout, shell_io, vfs_storage and kernel_objects. Source selects an
existing checked schema type; the compiler derives and aliases its complete
canonical module before the unchanged flat program. The whole original module
API, constructors, mutually recursive types, mutable fields, methods and
exceptions retain their original nominal identities. Kernel_objects selects
its directly used `okind` schema; this aliases the same complete canonical
module that owns `pipe`, rather than introducing a new runtime dependency.

Python no longer constructs the module declarations. It authenticates their
whole Source-owned assemblies and canonical schema products, then checks that
the expected public alias refers to the byte-authenticated canonical owner.
No production adapter, trusted native law, axiom or runtime wrapper was added.
The compiler capability is documented in the sibling Soma repository at
`doc/native-public-canonical-modules.md`.

Validation:

- Soma release `@install` build passes. The public-module native/bytecode fixture
  compares the complete independent old alias emitter against complete compiler
  implementation/interface artifacts. It covers mutually recursive records and
  constructors, mutation and nominal type equality, original exceptions and
  immutable-record getter objects, retained generics, original initialization
  faults, single initialization, exact whole-unit allocation (66,587,592 bytes
  native / 66,643,640 bytes bytecode per 1,000 test initializations) and natural
  Weak ownership. Wrong/unrelated schemas, non-schema dependencies, invalid/
  duplicate/reserved names, wrong owners and repeated lists are rejected.
  Source/program/interface/bindings provenance, publication-sensitive identity
  with unchanged raw programs/canonical units, imported entrypoint isolation
  and stale artifact cleanup pass.
- Existing public-record and public-application fixtures pass in both backends,
  retaining their complete APIs, original objects, faults/promises/context/
  cancellation, exact allocation and natural Weak checks.
- All eight production extractions pass. Every complete before/after ML **and
  Mli** syntax tree is identical, without omitted declarations or AST rewrites.
  Every prior canonical schema file and binding file is byte-identical. Only
  ML/Mli comments and the native ABI manifest change; compiler-owned complete
  assembly artifacts/manifests are newly captured. All seven original required
  proof contract/witness pairs and assumptions are unchanged.
- The complete actual Solo5 signatures type-check in both directions for all
  eight producers. This check compiles their full Mli files, then reciprocal
  module constraints. Kernel_image_provider's original raw ML cannot be compiled
  standalone because it exports weak variables from its staged generic factory;
  its pre-existing composition path is preserved, its complete AST is unchanged,
  and the actual image/mapping factory runtime suite below passes.
- Five dependent producers are freshly extracted to refresh Source provenance:
  kernel_early_root, kernel_image_mapping_root, vfs_public_facade, vfs_root_runtime
  and workspace_root_runtime. All their complete products, proof properties and
  assumptions are byte-identical to their preceding receipts.
- Native/bytecode ELF-layout, guest-layout, workspace-root, public-storage-types
  and kernel-image-mapping-root suites pass. These check exact provider faults,
  integer widths, borrowed lists/pager/address-space/storage identities,
  constructors/inline records/mutable fields, nominal equations, live state,
  Lwt scopes, labelled claims, natural Weak ownership and exact allocations.
- `soma/test-layout-module-aliases.py` exercises all eight producers against a
  missing publication, wrong alias, corrupt canonical schema bytes and corrupt
  assembly digest. Every rejection must occur before changing any prior output
  or publishing a receipt. The test-only shim corrupts real compiler artifacts
  or metadata and generates no OCaml logic.

Ignored evidence is in `build/layout-aliases-*` and the sibling
`.coordination/layout-aliases-*` logs. Active Python emission is reduced from
104 implementation-block lines -> 53 OCaml declarations to 98 -> 37. The
block-device record view (14 OCaml lines) is the largest next target. Dormant
bootstrap strings and comment/banner ownership still need final review; this
is not a claim that the Soma-only objective is complete.

No guest image was built, installed, restarted or run during this migration.
