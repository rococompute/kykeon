# Source-owned Mem/Stubs record views and aliases, 2026-11-26

Mem/Stubs record equations and Policy/Runtime module aliases are now emitted
entirely by Soma. New typed Source record publications refer to the original
allocator.range and stubs_policy.rule; the compiler's `OCaml Native Record View`
replaces each original external type alias with its complete checked nominal
record equation. It emits that declaration at the original alias position,
without changing logical opaque types, references, value code or branding.
Separate publication-only Sources emit the complete ordinary module-alias
artifacts. Python authenticates/copies whole artifacts and checks expected
endpoints; no record fields are parsed or OCaml declarations formatted.

All original record fields and nominal owners remain. Every existing helper,
entry point, generic signature and callback/owner identity is preserved. No
handwritten production adapter, conversion, wrapper, record copy, executable
boundary eliminator, axiom or native law was introduced. Compiler metadata uses
a separate library object; old serialized descriptor layouts are unchanged.

Importing the original allocator record also imports its existing proof context.
Its already approved Corelib Sint63Axioms.leb_spec therefore appears in the
combined hash report, alongside PrimInt63.int. The original Mem/Stubs allowlists
were not enlarged. Generation authenticates the upstream Source/interface,
requires the full original mandatory proof inventory and every contract/witness
fingerprint to match the upstream receipt, and rejects any assumption outside
the upstream's pre-existing allowlist before composing that receipt's assumptions.
The consumer stores this verified policy snapshot. The independent production
auditor requires it to match the current parent Source/proofs/assumptions/Mli,
checks the parent's original property inventory and allowlist, and separately
validates every parent Source/product hash. This attributes existing checked
dependencies without introducing a new trusted fact or skipping an audit.

Validation completed:

- Soma release @install build; new native/bytecode record-view fixture passes.
  An independent former alias rewrite is applied only in the test to the complete
  original program. Full interfaces match both ways. Nominal fields, retained
  generics, original owner/field/function/promise identity, caller context,
  faults/cancellation, exact call allocation and natural Weak lifetime pass.
  Exact full-unit initialization allocation matches at 66,683,408 bytes native
  and 66,643,456 bytes bytecode per 1,000 test initializations. Wrong ownership,
  dependencies, operand kinds, target, publication kind and duplicates fail;
  the actual native compiler rejects an incompatible record shape. Source/
  whole-product/ABI evidence, entrypoint isolation and stale cleanup pass.
- Existing imported-type-equation and public-record fixtures pass in both
  backends with all API, identity, exact allocation and lifetime assertions.
- Both publication producers and both runtime producers extract with proof
  audits. All three original Mem/Stubs required contract/witness pairs are
  unchanged. Original binding implementations, interface bytes where present,
  and interface presence are unchanged.
- Complete actual Solo5 implementations compile with complete Mli files;
  reciprocal module constraints accept every public record, module, helper,
  function, factory label, callback and generic signature in both directions.
- Complete ML/Mli AST comparison retains every declaration. It permits exactly
  one static record declaration to move and resolves its Policy.range/rule
  manifest through the verified unchanged Policy module alias. With those two
  explicit static differences normalized, the entire ASTs are identical.
  Every runtime declaration and its order remain identical; no code is omitted.
- Existing native/bytecode Mem tests pass 34,782 policy/fault comparisons plus
  375 actual entrypoint/provider comparisons each. Stubs tests pass 160,131
  comparisons each, plus provider alias/tuple ABI, Logs, backend-specific shared
  default output, promises/cancellation and natural Weak lifetime checks.
- Twenty real-extraction rejection gates preserve all previous products and
  receipts: missing views, wrong targets, corrupt product/ABI evidence, stale
  upstream Source, changed/missing original policy proofs, unapproved policy
  assumptions, and stale/corrupt alias publication artifacts for both modules.
- All eight existing public-endpoint rejection gates still pass. Removing a
  Public Record command now leaves the independent Record View command in place,
  so the gate continues to test exactly the missing endpoint assembly. The
  upstream-interface expectation reflects the stronger whole-policy auth check.
- Twenty-four independent auditor rejection checks, plus four unrelated-producer
  checks, reject missing/stale dependency snapshots, proof/interface/Source drift,
  missing parent proofs and unapproved parent assumptions.
- Make rules and generation entrypoints include both new producers and all
  Source/expectation/definition dependencies. New rendered artifacts are ignored.
  No guest image was built, installed, restarted or run.

Ignored evidence: build/mem-stubs-records-* and .coordination/extraction-record-
views-* logs. Full original products/receipts are in build/mem-stubs-records-before.
The compiler capability is documented in sibling Soma's
`doc/native-extraction-record-views.md`.

Active production emission falls from 80 Python implementation-block lines ->
23 OCaml declaration lines to 47 -> 13 across five groups. Tar aliases/signatures
(4 OCaml lines) are the largest next target. Dormant bootstrap strings and
comment/banner ownership still require review; the overall goal is incomplete.
