# Verification progress — 2026-11-26

The previous Source assembly work was fast-forwarded and pushed to `main` at
`b54ca3b`. This proof work starts there on `verification-invariants`.

The planning document was found as an untracked file in the separate
`verification-plan` worktree at `191d554`. Its original contents are preserved
in [VERIFICATION-PLAN.md](VERIFICATION-PLAN.md); the other worktree is untouched.
The plan is a useful backlog, not a verified audit. In particular, its claim
that effectively only the allocator requires named properties is stale:
280 of the 364 registered modules already require properties. Those properties
include trace equations and concrete examples, so this does not imply 280
modules have general correctness proofs.

## Implemented

Eighteen additional theorems are mandatory at generation time. Fifteen are
explicitly classified as general properties; three are concrete overflow
regressions. All proofs are checked by Soma. No trusted assumptions were added:
the allocator uses the existing primitive integer type and `Sint63Axioms.leb_spec`;
the other four modules use only the existing primitive integer type.

| Plan target | Change and theorem scope |
|---|---|
| A1 allocator | Reject negative reservation sizes, addition that decreases the requested address, rounding that decreases the endpoint, and reversed/out-of-bounds rounded intervals. Accepted reservations have ordered endpoints inside `[lo, hi]`, both as Boolean comparisons and signed `Z` bounds. The checks are unconditional in the supplied free list. |
| A2 mapping | Reject positive `mmap` lengths whose page rounding decreases their value. Prove rejection returns `Mapping_done (-22)` before any effect, and every other result requires a positive request with nondecreasing rounding. |
| A3 boot egress | Restricted acceptance is equivalent to a successfully parsed address and a member of the rules whose native prefix predicate and optional port predicate both return true. Adding rules preserves acceptance; malformed addresses are denied. Empty configured entries retain the current unrestricted behavior explicitly. |
| A3 UDP enforcement | Define a proof-only trace over transport actions and arbitrary primitive replies. Every trace from `datagram_send` to a send request starts with a true authorization reply for the requested destination. A false reply cannot reach a send request. Queue completion callbacks are separate executions, not synchronous trace steps. |
| A4 workspace paths | Define a proof-only execution relation using the runtime's split/NUL reply functions. Every accepted path is nonempty, has a false NUL reply, returns exactly the splitter's components, and each component is nonempty and unequal to `.` and `..`. |
| S1/S2 proof gate | Required invariant sets are explicit for these five modules; receipts record their contracts, witnesses and counts separately from other properties. Production auditing checks that metadata. Each module has a deletion test that must fail before overwriting previously checked outputs. Other modules retain their existing gates. |

The plan's suggestion to introduce new native-law axioms was not used. Egress
and path results describe the actual native predicate replies. They do not
assert unproved facts about CIDR geometry, string splitting or native NUL scans.

## Validation

- `python3 soma/test-allocator.py`: native and bytecode each pass the original
  24,258 public allocator transitions, 28 word-boundary checks and 200 ownership
  histories. Additional policy tests each pass 29,974 valid reservations against
  the unchanged legacy oracle, 943 invalid requests and another 200 histories
  checking enclosure, disjointness and memory totals. False, admitted and
  gradual evidence still fail before publication.
- `python3 soma/test-required-invariants.py`: all five deletion checks pass.
  This is also included in `make -C unikernel test-soma`.
- `kernel_mapping_test` native/bytecode: each passes 388,488 cases, including
  6,048 deliberate corrections checked for EINVAL with no effects. All other
  cases retain the frozen reference comparison; the frozen oracle is unchanged.
  File identity, zero-list lifetime, exception/context and live providers pass.
- `boot_policy_test` native/bytecode: 286,594 cases each plus frozen driver
  promise phase, context and exception identity.
- `kernel_transport_test` native/bytecode: 88,740 total cases each, including
  complete random-byte combinations, fault/alias/Weak/context scopes, large
  payloads and exact allocation assertions.
