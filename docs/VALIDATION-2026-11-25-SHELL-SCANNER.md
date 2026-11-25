# Complete Shell scanner, encoding and glob assembly in Soma

Shell was the largest remaining handwritten production OCaml file (210
nonblank lines, versus Kernel's 205). Its complete scanner/word boundary and
pathname expansion group now lives in `shell_scanner_root.soma`, using the
existing checked scanner, encoding and public glob providers. The port removes
32 handwritten nonblank production lines and adds no handwritten production
adapter, policy runtime, axiom or local proof obligation.

The Source constructs the shared scanner effects, binds the public parentheses,
braces, dollar and tilde functions, preserves direct word-helper aliases, and
assembles encoding and pathname expansion. Labelled public arguments retain
full-application preparation. Typed native `Fun.id` values preserve the existing
ordinary dollar/encoding caller boundary: native optimization releases consumed
inputs, whereas bytecode retains its original non-tail caller frame. No logical
entry evaluator is introduced.

The encoder's closed invalid-argument thunk is prepared at its original per-call
phase after the encoding result, with backend-specific closure sharing and the
original diagnostic pool. The defaulted native lookup function preserves
`Vfs.lookup`'s optional follow default; its closed factory is invoked once per
full glob call, rather than hoisting that callback or allocating an effect
program per lookup. The dot literal stays in Shell's original compilation unit.
The renderer only inserts authenticated compiler output.

## Validation

- The complete pre-port assembly is frozen byte-for-byte from `2235adb`.
  A focused suite compiles it beside the actual tracked generated expression
  with typed leaf observers around the real providers.
- Original/current initialization and injected failures have identical event
  prefixes and exact exception identities. Public word helpers remain direct
  aliases. Scanner values and reordered labelled/partial calls agree.
- Encoding returns borrowed results, preserves evaluation/failure order, and
  produces identical per-call error callback and literal identity matrices.
  Genuine tail calls with forced collections confirm that error handling keeps
  the original bytecode source frame and releases consumed native input.
  Inputs are released after the exception in both modes.
- Glob partial application has no leaf effects. Full calls preserve borrowed
  arguments/results, path/sort function aliases, native follow defaults, dot
  pooling, callback sharing and injected glob/lookup failures. Real VFS glob
  expansion agrees across literal, wildcard and bracket patterns.
- One thousand calls have exact original/current allocations: encoding
  59,728,096 native / 154,456,144 bytecode bytes; glob 16,944,096 native /
  24,408,144 bytecode bytes in the instrumented focused fixture.
- Existing public scanner checks pass 1,049,992 comparisons per backend,
  including all two-byte inputs, extreme signed indices, primitive failure/read
  order, borrowed result mutation, diagnostic pools and native/bytecode callback
  Weak probes. Existing shell API checks and their resource limits are retained.
- All real production Lx implementations/interfaces typecheck against actual
  Guest declarations and interface-only Mirage boundaries. The full release
  `@lx/test/all @lx/test/runtest` gate passed with all existing assertions
  and resource limits retained.

The authenticated inventory is 323 receipts, 1,720 source hashes, 4,543 products
and the unchanged 2,995 local contracts. There are 383 handwritten nonblank
production OCaml lines remaining: Kernel 205 and Shell 178, with zero
handwritten production adapters. No guest image was booted or application
restarted. Soma's published `1a3eac1f62` capabilities suffice for this port.

Evidence: `build/scanner-root-extract.log`,
`build/scanner-root-focused-build.log`, `build/scanner-root-focused-run.log`,
`build/scanner-root-existing-build.log`, `build/scanner-root-existing-run.log`,
`build/scanner-root-production.log`, `build/scanner-root-full-host.log` and
`build/scanner-root-audit.log`.
