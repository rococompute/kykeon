# Native project build graph: Guest

Python previously selected three manifest artifacts and evaluated
`guest.ml = source_types + module_declarations + value_reexports`.
These were whole Soma artifacts, but their selection/order/publication recipe
still lived in dynamically typed Python.

Soma now implements a typed TOML build graph, planner and runner outside Kykeon.
The supporting Soma commit is `36e6963130` on `project-build-graph`.
Its extraction, whole-unit composition and Dune compilation nodes have explicit
dependencies. It rejects cycles, output conflicts, wrong reference kinds,
unsupported artifact schemas, changed Source/artifact hashes, partial namespace
selections, duplicate initialization artifacts, path traversal and symlinks.
It invokes tools with argv and accepts no OCaml text or shell command strings.

`soma/guest.build.toml` owns Guest's extraction and three ordered artifact
selectors. The existing generator invokes the native graph and copies its
complete `guest.ml`. Source definitions, theorem requirements, trusted assumptions
and runtime APIs are unchanged; the build config is included in the Source hash
receipt. Native graph receipts also record config/output and ordered artifact
hashes. They are metadata, not new axioms or proofs of the build system.

Validation:

- Soma release `@install` build and native graph validation/tamper tests.
- Real Soma graph fixture: type aliases, module aliases and generic value exports
  compile/run in native and bytecode modes, retaining object identity. It also
  checks unchanged file mtimes, duplicate initialization rejection and failed
  proof rollback with temporary directory/lock cleanup.
- Existing native value-reexport fixture: closed sharing, generic functions,
  promise/context/cancel behavior, exception identity, natural Weak lifetimes and
  exact native/bytecode allocation comparisons pass.
- `python3 soma/test-native-project-build.py`: fresh native Guest is byte-identical
  to the prior shipped unit and its complete product-origin audit passes.
- Production Guest regeneration and strict Source ownership audit: 379 receipts,
  2,394 Source hashes, 1,164 production ML/Mli files, 2,895 unique authenticated
  products; no unowned production lines or tracked adapters.
- Frozen Guest memory and layout tests pass in native and bytecode modes,
  including 67,066 memory-policy comparisons per mode, Weak traces, fault
  ordering, object identities and Lwt scopes.

Python assembly still remains in other publishers, including Search, Workspace,
Cmd, Tty, Regex, Textutil, Vfs, Block, Mem and Stubs, and in root/boot renderers.
This change establishes the native build facility and migrates Guest first;
it does not claim those other assembly recipes have moved already. The initial
native graph runner is serial and delegates native incremental compilation and
linking to Dune, rather than replacing Ninja's scheduling capabilities.