- `workspace_protocol_test` native/bytecode: 315,658 comparisons each, including
  frame/path/entry limits, wire format, ordered faults and existing 16/64 MiB
  allocation assertions.
- `mem_runtime_test` native/bytecode: 34,782 effect/state/fault comparisons,
  375 actual public entry-point comparisons and borrowed state/default alignment.
- Cold extraction of the old `main` proofs confirms identical runtime product
  hashes and assumptions for boot policy (13 products), transport (13), workspace
  protocol (13) and its dependent workspace root (23). Only allocator/mapping
  implementations intentionally change behavior.
- Full source/byte-provenance audit: 364 receipts, 2,194 source hashes, 5,421
  product hashes and 3,021 required local contracts pass. Receipt coverage still
  does **not** establish exclusive Soma generation: legacy Python OCaml emitters
  remain, as the audit reports.

Logs are under ignored `build/verification-*.log`. Host fixtures used the
external build directory `.coordination/kykeon-public-host-build` to avoid the
previously diagnosed stale default Dune test cache. No guest image was rebuilt,
installed or restarted for this proof pass, and no marketplace was changed.

## Remaining obligations

- A1: prove disjointness and conservation inductively over arbitrary legal
  allocator histories. Current history checks are runtime tests, not that proof.
  `allocation`, `release` and `is_free` still have separate arithmetic obligations.
- A2: high-region addition/alignment, fixed high-map bounds, `mremap`, `munmap`
  and `brk` rounding/endpoint checks remain. This change addresses length rounding
  at `mmap` entry, not all mapping overflow or state invariants.
- A3: TCP authorization and destination preservation are now covered by the
  second pass below. A whole-network-effects coverage proof remains. The TCP
  and UDP proofs describe Source action traces, not a verified native
  interpreter, host network or prefix parser. Malformed configured rule parsing
  is also separate from malformed destination address rejection.
- A4: absolute-path exclusion requires a proved splitter law; NUL absence
  requires a proved scanner law. Frame/entry bounds and snapshot round trips
  remain. The new theorem proves cleanliness of accepted components only.
- S1/S2: extend explicit invariant classification to the remaining modules as
  substantive proofs land. No global empty-set ban was imposed on modules that
  do not yet have these proofs.
- S4/S5 and A5–A11 remain broad follow-up work, with partial A9/A10 coverage
  added below. These local proofs do not establish
  end-to-end verified unikernels or eliminate native C/OCaml/runtime trust.

## Second pass: TCP, dispatch and pending signals

The generator/type-export work and the first verification pass were merged and
pushed to the defaults at Kykeon `1f98419` and Soma `5aee055dad`. The separate
`verification-plan` worktree was checked again: its untracked planning document
is byte-identical to the preserved copy here and was left untouched.

Fourteen new checked theorems/lemmas add ten required invariants across four
modules. Receipts now classify 25 required invariants across nine modules.
No runtime implementation, native binding, frozen reference or assertion was
changed, and no trusted assumption was added.

| Target | New coverage |
|---|---|
| A3 TCP | Every finite `connect_socket` request trace reaching `Network_connect` includes a true authorization reply for the same destination address and port. After a false reply, the only reachable actions are denial logging and completion with `-EACCES`; there are no socket writes or connection requests in that suffix. |
| A9 selection | For any dispatch tree, if every declared key's primitive equality test is false, lookup is unknown. Applying the exact-table theorem generalizes this to the actual syscall table for all input words and arbitrary argument functions. Unknown selection ignores arguments. |
| A9 dispatch | Under that same absence premise, actual `dispatch_with` equals the process lookup, `unimplemented` and result callbacks, with no argument reads or file/network/mapping/other handler plan. The native reporting callback is not claimed to be effect-free. |
| A10 signals | Selection skips any prefix whose deliverability predicates are false. An entirely blocked pending queue produces no action. A selected signal belongs to the pending list, satisfies the current deliverability predicate, and is excluded from the updated queue by the existing removal policy. SIGKILL is deliverable for every mask. |
| S1/S2 gates | All ten invariants are mandatory and separately classified in receipts. Four added deletion checks extend the existing gate test to all nine classified modules. Renaming a required theorem also updates dependent references, so rejection must come from the publication gate rather than a broken later proof. Previously published products must remain untouched. |

