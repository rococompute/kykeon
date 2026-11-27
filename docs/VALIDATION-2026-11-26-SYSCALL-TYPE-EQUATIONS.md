# Syscall type equations emitted by Soma

`share_syscall_variant` (25 Python lines) and `share_syscall_routes` (28) are
deleted. Their two clients now declare checked in-place type equations after
main: the dispatcher reuses kernel_syscall.syscall_kind, and the provider
reuses the dispatcher's 14-parameter routes record. Soma emits the complete
original constructor/field declarations in their original positions, including
the native nominal equations. Python authenticates whole compiler products;
it no longer parses or rewrites either OCaml type.

Soma `22c7908729` on `gradual` adds `OCaml Native Type Equation main Reuse ...
As "Module.type"`. The source is an imported checked runtime inductive in the
client main's dependency closure. Qualified targets, parameters, payloads,
fields and actual printed implementation/interface are checked. The original
MiniML type printer supplies every constructor, label and field type; only the
native equality is added. The separate value and brand printers are unchanged.
No module frame, converter, reconstructed value, custom runtime evaluator,
handwritten production Kykeon OCaml, adapter, axiom or native law is added.

The owner main's semantic/ABI identity includes the equation target, logical
source and arity. Existing library descriptors are unchanged. A new manifest
authenticates the actual Source and complete fresh raw ML/Mli products, as well
as the printed name/arity and ABI identity. The Kykeon driver requires the
registered equation inventory: deleting a directive cannot silently publish an
unaliased type. It preserves authentication of each upstream producer's whole
Source inventory and native interface. All verification precedes destination
writes and receipt publication.

Validation:

- Soma release @install passes. The new compiler fixture compares complete
  units with an independent implementation of the old Python header-rewrite
  method used only in the test oracle. Native and bytecode both pass complete
  module APIs, all constructor payloads, generic record fields, original
  promise/result/context/exception/cancellation identities, natural record-owner
  Weak release, exact call allocation (96/96 B native, 144/144 B bytecode), and
  exact complete-unit/brand initialization allocation. Over 1,000 applications
  that initialization is 3,801,568 B native and 4,081,616 B bytecode for each
  corresponding oracle.
- The fixture rejects invalid owners, dependencies, targets, erased proof and
  hidden polymorphic fields; native compilation rejects an incompatible actual
  target record. Target-sensitive semantic/ABI identity, whole product/Source
  authentication, entrypoint scoping and stale metadata cleanup pass.
- Existing static-assembly, tuple-projection and record-publication fixtures
  pass unchanged. Cold Kernel-return and Vfs-root extractions preserve their
  complete receipts byte-for-byte under the new compiler.
- Entire actual Solo5 dispatcher and provider APIs compile against the previous
  versions in both directions, preserving all public constructors and record
  fields, argument labels and generic parameters.
- The dispatcher ML and Mli are byte-identical to the former Python-rewritten
  products. Provider ML and Mli differ only by one line break in the 14-parameter
  equation header. Complete implementation AST comparisons pass with no omitted
  declarations or normalization. No runtime value/handler/brand definition is
  changed. All five existing required contracts/witnesses and both assumption
  sets are unchanged. Three dependent producers (file provider, filesystem
  root and routing root) also retain every product, contract and assumption.
- Native and bytecode each pass the existing 90,785 syscall selection/alias/
  compatibility/argument cases and 70,212 provider/register/fault/promise cases,
  plus the actual provider assembly's live thread/process/table, raw path,
  optional read, socket-order, synchronous fault and raw promise assertions.
  No frozen reference or assertion is changed.
- Six actual-extraction gates reject a missing equation, wrong target, stale
  upstream Source, corrupt upstream interface, corrupt compiler product digest
  and corrupt ABI identity digest before writing any output or receipt. Each
  preserves the previous checked products. Metadata-corruption tests wrap the
  real compiler only within temporary test directories and emit no OCaml.
- Final source ownership audit passes with 375 receipts, 2,359 Source hashes,
  5,783 products, 3,055 local contracts and 1,164 production ML/Mli files.
  Provenance coverage still does not establish exclusive Soma generation.

The measured active remainder falls from 156 Python emitter-block lines
rewriting 454 OCaml declaration lines to 103 -> 130 across eight groups. These
counts exclude copied whole Soma products, comment banners and dormant bootstrap
paths; see [remaining inventory](PYTHON-OCAML-REMAINING.md). Mem/Stubs public
record/endpoint views are the largest remaining group (87 OCaml lines).

Logs are in ignored build/syscall-equations-* and sibling
.coordination/extraction-type-equations-*. No guest image or marketplace was
rebuilt, installed, restarted or changed.
