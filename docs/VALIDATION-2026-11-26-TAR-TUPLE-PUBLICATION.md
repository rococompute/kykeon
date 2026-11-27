# Source-owned Tar tuple publication, 2026-11-26

Tar now publishes octal/cstr/pax through the checked Source command
`OCaml Native Public Projection main From fields As "(octal, cstr, pax)"`.
Soma emits a complete flat program/interface and the direct tuple destructuring
binding with derived signatures. Python authenticates the whole assembly and
checks the complete expected endpoint inventory; it constructs no declaration.
The original tuple is not recomputed/copied and its function members are not
wrapped. No main tuple, Checked frame, constructor, new initialization, adapter,
axiom or native law was added. All original helpers and generic APIs remain.

The compiler reuses its checked structural export-pattern validator, now with
an optional leaf check that existing callers leave unchanged. The new command
requires every tuple leaf (including skipped members) to have a monomorphic
runtime representation. Erased proof/type leaves and hidden higher-rank leaves
fail. Metadata is a separate library object; old serialized layouts/identities
are unchanged. Actual receiver names come from fresh extraction. The existing
complete assembly envelope binds Source, raw ML/Mli/bindings, layout and owner
contract. Public name collisions and imported entrypoint leakage are rejected.

Validation:

- Soma release @install and the new native/bytecode projection fixture pass.
  An independent original emitter is appended only inside the fixture to the
  complete baseline program. Reciprocal full APIs, flat/nested pairs/triples,
  original members/function/owner/promise identity, optional labels, generics,
  caller context, exact faults/cancellation, exact unit/call allocation and
  natural Weak ownership pass. Full-unit initialization allocations match at
  66,515,592 bytes native / 66,603,640 bytes bytecode per 1,000 test units.
  Wrong owners/dependencies/arity/patterns, duplicate/colliding names and erased/
  polymorphic skipped fields fail. Source/product evidence, name-sensitive
  identity with unchanged raw programs, import isolation and stale cleanup pass.
- Existing public-record and public-application fixtures pass in both backends,
  retaining original API/identity/label/context/fault/cancel/allocation/Weak gates.
- Actual Tar extraction passes with its original required proof contract/witness
  and assumptions unchanged. Every original product except facade ML/Mli and
  native ABI manifest is byte-identical. New complete assembly artifacts are
  captured; no new runtime compilation unit is introduced.
- The entire implementation AST is identical without omitted declarations or
  normalization. The complete interface AST differs only in octal's result
  spelling, Uint63.t versus int. The unchanged authenticated uint63.ml defines
  `type t = int`; comparison canonicalizes exactly that one occurrence within
  octal's signature and retains every declaration. Both actual Solo5 complete
  implementations compile with full interfaces, and reciprocal whole-module
  API constraints pass.
- Native/bytecode frozen suites each pass 141,881 Tar field/result/effect/fault
  comparisons, 8,688 load/state/order/fault/cancellation comparisons and five
  pending/cancelled device/header Weak lifetime comparisons. Public tests retain
  raw field aliases/string borrowing, live disk ranges, exact read phases and
  saved callback context. Existing assertions/oracles are unchanged.
- Seven real-extraction rejection gates cover missing projection, skipped/missing
  public member, corrupt Source/output/program/layout hashes and owner contract.
  Every failure preserves all previous products and publishes no receipt. The
  test-only shim changes metadata after actual compilation and emits no OCaml.

Compiler documentation is in sibling Soma's
`doc/native-public-tuple-projections.md`. Ignored evidence lives in
build/tar-publication-* and .coordination/public-tuple-*; original complete
products/receipt are backed up in build/tar-publication-before.

Active production emission falls from 47 Python implementation-block lines ->
13 OCaml declaration lines to 43 -> 9 across four groups. The kernel bind wrapper
(3 OCaml lines) is largest next. Dormant bootstrap strings and comment/banner
ownership remain separate cleanup work; the full objective is incomplete.
No guest image was built, installed, restarted or run during this migration.
