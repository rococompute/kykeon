# Kernel syscall effect assembly in Soma

Kernel was the largest remaining handwritten production file (205 nonblank
lines). The complete event, signal, network, process-call, signal-call, futex
and system-service assembly now lives in `kernel_syscall_effects_root.soma`.
This removes 48 handwritten nonblank production OCaml lines, using the existing
checked policies and published Soma capabilities. No handwritten production
adapter, policy runtime, axiom or local contract is added.

The Source recovers native signatures from the checked providers, borrows the
live resources, and returns their factories and operation functions directly.
The optional public event/process APIs retain their provider-returned labelled
functions. The generic `ret` function and public module aliases remain outside
the compiled region. The wait function keeps its original polymorphic result
API: its unit and process-result instantiations are separately typed inputs.

Socket runners retain their distinct read/write type instantiations. The
returned native callback handles are borrowed through typed identity bindings,
preserving function identity without a handwritten cast or wrapper. Logging
partials are prepared in the original right-to-left argument order. Native
opaque identity boundaries preserve their preparation/arity. The network
assertion's closed factory runs at the original full-construction point and
retains `kernel.ml:7457:47`. Unsupported syscall tables remain fresh per setup.
The renderer inserts authenticated compiler output in Kernel's original unit.

## Validation

- The whole original group is frozen byte-for-byte from `d51e7b8`.
  Focused native/bytecode suites compile it beside the actual tracked generated
  expression with typed leaf observers delegating to the real providers.
- All 17 original initialization stages, and an injected failure at each stage,
  have identical prefixes and exact exception identities. More than 100 native
  inputs retain their borrowed identities. Prepared signal/address functions,
  every returned effect factory, the unsupported table and syscall loggers
  are returned directly. Closed assertion callback sharing across setups and
  the original file/line/column match in both modes.
- Concrete system-service checks cover clocks/time/sleep, affinity, uname,
  limits, usage, times, sysinfo, RNG and yield. Every observed primitive fault
  preserves invocation/promise phase, exact exception, prior memory effects
  and Lwt context. Pending waits propagate cancellation and match the original
  process/thread/argument Weak lifetimes; all are released after cancellation.
- Real futex operations retain table/list/wakeup and interrupt identities,
  physical thread equality, settled promises and live mutations. Real network
  factories observe the original owner and use its object read/write functions.
- Event object creation/flags/default path, descriptor installation/cloexec and
  borrowed lookup agree. Process labelled factories return real process/thread
  IDs. Signal-pending syscalls, IPv4 socket-address round trips and diagnostic
  rendering have identical results, ordered effects and memory state.
- One thousand factory calls match allocation totals exactly (native/bytecode
  bytes): events 752,096/704,144; process calls 432,096/448,144; signal calls
  752,096/760,144; futexes 296,096/288,144; system services 936,096/304,144.
- The older boxed system/futex fixtures cannot instantiate a root whose actual
  native thread/wakeup types differ from their models. Their extractors now
  validate every concrete compiled getter target, preparation and complete
  service application, then retain the exact frozen applications around the
  current checked generic providers. The envelope fixture similarly validates
  both compiled logger preparations before retaining its frozen logger model.
  Assertions, probes and resource limits are unchanged. The full actual root
  is covered independently by the concrete suite above.
- Existing wait/futex and system regressions pass in native and bytecode,
  including extreme values, large-input limits, Weak lifetimes, interruptions,
  contexts and promise/cancellation identities. All real production Lx sources
  typecheck against actual Guest declarations and interface-only Mirage
  boundaries. Full release `@lx/test/all @lx/test/runtest` passes.

The authenticated inventory is 324 receipts, 1,761 source hashes, 4,590 products
(2,197 unique) and the unchanged 2,995 local contracts. There are 335 handwritten
nonblank production OCaml lines remaining: Shell 178 and Kernel 157, with zero
handwritten production adapters. Shell is now the largest remaining file.
No guest image was booted or application restarted.

Evidence: `build/syscall-effects-root-extract.log`,
`build/syscall-effects-root-production.log`,
`build/syscall-effects-root-focused-build.log`,
`build/syscall-effects-root-focused-run.log`,
`build/syscall-effects-root-boxed-build.log`,
`build/syscall-effects-root-boxed-run.log`,
`build/syscall-effects-root-full-host-final.log` and
`build/syscall-effects-root-audit.log`. The initial full-host log records the
obsolete envelope extractor anchor; the final full gate completed with exit 0.
