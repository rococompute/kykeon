# Source-owned boot publications — 2026-11-26

The complete outer boot execution, logging, network and setup publications now
come from Soma. Each `.soma` declares its public Source members and lexical
scope; the network/setup declarations also select their original Mirage
functor parameter and signature. Supporting compiler commit: `f9b4e1303c` on
Soma's default branch `gradual`.

The compiler retains each local checked module, uses its actual allocated
member names, captures the typed callable modules locally, and emits the
complete compilation unit. Source selects the ordered public fields, `Lx`
open and functor scope. The generator authenticates and copies the artifact;
it no longer constructs those four OCaml wrappers or their callable modules.
Standalone callable copies are omitted only after their authenticated complete
bytes are found unchanged inside the checked assembly. The regular Makefile
copy rules publish the same bytes to the four outer boot files.

Scope metadata is separate from existing assembly objects. It participates in
main's checked layout/ABI identity without changing existing metadata shapes.
No new production adapter, native operation or trusted assumption was added.
Existing runtime implementations and proof files are unchanged.

## Validation

- The final Soma compiler builds with `@install`.
- The new lexical-scope fixture passes in native and bytecode against an
  independent former publication recipe around fresh extraction. It checks
  abstract functor types, optional callable types, original value/function and
  owner/input identity, single ordered initialization, caller context, exact
  pending promises, cancellation, synchronous/initialization exception identity,
  exact call allocation and natural Weak retention/release.
- Invalid owners, names/paths, duplicate opens/parameters/scopes, reserved
  parameter names and escaping type publication fail Source checking. Direct
  and nested polymorphic exports are rejected for this expansive lexical form;
  their types are never silently specialized. The existing static assembly
  fixture retains its unrestricted generic checks and passes in both modes.
- Source/artifact/ABI/layout hashes and checked-owner contracts agree. Changing
  only a lexical open changes main's semantic identity.
- Existing local assembly and static exception fixtures pass in both modes
  with their original generic, allocation, lifetime, fault and cleanup checks.
- A real OCaml parser plus `Pprintast` confirms identical complete syntax trees
  for all four former and new publications. Comments/formatting differ; all
  executable definitions, module scopes, signatures, projection/initialization
  order, literals and callable helper definitions are unchanged.
- Every previously required proof contract/witness and assumption set for the
  four modules matches its baseline. Full receipts reproduce identically under
  the final compiler. An unannotated cold client (`kernel_public_ret_root`)
  reproduces its complete pre-change receipt.
- Actual `boot_outer_platform_test` passes native/bytecode Cmdliner registration,
  typed Mirage provider and UDP-label ordering checks. `boot_outer_logging_test`
  passes severity, exact message and lazy clock/memory provider checks. Each
  `boot_outer_flow_test` passes 360 result, live environment, alias, fault,
  cancellation and Lwt-context comparisons. Frozen references and assertions
  are unchanged.
- The complete provenance audit passes: 365 receipts, 2,208 Source hashes,
  5,450 products, 3,031 required contracts, 1,134 production ML/Mli files and
  2,623 unique authenticated products. Compiler-owned assemblies increase from
  50 to 54 (32 local, 18 static, four public). The inventory separately verifies
  the four outer copies match their compiler `.assembly` artifacts exactly.

Logs are in ignored `build/boot-publication-*` and sibling
`.coordination/lexical-publication-*`. Only generated source copies and host
fixtures were rebuilt. No guest image was rebuilt, installed or restarted;
no marketplace was changed.

## Remaining generation work

The audit still reports `soma_only_generation_complete: false`. Boot's argument
registration adapter/console literal, services tuple projection and coordinator
prelude/local functor application still need checked Source publication. The
boot renderer shrinks from 71 to 57 lines, with four of its seven cases removed;
its 22-line console-literal emitter remains. The largest remaining individual
renderers are Findx and Textutil (66 lines each), followed by Sed (63), Pinbox
(58) and boot (57). Thirteen root/boot renderers, two syscall-sharing helpers and
additional inline declaration/literal paths remain. These counts are not a
percentage of exclusive Soma ownership or a claim of end-to-end verification.
