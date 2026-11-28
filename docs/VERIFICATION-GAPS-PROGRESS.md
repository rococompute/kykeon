# GAPS.md implementation status

The objective remains to close **all** requirements in [GAPS.md](../GAPS.md),
including changes needed in Soma, Solo5 and Pantheon. This table preserves the
full scope; source migration, metadata and passing runtime tests are not
substitutes for semantic specifications and proofs.

| Requirement | Status | Evidence needed to close |
|---|---|---|
| Verification 1: distinguish trace equations; substantive quantified invariant per module | In progress: 64 required production invariants across 17 Source policy modules; one separate proof-client invariant | Reviewed substantive invariant for every production module, native coverage enforcement and complete report |
| Verification 2: Native small-step semantics, abstract heap, exceptions and input-driven loop progress | In progress: control/ref/vector/buffer/string/word-and-string-table/unary-callback rules; actual Guest pieces-program and futex-wake entry conditional total correctness; fd scan and path entry contracts | Callback/intrinsic and native table representation refinement, other table key domains, remaining scope/promise rules and faithful progress proofs for all other relevant loops |
| Verification 3: fd scan and workspace path decisions in Soma; remaining native laws tracked per proof | In progress: fd decision already Source; workspace split/NUL and production egress IPv4/CIDR decisions now Source | Guest translation arithmetic/typed bindings and page-table refinement, numeric/table fd refinement and complete native-law inventory |
| Verification 4: typed cross-module links | In progress: imported Guest provider records, Source construction and required producer/consumer bounds invariant | Remaining string bindings replaced by Soma imports/interfaces, complete cross-module proofs and checked runtime identity/generics/lifetimes |
| Verification 5: checked arithmetic and all listed syscall/ELF/futex/allocator obligations | In progress: general checked-word bridge, production page clipping, required actual Guest piece/step bounds, futex entry contract and conditional ELF row bounds | Compiler/runtime refinement, syscall/ELF/guest/futex entry validation and arbitrary-history allocator proofs |
| Verification 6: security slice specification and entry-point correctness | In progress: concrete workspace path geometry and actual parts entry total-correctness contract; conditional fd scan contract; concrete Source egress query geometry | Complete egress entry/transport refinement, end-to-end workspace/pinbox, mappings and fd lifetime implementation specs/proofs |
| Verification 7: EL0 isolation and Solo5 timer preemption | Open | Privileged-only personality mappings, lower-EL vectors, timer injection and adversarial guest tests |
| Verification 8: explicit TCB in receipts | In progress: [review inventory](TCB.md) published | Versioned full compiler/extraction/runtime/library/tender/HVF/C inventory bound to native receipts |
| Python 1: source-owned native proof gate and deletion of generator | Closed: native source policies/gate active; obsolete generator deleted | Full native build/audit and migrated regressions pass; substantive per-module invariants remain verification gap 1 |
| Python 2: whole-project native build/assembly | Closed for the first-party source graph: native publication active; all legacy drivers/helpers deleted | Latest 379-library/7-boot build and fresh audit pass with unchanged runtime products |
| Python 3: native origin checking | Closed for source-origin checking: native receipts/audits active; Python auditors deleted | Complete linked-image/toolchain/TCB binding remains verification gap 8 |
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
every ML file in its directory. The old Python driver and artifact-origin tags still
exist for compatibility/test migration; their deletion remains open. The Python
auditors and unit-layout implementation have since been removed.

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
receipt hashes checked. The full native library audit of this layout passed
(exit 0, `build/native-final-audit.log`). The earlier interrupted audit is not
counted as a pass. The seven facade products also passed a fresh targeted audit
with Soma `4d45780412`, which authenticates selection manifests against the
compiler product inventory (`build/native-indexed-facade-audit.log`). These
audits verify the selected source/product closures; they do not attest the
linked image, Mirage-generated sources or full runtime TCB.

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
The old Python generator and artifact-origin tags remain test compatibility
dependencies and still need deletion; removing renderer commands alone does not
close Python gaps 1–3.


Soma `3d92d4c2aa` adds native source-map nodes for checked whole units. Maps
bind the config, producer receipt and complete output, then list flattened whole
artifacts with sizes/hashes and exact padding. The native/bytecode fixture passed,
including fresh audit and unchanged-file rejection of a tampered source map.
Kykeon's kernel/shell maps and all 53 frozen test selections now use native
artifact identities. The full production build passed all 379 library roots and
seven outer roots. All 1,156 baseline library ML/Mli outputs and seven boot
outputs are unchanged; the 1,154 compiled unit receipts bind the current graph
hash. Three boundary regression tests passed over both complete units. Evidence:
`build/native-source-map-production-validation.json` and
`build/native-source-map-boundary-test.log`.

The obsolete `unit_layout.py`, `soma-units.toml`, both Python audit commands and their policy-audit
unit test have been removed. The retired Python origin-tag/composition/publication
unit tests exercised APIs no longer in the production path; their live-system
requirements are covered by Soma's native graph unit/integration fixtures and
source-owned policy tests. Runtime oracles and their behavioral assertions are
unchanged. `generate-allocator.py` and `artifact_origin.py` still have other test
users and are not yet deleted. The root module selection has since been closed
as described below. A full linked-image/TCB receipt remains outstanding; selected
graph audits do not close that requirement.


A new Findx regression exposed a real provenance gap: changing an imported
`.definition` comment did not change native publication evidence. Soma now
records `project-imports` input fingerprints in verification receipts, using the
cache identity that includes source/companions, foreign inputs and folder-rule
selection. It rejects stale/uncertified project stamps and tracks dependencies
across their selected caches. A separate regression caught nested-cache prefix
and cross-project file-identity mistakes during development; both were fixed.
The final native graph fixture, source-owned policy fixture (including an
external project edit), and real Guest/Findx build/audit regression pass with
the installed compiler. Logs: `native-import-provenance-project-path-test.log`,
`native-import-provenance-policy-path-test.log` and
`native-import-provenance-guest-findx-path-test.log` in `build/`.
The obsolete Findx Python-generator test has been replaced by that native test.
The production refresh and fresh audit of this stronger input-binding schema
both passed (exit 0, `build/native-import-inputs-production-exit.txt`). Logs:
`build/native-import-inputs-production-build.log` and
`build/native-import-inputs-production-audit.log`. The earlier full audit is not
used as evidence for this stronger coverage.

The broad differential suite was also attempted. Its reused Dune tree reported
missing fixtures and support modules; an isolated clean build is running to
avoid relying on that state. The clean run exposed a missing declared Python
helper dependency in `guest_abi/dune` (fixed), plus stale extraction assumptions
in `extract-interpreter-callbacks.py` and `boot_arguments/extract-arguments.py`.
For example, the latter requires `let boot_arguments =`, while the unchanged
baseline production unit has an explicit type annotation. No oracle or runtime
assertion was weakened, and a complete suite pass is not claimed. These harness
migrations remain required verification work.


## Differential harness migration

The stale boot/interpreter harnesses now read actual native-published units.
The callback extractor receives `shell.ml` with its native source map instead
of an already concatenated fixture that cannot recover selection boundaries.
The boot fixture accepts complete typed bindings, uses the outer published
factory rather than an obsolete `.rendered` path, and compiles its actual shared
constant/variant dependencies. Frozen oracles, callbacks and behavioral
assertions were not rewritten.

Focused validation passed: Guest's 27 external declarations and exact frozen
adapters; boot arguments' 8,112 observations in **each** native/bytecode backend,
including enum/literal occurrence sharing, Cmdliner parse/registration phases,
fault prefixes and getter identities; interpreter's 6,905 comparisons in each
backend, including cancellation, pending/settled promises, output and raw IO
Weak lifetimes, 100,000-entry registry cleanup and tail-callback retention.
Logs: `build/native-updated-harness-tests.log` and
`build/native-interpreter-harness-test.log`. The initial broader clean run finished with its three original harness failures.
The subsequent repaired full run passed, as recorded below.


The catalog regressions no longer consume `build/soma-shell_catalog.json` or
flat legacy metadata. They inspect the native extraction inventory, source-owned
verification receipt, owner contract hashes and complete published program.
All seven read-only regression tests pass, including rehashed changed names,
extra code, signatures, ABI/contract/input identities, order and malformed
metadata. The catalog's generator-dependent publication test now invokes the
real native graph: removing all declarations or only the required shell
catalog declaration fails publication, preserves its prior output, publishes
no unit receipt and cleans staging. Logs: `build/native-catalog-reader-test.log`
and `build/native-catalog-publication-test.log`. Native fresh audit remains the
production authority; these Python readers are observation/corruption tests.


The repaired **complete** differential suite passed (exit 0) in the clean build
directory: `build/native-source-map-differential-repaired.log`. The earlier
clean run's three harness failures are retained as failed evidence, not passes.
This success covers the full current `@lx/test/runtest` alias, beyond the focused
boot, Guest and interpreter checks above.

## Root image module closure

`unikernel/dune.build` is now versioned metadata. The image compiles `Main`
(the explicit Mirage-generated platform entry) and the seven first-party units
in the native `build-info/boot_modules.sexp`, instead of wildcard selection.
Mirage still manages its phase-switching root `dune` entry point and generated
platform files; its file-generation ownership rules preserve the versioned
image rules. `mirage configure -t hvt` passes. Make now tracks the generated
`mirage/main.ml` as configuration output and preserves `dune.build` on clean.
The runtime library list is normal versioned Dune project data and must be
maintained when the image's device/library requirements change.

