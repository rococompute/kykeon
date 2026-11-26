# Source-owned public partial applications

The next Soma capability is `OCaml Native Public Assembly`. Source selects
transparent members in main's dependency closure, declares native partial
applications, and derives their residual signatures from checked types.
Executable boundaries such as `Native.entry` erase in the compiler's native
type description, consistently with existing bindings. No logical evaluator,
entry eliminator, cast or new runtime adapter is introduced.

Soma emits a complete implementation (`.assembly`) and interface
(`.assembly-interface`). All existing declarations and generic helpers remain
present. Actual extraction names are retained from the compiler's name table;
a final check rejects publication names that shadow generated/renamed members.
The two artifacts have separate authenticated manifest rows bound to the fresh
raw program/interface/bindings and the checked Source owner/layout identity.

`pinbox_bid_runtime.soma` now declares `diff := diff_using native`.
`textutil_core_native.soma` declares `parse_list := parse_with native` and
`uniq_key := key_with native`. Their Python implementation/signature append
blocks are removed. The generator validates the complete compiler products
and copies their bytes unchanged. These two production ML/Mli pairs now come
entirely from Soma rather than Python-completed compiler output.

The implementations match their complete prior runtime code, with only the
compiler provenance header and a blank separator between Textutil exports
changed. Derived interfaces use equivalent explicit aliases: `Uint63.t` for
`int`, `Soma_handles.exception_value` for `exn`, and the standard `result`
constructor. The existing public fixtures compile and run against these
actual interfaces and implementations.

Completed validation:

- Soma release `@install` build.
- New public-assembly fixture passes in native and bytecode. It compiles the
  actual generated public implementation/interface, retains generic helpers,
  tests renamed owners, single preparation, borrowed owners/inputs/promises,
  caller context, exact exceptions/cancellation, exact public-call allocation,
  natural Weak retain/release, invalid declarations, generated-name shadowing,
  semantic fingerprints and cleanup of both obsolete products.
- Existing local and static assembly fixtures pass under the new compiler in
  both modes. An unannotated module reproduces its entire prior receipt and
  all output bytes.
- Actual `pinbox_bid_test` passes 20,556 differential comparisons per mode,
  plus production result/fault, hunk borrowing, callback-scope and mapped-entry
  release checks. Actual `textutil_core_test` passes 317,758 differential
  comparisons per mode, native primitive identities and 200,000 cursor steps
  under the unchanged allocation limits.
- The dependent Pinbox root receipt is refreshed; all its generated product
  bytes, properties and assumptions remain identical.
- Audit: 364 receipts, 2,194 Source hashes, 5,421 product hashes, 3,003 local
  contracts, 1,134 production ML/Mli files and 2,600 unique authenticated
  products. Compiler-owned assembly groups are 32 local, 13 static and two
  public. The overall Soma-only-generation flag remains false.

Evidence: `build/public-assembly-{pinbox,textutil,host-tests,audit,cold}.log`,
`build/public-assembly-provenance.json`, and compiler fixture logs under
`../.coordination/native-public-*.log`. The host fixtures used a fresh build
root outside the production tree. No frozen implementation, behavioral
assertion, resource limit or guest image was changed.

Remaining work includes public record/recursive variant equations, fresh
lexical exception ownership, module/value layout for standalone facades,
shared syscall representations and outer-boot assembly. Those remaining
Python emitters are not certified as Soma-only products by this audit.
