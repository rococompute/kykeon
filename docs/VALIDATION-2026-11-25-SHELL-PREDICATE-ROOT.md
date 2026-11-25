# Public Shell predicates in Soma

After the preceding Kernel execution/bootstrap port, Shell was the largest
remaining handwritten production file (93 lines versus Kernel 92). Its largest
coherent function group was the seven-line `test_eval_with`, one-line default
partial application `test_eval`, and one-line `expr_eval`. Three Source roots
now own these bindings, removing all nine handwritten nonblank production
lines and leaving Kernel 92 / Shell 84, 176 total, with zero handwritten
production adapters. Existing comments, type aliases and other code still
count; there is no cosmetic reclassification.

The prerequisite was built/tested and pushed to the Soma default branch before
this dependent Kykeon port was published. All three candidate receipts/products
were reproduced byte-for-byte by that published canonical compiler.

A first pure Source prototype matched results and call allocation but changed
native closed-function sharing. It was discarded. The prerequisite Soma
change `ffcc7badf5` adds a typed `Static Invoke` argument tree, described in
`doc/native-static-invocation.md` in Soma. The compiler checks public argument
indices, nested borrowed calls, domains, result, labels and generic parameters,
then emits the original direct native function shape without capturing a
runtime getter tuple. It introduces no arbitrary expression escape, new axiom,
native logical evaluator or handwritten production Kykeon adapter.

The `with` root derives `io_get io`, `set_var io`, and `arith_io io` only at full
application, in the original native argument evaluation order, and borrows
those exact callbacks. The `public` root borrows the same exported
`test_eval_with` function, checks its equivalent curried callable view through
typed `Fun.id`, and makes the original two-labelled-argument partial application
with the actual identity functions. The `expr` root returns the actual
expression provider partial application directly. No public API is narrowed
or eta-wrapped as a substitute for the original partial.

The renderer authenticates all Source/product hashes and the three ordered
regions. Restoring only their byte-exact frozen declarations from `93a4f06`
reproduces the entire preceding Shell file byte-for-byte. The histogram diff
contains 1,266 inserted generated lines and nine removed handwritten lines;
ordinary repeated-line diff alignment can report misleading larger hunks.

A permanent fixture extracts the actual production regions and compares them
with the frozen original group (excluding only trailing blank separators) in
native and bytecode builds. Typed observers
delegate to the real checked-command and expression providers and verify:

- Exactly one expression preparation at initialization, its failure prefix,
  the borrowed intrinsic and exact returned callback.
- Native/bytecode closed-function sharing and both original public partials.
- Quiet labelled partials, late IO state, borrowed IO/argument lists and the
  exact derived getter, setter and arithmetic callbacks.
- Actual predicate/expression outputs, environment mutation, default identity
  maps, custom maps, arithmetic/regex options and malformed inputs.
- Original right-to-left IO derivation order, effects-map/native-map order,
  every root leaf fault prefix, exact exceptions and caller Lwt context.
- Natural Weak lifetimes: partials retain their IO owner; dropping partials
  or completing calls releases it.
- Exact allocation over 1,000 calls, for both default and explicit maps:
  7,096,096 bytes natively and 8,640,144 bytes in bytecode.

The authenticated audit reports 341 receipts, 2,097 source hashes, 4,963
products (2,329 unique compiler products) and the unchanged 2,995 local
contracts. Production typechecking passes for all 1,112 actual implementation/
interface files, including Guest and interface-only Mirage dependencies.
Full release `@lx/test/all @lx/test/runtest` passes with every existing
assertion and resource limit retained.

Evidence: `build/predicate-{with,public,expr}-extract.log`,
`build/predicate-root-focused.log`, `build/predicate-root-production.log` and
`build/predicate-root-full-host.log`. No guest was booted or app restarted.
