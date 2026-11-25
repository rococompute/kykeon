# Shell dispatch helpers owned by Soma

Shell was the largest remaining handwritten production file at 68 nonblank
lines. Its public parsing, command-lookup and external-launch bindings now live
in three checked Source roots. This removes seven handwritten lines, including
the parser's lifetime comment (now documented in its Source), reducing the
remaining authenticated count from 114 to 107: Shell 61 / Kernel 46. There are
no handwritten production adapters. Other declarations and comments still
count; this is not the completion of the overall rewrite.

The existing published Soma compiler (`23fa9b917c`) supplies the necessary typed
Static Invoke, nested Function and labelled Callable capabilities. No compiler
change, handwritten production OCaml, new axiom, expression escape or adapter
was required. The parser root preserves independently instantiated generic
heredoc slots and emits the original full-call expression,
`Fun.id (Shell_api.parsed (Syntax.parse tokens))`. Its public export is a
nonexpansive checked module field alias, avoiding a weak monomorphic slot.

The lookup root creates the builtin callback at full application, reads the
actual lexical `shell_builtins` inside that callback, and borrows the same
provider, IO, output and resolver. The external root retains the public
`io -> argv -> ~stdin -> out` interface and forwards the actual external
runtime dictionary in the original order, without wrapping the result promise.

`render-shell-dispatch-helpers.py` validates complete Source/product receipt
hashes and inserts only compiler-produced fragments at the original location.
Both `soma-shell` regeneration and `audit-production.py` require these products.
Replacing just this generated region with the frozen `35446be` snippet restores
the entire previous Shell file byte-for-byte.

The permanent native/bytecode fixture extracts the actual generated region and
compares it with that exact frozen snippet using typed observers over the real
parser, projection, lookup and external providers. It covers bytes/functions/
references as independent parser slots, absent provider results, a collection
inside projection, live replacement of the IO owner's function state, borrowed
catalog and resolver identities, builtin/public closure sharing, exact leaf
faults and prefixes, quiet labelled partials, pending-promise identity and
cancellation, positive dynamic-context observations, actual spawned command
input/output, natural Weak owner graphs and exact allocation. The original
parser is permissive about several incomplete token sequences; absent-result
projection is therefore exercised explicitly through the typed test observer,
without changing production behavior.

Allocation across 1,000 calls is identical before and after:

| Operation | Native | Bytecode |
| --- | ---: | ---: |
| Parse/project | 1,736,096 | 2,656,144 |
| Build lookup dictionary | 312,096 | 312,144 |
| External forwarding | 104,096 | 104,144 |

The production typecheck covers all 1,120 actual implementation/interface files
with the real Guest implementation and interface-only Mirage dependencies.
The authenticated audit reports 350 receipts, 2,142 source hashes, 5,134 products
(2,412 unique compiler products)
and all 2,998 preceding local contracts. Full release host validation uses
`@lx/test/all @lx/test/runtest`, retaining every prior assertion, frozen
implementation and resource limit. Evidence is in
`build/dispatch-{parse,lookup,external}-extract.log`,
`build/dispatch-helpers-focused.log`, `build/dispatch-helpers-production.log`,
`build/dispatch-helpers-full-host.log`, `build/dispatch-helpers-final-host.log` and
`build/dispatch-helpers-candidate-receipts.json`. No guest was booted or
application restarted.