A discriminating regression temporarily made the generated platform entry
reference an unowned test module. The former wildcard configuration admitted
and compiled that dependency; the checked module list rejected it as an unbound
module. Test sources and platform entry were restored, and the production image
was relinked. Merely placing an unreferenced invalid file was insufficient:
Dune also left it uncompiled with the wildcard, so that earlier probe is not
used as proof of the selection boundary. Logs:
`build/native-image-closure-wildcard-reference.log`,
`build/native-image-closure-checked-reference.log` and
`build/native-image-closure-restored-link.log`. The restored image is byte-for-byte
identical to its 45,288,744-byte baseline (SHA-256
`69cddfb9e738374daecd5d326052f17126111d2e5efc75ef94749e549258278c`).
`build/native-image-closure-validation.json` records the comparison.
No application/market was restarted. A full image/toolchain/TCB receipt is
still outstanding; a closed first-party module set does not verify Mirage's
platform entry, C, runtime libraries, extraction or the machine boundary.


Final validation of the stronger receipts passed across all 379 library roots
and seven outer boot roots. Library receipts contain 1,178 checked project-import
fingerprints and 175,796 definition rows. All 1,156 baseline runtime ML/Mli files
and seven boot outputs remain unchanged, and all 1,154 compiled library unit
receipt hashes match the current native module inventory. Audit staging was
cleaned. The post-refresh boundary tests (3) and native catalog observation tests
(7) also passed. Evidence: `build/native-import-inputs-final-validation.json`,
`build/native-final-boundary-test.log`, `build/native-final-catalog-reader-test.log`.
There are still 13 legacy generator-dependent test files. Their migration and
removal of `generate-allocator.py`/`artifact_origin.py`, the runtime/TCB receipt,
and all remaining formal semantics/security/arithmetic/isolation/Pantheon
requirements remain open; these successful build and runtime checks are not a
claim that the complete GAPS objective is achieved.


## Native publication export contracts

Soma `95330eb96f` adds optional ordered export contracts to native artifact
selectors. Contracts name complete declaration rows (public names/projection
field order and source/native targets) and are compared with authenticated
compiler metadata before the receiving unit is published. Initializer artifacts
check their value/projection inventory without copying another binding layer.
The bindings selector also handles compiler-omitted empty manifests, so
value-only and projection-only namespaces work. The configuration hash binds
contracts into unit receipts; fresh audit enforces them as well.

These are structural API checks, not proofs of behavior or runtime type
compatibility; typed cross-module links remain verification gap 4. Empty target
names explicitly describe local type declarations and do not freeze those
local type bodies. The contracts replace corresponding legacy Python inventory
checks, without making those stronger claims.

Cmd, VFS and Search now declare their inventories in `kykeon.build.toml` and
their regression tests invoke the actual native project build/audit. Tests pass
for all 12 prior mutations: Cmd's renamed type/value/projection; VFS's stale
storage source/interface, renamed alias and record projection order; Search's
stale rule source/interface, renamed type/member and changed module owner.
Positive builds reproduce each shipped facade (and the tested producer
signatures); unchanged fresh audits pass. Failed API publication preserves the
previous final unit and receipt, and failed audits leave changed source/output
unrepaired. Logs: `build/native-cmd-contract-final-test.log`,
`build/native-vfs-contract-final-test.log` and
`build/native-search-contract-final-test.log`.

Soma's graph unit tests cover malformed/duplicate contracts, wrong names,
targets, ordering and value/projection-only initializer inventories. Its real
native/bytecode graph fixture passes, including type-name, alias-target and
value-name edits that remain valid Soma but violate the declared consumer API:
`build/native-export-contract-complete-fixture.log`.

There are now ten remaining generator-dependent test files. No new Kykeon
production OCaml or adapter was introduced. The full production refresh and
fresh audit for the changed graph are running under the installed compiler:
`build/native-export-contract-production-build.log`,
`build/native-export-contract-production-audit.log`, with terminal exit status
in `build/native-export-contract-production-exit.txt`. A completed full audit of
this new contract-bearing graph is not claimed until that process succeeds.

That process subsequently completed successfully: all 379 library roots and
seven outer boot roots built and freshly audited, with terminal exit 0.
All 1,156 baseline runtime ML/Mli products and seven boot outputs remain
unchanged. `build/native-export-contract-final-validation.json` records the
comparison and configuration hash. This validates the preceding export-contract
graph, separately from the newer ABI-contract graph described below.

## Native ABI contracts and deletion of the legacy driver

Soma `d474ad8d69` adds typed extraction-level ABI contracts and an authenticated
`soma project abi --directory DIR` inspection command. A contract fingerprints
the complete set of native identities attached to one logical owner, including
multiple identity kinds on the same owner. Fresh build/audit checks it before
promoting the extraction or publishing dependent units. Fingerprints include
namespace and native identity, with length framing; source hashes remain in
verification receipts rather than freezing benign source edits into the API
contract. Compiler ABI rows legitimately use either a source hash or the
`library` provenance sentinel; both are recognized.

Fourteen Kykeon owners now bind their assembly, layout, record-view, canonical
include or type-equation APIs. Seven further namespace selectors bind Textutil's
types/aliases/values, Glob's alias, Block's canonical public type and Mem/Stubs
aliases. Existing assembly order, initialization and whole-artifact bytes are
preserved. These structural contracts do **not** type-check foreign links or
establish their semantics; verification gap 4 remains open.

All ten remaining generator-dependent regression files now invoke the native
project graph directly. Their shared Python helper only clones test inputs,
invokes the compiler and observes outputs; it generates no production code and
supplies no production build order or proof policy. Source/API mutations must
fail native checking/publication while retaining previous final products and
receipts. A changed source or published interface must fail fresh audit without
repair. Corrupt **old extraction cache** metadata and artifacts are instead
replaced by fresh source checking, even when the corruption rehashes its own
compiler inventory. The new path never consumes that prior extraction as
authority; this intentionally replaces the legacy driver's reject-on-reuse
expectation. No oracle or runtime assertion was weakened.

The unused `generate-allocator.py` (4,698 lines) and `artifact_origin.py` (178)
are deleted. No test imports either file and no production Make path invokes
Python for proof gating, assembly or source ownership. Earlier Python-driven
validation documents are labeled as historical or updated to identify the
native authority. No handwritten Kykeon production OCaml, adapter, theorem,
axiom or gradual evidence was introduced in this cleanup.

Native compiler unit tests and the real project ABI fixture pass, including
implementation/comment edits with unchanged APIs, missing/changed public
projections, rejected build/audit publication, unchanged prior extractions and
authenticated inspection. The existing complete native/bytecode project graph
fixture also passes under the new compiler. Logs:
`build/native-abi-contract-fixture.log` and
`build/native-abi-generic-project-fixture.log`.

All 119 cases across the ten migrated suites pass, including the final Block
rerun. Per-suite logs are `build/native-{glob,textutil,tar,kernel-bind,layout,net,syscall,public-record,record-view,block}-contract-test.log`;
`build/native-publication-migration-validation.json` records their counts.
The Block missing-record mutation initially exposed a diagnostic expectation
mismatch: extraction succeeded and publication rejected its absent required
manifest. The corrected test requires that precise missing-manifest diagnostic
and still verifies valid extraction and unchanged final products/receipts.

Production logs for the ABI-contract graph are
`build/native-abi-contract-production-build.log` and
`build/native-abi-contract-production-audit.log`; its terminal status is in
`build/native-abi-contract-production-exit.txt`. The runtime/TCB receipt and the
formal semantics, security, arithmetic, isolation, invariant coverage and
Pantheon requirements remain open.

The newest ABI-contract graph subsequently completed its full production build
and fresh audit (exit 0): 379 library roots and seven outer boot roots in each
pass. All 1,156 baseline runtime ML/Mli products and seven boot products remain
unchanged. The 1,154 compiled-unit receipt links match the closed module
inventory. The extraction receipts retain 1,178 project-import fingerprints and
175,796 definition rows. `build/native-abi-contract-final-validation.json`
records that ABI-only graph's hash, counts, 14 ABI owners and 119 regression cases.
This closes the obsolete Python proof/build/source-origin driver work; it does
not supply the full runtime/TCB receipt or close the other verification gaps.

## Actual-syntax Native semantics and descriptor-loop proof

Soma `ef13e1b220`, followed by `1d736748fb`, introduces `Soma.NativeSemantics`
directly over the existing `Native.program`/`Native.entry` syntax. The initial rules cover synchronous
control, loops, typed reference cells, unary callback bodies, named callbacks
and exceptions. Typed foreign-call relations can change state and raise before
returning. They are explicit semantic parameters, not global axioms or an
interpreter for owned programs. A coinductive divergence relation and guarded
spinning-loop proof distinguish infinite execution from finite witnesses.
Reference updates preserve other addresses and heap identities; owned steps preserve well-formed heaps under explicit foreign
preservation laws. A generic loop rule constructs a finite successful execution
using preservation and a decreasing measure for the actual iteration program, with no runtime
fuel/input cap. This is weak normalization; termination of all executions is
not established.

Operational proofs include allocation/write/read through a reference alias and
a newly allocated callback that writes, throws, and is caught by a handler
observing the new value and the same exception. All 18 exported semantic
theorems pass the contract-assumption fixture with only `PrimInt63.int` allowed.
No proof-irrelevance axiom, admitted/gradual evidence or new primitive law was
introduced. Evidence: `build/native-semantics-assumptions.log` and the
native-generated theory-rule bootstrap/install logs. The ignored theory Dune
file is generated by the existing native rule generator, not versioned by hand.

Inspection corrects one detail of the baseline review: descriptor scanning is
already a Soma decision. `kernel_descriptor.scan_step` tests membership and
chooses the successor; `execute_step` executes it inside `Native.Loop`.
`kernel_descriptor_api_primitives.definition` binds the production allocator
to that generated `Kernel_descriptor.allocate_fd`, rather than a separate native
scan implementation. The missing parts are its whole-execution proof, provider
refinement and machine-word bounds, not moving that existing branch into Soma.

