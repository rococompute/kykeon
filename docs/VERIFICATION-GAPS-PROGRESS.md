# GAPS.md implementation status

The objective remains to close **all** requirements in [GAPS.md](../GAPS.md),
including changes needed in Soma, Solo5 and Pantheon. This table preserves the
full scope; source migration, metadata and passing runtime tests are not
substitutes for semantic specifications and proofs.

| Requirement | Status | Evidence needed to close |
|---|---|---|
| Verification 1: distinguish trace equations; substantive quantified invariant per module | In progress: native inventories distinguish the existing 48 invariants from other requirements | Reviewed substantive invariant for every production module, native coverage enforcement and complete report |
| Verification 2: Native small-step semantics, abstract heap, exceptions and input-driven loop progress | Open | Semantics covering constructors/effects and faithful proofs for the actual loops |
| Verification 3: fd scan and workspace path decisions in Soma; remaining native laws tracked per proof | Open | Source implementations, proofs against explicit specs, remaining native-law inventory |
| Verification 4: typed cross-module links | Open | Soma imports/interfaces replacing string bindings, cross-module proofs and checked runtime identity/generics/lifetimes |
| Verification 5: checked arithmetic and all listed syscall/ELF/futex/allocator obligations | Open | Shared PrimInt63/Z library; entry bounds; arbitrary-history disjointness/conservation proofs |
| Verification 6: security slice specification and entry-point correctness | Open | Egress, workspace/pinbox path, mappings and fd lifetime specs with implementation proofs |
| Verification 7: EL0 isolation and Solo5 timer preemption | Open | Privileged-only personality mappings, lower-EL vectors, timer injection and adversarial guest tests |
| Verification 8: explicit TCB in receipts | In progress: [review inventory](TCB.md) published | Versioned full compiler/extraction/runtime/library/tender/HVF/C inventory bound to native receipts |
| Python 1: source-owned native proof gate and deletion of generator | In progress | Native gate tested; all production policies migrated; driver and duplicate Python authority deleted |
| Python 2: whole-project native build/assembly | In progress from prior ordering work | Complete project graph and product publication replacing generator/renderers/unit_layout/artifact_origin in the critical build |
| Python 3: native origin checking | Open | Compiler-owned complete origin receipt validation replacing critical Python audits |
| Python 4: Soma credential broker and login | Open | Typed host implementation, token/route and tool-scrubbing proofs, credential/refresh/streaming behavior tests |
| Python 5: adjacent inbox and pinned payload trust | Open | Soma inbox HTTP service; native pinned fetching/staging for every provider |
| Pantheon 1: typed market/agent records and invariants | Open | Typed fields/setup validation and whole-state leader, nonce and finish-vote invariants |
| Pantheon 2: operator policy for verified areas and prompts | Open | Enforced rejection of new Any in configured verified areas; consistent bid prompts |
| Pantheon 3: native semantic CI and Soma inbox | Open | Native assumption audit used by CI and tested Soma HTTP endpoint |
| README introduction and mem.ml description | Fixed | README now identifies generated production code, remaining verification gaps and Soma-generated public memory unit |

## Native gate implementation

Soma's `Verification Properties ... Invariants ... Trust ...` command declares
requirements in source. The checker seals declarations before `.exp`, joins
proof workers, checks named propositions and quantified invariant types, and
rejects unlisted assumptions throughout checked project definitions, including
unused helpers and imports. Gradual evidence is rejected independently of the
trust list. Native extraction exports source/companion hashes, separate proof
inventories, kernel contracts/witnesses and per-proof assumptions.

`soma verify FILE` requires a root policy. Native project extraction nodes can
set `verify = true` to require policies throughout the project dependency
closure, including cached imports. Native fixtures check missing/renamed proofs,
non-propositions, nonquantified invariant types, admitted/axiomatic/gradual
evidence, companion declaration injection and stale receipt removal. Project
fixtures check failed proof/policy rollback of previous completed products.

All 379 registered production modules now declare their previous required
properties and trusted laws in Soma, preserving classification: 3,008 other
required proofs and 48 invariants. Four imported helper sources also declare
policies. This adds no theorem, axiom, adapter or runtime implementation.
An empty policy is **not** claimed as formal verification. Requiring substantive
invariants in every module is still outstanding.

The first extraction check covered the existing 12 invariant-bearing modules:
all 231 required contract/witness pairs and all 48 invariant fingerprints were
unchanged. All runtime ML/Mli/support products were byte-identical. Four native
manifests changed because they contain the edited source hashes; the other 134
of 138 previously published product hashes were unchanged.

The Python driver now consumes the native receipt rather than
parse assumption text or decide required proofs. Legacy dictionaries remain for
compatibility audits until the whole build and audit pipeline is replaced.
This does not yet close Python gaps 1–3.

The full migrated extraction completed for all 379 registered modules:
3,008 other required proofs, 48 invariant proofs and 175,796 definition rows
across the native receipts. Every required name/classification was compared to
the former compatibility inventory, and source/companion receipt hashes were
rechecked. All 1,156 runtime ML/Mli files in the extraction baseline remained
byte-identical. The independent `audit-source-ownership.py --require-soma-only`
passed over 379 receipts, 2,407 source hashes, 6,265 products and 3,056 required
contracts. It found zero handwritten production OCaml or adapters among 1,164
production ML/Mli files. The 379 new native verification receipts are generated
build artifacts, alongside the existing ignored generated products.

The Kykeon invariant-deletion regression passed all 32 cases across the 12
invariant-bearing modules: renaming a required invariant while preserving its
dependent proofs was rejected by the native gate, with previous products
unchanged. Soma's existing definition-hash regression also passed.

An initial `kykeon.build.toml` native replacement graph is being validated; it
is not yet the production entry point. Native whole-file publication and
spacing support must be checked end-to-end before switching the Makefile and
deleting Python transport/audit authority.
