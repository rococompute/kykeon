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
| Python 1: source-owned native proof gate and deletion of generator | Native gate active; legacy file deletion open | All production policies migrated; remove legacy driver/duplicate compatibility inventories after their test users migrate |
| Python 2: whole-project native build/assembly | Native library and outer-boot publication active; 31 renderer commands deleted | Complete native audits; delete obsolete generator/unit_layout/artifact_origin and migrate remaining legacy tests |
| Python 3: native origin checking | Native fresh audit implemented and fixture-tested; full-project audit pending | Complete full native audit and remove obsolete Python audit authority |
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

## Native production graph

Soma commits `331b1c3bbe`, `a3caaec908` and `74d87402f0` add whole-file
publication, ASCII spacing, a closed Dune module inventory, a source-only
profile and a fresh project audit. The source-only profile requires verified
extraction and refuses copied foreign OCaml while retaining C and linked
libraries. Native fixtures cover ordinary/strict foreign modules, C acceptance,
closed-module compilation with an invalid unowned file present, implementation/
signature deduplication, fresh audit, code/receipt tampering and stale proof
inputs. Published files survive failed checks and failed audits.

`kykeon.build.toml` contains the declarative library graph: 379 extraction roots
and whole-artifact publication/composition nodes. No Python runs in the new
production Makefile path. The Dune language minimum is versioned project data,
and the library consumes the native closed module list instead of globbing
every ML file in its directory. The old Python driver and audit files still
exist for compatibility/test migration; their deletion remains open.

The full native prototype checked all 379 roots and reproduced all 1,154
compiled library ML/Mli outputs byte-for-byte. Two standalone catalog files are
excluded from library compilation, matching the original Dune configuration;
the production graph also publishes those two files explicitly. The first full
source-only production run passed all 379 roots and reproduced **all 1,156**
baseline ML/Mli files, with 1,154 unit outputs bound into the module inventory.

Link validation exposed Dune's requirement that a module-list include live in
a different directory from its consuming stanza. The final output is now
`unikernel/lx/build-info/native_modules.sexp`. Linking passed after relocating
the already native-generated list there. The final graph rebuild completed for
all 379 roots, with all 1,156 baseline ML/Mli files unchanged and all 1,154 unit
receipt hashes checked. A full native audit is now running. No completed
full-project audit of this final layout is claimed yet: the earlier audit was
intentionally stopped to fix the verified layout error.

Mirage configuration and Solo5 image linking completed. The resulting
`agent.hvt` is 45,288,744 bytes, SHA-256
`69cddfb9e738374daecd5d326052f17126111d2e5efc75ef94749e549258278c`.
It is not byte-identical to the prior image; that is not presented as runtime
equivalence evidence. Source ML/Mli byte equality is established independently;
The relink passed `test/soma-shell.sh` and `test/soma-kernel.sh`: the shell suite,
kernel policies through guest Python, interactive driver check and shell
program/stdio suite all passed in offline test VMs. No running application or
market was restarted by this build work.

## Retiring the legacy build helpers

All 31 `soma/render-*.py` commands have been removed. The catalog's read-only
corruption assertions now live in `test-shell-catalog-render.py`; its seven
regression tests pass. The allocator and required-invariant tests invoke Soma
directly and consume native graph data/receipts, without importing the Python
generator or its policy dictionaries. Guest's integration test now builds and
audits the production native graph and confirms that audit rejects a changed
published product without repairing it.

The direct invariant test passed all 32 deletion cases. The direct allocator
test passed in native and bytecode modes: 29,974 valid reservations, 943 rejected
invalid requests, 24,258 transitions, 28 signed-word boundary checks and 200
ownership-preserving histories against the unchanged frozen OCaml oracle.

Coverage review found seven outer boot modules that the first graph had not
republished. They now have a separate native `kykeon-image.build.toml` graph;
the Makefile runs both library and image graphs for production build and audit.
All seven outputs match their prior compiler-owned bytes and are bound into
`unikernel/build-info/boot_modules.sexp`. Their dedicated native audit passed.
The old Python generator and audit files remain test compatibility dependencies
and still need deletion; removing renderer commands alone does not close Python
gaps 1–3.
