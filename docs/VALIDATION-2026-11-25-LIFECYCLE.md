# Kernel lifecycle and creation assembly in Soma

Kernel was the largest remaining handwritten production OCaml file. Its
complete lifecycle and process/thread creation setup now lives in
`kernel_lifecycle_root.soma`: the futex table, lifecycle effects, wake/exit
operations, shared creation defaults/factory, creation effects and labelled
process/thread functions. This removes 11 handwritten nonblank production
OCaml lines without adding a handwritten production adapter. The existing
public `Creation` module alias is retained outside the generated region.

The root uses already checked policies and recovers native signatures from
those Source interfaces at the type level. It never executes logical entries
to recover their values. The renderer inserts authenticated compiler output
mechanically in the original unit; it contains no lifecycle/creation policy.

Native physical equality uses the existing qualified symbolic-value binding
for `Stdlib.(==)`. Both equality callbacks still compare threads, including
the callback supplied to process exit. Their separate original sites retain
backend-specific identity/sharing. The two table constructors use the already
published defaulted-function binding (`1a3eac1f62`) to preserve `Hashtbl.create`'s
native optional randomization default. No supporting compiler or platform
change was needed for this port.

## Validation

- The complete original group is frozen byte-for-byte. A focused suite compiles
  it and the actual tracked generated expression with typed leaf observers
  delegating to real checked lifecycle and creation providers.
- All eight initialization stages and their injected failure prefixes match
  with exact exception identities. Futex registries are fresh on each setup.
  Mutable tables/counters, wait handles, guest callbacks, cleanup callbacks,
  effects, default stack, creation factory and public operation functions
  retain their borrowed identities.
- Equality and constructor callback identity matrices match within and across
  initialization in native and bytecode. Structurally equal distinct threads
  remain physically different.
- Real process/thread creation preserves parent state, descriptor/signal table
  creation order, publication, explicit/default thread identifiers, guest
  contexts and shared default stack. Failures preserve exact partial state and
  event prefixes. Public labelled functions are the provider-returned functions.
- Real waiter wakes, translated futex keys, vfork wake/clear, thread removal,
  process status, descriptor cleanup, reparenting and notification match. Exit
  faults preserve exact primitive prefixes, intermediate states and caller
  Lwt context.
- Forced collections compare parent lifetimes through partially applied
  creation, constructor primitives, successful return and injected failures.
  Consumed parent objects are released after invocation.
- One thousand instrumented calls match original allocation totals in both
  modes: empty futex wake 1,184,096 native / 1,016,144 bytecode bytes; empty
  vfork release 824,096 / 680,144 bytes; process creation 2,240,528 / 2,384,576
  bytes; thread creation 1,272,096 / 1,368,144 bytes.
- The existing boxed creation fixture retains the exact frozen creation
  assembly with the current checked policies after validating the generated
  production constructor/operations wiring. Its deliberately different
  context/descriptor types cannot instantiate the concrete root safely.
  Its existing assertions, fault/Weak probes and limits are unchanged; the new
  concrete suite independently exercises the full actual production assembly.
- All real production Lx implementations/interfaces typecheck against actual
  Guest declarations and interface-only Mirage boundaries. Full release
  `@lx/test/all @lx/test/runtest` passes with existing assertions and resource
  limits retained.

The authenticated inventory is 322 receipts, 1,706 source hashes, 4,520 products
and the unchanged 2,995 local contracts. 415 handwritten nonblank production
OCaml lines remain: Kernel 205 and Shell 210, with zero handwritten production
adapters. Shell is now the largest remaining file. No guest image was booted
or application restarted.

Evidence: `build/lifecycle-root-extract.log`,
`build/lifecycle-root-focused-final.log`, `build/lifecycle-root-run.log`,
`build/lifecycle-root-production-final.log`, `build/lifecycle-root-full-host.log`
and `build/lifecycle-root-audit.log`.
