# Shell script entry and public run wiring in Soma

The largest remaining executable group after `35fc518` was Shell's script
entry: five nonblank `script_body` lines, the mutual command/script binding,
and the two-line public `run` function. Three Source roots now own these eight
lines. The authenticated inventory falls from 176 to 168 handwritten nonblank
production OCaml lines (Kernel 92 / Shell 76), with zero handwritten production
adapters. Comments and public type/module aliases still count as handwritten.

The prerequisite Soma commit `343c26c809` extends typed static invocation with
nested `Function callable [body]` expressions and direct assertion-function
getters. A callable's parameters extend the enclosing lexical argument scope;
every captured argument index, body result and callable signature is checked.
The complete instantiated callback signature and body participate in semantic
and ABI fingerprints, including unused input types. There is no arbitrary
OCaml expression string, new axiom, logical native evaluator, runtime callback
interpreter or handwritten policy bridge.

The script body returns the original fully applied `script_complete` call,
with the same lexer/parser/diagnostic and a directly emitted continuation.
Its inner script callback captures the same command, script, IO, input and
output values and applies the original labelled `run_parsed`. The failure
callback retains the original assertion file/line/column. The binding root
returns the actual `Shell_mutual_entry.bind_entries` pair, and public run
borrows that same command callback, top dictionary and exit scope. Its raw
command callback and the two separate `PWD` literals remain inside the
original full-call creation site.

The renderer authenticates all three ordered Source fragments and requires
this group to remain the last Shell declaration group. Restoring its frozen
original text reproduces all preceding Shell bytes exactly. The histogram
diff shows 945 inserted generated lines and eight removed handwritten lines.
The frozen fixture excludes only trailing blank separators. Test-only line
directives preserve the actual original assertion location
`("lx/shell.ml", 28204, 86)` for an exact before/after comparison.

The permanent Native and bytecode fixture extracts the actual production
fragments and delegates through typed observers to the real interpreter,
script-entry, mutual-entry, parsed-script and top-runner implementations. It
checks construction/failure order; borrowed providers and actual returned
mutual pair; all labelled/quiet partials; actual shell, pipeline, nested script,
malformed input and public-command outputs/IO/environment; exact leaf faults;
handler/assertion/diagnostic/PWD alias matrices; exact provider promises and
caller Lwt context/cancellation; and a natural Weak graph showing that public
run retains only its original top/exit/command providers and releases them
when dropped. Before/after allocation over 1,000 calls is exactly:

| Operation | Native | Bytecode |
| --- | ---: | ---: |
| Script body | 47,408,096 | 111,568,144 |
| Public run | 7,104,096 | 6,984,144 |

The host harness now copies the actual production `Shell_runtime.mli`, matching
the already verified production build instead of relying on an accidentally
more general inferred implementation type. No existing assertion, frozen
implementation, or resource limit was changed. Full release
`@lx/test/all @lx/test/runtest` passes, and real production typechecking passes
for all 1,118 implementation/interface files with actual Guest declarations
and interface-only Mirage dependencies. No guest was booted or app restarted.

The audit reports 344 receipts, 2,116 source hashes, 5,023 products (2,353 unique
compiler products) and the unchanged 2,995 local contracts. Evidence:
`build/entry-{body,binding,public}-extract.log`,
`build/entry-root-focused.log`, `build/entry-root-production.log` and
`build/entry-root-full-host.log`.

The prerequisite was built/tested and pushed to Soma's default branch before
this dependent Kykeon publication. The final signature-fingerprint refinement
changed no generated runtime implementation, interface or rendered fragment.
All three final receipts/products were reproduced byte-for-byte by the
published canonical compiler (the `build/shell_entry_*_root-canonical-extract.log`
logs and `build/entry-final-candidate-receipts.json`).