The new **proof-only** `verification_descriptor_scan` client imports those
actual production definitions. It constructs an execution of `allocate_fd` that
returns the first free candidate after a finite busy prefix in the source's
machine-word successor order. Existence of that execution is classified as a
property, separately from the required invariant preserving the free boundary
on each busy-slot advance. The explicit stable-membership law is still a
premise; neither native table refinement, universal correctness/termination,
non-wrapping numeric minimality nor existence of a free slot is established.
This is one proof-client preservation invariant and two execution witnesses,
not an increase in the 48 registered production invariants or coverage of all
82 loops.

`soma/test-verification-descriptor-scan.py` builds and audits the real proof
client through the production native graph, checks its proof/dependency receipt
and rejects a validly renamed proof because the required invariant is missing.
Previous proof products/receipts remain unchanged on failure. Log:
`build/native-descriptor-scan-gate-test.log`. The runtime module inventory now
requires the `descriptor_scan_proof` metadata node, publishing
`build-info/descriptor-scan.verification.toml`. Thus normal full builds/audits
check the proof; its extracted main is excluded from the runtime module set.
No runtime OCaml product or application was changed.

This added proof dependency changes the graph hash. Its complete production
refresh/audit subsequently finished successfully, separately from the ABI-only graph:
`build/native-semantics-production-build.log`,
`build/native-semantics-production-audit.log`, and terminal status in
`build/native-semantics-production-exit.txt` (exit 0).
`build/native-semantics-production-validation.json` records 379 runtime-library
roots, one proof-only root and seven outer boot roots in each pass. All 1,156
runtime ML/Mli products and seven boot products remained unchanged, and all
1,154 compiled-unit receipt links checked. That full pass used model
`1d736748fb`; the later storage extension is checked separately below.

Verification gap 2 remains open. Tables, general string/path/word
operations, multiargument/pure callbacks, borrowed scopes and promise/deferred
scheduling still need semantic rules. Physical lifetime/GC, resource exhaustion
and compiler/native implementation refinement are not proved by this abstract
heap. Unsupported operations are stuck, never silently pure. See Soma's
`doc/native-semantics.md` for the precise boundary. Security specifications,
word bounds, typed links, native laws, complete invariant coverage, EL0,
runtime/TCB binding, the broker and the Pantheon requirements remain open.

## Native storage semantics and signed-index conformance

Soma `f853c4642e` extends the actual-syntax model with generic vectors, byte
buffers and built-in faults. Array updates preserve header length, identities,
other addresses and reference contents. Buffer append preserves aliases while
earlier contents snapshots retain their value. Universal step/execution
theorems preserve heap well-formedness, storage representation bounds and the
backend profile, conditional on the corresponding explicit foreign laws.
These are semantic invariants, not additional production-module coverage.

The shared `NativeWord` layer guards the signed index before conversion to a
logical natural and proves soundness, completeness, negative, past-end and
empty cases. The 64-bit storage limits are actual OCaml representation bounds,
not new application caps. This is initial infrastructure for gap 5; it does
not prove syscall range checks, arithmetic refinement or allocator histories.

Runtime checks found an observable native/bytecode distinction: native array
bounds checks reuse their registered exception, while bytecode safe-array
calls allocate a fresh exception. The world now records the backend and
preserves that distinction. Empty vectors are canonical; nonempty arrays and
ordinary payload faults receive fresh identities; `Not_found` is a singleton.
Physical allocation failure, GC/lifetime observations and compiler/runtime
refinement remain outside this abstract model.

Evidence in `build/native-storage-assumptions.log` checks 51 semantic results
and five checked-index results. Bit interpretation exposes the existing kernel
primitives `PrimInt63.int`, `sub`, `ltb`, `eqb`, `land`, `lor`, `lsl` and `lsr`;
their eight names are explicitly inventoried in the assumption fixture. No
new arithmetic-specification axiom, admitted proof, gradual evidence or
proof-irrelevance escape is used. This expanded kernel-primitive inventory is
separate from the native source gate's logical-assumption classification.

`build/native-storage-conformance.log` records successful checks of actual
extracted storage entries under native and bytecode OCaml, including 162 signed
index cases per backend, both signed extremes, generic aliases, unchanged
lengths, byte buffers and exception identities. Actual runtime observations
and object limits become kernel-checked Gallina computation obligations.
The test client is test-only OCaml; Python emits those proof obligations,
never production OCaml. `build/native-storage-descriptor-proof-test.log`
records both the proof-client build/audit and rejection of a renamed required
invariant without altering the previous products/receipts. Runtime products
and application processes were not changed by this proof-library extension.

After installing that storage model normally, the actual production
`descriptor_scan_proof` target rebuilt and passed a fresh audit. Logs:
`build/native-storage-production-proof-build.log` and
`build/native-storage-production-proof-audit.log`. It still reports three
properties and one invariant, with `PrimInt63.int` as its logical assumption.
Only this proof-only Kykeon source imports `NativeSemantics`; no runtime root
imports it or `NativeWord`. This targeted refresh is separate from the full
387-root graph pass on `1d736748fb`, not a claim of another full pass.

## Universal total-correctness interface

Soma `9eba2db111` adds `Soma.NativeTotal` over the same actual small-step
relation. Its `total` judgment requires accessibility of every successor and
progress or a satisfied terminal postcondition at every reachable state. An
unsupported operation cannot pass merely because it has no outgoing steps.
The ranking theorem requires a preserved invariant, strict rank decrease on
every transition and progress/postcondition coverage. Measures are proof
objects, not runtime fuel or extra guest-input caps.

The judgment excludes coinductive divergence, provides a finite result or
exception execution, survives every execution prefix, and ensures every finite
maximal execution satisfies its postcondition. Typed foreign-call rules cover
every permitted return and exception and their resulting worlds. `entry_total`
connects these properties to the actual `Native.Export`/`entry_runs` boundary.
Negative proofs reject a spinning loop, an unsupported string-length operation
and a permitted false result under a true-only specification.

The native theory generator/install and all 24 new proof assumption checks
pass; `build/native-total-assumptions.log` also records the 51 storage/control
results, five checked-index results and the existing contract groups. The
primitive inventory is unchanged from the storage extension. No logical axiom,
gradual evidence or proof-irrelevance assumption was added.

This is a stronger proof interface, not 82 completed loop proofs. Concrete
production invariants, progress and measures must still be discharged; the
descriptor client at that stage remained an existential execution witness;
the stronger client is recorded below.
Tables, general string/path/word operations, remaining callbacks, scopes,
promises, implementation refinement and the other baseline requirements remain
open. No production runtime behavior or running market was changed.

## Universal descriptor scan and required production invariant

Soma `13605cc16c` adds eight checked compositional results in `NativeControl`.
Sequencing preserves all intermediate worlds and exception outcomes; primitive
calls require progress and contracts for every permitted return/exception;
loop unfolding covers every actual successor. Typed elimination views avoid
injecting existential type indices or assuming proof irrelevance. The normal
native theory generator/install succeeds, and
`build/native-control-assumptions.log` checks all eight results alongside the
51 semantic, five word and 24 universal-total results and existing groups.
The kernel-primitive inventory is unchanged; no logical axiom was added.

The actual `allocate_fd` proof now establishes **universal total correctness**
under the already explicit exact, total, stable membership snapshot and a
finite busy prefix ending at a free candidate. Induction on the prefix length
provides well-founded descent. Every allowed execution returns that candidate
in machine-word successor order and leaves the world unchanged; execution
cannot diverge. This covers the scan entry of the production `Native.Loop`,
not every branch of the descriptor executor or the remaining loop sites.
The earlier existential witnesses keep their distinct names/classification.

`kernel_descriptor` now requires the quantified invariant
`descriptor_scan_preserves_free_boundary`. Its actual busy-slot decision and
membership reply preserve the same first-free boundary after advancing. The
proof client reuses that production module's proof-only boundary definitions.
This adds a required invariant to a production module; the proof client's
separate invariant is not counted as another production-module invariant.
The descriptor module's existing trace equations remain properties, not
invariants.

`build/native-descriptor-total-test.log` records four successful cases through
the actual native build graph: normal build/fresh audit; rejecting a validly
renamed proof-client invariant; rejecting a validly renamed universal
total-correctness property; and rejecting a validly renamed production
descriptor invariant. Previous final products and proof receipts survive
each rejection unchanged. The descriptor ML/Mli are byte-identical to the
published runtime products. The proof-only receipt now requires seven
properties and one invariant.

After installing the committed control library normally, the production build
and fresh audit of the descriptor ML/Mli and proof metadata targets also pass:
`build/native-descriptor-total-production-build.log`,
`build/native-descriptor-total-production-audit.log` and
`build/native-descriptor-total-validation.json`. All 641 tracked runtime
ML/Mli files in that snapshot remain unchanged. These are targeted checks of
the changed roots, not another complete 387-root production-graph audit.

These results do not prove existence of a free slot, numeric lowest-fd
minimality without wrapping, or that the actual mutable table implements the
snapshot law. Those native-provider and arithmetic obligations remain open.
They also do not establish the other security specifications, complete Native
semantics, all-module invariant coverage, typed links, EL0, full runtime/TCB
binding, Soma broker/inbox work or Pantheon requirements from the baseline.

## Native byte-string operations and checked spans

Soma `f57a8635b9` adds actual-syntax semantics for string length, signed and
natural byte indexing, and substring extraction, including each failure path.
`NativeText` proves eleven results: universal total-correctness contracts for
those operations and errors, a complete typed successor view, definedness of
in-bounds bytes, exact accepted-slice length, and representability of natural
cursors up to a representable string's end. Existing universal heap,
storage-bound and backend preservation proofs still hold with the new rules.

