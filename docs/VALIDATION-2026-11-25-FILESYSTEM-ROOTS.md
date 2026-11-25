# Shell path and filesystem initialization in Soma

Shell was the largest remaining handwritten production file (129 nonblank
lines, versus Kernel's 123). `shell_path_root.soma` now prepares its public
absolute-path and path-I/O providers. `shell_filesystem_root.soma` prepares its
patch operations, permission/mode helpers, copy helpers, canonical path core
and public canonical/relative helpers. This removes 24 handwritten nonblank
production OCaml lines without adding a handwritten production adapter or
policy implementation.

The two roots retain the original initialization phases. Path setup remains
before the scope initializer. Patch/VFS setup remains after it and after the
public predicate helpers. The renderers insert only authenticated compiler
products at those positions. Public labels, optional defaults, native result
constructors and the synchronous mode API retain their original types.

The complete original bindings are frozen byte-for-byte from `539a463`, as
the concatenation of the original path group and patch/VFS group, excluding
only their following separator lines. Focused tests copy the actual tracked
production regions, verify their positions around the scope initializer,
and compile them beside that original text with typed native observers.

## Supporting Soma changes

The tested prerequisites were merged and pushed to Soma's `gradual` branch
before publishing this Kykeon change:

- `8b5cec8d22` supplies closed native field functions and literals inserted
  at a specified full-application argument position. These retain the original
  permission field reader and the root-path helper's closed callback behavior.
- `7e24355286` supplies typed static function composition and prefix binding,
  including required/optional public and target labels and leading type
  parameters. The relative-path helper uses the original native strings record.
- `60062f36fd` supplies a composition scope. It prepares the public path-core
  function and its canonical callback together. One inner body retains one
  root-literal site, and the canonical callback retains that same exported
  inner function. This preserves both literal identity and the original
  closure ownership graph in bytecode while retaining native closed sharing.

The scope was necessary: independent preparation changed native closed
sharing; inline duplication of the inner function changed bytecode literal
identity; separately invoking a getter changed bytecode call allocations.
Those candidates were not published as Kykeon ports. The final scope matches
the original pair of function definitions. The comparison assertions and
resource limits remain in place.

All additions use typed native metadata, with appended cache tags and no new
axiom, unsafe Source cast, arbitrary OCaml expression or logical effect
evaluator. Original unit-assertion and callable products/hash reports remain
byte-identical in independent cold-cache comparisons (20 and nine products,
respectively). The new native/bytecode suites and existing static-function,
field/literal, deferred-field, assertion, defaulted-function, bound-function
and record-alias regressions pass. The canonical compiler was rebuilt and
its static scope/function tests pass again there.

## Validation

- The focused original/current suite verifies all four initialization stages
  and fault prefixes with exact exception identities. It checks native and
  bytecode callback sharing within/across setup, shared result-literal pools,
  and the original path/scope/filesystem ordering.
- Live directory changes, read/write/append labels, clone independence, mode
  changes, permissions, canonical/relative results and patch application agree
  through the actual prepared providers.
- The public path-core and canonical functions observe the same root-literal
  object. Natural Weak collection proves that retaining the canonical callback
  retains the same public path-core function as the original scope does.
- Patch factories retain their per-call callback creation phases. Parent
  callbacks share natively and are fresh in bytecode; write callbacks are
  fresh in both modes. The original borrowed unit getters are used at each
  full patch-factory call, preserving both identities and exact allocation.
- One thousand calls allocate exactly the same bytes before/after:

  | Operation | Native | Bytecode |
  | --- | ---: | ---: |
  | Patch effects | 584,096 | 592,144 |
  | Permissions | 304,096 | 736,144 |
  | Canonical path | 4,544,096 | 4,760,144 |
  | Relative path | 440,096 | 552,144 |

- Full release `@lx/test/all @lx/test/runtest` passes, retaining all existing
  behavior, alias, synchronous fault, promise/context/cancellation, natural
  Weak lifetime and large-input checks and limits. Existing path I/O and patch
  suites exercise the actual public Shell bindings; no replacement model was
  substituted for them.
- All 1,104 real production Lx implementations/interfaces typecheck with the
  actual Guest declarations and interface-only Mirage dependencies.

The authenticated inventory is 328 receipts, 1,915 source hashes, 4,703 products
(2,244 unique) and the unchanged 2,995 local contracts. Handwritten nonblank
production OCaml remaining: Shell 105 and Kernel 123, total 228; zero handwritten
production adapters. Kernel is now the largest remaining file. No guest was
booted or application restarted.

Evidence: `build/path-root-extract.log`,
`build/filesystem-root-scope-extract.log`,
`build/filesystem-root-scope-focused.log`,
`build/filesystem-root-scope-production.log`,
`build/filesystem-root-full-host.log` and `build/filesystem-root-audit.log`.
Soma evidence includes `/tmp/soma-static-functions-test-final.log`,
`/tmp/soma-static-scope-test.log`, `/tmp/soma-static-scope-regressions.log`,
`/tmp/soma-static-scope-canonical-build.log`,
`/tmp/soma-bound-boolean-compat.dnookj1r/receipt.json` and
`/tmp/soma-unit-assertion-cold.0usbwxcb/receipt.json`.
