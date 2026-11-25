# Kernel image and mapping assembly in Soma

Kernel was the largest remaining handwritten production file after the
Shell-state port. `kernel_image_mapping_root.soma` replaces its complete
fixed-image registry, high-memory provider, image effects/process API and
mapping effects setup. This removes 20 handwritten nonblank production OCaml
lines. The existing checked policies and native layouts remain authoritative;
no handwritten production OCaml adapter or new assumption was introduced.

The root retrieves typed existing provider functions and values, creates the
registry once, and prepares the image and mapping families in declaration
order. It explicitly prepares the private-image logger before the shared-image
logger, matching the original right-to-left argument evaluation. The original
assertions retain `kernel.ml` line 1826 column 42 and line 1848 column 33.
Closed factories keep native sharing and bytecode creation phases. A typed
`Fun.id` boundary borrows the existing allocator callback as an ordinary
function without wrapping it or changing its identity.

The renderer embeds only authenticated compiler output in the original unit.
Its input has checked source/product receipts; the production audit requires
an exact rendering before excluding the region from handwritten counts.
This port uses already published Soma capabilities and makes no compiler or
platform changes. The unrelated entry-scope prototype is not a dependency.

## Validation

- The full original group is frozen byte-for-byte. Fixtures compile the actual
  tracked generated expression and the complete original with typed leaf
  observers that delegate to the existing real providers.
- All eight initialization stages and injected failure prefixes match, with
  exact exception identities. Every initialization gets a fresh registry.
  Public memory and image API functions retain the provider-returned identities;
  loggers, allocator, guest functions, process callbacks and mutable tables are
  borrowed directly.
- Both assertion payloads and fresh exception identities match, as do callback
  sharing across initialization in native and bytecode.
- Actual image/mapping record operations use real process, high-memory, VFS,
  image and map layouts. Tests cover registry/segment aliases, live reference
  counts, maps and fixed images, shared registration, high reservations and
  removal, break updates, memory effects, release/leave/drop cleanup, exact
  faults and state mutation prefixes. Calls retain invocation-time Lwt context.
- Labelled public claims stay quiet until fully applied. Fresh/shared results
  and the original segment conversion/copy behavior match.
- Forced collections compare process-owner Weak phases during release success
  and failure. Retained image/mapping record fields retain their owner and
  release it when consumed.
- One thousand instrumented calls match exact original allocation totals:
  image factory 1,304,096 native / 1,280,144 bytecode bytes; mapping factory
  1,280,096 / 1,208,144 bytes; mapping snapshot 56,096 / 56,144 bytes.
- All real production Lx implementations/interfaces typecheck against actual
  Guest declarations and interface-only Mirage boundaries.
- Full release `@lx/test/all @lx/test/runtest` passes. The small-helper extractor
  now validates the actual generated mapping/logger bindings and complete
  application instead of requiring the removed handwritten initializer.
  Its independent nominal process/node/logger types and frozen logger
  instrumentation remain; all existing behavior assertions and limits are
  unchanged. The new concrete root suite covers the full production assembly.

The authenticated inventory is 320 receipts, 1,684 source hashes, 4,485 products
and the unchanged 2,995 local contracts. 445 handwritten nonblank production
OCaml lines remain: Kernel 216 and Shell 229, with zero handwritten production
adapters. Shell is now the largest remaining file. No guest image was booted.

Evidence: `build/image-mapping-root-extract.log`,
`build/image-mapping-root-production-final.log`,
`build/image-mapping-root-focused-final.log`, `build/image-mapping-root-run.log`,
`build/image-mapping-root-full-host.log` and `build/image-mapping-root-audit.log`.