`NativeWord.bounded_slice` checks signs and the whole span in mathematical `Z`
before converting either argument to a logical natural. Five additional proofs
establish soundness, completeness and rejection of negative/past-end spans.
The check cannot wrap at `offset + count` and accepts an empty slice at the end.
Natural indices require the actual extraction carrier's representation bound;
this is not a new application cap. Arbitrary natural arithmetic outside that
carrier is not claimed to refine native integers.

The model preserves native/bytecode bounds-fault identity and the fresh
`String.sub / Bytes.sub` fault on an invalid slice. It models string byte
values, not physical string objects: the installed OCaml 5.5 full-slice
identity optimization remains a runtime observation, not a proved identity/GC
refinement. Physical allocation failure and all other previously listed
native/compiler refinement limitations remain open.

`build/native-text-conformance.log` records 1,393 actual extracted string
observations under each backend, including binary bytes, signed extremes,
natural indices, valid/invalid spans and empty end slices. Kernel computation
checks observed byte contents and signed bounds. Python emits test proof
obligations only, never OCaml. `build/native-text-assumptions.log` checks all
eleven new text results, ten index/span results, the 51 semantic, 24 total and
eight control results and existing contract groups. The same kernel-primitive
inventory suffices, with no new logical axiom. The unsupported-operation
negative proof now uses tables because string length has real rules.

`build/native-text-descriptor-regression.log` records all four descriptor
build/audit/gate regression cases passing, with unchanged descriptor runtime
ML/Mli.
After normal installation, the production descriptor proof target also rebuilt
and passed its fresh audit with seven required properties and one invariant;
see `build/native-text-production-proof-build.log` and
`build/native-text-production-proof-audit.log`. This is a proof-target refresh,
not another full production-graph audit.

This extends the semantic foundation; workspace split/NUL decisions
have not yet moved from their native callbacks into Soma. A subsequent check
corrects the extraction prerequisite initially reported here:
`SomaMirage.nat_string_extraction`, also used by the native OCaml backend,
already maps logical `String.length`, `get` and `substring` efficiently and
preserves option/clipping behavior. Reading `ExtrOcamlNativeString.v` alone
missed this shared layer. No new extraction API is needed; the next work is
porting and proving Source scans using the existing mappings, with their
natural counters kept inside the runtime representation bounds.
No additional native evaluator, Python-generated OCaml or Kykeon adapter was
introduced. All other baseline gaps remain active.

## Source workspace splitting, NUL detection and actual entry correctness

Soma `4fd4fd81f4` adds `TextScan`: Source byte membership and backwards
splitting, with seventeen checked results. Joining parts reconstructs the
input, every component excludes the separator, the result is nonempty, and
membership is equivalent to an actual byte occurrence. Leading, trailing and
consecutive empty components are preserved. Counters descend from the input's
actual length; there is no independent fuel/input cap or whole-string byte
list. Cursor invariants imply representability under the physical string bound.

The existing shared length/get/substring mappings are retained. A conformance
test caught their empty-slice identity difference from direct Stdlib splitting.
The new `Native.checked_byte`/`checked_substring` observations take Source bounds
proofs, erase those proofs and call `String.unsafe_get`/`String.sub` directly.
Their logical definitions remain total ordinary string operations. Both
runtime scanner loops are proved equal to their logical reference scans,
without proof irrelevance. This also avoids an option allocation per byte.
Two checked contracts expose the helper's byte value and slice length; the
universal control library gains the direct failure rule needed by path errors.
The proof-erasure/primitive mapping trust boundary is now explicit in
[TCB.md](TCB.md); no new logical axiom or Kykeon adapter was introduced.

Production `workspace_protocol.source_parts` now performs the actual split,
NUL scan and component checks in Source. `path_program` directly returns the
pieces or raises the original failure message. Both native split/contains
callbacks and the path callback interpreter were removed. The exported
`parts_start` action-plan vocabulary remains for compatibility and its
historical trace equations; it no longer stands in for the production decision.

The required `source_workspace_path_is_clean` invariant states concrete path
geometry: accepted paths are nonempty and NUL-free; joining returned components
with slash reproduces the path; every component is nonempty, neither dot nor
dot-dot, and contains no slash. It assumes no arbitrary native split/NUL reply.
`source_workspace_parts_total` and `source_workspace_parts_every_execution`
prove the actual `Native.Export` entry's total correctness and result/error
world, including the fresh failure payload/identity. Native policies require
all three proofs. This covers the parts entry, not all workspace decoding,
entry installation, filesystem/pinbox use or physical allocation/GC refinement.

Evidence:

- `build/text-scan-assumptions.log`: seventeen scanner, thirteen text, nine
  control, 24 total, ten index/span and 51 semantic results plus existing groups
  pass the explicit primitive inventory; no added logical assumption.
- `build/text-scan-conformance.log`: 103,442 split/contains cases per backend,
  all byte separators, empty fields, exact full/empty-slice identity and 2 MB
  scans; extraction has no fallback string-tail deconstruction.
- `build/workspace-source-path-test.log`: 29,541 published-API path cases per
  backend, wire/entry integration, fresh native build/audit, rejection of a
  renamed required invariant, rejection of reversed runtime results by the
  entry proof and rejection of NUL-guard removal by the concrete path proof.
  Previous published products/receipts survive each rejected change.
- `build/workspace-source-invariant-regression.log`: all nine deletion cases
  for descriptor and workspace invariants reject before publication, including
  the pre-existing workspace invariants.

The source policies now classify 50 required production invariants across 13
library roots, plus one separate descriptor proof-client invariant. This is a
coverage inventory, not a claim that all modules have substantive invariants.
The workspace decision slice of gap 3 is now implemented; CIDR/guest translation
and the fd/native-law refinements remain. End-to-end security specifications,
other Native semantics/loops, all-module invariant enforcement, typed links,
remaining arithmetic, EL0/timers, complete TCB receipts and broker/Pantheon work
remain open.

The production refresh for this Source workspace change is now running with
the normally installed Soma `4fd4fd81f4`: `make -C unikernel soma-products`
followed by `make -C unikernel audit-soma`. Logs are
`build/workspace-source-production-build.log` and
`build/workspace-source-production-audit.log`; the shell records terminal
status in `build/workspace-source-production-exit.txt` only after completion.
`build/workspace-source-runtime-before.json` snapshots all 1,156 runtime
products before publication. This full pass and subsequent link/differential
checks are not yet claimed complete. No running image/application was restarted.

## Production validation, allocation regression and compiler correction

The first full Source-workspace build and fresh audit completed with exit 0
under Soma `4fd4fd81f4`: 387 extractions per pass, with exactly the three
workspace ML/Mli/bindings products changed and the other 1,153 runtime products
unchanged. `build/workspace-source-initial-validation.json` records that state.
The existing Dune build directory initially reported missing cached modules/test
sources despite their source files being present. A fresh isolated build
directory linked the image, but the unchanged workspace differential suite
then rejected a large-path allocation regression. Those failed runs are kept
as failed evidence, not reclassified as passes.

Inspection found two custom nat-eliminator handler closures allocated per
scanned byte. Soma `760ad57ded` adds the generic opt-in identity annotation
`Native.direct_nat_cases`. The printer lowers only regular zero/successor cases
under the exact standard nat/int/constructor/eliminator realization to direct
branches, binding the scrutinee once and the predecessor locally. It executes
the checked Source bodies, not an opaque native scanner. Unannotated code,
different nat representations and custom eliminators retain their original
printing. The scanner agreement/bounds proofs still pass with no new axiom.

`build/direct-nat-conformance.log` covers both backends, local/global captures,
nested cases, function results, single scrutinee evaluation, effects and exact
exception identity; both a different integer representation and nonstandard
successor eliminator retain their own supplied semantics.
`build/direct-nat-scan-conformance.log` passes the 103,442 scanner cases per
backend and requires two-megabyte no-match/no-separator scans to allocate less
than 4 KiB. `build/direct-nat-workspace-regression.log` passes the concrete
workspace native publication/proof/runtime/gate checks.

After normal installation, rebuilding/auditing the actual three workspace
products and linking the image succeeded. The **unchanged** workspace
differential suite now passes all 315,658 comparisons per backend, including
wire/entry/limit/ordered-fault behavior and the original 16/64 MiB allocation
threshold. For a 64 MiB nonseparator path, native allocations are 192 B for
the original and 248 B for Source; bytecode allocations are 328 B for each.
Separator-heavy allocations also satisfy the original threshold. Evidence:
`build/direct-nat-production-build.log`, `build/direct-nat-production-audit.log`,
`build/direct-nat-production-link.log`,
`build/direct-nat-production-differential.log` and terminal exit 0 in
`build/direct-nat-production-link-exit.txt`. No golden assertion was weakened.

The final full graph build/audit with the fixed compiler is running separately:
`build/workspace-source-final-production-build.log`,
`build/workspace-source-final-production-audit.log` and terminal status in
`build/workspace-source-final-production-exit.txt`.
`build/workspace-source-runtime-fixed-before.json` snapshots the 1,156 approved
runtime products before that pass. Its completion and complete receipt links
are not claimed until the running process finishes and the results are checked.

## Source IPv4/CIDR foundation, not yet production integration

Soma `b191b6d2a0` adds `IPv4`, a Source dotted-quad/prefix parser and CIDR
membership library using binary `Z`. Typed addresses are in `[0,2^32)` and
prefix widths are at most 32. Sixteen closed results establish exact network
interval membership, aligned/bounded block sizes, `/0` and `/32`, subnet
containment, separated-prefix nonoverlap, digit/accumulator bounds and cursor
progress. `build/ipv4-assumptions.log` reports no logical assumptions for these
proofs; there is no extra word axiom.

