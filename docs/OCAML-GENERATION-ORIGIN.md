# OCaml generation origin

Kykeon's first-party production OCaml must come from Soma. Its source-owned
verification policies and native project graph own checking, extraction,
publication, ordering and origin receipts. Dynamically typed Python does not
participate in the production Makefile path. C and third-party runtime libraries
remain allowed; Mirage-generated platform code is a separate trusted input.

## Whole compiler artifacts

`kykeon.build.toml` checks and publishes the library, including the complete
kernel and shell units. `kykeon-image.build.toml` publishes the seven outer boot
modules. The source-only profile requires verified extraction and refuses
handwritten foreign OCaml. Publication authenticates whole files and selection
manifests against the compiler's completed product inventory. Composition accepts
only complete artifacts, previously checked whole units and ASCII whitespace.
It rejects duplicate artifacts that would repeat initialization. No slicing,
reformatting, expression reconstruction or comment insertion is available.

Unit receipts bind the configuration, output, ordered artifact hashes and
contributing native verification receipts. The library's closed Dune module list
binds its contributing unit receipts. A fresh native audit rechecks source and
proof inputs and reconstructs products and receipts for comparison; it does not
repair published files. Compiler implementations and the filesystem remain
trusted. Receipts establish recorded origin, not extraction correctness.

## Frozen differential tests

Production kernel and shell units contain no region markers. Native
`source-map` nodes publish whole-artifact sizes and hashes and exact spacing.
The test-only `markerless_projection.py` authenticates those spans and exposes
53 legacy selection labels in memory for unchanged frozen observation harnesses.
It writes no production code and does not assemble compilation units.

Keeping complete declarations in their receiving unit preserves native literal
pools, static list cells and lexical initialization order. Existing API,
identity, allocation, promise/context/fault/cancellation and natural Weak tests
remain applicable.

## Validation and limits

```sh
make -C unikernel soma-products
make -C unikernel audit-soma
python3 soma/test-rendered-region-boundaries.py
python3 soma/test-shell-catalog-render.py
```

Soma's `soma_project_build.sh` fixture exercises complete ordered publication,
source-map spans, invalid raw text, duplicate initialization, product/receipt/map
tampering, stale proof inputs, failed-proof preservation and native/bytecode
identity. `soma_verification_policy.sh` exercises source-owned proof inventories,
assumptions, cached imports and companion sealing. The former Python origin-tag
and independent-auditor unit tests have been retired with those implementations.

The obsolete Python generator and artifact-origin tags still have legacy
regression-test users. They are not production build or audit entry points;
their migration and deletion remain open. The native graph audit covers its
configured product closure. It does not yet bind the final linked image, prove
extraction, inventory the full runtime TCB, or attest the
Mirage-generated platform entry. Those limitations are tracked in
[VERIFICATION-GAPS-PROGRESS.md](VERIFICATION-GAPS-PROGRESS.md). The root image
now uses its native boot module inventory plus the explicit platform `Main`,
through versioned `dune.build`.