The syscall absence premise deliberately uses `PrimInt63.eqb`, exactly as the
dispatcher does. It does not assume a new correspondence axiom between that
primitive and propositional equality. The TCP trace covers the action subset
reachable from `connect_socket`, through the blocking/nonblocking result;
connection completion callbacks and detached read pumps are separate executions.
Neither this trace nor the UDP trace verifies native network effects or the
host's enforcement.

Validation:

- All 41 runtime product hashes and all 61 existing required proof
  contracts/witnesses across the four modules are unchanged. Their assumption
  sets remain exactly the existing primitive integer type. Three dependent
  syscall provider/root receipts were refreshed with unchanged products,
  contracts and assumptions.
- All nine required-invariant deletion checks pass before publication.
- Native and bytecode each pass 176,545 network comparisons/contracts, 21,128
  signal traces plus live pending/owner and exception identity checks, 90,785
  syscall selections/ordered argument cases, and 70,212 actual syscall route,
  provider/fault/promise cases.
- The full production provenance audit passes: 365 receipts, 2,208 Source
  hashes, 5,442 product hashes and 3,031 required local contracts. This still
  does not establish exclusive Soma generation; the remaining Python emitters
  are unchanged by this proof pass.

Logs are in ignored `build/verification-second-*.log`. No guest image was
rebuilt, installed or restarted, and no marketplace was changed.

The signal review confirmed an A10 gap with a checked temporary theorem:
`signal_deliverable 262144 19 = false`. Unlike SIGKILL, SIGSTOP is not currently
exempted from masking by this policy. That behavior is unchanged here and is
not claimed as Linux conformance. A separate behavioral correction and its
required property are still needed. Signal frame round trips, single-reaping
and futex wake bounds are also outstanding. Shared checked arithmetic (S5)
remains the prerequisite for broad ELF and memory-range proofs (A7/A8).


## Third pass: workspace entries and VFS components

The remaining generator work through boot-services publication was merged and
pushed first: Kykeon `76099f9` on `main` and Soma `403c7a84cb` on `gradual`.
The separate `verification-plan` worktree's untracked planning document still
matches the preserved plan exactly; that worktree remains untouched.

This pass adds checked general properties for A4/A5 and partial S6 progress:

- Successful wire-number reads satisfy the actual nonnegative/frame-size
  comparisons. Starting a decoder also enforces the field-count comparison.
- Each successful decoder transition appends exactly one field and preserves
  its input. Any finite run counts fields exactly and a nonempty run cannot
  return to its initial decoder state.
- In every finite successful workspace entry interpretation, every emitted
  entry's path has passed the existing path validator, its mode passes the
  permissions policy, and every file passes the file-size comparison. Emitted
  paths are unique across the whole result, including mixed files/directories.
- VFS component normalization removes empty, dot and parent components;
  preserves already clean components; is idempotent on component lists; and
  never grows their count. The production `normalize` uses exactly that
  component pipeline before joining with the leading slash.

The workspace interpretation uses the actual action constructors and stable
callback replies, with an arbitrary successful decoder relation and the
existing path action relation. It adds no law or axiom about byte decoding,
lengths, NUL scans or delimiter splitting. As before, native exceptions and
failed executions are outside a successful-trace theorem.

Limits of this pass: component-list idempotence is not yet string-level
normalization idempotence without a proved splitter law. Native components
might contain a slash; this proof does not rule that out. Decoder field
accounting excludes cycles but is not yet a machine-word remaining-counter
termination bound. Overall frame-byte rejection, total workspace size,
entry-count histories, overflow safety and encoding round trips remain open.


