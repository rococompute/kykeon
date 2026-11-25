# Kernel object I/O assembly in Soma

`kernel_io_root.soma` replaces the complete live object-I/O assembly in Kernel:
object intrinsics, canonical source observations, labelled I/O effects, flow
queue, transport factory, memory/interpreter preparation, the assembled effects
record, and public read/write/send wrappers. This removes 23 handwritten
nonblank production OCaml lines. The source uses the existing checked object,
I/O, flow and transport policies. No handwritten production OCaml adapter was
introduced.

Soma prerequisite `db55123b3d` was merged and pushed to its default branch before
this integration. Its generic native assertion factory preserves the original
closed callbacks: native builds share them, bytecode creates fresh closures at
their original creation phase, and each invocation raises a fresh synchronous
exception. The ten sites retain their original line/column and the actual
compilation unit filename. The renderer embeds authenticated compiler output in
Kernel's original unit; it contains no policy implementation. Frozen fixtures
use original-unit line directives so assertion payloads compare exactly.

Preparation explicitly keeps the original argument evaluation order. All six
I/O assertion callbacks are created inside each fully applied factory call.
The labelled wait invoker is prepared once so per-call closure capture and
allocation match the original. Buffer/readiness callbacks reread the live
object, and waiting supplies the original thread and optional deadline.

## Validation

- All actual production Lx implementations/interfaces typecheck against real
  Guest declarations and interface-only Mirage device boundaries.
- Native and bytecode fixtures extract the actual tracked generated expression
  and compare it with the frozen complete original group. Typed leaf observers
  delegate to existing checked providers and policies.
- All six initialization stages preserve order and exact injected exceptions.
  Intrinsics, queue/transport factories, memory inputs, interpreter functions,
  effects objects and the public I/O factory retain their borrowed identities.
- Labelled source/factory partial calls remain quiet until saturated, including
  reordered labelled arguments. I/O factories retain the original object,
  send/retry handles and both read/write directions through duplex pipes.
- All ten assertion sites match exact original exception payloads, fresh
  exception identity and native/bytecode callback sharing across factory calls.
- Buffer/readiness callbacks reobserve live buffers/kinds. Wait callbacks retain
  deadline/thread/condition identities, exact pending promises, cancellation
  and invocation-time Lwt context. Public read/write/send wrappers preserve
  borrowed arguments, extreme words, ready/pending/rejected promise identity,
  synchronous exceptions, cancellation and invocation context.
- Forced collections compare source-owner Weak phases. A retained buffer thunk
  retains its object, releases it when dropped and does not retain the thread.
- One thousand instrumented calls allocate exactly the original totals in both
  modes: source 240,096/240,144 B; reader/writer/sender 40,096/40,144 B each;
  I/O factory 16,912,096/21,776,144 B. Totals include identical observation and
  existing checked-provider instrumentation, not just the new wiring.
- Existing flow queue witnesses now compile the actual complete generated Root
  expression and use its exported queue. The nominal-layout object-I/O cases
  retain the exact frozen polymorphic assembly around the current checked
  policies; their arbitrary thread/object types differ from the concrete Root.
  Their existing assertions and lifetime/resource limits remain unchanged.
  The new concrete Root suite and existing real-layout provider suite cover
  the production assembly and native layouts directly.
- Real checked null reads/writes and zero reads retain results and memory-effect
  order. Full release `@lx/test/all @lx/test/runtest` passes with all previous
  assertions, resource limits, policy cases and lifetime checks retained.
- Provenance audit: 318 receipts, 1,642 source hashes, 4,437 products and the
  unchanged 2,995 local contracts. Generated regions are excluded only after
  full source/product authentication and exact rendering.

488 handwritten nonblank production OCaml lines remain: Kernel 236 and Shell
252, with zero handwritten production adapters. Shell is now the largest
remaining handwritten file. No guest image was booted.

Evidence: `build/io-root-generate.log`, `build/io-root-final-production.log`,
`build/io-root-focused-native.log`, `build/io-root-focused-bytecode.log`,
`build/io-root-full-host.log` and `build/io-root-audit.log`.
