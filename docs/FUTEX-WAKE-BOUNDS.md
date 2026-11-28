# Futex wake count bounds

The production `kernel_lifecycle` Source policy requires three numeric
invariants over its actual `futex_scan_step` actions. Counts are decoded signed
63-bit words, rather than logical naturals assumed to refine wrapping words.

- `futex_scan_history_bounds_requested_wakes`: for every finite scan history
  starting with a nonnegative decoded count at most `max(0, decoded limit)`,
  the final count is exactly the initial count plus the number of wake actions,
  and remains within that bound.
- `actual_futex_scan_bounds_requested_wakes`: every completed observation of
  the actual scan starting at zero has a decoded result equal to the number of
  wakes and at most `max(0, decoded limit)`.
- `actual_futex_scan_prefix_bounds_requested_wakes`: every finite prefix of
  wake requests emitted by the actual scan starting at zero has length at most
  `max(0, decoded limit)`. This includes a prefix ending before a wake callback
  returns or throws; successful completion is not assumed.

The proof-only prefix relation requires an equation for each actual
`futex_scan_step` output. It introduces no replacement evaluator, runtime fuel,
input cap or production code. Every completed scan observation gives such a
prefix. The existing history/observation correspondence and waiter accounting
proofs remain separate.

A signed guard permits a wake only when the current count is below the limit.
The shared `CheckedWord` bridge proves that adding one cannot overflow under
that guard, including when the limit is `max_int`. Zero and negative decoded
limits permit no wake requests. The required invariants use only the existing
word type and four existing laws: `Sint63Axioms.leb_spec` and
`Uint63Axioms.add_spec`, `sub_spec`, `ltb_spec`. The Source policy declares these
explicitly; per-proof receipts retain the exact assumption inventories. These
are trusted primitive specifications, not a proof of compiler/runtime
refinement. No new axioms or production OCaml are introduced.

Run `python3 soma/test-futex-wake-bounds.py` after the normal generated products
exist, with `SOMA` selecting the compiler when needed. It builds and freshly
audits the real producer, checks unchanged published runtime bytes and exact
assumptions, rejects omission of each required invariant or a needed primitive
law, and requires backward machine increments and unsigned limit comparison to fail in the new arithmetic
proof after the earlier trace/history proofs pass. The unchanged outputs and
receipts are checked after rejection.

The test-only OCaml client calls the actual extracted `wake_waiters` and
`perform` executors on native and bytecode OCaml. It checks signed extreme
limits, counts within a few increments of `max_int`, empty/nonempty lists,
100,000 waiters, FIFO wake/survivor order, issued wake requests, exact callback
exception identity and preserved earlier wake effects when a callback throws.
It also checks the original table remains published until the final update.
These are conformance observations, rather than a formal runtime refinement.

Two additional required invariants cover the actual `Native.Loop` and exported
`wake_waiters` entry. Under explicit progress hypotheses for its five relevant
foreign operations (translation, lookup, wake, removal and storage), every
permitted execution terminates with a decoded count within the requested bound
or propagates an exception. Arbitrary foreign result/world choices and raised
exceptions are covered, rather than selecting one successful path. Induction
on the pending waiter list supplies the well-founded argument without runtime
fuel. `NativeAllocation` composes the real callback-allocation prefix in
`perform`; it stores the recursive unit callback without executing its body.
The entry theorem thus reaches the actual exported program, not a replacement
loop or a suffix supplied by a caller.

The producer gate also rejects a spinning actual done-step in the new loop
proof after earlier trace/numeric proofs pass, and a spinning actual exported
driver in the entry proof after all earlier trace, numeric and loop proofs
pass. All five invariants are mandatory in the existing producer policy.

This establishes count safety for the stated actual-action histories and
prefixes, and conditional universal total correctness for the actual Native
entry. The five foreign-call progress hypotheses have not been discharged for
the native providers. The model treats each `Invoke` as an atomic transition;
physical callback termination, machine faults, ABI conversion, table
consistency, compiler/runtime refinement and other lifecycle branches remain
open. Wakes performed independently inside a callback are outside this scan's
emitted-action count. Typed cross-module entry links and native implementation
refinement remain open.