The parser preserves the actual installed `Ipaddr.V4` grammar, error ordering,
positions and 63-bit wrapped decimal accumulation. This includes long wrapped
spellings accepted by that existing parser; it is not a silently stricter
numeric spelling policy. `build/ipv4-conformance.log` records 344,098 actual
parser/error/CIDR comparisons per backend, every prefix width, boundary octets,
random binary inputs and wrapped spellings. Geometry proofs are substantive;
the parser proofs currently establish bounds/progress, not a complete input-
grammar correctness theorem or native-runtime refinement.

Production inspection confirms that the egress policy uses `Ipaddr.V4` for
both parsing and membership. The Source library is **not yet wired into that
policy**: typed integration, matching native exception construction, entry
security proofs and the remaining parser/arithmetic refinements stay open.
It does not narrow the current egress implementation or introduce a Kykeon
adapter. Guest translation, other native laws, all-module invariants, typed
links, remaining arithmetic/security/loop proofs, EL0/timers, complete TCB
receipts and host/Pantheon work also remain open.

## Source IPv4 byte grammar and acceptance/rejection correctness

Soma `375a72b96f` adds 33 results, bringing the IPv4 library to **49 closed
results**. The specification now identifies decimal characters independently
by ASCII codes 48–57 and proves the runtime classifier agrees for all bytes.
Decimal spans describe the actual input bytes and their left-folded modular
value, rather than scanner transitions. Tokens require a nonempty maximal span
inside the input; octets also exclude leading-zero decimal spellings.

The dotted-quad grammar requires four tokens, exact dot delimiters, every
value in `[0,255]` and the exact address polynomial. The prefix grammar adds
the slash and decimal width in `[0,32]`. Both whole-input languages require
the final cursor to equal the input length. Soundness and completeness connect
the actual `IPv4.of_string`/`prefix_of_string` functions to those grammars and
their numeric values. Rejection is equivalent to the absence of any grammar
witness. No constructor-proof equality or proof-irrelevance axiom is needed.

The legacy 63-bit decimal wrap remains explicit in both implementation and
specification. These proofs do not silently harden the accepted numeric
spelling policy. Exact failure reason/precedence/message refinement is still
tested rather than proved; compiler/extraction refinement, runtime counter
representation and production egress entry integration remain open.

Evidence from the isolated compiler installation:

- `build/ipv4-grammar-preview-build.log`: library and preview install pass.
- `build/ipv4-grammar-assumptions.log`: all 49 IPv4 results have no logical
  assumptions, and all existing semantic/control/text/storage/crypto/cast
  inventory groups pass their explicit allowed-assumption checks.
- `build/ipv4-grammar-differential.log`: unchanged actual parser/error/CIDR
  suite passes 344,098 comparisons in both native and bytecode modes.
- `build/ipv4-grammar-mutations.log`: unchanged Source library checks; six
  corruptions are rejected at the corresponding proof: wrong digit classifier,
  wrong decimal accumulation, omitted octal guard, wrong address polynomial,
  wrong delimiter and ignored trailing input.

No production Kykeon source or native binding was changed in this step. The
normal compiler remains `760ad57ded` while its already-running production
refresh finishes. The IPv4 implementation is still a separately proved
foundation awaiting egress integration; this does not close gaps 3 or 6.

## Fixed-compiler full production build and receipt checks

The final full build with Soma `760ad57ded` completed **387 extractions**.
All 1,156 runtime ML/Mli products match the fixed approved baseline; only the
three workspace products differ from the original pre-migration baseline.
The native closed-module inventory's 1,154 unit receipt hashes, their output
hashes and configuration hashes all match. The seven outer boot unit receipt
links and output/configuration hashes also match.
`build/workspace-source-final-production-build-validation.json` records these
checks and the linked image hash. The earlier unchanged 315,658-case workspace
suite per backend remains applicable because its checked runtime products are
unchanged.

The fresh full audit subsequently completed with exit 0 and 387 extractions,
matching the full build's 387. All receipt/output links and the 1,156-product
baseline were rechecked after the audit. Evidence is recorded in
`build/workspace-source-final-production-validation.json` and terminal exit 0
in `build/workspace-source-final-production-exit.txt`. These receipt checks do
not attest the entire linked image/toolchain TCB. All other rows of the scope
table remain active.

## Production egress decisions in Source

`boot_outer_services.assemble` now installs the callback defined by the new
Source `boot_egress.policy_program`. The old native IPv4 address/prefix types,
parse callbacks, prefix-membership callback, record builder and untyped
`Lx.Boot_policy.egress_policy_with` link were removed from that caller's
bindings. The existing generic Boot_policy API remains for compatibility, but
it no longer implements the production boot egress decision.

The new policy parses prefixes and queried addresses with `Soma.IPv4`, scans
slashes/colons with `TextScan`, and checks the actual CIDR geometry in Source.
It retains the empty-list unrestricted policy, exact two-field port syntax,
port-conversion-before-prefix error order, left-to-right configuration parsing,
legacy wrapped decimal spellings and signed native ports without a new cap.
The only native egress configuration bindings are `Stdlib.int_of_string` and
construction of the existing `Ipaddr.Parse_error`. Source formats the error
messages, with `Native.Nat_decimal` for error positions. Native exception slot,
payload identity and configuration/query error phase are checked by tests.

Two required quantified invariants prove both directions of the actual Source
query decision: a restricted allowance has a successfully parsed address in the
input grammar and an actual rule whose exact network interval contains it and
whose optional port passes the existing word-equality primitive; conversely,
such a rule permits the query. The port specification states that primitive
check independently of the executable helper, so removing the check fails a
proof. Four other required properties cover unrestricted behavior, malformed
addresses, empty restricted rules and the port helper contract. Their only
reported logical assumption is the existing kernel word type. No new native
law, arithmetic proposition, handwritten OCaml or adapter was introduced.

The production policy inventory is now 52 required invariants across 14 Source
policy modules (the prior 13 library roots plus the imported boot egress
module), with the descriptor proof-client invariant counted separately. This
is still not all-module substantive coverage.

Evidence with normally installed Soma `375a72b96f`:

- `build/egress-source-production-build.log` and
  `build/egress-source-production-audit.log`: all seven boot roots build and
  pass a fresh native audit. All 1,156 library runtime products are unchanged;
  all seven boot inventory receipt/output/configuration links match.
- `build/egress-source-production-link.log` and exit 0 in
  `build/egress-source-production-exit.txt`: the actual image links in the clean
  isolated Dune directory. Image SHA-256 is
  `11e42ae535acd80ecc4d994211fbe077862f72475c144ebfc39568f8a50078c7`.
- `build/egress-source-integration-regression.log`: the concrete Source entry
  used by the boot caller passes **214,723 comparisons per backend**, including
  every CIDR width, signed ports, binary/wrapped inputs, configuration faults
  and exception identity/phase. The actual boot graph requires the imported
  geometric invariant; deleting it or bypassing CIDR, port or malformed-address
  checks is rejected, preserving the prior publication and receipt.
- `build/egress-source-vm.log` and `build/soma-egress-native/console.log`: an
  offline isolated VM boots the actual image and tests `connect(2)` at both
  boundaries of a host-bits-set `/8`, the separate `/32` rule, excluded addresses
  and wrong ports. Allowed nonblocking connects start; denied ones return
  `EACCES`. No existing application or marketplace was restarted by these tests.

`build/egress-source-production-validation.json` records the result. CIDR and
address decision implementation is now Source in the production path, not
merely in an isolated library. Complete configuration-effect and native port
conversion/exception refinement, the syscall-to-policy/packet-transport proof,
cross-module typing, compiler/extraction refinement and EL0 isolation remain
open. The model-free VM and differential checks are evidence, not proofs of
those remaining properties. Guest translation and all other scope-table rows
also remain active.

## Guest translation inventory correction and checked-span prerequisites

Inspection traced the actual guest page provider rather than treating the
name `native_page` as an external decision implementation:

- `guest_layout_native.definition` defines the window's page callback and
  immutable low/high/delta/COW fields.
- `kernel_high_init.make_high_operations` installs the supplied Source page
  provider into that record. `kernel_memory_root.providers` supplies
  `Kernel_shared_maps.page_for`.
- `kernel_shared_maps.page_for` reads the process state and calls
  `Kernel_memory.page`/`perform`, whose page/reservation/COW decisions already
  live in `kernel_memory.soma`.
- `guest_public_runtime.build_native` still connects those fields to the
  `Guest_memory.intrinsics` record through opaque native getters/builders.

Thus the remaining translation gap is not an unported handwritten page
algorithm. It includes those untyped links, page-table/native-effect
refinement, missing arithmetic bounds and traversal contracts. No replacement
adapter or redundant resolver was introduced.

A probe of the actual published `Guest_memory.step` found a concrete arithmetic
counterexample in both native and bytecode code. With a captured space,
`beginning = position = 4611686018427383808` and
`stop = 4611686018427383809`, the request length is one. Its paged run-end
formula wraps to the signed minimum; taking the signed minimum and subtracting
the starting position yields a callback count of **4096**, exceeding the
request. Evidence is in `build/guest-memory-boundary-counterexample.log`.
The probe stubs the page resolver; it does **not** establish that the real
page-table provider maps this address or that this is an exploitable memory
access. No production theorem was added to require preserving the bug.

Soma `189e94c3d1` adds two generic Source libraries as prerequisites:

- `CheckedArithmetic`: checked mathematical addition/subtraction/multiplication,
  proof-carrying nonnegative spans with representable exclusive endpoints,
  checked `offset + count * stride`, and cursor/slice bounds. The 16 results
  include soundness, completeness and rejection, not only one-step equations.
