# Source-owned Pinbox exception scope — 2026-11-26

Soma `50927aaae1` is built, tested and published on its default `gradual` branch.
Static assemblies now support checked public exception declarations. Pinbox's
existing Source root selects:

```soma
OCaml Native Static Assembly main As "Checked" With [Exception "Failed" := failed].
```

The constructor is the existing checked native dependency declared in
`pinbox_root_native.definition`. Soma validates its reachability, matching short
name, standard exception result and closed payload types. The compiler emits
`Failed` before `Checked` initializes and emits the local binding-module
`Soma_handles` inclusion/rebinding. Constructors and cases therefore use the
same fresh public slot, retaining the `Pinbox.Failed` identity.

The Python renderer now copies that complete authenticated `.assembly` prefix
unchanged. It no longer declares the exception, constructs the `Checked`
module/interface/bindings scope, or synthesizes the local exception rebinding.
The Source declaration supplies typed structure, not arbitrary OCaml text.
Existing static-assembly object shapes remain unchanged; separate scope
metadata contributes a `static-exceptions-v1` component to the checked layout
and main contract. No new handwritten Kykeon OCaml, runtime adapter or axiom
was introduced.

## Validation

- Soma `@install` succeeds under the final compiler.
- New `soma_native_static_exceptions.sh` passes in native and bytecode. It
  exercises fresh slots in separately compiled modules, root slot names,
  declaration-before-initialization order, nullary/multiple payloads,
  constructor/case agreement, generic integer/string raises, original object
  identity and natural Weak retention/release. The retention test reads the
  retained payload after GC; it does not pin an otherwise dead object or
  artificially clear a Weak slot.
- Invalid names, duplicates, mismatched constructors, non-constructor or
  unrelated references, generic payloads and nested polymorphic payloads are
  rejected. Manifest/program/interface/binding hashes, ABI/layout hashes,
  agreement with the independent `soma hash` report, semantic identity changes
  and stale producer cleanup pass.
- Existing local/static/public-application/public-type compiler fixtures pass
  in native and bytecode with their existing identity, allocation, ownership,
  promise phase, context, fault and cancellation assertions.
- Actual `pinbox_root_test` passes in native and bytecode. Its original frozen
  comparisons cover the exception slot, raw aliases, generic formatting, live
  timer/network request phases, pending response ownership, rejection,
  cancellation and natural Weak scopes. No frozen fixture or assertion changed.
- Comparison against the authenticated pre-change Pinbox product confirms that
  the whole runtime, interface and native bindings are byte-identical outside
  headers/scope formatting. The entire remaining public composition suffix is
  byte-identical. The final `pinbox.ml` starts with the complete Soma assembly
  bytes unchanged.
- Every required Pinbox proof contract/witness and trusted assumption remains
  unchanged. Its only trusted assumption is the existing primitive integer type.
- Re-extraction under the final compiler reproduces the complete migrated root
  receipt exactly. The unannotated cold `kernel_public_ret_root` receipt also
  remains exactly equal to its pre-change receipt.
- Full byte/source provenance auditing passes: 364 receipts, 2,194 Source
  hashes, 5,429 product hashes, 3,021 required local contracts, 1,134 production
  ML/Mli files and 2,608 unique authenticated products. There are now 50
  compiler-owned assemblies: 32 local, 14 static and 4 public.

Logs are in ignored `build/static-exceptions-*.log` and sibling
`.coordination/native-static-exceptions-*.log`. No guest image was rebuilt,
installed or restarted; no marketplace was changed.

## Remaining generation work

Exclusive Soma generation is still incomplete. The audit reports
`soma_only_generation_complete: false`. Pinbox's type equations and ordered
public provider/alias composition still come from Python; its outer file is
therefore still mixed-origin. This change moves the exception/module boundary,
not the entire Pinbox module.

The largest remaining individual renderer is still Pinbox (73 lines, down
from 83 at the start of this change), followed by boot outer assembly (71),
Findx (66) and Textutil (66). Thirteen root/boot renderers, two syscall-sharing
helpers and further inline declaration/literal assembly paths remain.

For Pinbox, fresh public exception ownership is now implemented. The next
missing capabilities are checked cross-module nominal type reexports,
including its ordinary parametric Source JSON variant, and ordered public
provider/alias applications. Those must preserve its generic functions,
initialization order, exact objects, exception identity and natural lifetimes.
