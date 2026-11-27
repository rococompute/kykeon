# Native ordering of Kykeon OCaml artifacts

The marker cleanup was merged separately as `bd3f743`: 106 region-comment lines
removed, every other byte retained. This follow-up removes the remaining Python
authority over production assembly order.

Soma now provides `soma project assemble` for complete checked product inventories.
The supporting Soma implementation is `3e78d71880` on the default branch.
It validates typed schemas, all source/product hashes, the config fingerprint,
paths, owners, duplicate/aliased pieces, output conflicts and overwriting inputs.
The recipe permits whole artifacts and ASCII whitespace, never OCaml snippets.
Its ordered receipts bind input, config and output hashes and preserve the
original compiler/dependency edges for independent recursive provenance auditing.
The assembler is a linker-like publication step; existing proof checking remains
mandatory. Its receipts do not introduce logical assumptions or prove the compiler.

Migrated ordering:

- Kernel/Shell: 65 whole products in `soma-units.toml`; native publication instead
  of 31 Python region renderers. Legacy commands are routing shims; unused
  marker tables and Python fragment builders were removed. Literal-catalog
  validation remains read-only and independent.
- Workspace, Regex, Search, Cmd, Tty and Vfs: native extraction/assembly recipes,
  alongside Guest's existing recipe. Soma's `bindings` selector authenticates a
  complete value/projection artifact without reconstructing its declarations.
- Block, Glob, Mem, Stubs, Findx, Sed and Textutil: declarative `.compose.toml`
  recipes, replacing Python `+`/`+=` chains. Python copies whole inputs and
  validates Soma's ordered receipts; it never creates the output source bytes.

The Makefile publishes each root unit after all of that phase's producers have
finished. This avoids mixing fresh/stale shared-source receipts during a build.
Config-only edits are dependencies of the affected products and final build.

Frozen observation harnesses previously selected current code with marker
comments. Their file readers now authenticate Soma's `.soma-parts.toml` maps.
A test-only label map exposes the old boundaries in memory, with byte-identical
views of the pre-cleanup units; production files remain marker-free. Frozen
oracle data, observation bodies, assertions, caps and compiler fixtures were not
changed. Dune explicitly depends on the native maps and projection helper.

Validation:

- All 13 newly migrated publishers freshly checked/extracted: **325 product
  hashes and complete product inventories unchanged**, with identical proof
  contracts/witnesses and assumptions.
- Marker-free Kernel/Shell full-unit checks unchanged after native publication.
- Strict production audit: 379 receipts, 2,407 Source hashes, 1,164 production
  ML/Mli files, 2,895 unique authenticated products; zero unowned production
  lines and zero tracked adapters.
- Typed native assembly negative tests: source/product hash changes, wrong
  owners, path traversal/symlinks, unknown schema/partial slices, duplicate
  products, output conflicts, and failed-publication safety.
- A reversed Python input dictionary still produces the recipe's correct order
  and provenance edges. Lost capabilities, changed inputs, corrupt native
  receipts and rehashed unrecorded output bytes are rejected.
- Existing origin/catalog corruption checks, full-unit mutation checks, mixed
  binding ordinal checks, Guest native graph checks and Make dry-run checks.
- Frozen Kernel public-binding, Shell header and Shell entry tests pass in native
  and bytecode modes, including complete public signatures/types, optional labels,
  nominal layouts, exception/function identities, promises/context/cancellation,
  Weak lifetimes and exact allocation comparisons.

Python still formats build metadata, verifies policies and independently
reconstructs expected bytes for read-only audits. Those operations do not own
assembly order or publish OCaml. No new handwritten production OCaml, adapters,
axioms, runtime caps or changes to frozen runtime tests were introduced.