- `PageGeometry`: exact binary-integer page base/offset/end, earliest future
  region boundary selection, forward progress, page enclosure, stable region
  comparisons and strictly decreasing remaining distance. Its pure partition
  uses input-derived structural recursion and is proved to cover the span
  consecutively, with positive chunks, exactly the requested total length and
  bounded callback offsets/counts. There are 23 checked results.

These are binary `Z` implementations; they do not first execute wrapping word
operations. The carrier bound is the actual 64-bit OCaml signed-int profile,
not a new application cap or arbitrary fuel. The partition's structural budget
is derived from the actual span length and proved sufficient. It is a pure
specification/testable implementation, not a replacement that preallocates all
chunks ahead of effectful callbacks.

Evidence from the isolated compiler installation:

- `build/page-geometry-preview-build.log`: library/preview install passes.
- `build/checked-memory-assumptions.log`: all 16 arithmetic and 23 geometry
  results have empty logical-assumption sets; all existing contract groups
  also pass their explicit inventories.
- `build/checked-memory-conformance.log`: 28,205 actual extracted comparisons
  per backend against independent Int64 arithmetic, bit masks, overflow guards
  and coverage observations, including signed extrema, negative/zero lengths,
  scaled endpoints and the final-native-page wrap case.
- `build/checked-memory-mutations.log`: wrong addition, nonforward page end,
  nonforward region boundary, oversized piece and empty partition are rejected
  by the corresponding proofs; both unchanged library baselines check.

The production guest traversal has **not yet been changed**. The counterexample
remains pending the actual native-word conversion/endpoint, fault and traversal
integration. PrimInt63/Z refinement, page-table and physical-buffer validity,
native callback/fault behavior and complete `strlen`/peek/poke entry proofs
remain open. The production invariant count remains 52; these library results
do not substitute for a required substantive invariant on `guest_memory` or
other uncovered modules. All other scope-table rows remain active.


## Production page-piece wrap correction and required numeric contracts

`guest_memory.traversal_step` now obtains its callback count and next endpoint
from `piece_window`. For a paged, nonempty representable current span,
`checked_page_piece` builds the shared `CheckedArithmetic` span and computes the
minimum of its remaining length and the binary-integer page distance. It takes
that minimum before encoding the count with the computational
`Uint63Axioms.of_Z` definition. Consequently an unrepresentable exclusive page
end is never mistaken for an earlier endpoint. The prior one-byte request at
`4611686018427383808` now produces a one-byte callback and the correct next
position.

The page/field observations still precede translation and callback execution in
the same order; the captured space is retained. Nonpaged pieces, direct raw
calls without a captured space, scalar/run-end exports, `strlen` and the checked
helper's fallback retain their prior implementations. This step does not yet
validate every initial guest pointer/length or change all legacy wrap behavior.

The required `checked_page_piece_is_bounded` invariant establishes that every
successful helper result has positive size, is no larger than the remaining
Source-decoded span or 4096, and supplies exactly the stated word encoding.
`checked_page_piece_accepts_span` proves every nonempty representable Source
span gets a result, ruling out a vacuous always-None implementation.
`checked_piece_uses_bounded_count` pins use of that result by the actual traversal
callback and next state. The former active-piece trace equation was updated to
name `piece_window`, rather than falsely assert preservation of the old faulty
count calculation. The source policy requires 24 other properties and one
invariant, with only the existing kernel word type reported as a logical
assumption. No new arithmetic proposition, adapter or handwritten production
OCaml was introduced.

This is a concrete Source numeric bound and encoding-origin contract, not an
unproved assertion that decoding the resulting machine count equals the
mathematical size. General word conversion/operation refinement remains a TCB
boundary. The updated [TCB inventory](TCB.md) states it explicitly; the full
physical memory and Native-loop correctness requirements remain open.

Evidence with normally installed Soma `189e94c3d1`:

- `build/guest-page-count-production-build.log` and
  `build/guest-page-count-production-audit.log`: actual two-unit native
  publication and fresh audit pass. `build/guest-page-count-production-link.log`
  and exit 0 in `build/guest-page-count-production-exit.txt` establish the image
  and actual differential executables link.
- `build/guest-page-count-native-differential.log` and
  `build/guest-page-count-bytecode-differential.log`: **67,066 comparisons per
  backend**, including complete bounded fault prefixes, reentry, live scope
  rereads, buffer aliases and exact Weak/GC/Lwt-context traces. The original
  frozen oracle is untouched. An independent corrected test policy is used for
  page pieces; every observation differing from the legacy oracle must belong
  to the known positive final-page case. Eleven cases per backend exercise that
  intentional correction; unrelated tested observations remain equal.
- `build/guest-page-count-boundaries.log`: **28,669 checks per backend** of the
  actual published helper/step count and next position, covering every usable
  final-page offset and ordinary page splits. Positive counts stay inside the
  requested remainder. The last offset without a representable nonempty span
  is also checked as an empty helper result.
- `build/guest-page-count-gate-regression.log`: native fresh build/audit and
  assumption inventory pass; removing the required invariant, oversizing the
  mathematical count or ignoring the checked count in the real step is rejected
  with publication/receipts unchanged. An always-None helper is also rejected
  by required completeness even after its vacuous numeric bound is supplied
  with a valid trivial proof.
- `build/guest-page-count-long-native.log` and
  `build/guest-page-count-long-bytecode.log`: 100,000 translated pieces and
  string-length chunks retain offsets/results and bounded stack use.
- `build/guest-page-count-kernel-vm.log`: the actual image passes the offline
  kernel policy, driver and program/stdio suites. These run disposable test VMs;
  no existing application or marketplace was restarted.

Only `guest_memory.ml` and `.mli` had changed in the approved 1,156-product
library baseline. The first complete refresh exposed an obsolete graph
selector: the earlier Source egress rewrite no longer emits its private
`ip_error` variant. The closed graph correctly rejected the absent artifact.
That unused publication/unit was removed from the graph and its generated
output and receipts deleted; its extraction root remains checked. The current
library contains 1,155 runtime ML/MLI products and 1,153 compiled inventory
units (the two catalog files are compile-time inputs).

The repaired full production build and fresh audit both passed (exit 0), with
all 387 roots checked independently in each pass:
`build/guest-page-count-repaired-full-build.log`,
`build/guest-page-count-repaired-full-audit.log` and terminal status in
`build/guest-page-count-repaired-full-exit.txt`.
`build/guest-page-count-runtime-approved.json` snapshots the 1,156 approved
products before removing the obsolete variant. The repaired snapshot
`build/guest-page-count-runtime-repaired-approved.json` confirms all remaining
1,155 products are byte-identical to that approved baseline.
`build/guest-page-count-repaired-receipt-links.json` records a further check of
2,460 library and eight boot receipts: configuration hashes, exact assembled
bytes, whole-artifact hashes, verification links and inventory-to-unit receipt
hashes all match. The boot inventory has seven units. This validates the
checked source graph; the complete linked TCB receipt requirement remains open.

The policy inventory now counts 53 invariants across 15 production Source
policy modules. It remains far short of substantive all-module coverage.
Initial/wrapped spans, `strlen` result bounds, actual word-level advancement,
raw backing-buffer enclosure, page-table/physical mapping correctness and
all-execution memory entry proofs remain open. All other scope-table rows also
remain active.

## Typed Guest provider records and a producer/consumer invariant

`guest_public_primitives` now imports the checked `guest_memory.intrinsics`
and `storage` records through native record aliases. The two opaque external
type families and native record builders are gone. `guest_public_runtime`
constructs the actual Source records, retaining getter initialization order,
the original field functions and the existing zero-offset adaptations. The
canonical native record aliases check the producer's complete layout and field
types without converting or copying borrowed records.

Soma `74c38b8a0b` fixes a prerequisite: an alias of a record with implicit type
parameters must preserve its complete type constructor rather than instantiate
those parameters. Its native/bytecode fixture covers implicit, mixed and
singleton records, a closed cross-module call theorem, unrelated generic
instantiations, physical record/function identity, exact callback faults and
natural Weak release. Existing native record alias regressions also pass.

The required `typed_address_piece_respects_configured_window` invariant uses
the real producer's `step`, `checked_page_piece` and numeric bound. For an active
position in the consumer's configured paged window, a successful checked piece
produces the stated callback/offset/encoding and a positive size within the
remaining decoded span. Swapping the two same-typed configured bound functions
breaks this proof; typing alone cannot detect that swap. The only reported
logical assumption is the existing `PrimInt63.int` type. This is a conditional
cross-module Source contract, not an end-to-end physical memory safety proof.

Evidence with normally installed Soma `74c38b8a0b`:

- `build/guest-typed-records-production-build.log` and
  `build/guest-typed-records-production-audit.log`: the actual 15 selected
  publication targets, across three extraction roots, build and freshly audit.
  This includes both canonical record modules and four support manifests now
  published by the authenticated native graph.
- `build/guest-typed-records-production-fixture.log`: native/bytecode checks of
  actual configured fields, Source function and backing-buffer identity,
  primitive aliases, zero-offset adaptations, complete public signatures and
  aliases, generic continuations/scopes, faults and resumed context, exact
  public-call allocation and natural separate-field Weak ownership pass.
- `build/guest-typed-records-production-gates.log`: real graph build/audit and
  assumption inventory pass. Missing the required invariant or swapping the
  configured bounds is rejected before publication, preserving outputs and
  receipts. The combined targeted validation exits 0 in
  `build/guest-typed-records-targeted-exit.txt`.

