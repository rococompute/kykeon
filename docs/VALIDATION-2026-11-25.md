# Complete Shell command dispatch in Soma

`Shell.command_body` was the largest remaining handwritten function, roughly
140 nonblank lines. Its complete builtin selection and callback/effect assembly
now live in `soma/shell_command_dispatch.soma`. The tracked Shell region is
compiler output, embedded mechanically in its original unit so its literals
and local native capabilities retain their observable identities. No new
handwritten production OCaml or adapter was added to Kykeon.

Three reusable supporting capabilities were tested and published to Soma's
`gradual` default before integrating the Kykeon consumer:

- `cd268d6484`: checked static native float literals, without introducing a
  logical float assumption or runtime parsing. Separate literal declarations
  preserve the original bytecode distinction between the two `60.` sites;
  native compilation keeps its original constant pooling.
- `b1ffe93db9`: exact native type equations for existing checked payload
  variants. The public command envelope and builtin kind stay shared, with
  borrowed strings/lists and no conversion allocations. Incompatible native
  constructor sets, order, payload types and arities are rejected.
- `02de5028f5`: literal-bearing native functions can defer application until
  every argument is present. This keeps `Printf.sprintf` buffer allocation at
  each complete call rather than sharing a partially prepared formatter.
  Independent native/bytecode tests cover repeated partial use, borrowed
  arguments/results, exact faults/promises, cancellation, dynamic context and
  the original direct-call allocation. Float tests exercise distinctly named
  public checked exports as well as their native declaration paths.

Ten existing Kykeon receipts reproduce byte-for-byte with the supporting
compiler. The original 2,995 local contracts remain unchanged. No new axioms,
manual casts, policy fuel/bounds, C policy or Python command policy were added.

## Validation

- Complete release host `@lx/test/all @lx/test/runtest`: passed in native and
  bytecode, including both sets of 2,231 clock comparisons and 49,786 utility
  comparisons; all 268 shell cases pass.
- Actual public interpreter: 6,905 frozen-original differential comparisons
  pass in each backend, including GC/Weak, invocation/bind/report phases,
  exact failure/promise identity, dynamic Lwt context and cancellation.
- Original public Scope callback/output/preparation lifetime comparisons pass
  in both backends. Catalog literal/list-suffix alias matrices and actual
  complete-Shell owner/resource probes also pass.
- All real production Lx implementations and interfaces type-check with the
  production Guest declarations and interface-only Mirage device boundaries.
- Fresh audit: 312 registered receipts, 1,538 source hashes, 4,265 products and
  2,995 local contracts. `soma/audit-production.py` excludes generated regions
  only after checking every source/product digest and reproducing their exact
  tracked text through the authenticated renderers.

The test extractors now copy the actual compiler-produced command arms and
native bindings into their existing primitive observation models. No frozen
command policy, assertion or resource threshold was weakened. The envelope
primitive facade accepts and forwards Vfs's existing optional `follow`
argument; its original observations are unchanged. The complete production
Shell is still exercised independently of these isolated projections.

608 handwritten nonblank production OCaml lines remain in Kernel and Shell,
with zero handwritten production adapters. This checkpoint removes 138 lines
of handwritten production code. No guest image was booted for this checkpoint.

Evidence is in the validated worktree's `build/command-dispatch-full-host-3.log`,
`build/command-dispatch-production.log`, `build/command-dispatch-audit.log` and
`build/full-literal-compiler-compat.log`.
