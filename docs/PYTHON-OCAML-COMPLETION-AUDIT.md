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
| Whole compiler products at every publication sink | Soma's native project publisher authenticates whole files/selectors against `.soma-ocaml-files`; only complete artifacts and ASCII whitespace can form units |
| Every registered producer and consumer covered | Native graphs cover 379 library roots and seven boot roots; fresh build and audit check the selected closure and its published receipts |
| Complete transitive origin closure | Source-only extraction rejects copied foreign OCaml; native verification receipts bind project-import fingerprints; closed module inventories bind each compiled unit's receipt |
| Whole fragments in existing compilation units | Native source maps record complete artifact boundaries; independent tests recover all 53 historical spans and reject boundary/hash changes |
| No dormant code construction | The 31 renderers, unit_layout, generator, artifact_origin and Python production audits are deleted; production Make invokes the native graph |
| No Python banners or other unexplained bytes | Full production byte inventory and banner scan, including comments nested after publication prefixes; origin coverage rejects unexplained tails and non-whitespace Python content |
| Source/proofs/assumptions preserved | Full-extraction baseline comparisons of Source, theorem contract/witness, assumptions and classified-invariant inventories |
| Runtime code preserved during final cleanup | Complete old/new product byte comparisons permit only removal of the exact former banner; earlier individual migrations retain their recorded full API/AST, native/bytecode and lifetime checks |
| No handwritten OCaml/adapters or proof escapes introduced | Tracked production inventory, zero unowned lines/adapters, proof-source scan, and final diff review |
| Documentation and release state accurate | Current validation and remaining-work inventory distinguish native build/ownership checks from formal verification; follow-up commits remain on verification-gaps until separately merged |

The earlier Python-driven sweep recorded its baseline, extraction order, immutable
compiler/tool hashes, per-module logs, product comparisons and terminal result
under ignored `build/whole-artifact-origin-run/`. The strict final report is
stored at `build/source-origin-audit.json`. These are local reproduction/evidence
artifacts; source instructions, enforcement and test code are versioned.

Historical validation: the banner-only sweep completed all 290 selected extractions,
and the all-379 copy-only sweep completed successfully with unchanged original
Source/proof/assumption/invariant inventories. Recursive origin closure covers
all 5,886 receipt products. The strict report records complete Soma-only origin
coverage, no missing receipts or Python banners, and all 53 embedded regions
covered by whole products. The final commit and default-branch history record
that earlier release. Current native build/audit evidence, the remaining formal
verification requirements and the follow-up branch status are tracked in
[VERIFICATION-GAPS-PROGRESS.md](VERIFICATION-GAPS-PROGRESS.md). The latest ABI
contract graph requires its own production refresh; passing the earlier sweep
does not establish that later validation.
