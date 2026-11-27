# Mem/Stubs public field ownership, 2026-11-26

Soma's checked `OCaml Native Public Record` command now publishes the 15 Mem
and 18 Stubs endpoint bindings and their signatures. Python authenticates the
whole compiler assembly and checks the complete expected endpoint inventory;
it no longer constructs their OCaml `let` or `val` declarations. The original
flat program, all existing helpers/record fields/types, original initialization
and field objects are retained. The Policy/Runtime aliases and nominal record
equations still come from Python and remain explicitly in the inventory.

Compiler changes are documented in `soma/doc/native-public-record-fields.md`
in the sibling Soma repository. The new metadata is separate from existing
serialized objects and changes only the selected public producer's identity.
It adds no axioms, trusted native laws or logical executable-value eliminator.

Validation completed:

- Soma release `@install` build; native/bytecode public-record fixture passed.
  An independent old emitter is applied only inside the test to the complete
  unmodified compiler program. Complete interfaces match in both directions,
  including optional labels and existing generic helpers. Original field,
  callback, owner and promise identities, caller context, synchronous faults,
  cancellation, one initialization and natural Weak ownership are checked.
  Complete unit initialization allocations match exactly: 1,050,283,776 bytes
  native and 1,050,139,824 bytes bytecode per 1,000 initializations (including
  the test's 1 MiB owner each time).
- Rejection checks cover wrong owner/dependency/projection, invalid/duplicate
  names, erased proof fields, hidden higher-rank fields, parameterized or
  singleton/erased representations and extracted-name collisions. Source and
  whole program/interface/bindings hashes are checked. Renaming a publication
  changes the main contract with byte-identical raw runtime programs; imported
  non-owner entrypoints do not publish it. Stale assembly cleanup passes.
- Existing public-assembly and imported-type-equation fixtures pass in native
  and bytecode, including their full APIs, allocation and lifetime checks.
- Actual production Mem and Stubs extraction passes the existing proof and
  assumptions audit. All three original required proof contract/witness pairs
  and assumptions are unchanged.
- Complete before/after production ML **and Mli** syntax trees are identical,
  with no omitted declarations or AST normalizations. Only comments, spacing
  and redundant parentheses differ.
- Full actual Solo5 Mem and Stubs APIs compile in both directions, including
  every public type/record field/function/argument label and generic helper.
- Existing frozen runtime suites pass in both backends: 34,782 Mem comparisons
  plus 375 actual entrypoint/provider comparisons, and 160,131 Stubs comparisons
  plus public provider aliases, flat tuple ABI, Logs behavior, backend-specific
  shared default output, promises/cancellation and natural Weak lifetimes.
- `soma/test-public-record-exports.py` runs eight real-extraction rejection gates:
  missing assembly, missing endpoint, corrupt upstream interface and corrupt
  assembly digest for each producer. Every rejection leaves all prior product
  bytes untouched and publishes no receipt. Its test-only shim changes metadata
  after real compilation and emits no OCaml.

Ignored local evidence is under `build/public-record*` and the sibling
`.coordination/public-record*` logs. The active production remainder is now
104 nonblank Python implementation-block lines -> 53 OCaml declaration lines,
down from 103 -> 130. Extra inventory validation accounts for the one additional
Python line. Both implementation and interface declarations count separately.
Dormant bootstrap strings and comment/banner ownership remain separate final
cleanup work; this is not a claim that the Soma-only objective is complete.

No guest image was built, installed, restarted or run as part of this migration.
