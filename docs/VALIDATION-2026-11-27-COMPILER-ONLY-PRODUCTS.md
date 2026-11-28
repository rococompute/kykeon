# Compiler-only production OCaml products

This records the earlier Python-driven transition. The native project graph
has since replaced that driver and its origin helper; see
[the current gap implementation status](VERIFICATION-GAPS-PROGRESS.md).

The final driver cleanup removes its Python comment banner and publishes whole
Soma compiler files directly. The build-only `artifact_origin.Product` tracks
whole compiler artifacts and authenticated whole dependency products through
concatenation. Only ASCII whitespace may be added by Python. The driver checks
every product before writing any product or receipt; Source inputs outside the
compiler directory never acquire publication capability.

Receipts record complete compiler artifact sizes/hashes and product origin
segments. The audit recursively checks whole dependency products, compiler
artifact boundaries, complete byte coverage and the absence of Python content.
It independently covers all embedded production regions with whole products
and whitespace, reading actual bytes rather than normalized text. Existing
region delimiters are retained metadata. `--require-soma-only` fails on missing
coverage or remaining Python banners. Make includes the helper in 325 generation
rule dependencies.

Completed checks:

- The banner-only sweep freshly extracted 290 modules: original Source,
  theorem contract/witness, assumption and classified-invariant inventories
  matched; all complete products matched except removal of 572 exact former
  banner comments. A later whole-inventory scan found two additional banners
  after Block's publication prefix. The all-module sweep below covers those.
- Seven artifact-origin unit methods passed. They cover whole artifact and
  dependency composition, ambiguous-prefix region matching, generic byte-copy
  operations losing provenance, arbitrary Python text/comments, Source inputs,
  changing compiler outputs, malformed origin inventories/sizes/hashes, partial
  artifacts, unexplained tails and cyclic dependencies.
- Four actual-extraction publication gates passed: plain-byte conversion, a
  whole-file slice, a no-op byte replacement and a Python comment are rejected
  before publication. Prior products remain untouched; no receipt is published.
- The existing real-extraction bind, network, catalog and Glob negative suites
  passed 8, 8, 10 and 12 cases respectively. No oracle or assertion was weakened.
- All seven catalog renderer methods and all 31 renderer boundary checks passed:
  53 current regions remain byte-identical, 319 malformed/final-entry cases fail,
  and removed bootstrap paths/inline OCaml construction do not return.
- A tracked-Python review covered 137 paths. All 47 OCaml-like literal uses
  outside tests are read-only validation, including the one explicit VFS
  module-ownership comparison in the driver. Actual publication is guarded by
  whole-artifact capabilities rather than relying on this textual review.

Terminal evidence:

- All 379 registered modules were freshly extracted under the copy-only guard.
  Every original Source/proof/assumption/classified-invariant inventory matched.
  All complete product bytes matched, except the exact two remaining Python
  banners nested after Block's publication prefix. The previous 290-module pass
  had already removed the other 572 banners.
- Recursive origin closure passed for all 5,886 receipt products: 5,896 whole
  compiler segments, 14 whole dependency-product references and 51,132,290 bytes.
- The strict production audit passed with `soma_only_generation_complete=true`:
  379 receipts, 2,393 Source hashes, 3,056 local contracts, 1,164 production
  ML/Mli files, 2,895 unique authenticated products, all 53 embedded regions,
  zero missing origin receipts and zero Python banners. Unowned nonblank
  production OCaml and tracked adapters remain zero.
- The final seven origin-unit methods, seven catalog renderer methods and
  31-renderer/53-region/319-negative boundary checks passed again. Python
  compilation and `git diff --check` passed.

The complete evidence is in ignored `build/whole-artifact-origin-run/` and
`build/source-origin-audit.json`; versioned enforcement, tests and the policy
make it reproducible. No Source proof, frozen runtime oracle or assertion was
weakened. No guest image build, installation, restart or marketplace action was
performed. Default-branch commit history records the tested merge and push.
