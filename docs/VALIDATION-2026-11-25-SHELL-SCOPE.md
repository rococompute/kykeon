# Shell scope assembly in Soma

Shell was the largest remaining handwritten production file. The complete
scope setup now lives in `shell_scope_root.soma`: canonical data, native
intrinsics, environment effects, the path factory and its live callbacks, and
source effects. This replaces 19 handwritten nonblank production OCaml lines
without introducing a handwritten production OCaml adapter.

The renderer embeds only authenticated compiler output in Shell's original
compilation unit. Each canonical literal keeps its native site; duplicate
`OLDPWD` values retain backend-specific aliases, and newline/NUL bytes retain
exact values. Environment and source providers still prepare on each fully
applied public call. `Native.opaque` keeps the returned-function boundary of
those providers: ordinary extraction otherwise flattens the application and
adds native currying allocations. Source explicitly retains the original
read-path/path/provider evaluation order.

## Soma prerequisites

Soma `1a3eac1f62` was merged and pushed to default `gradual` before this port
used its two generic capabilities:

- Deferred native field getters capture only their owner and read its current
  field chain on invocation. They replace the original environment/directory
  thunks with the same capture size and live reads.
- Named defaulted functions use checked callable schemas to preserve required
  labels and native optional defaults. The lookup adapter remains closed, so
  native sharing and bytecode creation phases match the original callback.

Both features have independent native/bytecode tests covering exact original
allocations, live fields, borrowed values/functions/promises, synchronous
faults, context, cancellation and Weak lifetimes. Malformed declarations are
rejected, native field/result/schema mismatches fail for the intended typed
boundary errors, and same-type field/symbol changes invalidate semantic and
native ABI hashes. Existing closed-factory, assertion, callable-function,
record/variant-alias, literal and contract tests pass. Nine retained cold-cache
products/hash reports are byte-identical. The canonical compiler is built and
its new suites pass. No new logical evaluator, axiom or runtime bridge was
introduced; the separate experimental entry-scope prototype is unused.

## Kykeon validation

The original complete group is frozen byte-for-byte. A focused suite compiles
that group and the actual tracked generated expression with typed leaf
observers around the existing real providers. Checks include initialization
and per-call stage/failure prefixes, exact injected exceptions, all canonical
values and their alias matrix, borrowed native/root/command/script identities,
closed lookup sharing across initialization, current state and position
reads, and published state mutations.

One thousand instrumented factory calls allocate exactly the original totals:
environment 2,192,096 native / 2,176,144 bytecode bytes; path 152,096 / 152,144
bytes; source 1,888,096 / 1,928,144 bytes. These totals include identical test
observers and the existing checked providers.

The command-envelope extractor now copies the actual complete scope root,
observing its native field reads and lookup just as it observed the old path
initializer. No path policy is reconstructed. Existing public scope suites
compile the entire actual Shell unit and retain their behavioral assertions,
resource limits, canonical mutation/alias probes and owner-lifetime checks.
The final production Lx typecheck passes against real Guest declarations and
interface-only Mirage boundaries. Full release `@lx/test/all @lx/test/runtest`
passes with all existing assertions and resource limits retained.

The authenticated inventory is 321 receipts, 1,691 source hashes, 4,502 products
and the unchanged 2,995 local contracts. 426 handwritten nonblank production
OCaml lines remain: Kernel 216 and Shell 210, with zero handwritten production
adapters. No guest image was booted or application restarted.

Evidence: `build/shell-scope-root-extract.log`,
`build/shell-scope-root-focused.log`, `build/shell-scope-root-run.log`,
`build/shell-scope-root-production-final.log`,
`build/shell-scope-root-full-host.log` and `build/shell-scope-root-audit.log`.
Soma evidence is retained in `/tmp/soma-deferred-test-final.log`,
`/tmp/soma-defaulted-test-final.log`, `/tmp/soma-scope-regressions.log`,
`/tmp/soma-scope-contracts-final.log`, `/tmp/soma-scope-canonical-tests.log` and
the receipt located through `/tmp/soma-scope-boundaries-compat-location`.
