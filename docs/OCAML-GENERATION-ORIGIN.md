# OCaml generation origin

Kykeon's production OCaml must come from the Soma compiler. Python may check
Source/proofs, authenticate artifacts, orchestrate extraction and copy or
concatenate whole compiler products. It may insert ASCII whitespace between
whole products. It must not format OCaml declarations, reconstruct expressions,
rewrite types, retain slices of compiler programs, or add comment banners.

The scope is first-party production OCaml and embedded production fragments.
Independent frozen test oracles and host fixtures remain test code. Third-party
libraries and Mirage's external build output are recorded separately. Native C
libraries are allowed. This policy concerns generation origin; it does not claim
formal verification of the Python orchestrator, OCaml compiler or all native
libraries.

## Copy-only publication

`soma/artifact_origin.py` tags whole files read from a completed Soma extraction
directory. Each tag records the producer, native artifact name, complete size
and SHA-256 digest. Authenticated dependency reads carry references to the
entire producer product. Concatenation retains these tags; only ASCII space,
tab, carriage return and newline may be added directly by Python.

Ordinary bytes, decoded/re-encoded text, slices, replacements and byte joins
lose publication capability. Adding Python source or even a comment fails.
The driver checks every product before writing any product or receipt.
Source/proof inputs outside the compiler directory remain ordinary bytes and
cannot accidentally acquire compiler-output status.

Receipts contain `compiler_artifacts` and `product_origins` alongside their
existing Source, product, theorem, assumption and invariant inventories. The
origin audit recursively resolves dependency edges and checks every byte. A
compiler segment must equal an entire recorded compiler artifact; a dependency
segment must equal the entire authenticated dependency product. Partial spans,
cycles, missing inventories, altered hashes/sizes, unexplained tails and Python
content are rejected. The trusted extraction command and receipt store remain
part of the build trust boundary.

## Existing compilation units

The 31 renderers copy whole authenticated artifacts into the 53 existing marked
regions. They do not bootstrap unmarked legacy code or create new delimiters.
The audit independently covers each embedded region by complete authenticated
products plus whitespace, rather than trusting a renderer's claim. Existing
delimiter comments are retained build metadata, not newly generated OCaml.

Keeping complete declarations in their original receiving unit preserves native
literal pools, static list cells and lexical initialization order. A separate
imported constant module is not an interchangeable substitute. Existing full
API, identity, allocation, promise/context/fault/cancellation and natural Weak
tests continue to apply.

## Validation

Run the focused copy/publication and region checks:

```sh
python3 soma/test-artifact-origin.py
opam exec --switch=kykeon -- python3 soma/test-product-publication.py
python3 soma/test-rendered-region-boundaries.py
python3 soma/test-shell-catalog-render.py
```

After extracting all registered producers and consumers, require complete
production origin coverage:

```sh
python3 soma/audit-source-ownership.py --require-soma-only --json build/source-origin-audit.json
```

The strict flag fails if any receipt lacks origin coverage or a production file
retains a Python banner. It also requires the existing complete Source/proof,
assumption, product, tracked-file and documentation ownership checks. Missing
origin metadata is incomplete coverage, not evidence that a file came from Soma.
