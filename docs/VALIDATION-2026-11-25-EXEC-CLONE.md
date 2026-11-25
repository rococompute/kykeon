# Kernel exec/clone root in Soma

`kernel_exec_clone_root.soma` replaces the complete exec/clone effects assembly
and the public `do_execve`/`do_clone` wiring in Kernel, the largest remaining
handwritten OCaml file. This removes 17 handwritten nonblank production lines.
The existing exec, ELF, clone, descriptor, provider and logging implementations
remain checked Soma. No handwritten production OCaml adapter or compiler/runtime
capability was introduced.

The source prepares the ELF providers and warning callback before exec effects,
then prepares clone effects and its public launcher. The public clone entry is
the original direct partially applied launch function. The source preserves
explicit parent/thread/COW labels and omission of optional arguments. In
particular, it expresses OCaml's implicit `Mem.alloc` optional-alignment
conversion as a Soma function, with `align = None` at each full call. The
clone descriptor callback constructs the copy action before evaluating the
target's live descriptor effects, matching original right-to-left application
order. Native declarations reuse checked signatures and are typechecked against
real production modules. The renderer inserts only actual compiler output in
Kernel's original compilation unit.

## Validation

- All real production Lx implementations/interfaces typecheck with the actual
  Guest declarations and interface-only Mirage boundaries.
- Native and bytecode fixtures extract the actual tracked generated expression
  and compare it with the frozen complete original group, delegating through
  typed leaf observers to existing checked providers.
- All five initialization stages preserve original order and exact injected
  exception identities. Tests preserve effect inputs, register constants,
  provider tuple members, warning callbacks, effect objects and direct public
  launcher identity. Partial exec calls remain lazy.
- Public entries preserve borrowed thread/path/argv/environment arguments,
  extreme clone words, exact ready/pending/rejected promises, synchronous
  exceptions, cancellation and invocation-time Lwt context. The scope callback
  borrows its original continuation, supplies no translation and retains exact
  promises/exceptions/context.
- Thread callbacks preserve optional identifiers and borrowed process/context;
  process callbacks supply the labelled parent; COW callbacks preserve labelled
  parent and direct result. Descriptor callbacks preserve action-before-effects
  evaluation, action/effect identities and failures. Actual descriptor copies
  retain the original object, copied close-on-exec flag, fresh descriptor record
  and reference-count increment. Allocator calls omit alignment and retain
  extreme lengths/results and exact failures.
- Forced collections compare original/generated consumed-owner Weak phases
  during thread/process/COW/descriptor callbacks and descriptor Weak phases
  during copy construction/effects/interpretation. Consumed values are released
  after return.
- Ten thousand calls match original allocations exactly for all eight paths:
  exec, clone, scope, thread, process, descriptor, COW and allocation, in both
  native and bytecode. Totals include identical typed leaf instrumentation.
- Full release `@lx/test/all @lx/test/runtest` passes with original assertions,
  resource limits, policy cases and existing lifetime checks retained.
- The provenance audit authenticates 317 registered receipts, 1,621 source hashes,
  4,414 products and the unchanged 2,995 local contracts before excluding any
  generated regions from the handwritten count.

511 handwritten nonblank production OCaml lines remain: Kernel 259 and Shell
252, with zero handwritten production adapters. No guest image was booted.

Evidence: `build/exec-clone-root-generate.log`,
`build/exec-clone-root-production.log`, `build/exec-clone-root-focused-native.log`,
`build/exec-clone-root-focused-bytecode.log`, `build/exec-clone-root-full-host.log`
and `build/exec-clone-root-audit.log`.
