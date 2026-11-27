# Marker-free Kernel and Shell units

Removed all 106 BEGIN/END region-comment lines from `kernel.ml` and `shell.ml`.
Every other byte is unchanged. Both units contain only whole authenticated Soma
products and whitespace: 33 products for Kernel and 32 for Shell.

`soma-units.toml` records the complete ordered layouts, without embedded OCaml
text, slices or region markers. Compatibility render commands now publish the
complete unit instead of patching comment-delimited regions. Their read-only
Source/export-shape checks remain, and the production audit checks full-unit
equality against the recipe in addition to the existing source/proof/assumption
and recursive whole-artifact origin gates.

Validation: strict Source ownership audit, complete-unit negative tests for
missing/truncated/duplicate/reordered products and inserted source, catalog
corruption tests, compatibility renderer checks, and exact before/after comparison
showing that only marker lines were removed. No theorem requirements, frozen
runtime tests, generics, initialization or ownership behavior were altered.

This cleanup records ordering declaratively. Moving publication into Soma's
typed native build implementation is the next change; Python remains a
compatibility publisher and an independent read-only audit at this checkpoint.
