# Kernel syscall routing assembled in Soma

The largest remaining handwritten Kernel wiring expression was the syscall
routing table. Its 31 capabilities and the public partially applied dispatcher
now come from `soma/kernel_routing_root.soma`. All policy stays in the existing
checked syscall/provider modules. The tracked Kernel region is mechanically
embedded compiler output; the tuple export adds no handwritten OCaml adapter.

## Supporting compiler capability

Soma default `gradual` received `b92037cec6` before the Kernel integration:

- `OCaml Native Record Alias` shares an existing checked immutable record,
  including ordinary type parameters, with an exact native type equation.
  The syscall routes have fourteen type parameters. Generated ABI checks reject
  missing, extra, reordered, mistyped or mutable fields. Dependent/proof,
  value-indexed, recursive and polymorphic-field shapes are rejected.
- Source constructors, projections and matches use the native record directly.
  Native/bytecode tests check borrowed record/field/callback/result identities,
  exact faults, original allocation and consumed-record/payload Weak phases.
  Callback tests preserve partial application, caller Lwt context, exact
  promise identity and cancellation. Singleton and nested-arrow records pass.
- Ordinary type aliases retain registered native representations. Foreign
  definitions may contain checked type-only helpers; runtime implementations
  remain rejected. The Root metadata recovers its argument/result types from
  the existing checked provider signature. It does not evaluate or unwrap a
  logical entry value, and introduces no new axiom or manual cast.
- Seven existing Kykeon receipts reproduce byte-for-byte. Existing native
  enum/variant/callable/group/preparation tests and legacy OCaml import tests
  pass. Pure record exercises remain assumption-free; the separate native
  program exercise uses only the existing primitive Int63 carrier.

## Validation

- Real production Lx implementations and interfaces typecheck, including the
  actual fourteen-parameter routing record and Guest declarations.
- A focused fixture copies the actual generated routing expression from the
  tracked Kernel unit. The frozen native wiring supplies the comparison.
  Typed leaf observers check every one of the 31 argument identities, the
  returned record and the direct partially applied dispatcher. Both backends
  preserve initialization faults, quiet partial application, return phases,
  exact promise/fault/cancellation and invocation-time Lwt scope.
- Ten thousand public dispatcher calls match the original allocation exactly:
  2,160,216 bytes native and 2,320,264 bytes bytecode in the instrumented fixture.
- Full release `@lx/test/all @lx/test/runtest` passes, retaining all existing
  assertions, resource limits, alias and lifetime observations and shell cases.
- The auditor checks 314 registered receipts, 1,569 source hashes, 4,315 products
  and the same 2,995 local contracts. It excludes the Kernel region only after
  verifying its complete source/product provenance and reproducing its text.

554 handwritten nonblank production OCaml lines remain: Kernel 302 and Shell
252, with zero handwritten production adapters. This checkpoint removes 11
handwritten lines. No guest image was booted.

Evidence: `build/routing-root-production.log`,
`build/routing-root-focused-tests.log`, `build/routing-root-full-host.log`,
`build/routing-root-audit.log`, and `/tmp/soma-record-alias-final-receipts.log`.
