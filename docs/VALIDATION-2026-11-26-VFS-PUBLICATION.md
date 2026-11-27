# Vfs facade emitted entirely by Soma

`render_vfs_root` (32 lines) is deleted. `vfs_publication.definition` and
`vfs_public_facade.soma` own the complete public facade: original Storage
include, one complete live-state record destructuring, original errno tuple,
content/path provider applications, split partial application, complete
endpoint-record destructuring and final entries alias. Python authenticates and
concatenates the whole compiler module-declaration and canonical value artifacts.
It emits no Vfs facade OCaml.

The two initializer records are destructured directly. No extra public record
binding retains their unrelated fields. Original generic/function types,
required/optional labels, shared counters, live clock/disk cells, record/variant
constructors and exception slots remain the same. The separate runtime engine
and its three required contracts/witnesses remain unchanged. Its 20 products
are byte-identical after removing only the previous facade product ownership.

Soma `64e2e710c5` on `gradual` enables native publication of complete checked
record patterns. It reuses existing record aliases, pattern validation and
emission. Actual constructor parameters are substituted before member types
are inferred, so generic and concrete record members are checked independently.
Incomplete fields, wrong qualifiers, erased/dependent fields, invalid member
types, dynamic getters, name collisions and arbitrary expressions fail. Pattern,
field types and order use existing semantic/ABI identities; no metadata layout
changes. No new axiom, law, production handwritten Kykeon OCaml or adapter was
introduced.

The former Vfs storage provenance checks remain in the new facade producer:
all storage receipt Source hashes and complete interface bytes are authenticated,
and its Storage alias/schema ownership must match the exact checked algebraic
product. The public include, four values and three projections also have checked
name, field, namespace and declaration-order inventories. Four unused private
producer program/interface/binding artifacts and the captured standalone
canonical module are not published; only the complete original-scope body is
inlined. The two new generated record-alias modules are type equations to the
original Vfs_root_runtime owners, with no runtime conversion.

Validation:

- Soma release @install and the new native-record-publication fixture pass.
  The complete extracted host application builds. Native and bytecode compare
  complete public APIs, independent generic members and concrete instantiations,
  original functions/cells, single initialization, promise/result/context/fault/
  cancellation identities, exact call and initialization allocations, and
  natural separate-member Weak lifetimes. Invalid declarations, Source/product
  authentication, order-sensitive identities and stale publication cleanup pass.
- Existing tuple-projection, assembly (including records/generics/erased fields)
  and initialized-postlude fixtures pass unchanged. Cold Kernel-early,
  Kernel-routing and Shell-path extractions preserve their complete receipts
  byte-for-byte, including every product and checked contract/witness.
- Complete actual Solo5 Vfs facade interfaces match both ways, including every
  constructor, exception, record field and function argument label.
- Complete public ASTs match after removing explicit annotations only. No body,
  declaration, pattern, initializer, order or scope is omitted from comparison.
- A new Dune fixture preserves the entire 14-line prior facade, authenticated
  against its original receipt. Complete APIs, original live-state identities,
  entries aliases and 15 exact allocation comparisons pass per backend,
  including optional partial applications and stateful operations on independent
  files. Full facade initialization over 1,000 applications allocates exactly
  22,648,096 bytes for both native versions and 29,872,144 for both bytecode
  versions. No allocation assertion was relaxed.
- Existing Vfs-root live-state/path/labelled-tail and asynchronous disk fault,
  context, clock and Weak checks pass in both backends. Native and bytecode each
  pass 145,368 path cases with original 16/64 MiB split allocation bounds and
  directory/table/key/payload/replace lifetime checks; 15,888 content cases with
  original storage/fault/cancellation/promise-phase assertions; and 40,960
  constructor/allocation cases plus 1M actual public constructor GC-timing checks,
  counter handles, float-box aliases and payload release. Frozen oracles and
  assertions are unchanged.
- Four actual-extraction gates reject stale storage Source, corrupted storage
  interface bytes, a changed public value inventory and reordered live-record
  fields before writing any product or receipt. Previously checked outputs stay
  unchanged.
- Full source ownership audit: 374 receipts, 2,342 Source hashes, 5,740 products,
  3,055 local contracts, 1,163 production ML/Mli files and 61 compiler-owned
  assemblies pass. This remains incomplete Soma-only generation: Search's
  30-line facade renderer and inline Python representation/publication emitters
  still remain.

Logs are in ignored build/vfs-publication-* and sibling
.coordination/record-publications-*. No guest image or marketplace was rebuilt,
installed, restarted or changed.
