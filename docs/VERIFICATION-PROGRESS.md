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
- A3: TCP connection enforcement and a whole-network-effects coverage proof
  remain. The UDP proof describes the Source action trace, not a verified native
  interpreter, host network or prefix parser. Malformed configured rule parsing
  is also separate from malformed destination address rejection.
- A4: absolute-path exclusion requires a proved splitter law; NUL absence
  requires a proved scanner law. Frame/entry bounds and snapshot round trips
  remain. The new theorem proves cleanliness of accepted components only.
- S1/S2: extend explicit invariant classification to the remaining modules as
  substantive proofs land. No global empty-set ban was imposed on modules that
  do not yet have these proofs.
- S4/S5 and A5–A11 remain broad follow-up work. These local proofs do not establish
  end-to-end verified unikernels or eliminate native C/OCaml/runtime trust.
