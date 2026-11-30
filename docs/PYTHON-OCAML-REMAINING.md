# Python OCaml generation: completed, 2026-11-27

Kykeon's first-party production OCaml now comes only from whole Soma compiler
artifacts and authenticated compositions of those artifacts. Python no longer
formats declarations, reconstructs expressions, rewrites extracted types, runs
legacy code-generation bootstraps or adds OCaml comment banners.

The final strict audit passes:

| Evidence | Result |
|---|---:|
| Registered receipts with full origin coverage | 379 / 379 |
| Checked Source hashes | 2,393 |
| Mandatory local contracts | 3,056 |
| Authenticated receipt products | 5,886 |
| Production ML/Mli files | 1,164 |
| Unique authenticated products | 2,895 |
| Existing embedded regions covered by whole products | 53 / 53 |
| Missing origin receipts / Python banners | 0 / 0 |
| Unowned nonblank production OCaml / tracked adapters | 0 / 0 |

The recursive origin audit covers 5,896 whole compiler segments and 14 whole
producer-product references, accounting for 51,132,290 receipt-product bytes.
These counts include metadata and shared products repeated across receipts;
they are not a claim about unique OCaml code size or formal proof coverage.

All 379 modules were freshly extracted under the copy-only publication guard.
Original Source, theorem contract/witness, assumption and classified-invariant
inventories stayed unchanged. Complete product byte comparisons permitted only
removal of the exact old Python banner. The banner-only pass removed 572 such
comments; the complete inventory caught and removed two more nested after
Block's publication prefix. No runtime declaration changed during this final
cleanup.

The prior active-emitter inventory reached zero after the Glob alias migration.
Earlier measured stages went from 186 Python emitter-block lines producing 473
OCaml declaration lines, through 156 -> 454, 103 -> 130, 104 -> 53, 98 -> 37,
80 -> 23, 47 -> 13, 43 -> 9, 33 -> 6, 16 -> 4, 4 -> 2 and finally 0 -> 0.
Those were scoped active-path measurements, not overall completion percentages.
Completion instead rests on the full sink, origin, Source and output audits.

Thirty obsolete bootstrap branches and their unused anchor tables were removed.
All 31 renderers require existing regions and copy complete authenticated
artifacts. Their 53 regions remain byte-identical; 319 malformed/final-entry
cases are rejected. Existing delimiters are retained metadata, not newly
synthesized OCaml comments.

The scope remains first-party production code. Independent test oracles and
host fixtures, third-party libraries and separately inventoried Mirage build
output retain their established exclusions. Native C libraries are allowed.
Python remains build orchestration and verification code; it cannot publish an
ordinary byte string, altered compiler fragment or Python-authored comment as
a compiler product.

See [the origin policy](OCAML-GENERATION-ORIGIN.md),
[completion requirements](PYTHON-OCAML-COMPLETION-AUDIT.md) and
[final validation](VALIDATION-HISTORY.md#validation-2026-11-27-compiler-only-products).
The local reproducible strict report is `build/source-origin-audit.json`.
