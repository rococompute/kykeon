# Whole catalog declarations from Soma

`shell_catalog.soma` now requests a complete `OCaml Native Literal Declaration`
for each of `builtins` and `shell_builtins`. The real compiler printer emits the
entire original binding and signature as authenticated declaration artifacts.
Python copies each whole artifact into the existing Shell region. It no longer
constructs `let` headers or slices expressions for production output.

The compiler permits only closed native constant syntax with self-contained
native signatures. It preserves generic empty containers. It rejects functions,
global/runtime dependencies, unrelated owners, duplicates, erased/ambiguous
declarations and nominal signature dependencies needing other declarations.
Separate metadata leaves existing descriptor layouts intact. Source, owner
contract, original symbol, allocated name, both artifacts, full fresh ML/Mli and
native ABI identity are authenticated. Imported entrypoints do not inherit a
different main's publications; stale matching products are cleaned.

The generator also stops adding Python comment banners to the standalone
catalog implementation/interface, so their bytes match whole compiler products.
There is no new runtime module, imported constant pool, runtime list builder,
converter, adapter, logical axiom or native law.

Validation:

- Soma release `@install` build passed. The new fixture passed native and
  bytecode: complete original ML/Mli bytes unchanged; each whole declaration
  and the complete receiving-unit AST identical to the independent original
  declaration oracle; reciprocal full APIs; unrestricted generic empty lists;
  pairs/options/characters/escaped strings; original same-unit string sharing
  and static list identity. Factory allocation matched exactly at 64,096 native
  and 96,144 bytecode bytes per 1,000 applications; call allocation and natural
  Weak retention/release phases also matched.
- Typed owner/dependency/duplicate and runtime/global/nominal-signature
  rejection passed. The Source extraction-mapping probe confirmed Soma installs
  its canonical mappings before printing: an attempted `false -> true` override
  still publishes the actual closed `false` declaration. Source, artifacts,
  complete inputs, ABI and owner-contract authentication, owner fingerprint
  sensitivity, import isolation and stale-file cleanup passed.
- Existing canonical-include and publication-frame fixtures passed in native
  and bytecode during integration.
- Actual catalog extraction retained all 14 original mandatory theorem
  contract/witness fingerprints and the empty assumption inventory. Standalone
  catalog ML/Mli stayed byte-identical after removal of their Python banners.
  The complete tracked `Shell.ml` stayed byte-identical, including both
  declaration regions and every byte outside them.
- `soma/test-catalog-literal-declarations.py`: ten real-extraction rejection
  cases passed for missing/incomplete inventory and corrupted Source, binding,
  signature, raw implementation/interface, identity, owner contract and ABI.
  Prior products remained unchanged and no receipt was published on rejection.
- All original renderer assertions passed, with artifact coverage expanded.
  Seven test methods include ten additional rehashed-corruption scenarios for
  changed values, extra executable code, names, signatures, complete inputs,
  identity, owner contract, filename escape, inventory and malformed metadata.
- The unchanged full-Shell `shell_catalog_test` passed 14,438 checks in each of
  native and bytecode. These cover all 75/41 ordered names, complete literal and
  list-suffix alias matrices, backend-specific cross-Scope literal mutation,
  real full-Shell functor reloads and unsafe tail mutations, static suffix Weak
  retention, Bootlayout and borrowed names, compgen/type/which/command-v,
  exec-simple and consumer mutation effects. No oracle or assertion was reduced.
- Production ownership audit passed: 378 receipts, 2,387 Source hashes, 5,873
  products and 3,055 local contracts; zero unowned nonblank production OCaml
  lines in five tracked files and zero tracked adapters. Receipt coverage does
  not establish Soma-only generation.

The measured active remainder is four nonblank Python emitter-block lines
producing two OCaml declarations, the Glob policy aliases. Dormant bootstrap
emitters and comment/banner ownership still need cleanup. The full objective
remains incomplete. No guest image build, install, restart or market change
was performed.
