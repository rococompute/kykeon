# Kernel thread-loop root in Soma

`kernel_runtime_root.soma` now assembles the thread-loop configuration, its
nineteen runtime inputs and the public `run`/`spawn_thread` entries. This removes
12 handwritten production OCaml lines. The implementation uses the existing
checked runtime, provider and logging modules; there is no new OCaml adapter
or new compiler capability at this checkpoint.

The native declarations recover their types from existing checked signatures.
The page callback explicitly discards the existing `hvm_page` result in Soma.
Callback preparation follows the original OCaml argument evaluation order:
console, signal, block, result, error, then effects and the two runners. Explicit
runner bindings preserve the original run-before-spawn preparation order.
The compiler output is rendered mechanically in the original Kernel unit.

## Validation

- Real production Lx implementations and interfaces typecheck with the actual
  Guest declarations and interface-only Mirage device boundaries.
- Native and bytecode fixtures copy the actual tracked generated expression
  and compare it to the frozen original wiring. Typed leaf observations verify
  configuration words, runtime inputs, prepared logging callbacks and the
  borrowed configuration/effects objects and direct public runner functions.
- All nine preparation stages retain their original order and exact injected
  exception identities. Page calls preserve the owner/address, discard extreme
  native results, propagate exact failures, match consumed-owner Weak phases
  and release the consumed owner after return.
- Runner tests retain invocation-time Lwt context, exact immediate/pending/
  rejected promise and synchronous exception identities, and cancellation.
  The actual checked runtime and spawner also run against a stopped thread.
- Ten thousand public runner calls match the original allocation exactly:
  224 bytes native and 272 bytes bytecode in the focused observation boundary.
- Full release `@lx/test/all @lx/test/runtest` passes with existing assertions,
  resource limits, original syscall/shell cases and lifetime checks retained.
- The provenance auditor checks 315 registered receipts, 1,581 source hashes,
  4,333 products and the same 2,995 local contracts. Generated regions are
  excluded only after complete source/product authentication and exact render.

542 handwritten nonblank production OCaml lines remain: Kernel 290 and Shell
252, with zero handwritten production adapters. No guest image was booted.

Evidence: `build/runtime-root-final-production.log`,
`build/runtime-root-focused-tests.log`, `build/runtime-root-full-host.log`,
and `build/runtime-root-audit.log`.
