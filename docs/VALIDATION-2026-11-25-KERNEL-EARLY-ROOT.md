# Kernel early initialization in Soma

After the filesystem port, Kernel remained the largest handwritten production
file (114 nonblank lines versus Shell's 105). The next initialization group
prepares image/signal memory, tracing and the borrowed clock/object/process
providers and initial process-state handles. `kernel_early_root.soma` now owns
this assembly, removing 12 handwritten nonblank production lines. Kernel has
102 and Shell 105, 207 total, with zero handwritten production adapters.

The original image, signal and trace construction order is unchanged. Pure
module aliases and includes remain outside the authenticated region. Every
initial state field is borrowed from the existing singleton; the root does
not allocate another registry, condition, action hook or exit promise. A
checked native record alias preserves the actual `Kernel_initial_state.state`
layout. Consumer signatures and primitive domains come from the existing
Source provider types. No compiler change was required.

The frozen test input concatenates the complete original declarations
byte-for-byte from `b665562`, in original order. Focused tests compile the
actual tracked generated region alongside that original text in native and
bytecode modes. Typed observers delegate to the real image/signal/trace
providers. Guest memory and clock leaves are observed without booting a guest.
The checks cover:

- All construction stages and fault prefixes, exact exception identity, borrowed
  native leaves and direct returned records/references.
- Every original state handle, clock/sleep function, object factory and process
  projection retaining its exact identity; new tracing cells and memory records
  remain fresh across setup.
- Actual memory callbacks, optional object-factory labels, live clock and process
  state, the original pending sleep promise, Lwt context and cancellation.
- Natural Weak collection: retaining image memory keeps its original callback
  owner, releases the independent tracing cell, and releases the callback owner
  when the image record itself is dropped.
- Exact allocation before/after over 1,000 calls: object creation 48,096 native /
  48,144 bytecode bytes; process projection 296,096 native / 288,144 bytecode.

The older small-helper and object-layout test extractors now validate the
borrowed getter, its preparation and its position in the complete production
return tuple before projecting the direct alias into their isolated fixtures.
Their behavior assertions are unchanged. The independent complete-root test
exercises the actual generated assembly rather than that projection.

Full release `@lx/test/all @lx/test/runtest` passes. All 1,105 real production
Lx implementation/interface files typecheck with the actual Guest declarations
and interface-only Mirage dependencies. The authenticated audit reports 330
receipts, 1,985 source hashes, 4,758 products and the unchanged 2,995 local
contracts. No guest was booted or application restarted.

Evidence: `build/kernel-early-root-extract.log`,
`build/kernel-early-root-focused.log`, `build/kernel-early-root-production.log`
and `build/kernel-early-root-full-host.log`. Full-host commands exit zero even
when Dune's successful test actions are cached.
