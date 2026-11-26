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