The new recursive proof relations exposed an independent Soma fingerprint
bug: inductive self references encoded absolute dependency traversal depth.
Adding an unrelated proof relation could therefore alter an existing theorem's
contract and witness. A small regression reproduces that on the previous
compiler. Soma `d5eb7950a9` fixes the encoding to use relative block distance,
with the explicit hash-domain version change to `soma-hash 2`. The original
hash/cache/assumption-sensitivity suite and the new addition/removal regression
pass. This changes stored fingerprints once; it does not change checked terms
or native runtime code. All registered receipts are rechecked, rather than
rewriting their old hash strings.

Under that same new format, cold before/after checks show all 52 previously
required contracts and witnesses in workspace protocol and VFS paths are
unchanged by the proof additions. Twenty new checked theorems/lemmas add ten
mandatory invariants: 35 are now classified across ten modules. No trusted
assumption was added; these two modules retain only the existing primitive
integer type. All production implementation sources, native bindings, frozen
oracles and runtime assertions remain unchanged.

Validation:

- All 19 theorem-removal checks pass before publication, including each new
  invariant and the previously covered modules. Dependent lemma references are
  renamed too, so rejection comes from the named gate, not a broken proof.
- Native and bytecode each pass 145,368 VFS path cases, including live namespace
  tables, targets, clock scope, exception identity, Weak windows and exact
  factory allocation checks.
- Native and bytecode each pass 315,658 workspace frame/path/entry/wire/limit
  and ordered-fault comparisons, retaining the existing 16/64 MiB allocation
  assertions and unchanged frozen references.

- All 368 registered modules were re-extracted and proof/assumption-audited
  under hash format 2. Isolated output directories publish only after complete
  byte authentication and agreement on shared products. Five legacy facades
  needed their authenticated producer outputs seeded into those directories;
  the source/proof checks themselves were not weakened.
- All 4,117 runtime product entries (`.ml`, `.mli`, `.assembly`, `.rendered`)
  match the before-version-transition baselines exactly, and all 368 assumption
  sets are unchanged. Fifty-five fingerprint manifest entries are refreshed.
- Full provenance audit passes: 368 receipts, 2,244 source hashes, 5,512 product
  hashes and 3,041 required contracts; 1,134 production ML/Mli files, 2,649 unique
  authenticated products and 55 compiler-owned assemblies. It still explicitly
  reports `soma_only_generation_complete: false`; Python emitters remain.

Logs are in ignored `build/verification-third-*` and sibling
`.coordination/inductive-hash-*`. No guest image was rebuilt, installed or
restarted, and no marketplace was changed.

## Fourth pass: complete Pinbox bid path histories

The pending generation work was merged and pushed first: Soma `4342887550`
on `gradual`, followed by Kykeon `f96c161` on `main`. The `verification-plan`
branch still points at its original `191d554` baseline; this pass uses the
preserved `docs/VERIFICATION-PLAN.md`, especially A4 and S6.

`pinbox_bid.exp` now describes finite successful histories of the existing
`Bid_files`, `Bid_hunks` and `Bid_done` actions. There is no successful error
constructor. Each selected name is recorded, including names whose files are
unchanged. Hunk callbacks return arbitrary strings. Two proofs connect this
relation to the actual runtime transition function in both directions: every
history has a finite `advance` execution, and every finite successful `advance`
execution has such a history. The natural-number iteration is a proof device;
no fuel or iteration limit is introduced into production code.

The new quantified properties establish that:

- Successful runs visit every pending path in exactly the original order.
- Every visited path passes the existing forbidden-character guard.
- Every actual finite successful execution from `start` therefore checks every
  path returned by the actual sorter, not just paths that produce hunks.

