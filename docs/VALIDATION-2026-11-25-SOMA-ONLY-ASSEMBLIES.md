# Source-owned local assemblies: first Soma-only generation slice

The requirement is that Kykeon's generated runtime OCaml originate in Soma.
Python can orchestrate checking, validate hashes and copy compiler artifacts;
it cannot supply or patch runtime OCaml. The previous byte-provenance audit
also accepted Python-generated facades, so its overall completion claim was
incorrect. This slice fixes the common local assembly renderer, not every
remaining Python emitter.

Soma default `gradual` commit `850c29a0eb` adds checked local assembly
patterns and compiler-owned `.assembly` artifacts. Each of 32 Kernel/Shell
owners now declares its public names and destructuring pattern in `.soma`.
The compiler emits the complete lexical module from its fresh program,
interface and binding products. The manifest binds Source and artifact
hashes, semantic owner contract and ABI/layout identity. Contracts are
captured at the canonical checked-Source hash phase, before library closure.
Python rejects mismatches and copies the artifact unchanged. The former
`render_shell_command` OCaml template and its Python export patterns are gone.

Seven native leaves use the new explicit `External Eta Function` declaration.
The existing `External Defaulted Function` correctly borrows an already
positional function; several original Root expressions intentionally used
closed eta functions instead. Re-extraction exposed a function-identity
failure and a 40,000-byte patch-provider allocation difference. Explicit
Source eta declarations restore the original expressions and exact assertions.
No frozen implementations, behavioral assertions, allocation limits or
natural-lifetime checks were changed. One current-source fixture decoder
recognizes the compiler's existing typed identity getter, requiring the exact
provider target and identical declared/result types; malformed targets,
types, bodies and trailing expressions are rejected.

Completed checks:

- Soma release `@install` build; native and bytecode assembly tests cover
  initialization, generic and flat product exports, complete native records,
  malformed declarations, erased fields, exact promises/faults/context/cancel,
  physical identity, sharing, exact public-call allocation, natural Weak
  release and producer-owned stale cleanup. Existing positional-default
  assertions remain, with explicit eta coverage added.
- Six supporting compiler regression suites: positional defaults, native
  record aliases, value reexports, function groups, function knots and
  native contracts. The final positional/assembly suites were rerun after
  adding explicit eta declarations.
- All 32 fresh compiler fragments equal the former renderer's output after
  substituting only the provenance comment. The four eta-affected modules
  were re-extracted and compared again after their Source declarations changed.
- Both complete tracked `kernel.ml` and `shell.ml` equal `a19a3a7` byte for
  byte after replacing only the 64 provenance comments. Runtime expressions
  and public declarations are unchanged.
- An unannotated module reproduces its complete previous receipt, products,
  contracts, properties and assumptions under the final compiler.
- The final provenance audit validates 364 receipts, 2,194 Source hashes,
  5,389 product hashes and 3,003 local contracts. It inventories 1,134
  production ML/Mli files and 2,568 unique authenticated products, including
  32 compiler-owned local assemblies. It explicitly reports Soma-only
  generation as incomplete.

The final full release host gate (`@lx/test/all @lx/test/runtest`, native and
bytecode, release profile) passed with exit zero. Its log is
`build/source-assembly-final-full-host.log`. The original patch-provider
allocation assertion passes at 584,096/584,096 bytes; the complete descriptor
and readiness suite passes at 1,248,096/1,248,096 bytes. Existing frozen
assertions and resource limits remain intact. The earlier run exposed the
identity/allocation differences above and was interrupted after the fixes
were ready; it is not a passing gate.

Remaining Python OCaml emission includes `render_shell_static_module`,
standalone public facades, outer-boot composition, appended type/value
exports, and shared syscall representation assembly. These need typed
Source/compiler capabilities, not another handwritten adapter or code-emitting
script. Existing external Mirage-generated build files remain separately
identified by the audit. No guest image build, guest boot or app restart is
part of this slice.