Five preexisting runtime products change and two canonical record modules are
added; the native graph's compiled inventory declares 1,155 units. The first
full native build passed. The isolated image/test phase then rejected the
removed egress variant still named by a legacy host-test module list, before
VM tests or the full audit ran. That test list is now native graph-owned:
`test_native_schema` publishes the 526 current schema modules, and the host
Dune test library reads `build-info/test_native_schema_modules.sexp` instead
of the stale legacy file.

The repaired full build, isolated unpromoted image link, native/bytecode
differential executables, disposable VM suites and fresh full audit all passed
(exit 0 in `build/guest-typed-records-repaired-full-exit.txt`). Each native
build/audit pass checked 387 roots. Both differential backends passed 67,066
comparisons, including ordered faults, live scope rereads and Weak/Lwt traces.
The offline kernel, driver and program/stdio suites also passed.

`build/guest-typed-records-repaired-receipt-links.json` records 2,469 library and
eight boot receipts with matching configuration, artifact, assembled byte,
verification and inventory links. The runtime inventory contains 1,155 units;
the host-test schema inventory contains 526. All 1,157 runtime products are
snapshotted in `build/guest-typed-records-runtime-approved.json`; exactly the
five named preexisting products changed and the two record modules were added.
The isolated image is SHA-256
`6afe0a4cebd380f0efce838e8618ad8e3bbc111ca90a9e41e85f89af9c1035e0`.
The live calculator's image remains byte-identical at
`601c09e9a355d72f23c908739b0b4882ad217b8010856e83ceba794d41413d26`.
`KYKEON_IMAGE` lets the offline runner select the isolated image without
replacing it.

Production policy coverage is now 54 invariants across 16 modules, plus the
separate descriptor proof client. The remaining Guest function imports, other
string-based module links, full Native execution/word refinement, physical
mapping correctness and every other open scope-table requirement remain open.
No handwritten production OCaml, adapter or new axiom was introduced.

## General checked-word bridge and actual Guest piece/step bounds

Soma `c7e2f40482` adds `CheckedWord`: in-range word encode/decode round trips,
decoding injectivity, signed comparison specifications, non-overflowing native
arithmetic refinement, checked binary-to-word conversion/arithmetic and checked
pointer/count/stride advancement. All guards precede encoding or wrapping.
Its 25 results use **existing** Rocq primitive laws, rather than introduce new
axioms or assert extraction correctness. The exact per-theorem inventories are
versioned in Soma's `soma_checked_word.assumptions.json`; these are not claimed
as assumption-free proofs. `build/checked-word-conformance.log` records exact
inventory checks, a Source gate rejection when a needed law is omitted,
77,558 comparisons per native/bytecode backend against independent Int64
guards, and four changed implementations rejected by their proofs.

The numeric proofs now belong to the production `guest_memory` module itself.
Its Source policy requires three additional invariants:

- `piece_window_is_forward_and_bounded`: every valid nonnegative decoded
  current span, for any provider/space, gets a positive decoded machine count,
  an exact machine endpoint increment and an endpoint within the requested
  stop. Both paged and nonpaged branches are covered, without assuming the
  provider's region fields are ordered.
- `active_piece_callback_span_is_bounded`: the actual `step` emits the stated
  callback/continuation, its decoded offset is position minus the beginning,
  offset plus count stays within the requested span, and remaining decoded
  length strictly decreases without becoming negative.
- `bounded_pieces_program_is_total`: under a valid decoded initial span and an
  explicit totality premise for callbacks on bounded virtual slices, the
  actual `pieces_program` is universally total in `NativeSemantics`' small-step
  relation. It returns unit or propagates an exception. The proof covers both
  captured-space and no-space paths and the real `Native.Loop`, using
  `NativeControl`/`NativeTotal`. Its well-founded measure is the decoded remaining
  length; it adds no runtime fuel, evaluator, cap or replacement traversal.

The old standalone proof client and its graph were removed after absorbing the
proofs into the producer. These obligations now gate direct native publication
and the existing default build/audit; a separate optional check cannot be
forgotten. The producer and its two typed importers explicitly declare the
existing word type plus 12 existing unsigned/signed specification laws. Each
proof's actual assumption set remains separately recorded.

The new theory was installed normally without changing any of the 1,519
previously installed binaries, plugins or compiled theories, as recorded in
`build/checked-word-theory-only-install-validation.json`. The normal compiler
passes targeted production publication/audit in
`build/guest-word-production-build.log` and
`build/guest-word-production-audit.log`. All 1,157 runtime products are
byte-identical to the fully image/VM-tested typed-record baseline, and all 25
prior Guest property/invariant fingerprints and assumption sets are identical.

`build/guest-word-production-gates.log` rejects omission of each new required
invariant or a needed signed-comparison law before publication. Nonpaged zero
counts, nonforward boundaries and backward advancement fail in the new numeric
obligations after the earlier proofs check. A scalar driver that spins instead
of executing the traversal step fails specifically in the new Native totality
proof, despite the earlier trace and window proofs still checking. Published
outputs and receipts remain unchanged on rejection. The prior page-count and
typed-record regressions also pass, including missing invariants, oversized
counts, unused encodings, vacuous always-None helpers and swapped configured
bounds.

The full default native build and fresh audit passed (exit 0 in
`build/guest-word-full-exit.txt`), checking all 387 roots in each pass.
`build/guest-word-full-receipt-links.json` verifies 2,469 library and eight boot
receipts, including source-configuration, exact artifact/assembly bytes,
verification and inventory links. The runtime inventory contains 1,155 units
and the host-test schema inventory 526. All 1,157 runtime products and all 25
prior Guest property/invariant fingerprints are unchanged. The runtime byte
comparison permits reuse of the validated isolated image and its
native/bytecode/VM evidence; the live calculator image was not replaced.
Production coverage is now 57 invariants across 16 modules, plus the single
descriptor proof-client invariant.

The totality premise has not been established for the actual raw/recursive
memory callbacks. It neither guarantees valid physical mappings nor rules out
faults in native intrinsic functions through extraction. Public entry points
still need to validate initial spans rather than merely meet a proof premise.
`strlen`, other input-driven loops, physical buffer/mapping safety, extraction
refinement, all other syscall/ELF/futex/allocator obligations and every other
open scope-table row remain active.

## Typed Native tables, owned progress and conformance boundaries

Soma `3700d35d1a` adds the word/string-key table model and integrates all six
actual Native table constructors into the existing typed heap. The pure model
retains lookup order among equal keys, stores the incoming replacement binding,
and removes only the first duplicate. Its twelve results establish readback,
other-key frames, payload membership and duplicate behavior. All value types
remain generic. Other key domains have no rule or arbitrary equality oracle.
Existing external `Hashtbl.*` bindings remain foreign until explicitly refined
or migrated to these typed Native constructors; this model does not silently
certify those bindings.

Eleven `NativeTableSpec` results establish owned update witnesses, one-step
termination, universal totality for each operation from typed heap evidence,
and replace/find and missing-key execution witnesses. The universal totality
postcondition here is `True`: it proves progress and termination, rather than a
stronger universal value postcondition. Lookup laws and stated relational
execution witnesses provide the functional specifications. The existing
unsupported unit-key negative totality result remains checked. Typed views
avoid dependent type injection, proof irrelevance, erased stores and casts.

Heap frames now cover tables versus references, arrays, buffers and other
table identities. All prior world well-formedness, storage-bound and backend
preservation results compile for the enlarged step relation. The contract
fixture checks 63 semantic results (12 additional ones) and the previously
checked Native total/control/word/text and other contract groups. The new
fixture checks exact per-theorem assumptions for all 23 table results, including
the existing kernel equality laws where used. Source publication rejects an
omitted equality law. No axiom or handwritten production Kykeon OCaml was added.

`build/native-tables-conformance.log` records 120,021 table observations on each
of native and bytecode OCaml. These use the actual extracted six Native
operations, random seeds, signed-extreme word keys/capacities, binary strings,
older duplicate bindings, generic payload/function aliases, exact callback
faults and natural key-retention/release observations. Three faulty pure
implementations are rejected by their corresponding proofs. The fixture also
requires an unsafe mutable-key counterexample: changing a string through a
`Bytes.unsafe_to_string` alias can move its hash to a different bucket while the
native table retains the old placement. Immutable Source lookup then disagrees
with native lookup. Selecting a supported key type does not establish a native
representation invariant or exclude this mutation.

The exact-assumption, storage and string regressions pass in
`build/native-tables-all-contract-assumptions.log`,
`build/native-tables-storage-regression.log` and
`build/native-tables-text-regression.log`. The actual production Guest word/
loop obligations, omission/law checks and rejecting mutations pass unchanged
against the preview library in `build/native-tables-guest-word-gates.log`.
The full default native build and fresh audit both passed all 387 roots
against the isolated preview installation (exit 0 in
`build/native-tables-full-exit.txt`).
`build/native-tables-full-receipt-links.json` checks 2,469 library and eight
boot receipts, their exact artifact/assembly/verification/inventory links,
1,155 runtime units and 526 host-test schema units. All 1,157 runtime products
remain byte-identical; the installed calculator image is still SHA-256
`601c09e9a355d72f23c908739b0b4882ad217b8010856e83ceba794d41413d26`.

All 28 prior Guest proof assumption sets are identical, and 27 contracts and
witnesses are byte-identical. The dependency-sensitive contract and witness of
`bounded_pieces_program_is_total` intentionally change: `NativeTotal.total`
now refers to the enlarged `step` relation and typed heap. The Source theorem,
proof and program are unchanged, and the stronger relation was freshly checked
by the kernel. `build/native-tables-reviewed-guest-contract-change.json` pins
and explains the single reviewed old/new fingerprint pair. This is not treated
as an unexplained hash mismatch or an unchanged contract.

