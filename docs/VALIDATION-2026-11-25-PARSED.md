# Parsed interpreter assembly in Soma

The next largest handwritten function after the command dispatcher was
`Shell.run_parsed`: 43 nonblank lines wiring expansion, parameter evaluation,
substitution, redirection and mutually recursive execution. Its complete body
now lives in `soma/shell_parsed.soma`, with existing typed capabilities in
`shell_parsed_primitives.definition`. The generated code stays in the original
Shell unit to retain its literal pooling and local capability bindings. The
renderer inserts compiler output mechanically; it contains no shell policy.

Supporting Soma changes were tested and published to the `gradual` default
before committing this consumer:

- `71c5558cf3` adds a separate checked recursive-function boundary. Five
  heterogeneous direct functions share prepared labelled views. Native and
  bytecode regressions preserve optional/partial application, callback and
  borrowed-value identity, exact faults, caller Lwt context and consumed-owner
  Weak stages against ordinary OCaml recursion. Two million calls allocate
  only 96 native / 144 bytecode bytes in the measured observation boundary.
- `35d6ddff81` adds one-time native preparation whose consumer may itself
  produce existing checked entries. The result universe remains independent
  of the preparation program. Native/bytecode tests check one preparation,
  repeated borrowed identity and rejected logical inspection. There is no
  logical execution function. Six old receipts remain byte-for-byte identical;
  the recursive support had separately preserved twelve old receipts.

The prior interpreter used its frozen 65,536-byte allocation headroom exactly.
The new closure assembly exposed that limit. Existing Soma simple-command
state callbacks now use typed direct live-state readers and a typed native
record factory; static capabilities are prepared once. State reads still
occur at callback invocation. No new OCaml shim, compiler runtime shell policy,
new axiom, manual cast, policy bound or relaxed assertion was introduced.
The native diagnostic probe measures a 64,760-byte delta against the original,
within the unchanged 65,536-byte limit. The unchanged bytecode gate also passes.

## Validation

- Both actual public-interpreter executables pass all 6,905 original
  differential comparisons, including primitive fault phases, promise/fault
  identity, cancellation, invocation context, literal aliases and GC/Weak
  stages. The 1 MiB capture allocation gate passes in both backends.
- Real production Lx implementations and interfaces typecheck with the actual
  Guest declarations and interface-only Mirage boundaries.
- The complete release `@lx/test/all @lx/test/runtest` gate passes in
  native and bytecode (`build/parsed-full-host.log`), including all 268 shell
  cases and the unchanged resource, alias, lifetime and cancellation checks.
- The receipt/provenance auditor reports 313 receipts, 1,552 source hashes,
  4,290 products and the same 2,995 local contracts. Both complete generated
  Shell regions must reproduce their authenticated compiler products exactly.
- The private-callback fixture copies the actual generated substitution
  expressions and primitive declarations, with a borrowed expansion view at
  its isolated observer boundary. Frozen bodies/assertions/limits are unchanged;
  complete public interpreter calls independently exercise the full assembly.

565 handwritten nonblank production OCaml lines remain: Kernel 313 and Shell
252, with zero handwritten production adapters. No guest image was booted.

Evidence: `build/parsed-interpreter-tests-9.log`,
`build/parsed-final-production.log`, `build/parsed-final-allocation.log`,
`build/parsed-full-host.log`, and `build/parsed-audit.log`.
