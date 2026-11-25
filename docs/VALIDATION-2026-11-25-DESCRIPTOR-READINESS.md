# Kernel descriptor and readiness initialization in Soma

Kernel was the largest remaining handwritten production file (157 nonblank
lines, versus Shell's 129). `kernel_descriptor_readiness_root.soma` now assembles
its registers, live descriptor access, close provider, descriptor API, shared
mapping storage and helpers, readiness operations, waiting effects, ABI helpers
and terminal writer. The port removes 34 handwritten nonblank production OCaml
lines. Existing pure module aliases and the exact generic public `wait_until`
wrapper remain outside the generated region; its result type is not narrowed.

The frozen original group is byte-for-byte the complete region beginning with
`let reg, set_reg` and ending with the `tty_write` binding in `ad6afe5`
(the following blank separator is excluded). The renderer
inserts only authenticated compiler products in Kernel's original compilation
unit. There is no new handwritten production adapter or policy implementation,
no new axiom, unsafe source cast, limit or local contract.

The prerequisite Soma change `f95f65d08c` adds a checked closed ignored-input
assertion function factory. It was tested, merged and pushed to `gradual` before
publishing this port. This preserves the descriptor fallback's original
`fun _ -> assert false`, including its location, native argument/result types,
closed function sharing and fresh synchronous failures. The old unit-only
assertion command keeps its rejection contract; 20 cold-cache original
assertion products/hash reports and nine existing callable products/hash
reports are byte-identical between the previous compiler and this revision.
Native/bytecode factory, failure, 64MiB ignored-input and Weak ownership tests
pass. Existing assertion, closed-factory, bound-function, defaulted-function
and record-alias regressions also pass. The canonical compiler was rebuilt and
the new feature suite passed again there.

## Validation

- The complete actual tracked generated root and the frozen original compile
  beside one another with typed test-only leaf observers and real providers.
  All six construction stages, injected fault prefixes and exception identities
  match. Inputs, descriptor helpers, live field accessor, returned dictionaries
  and independently owned shared tables retain their identities.
- Descriptor installation/allocation defaults and explicit labels, argument
  overrides, replacement of the process's live descriptor table, close-on-exec
  filtering and close behavior agree. Live shared ranges, lookup and mirrored
  guest writes agree before and after replacing stored ranges.
- Readiness covers regular/directory/terminal/character objects, pipes and
  socket pairs, events, timers, stream/datagram sockets and epoll. It rereads
  mutable fields. Polling, masks, generations and edge reports match.
  One thousand readiness calls allocate exactly the same bytes:
  native 1,248,096 and bytecode 1,024,144 for both original and generated roots.
- Waiting retains arbitrary borrowed byte/function results, dead/signal/deadline
  outcomes, synchronous condition failures, live signal masks, pending condition
  wakeups, cancellation and payload release. Closed deliverable and terminal
  writer function identity/sharing match across setup in both backends.
- All three assertion file/line/column payloads are unchanged: `kernel.ml`
  87:15, 87:40 and 89:66. Their sharing matrices within/across setups agree.
- Existing readiness/flow fixtures copy the actual compiled constructor
  expressions and typed native getters. Only generated erasure casts are
  removed, so OCaml checks their identical concrete native ABI. Older wait and
  small-helper fixtures have unrelated nominal model types: they first validate
  concrete production getters and complete construction applications, then
  retain their existing generic helper applications. The new full-root suite
  independently exercises the concrete production expression.
- Full release `@lx/test/all @lx/test/runtest` passes with existing assertions
  and resource limits retained, including 30,838 readiness checks and 10,109
  wait/futex comparisons per backend, plus flow, cancellation, natural Weak
  collection and million-waiter stress coverage.
- All 1,089 real production Lx implementations/interfaces typecheck using the
  actual Guest declarations and interface-only Mirage dependencies. No guest
  was booted or application restarted.

The authenticated inventory is 326 receipts, 1,853 source hashes, 4,648 products
(2,216 unique) and the unchanged 2,995 local contracts. Handwritten nonblank
production OCaml remaining: Kernel 123 and Shell 129, total 252; zero handwritten
production adapters. Shell is now the largest remaining file.

Evidence: `build/descriptor-readiness-root-extract.log`,
`build/descriptor-readiness-root-production.log`,
`build/descriptor-readiness-root-focused.log`,
`build/descriptor-readiness-root-full-host-final.log` and
`build/descriptor-readiness-root-audit.log`. Soma evidence includes
`/tmp/soma-ignored-assertion-test.log`,
`/tmp/soma-ignored-assertion-regressions.log`,
`/tmp/soma-ignored-assertion-canonical-build.log`,
`/tmp/soma-ignored-assertion-canonical-test.log`,
`/tmp/soma-unit-assertion-cold.w3zrxzmh/receipt.json` and
`/tmp/soma-bound-boolean-compat.3rhxcqr9/receipt.json`.