Native hash/equality/representation refinement, mutable-key exclusion or an
appropriate model, other key domains, seed consumption, physical allocation/
GC/lifetime refinement, remaining constructors and all other scope-table rows
remain open. The live calculator image was not rebuilt or restarted.

## Futex numeric bounds and actual Native entry total correctness

Kykeon `a1c3391` and `c69f323` were reviewed in the isolated
`verification-futex-bounds` worktree, then integrated into this checkout in
`42d3b37` after the full table-semantics validation finished. The existing
`kernel_lifecycle` producer policy now requires five additional invariants:

- exact, nonwrapping count growth over every finite scan history;
- the wake-count bound for completed observations of actual scan actions;
- the same bound for every finite prefix of wake requests emitted by the
  actual action, including a prefix ending before a callback returns or throws;
- conditional universal total correctness of the actual futex `Native.Loop`;
- conditional universal total correctness at the actual exported `wake_waiters`
  entry, including its real callback-allocation prefix.

Zero and negative decoded limits permit no wake requests. Nonnegative limits
bound requests and returned decoded counts by the requested limit. The signed
increment cannot wrap even when the limit is `max_int`. Induction on the actual
pending waiter list supplies the well-founded argument without a runtime
counter, input cap, replacement evaluator or arbitrary fuel. The Native proofs
cover every permitted foreign result, heap change and exception outcome,
rather than selecting one successful path.

The five relevant foreign calls have explicit progress hypotheses:
translation, waiter lookup, wake, removal and storage. These hypotheses have
not been discharged against the actual native providers. Native `Invoke`
models them as atomic transitions. Physical callback termination, ABI argument
conversion, compiler/runtime refinement, table consistency and other lifecycle
branches remain open; no whole-program or heap-wide foreign progress oracle is
introduced. `docs/FUTEX-WAKE-BOUNDS.md` gives the exact scope.

Soma `e6f5e6c65f` provides the missing generic callback-allocation composition
rule in `NativeAllocation`. Four checked results identify the actual next-id
handle, stored self-referential body and resulting heap; compose the
continuation at that handle/world; and require its actual postcondition.
Allocation does not execute its stored body or certify calling it. The
kernel fixture rejects false postconditions, dropped allocation state and
wrong continuation handles. All four results pass the existing explicit
kernel-primitive assumption inventory, with no new axiom, erased store,
proof irrelevance or native evaluator. It is installed through normal Soma
`@install`, alongside the validated typed table model.

`build/futex-native-canonical-gates.log` records successful real producer
publication and fresh audit with the normal installed compiler. Omitting any
of the five invariants or a required primitive law fails before publication.
Backward addition and unsigned limit comparison fail in the new numeric proof
after the earlier trace/history proofs pass. A spinning actual done-step fails
the new loop proof after earlier numeric proofs pass. Replacing the actual
exported driver by a spinning loop fails specifically in the entry proof,
after the earlier trace, numeric and loop proofs check. Published products and
receipts remain unchanged on rejection.

The actual extracted `wake_waiters`/`perform` executors pass 38,946 checks on
each backend for signed extremes, near-overflow counts, 100,000 waiters, FIFO
survivors, issued requests, exact callback fault identity and partial wake
effects. The producer runtime artifacts and all 27 prior lifecycle contract/
witness/assumption fingerprints are unchanged. Its new invariants use only the
existing word type and four existing laws: `Sint63Axioms.leb_spec`,
`Uint63Axioms.add_spec`, `sub_spec`, `ltb_spec`. Native and bytecode tests remain
conformance evidence, not a substitute for provider refinement.

`build/native-allocation-fixture.log` and
`build/native-allocation-normal-fixture.log` record the generic allocation
boundary/mutation checks on both installations;
`build/native-allocation-contract-assumptions.log` checks the four new results
and every previously inventoried contract group. Production policy coverage is
now 62 required invariants across 16 modules, plus the separate descriptor
proof-client invariant, inventoried in
`build/futex-native-required-invariant-inventory.json`.

The full default build/audit logs each contain all 387 roots. On resumption,
the original process handle and its exit code were no longer retained. A fresh
read-only audit completed with observed exit 0 and all 387 roots in
`build/futex-native-confirmation-audit.log`. The result file distinguishes that
observed exit from the unavailable old build exit, rather than inferring it.
`build/futex-native-full-receipt-links.json` validates 2,469 library and eight
boot receipts, 1,155 runtime units, 526 host-test schema units, unchanged bytes
for all 1,157 runtime products and unchanged fingerprints for all 27 prior
lifecycle proofs. The live calculator image remains unchanged. All other
scope-table rows remain active.

## Deferred mapping arithmetic case: confirmed high-region endpoint wrap

The next input-validation work has a concrete unfixed counterexample in
`kernel_mapping.mmap`. With the actual high-region bounds (8 GiB to 1 TiB), a
positive already-page-aligned length of `4611686018427383808`, anonymous/private
flags 34 and a provider reply whose next cursor is the high-region base, the
current code emits `Mapping_high_next (-4611686009837457408)` instead of
rejecting the oversized span. Its initial length/rounding guard passes; the
later endpoint addition wraps before the signed upper-bound comparison.

`build/mapping-high-cursor-overflow-probe.json` pins the current Source hash,
arguments, provider reply and native/bytecode observations. The isolated probe
at `.coordination/mapping-overflow-probe/probe.exp` is kernel checked against
the actual imported policy and proves that the emitted next cursor is negative
although the requested length is positive. Both actual extracted backends
produce the same action. This observes the emitted action, without executing
its native heap update or attempting the enormous allocation. It is evidence
of remaining work, not a completed correction.

The user requested continued nonbreaking work and reversal of anything that
breaks the existing stack. Runtime policy changes to this case are deferred;
the current pass adds proofs and checks unchanged generated runtime bytes.
Future correction still requires high-region alignment/span checks and the
related `mremap`, `munmap` and `brk` contracts, preserving valid behavior and
reviewing intentional changes to overflow behavior explicitly.

## ELF header-row bounds with unchanged runtime behavior

`2c32217` adds two mandatory producer invariants in `elf_header`, integrated
into `verification-gaps` after isolated review. The executable definitions are
unchanged; only the Source verification policy, proof companion and test files
change. All eight prior property contract/witness/assumption fingerprints and
all ten extracted runtime artifacts are byte-identical to the previous producer.

`actual_table_row_reads_are_in_bounds` covers the actual `table_step` read tree
for every valid pending index, arbitrary header type, existing accumulator and
all field replies. Every u64/u32 request uses the original text and stays within
its length; construction resumes with one header prepended and the original
metadata/text. It covers reads at offsets 40, 32, 16, 8, 4 and 0 with widths 8,
8, 8, 8, 4 and 4 respectively. Its explicit precondition requires nonnegative
decoded offset/count, stride at least 48, a representable available length and
the mathematical bound `offset + count * stride <= available`. The 48-byte
minimum describes the bytes actually read, rather than asserting complete
ELF ABI validation. Both multiplication and addition are proved nonwrapping.

`table_index_advances_without_wrap` proves that every nonnegative pending index
below the decoded count advances by exactly one, stays nonnegative and does
not exceed the count, including the signed maximum boundary. The row predicate
connects that increment to the actual continuation. The proofs use the existing
word type and five existing unsigned laws (`add_spec`, `mul_spec`, `sub_spec`,
`ltb_spec`, `eqb_correct`); exact per-invariant inventories are checked.

`build/elf-header-bounds-reviewed-gates.log` records producer publication and a
fresh audit, missing-invariant/law rejection, rejection of an out-of-row read,
a skipped index, incorrect multiplication and an insufficient minimum stride.
The final rejection run completes normally and explicitly rejects interrupted
or timed-out compiler invocations as test evidence. The actual extracted table
executor passes 362,551 checks on each backend for read order/spans, Int64
address expectations, generic header aliases, exact callback faults, 10,000
headers and the signed-maximum index. Products and receipts stay unchanged on
rejection. No production OCaml, native adapter, runtime guard or new axiom is
introduced.

The parser's public entry has not been proved to establish the span premise.
Untrusted metadata rejection, reader implementation refinement, complete ELF
loading/ABI correctness and input-driven loop totality remain open. These
conditional bounds do not silently certify malformed files. Current production
coverage is 64 required invariants across 17 modules, plus the separate
descriptor proof-client invariant.

The complete default build and fresh audit each passed all 387 roots, with
observed exit 0 captured separately in `build/elf-header-full-build-exit.txt`
and `build/elf-header-full-audit-exit.txt`. Logs are in
`build/elf-header-full-build.log` and `build/elf-header-full-audit.log`.
`build/elf-header-full-receipt-links.json` validates 2,469 library and eight boot
receipts, their artifact/assembly/verification/inventory links, 1,155 runtime
units and 526 host-test schema units. All 1,157 runtime products remain
byte-identical to the validated baseline. All eight prior ELF and 27 prior
lifecycle property/invariant fingerprints are unchanged; the previously
reviewed stronger Guest Native-totality fingerprint remains the sole explained
Guest contract change. The installed image retains SHA-256
`601c09e9a355d72f23c908739b0b4882ad217b8010856e83ceba794d41413d26`.

The existing Dune ELF header and lifecycle-root suites also build and pass on
native and bytecode OCaml. `build/nonbreaking-existing-host-results.log` records
3,515 original-OCaml ELF comparisons per backend, including effects, promises,
cancellation and exact faults, plus lifecycle initialization, generic aliases,
physical equality, context/lifetime and allocation checks. The new test modules
do not disturb the existing host-test module inventory. No compatibility
failure requiring a revert was found. No image installation or restart was
performed; mapping runtime policy corrections remain deferred under the
current compatibility constraint.
