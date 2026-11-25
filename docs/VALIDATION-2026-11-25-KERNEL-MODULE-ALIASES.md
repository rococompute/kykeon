# Kernel provider module aliases owned by Soma

The largest remaining handwritten declaration group after `abdad40` was
Kernel's 41 provider aliases: 22 in its header and 19 in eight later scopes.
They now come from one Source module with nine explicit namespace phases.
The authenticated inventory falls from 168 to 127 handwritten nonblank
production OCaml lines (Kernel 51 / Shell 76), with zero handwritten production
adapters. Remaining comments and other declarations still count.

A direct `Module Policy := provider` probe showed that ordinary module aliases
cannot be extracted through the current monolithic driver: extraction requests
library extraction instead. The prerequisite Soma change `5e90e184a3` adds
`OCaml Native Module Alias name := "Target.Path"` declarations, described in
Soma's `doc/native-module-aliases.md`. Each has a canonical logical unit body
and native metadata recording its namespace, target, source and declaration
order. It adds no axiom, opaque callable, getter adapter or logical evaluator
for provider modules. Native compilation checks the full module paths and
interfaces. Native ABI and semantic hashes include alias ownership/order/
targets; changing a target changes even the selected program's contract hash.

The compiler emits exact `module Alias = Target` equations into authenticated
`.exports` artifacts. The Kykeon renderer copies these equations, preserving all
nine original lexical phases. It does not reproduce structures or select,
wrap or narrow any provider member. The unused logical unit-marker program
and standalone binding namespaces are omitted from Kykeon's runtime products;
only the actual compiler-produced alias declarations are embedded. A new
checked property proves the markers' canonical unit bodies, retaining all
2,995 earlier contracts and adding one (2,996 total).

Every frozen alias declaration is byte-exact from `abdad40`. Restoring just
the nine generated alias regions reproduces the entire preceding Kernel
file byte-for-byte. Most alias text is naturally identical before/after; the
histogram diff adds 30 marker/banner/formatting lines and removes three lines
whose spacing differed. The 41 lines become Source-owned through real Source
declarations, compiler products, authenticated source/product hashes and
reproducible generation, not an unauthenticated counting exclusion.

The actual Kernel fixture extracts all nine production regions, rejects any
change from the original complete alias equations, and compiles alias-signature
witnesses for all 41 complete provider modules. Native and bytecode tests
compare complete first-class module pointer vectors and all repeated-alias
relations, preserving nominal types and the full public interfaces. Over
10,000 package-vector calls, before/after allocation is exactly 9,840,096 bytes
natively and 9,840,144 bytes in bytecode.

Three existing extractors now recognize the exact authenticated alias region
syntax at their previous boundaries. Their original generic wait wrapper,
exec alias equations and detailed creation factory/wiring checks remain exact.
No frozen implementation, behavioral assertion or resource limit was weakened.
Full release `@lx/test/all @lx/test/runtest` passes after these extractor
updates. Real production typechecking passes for the same 1,118 implementation/
interface files, including actual Guest declarations and interface-only
Mirage dependencies. No guest was booted or application restarted.

The audit reports 345 receipts, 2,119 source hashes, 5,052 products (2,376 unique
compiler products) and 2,996 local contracts. Evidence:
`build/kernel-module-aliases-extract.log`,
`build/kernel-module-aliases-focused.log`,
`build/kernel-module-aliases-production.log`,
`build/kernel-module-aliases-full-host.log` and
`build/kernel-module-aliases-verification.json`.

The Soma prerequisite was built/tested and pushed to its default branch before
this dependent Kykeon publication. The published canonical compiler reproduces
the complete receipt and every product byte-for-byte; see
`build/kernel-module-aliases-canonical-extract.log` and
`build/kernel-module-aliases-candidate-receipt.json`.
