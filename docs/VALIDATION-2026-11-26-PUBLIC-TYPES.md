# Source-owned public type equations — 2026-11-26

Soma `03523f89a1` is built, tested and pushed to its default `gradual` branch.
It adds checked `OCaml Native Public Types` declarations, using the extraction
AST and the actual printer's names/context. Source cannot supply arbitrary ML
text. Ordinary record, recursive/mutual variant and alias representations are
preserved, with explicit arity and collision checks. The supporting compiler
change is documented in Soma's `doc/native-local-assemblies.md`.

Kykeon's `workspace_protocol.soma` and `pinbox_archive.soma` now declare:

```soma
OCaml Native Public Types main With [Type "entry" := entry].
```

Their complete implementation/interface artifacts come from Soma. The Python
block that parsed generated record shapes, guessed collision-suffixed names
and appended `type entry = ...` to both ML/Mli products has been deleted.
Python authenticates and copies the complete artifacts through the existing
public-assembly path. No new handwritten production OCaml or runtime adapter
was introduced, and no template was relocated into another Kykeon script.

## Validation

- Soma `@install` completes successfully.
- New `soma_native_public_types.sh` passes in native and bytecode: record labels,
  recursive/mutual constructors, generic aliases, allocated keyword names,
  physical identity and exact no-extra-call-allocation checks. It also checks
  composition with public partial applications, rejected type indices/opaque
  proof types/real name collisions, product/ABI/semantic hashes, and stale
  producer cleanup.
- Existing public-application, static-assembly and local-assembly compiler
  fixtures pass in native and bytecode, retaining their original allocation,
  owner/promise identity, callback phases, context, faults, cancellation and
  natural Weak lifetime assertions.
- Saved pre-migration artifacts confirm that both Kykeon modules' complete
  program and interface prefixes are byte-identical outside the provenance
  header and final public type equation. Their bindings and shared runtime
  artifacts are byte-identical. All required proof contracts/witnesses and
  trusted assumptions are unchanged.
- Dependent Pinbox and Workspace roots were regenerated. Their complete runtime
  product hashes, property contracts/witnesses and assumptions are unchanged.
- Cold extraction of the unannotated `kernel_public_ret_root` under the final
  compiler produces a receipt exactly equal to its pre-change receipt.
- Actual `pinbox_archive_test` passes 17,308 tar/PAX/long-name/path/result/
  conversion-order/fault comparisons in each of native and bytecode modes.
- Actual `pinbox_root_test` passes in both modes, preserving its exception slot,
  raw aliases, formatting, live timer/network phases, pending response identity,
  rejection/cancellation and legacy Weak scopes.
- Actual `workspace_protocol_test` passes 315,658 frame/path/entry/wire/limit/
  ordered-fault comparisons in each mode. Its existing 16/64 MiB allocation
  assertions are unchanged and pass.
- Full provenance audit passes: 364 receipts, 2,194 Source hashes, 5,427 product
  hashes, 3,021 required local contracts, 1,134 production ML/Mli files and
  2,606 unique authenticated products. Compiler-owned assemblies increase from
  47 to 49: 32 local, 13 static and 4 public.

Logs are in ignored `build/public-types-*.log`; compiler logs are under sibling
`.coordination/native-public-types-*.log`. Host fixtures use the existing
external Dune build directory to avoid the previously diagnosed default cache
problem. No frozen reference, assertion or production behavior was changed.
No guest image was rebuilt, installed or restarted, and no marketplace was
changed.

## Remaining work

The goal of exclusive Soma generation is **not complete**. The audit still
reports `soma_only_generation_complete: false`. Thirteen Python root/boot
renderers, two syscall-sharing helpers and additional inline type/module/literal
assembly paths remain. Receipt authentication alone is not exclusive Soma
ownership.

The largest individual root renderer remains `render_pinbox_root` (83 lines
in the current file). This compiler capability handles ordinary Source public
type equations, a prerequisite shared by that and other roots. Finishing
Pinbox still needs checked cross-module nominal type reexports, ordered public
provider/alias applications, and a fresh public lexical exception slot with
binding rebasing. Its generic formatting, exact exception identity, timer/
network phases, owners and lifetime behavior must be preserved. Existing native
algebraic reexports do not by themselves handle its ordinary parametric Source
JSON type. These capabilities belong in Soma; copying the remaining renderer
strings into a new adapter would not satisfy the goal.
