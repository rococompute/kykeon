# Kernel source and first-class logger owned by Soma

The last executable handwritten production group was Kernel's `src` creation
and first-class `Log` module unpack. Two checked Source roots now own these
initializers, reducing the authenticated handwritten count from 78 to 76
nonblank lines. The remaining inventory consists only of retained explanatory
comments and two `open Lwt.Infix` directives. Those lines still count; the
rewrite is not yet marked complete.

The existing native type-path declaration rejects `(module Logs.LOG)`. Soma
prerequisite `4d487f552d` adds
`OCaml Native Packed Module Type logger := "Logs.LOG"`. A strictly validated
named signature path is used to construct the package type internally. The
existing native handle/type machinery supplies logical opacity and ABI/hash
ownership without a new axiom, logical native evaluator, cast, runtime
representation or arbitrary expression/type escape. Invalid/applied/constrained
signature expressions are rejected, and missing signatures fail host
compilation. Existing type declarations retain their previous output.

The prerequisite passed native and bytecode package identity, complete abstract
signature unpacking, polymorphic members, mutable state, exception identities,
exact faults/promises/context/cancellation, natural Weak ownership and
constructor allocation tests. Nine preceding compiler fixtures pass, and 27
old products plus the complete contract hash report remain byte-for-byte equal
in independent cold extraction. Canonical build/test passed; the prerequisite
was pushed to Soma's default branch before this Kykeon publication.

The source root performs the original `Logs.Src.create` call using the same
name/documentation strings and publishes `src`. Only then does the second
root borrow that public source, call the actual `Logs.src_log`, and expose the
complete typed package through `module Log = (val Checked.body)`. This retains
the original publication boundary instead of constructing both values before
publishing either. No handwritten production OCaml or adapter was added.
The renderer inserts only authenticated compiler output and typed field/module
projections at the original location. Restoring the frozen `998ac88` snippet
restores the entire preceding Kernel file byte-for-byte.

The permanent fixture extracts the actual complete generated region and the
exact frozen source. Typed observers delegate to the real Logs constructors.
An observer inserted immediately after the actual public `src` declaration
requires publication before the logger factory runs. It also verifies exact
construction/fault prefixes and caller context, the actual source and every
public package member (`msg`, `app`, `err`, `warn`, `info`, `debug`), name/doc
literal identity matrices, source/package freshness, and original natural
ownership: retaining only the source does not retain its logger package.
A real reporter receives the same five log records. Across 10,000 public
`Log.info` calls, allocation is exactly equal before/after: 160,096 bytes native
and 400,144 bytes bytecode. The test does not claim equality of the extra
compiler/runtime setup allocation of the two checked modules.

All 1,122 actual production implementation/interface files typecheck with real
Guest and interface-only Mirage dependencies. Full release
`@lx/test/all @lx/test/runtest` passes with preceding assertions, frozen
implementations and resource limits retained. The canonical published compiler
reproduces both complete phase receipts and every product hash byte-for-byte.
The audit validates 364 receipts, 2,194 source hashes, 5,323 products (2,502 unique
compiler products) and all 3,003 preceding local contracts. No guest was booted
or application restarted.

Evidence: `build/{kernel_log_source_root,kernel_logger_root}-extract.log`,
`build/logger-final-focused-results.log`, `build/logger-final-production.log`,
`build/logger-full-host.log`, `build/logger-candidate-receipts.json`, and
`build/{kernel_log_source_root,kernel_logger_root}-canonical-extract.log`.
Compiler evidence is in the workspace's
`.coordination/native-packed-module-{build,focused,regressions-a,regressions-b,
cold-compat,canonical-build,canonical-test}.log` files.
