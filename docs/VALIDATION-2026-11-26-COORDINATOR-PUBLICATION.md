# Outer boot coordinator emitted entirely by Soma

Soma compiler support is on default `gradual` at `be103bb598`.

`render_boot_outer` is deleted. Soma now emits the entire checked boot coordinator
assembly, including the original ordered global publications, `Net_of` alias,
`Main(B)(S)` functor, body-level `N = Net_of(S)` and local
`Setup = Boot_outer_setup.Make(B)` around the sealed checked runtime.
Python authenticates and copies the complete assembly and its captured products.
It no longer supplies any OCaml coordinator header, functor or wrapper text.

The typed `boot_outer_publication.definition` describes the original global
initialization and provider applications. `boot_outer_unit.soma` supplies the
original immediate unit argument through checked shared data. The unit is the
same immediate native value and adds no call allocation. Published settings
supply their original broker/nameserver fields directly to `lay_down_system`.
There is no new record, selector wrapper, evaluator or production adapter.

Soma's lexical environment capability emits publications directly in their
original outer scope. This avoids a dependency cycle: the boot providers depend
on Lx, so a separate header module in Lx would be inappropriate. References from
native bindings use the same earlier values, without repeating initialization
or introducing a module object that retains the entire header. The local Setup
functor is still applied when the public start binding initializes inside Main.
Native compilation checks the actual Mirage signatures and abstract types.

Validation:

- Soma release `@install` and the new lexical-environment fixture pass in native
  and bytecode. It checks complete interfaces, original field snapshots, module
  initialization order and generative exception slots, original promises,
  caller context, faults/cancellation, exact allocation and natural local
  functor Weak release. Invalid selector/owner/result types, publication kinds,
  dependencies, module names/paths and repeated scopes fail. Source/product
  authentication, assumptions, scope-sensitive semantic/ABI identities and
  obsolete-product cleanup pass. The existing lexical-scope fixture passes
  unchanged, retaining its frozen allocation/lifetime assertions. The initialized
  publication fixture also passes unchanged, and a cold Kernel-return extraction
  reproduces its previous complete receipt.
- The complete coordinator compiles against the existing real Solo5 Lx and
  Mirage interfaces. Full before/after module signatures match in both directions,
  including registration/getter types, the Main/N functor scope and start inputs.
  This is a compile check; no guest image is linked or executed.
- An independent AST comparison checks the complete outer publications,
  initialization expressions, Main/N/local Setup/sealed Checked boundaries and
  final Checked.start projection. It erases annotations and resolves only the
  checked immediate-unit data alias. Checked internals are validated separately:
  the original `start_program` and `start` Source bodies, native provider
  definition, required proof contracts/witnesses and assumptions are unchanged.
- A new isolated host fixture retains the entire previous coordinator as an
  independent frozen oracle. The actual old/new coordinator units compile in
  native and bytecode against test-only platform doubles. Their complete public
  interfaces match. All 18 registrations and global initialization order match,
  as do N/Setup initialization, distinct generative slots, original function
  aliases, complete start wiring, promise identity, caller context and
  cancellation. Thirteen runtime fault points and four registration/initialization
  faults preserve the original exception object and exact preceding trace.
  Allocation over 1,000 full start calls is exactly 14,232,096 bytes for each
  implementation natively, and 12,496,144 bytes for each in bytecode. This fixture
  is wired into Dune's `runtest` and passes through that target as well.
- Existing boot tests pass in both backends: 360 outer-flow comparisons,
  real Cmdliner registration and typed network/UDP label tests, 14,158
  setup/storage/block/workspace comparisons, and the existing run tests covering
  physical tail promises, pending buffers and saved context, borrowed terminal
  lifetimes, detached driver/dump collection and original failure objects.

The new compiler metadata is separate from existing lexical-scope objects. Its
ordered publications (including every captured scope member) and module
applications participate in the assembly's
checked contract/layout identity. The appended field-projection operation keeps
previous metadata tags/layouts unchanged. The existing assembly manifest verifies
Source, program, interface, bindings, layout and final bytes. Standalone prefix
modules are omitted only after their full authenticated capture in the assembly,
just like existing captured callable modules. Make copies the whole compiler
artifact to `unikernel.ml`.

The provenance audit passes: 372 receipts, 2,286 Source hashes, 5,643 product
hashes, 3,041 local contracts; 1,160 production ML/Mli files and 2,735 unique
products. Compiler-owned assemblies now total 57: 32 local, 21 static and four
public. This proves byte provenance, not exclusive Soma generation.
`soma_only_generation_complete` remains **false**: eight root renderers and
additional inline Python publication/representation emitters remain. Pinbox,
at 42 lines, is the largest remaining renderer.

Logs are in ignored `build/coordinator-publication-*` and sibling
`.coordination/coordinator-scopes-*`. No guest image was rebuilt, installed or
restarted, and no marketplace was changed.
