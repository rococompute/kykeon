# Pinbox aliases published by checked Soma

Soma support is on default `gradual` at `2d84f96d2f`. The whole-product
audit correction is Kykeon `7a0288f`.

Ten value declarations and the `CP`/`WP` module aliases previously emitted by
`render_pinbox_root` now come from `soma/pinbox_public_bindings.definition`.
The native Source declarations borrow the original provider's values: state
and configuration paths, the body limit, skipped directories, JSON membership,
ID validation, default directory, git mode, usage and seen-file path.

Soma's new `Reexport Binding` supports scalar and other borrowed native values
as direct typed aliases. The existing callable-only `Reexport Value` behavior
is retained. Generic `member` remains universally typed over its JSON payload;
no float specialization or function wrapper was substituted. The generator
selects complete authenticated namespace artifacts using their manifest labels
and declaration order. It does not print or parse these alias declarations.

A canonical unit dependency in the checked main retains ownership of the
publication markers. Extraction erases this unused dependency, so it adds no
runtime tuple or initialization. Existing runtime definitions and required proof
statements are unchanged. Their contracts, witnesses and assumptions reproduce
exactly; no trusted assumption or production adapter was introduced.

The audit also now handles tracked whole generated files. Every contributing
Source and product hash is validated before a tracked whole product is excluded
from the handwritten-region count. Conflicting product receipts are rejected.
This fixes the previous region-only auditor's misclassification of the tracked
static-data product added in the preceding slice. A deliberate mutation of that
file is rejected as a stale authenticated product, and the restored tree passes.
This authentication still does not prove exclusive Soma generation.

Validation:

- Soma release `@install` build; new borrowed-binding fixture in native and
  bytecode checks full generic/scalar/cell/data/function types, bidirectional
  interfaces, provider/owner/cell/string identity, live mutation, exact promise
  payloads and call allocation, and natural Weak release. Invalid runtime/field
  getters, non-native inputs and incorrect actual native scalar types fail.
  Changed targets alter both semantic and ABI fingerprints.
- The existing callable reexport fixture passes unchanged in both backends,
  including its scalar rejection and exact consumer callback allocation.
  A cold public-return client reproduces its whole previous receipt exactly.
- Actual production Pinbox before/after source compiles against the Solo5 Lx
  interfaces, with bidirectional witnesses for all public values, types and
  module aliases, including generic membership. Only the internal `Checked`
  implementation module is excluded from that signature comparison: its fresh
  inductive types are generative even for two copies of identical source.
- Independent OCaml AST comparison verifies that each moved alias has the same
  provider expression, allowing explicit type annotations and qualification of
  the existing CP/WP aliases. All other executable and interface AST is unchanged,
  excluding only the added direct native alias declarations. The canonical unit
  ownership dependency produces no additional extracted runtime code.
- The existing frozen Pinbox root fixture passes in native and bytecode:
  public exception slots, formatted partial calls, generic success aliases,
  raw JSON aliases, record callback sharing, original payloads, live network and
  timer sequencing, pending response/rejection/cancellation and Weak scopes.
- Full audit: 368 receipts, 2,247 Source hashes, 5,520 product hashes and 3,041
  local contracts; 1,135 production ML/Mli files and 2,657 unique authenticated
  products. Fifty-six compiler-owned assemblies remain. The audit explicitly
  reports `soma_only_generation_complete: false`.

Remaining Pinbox Python code still initializes and composes providers and
records, unpacks the JSON command tuple, and publishes some checked functions.
Those need checked ordered publication/application and projection support;
this slice does not claim the whole facade is converted. Workspace, TTY,
Guest, Regex, the boot coordinator and other Python root/publication emitters
also remain. Logs are in ignored `build/pinbox-binding-*` and sibling
`.coordination/borrowed-binding-*`. No guest image build, installation, restart
or marketplace operation was performed.
