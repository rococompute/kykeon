# Source-owned block-device record view, 2026-11-26

The public Block `t` record equation is now emitted by Soma's existing checked
native record-reexport capability. `blk_public_types.soma` selects the typed
publication in `blk_public_types_primitives.definition`, which references the
original `blk_policy_native.device` schema. The complete compiler-owned type
artifact is authenticated and concatenated, unchanged, with the complete
original Block implementation and interface. Python no longer parses record
fields from generated OCaml or formats a type declaration.

All five public fields remain: sector, size, read_sectors, cache and mutable
order. The record remains the original canonical storage type. All original
helpers, brands, entry points, labelled factory and generic iter signatures
remain. No wrapper, conversion, copied record, new runtime owner, handwritten
production adapter, axiom, trusted native law or compiler change was added.
The new producer publishes no ML/Mli/binding compilation units; its canonical
schema and callable units already exist and retain their original bytes.

The producer and consumer both authenticate the original policy's entire
Source receipt, Mli, owned-record manifest and canonical schema bytes. The
consumer authenticates the publication's entire Source receipt, complete
artifact and typed manifest, and checks the public name and canonical owner.
The build rules generate the publication before Block, include every relevant
Source/expectation/definition dependency, and update both generation entrypoints.
The generic type-publisher check now reports a missing publication explicitly.

Validation completed:

- The new Source producer and original Block producer extract successfully,
  with the existing proof/assumptions audits. The original required proof
  contract/witness pair and assumptions are unchanged.
- Complete before/after production ML and Mli syntax trees are identical, with
  no omitted declarations or AST rewrites. Differences are comments, whitespace
  and redundant parentheses. All original non-facade Block products and every
  upstream block-policy product, including schema/callable units and bindings,
  remain byte-identical.
- Both complete actual Solo5 Block implementations compile against their full
  interfaces. Reciprocal module constraints accept the entire APIs in both
  directions, including record labels/mutability, factory labels, generic iter
  and every retained helper/brand declaration.
- The existing frozen native/bytecode block suites each pass 2,415 comparisons,
  preserving cache/read behavior, aliased buffers/state, primitive fault prefixes,
  pending/failed promises, cancellation, production entry points and natural
  resource lifetimes. Existing assertions and independent references are intact.
- Soma's existing owned-record publication fixture passes in both backends,
  including complete recursive/mutable APIs, canonical nominal identity, original
  exception slots/payloads, exact allocation and natural Weak release, malformed
  publication rejection, Source/product authentication and stale cleanup.
- `soma/test-block-record-publication.py` runs 12 real-extraction rejection gates:
  upstream Source/interface/manifest/schema corruption, publication Source/
  artifact/manifest corruption, wrong canonical owner, and missing/renamed type
  publication. Producer-side upstream Source/interface failures are also covered.
  Every failure preserves all prior products and receipts. A missing publication
  uses a valid checked native declaration in its place, ensuring the gate tests
  the missing view rather than a Source syntax error.
- The Make dry-run for `lx/blk.ml` selects policy, publication and Block in order.
  No guest image was built, installed, restarted or run.

Ignored local evidence is under `build/block-record-*` and the sibling
`.coordination/block-record-owned-publications.log`. The original complete
Block products and receipt are backed up in `build/block-record-before`.

Active production Python emission falls from 98 implementation-block lines ->
37 OCaml declaration lines to 80 -> 23. The largest remaining group is the
Mem/Stubs record equations and module aliases (10 OCaml lines). Dormant bootstrap
strings and comment/banner ownership still require review, so the overall
Soma-only objective remains incomplete.
