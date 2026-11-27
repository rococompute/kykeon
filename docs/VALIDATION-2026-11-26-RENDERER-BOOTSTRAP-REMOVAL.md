# Remove obsolete Python OCaml bootstrap paths

Thirty renderers still carried one-time migration branches for inputs without
Soma region markers. Some constructed OCaml module aliases and helper bindings
directly in Python. These paths are now removed, together with unused legacy
code/anchor tables. The current repository already contains all marked regions.

Renderers now require the existing region delimiters, validate their cardinality
and order, and insert only whole authenticated Soma artifacts. Missing regions
fail rather than invoking historical migration code. Delimiter strings remain
read-only selectors: the renderer preserves the delimiters already in the
input, and does not manufacture new OCaml comments or declaration text.

`soma/test-rendered-region-boundaries.py` checks every one of the 31 renderers,
covering 53 current regions. Current full units remain byte-identical, as do
bytes outside each region. It rejects 319 missing, duplicate, reversed or invalid
final-entry cases. The script-entry renderer retains its original requirement
that the entry group remain last. The test also rejects reintroduced bootstrap
branches or inline OCaml literals in rendering functions.

All seven existing catalog renderer test methods still pass. Production
ownership auditing passes with 379 receipts, 2,393 Source hashes, 5,886 products
and 3,056 local contracts. No production OCaml file, Source proof, frozen runtime
oracle or assertion changed. No runtime build/restart/install was needed for
this removal of obsolete migration utilities.

This stage does not finish the complete goal: Python comment banners in the
main driver still need removal and a complete generation-origin audit remains.
