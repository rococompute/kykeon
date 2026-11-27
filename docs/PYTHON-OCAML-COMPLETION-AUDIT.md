# Python-to-OCaml migration completion requirements

The objective is that Kykeon's first-party production OCaml comes from Soma,
with no Python-authored declarations, adapters, expression reconstruction or
code-rewriting fallback. C libraries, third-party dependencies and independent
test oracles retain their established scope. Existing runtime APIs, identities,
initialization, allocation and lifetimes must remain faithful.

Completion requires all of the following evidence; an active-emitter line count
or ordinary receipt byte coverage alone is insufficient.

| Requirement | Authoritative evidence |
|---|---|
| Whole compiler products at every publication sink | `artifact_origin.Product` and the pre-write `publication_origins` check in `generate-allocator.py`; real-extraction rejection tests for lost provenance and inserted Python text |
| Every registered producer and consumer covered | Fresh extraction of all 379 modules; `compiler_artifacts` and `product_origins` inventories exactly cover each receipt's products |
| Complete transitive origin closure | Strict `audit-source-ownership.py --require-soma-only`; every compiler segment is an entire captured output and every dependency segment an entire authenticated product |
| Whole fragments in existing compilation units | Independent byte decomposition of all 53 regions into complete authenticated products; 31-renderer boundary checks |
| No dormant code construction | Removed 30 obsolete migration branches and unused legacy anchor tables; rendering functions reject missing regions and contain no inline OCaml construction |
| No Python banners or other unexplained bytes | Full production byte inventory and banner scan, including comments nested after publication prefixes; origin coverage rejects unexplained tails and non-whitespace Python content |
| Source/proofs/assumptions preserved | Full-extraction baseline comparisons of Source, theorem contract/witness, assumptions and classified-invariant inventories |
| Runtime code preserved during final cleanup | Complete old/new product byte comparisons permit only removal of the exact former banner; earlier individual migrations retain their recorded full API/AST, native/bytecode and lifetime checks |
| No handwritten OCaml/adapters or proof escapes introduced | Tracked production inventory, zero unowned lines/adapters, proof-source scan, and final diff review |
| Documentation and release state accurate | Final validation record and remaining-work inventory agree with the strict audit; tested changes committed, merged and pushed |

The controlled final sweep records its baseline, extraction order, immutable
compiler/tool hashes, per-module logs, product comparisons and terminal result
under ignored `build/whole-artifact-origin-run/`. The strict final report is
stored at `build/source-origin-audit.json`. These are local reproduction/evidence
artifacts; source instructions, enforcement and test code are versioned.

Validation state: the banner-only sweep completed all 290 selected extractions,
and the all-379 copy-only sweep completed successfully with unchanged original
Source/proof/assumption/invariant inventories. Recursive origin closure covers
all 5,886 receipt products. The strict report records complete Soma-only origin
coverage, no missing receipts or Python banners, and all 53 embedded regions
covered by whole products. The final commit and default-branch history record
the release-state requirement above.
