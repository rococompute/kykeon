# Shell output bindings owned by Soma

Shell was the largest remaining handwritten production file at 61 nonblank
lines. Three Source roots now own the complete eight-binding output group:
`lines`, `unlines`, `opt_flags`, `has`, `echo_escapes`, `shell_quote`,
`backslash_quote` and `printf_format`. Moving those declarations and their two
adjacent explanatory comments to checked Source reduces the authenticated
handwritten count from 107 to 97: Shell 51 / Kernel 46. Other comments and
declarations still count, and the overall rewrite remains incomplete.

Seven bindings retain their actual existing provider functions by identity;
there are no eta wrappers or replacement partial applications. The generic
`has : 'a list -> 'a -> bool` keeps its original `List.mem value values` full-call
expression through the existing typed Static Invoke capability. Its type is
not narrowed to the character flags used by some Shell callers. Existing Soma
`23fa9b917c` is sufficient; no supporting compiler change, handwritten production
OCaml, new axiom, expression escape or adapter was introduced.

The checked module renderer now accepts several named field aliases, retaining
its previous single-`body` default output byte-for-byte. The prior public generic
parser root was cold-regenerated: its complete receipt and every product hash
are unchanged. Each new public value is a nonexpansive field alias. Three
separate authenticated regions preserve the original line/flag-and-quote/printf
publication phases around the existing path and scope assemblies. Restoring
only the exact three frozen `9cc9bf3` snippets restores the entire preceding
Shell file byte-for-byte. Production regeneration and the handwritten-source
audit both authenticate all Source/product hashes and reproduce the regions.

The native/bytecode fixture extracts the actual production regions and compares
them with those frozen snippets using typed leaf observers over the real Cmd,
Shell_output, Shell_output_native and Shell_words implementations. It verifies
all seven borrowed function identities, integer/string/reference/bytes/product/
function instantiations of generic membership, structural function-comparison
errors, quiet partials, 50 explicit and 200 deterministic binary output/quote/
format cases, exact leaf exceptions/prefixes, positive Lwt dynamic-context
observations, and all eight independent provider Weak owner graphs. Retaining
each public function preserves the original owner graph; dropping it releases
all its owners. The generic membership function's functor/closure sharing is
also unchanged in both backends.

Allocation across 1,000 calls is exactly identical before and after:

| Binding | Native | Bytecode |
| --- | ---: | ---: |
| lines | 216,096 | 248,144 |
| unlines | 232,096 | 264,144 |
| opt_flags | 816,096 | 896,144 |
| has | 88,096 | 88,144 |
| echo_escapes | 6,360,096 | 6,976,144 |
| shell_quote | 13,488,096 | 15,112,144 |
| backslash_quote | 40,456,096 | 63,360,144 |
| printf_format | 51,592,096 | 84,112,144 |

All 1,120 actual production implementation/interface files typecheck with the
real Guest implementation and interface-only Mirage dependencies. The audit
validates 353 receipts, 2,151 source hashes, 5,167 products (2,427 unique compiler
products) and all 2,998 preceding contracts. Full release host validation
`@lx/test/all @lx/test/runtest` passes, retaining all previous assertions, frozen
implementations and resource limits. Evidence is in
`build/output-{lines,words,format}-extract.log`,
`build/output-bindings-focused.log`, `build/output-bindings-production.log`,
`build/output-bindings-full-host.log`,
`build/output-bindings-prior-parse-{receipt.json,extract.log}` and
`build/output-bindings-candidate-receipts.json`. No guest was booted or
application restarted.
