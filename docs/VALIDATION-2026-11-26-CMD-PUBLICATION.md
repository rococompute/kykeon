# Cmd facade emitted entirely by Soma

`render_cmd_root` is deleted. A separate `cmd_public_facade` producer now emits
Cmd's complete facade from `cmd_publication.definition`: the original context
record view, getopt argument variant, seven original partial applications,
13 direct function aliases and the original getopt tuple member. Python copies
and concatenates complete checked type and value artifacts. It no longer parses
an owned record or the generated getopt interface to print OCaml declarations.

The initialized value artifact is copied directly after the type declarations,
and its standalone canonical module is omitted. Its whole bytes have already
been authenticated against the compiler's initializer manifest. This preserves
the original module scope, initialization order, fresh partial applications and
ownership without an extra global wrapper module. Private publication program
and binding modules are not production outputs. The getter projection directly
borrows the original getopt function; it introduces no wrapper or conversion.

`Cmd_root_runtime` remains a separate, unchanged policy module. Its complete
Source inventory, required proof contracts/witnesses, trusted assumptions and
all runtime products are identical to the previous receipt. Only ownership of
`cmd.ml` moves to the new publisher. The new publication uses the existing Soma
compiler (`4d42e81bd5` on `gradual`) and existing native type/value/projection
capabilities. No new compiler code, production handwritten OCaml adapter, law
or axiom was needed; its only trusted assumption is the existing integer type.

The Makefile now generates the facade after the runtime in both regeneration
entry points, and gives `lx/cmd.ml` its own complete Source/dependency rule.

Validation:

- Complete facade signatures compile against the actual Solo5 Lx interfaces and
  match in both directions. Context fields, constructor identity, generic
  option keys/payloads, generic usage status, required integer defaults,
  optional append, and getopt labels are all included.
- The entire facade AST retains every declaration and initialization in order.
  Only explicit annotations, Stdlib qualifications and the equivalent direct
  second-member tuple projection are normalized.
- Native and bytecode each pass the original Cmd root fixture, preserving its
  record/label/borrow/default/path-stage/Lwt/Weak assertions and its frozen
  16 MiB input allocation bound. Helpers each pass 79,929 comparisons, paths
  17,802, and getopt 57,097, retaining all original fault/context/identity,
  snapshot, allocation, large-input and Weak checks. No frozen oracle or
  assertion was changed.
- A new Dune fixture retains the entire previous facade, authenticated by its
  original receipt, as an independent oracle. Complete APIs match. Direct
  functions and the getter's original tuple member retain physical identity;
  generic payloads and usage statuses retain the original objects. Partially
  applied input functions retain and release their original context naturally.
  All 25 allocation comparisons are exact in both backends, covering public
  helpers, native I/O partials, labels, generic calls and facade
  initialization. Over 1,000 facade applications, both implementations allocate
  488,096 bytes in native and 456,144 bytes in bytecode.
- `soma/test-cmd-publication.py` runs actual extraction in isolated roots with
  valid typed declarations but incompatible public type, value or projection
  names. All three are rejected by the public inventory gate before any output
  or receipt is published; every previous output remains unchanged.
- The complete provenance audit passes. Receipt coverage still does not prove
  exclusive Soma generation: `soma_only_generation_complete` remains false.

Logs are in ignored `build/cmd-publication-*`. Four facade renderers plus inline
Python representation/publication emitters remain; Sed is the largest facade
renderer at 34 lines. No guest image was rebuilt, installed or restarted, and
no marketplace was changed.

The audit covers 373 receipts, 2309 Source hashes, 5689 product hashes and 3046 local contracts; 1161 production ML/Mli files and 2767 unique authenticated products.
