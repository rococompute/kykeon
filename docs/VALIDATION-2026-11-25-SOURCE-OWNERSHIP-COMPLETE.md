# First-party production OCaml source ownership

Kykeon's `soma-rewrite` now has zero handwritten production OCaml lines and
zero handwritten production adapters. Generated OCaml remains the executable
output of checked Soma Source. Existing C, third-party dependencies and host
OCaml tests/frozen reference implementations remain outside this rewrite.
This is a source-ownership milestone, not a claim that the C/platform stack or
the entire deployed unikernel has been formally verified.

The preceding executable group was Kernel's public source/logger initialization
(`59cf184`, validated in `VALIDATION-2026-11-25-KERNEL-LOGGER.md`). Its remaining
76 counted lines were 74 explanatory comment lines and two unused
`open Lwt.Infix` directives. This final change preserves 27 complete comment
blocks verbatim in 25 existing checked Soma owners, recorded with original
locations, text and SHA-256 in `ROOT-DOCUMENTATION-OWNERSHIP.json`. All other
bytes in those Source files remain unchanged. Neither root uses any exported
Lwt.Infix operator or Let_syntax; both unused opens are removed.

All 99 affected registered modules were re-extracted with the published Soma
compiler `4d487f552d` on default `gradual`. All 5,323 recorded product hashes,
proof-property sets and assumption sets are unchanged from `59cf184`.
Moving comments changes authenticated Source hashes, without changing compiled
algorithms, generated interfaces or runtime glue. No new handwritten
production OCaml, adapter, policy, axiom, admitted proof, cast or resource
limit was introduced.

Two host extractors previously used removed section comments as boundaries.
Their current-source paths now use existing generated-region markers; their
strict wiring checks, frozen implementations, behavioral assertions and
resource limits remain intact.

## Completion audit

`python3 soma/audit-source-ownership.py --json build/complete-source-ownership.json`
first runs the existing authenticated production audit, then inventories the
actual production ML/Mli files, including ignored artifacts. It accepts only
current compiler products with matching registered receipt hashes,
byte-authenticated Root assemblies, and exact copies of checked outer-boot
renders. It rejects unowned files and tracked OCaml outside production or the
two explicit test roots. External platform files emitted by `mirage configure`
under ignored `unikernel/mirage/` are recorded separately with their hashes,
alongside the existing build-directory exclusions; they are not claimed as
Soma products. This main checkout contains two such files (`main.ml` and an
empty `manifest.ml`), whereas the clean worktree has none. A discarded,
ignored single-root logger callable
was removed; the current two-phase logger products remain authenticated.

| Requirement | Evidence |
| --- | --- |
| Zero first-party handwritten production OCaml/adapters | 1,131 actual production ML/Mli files: 1,122 registered compiler products, two authenticated Root assemblies, seven checked boot copies; no unowned files |
| Checked Source and generated-product provenance | 364 receipts; 2,194 source hashes covering 1,022 distinct Source inputs; 5,323 product hashes covering 2,502 unique products; 3,003 local contracts |
| Documentation retained in real Source owners | All 27 blocks are present verbatim in registered checked inputs and absent from their old Root locations; all other affected Source bytes unchanged |
| No new assumptions or runtime workaround | Existing receipt trust checks pass; product hashes, properties and assumption sets equal the preceding executable revision; Source declaration audit rejects Axiom/Admitted |
| Public types and production wiring | Standalone production build checks 1,122 actual Lx implementation/interface files, including real Guest, against interface-only Mirage platform dependencies |
| Behavioral fidelity | Full release host targets exercise current and frozen implementations, including native/bytecode API/label/default/generic behavior, phase order, identities, allocations, natural Weak ownership, promises/context/cancellation; preceding assertions and limits retained |
| Supporting capability publication | Required Soma compiler capabilities, most recently typed first-class module packages, are built, tested and pushed on default `gradual` before dependent Kykeon publication |
| Scope and execution | 623 tracked OCaml test/reference files are explicitly excluded; third-party dependencies and existing C remain; no guest boot or application restart |

The host command is:

```
opam exec --switch=kykeon -- dune build --root unikernel \
  --workspace "$PWD/build/host-workspace" --profile release -j4 \
  @lx/test/all @lx/test/runtest
```

Evidence is retained in `build/complete-source-ownership.{json,log}`,
`build/documentation-only-compat.{json,log}`,
`build/documentation-regenerate-final{,-continued}.log`,
`build/docs-*-extract.log`, `build/source-completion-production*.log` and
`build/source-completion-full-host*.log`. The standalone Lx check succeeded;
the optional outer-coordinator extension in the temporary helper could not
run because its old temporary platform fixture was absent. The Lx `@check`
was separately confirmed with exit zero. Outer boot files are authenticated
byte-for-byte; the full host suite includes its existing boot platform and
logging fixtures. No new whole-unikernel platform link is claimed here.

The full release host gate returned exit zero after the creation extractor's
legacy comment boundary was corrected. Earlier successful checks were reused
by Dune; no behavioral assertions or reference implementations were changed.
The complete audit also rejects the actual obsolete logger callable when
temporarily restored, then passes again after its removal (evidence:
`build/source-ownership-stale-product-rejection.log`).
