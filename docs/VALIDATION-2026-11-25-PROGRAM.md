# Kernel program-execution root in Soma

`kernel_program_root.soma` assembles the live program effects and the public
`spawn_program`, `run_program` and `run_builtin` entry points. This replaces
14 handwritten nonblank production OCaml lines in Kernel, the largest remaining
handwritten file. The program interpreter, resource providers and logging
implementations were already checked Soma. No handwritten OCaml adapter or
compiler/runtime capability was introduced.

The source explicitly preserves the original preparation order: label the six
providers; prepare builtin logging, the shell factory, and program logging;
build effects; prepare the standalone native runner and launcher. The labelled
spawn entry remains lazy through partial application and constructs its action
before interpretation. The builtin entry supplies the original zero guest
context through a typed native identity with the existing `Guest.ctx = int` ABI.
Native helper declarations reuse checked signatures and are typechecked against
the actual production implementations. The renderer only embeds authenticated
compiler output in Kernel's original compilation unit.

## Validation

- All production Lx implementations and interfaces typecheck against the real
  Guest declarations and interface-only Mirage device boundaries.
- Native and bytecode tests extract the actual tracked generated expression,
  compare it to a frozen copy of the complete original group, and delegate to
  the existing checked providers/interpreter at typed native observation leaves.
- Tests preserve all effect inputs, provider tuple members, logging/shell
  callbacks, constructed action and direct launcher identities. Every one of
  the seven initialization stages preserves evaluation order and exact injected
  exception identity. Partial labelled spawn calls defer all execution until
  their remaining arguments arrive, including reordered labelled arguments.
- Public spawn/run entries retain borrowed arguments, exact immediate, pending
  and rejected promises, synchronous exceptions, cancellation, and invocation
  Lwt context. The builtin retains borrowed arguments, zero context, synchronous
  exception identity and invocation context.
- Forced collections compare original/generated owner Weak phases during
  construction and interpretation and during builtin invocation; consumed owners
  are released after return. Real checked empty child and standalone programs
  retain their original results.
- Ten thousand calls introduce no extra allocation: spawn 960,096 bytes native
  and 1,200,144 bytecode; run 800,096/800,144; builtin 400,096/400,144. These totals
  include the same typed observation instrumentation in both implementations.
- Full release `@lx/test/all @lx/test/runtest` passes with the existing assertions,
  resource limits, original shell/syscall cases and lifetime checks retained.
- Provenance audit: 316 registered receipts, 1,597 source hashes, 4,371 products
  and the unchanged 2,995 local contracts. Generated regions are excluded only
  after full source/product authentication and exact rendering.

528 handwritten nonblank production OCaml lines remain: Kernel 276 and Shell
252, with zero handwritten production adapters. No guest image was booted.

Evidence: `build/program-root-generate.log`, `build/program-root-production.log`,
`build/program-root-focused-native.log`, `build/program-root-focused-bytecode.log`,
`build/program-root-full-host.log` and `build/program-root-audit.log`.
