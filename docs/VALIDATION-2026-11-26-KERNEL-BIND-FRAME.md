# Source-owned Kernel bind publication frame, 2026-11-26

The checked bind module and let* alias now come entirely from Soma's typed
`OCaml Native Publication Frame` command. The compiler captures the complete
ordered borrowed-value publication scope, retains its original explicit generic
annotations, encloses that scope alone in Checked_kernel_public_bind_root, and
publishes let* as a direct alias to bind. It does not wrap the ordinary extracted
program or introduce its brands/helpers/runtime objects into the scope. Python
only authenticates/copies the whole frame and validates its module/operator API.

The implementation fragment is byte-for-byte identical to the preceding Python
wrapper. The original unrestricted bind function, module API, generic labels,
function identity, marker proof and assumptions remain. No runtime adapter,
function wrapper, evaluator, conversion, record copy, new axiom or native law was
introduced. The Source frame metadata is a separate library object and affects
only its selected main's identity. Existing serialized layouts and marker
identities remain unchanged. Ordered whole-scope descriptor digests are checked
against the actual native module table before output. The existing assembly
manifest authenticates Source/raw program/interface/bindings/layout/owner contract
and complete frame implementation/interface bytes.

Validation completed:

- Soma release @install and new native/bytecode publication-frame fixture pass.
  An independent original wrapper is applied in the fixture to a complete
  authenticated scope artifact containing generic bind and identity values.
  The entire new implementation is byte-identical. Full module/operator APIs
  compile in both directions; all generic instantiations and original function
  identities remain. Promises, callback context, exact failures/cancellation,
  exact unit/call allocation and natural Weak ownership pass. Unit initialization
  allocation is 56,096 bytes native / 56,144 bytes bytecode per 1,000 test units.
- Typed rejection gates cover wrong owner/dependency/scope, invalid/reserved
  module names, injected operator text, wrong-scope members and duplicate
  operators/frames. Source/product evidence, original marker proof fingerprints,
  name-sensitive main identity with unchanged raw code, import scoping and stale
  frame cleanup pass. The complete borrowed scope is retained, including members
  not individually used by main.
- Existing public-application and tuple-projection fixtures pass in native and
  bytecode with all API/identity/label/allocation/lifetime assertions intact.
- Actual Kernel bind extraction passes its original proof/assumption audit.
  Its original required contract/witness pair and assumption set are unchanged.
  The final kernel_public_bind_root.rendered bytes are identical. The authenticated
  Kernel renderer therefore validates the existing final Kernel without changes.
- Existing frozen native/bytecode Kernel public-binding suites pass, preserving
  complete module includes and generic bind/return signatures, nominal/mutable
  layouts, factory/bind identities, exact promises/faults/context/cancellation,
  natural Weak ownership and exact allocations: 320,096/1,920,096/400,096 bytes
  native and 320,144/2,880,144/400,144 bytes bytecode.
- Eight actual-extraction rejection gates cover missing frame, changed module or
  operator exports and corrupt Source/output/program/layout/owner-contract evidence.
  Every failure preserves previous products and publishes no receipt. A test-only
  shim corrupts metadata after real compilation and emits no OCaml source.

Compiler documentation is in sibling Soma's doc/native-publication-frames.md.
Ignored evidence lives under build/kernel-bind-frame-* and
.coordination/publication-frame-*; full original producer products/receipt are
backed up under build/kernel-bind-frame-before.

Active emission falls from 43 Python implementation-block lines -> 9 OCaml
statement lines to 33 -> 6 across three groups. Network includes, Glob aliases
and catalog headers remain, plus dormant bootstrap strings and comment/banner
ownership outside the active count. The full goal remains incomplete.
No guest image was built, installed, restarted or run during this migration.