This is partial A4 progress. Pinbox's existing guard rejects tabs, newlines,
quotes and backslashes; it is not workspace path normalization. The theorems
record the actual native predicate replies without adding scanner or sorting
laws. They do not establish native byte-scanner correctness, traversal safety,
sort coverage of all input entries, hunk-formatter correctness, or termination
of all inputs. Callback exceptions and unsuccessful executions remain outside
the successful-history property. Those limits are explicit rather than hidden
behind a stronger assumed native interface.

Six theorems and one supporting lemma are checked. Five properties are now
mandatory generation invariants, bringing the classified total to 40 across
11 modules. Removing any of the five blocks publication while preserving the
previous output files; the test renames references to the removed theorem so
it exercises the named gate rather than a broken dependent proof.

All 13 existing Pinbox runtime product hashes, all seven previously required
contracts/witnesses and the trusted assumptions are unchanged. No production
implementation, native schema, adapter, frozen oracle or runtime assertion was
changed. Native and bytecode each pass 20,556 existing bid comparisons plus the
original callback, fault-order and lifetime checks. All 24 invariant-removal
checks pass, including the five new gates. Logs are in ignored
`build/verification-pinbox-*`. The source-ownership audit passes with 372
receipts and 3,046 local contracts; Soma-only generation remains incomplete.
No guest image or marketplace was rebuilt, restarted or changed.

## Fifth pass: finite futex wake scans

The Findx generation migration was merged and pushed first: Kykeon `b7c6bd0`
on `main`, with Soma compiler support `38ac6216ae` on `gradual`. The
`verification-plan` branch still points to its original `191d554`; its planning
file was never tracked on that branch. This pass reviewed the preserved
`docs/VERIFICATION-PLAN.md`, especially A10 and S6, and the earlier progress
notes. The plan branch was left untouched.

`kernel_lifecycle.exp` now describes a completed finite futex scan directly by
the output of the actual `futex_scan_step`: each wake request consumes one
pending entry, and remove/store is the stopping boundary before the subsequent
continuation. A separate logical history uses the production signed comparison
and wrapping count increment. Checked proofs relate those two descriptions in
both directions. A checked native transition equation also connects the scan
action to its production `execution_step` expansion.

The new quantified properties establish that:

- Every finite pending list has a completed scan history, for arbitrary machine
  count and limit values. Structural induction is a proof device, not production
  fuel or an input bound.
- Fired entries form exactly a prefix of the scan list; the remainder accounts
  for every other entry.
- Every completed operational observation has exactly as many pending entries
  as wake requests plus survivors. Wake requests cannot exceed entries present.
- Reversing the scan remainder back into the table preserves the original
  survivor order. Original table entries equal survivors followed by the
  reversed fired prefix, so scanning drops no unprocessed entries.

Nine checked theorems add eight required invariants, bringing the classified
invariant total to 48 across 12 modules. All eight new invariants have deletion
tests that reject before publication, with dependent references renamed to
exercise the named gate. The full gate suite now contains 32 deletion checks.

These are Source action/request properties, not verification of the native
wake callback, host scheduling, table updates under concurrent/reentrant
mutation, or exceptions before a callback returns. Duplicate waiter handles
already present in different entries are not ruled out. The numeric statement
“FUTEX_WAKE n wakes at most n” is still open: it requires relating signed
comparison, wrapping machine-word increments and the requested value to a
mathematical bound. No arithmetic law or trusted assumption was introduced.
The plan's SIGSTOP masking, signal-frame, single-reaping and shared checked
arithmetic obligations also remain open.

All eight existing runtime product hashes, all 18 previously required proof
contracts/witnesses and the trusted assumption set are unchanged. No production
Source implementation, native binding, adapter, frozen oracle or runtime test
assertion changed. Native and bytecode each pass the existing 246,817
lifecycle/futex/handler comparisons, exact frozen translation/iteration scopes,
result/exception identities and live process/wait-queue/fd/signal storage checks.
The complete source-ownership audit passes; Soma-only generation remains
incomplete. Logs are in ignored `build/verification-futex-*`. No guest image or
marketplace was rebuilt, installed, restarted or changed.
