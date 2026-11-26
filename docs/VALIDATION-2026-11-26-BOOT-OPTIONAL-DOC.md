# Boot option documentation forwarding from checked Soma

Boot argument registration now declares its optional Cmdliner `doc` forwarding
in `boot_outer_arguments_native.definition`. The Python-written `Platform.info`
function is removed. Native callback checking derives its argument types and
optional label; the generated binding invokes `Cmdliner.Arg.info` directly.
No Kykeon handwritten OCaml adapter, runtime operation or axiom is added.
Supporting compiler commit: Soma `d3af353045` on default branch `gradual`.

Validation:

- Soma builds with `@install`. The optional callback fixture passes in native
  and bytecode: exact option boxes, generic bytes/functions, multiple option
  labels, quiet partials, original promises/context/faults/cancellation,
  allocation against the previous callback recipe and natural Weak phases.
  Invalid declarations and an incorrect actual OCaml optional ABI are rejected;
  semantic/ABI fingerprints include the optional forwarding distinction.
- The existing callable fixture passes unchanged in both modes, preserving
  labels/defaults/partials, borrowed values, exact faults/promises/context,
  allocation and consumed-owner Weak phases.
- The actual boot registration/Mirage platform fixture passes native and
  bytecode against unchanged independent Cmdliner registration and provider
  oracles. Original defaults and registration/getter order are retained.
- Before/after complete boot publications compile against the actual production
  Lx/Cmdliner interfaces. Bidirectional module-type witnesses preserve their
  full public signatures. Their complete executable syntax trees agree after
  inlining only the removed private `Platform.info` forwarding function.
- The existing boot argument theorem contract/witness and assumption set are
  unchanged. Cold extraction of unannotated `kernel_public_ret_root` and
  previously annotated `boot_outer_services` reproduces their complete receipts.
- The complete source/provenance audit passes: 368 receipts, 2,244 Source hashes,
  5,512 products, 3,041 required contracts and 55 compiler-owned assemblies.

This is an incremental removal from the largest remaining Python renderer.
Boot's shared console literal, argument publication, coordinator prelude/local
functor application and the other legacy emitters remain. The audit continues
reporting `soma_only_generation_complete: false`; authenticated Python output
is not counted as Source-owned generation.

Logs are under ignored `build/boot-optional-*` and sibling
`.coordination/optional-callback-*`. Only generated source copies and host
fixtures were rebuilt; no guest image was rebuilt, installed or restarted,
and no marketplace was changed.
